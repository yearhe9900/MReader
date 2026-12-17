// 正文内容模型（架构文档 §A.1）。
//
// 纯数据模型：**不依赖 Flutter、不依赖 dart:io**。
// 「段落序列」与「图片页序列」**互斥**：文本格式（EPUB/TXT）只有段落，
// 图片格式（CBZ/PDF 出图）只有图片页，用命名构造器把互斥关系写进类型里。

/// 一章的正文内容。
class ChapterContent {
  const ChapterContent.paragraphs(this.paragraphs, {this.tables})
      : imagePages = null;
  const ChapterContent.imagePages(this.imagePages)
      : paragraphs = null,
        tables = null;

  /// 段落序列；图片页时为 `null`。表格段为格文本拼接（格间 `\t`、行间 `\n`）。
  final List<String>? paragraphs;

  /// 图片页序列（包内路径或已解码位图标识）；段落页时为 `null`。
  final List<String>? imagePages;

  /// 表格行列：段落下标 → `rows[r][c]`（第 r 行第 c 格文本，格内图片为宿主
  /// 标记）。仅连续滚动渲染真表格用；无表格的章为 `null`，分页视图照旧按
  /// [paragraphs] 行主序消费。
  final Map<int, List<List<String>>>? tables;

  /// 是否为空内容（无段落且无图片页）。
  bool get isEmpty => (paragraphs?.isEmpty ?? true) && (imagePages?.isEmpty ?? true);

  /// 段落安全的读取入口：非段落内容时返回空列表，避免调用方到处判空。
  List<String> get paragraphList => paragraphs ?? const <String>[];

  @override
  String toString() => paragraphs != null
      ? 'ChapterContent.paragraphs(${paragraphs!.length})'
      : 'ChapterContent.imagePages(${imagePages?.length ?? 0})';
}
