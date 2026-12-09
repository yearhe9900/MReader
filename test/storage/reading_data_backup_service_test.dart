// 本地阅读数据备份（P2）：只备份阅读数据，不备份书籍 / 凭据。
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mreader/platform/app_paths.dart';
import 'package:mreader/storage/reading_data_backup_service.dart';

class _TestAppPaths implements AppPaths {
  _TestAppPaths(this.root);
  final Directory root;

  @override
  Future<Directory> dataDir() async => root;

  @override
  Future<Directory> subDir(String name) async {
    final Directory dir = Directory('${root.path}${Platform.pathSeparator}$name');
    await dir.create(recursive: true);
    return dir;
  }
}

void main() {
  late Directory root;
  late ReadingDataBackupService service;

  setUp(() {
    root = Directory.systemTemp.createTempSync('mreader_backup_');
    service = ReadingDataBackupService(_TestAppPaths(root));
  });

  tearDown(() {
    if (root.existsSync()) root.deleteSync(recursive: true);
  });

  test('导出包含阅读数据，不含书籍 / 凭据 / 缓存', () async {
    File('${root.path}/settings.json').writeAsStringSync('{"themeMode":"dark"}');
    Directory('${root.path}/progress').createSync(recursive: true);
    File('${root.path}/progress/b1.json').writeAsStringSync('{"p":1}');
    Directory('${root.path}/prefs').createSync(recursive: true);
    File('${root.path}/prefs/reading_prefs.json')
        .writeAsStringSync('{"fontSize":18}');
    // 以下均不得进入备份。
    Directory('${root.path}/library').createSync(recursive: true);
    File('${root.path}/library/b1.epub').writeAsBytesSync(<int>[1, 2, 3]);
    File('${root.path}/credentials.json').writeAsStringSync('{"k":"secret"}');
    Directory('${root.path}/kernel_cache').createSync(recursive: true);
    File('${root.path}/kernel_cache/x').writeAsStringSync('cache');

    final Uint8List zip = await service.buildZip();
    final Archive archive = ZipDecoder().decodeBytes(zip);
    final Set<String> names = archive.files.map((ArchiveFile f) => f.name).toSet();
    expect(names, contains('backup_manifest.json'));
    expect(names, contains('settings.json'));
    expect(names, contains('progress/b1.json'));
    expect(names, contains('prefs/reading_prefs.json'));
    expect(names.any((String n) => n.startsWith('library/')), isFalse);
    expect(names, isNot(contains('credentials.json')));
    expect(names.any((String n) => n.startsWith('kernel_cache/')), isFalse);
  });

  test('恢复只写白名单路径，并跳过 zip slip', () async {
    final Archive archive = Archive();
    archive.add(ArchiveFile.string(
      'backup_manifest.json',
      jsonEncode(<String, Object?>{
        'kind': 'mreader-reading-data',
        'version': 1,
      }),
    ));
    archive.add(ArchiveFile.string('progress/b2.json', '{"p":2}'));
    archive.add(ArchiveFile.string('../evil.json', '{}'));
    archive.add(ArchiveFile.string('library/b2.epub', 'book'));
    final Uint8List zip =
        Uint8List.fromList(ZipEncoder().encode(archive));

    final int restored = await service.restoreZip(zip);
    expect(restored, 1);
    expect(File('${root.path}/progress/b2.json').existsSync(), isTrue);
    expect(File('${root.path}/library/b2.epub').existsSync(), isFalse);
    expect(File('${root.parent.path}/evil.json').existsSync(), isFalse);
  });

  test('缺少 manifest 或类型不符时拒绝恢复', () async {
    final Archive archive = Archive();
    archive.add(ArchiveFile.string('progress/a.json', '{}'));
    final Uint8List zip =
        Uint8List.fromList(ZipEncoder().encode(archive));
    await expectLater(service.restoreZip(zip), throwsFormatException);
  });
}
