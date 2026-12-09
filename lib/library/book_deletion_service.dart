// 删书统一收口（`LIB-06`）。
//
// 书架「长按 → 移出书架」与详情页「移出书架」**必须走同一条链路**，否则两处
// 清理范围会漂移（历史问题：详情页漏清摘要 / RAG，两处都不清书签 / 统计 /
// 分组）。本服务把「副本 + 封面 + 进度 + 书签 + AI 缓存 + 对话历史 + 统计 +
// 分组」一次删干净；UI 只负责二次确认。
import '../ai/chat_history.dart';
import '../ai/rag.dart';
import '../ai/summary_cache.dart';
import '../reader/bookmark_store.dart';
import '../reader/progress_store.dart';
import '../settings/shelf_layout_store.dart';
import '../stats/stats_service.dart';
import 'book_record.dart';
import 'library_repository.dart';

/// 删书编排：repository 是必选（副本 / 封面 / 索引），其余为接线可选依赖。
class BookDeletionService {
  const BookDeletionService({
    required this.repository,
    required this.progressStore,
    this.bookmarkStore,
    this.summaryCache,
    this.ragStore,
    this.aiChatHistory,
    this.statsService,
    this.shelfLayout,
  });

  final LibraryRepository repository;
  final ProgressStore progressStore;
  final BookmarkStore? bookmarkStore;
  final SummaryCache? summaryCache;
  final RagIndexStore? ragStore;
  final AiChatHistoryStore? aiChatHistory;
  final StatsService? statsService;
  final ShelfLayoutStore? shelfLayout;

  /// 删除一本书的全部本地数据。成功返回后，书架 / 统计 / 分组不再引用它。
  ///
  /// 先删主数据（副本 / 封面 / 索引），失败则整条链路中止，避免出现「索引没了
  /// 副本还在」的半删状态；后续附属数据清理失败不阻断（下次启动可继续回收）。
  Future<void> delete(BookRecord record) async {
    final String bookId = record.bookId;
    await repository.deleteBook(record);

    await _quiet(progressStore.remove(bookId));
    final BookmarkStore? bookmarks = bookmarkStore;
    if (bookmarks != null) await _quiet(bookmarks.remove(bookId));
    final SummaryCache? summaries = summaryCache;
    if (summaries != null) await _quiet(summaries.removeBook(bookId));
    final RagIndexStore? rag = ragStore;
    if (rag != null) await _quiet(rag.removeBook(bookId));
    final AiChatHistoryStore? chats = aiChatHistory;
    if (chats != null) await _quiet(chats.removeBook(bookId));
    final StatsService? stats = statsService;
    if (stats != null) await _quiet(stats.removeBook(bookId));
    final ShelfLayoutStore? layout = shelfLayout;
    if (layout != null) await _quiet(layout.removeBook(bookId));
  }

  /// 附属数据清理失败静默：主删除已经完成，不能让 UI 回滚或弹错。
  Future<void> _quiet(Future<void> future) async {
    try {
      await future;
    } catch (_) {
      // 可再生产物 / 视图状态，失败留给下次清理。
    }
  }
}
