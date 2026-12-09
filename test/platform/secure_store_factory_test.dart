// 旧明文凭据 → 系统安全存储迁移（`DATA-02`）。
//
// 只测纯 Dart 迁移逻辑（用内存假安全存储）；真实 Keychain / Keystore 由平台
// 集成测试覆盖。重点：
//   · 值逐个写入后才清理明文与 `.bak` / `.corrupt` / `.tmp`；
//   · 目标是非安全存储（文件实现）时**不迁移**，避免写回原文件后删除；
//   · 写入失败时旧文件保持可读，允许启动层回落。
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mreader/platform/secure_store.dart';
import 'package:mreader/platform/secure_store_factory.dart';
import 'package:mreader/platform/secure_store_io.dart';

class _FakeSecureStore implements SecureStore {
  _FakeSecureStore({this.failOnWrite = false});

  final bool failOnWrite;
  final Map<String, String> values = <String, String>{};

  @override
  bool get isSecure => true;

  @override
  String get securityNotice => 'fake secure';

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async {
    if (failOnWrite) throw StateError('write failed');
    values[key] = value;
  }

  @override
  Future<void> delete(String key) async => values.remove(key);

  @override
  Future<bool> containsKey(String key) async => values.containsKey(key);
}

void main() {
  late Directory dir;
  late String basePath;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('mreader_secure_migration_');
    basePath =
        '${dir.path}${Platform.pathSeparator}${FileSecureStore.defaultFileName}';
  });

  tearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  test('迁移全部键后删除明文主文件与所有兄弟文件', () async {
    File(basePath).writeAsStringSync(
      '{"ai.key.a":"sk-a","ai.key.b":"sk-b"}',
    );
    File('$basePath.bak').writeAsStringSync('{"ai.key.a":"old"}');
    File('$basePath.corrupt').writeAsStringSync('{"ai.key.a":"broken"}');
    File('$basePath.tmp').writeAsStringSync('{"ai.key.a":"tmp"}');

    final _FakeSecureStore secure = _FakeSecureStore();
    await migrateLegacyCredentials(dataDir: dir, target: secure);

    expect(secure.values, <String, String>{
      'ai.key.a': 'sk-a',
      'ai.key.b': 'sk-b',
    });
    for (final String suffix in <String>[
      '',
      '.bak',
      '.corrupt',
      '.tmp',
    ]) {
      expect(File('$basePath$suffix').existsSync(), isFalse,
          reason: '明文文件 $suffix 必须清理');
    }
  });

  test('幂等：重复迁移不报错、不产生重复写入', () async {
    File(basePath).writeAsStringSync('{"k":"v"}');
    final _FakeSecureStore secure = _FakeSecureStore();
    await migrateLegacyCredentials(dataDir: dir, target: secure);
    await migrateLegacyCredentials(dataDir: dir, target: secure);
    expect(secure.values, <String, String>{'k': 'v'});
  });

  test('目标是明文文件实现时绝不迁移（否则会写回后删除）', () async {
    File(basePath).writeAsStringSync('{"k":"v"}');
    final FileSecureStore target = FileSecureStore(directory: dir);
    await migrateLegacyCredentials(dataDir: dir, target: target);
    expect(File(basePath).existsSync(), isTrue);
    expect(await target.read('k'), 'v');
  });

  test('写入失败时保留旧文件，启动层可回落', () async {
    File(basePath).writeAsStringSync('{"k":"v"}');
    final _FakeSecureStore secure = _FakeSecureStore(failOnWrite: true);
    await expectLater(
      migrateLegacyCredentials(dataDir: dir, target: secure),
      throwsStateError,
    );
    expect(File(basePath).existsSync(), isTrue,
        reason: '迁移失败时旧凭据必须仍可读');
  });

  test('明文实现删除密钥时清理 .bak，避免旧密钥残留', () async {
    final FileSecureStore store = FileSecureStore(directory: dir);
    await store.write('k', 'first');
    await store.write('k', 'second'); // 首次写入后产生 .bak
    expect(File('$basePath.bak').existsSync(), isTrue,
        reason: '前提：AtomicFile 写入会轮转备份');
    await store.delete('k');
    expect(await store.read('k'), isNull);
    expect(File('$basePath.bak').existsSync(), isFalse,
        reason: '删除凭据后不得把旧密钥留在备份里');
  });
}
