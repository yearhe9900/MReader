// 单本书的书签列表（手机端推入页与宽屏右栏共用）。
//
// 形制（mi_like 语言）：**一张** [SettingsGroupCard] 里依次是「共 N 条 · 读完 X%」
// 说明行 + 卡内胶囊分段（按章节 / 最近优先）+ 书签行（[ContentRow]：章名 +
// 「第 N 章 · X%」，行尾是添加日期）。点行 = 回原文（[onJump]）。
//
// 默认「按章节」：笔记页的用途是回看一本书，书里的顺序才是它真正的顺序；
// 「最近优先」留给「刚记的那条在哪」这类找法。
import 'package:flutter/material.dart';

import '../../reader/bookmark.dart';
import '../content_kit.dart';
import '../settings_kit.dart' show SettingsGroupCard;
import 'notes_data.dart';

/// 书签列表排序方式。
enum BookNotesSort {
  /// 书里的顺序（章索引 → 章内位置）。
  chapter,

  /// 最近添加的在前。
  time,
}

/// 单本书的书签列表（自带滚动，可直接放进右栏或整页推入）。
class BookNotesPane extends StatefulWidget {
  /// 创建书签列表。
  const BookNotesPane({
    super.key,
    required this.entry,
    required this.onJump,
    this.padding = EdgeInsets.zero,
  });

  /// 汇聚结果（书签表 / 进度 / 书名）。
  final BookNotesEntry entry;

  /// 点某条书签 = 回原文（由调用方开书并落到该书签位置）。
  final void Function(Bookmark bookmark) onJump;

  /// 滚动内容内边距（顶栏让位与底部留白由调用方按页面形态给）。
  final EdgeInsets padding;

  @override
  State<BookNotesPane> createState() => _BookNotesPaneState();
}

class _BookNotesPaneState extends State<BookNotesPane> {
  /// 当前排序（默认书里的顺序）。
  BookNotesSort _sort = BookNotesSort.chapter;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final TextStyle caption = theme.textTheme.bodySmall!.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final List<Bookmark> notes = _sort == BookNotesSort.chapter
        ? widget.entry.bookmarks
        : widget.entry.byTime();
    return ListView(
      padding: widget.padding,
      children: <Widget>[
        SettingsGroupCard(
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Text('共 ${widget.entry.count} 条书签', style: caption),
                      const Spacer(),
                      Text(
                        '读完 ${widget.entry.progressPercent}%',
                        style: caption,
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  MiSegmented<BookNotesSort>(
                    segments: const <MiSegment<BookNotesSort>>[
                      MiSegment<BookNotesSort>(
                        value: BookNotesSort.chapter,
                        label: '按章节',
                      ),
                      MiSegment<BookNotesSort>(
                        value: BookNotesSort.time,
                        label: '最近优先',
                      ),
                    ],
                    value: _sort,
                    onChanged: (BookNotesSort value) =>
                        setState(() => _sort = value),
                  ),
                ],
              ),
            ),
            for (int i = 0; i < notes.length; i++)
              ContentRow(
                key: ValueKey<String>(
                  'note-$i-${notes[i].chapterIndex}-${notes[i].createdAt}',
                ),
                title: notes[i].chapterTitle.isNotEmpty
                    ? notes[i].chapterTitle
                    : '第 ${notes[i].chapterIndex + 1} 章',
                subtitle:
                    '第 ${notes[i].chapterIndex + 1} 章 · '
                    '${(notes[i].chapterPos * 100).floor()}%',
                trailing: Text(
                  formatBookmarkDay(notes[i].createdAt),
                  style: ContentStyles.rowValue(theme),
                ),
                onTap: () => widget.onJump(notes[i]),
              ),
          ],
        ),
      ],
    );
  }
}
