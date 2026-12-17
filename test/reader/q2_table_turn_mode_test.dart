// Q2-B P0 回归：翻页三形态（滑动 / 覆盖 / 无动画）必须出 ReaderTable 网格。
//
// 缺陷形态：`_turnPageWidget`（reader_page.dart）构造 PageContent 时漏传
// `tables`——滚动形态（PagedScroller 路径）过、三翻页形态运行时 ReaderTable
// 数为 0，表格退化文本，README「两形态同源」不实。本用例直接驱动外观面板
// 的翻页 chip 走真实用户路径，任一形态缺网格即红。
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mreader/format/book_source.dart';
import 'package:mreader/library/library_repository.dart';
import 'package:mreader/reader/pagination/paged_turn_body.dart';
import 'package:mreader/reader/progress_store.dart';
import 'package:mreader/reader/reader_page.dart';
import 'package:mreader/reader/reader_table.dart';
import 'package:mreader/reader/reading_prefs_store.dart';

import '../test_config.dart';
import 'reader_harness.dart';

/// 带 3×5 表格章的假书：章 0 = [标题段, 表格段, 表后段]，
/// `tables[1]` 给出行列（与 RustKernelSource 出口同构）。
class _TableBookSource extends FakeBookSource {
  _TableBookSource() : super(paragraphCounts: const <int>[3]);

  static const List<List<String>> rows = <List<String>>[
    <String>['姓名', '科目', '分数'],
    <String>['张三', '数学', '90'],
    <String>['李四', '语文', '85'],
    <String>['王五', '英语', '88'],
    <String>['赵六', '物理', '92'],
  ];

  @override
  Future<ChapterContent> content(int chapterIndex) async {
    if (disposed) return ChapterContent.paragraphs(const <String>[]);
    if (chapterIndex != 0) return super.content(chapterIndex);
    final String tableText =
        rows.map((List<String> r) => r.join('\t')).join('\n');
    return ChapterContent.paragraphs(
      <String>['成绩表', tableText, '表格之后的普通段落。'],
      tables: <int, List<List<String>>>{1: rows},
    );
  }
}

void main() {
  capTestTimeout();

  late Directory tempDir;
  late TestAppPaths paths;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('mreader_q2_turn_');
    paths = TestAppPaths(tempDir);
  });

  tearDown(() {
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  Widget buildApp() => MaterialApp(
        home: ReaderPage(
          source: _TableBookSource(),
          record: fakeRecord(),
          progressStore: ProgressStore(paths),
          repository: fakeRepository(paths),
          readingPrefsStore: ReadingPrefsStore(paths),
        ),
      );

  testWidgets('滚动基线出网格，滑动/覆盖/无动画三形态同样出网格（P0 回归）',
      (WidgetTester tester) async {
    await tester.pumpWidget(buildApp());
    await settle(tester);

    // 滚动形态（默认）：网格在场。
    expect(find.byType(ReaderTable), findsWidgets, reason: '滚动形态应出网格');
    expect(find.text('数学'), findsWidgets, reason: '滚动形态格文本上屏');

    await showChrome(tester);
    await tester.tap(find.byKey(const Key('reader-appearance')));
    await tester.pumpAndSettle();

    for (final String mode in <String>[
      'pageMode-slide',
      'pageMode-cover',
      'pageMode-none',
    ]) {
      await tester.tap(find.byKey(Key(mode)));
      await tester.pumpAndSettle();
      expect(find.byType(PageTurnBody), findsOneWidget,
          reason: '$mode 应进入翻页形态');
      // P0 断言：翻页体的 PageContent（_turnPageWidget）也必须带出网格——
      // 漏传 tables 时这里 ReaderTable 为 0（Offstage 滚动体不计入）。
      expect(find.byType(ReaderTable), findsWidgets,
          reason: '$mode 翻页形态必须出表格网格（P0：PageContent 漏传 tables）');
      expect(find.text('数学'), findsWidgets, reason: '$mode 格文本上屏');
    }
  });
}
