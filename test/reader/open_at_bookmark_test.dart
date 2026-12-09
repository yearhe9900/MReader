// 笔记页「回原文」的阅读侧契约：`ReaderPage.initialBookmark` 参与**开书初始定位**。
//
// 笔记页点一条书签 → `ShelfPageState.openReader(record, at: bookmark)` →
// `ReaderPage(initialBookmark: …)`。本文件钉住阅读页这一端：带书签开书时首帧
// 就落在该章（而不是先按上次进度恢复、再跳一次），且 href 匹配不到时回退
// `chapterIndex` 并 clamp。
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mreader/library/library_repository.dart';
import 'package:mreader/reader/bookmark.dart';
import 'package:mreader/reader/progress_store.dart';
import 'package:mreader/reader/reader_page.dart';

import 'reader_harness.dart';
import '../test_config.dart';

void main() {
  capTestTimeout();

  group('笔记页回原文：initialBookmark', () {
    late Directory tempDir;
    late TestAppPaths paths;
    late ProgressStore progressStore;
    late LibraryRepository repo;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('mreader_open_at_bm_');
      paths = TestAppPaths(tempDir);
      progressStore = ProgressStore(paths);
      repo = fakeRepository(paths);
    });

    tearDown(() {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    Widget buildApp({Bookmark? initialBookmark}) => MaterialApp(
      home: ReaderPage(
        source: FakeBookSource(),
        record: fakeRecord(),
        progressStore: progressStore,
        repository: repo,
        initialBookmark: initialBookmark,
      ),
    );

    Bookmark bookmarkAt(
      int chapterIndex, {
      String href = '',
      String title = '第三章',
    }) => Bookmark(
      bookId: 'testbook01',
      chapterHref: href.isEmpty ? 'h$chapterIndex' : href,
      chapterIndex: chapterIndex,
      chapterPos: 0.0,
      chapterTitle: title,
      createdAt: 1,
    );

    testWidgets('带书签开书 → 首帧就落在第三章', (WidgetTester tester) async {
      await tester.pumpWidget(buildApp(initialBookmark: bookmarkAt(2)));
      await settle(tester);

      // `chapterHeading` 排除底部读数里的同名文本（见 harness 注）。分页窗口会
      // 预载相邻章，故只断言目标章在正文里，不做「别的章不存在」的反向断言。
      expect(chapterHeading('第三章'), findsOneWidget);
    });

    testWidgets('href 匹配不到 → 回退 chapterIndex 并 clamp', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        buildApp(
          // 章表重排过（href 认不出来）+ 越界索引：回退到最后一章，不崩。
          initialBookmark: bookmarkAt(99, href: 'gone'),
        ),
      );
      await settle(tester);

      expect(chapterHeading('第三章'), findsOneWidget);
    });

    testWidgets('不带书签 → 仍从书首开始（行为不变）', (WidgetTester tester) async {
      await tester.pumpWidget(buildApp());
      await settle(tester);

      expect(chapterHeading('第一章'), findsOneWidget);
    });
  });
}
