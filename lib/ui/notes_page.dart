// 笔记页（底栏第二个 tab）：把所有书的书签汇总成一页，点书 → 看它的书签，
// 点书签 → 回到原文。
//
// ══════════════════════════════════════════════════════════════════════════════
// 版面（参考 anx-reader 的 `page/home_page/notes_page.dart`，视觉换 mi_like）
// ══════════════════════════════════════════════════════════════════════════════
// 上游是「顶部统计（共 N 条笔记 / 共 N 本书）+ 按书卡片列表」，宽屏（>600）改成
// 「左列书列表 + 右侧当前书的笔记」。本项目照用这套信息结构，视觉语言一律换成
// mi_like：
//   · 壳 = 不透明 Mi 页底 + 钉顶 [MiTopBar]（大标题「笔记」，随滚动折叠）；
//   · 统计 = 一张设置分组卡（「书签总数 N 条 / 分布在 M 本书中」）；
//   · 按书 = 一卡一本书（[BookNotesCard]：封面 + 书名 + 书签数 · 阅读时长 +
//     最近一条 + 已读百分比）；
//   · 单书 = [BookNotesPane]（卡内「共 N 条」+ 胶囊分段「按章节 / 最近优先」+
//     书签行）。
// 内容层一律不透明（`UI-04`：只有导航层与浮层用玻璃）。
//
// 与上游的差异（数据面）：本项目可汇聚的笔记形态目前只有**书签**（`TYP-06`），
// 划线 / 批注尚未落地；因此单书页是书签列表，行内容为「章名 + 第 N 章 · X%」。
//
// ══════════════════════════════════════════════════════════════════════════════
// 数据与刷新
// ══════════════════════════════════════════════════════════════════════════════
// 数据聚合在 `notes/notes_data.dart`（书库 + 书签文件 + 统计时长）。本页只做
// 「载入 / 重载 / 选中 / 打开」：
//   · 首次进入异步载入（[NotesPageState.reload]）；
//   · 壳层切回本 tab 时由 `HomeShell` 调 [NotesPageState.reload]（[IndexedStack]
//     保活，不刷新就会停在进页那一刻的旧快照）；
//   · 点书签回原文后、从单书页返回后同样重载（期间可能增删过书签）。
//
// 打开阅读页由书架的既有开书管道统一承担（`HomeShell` 注入 `onOpenBook` →
// `ShelfPageState.openBook`）：笔记页不再复制第二份读字节 / 建源 / 转场逻辑。
import 'dart:async';

import 'package:flutter/material.dart';

import '../library/book_record.dart';
import '../library/library_repository.dart';
import '../meta/cover_store.dart';
import '../reader/bookmark.dart';
import '../reader/bookmark_store.dart';
import '../stats/stats_service.dart';
import 'home_shell.dart' show kShellBottomInset;
import 'mi_like_ui/mi_like_ui.dart'
    show MiColors, MiScrollBinder, MiThemeMode, MiTopBar, MiTopBarMetrics;
import 'notes/book_notes_card.dart';
import 'notes/book_notes_pane.dart';
import 'notes/notes_data.dart';
import 'settings_kit.dart' show SettingsGroupCard;

/// 宽屏左右分栏断点（与壳层侧栏断点同口径：**严格大于** 600 才分栏）。
const double kNotesWideBreakpoint = 600;

/// 宽屏左列（书列表）宽度。
const double kNotesListColumnWidth = 340;

/// 开书回调：`bookmark` 非空时落到该书签位置（回原文）。
typedef OpenBookFromNotes = Future<void> Function(
  BookRecord record,
  Bookmark? bookmark,
);

/// 笔记页（底栏 tab）。
class NotesPage extends StatefulWidget {
  /// 创建笔记页（依赖全部由组合根 / 壳层注入）。
  const NotesPage({
    super.key,
    required this.repository,
    required this.coverStore,
    required this.statsService,
    this.bookmarkStore,
    this.onOpenBook,
  });

  /// 书库仓库（书目 / 书名 / 封面引用 / 已读百分比）。
  final LibraryRepository repository;

  /// 封面存储（按书卡缩略图）。
  final CoverStore coverStore;

  /// 统计服务（按书阅读时长；监听其变化刷新副文）。
  final StatsService statsService;

  /// 书签存储（笔记的唯一数据源）；`null` = 未接线：恒为空态。
  final BookmarkStore? bookmarkStore;

  /// 打开阅读页（书架开书管道）；`null` = 未接线：点书签无动作。
  final OpenBookFromNotes? onOpenBook;

  @override
  State<NotesPage> createState() => NotesPageState();
}

/// 笔记页状态（public：壳层经 `GlobalKey` 调 [reload]）。
class NotesPageState extends State<NotesPage> {
  /// 汇聚结果；`null` = 首次载入中。
  List<BookNotesEntry>? _entries;

  /// 宽屏右栏当前选中的书（`null` = 自动取第一本）。
  String? _selectedBookId;

  /// 载入代次：并发重载时只认最后一次的结果（防止旧结果覆盖新结果）。
  int _loadToken = 0;

  @override
  void initState() {
    super.initState();
    widget.statsService.addListener(_onStatsChanged);
    unawaited(reload());
  }

  @override
  void didUpdateWidget(covariant NotesPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.statsService, widget.statsService)) {
      oldWidget.statsService.removeListener(_onStatsChanged);
      widget.statsService.addListener(_onStatsChanged);
    }
    if (!identical(oldWidget.bookmarkStore, widget.bookmarkStore) ||
        !identical(oldWidget.repository, widget.repository)) {
      unawaited(reload());
    }
  }

  @override
  void dispose() {
    widget.statsService.removeListener(_onStatsChanged);
    super.dispose();
  }

  /// 统计会话变化（关书回吐 / 清空）→ 副文里的阅读时长可能变，重载一次。
  void _onStatsChanged() {
    if (mounted) {
      unawaited(reload());
    }
  }

  /// 重新汇聚全部书签（保留当前列表直到新结果到手，避免切 tab 闪白）。
  ///
  /// 统计服务若尚未载入，先触发一次载入（阅读时长副文才不是 0）；失败不会
  /// 影响书签列表本身——只是副文少了时长。
  Future<void> reload() async {
    final int token = ++_loadToken;
    if (!widget.statsService.isLoaded) {
      unawaited(() async {
        try {
          await widget.statsService.load();
        } catch (_) {
          // 统计载入失败：书签列表照常显示，只是不带阅读时长。
        }
      }());
    }
    List<BookNotesEntry> entries;
    try {
      entries = await loadBookNotes(
        repository: widget.repository,
        bookmarkStore: widget.bookmarkStore,
        sessions: widget.statsService.sessions,
      );
    } catch (_) {
      entries = <BookNotesEntry>[];
    }
    if (!mounted || token != _loadToken) {
      return;
    }
    setState(() {
      _entries = entries;
      // 选中的书还在 → 保持；已没有书签 → 回落到第一本。
      if (entries.isEmpty) {
        _selectedBookId = null;
      } else if (!entries.any(
        (BookNotesEntry e) => e.bookId == _selectedBookId,
      )) {
        _selectedBookId = entries.first.bookId;
      }
    });
  }

  /// 宽屏右栏应显示的书（选中优先，否则第一本）。
  BookNotesEntry _selectedEntry(List<BookNotesEntry> entries) {
    final String? id = _selectedBookId;
    for (final BookNotesEntry entry in entries) {
      if (entry.bookId == id) {
        return entry;
      }
    }
    return entries.first;
  }

  /// 手机端：推入单书笔记页；返回后重载（期间可能增删过书签）。
  Future<void> _pushBookNotes(BookNotesEntry entry) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => BookNotesPage(
          entry: entry,
          onJump: (Bookmark bookmark) => unawaited(_jump(entry, bookmark)),
        ),
      ),
    );
    if (mounted) {
      unawaited(reload());
    }
  }

  /// 点某条书签 = 回原文（开书并落到该书签位置），回来后刷新列表。
  Future<void> _jump(BookNotesEntry entry, Bookmark bookmark) async {
    final OpenBookFromNotes? open = widget.onOpenBook;
    if (open == null) {
      return;
    }
    await open(entry.record, bookmark);
    if (mounted) {
      unawaited(reload());
    }
  }

  @override
  Widget build(BuildContext context) {
    final MiThemeMode mode = Theme.of(context).brightness == Brightness.light
        ? MiThemeMode.light
        : MiThemeMode.dark;
    return ColoredBox(
      color: MiColors.pageBackgroundFor(mode),
      child: Material(
        type: MaterialType.transparency,
        child: MiScrollBinder(
          child: Stack(
            children: <Widget>[
              Positioned.fill(child: _buildBody(context)),
              // tab 页永不带返回（笔记页只作为底栏页存在）。
              const Positioned(
                left: 0,
                right: 0,
                top: 0,
                child: MiTopBar(title: '笔记'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 正文：载入中 / 空态 / 窄屏单列 / 宽屏左右分栏。
  Widget _buildBody(BuildContext context) {
    final List<BookNotesEntry>? entries = _entries;
    if (entries == null) {
      return const Center(
        child: CircularProgressIndicator(color: MiColors.accent),
      );
    }
    if (entries.isEmpty) {
      return const _NotesEmptyState();
    }
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final bool wide = constraints.maxWidth > kNotesWideBreakpoint;
        return wide ? _buildWide(entries) : _buildNarrow(entries);
      },
    );
  }

  /// 窄屏：统计卡 + 按书卡片列表（点卡推入单书页）。
  Widget _buildNarrow(List<BookNotesEntry> entries) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(
        20,
        MiTopBarMetrics.contentTopInset,
        20,
        kShellBottomInset,
      ),
      children: <Widget>[
        NotesSummaryCard(entries: entries),
        for (final BookNotesEntry entry in entries)
          BookNotesCard(
            key: ValueKey<String>('notes-book-${entry.bookId}'),
            entry: entry,
            coverStore: widget.coverStore,
            onTap: () => unawaited(_pushBookNotes(entry)),
          ),
      ],
    );
  }

  /// 宽屏：左列书列表（选中即换右栏）+ 右侧当前书的书签列表。
  Widget _buildWide(List<BookNotesEntry> entries) {
    final BookNotesEntry selected = _selectedEntry(entries);
    return Row(
      children: <Widget>[
        SizedBox(
          width: kNotesListColumnWidth,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(
              20,
              MiTopBarMetrics.contentTopInset,
              10,
              kShellBottomInset,
            ),
            children: <Widget>[
              NotesSummaryCard(entries: entries),
              for (final BookNotesEntry entry in entries)
                BookNotesCard(
                  key: ValueKey<String>('notes-book-${entry.bookId}'),
                  entry: entry,
                  coverStore: widget.coverStore,
                  showChevron: false,
                  selected: entry.bookId == selected.bookId,
                  onTap: () => setState(() => _selectedBookId = entry.bookId),
                ),
            ],
          ),
        ),
        Expanded(
          // 切书时换一整个 pane（列表滚动位置回到顶部，排序也回到默认）。
          child: BookNotesPane(
            key: ValueKey<String>('notes-pane-${selected.bookId}'),
            entry: selected,
            onJump: (Bookmark bookmark) => unawaited(_jump(selected, bookmark)),
            padding: const EdgeInsets.fromLTRB(
              10,
              MiTopBarMetrics.contentTopInset,
              20,
              kShellBottomInset,
            ),
          ),
        ),
      ],
    );
  }
}

/// 顶部统计卡：「书签总数 N 条 / 分布在 M 本书中」。
///
/// 对应 anx-reader 笔记页顶部的两行统计（共 N 条笔记 / 共 N 本书），换成
/// mi_like 的设置分组卡：卡内说明行 + 大号数字。
class NotesSummaryCard extends StatelessWidget {
  /// 创建统计卡。
  const NotesSummaryCard({super.key, required this.entries});

  /// 全部书的汇聚结果。
  final List<BookNotesEntry> entries;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final TextStyle caption = theme.textTheme.bodySmall!.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final int total = entries.fold<int>(
      0,
      (int sum, BookNotesEntry entry) => sum + entry.count,
    );
    return SettingsGroupCard(
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text('书签总数', style: caption),
              const SizedBox(height: 4),
              Text(
                '$total 条',
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 6),
              Text('分布在 ${entries.length} 本书中', style: caption),
            ],
          ),
        ),
      ],
    );
  }
}

/// 单本书的笔记页（手机端从按书卡片推入）。
///
/// 壳 = 不透明 Mi 页底 + 钉顶 [MiTopBar]（标题 = 书名，带返回圆钮），正文 =
/// [BookNotesPane]。宽屏不走这里（右栏直接复用 pane）。
class BookNotesPage extends StatelessWidget {
  /// 创建单书笔记页。
  const BookNotesPage({super.key, required this.entry, required this.onJump});

  /// 这本书的汇聚结果。
  final BookNotesEntry entry;

  /// 点某条书签 = 回原文。
  final void Function(Bookmark bookmark) onJump;

  @override
  Widget build(BuildContext context) {
    final MiThemeMode mode = Theme.of(context).brightness == Brightness.light
        ? MiThemeMode.light
        : MiThemeMode.dark;
    return ColoredBox(
      color: MiColors.pageBackgroundFor(mode),
      child: Material(
        type: MaterialType.transparency,
        child: MiScrollBinder(
          child: Stack(
            children: <Widget>[
              Positioned.fill(
                child: BookNotesPane(
                  entry: entry,
                  onJump: onJump,
                  padding: const EdgeInsets.fromLTRB(
                    20,
                    MiTopBarMetrics.contentTopInset,
                    20,
                    40,
                  ),
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                child: MiTopBar(
                  title: entry.record.title,
                  showBack: true,
                  onBack: () => Navigator.of(context).maybePop(),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 笔记页空态（还没有任何书签）：图标 + 标题 + 一句「怎么才会有」。
class _NotesEmptyState extends StatelessWidget {
  const _NotesEmptyState();

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final Color ink = theme.colorScheme.onSurface;
    return Padding(
      padding: const EdgeInsets.only(top: MiTopBarMetrics.contentTopInset),
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 40),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(
                Icons.sticky_note_2_outlined,
                size: 56,
                color: ink.withValues(alpha: 0.28),
              ),
              const SizedBox(height: 16),
              Text(
                '还没有书签',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w400,
                  color: ink,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '阅读时点底部「书签」记下当前位置，全书书签会在这里汇总。',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  color: ink.withValues(alpha: 0.55),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
