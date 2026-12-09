// 安全存储工厂 + 旧明文凭据迁移（`DATA-02`）。
//
// 组合根（`main()`）只调用 [openSecureStore] 与 [migrateLegacyCredentials]：
//   · 优先真系统安全存储；平台能力不可用（Linux 无 libsecret、macOS 权限缺失等）
//     时**回落** [FileSecureStore] 并让 UI 明确显示「明文存储」，不静默假装安全；
//   · 迁移只在目标确实是 [FlutterSecureStore] 时执行——若目标本身就是文件实现，
//     迁移会把值写回原文件再删除，造成数据丢失，必须排除。
//
// 迁移顺序：**全部写入成功后才清理旧文件**；任一写入失败则保留旧文件并抛出，
// 由启动层决定是否阻断（当前策略：记录日志、继续用文件存储，不丢用户配置）。
import 'dart:developer' show log;
import 'dart:io';

import '../storage/atomic_file.dart';
import '../storage/json_store.dart';
import 'flutter_secure_store.dart';
import 'secure_store.dart';
import 'secure_store_io.dart';

/// 打开平台安全存储；不可用时回落到应用私有目录的明文实现。
Future<SecureStore> openSecureStore({required Directory dataDir}) async {
  final FlutterSecureStore secure = FlutterSecureStore();
  try {
    await secure.probe();
    return secure;
  } catch (error) {
    // 不记录凭据内容，只记录能力不可用的事实。
    log('系统安全存储不可用，回落为明文文件存储：$error',
        name: 'mreader.secure_store');
    return FileSecureStore(directory: dataDir);
  }
}

/// 把旧版 `credentials.json` 迁移到系统安全存储，并清理明文文件及备份。
///
/// 幂等：旧文件不存在时直接返回。**只有**目标为真安全存储（`isSecure == true`）
/// 时才迁移——若目标是 [FileSecureStore]，迁移会把值写回原文件再删除，造成数据
/// 丢失。任一写入失败会抛出，旧文件保持不动（不丢用户配置），由调用方决定降级策略。
Future<void> migrateLegacyCredentials({
  required Directory dataDir,
  required SecureStore target,
}) async {
  if (!target.isSecure) return;

  final String basePath =
      '${dataDir.path}${Platform.pathSeparator}${FileSecureStore.defaultFileName}';
  final List<String> siblingPaths = <String>[
    basePath,
    '$basePath.bak',
    '$basePath.corrupt',
    '$basePath.tmp',
  ];
  bool anyLegacyFile = false;
  for (final String path in siblingPaths) {
    if (await File(path).exists()) {
      anyLegacyFile = true;
      break;
    }
  }
  if (!anyLegacyFile) return;

  final Object? decoded = await JsonStore(AtomicFile(basePath)).read();
  if (decoded is Map) {
    for (final MapEntry<Object?, Object?> entry in decoded.entries) {
      final Object? key = entry.key;
      final Object? value = entry.value;
      if (key is String && value is String && value.isNotEmpty) {
        // 任一失败直接抛出：此时尚未删除旧文件，配置仍可读。
        await target.write(key, value);
      }
    }
  } else {
    // 旧文件损坏且无可回退副本：已被 JsonStore 隔离为 `.corrupt`，不放回配置。
    log('旧凭据文件无有效内容，按损坏清理。', name: 'mreader.secure_store');
  }

  // 写入全部成功后才清理。先覆写再删除，降低明文被恢复工具捞出的概率。
  for (final String path in siblingPaths) {
    final File file = File(path);
    try {
      if (await file.exists()) {
        await file.writeAsString('{}', flush: true);
        await file.delete();
      }
    } catch (error) {
      // 清理失败不阻断启动；下次启动会重试。但明文文件可能仍存在，必须记录。
      log('旧凭据文件清理失败（下次重试）：$path $error',
          name: 'mreader.secure_store');
    }
  }
  log('旧凭据已迁移到系统安全存储，明文文件已清理。',
      name: 'mreader.secure_store');
}
