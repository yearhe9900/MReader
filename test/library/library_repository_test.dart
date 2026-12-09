// `lib/library/library_repository_test.dart`：LibraryRepository 集成测试。
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mreader/library/book_record.dart';
import 'package:mreader/library/import_service.dart';
import 'package:mreader/library/library_repository.dart';
import 'package:mreader/meta/cover_store.dart';
import 'package:mreader/platform/app_paths.dart';

/// 临时目录实现 [AppPaths]，仅用于测试。
class _TestAppPaths implements AppPaths {
  _TestAppPaths(this._root);
  final Directory _root;

  @override
  Future<Directory> dataDir() async => _root;

  @override
  Future<Directory> subDir(String name) async {
    final Directory dir = Directory(
      '${_root.path}${Platform.pathSeparator}$name',
    );
    await dir.create(recursive: true);
    return dir;
  }
}

/// 最简 TXT 内容。
Uint8List _txtBytes([String content = '这是正文内容。']) =>
    Uint8List.fromList(utf8.encode(content));

void main() {
  group('LibraryRepository', () {
    late Directory tempDir;
    late LibraryRepository repo;
    late FileCoverStore coverStore;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('mreader_repo_');
      final AppPaths paths = _TestAppPaths(tempDir);
      coverStore = FileCoverStore(paths);
      repo = LibraryRepository(paths: paths, coverStore: coverStore);
    });

    tearDown(() async {
      // 三层解析缓存与导入预热已下线（2026-10-26，内核唯一实现）：
      // 导入本身同步落盘，删目录前不再有后台写盘任务要等。
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('首次 loadBooks 返回空列表', () async {
      expect(await repo.loadBooks(), isEmpty);
    });

    test('importFile：TXT 导入 → 文件落盘 + 索引更新 + isNew=true', () async {
      final Uint8List bytes = _txtBytes('第一本书的内容。');
      final ImportResult result = await repo.importFile(
        bytes: bytes,
        fileName: '好书.txt',
      );

      expect(result.isNew, isTrue);
      expect(result.record.title, isNotEmpty);
      expect(result.record.format, 'txt');

      // 索引已更新
      final List<BookRecord> books = await repo.loadBooks();
      expect(books, hasLength(1));
      expect(books[0].bookId, result.record.bookId);

      // 副本文件存在
      final File file = File(
        '${tempDir.path}${Platform.pathSeparator}library${Platform.pathSeparator}${result.record.filePath}',
      );
      expect(await file.exists(), isTrue);
    });

    test('LIB-05：同内容二次导入 → isNew=false，索引仍 1 条', () async {
      final Uint8List bytes = _txtBytes('同一本书的内容。');
      final ImportResult first = await repo.importFile(
        bytes: bytes,
        fileName: '好书.txt',
      );
      expect(first.isNew, isTrue);

      final ImportResult second = await repo.importFile(
        bytes: bytes,
        fileName: '好书_副本.txt', // 同名不同名无所谓——内容相同就判重
      );
      expect(second.isNew, isFalse);
      expect(second.record.bookId, first.record.bookId);

      expect(await repo.loadBooks(), hasLength(1));
    });

    test('LIB-05：同名不同内容 → 可共存（两条）', () async {
      final ImportResult a = await repo.importFile(
        bytes: _txtBytes('内容A'),
        fileName: '同名.txt',
      );
      final ImportResult b = await repo.importFile(
        bytes: _txtBytes('内容B'),
        fileName: '同名.txt',
      );
      expect(a.isNew, isTrue);
      expect(b.isNew, isTrue);
      expect(a.record.bookId, isNot(b.record.bookId));

      expect(await repo.loadBooks(), hasLength(2));
    });

    test('LIB-06：deleteBook → 副本删除 + 索引移除', () async {
      final ImportResult result = await repo.importFile(
        bytes: _txtBytes('要删的书。'),
        fileName: '删我.txt',
      );
      expect(await repo.loadBooks(), hasLength(1));

      // 记下副本路径
      final File file = File(
        '${tempDir.path}${Platform.pathSeparator}library${Platform.pathSeparator}${result.record.filePath}',
      );
      expect(await file.exists(), isTrue);

      // 删除
      await repo.deleteBook(result.record);

      // 索引清空
      expect(await repo.loadBooks(), isEmpty);
      // 副本文件已删
      expect(await file.exists(), isFalse);
    });

    test('LIB-06：删一本书不影响其余书', () async {
      final ImportResult a = await repo.importFile(
        bytes: _txtBytes('书A'),
        fileName: 'a.txt',
      );
      final ImportResult b = await repo.importFile(
        bytes: _txtBytes('书B'),
        fileName: 'b.txt',
      );
      expect(await repo.loadBooks(), hasLength(2));

      await repo.deleteBook(a.record);

      final List<BookRecord> remaining = await repo.loadBooks();
      expect(remaining, hasLength(1));
      expect(remaining[0].bookId, b.record.bookId);
    });

    test('LIB-06：删书后副本不残留（三层解析缓存已下线，目录不得再生）', () async {
      final ImportResult result = await repo.importFile(
        bytes: _txtBytes('刚导入就删的书。'),
        fileName: '秒删.txt',
      );
      await repo.deleteBook(result.record);

      // library/ 副本必须消失（LIB-06 ①）。
      final File bookFile = await repo.bookFile(result.record);
      expect(await bookFile.exists(), isFalse);

      // 三层缓存（outline / chapters / structure）已随纯 Dart 源下线：这些
      // 目录**不该再出现**；出现即说明有人把已删的基建接了回来。
      for (final String sub in <String>['outline', 'chapters', 'structure']) {
        final Directory dir = Directory(
          '${tempDir.path}${Platform.pathSeparator}$sub',
        );
        expect(await dir.exists(), isFalse,
            reason: '$sub/ 属已下线的解析缓存目录，不应再生');
      }
    });

    test('scheduleMarkRead 合并待回写，flush 一次写索引', () async {
      final ImportResult result = await repo.importFile(
        bytes: _txtBytes('进度合并测试'),
        fileName: '进度.txt',
      );
      for (int i = 1; i <= 7; i++) {
        repo.scheduleMarkRead(
          result.record.bookId,
          lastReadAt: i,
          readProgress: i / 10,
        );
      }
      // 未到 8 次：索引仍是旧值（进度文件由 ReaderPage 另行即时保存）。
      expect((await repo.loadBooks()).single.readProgress, isNull);

      repo.scheduleMarkRead(
        result.record.bookId,
        lastReadAt: 8,
        readProgress: 0.8,
      );
      await repo.flushReadingState(); // 共享在途 flush（第 8 次已自动触发）
      final BookRecord saved = (await repo.loadBooks()).single;
      expect(saved.lastReadAt, 8);
      expect(saved.readProgress, 0.8);
    });

    test('importFiles：批量新增 + 判重 + 单本失败不中断整批', () async {
      final File f1 = File('${tempDir.path}${Platform.pathSeparator}a.txt')
        ..writeAsStringSync('第一本');
      final File f2 = File('${tempDir.path}${Platform.pathSeparator}b.txt')
        ..writeAsStringSync('第二本');
      final ImportBatchResult result = await repo.importFiles(
        <ImportFileInput>[
          ImportFileInput(fileName: 'a.txt', path: f1.path),
          ImportFileInput(fileName: 'b.txt', path: f2.path),
          const ImportFileInput(fileName: 'missing.txt', path: '/不存在/nope.txt'),
          ImportFileInput(fileName: 'a-dup.txt', path: f1.path),
        ],
      );
      expect(result.successCount, 2);
      expect(result.duplicateCount, 1);
      expect(result.failureCount, 1);
      expect(result.cancelled, isFalse);
      expect(await repo.loadBooks(), hasLength(2));
      // 失败条目的错误是面向用户的中文，不带 Dart 异常栈。
      expect(result.items[2].error, '未能读取文件内容');
    });

    test('importFiles：取消后不再开始下一本，已成功的仍落索引', () async {
      final List<File> files = <File>[
        for (int i = 0; i < 3; i++)
          File('${tempDir.path}${Platform.pathSeparator}c$i.txt')
            ..writeAsStringSync('第 $i 本'),
      ];
      int done = 0;
      final ImportBatchResult result = await repo.importFiles(
        <ImportFileInput>[
          for (final File f in files)
            ImportFileInput(fileName: f.uri.pathSegments.last, path: f.path),
        ],
        onProgress: (int d, int total, String name) {
          done = d;
        },
        isCancelled: () => done >= 1,
      );
      expect(result.cancelled, isTrue);
      expect(result.successCount, 1);
      expect(await repo.loadBooks(), hasLength(1));
    });

    test('purgeOrphans：孤儿封面被清理', () async {
      // 导入一本 TXT（NoCover → 无封面文件）
      await repo.importFile(
        bytes: _txtBytes('没有封面的书'),
        fileName: '无封面.txt',
      );

      // 手动放一个孤儿封面文件到 covers/
      final Directory realCovers = Directory(
        '${tempDir.path}${Platform.pathSeparator}covers',
      );
      await realCovers.create(recursive: true);
      final File orphan = File(
        '${realCovers.path}${Platform.pathSeparator}orphan.cover.jpg',
      );
      await orphan.writeAsBytes(<int>[0xFF, 0xD8, 0xFF], flush: true);
      expect(await orphan.exists(), isTrue);

      // purgeOrphans 应删除它（不在 index 引用集合中）
      final int removed = await repo.purgeOrphans();
      expect(removed, greaterThanOrEqualTo(1));
      expect(await orphan.exists(), isFalse);
    });
  });
}
