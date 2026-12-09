// 笔记汇聚页：书签（跨书聚合）+ 生词本入口。
//
// 书签 = 已落地能力：`BookmarkStore.loadAll()` 扫描 `bookmarks/` 下所有书签文件，
// 按创建时间倒序展示；点击经 [onOpenBookmark]（HomeShell 注入，复用书架的
// 开书管道与 `ReaderPage.initialProgress`）跳回原文。生词本入口保持原行为。
//
// 划线 / 批注仍属后续标注能力；本页只保留一行轻提示，不再占据整页占位面积。
// 视觉红线（`UI-04`）：内容不透明（页底取 Mi 页底色），浮层与导航层才用玻璃。
import 'dart:async';

import 'package:flutter/material.dart';

import '../ai/vocab_store.dart';
import '../library/book_record.dart';
import '../library/library_repository.dart';
import '../reader/bookmark.dart';
import '../reader/bookmark_store.dart';
import 'content_constraints.dart';
import 'home_shell.dart' show kShellBottomInset;
import 'mi_like_ui/mi_like_ui.dart'
    show MiColors, MiScrollBinder, MiThemeMode, MiTopBar, MiTopBarMetrics;
import 'placeholder_page.dart';
import 'settings_kit.dart';

/// 笔记页。
class NotesPage extends StatefulWidget {
  /// 创建笔记页。
  const NotesPage({
    super.key,
    this.vocabStore,
    this.bookmarkStore,
    this.repository,
    this.onOpenVocab,
    this.onOpenBookmark,
  });

  /// 生词本存储（读词条数 + 订阅刷新）；null = 未接线。
  final VocabStore? vocabStore;

  /// 书签存储（跨书聚合）；null = 未接线。
  final BookmarkStore? bookmarkStore;

  /// 书库仓库（书签行解析书名）；null = 降级显示 bookId。
  final LibraryRepository? repository;

  /// 「生词本」入口回调（push `VocabPage`）；null = 无入口。
  final VoidCallback? onOpenVocab;

  /// 点击书签 → 打开原文；null = 只读展示。
  final Future<void> Function(Bookmark bookmark)? onOpenBookmark;

  @override
  State<NotesPage> createState() => NotesPageState();
}

/// 公开 State：HomeShell 在切到笔记 tab / 从阅读页返回时可主动刷新。
class NotesPageState extends State<NotesPage> {
  List<Bookmark> _bookmarks = const <Bookmark>[];
  Map<String, String> _titles = const <String, String>{};
  bool _loading = false;
  int _loadSeq = 0;

  @override
  void initState() {
    super.initState();
    widget.vocabStore?.addListener(_onStoreChanged);
    unawaited(reload());
  }

  @override
  void didUpdateWidget(covariant NotesPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.vocabStore, widget.vocabStore)) {
      oldWidget.vocabStore?.removeListener(_onStoreChanged);
      widget.vocabStore?.addListener(_onStoreChanged);
    }
    if (!identical(oldWidget.bookmarkStore, widget.bookmarkStore) ||
        !identical(oldWidget.repository, widget.repository)) {
      unawaited(reload());
    }
  }

  @override
  void dispose() {
    widget.vocabStore?.removeListener(_onStoreChanged);
    super.dispose();
  }

  void _onStoreChanged() {
    if (mounted) setState(() {});
  }

  /// 重新读取书签与书名映射（切 tab / 从阅读页返回 / 外部变化时调用）。
  Future<void> reload() async {
    final BookmarkStore? store = widget.bookmarkStore;
    if (store == null) {
      if (mounted) {
        setState(() {
          _bookmarks = const <Bookmark>[];
          _titles = const <String, String>{};
          _loading = false;
        });
      }
      return;
    }
    final int seq = ++_loadSeq;
    if (mounted) setState(() => _loading = true);
    try {
      final List<Bookmark> marks = await store.loadAll();
      final Map<String, String> titles = <String, String>{};
      final LibraryRepository? repo = widget.repository;
      if (repo != null) {
        try {
          final List<BookRecord> books = await repo.loadBooks();
          for (final BookRecord b in books) {
            titles[b.bookId] = b.title;
          }
        } catch (_) {
          // 书名解析失败只影响展示，书签仍显示 chapterTitle / bookId。
        }
      }
      if (!mounted || seq != _loadSeq) return;
      setState(() {
        _bookmarks = marks;
        _titles = titles;
        _loading = false;
      });
    } catch (_) {
      if (!mounted || seq != _loadSeq) return;
      setState(() => _loading = false);
    }
  }

  Future<void> _openBookmark(Bookmark bookmark) async {
    final Future<void> Function(Bookmark)? open = widget.onOpenBookmark;
    if (open == null) return;
    await open(bookmark);
    if (mounted) unawaited(reload());
  }

  @override
  Widget build(BuildContext context) {
    final VocabStore? vocab = widget.vocabStore;
    final bool anyStore = vocab != null || widget.bookmarkStore != null;
    if (!anyStore) {
      // 都未接线：保持既有占位骨架（测试 / 降级形态）。
      return const PlaceholderPage(
        title: '笔记',
        icon: Icons.sticky_note_2_outlined,
        message: '书签、划线、批注与生词将在这里汇聚，并可跳回原文。',
        hint: '依赖阅读页标注能力，本轮先提供入口。',
      );
    }
    final ThemeData theme = Theme.of(context);
    final int vocabCount = vocab?.entries.length ?? 0;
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
                child: AppContentConstraints(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(
                      16,
                      MiTopBarMetrics.contentTopInset,
                      16,
                      kShellBottomInset,
                    ),
                    children: <Widget>[
                      if (vocab != null)
                        SettingsGroupCard(
                          children: <Widget>[
                            SettingsTile(
                              icon: Icons.book_outlined,
                              accent: SettingsAccents.green,
                              title: '生词本',
                              subtitle: vocabCount == 0
                                  ? '暂无生词，释义面板可存入'
                                  : '点击进入，长按词条可删除',
                              value: '$vocabCount 条',
                              onTap: widget.onOpenVocab,
                            ),
                          ],
                        ),
                      if (widget.bookmarkStore != null) ...<Widget>[
                        const SizedBox(height: 18),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: Row(
                            children: <Widget>[
                              Text(
                                '书签',
                                style: theme.textTheme.titleSmall?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const Spacer(),
                              if (_loading)
                                const SizedBox(
                                  width: 14,
                                  height: 14,
                                  child:
                                      CircularProgressIndicator(strokeWidth: 2),
                                )
                              else
                                Text(
                                  '${_bookmarks.length} 条',
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color:
                                        theme.colorScheme.onSurfaceVariant,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 8),
                        if (_bookmarks.isEmpty)
                          Padding(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 20),
                            child: Text(
                              _loading ? '正在读取书签…' : '还没有书签。阅读页「书签」可随手标记当前位置。',
                              textAlign: TextAlign.center,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          )
                        else
                          SettingsGroupCard(
                            children: <Widget>[
                              for (final Bookmark bookmark in _bookmarks)
                                SettingsTile(
                                  key: Key(
                                      'note-bookmark-${bookmark.bookId}-${bookmark.createdAt}'),
                                  icon: Icons.bookmark_outline,
                                  accent: SettingsAccents.blue,
                                  title: _titles[bookmark.bookId] ??
                                      bookmark.bookId,
                                  subtitle: bookmark.chapterTitle.isEmpty
                                      ? '书签'
                                      : bookmark.chapterTitle,
                                  value: _dateLabel(bookmark.createdAt),
                                  onTap: widget.onOpenBookmark == null
                                      ? null
                                      : () => unawaited(
                                          _openBookmark(bookmark)),
                                ),
                            ],
                          ),
                      ],
                      const SizedBox(height: 20),
                      Text(
                        '划线 / 批注整理功能将在后续版本提供。',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.outline,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Positioned(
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

  static String _dateLabel(int ms) {
    final DateTime d = DateTime.fromMillisecondsSinceEpoch(ms);
    final DateTime now = DateTime.now();
    if (d.year == now.year && d.month == now.month && d.day == now.day) {
      return '今天';
    }
    return '${d.month}月${d.day}日';
  }
}
