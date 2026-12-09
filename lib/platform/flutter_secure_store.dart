// 系统安全存储实现（`DATA-02`）。
//
// 这是 `SecureStore` 的**生产实现**，全仓唯一直接 import
// `flutter_secure_storage` 的文件（与 PDF / RAR 注入缝同一纪律）。业务层仍只依赖
// `SecureStore` 抽象，不感知具体插件；测试可注入 [FileSecureStore] 或假实现。
//
// 平台落点：
//   · Android：Keystore（RSA-OAEP 包裹 AES-GCM，插件 11.x 默认）；
//   · iOS / macOS：Keychain。macOS 关闭 data protection keychain，避免要求
//     `keychain-access-groups` 与 provisioning profile；iOS 使用
//     `first_unlock_this_device`，不进入 iCloud 钥匙串同步；
//   · Windows：Windows 凭据存储；
//   · Linux：libsecret / Secret Service（系统未安装时由工厂回落文件实现并明确标注）。
//
// **不得**把凭据内容写入日志：本文件不对 key / value 做任何 print / debugPrint。
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'secure_store.dart';

/// 系统安全存储实现（Keychain / Keystore / DPAPI / libsecret）。
class FlutterSecureStore implements SecureStore {
  /// 用插件默认平台实现构造；测试可注入自定义 [storage]。
  FlutterSecureStore({FlutterSecureStorage? storage})
      : _storage = storage ??
            FlutterSecureStorage(
              aOptions: const AndroidOptions(),
              // `first_unlock_this_device`：设备首次解锁后可读，且**不随 iCloud
              // 钥匙串同步**（符合 `DATA-02` ③「不进备份」）。
              iOptions: const IOSOptions(
                accessibility: KeychainAccessibility.first_unlock_this_device,
              ),
              // macOS 关闭 data protection keychain：免 `keychain-access-groups`
              // 与 provisioning profile，仍使用系统 Keychain 加密存储。
              mOptions: Platform.isMacOS
                  ? const MacOsOptions(
                      accessibility:
                          KeychainAccessibility.first_unlock_this_device,
                      usesDataProtectionKeychain: false,
                    )
                  : MacOsOptions.defaultOptions,
            );

  final FlutterSecureStorage _storage;

  /// 探针键（写入后立即读回并删除），用于工厂判断平台能力是否真正可用。
  static const String probeKey = '__mreader_secure_probe__';

  @override
  bool get isSecure => true;

  @override
  String get securityNotice =>
      '凭据保存在系统安全存储（Keychain / Keystore / 系统凭据库）中，不进配置 JSON、不进日志。';

  @override
  Future<String?> read(String key) => _storage.read(key: key);

  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);

  @override
  Future<void> delete(String key) => _storage.delete(key: key);

  @override
  Future<bool> containsKey(String key) => _storage.containsKey(key: key);

  /// 读回校验：写入一个临时值 → 读回一致 → 删除。
  ///
  /// 某些平台（Linux 无 libsecret、macOS 权限缺失）插件会「写入不报错但读不到」，
  /// 只判「写成功」不够；只有读回一致才认定为安全存储可用。
  Future<void> probe() async {
    final String value = DateTime.now().microsecondsSinceEpoch.toString();
    String? readBack;
    try {
      await _storage.write(key: probeKey, value: value);
      readBack = await _storage.read(key: probeKey);
    } finally {
      // 探针键无论读写成败都尝试删除；失败不掩盖原始异常。
      try {
        await _storage.delete(key: probeKey);
      } catch (_) {}
    }
    if (readBack != value) {
      throw const SecureStoreUnavailable('安全存储读写校验失败');
    }
  }
}

/// 平台安全存储不可用（工厂据此回落明文文件实现）。
class SecureStoreUnavailable implements Exception {
  const SecureStoreUnavailable(this.message);

  final String message;

  @override
  String toString() => 'SecureStoreUnavailable: $message';
}
