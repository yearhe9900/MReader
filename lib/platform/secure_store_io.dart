// 凭据的**降级**实现（PRD `DATA-02` ③）。
//
// 定位：生产路径优先使用 `FlutterSecureStore`（系统 Keychain / Keystore /
// 系统凭据库 / libsecret，见 `flutter_secure_store.dart`）。本文件只在平台能力
// 不可用（Linux 无 libsecret、Keychain 权限缺失等）或测试中作为回落；按
// `DATA-02` ③「明确标注为明文存储并告知用户」，由 [isSecure] / [securityNotice]
// 暴露给 UI。
//
// ⚠️ 安全提醒：本实现为**明文存储**。严禁把凭据内容写入任何日志——本文件内不做任何
// print / debugPrint，异常信息也不携带凭据值。
import 'dart:io';

import '../storage/atomic_file.dart';
import '../storage/json_store.dart';
import 'secure_store.dart';

/// 文件降级实现：把凭据集合以明文 JSON 存于应用私有目录。
///
/// 底层复用 [JsonStore] → [AtomicFile]，因此凭据文件的写入同样满足 `DATA-01`
/// 的原子写入与损坏回退语义。
class FileSecureStore implements SecureStore {
  /// 默认凭据文件名（迁移逻辑与测试共用同一事实源）。
  static const String defaultFileName = 'credentials.json';

  /// 用应用数据目录下的一个 JSON 文件承载「键 → 凭据」映射。
  FileSecureStore({
    required Directory directory,
    String fileName = defaultFileName,
  }) : _store = JsonStore(
          AtomicFile('${directory.path}${Platform.pathSeparator}$fileName'),
        );

  final JsonStore _store;

  @override
  bool get isSecure => false;

  @override
  String get securityNotice =>
      '当前平台未接入系统安全存储，AI 密钥与在线朗读密钥将以明文保存在本机应用私有目录。'
      '请勿在共享设备上保存敏感凭据。';

  @override
  Future<String?> read(String key) async {
    final Map<String, String> all = await _readAll();
    return all[key];
  }

  @override
  Future<void> write(String key, String value) async {
    final Map<String, String> all = await _readAll();
    if (all[key] == value) {
      return; // 值未变化，避免无谓写盘。
    }
    all[key] = value;
    await _writeAll(all);
  }

  @override
  Future<void> delete(String key) async {
    final Map<String, String> all = await _readAll();
    if (!all.containsKey(key)) {
      return; // 键不存在，幂等返回。
    }
    all.remove(key);
    await _writeAll(all);
    // 明文降级实现的特殊处置：`AtomicFile` 写入会把旧文件轮转为 `.bak`，
    // 被删除的密钥会留在备份里。删除凭据后立即清理 `.bak` / `.corrupt` / `.tmp`。
    await _deleteSiblings();
  }

  @override
  Future<bool> containsKey(String key) async {
    final Map<String, String> all = await _readAll();
    return all.containsKey(key);
  }

  /// 清理凭据文件的备份 / 隔离 / 临时兄弟文件（只用于明文降级实现）。
  Future<void> _deleteSiblings() async {
    final AtomicFile file = _store.atomicFile;
    for (final String path in <String>[
      file.backupPath,
      file.corruptPath,
      file.tempPath,
    ]) {
      try {
        final File sibling = File(path);
        if (await sibling.exists()) {
          await sibling.delete();
        }
      } catch (_) {
        // 清理失败不阻断删除语义；下次启动安全存储迁移会再次处理。
      }
    }
  }

  /// 读取全部凭据；文件缺失 / 损坏时返回空映射（回退逻辑由 [JsonStore] 处理）。
  Future<Map<String, String>> _readAll() async {
    final Object? decoded = await _store.read();
    if (decoded is! Map) {
      return <String, String>{};
    }
    final Map<String, String> result = <String, String>{};
    decoded.forEach((Object? key, Object? value) {
      if (key is String && value is String) {
        result[key] = value;
      }
    });
    return result;
  }

  Future<void> _writeAll(Map<String, String> all) =>
      _store.write(all);
}
