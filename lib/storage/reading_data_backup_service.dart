// 阅读数据本地备份（导出 / 恢复）——**不含书籍文件与凭据**。
//
// 范围（只备份"读出来的东西"）：
//   · 设置 / 书架偏好 / 书架布局 / 朗读设置 / 在线朗读配置 / AI 配置
//   · 生词本 / 阅读排版偏好（`prefs/`）
//   · progress/、bookmarks/、stats/、aiCache/（摘要与问答索引）
//
// 不包含：
//   · library/ 书籍副本（避免备份包被整本书撑到 GB 级；恢复后重新导入同内容
//     书籍会得到相同 bookId，进度 / 书签 / 统计仍能对上）；
//   · covers/（从书重新生成；避免备份包携带大量图片）；
//   · credentials / 系统安全存储（凭据不出本机）；
//   · kernel_cache/、tts_audio/（可再生产物）。
//
// 恢复只接受白名单路径（防 zip slip / 覆盖任意文件），并且只接受带
// `backup_manifest.json` 的包；恢复后 UI 提示重启应用生效（各 store 内存态
// 不会自动重载）。
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:path/path.dart' as p;

import '../platform/app_paths.dart';
import 'atomic_file.dart';

/// 备份清单文件名。
const String kBackupManifestName = 'backup_manifest.json';

/// 阅读数据备份服务。
class ReadingDataBackupService {
  ReadingDataBackupService(this._paths);

  final AppPaths _paths;

  /// 顶层单文件白名单。
  static const Set<String> topLevelFiles = <String>{
    'settings.json',
    'shelf_prefs.json',
    'shelf_layout.json',
    'tts_settings.json',
    'online_tts.json',
    'ai_providers.json',
    'vocab.json',
    'perf_prefs.json',
  };

  /// 目录白名单（递归，仅当前层文件，不含备份兄弟文件）。
  static const Set<String> dataDirs = <String>{
    'prefs',
    'progress',
    'bookmarks',
    'stats',
    'aiCache',
  };

  /// 建议的备份文件名（`mreader-backup-20261209-1830.zip`）。
  static String suggestedFileName([DateTime? now]) {
    final DateTime t = now ?? DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    return 'mreader-backup-${t.year}${two(t.month)}${two(t.day)}'
        '-${two(t.hour)}${two(t.minute)}.zip';
  }

  /// 生成备份 zip 字节（调用方负责保存到文件）。
  Future<Uint8List> buildZip() async {
    final Directory root = await _paths.dataDir();
    final Archive archive = Archive();
    final int now = DateTime.now().millisecondsSinceEpoch;
    archive.add(ArchiveFile.string(
      kBackupManifestName,
      jsonEncode(<String, Object?>{
        'kind': 'mreader-reading-data',
        'version': 1,
        'createdAt': now,
        'includesBooks': false,
        'includesCredentials': false,
      }),
    ));

    for (final String name in topLevelFiles) {
      await _addFile(archive, File(p.join(root.path, name)), name);
    }
    for (final String dirName in dataDirs) {
      final Directory dir = Directory(p.join(root.path, dirName));
      if (!await dir.exists()) continue;
      await for (final FileSystemEntity entity in dir.list(recursive: true)) {
        if (entity is! File) continue;
        final String rel = p.relative(entity.path, from: root.path);
        final String posixRel = p.posix.joinAll(p.split(rel));
        if (!_isCurrentJson(posixRel)) continue;
        await _addFile(archive, entity, posixRel);
      }
    }

    return Uint8List.fromList(ZipEncoder().encode(archive));
  }

  /// 从备份 zip 恢复；返回写入文件数。
  ///
  /// 路径白名单 + 清单校验；恢复后需重启应用（store 内存态不会自动刷新）。
  Future<int> restoreZip(Uint8List bytes) async {
    final Archive archive;
    try {
      archive = ZipDecoder().decodeBytes(bytes, verify: true);
    } catch (_) {
      throw const FormatException('不是有效的备份文件');
    }
    ArchiveFile? manifest;
    for (final ArchiveFile file in archive.files) {
      if (p.posix.basename(file.name) == kBackupManifestName) {
        manifest = file;
        break;
      }
    }
    if (manifest == null) {
      throw const FormatException('备份缺少 manifest，已拒绝恢复');
    }
    try {
      final Object? json = jsonDecode(utf8.decode(manifest.readBytes() ?? <int>[]));
      if (json is! Map || json['kind'] != 'mreader-reading-data') {
        throw const FormatException('备份类型不匹配');
      }
    } catch (_) {
      throw const FormatException('备份 manifest 无效');
    }

    final Directory root = await _paths.dataDir();
    int restored = 0;
    for (final ArchiveFile file in archive.files) {
      if (!file.isFile) continue;
      final String name = p.posix.normalize(file.name.replaceAll('\\', '/'));
      if (name == kBackupManifestName) continue;
      if (!_isAllowed(name)) continue;
      final String targetPath =
          p.joinAll(<String>[root.path, ...p.posix.split(name)]);
      final File target = File(targetPath);
      if (!p.isWithin(root.path, target.path)) continue;
      await target.parent.create(recursive: true);
      await AtomicFile(target.path).writeBytes(file.readBytes() ?? <int>[]);
      restored++;
    }
    if (restored == 0) {
      throw const FormatException('备份中没有可恢复的阅读数据');
    }
    return restored;
  }

  static bool _isCurrentJson(String posixRel) {
    if (!posixRel.endsWith('.json')) return false;
    if (posixRel.endsWith('.bak') ||
        posixRel.endsWith('.corrupt') ||
        posixRel.endsWith('.tmp')) {
      return false;
    }
    return _isAllowed(posixRel);
  }

  static bool _isAllowed(String posixRel) {
    if (posixRel.isEmpty || posixRel.startsWith('/') || posixRel.contains('..')) {
      return false;
    }
    if (topLevelFiles.contains(posixRel)) return true;
    final List<String> parts = p.posix.split(posixRel);
    if (parts.length < 2) return false;
    if (!dataDirs.contains(parts.first)) return false;
    return parts.last.endsWith('.json');
  }

  static Future<void> _addFile(
    Archive archive,
    File file,
    String name,
  ) async {
    if (!await file.exists()) return;
    try {
      archive.add(ArchiveFile.bytes(name, await file.readAsBytes()));
    } catch (_) {
      // 单个文件读失败不影响整包；缺失项恢复后保持本机现值。
    }
  }
}
