// 笔记页「按书」卡片：左边封面缩略图，右边书名 / 书签数 · 阅读时长 / 最近一条，
// 行尾是已读百分比（手机端再加前进箭头）。
//
// 形制（mi_like 语言，与 `settings_kit.dart` / `content_kit.dart` 同源）：
//   · 卡片容器 = [SettingsGroupCard]（卡间距 14 由卡片自带，页面不再另插空隙）；
//   · 卡内一行 = **整行满铺高亮带**（120ms easeOut、亮 #E7E7E7 / 暗 #3A3A3A，
//     与设置行 / 内容行同配方），不是 `InkWell` 水波纹；
//   · 文字层级同设置行：主文案 16/w400 + 副文 13（前景 55% 墨）+ 行尾值 14；
//   · 封面 44×66（2:3 书本比例）+ 圆角 10（与设置行图标块同档的小尺寸推导值，
//     不是书卡上的 [kBookCoverRadius]——那里是整块图区的圆角）。
//
// 选中态（宽屏左右分栏）：书名换强调蓝墨（同 [ContentRow.selected] 口径），
// 卡片底色不另加——保持与设置卡一致的干净轮廓。
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../library/book_record.dart';
import '../../meta/cover_store.dart';
import '../../model/book_meta.dart';
import '../../reader/bookmark.dart';
import '../../stats/aggregator.dart';
import '../default_book_cover.dart';
import '../mi_like_ui/mi_like_ui.dart' show ForwardChevronIconPainter, MiColors;
import '../settings_kit.dart' show SettingsGroupCard, SettingsKitMetrics;
import 'notes_data.dart';

/// 笔记卡片的几何（小尺寸推导值：取设置行图标块与行内边距同族）。
abstract final class NotesCardMetrics {
  NotesCardMetrics._();

  /// 封面缩略图宽 / 高（2:3 书本比例）。
  static const double coverWidth = 44;
  static const double coverHeight = 66;

  /// 封面圆角（= 设置行图标块圆角 10 的量级）。
  static const double coverRadius = 10;

  /// 卡内左右内边距（= 设置行 16）。
  static const double inset = 16;

  /// 卡内上下内边距（三行文字 + 封面居中的呼吸值）。
  static const double vertical = 12;

  /// 封面与文字列间距。
  static const double coverGap = 12;

  /// 文字行间距。
  static const double lineGap = 3;
}

/// 单本书的笔记卡（封面 + 书名 + 书签数 + 最近一条 + 已读进度）。
class BookNotesCard extends StatefulWidget {
  /// 创建按书卡片。
  const BookNotesCard({
    super.key,
    required this.entry,
    required this.coverStore,
    required this.onTap,
    this.showChevron = true,
    this.selected = false,
  });

  /// 汇聚结果（书名 / 书签表 / 阅读时长 / 进度）。
  final BookNotesEntry entry;

  /// 封面存储（读缩略图；非 [StoredCover] 走默认封面）。
  final CoverStore coverStore;

  /// 整卡点击（手机端推入单书笔记页 / 宽屏选中该书）。
  final VoidCallback onTap;

  /// 是否画行尾前进箭头（手机端 = 会跳页时 true；宽屏左右分栏 = false）。
  final bool showChevron;

  /// 是否当前选中（宽屏右栏正在显示这本书）。
  final bool selected;

  @override
  State<BookNotesCard> createState() => _BookNotesCardState();
}

class _BookNotesCardState extends State<BookNotesCard> {
  /// 按压态（驱动整行高亮带；松开 / 取消后渐隐）。
  bool _pressed = false;

  /// 封面缩略图字节（[StoredCover] 异步读到；其它封面态恒 `null`）。
  Uint8List? _thumb;

  @override
  void initState() {
    super.initState();
    _loadThumb();
  }

  Future<void> _loadThumb() async {
    final BookRecord record = widget.entry.record;
    if (record.cover is! StoredCover) {
      return;
    }
    final Uint8List? bytes = await widget.coverStore.readThumb(record.cover);
    if (!mounted || bytes == null) {
      return;
    }
    setState(() => _thumb = bytes);
  }

  void _setPressed(bool value) {
    if (_pressed == value) {
      return;
    }
    setState(() => _pressed = value);
  }

  /// 副文：「N 条书签 · 阅读 1 小时 20 分」（统计未接线 / 无时长时只留条数）。
  String get _subtitle {
    final BookNotesEntry entry = widget.entry;
    final String count = '${entry.count} 条书签';
    if (entry.readingSeconds <= 0) {
      return count;
    }
    return '$count · 阅读 ${formatReadingDuration(entry.readingSeconds)}';
  }

  /// 第三行：「最近：第 3 章 · 12月2日」。
  String get _latestLine {
    final Bookmark latest = widget.entry.latest;
    final String chapter = latest.chapterTitle.isNotEmpty
        ? latest.chapterTitle
        : '第 ${latest.chapterIndex + 1} 章';
    return '最近：$chapter · ${formatBookmarkDay(latest.createdAt)}';
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final BookRecord record = widget.entry.record;
    final Color ink = Theme.of(context).colorScheme.onSurface;
    return SettingsGroupCard(
      children: <Widget>[
        Semantics(
          button: true,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onTap,
            onTapDown: (_) => _setPressed(true),
            onTapUp: (_) => _setPressed(false),
            onTapCancel: () => _setPressed(false),
            child: AnimatedContainer(
              duration: SettingsKitMetrics.pressDuration,
              curve: Curves.easeOut,
              decoration: BoxDecoration(
                color: _pressed
                    ? SettingsKitMetrics.pressFor(theme.brightness)
                    : Colors.transparent,
              ),
              padding: const EdgeInsets.fromLTRB(
                NotesCardMetrics.inset,
                NotesCardMetrics.vertical,
                NotesCardMetrics.inset,
                NotesCardMetrics.vertical,
              ),
              child: Row(
                children: <Widget>[
                  _buildCover(record),
                  const SizedBox(width: NotesCardMetrics.coverGap),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          record.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w400,
                            color: widget.selected ? MiColors.accent : ink,
                          ),
                        ),
                        const SizedBox(height: NotesCardMetrics.lineGap),
                        Text(
                          _subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            color: ink.withValues(alpha: 0.55),
                          ),
                        ),
                        const SizedBox(height: NotesCardMetrics.lineGap),
                        Text(
                          _latestLine,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            color: ink.withValues(alpha: 0.40),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    '${widget.entry.progressPercent}%',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                      color: ink,
                    ),
                  ),
                  if (widget.showChevron) ...<Widget>[
                    const SizedBox(width: 10),
                    SizedBox(
                      width: SettingsKitMetrics.chevronWidth,
                      height: SettingsKitMetrics.chevronHeight,
                      child: CustomPaint(
                        painter: ForwardChevronIconPainter(
                          ink.withValues(alpha: 0.30),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// 封面：缩略图（异步）/ 默认封面二选一，统一按 44×66 圆角 10 裁切。
  Widget _buildCover(BookRecord record) {
    final Uint8List? bytes = _thumb;
    final Widget inner = bytes != null
        ? Image.memory(bytes, fit: BoxFit.cover, gaplessPlayback: true)
        : DefaultBookCover(
            title: record.title,
            author: record.author,
            radius: 0,
          );
    return SizedBox(
      width: NotesCardMetrics.coverWidth,
      height: NotesCardMetrics.coverHeight,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(NotesCardMetrics.coverRadius),
        child: inner,
      ),
    );
  }
}
