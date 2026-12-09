// 笔记页书签聚合（P2）：跨书读取 + 点击回调。
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mreader/platform/app_paths.dart';
import 'package:mreader/reader/bookmark.dart';
import 'package:mreader/reader/bookmark_store.dart';
import 'package:mreader/ui/glass_runtime.dart';
import 'package:mreader/ui/notes_page.dart';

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
  setUp(GlassRuntime.resetForTest);
  tearDown(GlassRuntime.resetForTest);

  testWidgets('跨书书签按时间倒序展示，点击回传书签', (WidgetTester tester) async {
    final Directory dir = Directory.systemTemp.createTempSync('mreader_notes_ui_');
    addTearDown(() {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });
    final BookmarkStore store = BookmarkStore(_TestAppPaths(dir));
    await tester.runAsync(() async {
      await store.save('bookA', <Bookmark>[
        Bookmark(
          bookId: 'bookA',
          chapterHref: 'h1',
          chapterIndex: 0,
          chapterPos: 0.2,
          chapterTitle: '第一章',
          createdAt: 1,
        ),
      ]);
      await store.save('bookB', <Bookmark>[
        Bookmark(
          bookId: 'bookB',
          chapterHref: 'h2',
          chapterIndex: 1,
          chapterPos: 0.6,
          chapterTitle: '第二章',
          createdAt: 2,
        ),
      ]);
    });

    Bookmark? opened;
    await tester.pumpWidget(MaterialApp(
      home: NotesPage(
        bookmarkStore: store,
        onOpenBookmark: (Bookmark b) async => opened = b,
      ),
    ));
    await tester.runAsync(
      () => tester
          .state<NotesPageState>(find.byType(NotesPage))
          .reload(),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('书签'), findsOneWidget);
    expect(find.text('第二章'), findsOneWidget);
    expect(find.text('第一章'), findsOneWidget);
    // 时间倒序：第二章在第一章之前。
    expect(
      tester.getTopLeft(find.text('第二章')).dy,
      lessThan(tester.getTopLeft(find.text('第一章')).dy),
    );

    await tester.tap(find.text('第二章'));
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
    expect(opened?.bookId, 'bookB');
  });
}
