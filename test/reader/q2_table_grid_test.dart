// Q2-B 表格进分页管线的三类验收：
//   1. 量测-渲染行高对拍（ReaderTable.measureRowHeights == widget 实测行高，
//      多宽度/多缩放/含换行与空格——漂移即红，改几何必须两处同改）；
//   2. measureParagraphs 表格分支（每行一条 MeasuredLine、行高同源、行尾
//      paragraphEnd 防回拉、字符区间覆盖原文拼接）；
//   3. PageContent 实际出 3×5 网格（滚动/翻页同源的渲染面）+ 切页行对齐
//      （页边界只落行间，长表跨页不劈行）。
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mreader/reader/pagination/page_breaker.dart';
import 'package:mreader/reader/pagination/page_paginator.dart';
import 'package:mreader/reader/pagination/page_renderer.dart';
import 'package:mreader/reader/reader_table.dart';

List<List<String>> rows3x5() => <List<String>>[
      <String>['姓名', '科目', '分数'],
      <String>['张三', '数学', '90'],
      <String>['李四', '语文', '85'],
      <String>['王五', '英语', '88'],
      <String>['赵六', '物理', '92'],
    ];

Future<double> pumpTable(
  WidgetTester tester,
  List<List<String>> rows,
  double width,
  TextStyle style,
  double textScale,
) async {
  await tester.pumpWidget(
    MediaQuery(
      data: MediaQueryData(size: Size(width, 800))
          .copyWith(textScaler: TextScaler.linear(textScale)),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: width,
            child: ReaderTable(rows: rows, style: style),
          ),
        ),
      ),
    ),
  );
  return tester.getRect(find.byType(ReaderTable)).height;
}

void main() {
  const TextStyle style = TextStyle(fontSize: 14, color: Color(0xFF000000));

  group('量测-渲染行高对拍', () {
    for (final double width in <double>[400, 360, 300]) {
      for (final double scale in <double>[1.0, 1.5]) {
        testWidgets('3x5 单行格 w=$width scale=$scale', (WidgetTester tester) async {
          final List<List<String>> rows = rows3x5();
          final List<double> measured = ReaderTable.measureRowHeights(
            rows: rows,
            pageWidth: width,
            style: style,
            textScaleFactor: scale,
          );
          expect(measured.length, 5);

          final double widgetHeight =
              await pumpTable(tester, rows, width, style, scale);
          expect(
            widgetHeight,
            closeTo(measured.reduce((double a, double b) => a + b) +
                ReaderTable.kBorderWidth * 2,
                0.01),
            reason: 'widget 总高 = Σ行高 + 外框（宽=$width scale=$scale）',
          );

          // 单行格：每格高等于其行高（中线对齐下等高格填满行）。
          final Finder cells = find.byType(Container);
          final List<Rect> rects = <Rect>[
            for (int i = 1; i < cells.evaluate().length; i++)
              tester.getRect(cells.at(i)),
          ];
          // 按 top 分组取行高（首格 = 外层容器，跳过）。
          final Map<double, double> byTop = <double, double>{};
          for (final Rect r in rects) {
            byTop[r.top] = math.max(byTop[r.top] ?? 0, r.height);
          }
          final List<double> actual = byTop.values.toList()
            ..sort((double a, double b) => a.compareTo(b));
          // tops 升序即行序（渲染顺序），重排：
          final List<double> actualOrdered = <double>[
            for (final double top in byTop.keys.toList()
              ..sort((double a, double b) => a.compareTo(b)))
              byTop[top]!,
          ];
          expect(actual.length, measured.length, reason: '行数一致');
          for (int r = 0; r < measured.length; r++) {
            expect(
              actualOrdered[r],
              closeTo(measured[r], 0.01),
              reason: '第 $r 行高 量测=${measured[r]} 渲染=${actualOrdered[r]}'
                  '（宽=$width scale=$scale）',
            );
          }
          expect(actual, isNotEmpty);
        });
      }
    }

    testWidgets('多行换行格 + 空格 + 参差行：总高对拍', (WidgetTester tester) async {
      final List<List<String>> rows = <List<String>>[
        <String>['很长的单元格内容需要换行测试一二三四五六七八', 'b'],
        <String>['', '第二行'],
        <String>['c', 'd', 'e'], // 参差：3 列
      ];
      const double width = 320;
      final List<double> measured = ReaderTable.measureRowHeights(
        rows: rows,
        pageWidth: width,
        style: style,
        textScaleFactor: 1.0,
      );
      expect(measured.length, 3);
      final double widgetHeight = await pumpTable(tester, rows, width, style, 1.0);
      expect(
        widgetHeight,
        closeTo(measured.reduce((double a, double b) => a + b) +
                ReaderTable.kBorderWidth * 2,
            0.01),
        reason: '换行/空格/参差列的总高也必须对上（宽度公式错了这里必红）',
      );
    });

    testWidgets('格内图片标记剥离后量测（与渲染同剥）', (WidgetTester tester) async {
      final List<List<String>> rows = <List<String>>[
        <String>['\x00IMG:a.png\x00图注'],
      ];
      final List<double> withMarker = ReaderTable.measureRowHeights(
        rows: rows,
        pageWidth: 400,
        style: style,
        textScaleFactor: 1.0,
      );
      final List<double> plain = ReaderTable.measureRowHeights(
        rows: <List<String>>[
          <String>['图注'],
        ],
        pageWidth: 400,
        style: style,
        textScaleFactor: 1.0,
      );
      expect(withMarker.single, closeTo(plain.single, 0.01));
      final double widgetHeight = await pumpTable(tester, rows, 400, style, 1.0);
      expect(
        widgetHeight,
        closeTo(plain.single + ReaderTable.kBorderWidth * 2, 0.01),
      );
    });
  });

  group('measureParagraphs 表格分支', () {
    const PaginationConfig config = PaginationConfig(
      pageWidth: 400,
      pageHeight: 700,
      textStyle: style,
    );

    test('每行一条 MeasuredLine、行高同源、行尾 paragraphEnd', () {
      final List<List<String>> rows = rows3x5();
      final String raw = rows
          .map((List<String> r) => r.join('\t'))
          .join('\n');
      final List<MeasuredLine> lines = PagePaginator.measureParagraphs(
        paragraphs: <String>[raw],
        config: config,
        tables: <int, List<List<String>>>{0: rows},
      );
      expect(lines.length, 5, reason: '5 行 → 5 条行记录');
      final List<double> heights = ReaderTable.measureRowHeights(
        rows: rows,
        pageWidth: config.pageWidth,
        style: config.textStyle,
        textScaleFactor: config.textScaleFactor,
      );
      for (int r = 0; r < 5; r++) {
        expect(lines[r].height, closeTo(heights[r], 0.01), reason: '行 $r 高');
        expect(lines[r].paragraphIndex, 0);
        expect(lines[r].quality, LineBreakQuality.paragraphEnd,
            reason: '每行末都是自然断点（防回拉白扔页底）');
      }
      // 字符区间：行间连续（含行间 \n），覆盖整段。
      expect(lines.first.start, 0);
      expect(lines.last.end, raw.length,
          reason: '末行行尾 = 段末（与进度偏移同源）');
      for (int r = 1; r < lines.length; r++) {
        expect(lines[r].start, lines[r - 1].end,
            reason: '行区间连续无缝（行间 \\n 归前一行 end）');
      }
    });

    test('表格与普通段混合：普通段照旧走投影', () {
      final List<String> paragraphs = <String>['普通段落文字。', 'a\tb\nc'];
      final List<MeasuredLine> lines = PagePaginator.measureParagraphs(
        paragraphs: paragraphs,
        config: config,
        tables: <int, List<List<String>>>{
          1: <List<String>>[
            <String>['a', 'b'],
            <String>['c'],
          ],
        },
      );
      // 段 0 = 普通段（至少 1 行），段 1 = 表格 2 行。
      expect(lines.where((MeasuredLine l) => l.paragraphIndex == 0).length,
          greaterThanOrEqualTo(1));
      final List<MeasuredLine> tableLines =
          lines.where((MeasuredLine l) => l.paragraphIndex == 1).toList();
      expect(tableLines.length, 2);
    });

    test('切页行对齐：页边界只落行间，长表跨页不劈行', () {
      // 12 行、每行 ~50px、页高 220 → 每页容 4 行左右；断点必须在行界。
      final List<List<String>> rows = <List<String>>[
        for (int i = 0; i < 12; i++)
          <String>['行$i 的第一个格子内容', '行$i 第二格'],
      ];
      final String raw =
          rows.map((List<String> r) => r.join('\t')).join('\n');
      final PaginationConfig tall = PaginationConfig(
        pageWidth: 400,
        pageHeight: 220,
        textStyle: style,
      );
      final List<MeasuredLine> lines = PagePaginator.measureParagraphs(
        paragraphs: <String>[raw],
        config: tall,
        tables: <int, List<List<String>>>{0: rows},
      );
      expect(lines.length, 12);
      final List<PageSlice> pages = PageBreaker.paginate(
        lines,
        pageHeight: tall.pageHeight,
        paragraphSpacing: tall.paragraphSpacing,
      );
      expect(pages.length, greaterThan(1), reason: '长表必须跨页');
      // 页表对行的划分是完整行（Breaker 按行切，行= MeasuredLine 天然不劈）；
      // 回拉不生效（行尾 paragraphEnd）→ 每页尽量填满：末页除外，
      // 满页高度 ≥ 页高 − 单行高（不留大空白）。
      for (int i = 0; i < pages.length - 1; i++) {
        expect(
          pages[i].height,
          greaterThanOrEqualTo(tall.pageHeight - lines.first.height - 0.01),
          reason: '第 $i 页应填满（回拉不得白扔页底）: ${pages[i].height}',
        );
      }
      // 页区间连续无缝（行偏移单调）。
      for (int i = 1; i < pages.length; i++) {
        expect(pages[i].start, pages[i - 1].end);
      }
    });
  });

  group('PageContent 出网格', () {
    testWidgets('表格段渲染 ReaderTable 3×5，邻段仍为文本', (WidgetTester tester) async {
      final List<List<String>> rows = rows3x5();
      final String raw =
          rows.map((List<String> r) => r.join('\t')).join('\n');
      final PaginationConfig config = PaginationConfig(
        pageWidth: 400,
        pageHeight: 700,
        textStyle: style,
      );
      final List<String> paragraphs = <String>['前言段落。', raw, '表后段落。'];
      final List<MeasuredLine> lines = PagePaginator.measureParagraphs(
        paragraphs: paragraphs,
        config: config,
        tables: <int, List<List<String>>>{1: rows},
      );
      final List<PageSlice> pages = PageBreaker.paginate(
        lines,
        pageHeight: config.pageHeight,
        paragraphSpacing: config.paragraphSpacing,
      );
      final PageSlice page = pages.first;
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: MediaQuery(
            data: const MediaQueryData(size: Size(400, 700)),
            child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 400,
                child: PageContent(
                  paragraphs: paragraphs,
                  tables: <int, List<List<String>>>{1: rows},
                  lines: lines,
                  page: page,
                  config: config,
                  resolveImage: (String href) async => null,
                  chapterHref: 'c1.xhtml',
                ),
              ),
            ),
          ),
        ),
      );
      // 网格出面（验收重点）：3×5 全部格文本可见。
      for (final String cell in <String>[
        '姓名', '科目', '分数',
        '张三', '数学', '90',
        '李四', '语文', '85',
        '王五', '英语', '88',
        '赵六', '物理', '92',
      ]) {
        expect(find.text(cell), findsOneWidget, reason: '格 $cell 应上屏');
      }
      expect(find.byType(ReaderTable), findsOneWidget, reason: '表格 widget 在屏');
      // 邻段仍是文本段（InlineParagraph 同屏）。
      expect(find.textContaining('前言段落'), findsWidgets);
      expect(tester.takeException(), isNull);
    });
  });
}
