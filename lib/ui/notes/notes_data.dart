// 笔记页数据层：把「按书落盘的书签」聚合成一页可读的列表（纯数据 + 加载
// 函数，不含任何 UI 组件）。
//
// 数据来源（当前唯一可汇聚的笔记形态 = 书签 `TYP-06`）：
//   · 书目 / 书名 / 作者 / 封面 / 已读百分比 ← `LibraryRepository.loadBooks()`；
//   · 每本书的书签 ← `BookmarkStore`（每本一个文件，`bookmarks/<bookId>.json`）；
//   · 每本书的阅读时长 ← `StatsService.sessions` 的按书汇总（`StatsIndex`）。
//
// 取舍：
//   · **只保留至少有 1 条书签的书**——笔记页列的是「有笔记的书」，空书不占卡片；
//   · 单本读盘失败（文件损坏 / 被删）⇒ 只让那本书缺席，不拖垮整页（书签文件
//     本身的防御式解析在 `parseBookmarks`，这里再兜一层 IO 异常）；
//   · 书签存储未接线（`bookmarkStore == null`）⇒ 空表（页面走统一空态）。
import '../../library/book_record.dart';
import '../../library/library_repository.dart';
import '../../reader/bookmark.dart';
import '../../reader/bookmark_store.dart';
import '../../stats/reading_session.dart';

/// 一本书的笔记汇聚结果。
class BookNotesEntry {
  /// 创建汇聚结果（[bookmarks] 内部按章节顺序排好后不可变）。
  BookNotesEntry({
    required this.record,
    required List<Bookmark> bookmarks,
    this.readingSeconds = 0,
  }) : assert(bookmarks.isNotEmpty, 'BookNotesEntry 不接受空书签表'),
       bookmarks = List<Bookmark>.unmodifiable(
         List<Bookmark>.of(bookmarks)..sort(compareBookmarksByChapter),
       ),
       latest = _latestOf(bookmarks);

  /// 书目记录（书名 / 作者 / 封面 / 已读百分比）。
  final BookRecord record;

  /// 本书全部书签（**章节顺序**：`chapterIndex` → `chapterPos` → `createdAt`）。
  final List<Bookmark> bookmarks;

  /// 本书累计有效阅读秒数（未接线统计 / 无记录 = 0）。
  final int readingSeconds;

  /// 最近添加的一条书签（`createdAt` 最大者）。
  final Bookmark latest;

  /// 书籍身份（`BookRecord.bookId`）。
  String get bookId => record.bookId;

  /// 书签条数。
  int get count => bookmarks.length;

  /// 已读百分比 `0.0 ~ 1.0`（`BookRecord.readProgress` 缺失 = 0）。
  double get progress => (record.readProgress ?? 0).clamp(0.0, 1.0);

  /// 已读百分比取整（展示用）。
  int get progressPercent => (progress * 100).round();

  /// 按时间倒序（最近的在前）——「最近优先」排序用的一次性副本。
  List<Bookmark> byTime() =>
      List<Bookmark>.of(bookmarks)
        ..sort((Bookmark a, Bookmark b) => b.createdAt.compareTo(a.createdAt));
}

/// 取 `createdAt` 最大的一条（同毫秒取靠后的那条，稳定）。
Bookmark _latestOf(List<Bookmark> bookmarks) {
  Bookmark latest = bookmarks.first;
  for (final Bookmark bookmark in bookmarks) {
    if (bookmark.createdAt >= latest.createdAt) {
      latest = bookmark;
    }
  }
  return latest;
}

/// 书签的**章节顺序**比较：章索引 → 章内位置 → 创建时间。
///
/// 与 `Chapter` 列表同序即为「书里的顺序」，笔记页「按章节」排序直接用它。
int compareBookmarksByChapter(Bookmark a, Bookmark b) {
  final int byChapter = a.chapterIndex.compareTo(b.chapterIndex);
  if (byChapter != 0) {
    return byChapter;
  }
  final int byPos = a.chapterPos.compareTo(b.chapterPos);
  return byPos != 0 ? byPos : a.createdAt.compareTo(b.createdAt);
}

/// 聚合全部在库书籍的书签。
///
/// 返回按「最近一条书签的时间倒序」排好的汇聚表（同时间按条数多者在前）；
/// 没有书签的书不出现在结果里。读盘并发进行（每本书一次），书目顺序不影响
/// 结果顺序。
Future<List<BookNotesEntry>> loadBookNotes({
  required LibraryRepository repository,
  required BookmarkStore? bookmarkStore,
  Iterable<ReadingSession> sessions = const <ReadingSession>[],
}) async {
  final BookmarkStore? store = bookmarkStore;
  if (store == null) {
    return const <BookNotesEntry>[];
  }
  final List<BookRecord> books = await repository.loadBooks();
  final Map<String, int> secondsByBook = StatsIndex.of(sessions).secondsByBook;
  final List<BookNotesEntry?> loaded = await Future.wait(
    <Future<BookNotesEntry?>>[
      for (final BookRecord book in books) _loadOne(store, book, secondsByBook),
    ],
  );
  final List<BookNotesEntry> entries =
      loaded.whereType<BookNotesEntry>().toList()
        ..sort((BookNotesEntry a, BookNotesEntry b) {
          final int byTime = b.latest.createdAt.compareTo(a.latest.createdAt);
          return byTime != 0 ? byTime : b.count.compareTo(a.count);
        });
  return entries;
}

/// 单本加载（异常一律折成 `null` = 这本书缺席，不抛给页面）。
Future<BookNotesEntry?> _loadOne(
  BookmarkStore store,
  BookRecord book,
  Map<String, int> secondsByBook,
) async {
  try {
    final List<Bookmark> bookmarks = await store.load(book.bookId);
    if (bookmarks.isEmpty) {
      return null;
    }
    return BookNotesEntry(
      record: book,
      bookmarks: bookmarks,
      readingSeconds: secondsByBook[book.bookId] ?? 0,
    );
  } catch (_) {
    return null;
  }
}

/// 书签时间的短日期「M月d日」（跨年补年份）；[now] 仅测试注入。
String formatBookmarkDay(int createdAt, {DateTime? now}) {
  final DateTime time = DateTime.fromMillisecondsSinceEpoch(createdAt);
  final DateTime today = now ?? DateTime.now();
  if (time.year != today.year) {
    return '${time.year}年${time.month}月${time.day}日';
  }
  return '${time.month}月${time.day}日';
}
