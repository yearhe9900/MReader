// Q2 表格渲染：连续滚动主路径的真表格 widget（内核 Block::Table → FRB
// RkBlock.rows → ChapterContent.tables → 这里）。分页视图不走本组件——
// 它按 [ChapterContent.paragraphs] 行主序消费（读优先，网格布局后续迭代）。
//
// 设计口径：
// · 等宽列（Expanded）+ 细边框：不横向溢出，宽表格自然折行（与 CNT-03
//   「宽表格不横向溢出」同底线）；
// · 首行加粗当表头（常见语义；无表头的表只是首行加粗，不影响可读性）；
// · 样式随正文 bodyStyle（字号/行距面板、日夜间色板同源）。

import 'package:flutter/widgets.dart';

/// 表格块：`rows[r][c]` 行主序格文本 → 网格。
class ReaderTable extends StatelessWidget {
  const ReaderTable({super.key, required this.rows, required this.style});

  /// 行主序格文本（格内图片为宿主标记 `\x00IMG:src\x00`；v1 格内图片不
  /// 内联解码，标记剥离后按纯文本显示——与 CNT-03 纯文本口径一致）。
  final List<List<String>> rows;

  /// 正文样式（与 InlineParagraph 同源；派生边框/表头权重）。
  final TextStyle style;

  static final RegExp _imgMarker = RegExp('\x00IMG:[^\x00]*\x00');

  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty) return const SizedBox.shrink();
    final int cols = rows.fold<int>(
      0,
      (int m, List<String> r) => r.length > m ? r.length : m,
    );
    if (cols == 0) return const SizedBox.shrink();

    final Color border = (style.color ?? const Color(0xFF000000)).withValues(
      alpha: 0.25,
    );
    final BorderSide side = BorderSide(color: border, width: 0.7);

    return Container(
      decoration: BoxDecoration(
        border: Border.all(color: border, width: 0.7),
        borderRadius: BorderRadius.circular(4),
      ),
      clipBehavior: Clip.antiAlias,
      child: Table(
        defaultVerticalAlignment: TableCellVerticalAlignment.middle,
        columnWidths: <int, TableColumnWidth>{
          for (int c = 0; c < cols; c++) c: const FlexColumnWidth(),
        },
        children: <TableRow>[
          for (int r = 0; r < rows.length; r++)
            TableRow(
              children: <Widget>[
                for (int c = 0; c < cols; c++)
                  Container(
                    decoration: BoxDecoration(
                      border: Border(
                        right: c < cols - 1 ? side : BorderSide.none,
                        bottom: r < rows.length - 1 ? side : BorderSide.none,
                      ),
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 6,
                    ),
                    child: Text(
                      c < rows[r].length
                          ? rows[r][c].replaceAll(_imgMarker, '')
                          : '',
                      style: r == 0
                          ? style.copyWith(fontWeight: FontWeight.w600)
                          : style,
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}
