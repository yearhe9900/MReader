// Q2 表格 widget 测试：连续滚动主路径的真表格渲染（行列结构、表头加粗、
// 宽表格不横向溢出——CNT-03 同底线）。

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mreader/reader/reader_table.dart';

void main() {
  const TextStyle style = TextStyle(fontSize: 14, color: Color(0xFF000000));

  List<List<String>> rows3x5() => <List<String>>[
    <String>['姓名', '科目', '分数'],
    <String>['张三', '数学', '90'],
    <String>['李四', '语文', '85'],
    <String>['王五', '英语', '88'],
    <String>['赵六', '物理', '92'],
  ];

  testWidgets('3x5 表格渲染行列结构（Q2 验收面）', (WidgetTester tester) async {
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: ReaderTable(rows: rows3x5(), style: style),
        ),
      ),
    );

    // 15 个格文本全部可见。
    for (final String cell in <String>[
      '姓名',
      '科目',
      '分数',
      '张三',
      '数学',
      '90',
      '李四',
      '语文',
      '85',
      '王五',
      '英语',
      '88',
      '赵六',
      '物理',
      '92',
    ]) {
      expect(find.text(cell), findsOneWidget, reason: '格 $cell 应可见');
    }

    // 表头加粗、数据行不加粗。
    final Text header = tester.widget<Text>(find.text('姓名'));
    expect(header.style?.fontWeight, FontWeight.w600);
    final Text cell = tester.widget<Text>(find.text('90'));
    expect(cell.style?.fontWeight, isNot(FontWeight.w600));

    // 不横向溢出（黄黑条）。
    expect(tester.takeException(), isNull);
  });

  testWidgets('宽格文本折行不溢出（CNT-03 底线）', (WidgetTester tester) async {
    final String long = '很长的单元格内容' * 20;
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: ReaderTable(
            rows: <List<String>>[
              <String>[long, 'b'],
              <String>['c', 'd'],
            ],
            style: style,
          ),
        ),
      ),
    );
    expect(find.text(long), findsOneWidget);
    expect(tester.takeException(), isNull, reason: '宽表格不得横向溢出');
  });

  testWidgets('格内图片标记剥离（v1 纯文本）', (WidgetTester tester) async {
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: ReaderTable(
            rows: <List<String>>[
              <String>['\x00IMG:a.png\x00图注'],
            ],
            style: style,
          ),
        ),
      ),
    );
    expect(find.text('图注'), findsOneWidget);
    expect(find.textContaining('IMG:'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
