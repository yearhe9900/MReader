// Q2 表格渲染：阅读页真表格 widget（内核 Block::Table → FRB RkBlock.rows →
// ChapterContent.tables → 分页渲染层 PageContent 挂本组件）。文本章唯一渲染
// 路径是分页管线（PagedScroller 滚动 / PageTurnBody 翻页同源），滚动与翻页
// 两形态都经 PageContent 出本网格。
//
// 设计口径：
// · 等宽列（FlexColumnWidth）+ 细边框：不横向溢出，宽表格自然折行（与
//   CNT-03 「宽表格不横向溢出」同底线）；
// · 首行加粗当表头（常见语义；无表头的表只是首行加粗，不影响可读性）；
// · 样式随正文 bodyStyle（字号/行距面板、日夜间色板同源）；
// · **量测同源**：分页「先测行再切页」，[measureRowHeights] 与 build 共用
//   本文件的几何常量，行高对拍测试钉死（改几何必须两处同改）。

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

  // ── 几何常量（widget 与量测共用，禁止两处各写一套）────────────────────
  /// 边框宽（外框与格间分隔同宽；`Container` 按 `Border.dimensions` 内缩子级）。
  static const double kBorderWidth = 0.7;

  /// 格内边距（水平 / 垂直）。
  static const double kCellPadH = 8;
  static const double kCellPadV = 6;

  /// 与渲染同源的行高量测：返回每行行高（行 = max 格文本高 + 上下内边距 +
  /// 行底边框；末行无底框）。列宽 =（页宽 − 外框 2×边框）/ 列数；文本宽 =
  /// 列宽 − 水平内边距 − 右边框（末列无）。文本高用与渲染完全相同的
  /// `TextPainter` 参数（同宽 / 同样式含表头 w600 / 同线性缩放）。
  ///
  /// 与 [ReaderTable] 实际布局的一致性由 `reader_table_geometry_test`
  /// 对拍钉死——改几何必须 widget 与本函数同改。
  static List<double> measureRowHeights({
    required List<List<String>> rows,
    required double pageWidth,
    required TextStyle style,
    required double textScaleFactor,
  }) {
    if (rows.isEmpty) return const <double>[];
    final int cols = rows.fold<int>(
      0,
      (int m, List<String> r) => r.length > m ? r.length : m,
    );
    if (cols == 0) return const <double>[];
    final double cellWidth = (pageWidth - kBorderWidth * 2) / cols;
    final List<double> heights = <double>[];
    for (int r = 0; r < rows.length; r++) {
      final TextStyle cellStyle = r == 0
          ? style.copyWith(fontWeight: FontWeight.w600)
          : style;
      double maxTextHeight = 0;
      for (int c = 0; c < cols; c++) {
        final String cell = c < rows[r].length
            ? rows[r][c].replaceAll(_imgMarker, '')
            : '';
        final double textWidth = cellWidth -
            kCellPadH * 2 -
            (c < cols - 1 ? kBorderWidth : 0);
        final TextPainter painter = TextPainter(
          text: TextSpan(style: cellStyle, text: cell),
          textDirection: TextDirection.ltr,
          textScaler: TextScaler.linear(textScaleFactor),
          maxLines: null,
        )..layout(maxWidth: textWidth < 1 ? 1 : textWidth);
        if (painter.height > maxTextHeight) maxTextHeight = painter.height;
      }
      heights.add(
        maxTextHeight +
            kCellPadV * 2 +
            (r < rows.length - 1 ? kBorderWidth : 0),
      );
    }
    return heights;
  }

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
    final BorderSide side = BorderSide(color: border, width: kBorderWidth);

    return Container(
      decoration: BoxDecoration(
        border: Border.all(color: border, width: kBorderWidth),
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
                      horizontal: kCellPadH,
                      vertical: kCellPadV,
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
