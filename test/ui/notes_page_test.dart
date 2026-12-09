// 笔记页（底栏 tab）widget 测试。
//
// 覆盖点：
//   ① 无书签 → 统一空态（图标 + 「还没有书签」）；
//   ② 有书签 → 统计卡（「N 条 / 分布在 M 本书中」）+ 按书卡（书名 / 条数）；
//   ③ 点按书卡 → 推入单书笔记页（「共 N 条书签」+ 书签行「第 N 章 · X%」）；
//   ④ 点书签行 → 回调带出 (书 + 书签)，即「回原文」的落点参数；
//   ⑤ 宽屏（>600）→ 左右分栏，点另一本书换右栏（不推页）。
//
// 数据源全部造假：`LibraryRepository.loadBooks` 与 `BookmarkStore.load` 覆写，
// 不读盘、不依赖 Rust 内核（本页只有书签聚合，不解析书内容）。
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mreader/library/book_record.dart';
import 'package:mreader/library/library_repository.dart';
import 'package:mreader/meta/cover_store.dart';
import 'package:mreader/model/book_meta.dart';
import 'package:mreader/platform/app_paths.dart';
import 'package:mreader/reader/bookmark.dart';
import 'package:mreader/reader/bookmark_store.dart';
import 'package:mreader/stats/stats_service.dart';
import 'package:mreader/ui/notes_page.dart';

import '../reader/reader_harness.dart' show TestAppPaths;
import '../test_config.dart';

/// 固定书单的仓库（只覆写 [loadBooks]）。
class _BooksRepo extends LibraryRepository {
  _BooksRepo(AppPaths paths, this.books)
    : super(paths: paths, coverStore: FileCoverStore(paths));

  final List<BookRecord> books;

  @override
  Future<List<BookRecord>> loadBooks() async => books;
}

/// 内存书签存储（只覆写 [load]，不落盘）。
class _MemoryBookmarkStore extends BookmarkStore {
  // `BookmarkStore` 的构造参数是私有的（`_paths`），无法用 super 形参。
  // ignore: use_super_parameters
  _MemoryBookmarkStore(AppPaths paths, this.byBook) : super(paths);

  final Map<String, List<Bookmark>> byBook;

  @override
  Future<List<Bookmark>> load(String bookId) async =>
      byBook[bookId] ?? const <Bookmark>[];
}

void main() {
  capTestTimeout();

  const BookRecord bookA = BookRecord(
    bookId: 'bookA',
    fileName: 'a.epub',
    filePath: 'bookA.epub',
    title: '书甲',
    author: '作者甲',
    format: 'epub',
    cover: NoCover(),
    importedAt: 1,
    readProgress: 0.42,
  );
  const BookRecord bookB = BookRecord(
    bookId: 'bookB',
    fileName: 'b.epub',
    filePath: 'bookB.epub',
    title: '书乙',
    author: '作者乙',
    format: 'epub',
    cover: NoCover(),
    importedAt: 2,
  );

  Bookmark mark(
    String bookId,
    int chapterIndex,
    double chapterPos,
    String chapterTitle,
    int createdAt,
  ) => Bookmark(
    bookId: bookId,
    chapterHref: 'h$chapterIndex',
    chapterIndex: chapterIndex,
    chapterPos: chapterPos,
    chapterTitle: chapterTitle,
    createdAt: createdAt,
  );

  group('笔记页', () {
    late Directory tempDir;
    late TestAppPaths paths;
    late StatsService stats;

    setUp(() async {
      tempDir = Directory.systemTemp.createTempSync('mreader_notes_ui_');
      paths = TestAppPaths(tempDir);
      stats = StatsService(paths);
      // 先载入：页面 initState 里就不会再触发真读盘（FakeAsync 区不推进真 IO）。
      await stats.load();
    });

    tearDown(() {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    Widget buildApp({
      required List<BookRecord> books,
      required Map<String, List<Bookmark>> marks,
      required List<({String bookId, Bookmark? bookmark})> opened,
      Key? pageKey,
    }) {
      final _BooksRepo repo = _BooksRepo(paths, books);
      return MaterialApp(
        home: NotesPage(
          key: pageKey,
          repository: repo,
          coverStore: FileCoverStore(paths),
          statsService: stats,
          bookmarkStore: _MemoryBookmarkStore(paths, marks),
          onOpenBook: (BookRecord record, Bookmark? bookmark) async {
            opened.add((bookId: record.bookId, bookmark: bookmark));
          },
        ),
      );
    }

    testWidgets('① 没有书签 → 空态', (WidgetTester tester) async {
      final List<({String bookId, Bookmark? bookmark})> opened =
          <({String bookId, Bookmark? bookmark})>[];
      await tester.pumpWidget(
        buildApp(
          books: const <BookRecord>[bookA, bookB],
          marks: const <String, List<Bookmark>>{},
          opened: opened,
        ),
      );
      await tester.pump();
      await tester.pump();

      expect(find.text('还没有书签'), findsOneWidget);
      expect(find.text('书签总数'), findsNothing);
    });

    testWidgets('② 统计卡与按书卡', (WidgetTester tester) async {
      final List<({String bookId, Bookmark? bookmark})> opened =
          <({String bookId, Bookmark? bookmark})>[];
      await tester.pumpWidget(
        buildApp(
          books: const <BookRecord>[bookA, bookB],
          marks: <String, List<Bookmark>>{
            'bookA': <Bookmark>[
              mark('bookA', 0, 0.5, '引言', 2000),
              mark('bookA', 2, 0.2, '第三章', 1000),
            ],
            'bookB': <Bookmark>[mark('bookB', 1, 0.1, '第二节', 3000)],
          },
          opened: opened,
        ),
      );
      await tester.pump();
      await tester.pump();

      expect(find.text('3 条'), findsOneWidget);
      expect(find.text('分布在 2 本书中'), findsOneWidget);
      // 书名出现两次：默认封面上的小字 + 卡片主标题（这里只关心主标题）。
      expect(find.text('书甲'), findsWidgets);
      expect(find.text('书乙'), findsWidgets);
      expect(find.text('2 条书签'), findsOneWidget);
      expect(find.text('1 条书签'), findsOneWidget);
      // 已读百分比取 `BookRecord.readProgress`（缺省 0%）。
      expect(find.text('42%'), findsOneWidget);
      expect(find.text('0%'), findsOneWidget);
      // 最近一条：bookB 的那条时间最大，排在书甲之前（只看卡片主标题的字号）。
      final List<String> order = tester
          .widgetList<Text>(find.byType(Text))
          .where((Text t) => t.style?.fontSize == 16)
          .map((Text t) => t.data ?? '')
          .toList();
      expect(order.indexOf('书乙') < order.indexOf('书甲'), isTrue);
    });

    testWidgets('③④ 点书卡进单书页，点书签行回原文', (WidgetTester tester) async {
      final List<({String bookId, Bookmark? bookmark})> opened =
          <({String bookId, Bookmark? bookmark})>[];
      await tester.pumpWidget(
        buildApp(
          books: const <BookRecord>[bookA, bookB],
          marks: <String, List<Bookmark>>{
            'bookA': <Bookmark>[
              mark('bookA', 0, 0.5, '引言', 2000),
              mark('bookA', 2, 0.2, '第三章', 1000),
            ],
          },
          opened: opened,
        ),
      );
      await tester.pump();
      await tester.pump();

      await tester.tap(find.byKey(const ValueKey<String>('notes-book-bookA')));
      await tester.pumpAndSettle();

      expect(find.text('共 2 条书签'), findsOneWidget);
      expect(find.text('引言'), findsOneWidget);
      expect(find.text('第 1 章 · 50%'), findsOneWidget);
      expect(find.text('第三章'), findsOneWidget);
      expect(find.text('第 3 章 · 20%'), findsOneWidget);

      // 点「引言」→ 回原文（回调带出的书签就是那一条）。
      await tester.tap(find.text('引言'));
      await tester.pump();

      expect(opened, hasLength(1));
      expect(opened.single.bookId, 'bookA');
      expect(opened.single.bookmark?.chapterHref, 'h0');
      expect(opened.single.bookmark?.chapterPos, 0.5);
    });

    testWidgets('⑤ 宽屏左右分栏：点另一本书换右栏', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1000, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final List<({String bookId, Bookmark? bookmark})> opened =
          <({String bookId, Bookmark? bookmark})>[];
      await tester.pumpWidget(
        buildApp(
          books: const <BookRecord>[bookA, bookB],
          marks: <String, List<Bookmark>>{
            'bookA': <Bookmark>[mark('bookA', 2, 0.2, '第三章', 1000)],
            'bookB': <Bookmark>[mark('bookB', 1, 0.1, '第二节', 3000)],
          },
          opened: opened,
        ),
      );
      await tester.pump();
      await tester.pump();

      // 右栏默认显示「最近一条时间最大」的那本（书乙）。
      expect(find.text('共 1 条书签'), findsOneWidget);
      expect(find.text('第二节'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey<String>('notes-book-bookA')));
      await tester.pump();

      // 换右栏（不推页）：书甲的书签出现，书乙的不在了。
      expect(find.text('第三章'), findsOneWidget);
      expect(find.text('第二节'), findsNothing);
    });
  });
}
