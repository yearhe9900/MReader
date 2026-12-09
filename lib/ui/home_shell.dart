// 应用主壳层：三 tab（书架 / 笔记 / 我的）+ mi_like_ui 玻璃浮动底栏 + 绿色圆钮。
//
// ══════════════════════════════════════════════════════════════════════════════
// 结构（参考 anx-reader 的 `page/home_page.dart`）
// ══════════════════════════════════════════════════════════════════════════════
// 外层**不是** Scaffold，而是 `Stack`：子页与底栏叠放，底栏浮在最上层。子页各自
// 持有页面自带的 mi_like 壳（含自己的顶栏）——若外层再套一层 Scaffold 就会形成
// `GlassScaffold` 嵌套 `GlassScaffold`，直接违反 `UI-04`「玻璃控件不可嵌套」；
// 底栏（[GlassNavHost]）同样脱离 `GlassScaffold` 祖先浮在 Stack 最上层。
//
// 底栏形态 = **mi_like_ui 玻璃悬浮胶囊**（整组一比一移植入 `lib/ui/mi_like_ui/`，
// 与上游逐字节一致；几何/材质/动效事实源 = `MiGlassNavMetrics` / `MiGlassPalette`）。
// tab = 书架 / 笔记 / 我的，「设置」改名「我的」（图标 `SmileyBeretIconPainter`）、
// **「统计」移出底栏**、入口收进「我的」页；右侧绿色圆钮（竖点「更多」）选中
// 「书架」时弹出、切走收起，点开 `MiMenu`：添加图书 / 排序（级联规则）。MReader
// 侧只做档位退化与明暗映射（见 `glass_nav_host.dart`）。
//
// ══════════════════════════════════════════════════════════════════════════════
// 弹层宿主
// ══════════════════════════════════════════════════════════════════════════════
// 壳层本身挂一层 `MiPopupHost`：书架「更多」菜单（`MiMenu`）经它渲染在整块壳层
// 之上。缺这层时 `MiMenu` 退化成「锚点就地渲染」——面板会被底栏 / 侧栏的裁剪框
// 切掉，必须由宿主出层。
//
// ══════════════════════════════════════════════════════════════════════════════
// 底部避让
// ══════════════════════════════════════════════════════════════════════════════
// 胶囊是浮层、**不占布局高度**，各页可滚动内容必须自己留出底部空白，额度用
// [kShellBottomInset]（同 anx-reader 给 `GridView` 写 `padding: (20, 12, 20, 80)`）。
//
// ══════════════════════════════════════════════════════════════════════════════
// 宽屏自适应
// ══════════════════════════════════════════════════════════════════════════════
// `maxWidth > 600`（`kShellRailBreakpoint`，与上游 `MiBreakpoints.navRail` 的
// 严格大于口径同源）改用**玻璃侧边导航栏** [MiGlassSideNavBar]（手机/窄窗 = 浮动
// 胶囊底栏、平板/桌面 = 侧栏）。导航条目只有一份（[_navItems]）：两种形态吃同一份
// items，换形态不换语义。布局照上游 demo：页面列让出
// [MiGlassSideNavMetrics.gutterWidth]，侧栏贴左上、距左缘 railMargin、**让开状态栏**
// （`safeTop + railMargin`——edge-to-edge 后侧栏顶就在状态栏那一带）。绿圆钮
// （导入书籍）两种形态共用同一份声明（[_buildFab]）：窄窗挂底栏右侧（栏体左移让位）、
// 宽屏挂侧栏栏尾下方。档位退化（`UI-06` ②「关」档 → Material [NavigationRail]）
// 与明暗映射在 `glass_nav_host.dart` 的 [GlassSideNavHost]。
//
// 状态管理：`StatefulWidget` + `setState`（禁 Riverpod / Provider）。
import 'dart:async';

import 'package:flutter/material.dart';

import '../ai/ai_client.dart';
import '../ai/provider_store.dart';
import '../ai/rag.dart';
import '../ai/summary_cache.dart';
import '../ai/vocab_store.dart';
import '../library/library_repository.dart';
import '../meta/cover_store.dart';
import '../reader/bookmark.dart';
import '../reader/bookmark_store.dart';
import '../reader/progress_store.dart';
import '../reader/reading_prefs_store.dart';
import '../settings/settings_store.dart';
import '../settings/shelf_layout_store.dart';
import '../settings/shelf_prefs_store.dart';
import '../stats/stats_service.dart';
import '../storage/reading_data_backup_service.dart';
import '../tts/online_tts.dart';
import '../tts/tts_settings.dart';
import 'glass_nav_host.dart';
import 'scroll_sigma.dart';
import 'mi_like_ui/mi_like_ui.dart';
import 'notes_page.dart';
import 'nav_icons.dart';
import 'settings_page.dart';
import 'shelf_page.dart';
import 'stats_page.dart';
import 'vocab_page.dart';

/// 浮动底栏为各页内容预留的底部空白。胶囊高 55.4（`MiGlassNavMetrics.barHeight`）
/// + 底部外边距 24.2 ≈ 80，+ 安全区与呼吸余量取 **100**；各页把它并入自己滚动
/// 容器的 `padding.bottom`。
const double kShellBottomInset = 100;

/// 宽屏断点（超过则改用侧边导航轨）；与 anx-reader 取值一致。
const double kShellRailBreakpoint = 600;

/// 书架「更多」菜单里的**非排序**动作（`MiMenuItem.value` 槽的具体类型；
/// 排序规则的槽位直接放 `ShelfSortField`，两者靠类型区分）。
enum _ShelfMoreAction { importBook }

/// 底栏胶囊距**物理屏底**的浮起高度（`MiGlassNavMetrics` 同族实测读数，
/// **不在摆放处硬编码**——收口成常量，改实测口径只改这一行）。
///
/// ⚠️ 口径 = 距屏底，**不叠手势条 inset**：edge-to-edge 下 `Positioned.bottom`
/// 本来就量到物理屏底，再叠 `safeBottom` 会把胶囊整整抬高一个手势条（~34dp）。
/// 事实源以 `MiGlassNavMetrics` 注释与上游黄金图（`bottom: 24.2`、测试窗 inset=0）为准。
const double kShellNavBarBottomLift = 24.2;

/// 主壳层（底部导航）。
///
/// 依赖全部由组合根（`main.dart`）注入，本层不构造存储 / 仓库。
class HomeShell extends StatefulWidget {
  /// 创建主壳层。
  const HomeShell({
    super.key,
    required this.repository,
    required this.coverStore,
    required this.progressStore,
    required this.shelfPrefs,
    required this.shelfLayout,
    required this.settings,
    required this.statsService,
    required this.aiStore,
    required this.aiClient,
    this.vocabStore,
    this.summaryCache,
    this.ragStore,
    this.ttsSettings,
    this.onlineTts,
    this.bookmarkStore,
    this.readingPrefsStore,
    this.backupService,
  });

  /// 书库仓库（书架页）。
  final LibraryRepository repository;

  /// 封面存储（书架页）。
  final CoverStore coverStore;

  /// 阅读进度存储（书架页 → 阅读页）。
  final ProgressStore progressStore;

  /// 书架视图偏好（筛选 / 排序）。
  final ShelfPrefsStore shelfPrefs;

  /// 书架布局（分组归属 / 手动顺序）。
  final ShelfLayoutStore shelfLayout;

  /// 设置服务（设置页「外观」组的主题三态；同一实例已注入 `MReaderApp`，
  /// 在此**透传**给设置页——写入即由 `app.dart` 重建 `MaterialApp` 换色）。
  final SettingsStore settings;

  /// 统计服务（统计页；组合根创建的进程内唯一实例，注入各页共享）。
  final StatsService statsService;

  /// AI 配置存储（设置页 → AI 设置页）。
  final ProviderStore aiStore;

  /// AI 客户端（AI 设置页的测试连接）。
  final AiClient aiClient;

  /// 生词本存储（笔记页入口计数 + 生词本页）；`null` = 未接线：笔记页回退
  /// 占位骨架、书架划词禁用（降级口径不变）。
  final VocabStore? vocabStore;

  /// 摘要缓存（阅读页章节/全书摘要与前情回顾，`AI-04`/`AI-05`）；`null` = 未接线：
  /// 阅读页摘要入口隐藏（同款降级口径）。
  final SummaryCache? summaryCache;

  /// 问答索引存储（阅读页跟书问答，`AI-06`）；`null` = 未接线：阅读页问答入口隐藏。
  final RagIndexStore? ragStore;

  /// 朗读设置存储（阅读页 `TTS-04`/`TTS-05`）；`null` = 未接线：朗读设置入口隐藏。
  final TtsSettingsStore? ttsSettings;

  /// 在线 TTS 配置存储（阅读页 `TTS-07`）；`null` = 未接线：面板引擎选择区隐藏、
  /// 只用系统引擎（同款降级口径）。
  final OnlineTtsStore? onlineTts;

  /// 书签存储（阅读页）；`null` = 未接线：书签不落库（同款降级口径）。
  final BookmarkStore? bookmarkStore;

  /// 阅读偏好存储（字号/行距等）。
  final ReadingPrefsStore? readingPrefsStore;

  /// 阅读数据本地备份服务（「我的 → 导出 / 恢复阅读数据」）。
  final ReadingDataBackupService? backupService;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  /// 书架页句柄：底栏**绿圆钮**的「添加图书」菜单项经它转到
  /// [ShelfPageState.pickAndImport]。
  final GlobalKey<ShelfPageState> _shelfKey = GlobalKey<ShelfPageState>();

  /// 笔记页句柄：切到笔记 tab / 从阅读页返回时主动刷新书签聚合。
  final GlobalKey<NotesPageState> _notesKey = GlobalKey<NotesPageState>();

  /// 书架「更多」菜单开合（绿圆钮点开）。
  final MiMenuController _shelfMoreMenu = MiMenuController();

  /// 当前底栏下标。
  int _index = 0;

  /// 书架是否处于**就地搜索态**（`ShelfPage.onSearchActiveChanged` 上报）。
  ///
  /// 搜索态照参考素材是整屏无 App 级导航的 ⇒ 底栏 / 侧栏 / 绿圆钮整组卸掉，
  /// 退出搜索态再装回来（上游分类页同款）。
  bool _shelfSearching = false;

  @override
  void initState() {
    super.initState();
    // 「更多」菜单的选中态 / 副标题读的是排序偏好：偏好一变就重建圆钮子树，
    // 否则菜单会一直显示展开那一刻的旧勾号（`MiMenu` 的 groups 是构造入参）。
    widget.shelfPrefs.addListener(_onShelfPrefsChanged);
  }

  @override
  void dispose() {
    widget.shelfPrefs.removeListener(_onShelfPrefsChanged);
    _shelfMoreMenu.dispose();
    super.dispose();
  }

  void _onShelfPrefsChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  /// 底栏标签（顺序即下标语义，**勿任意重排**）：书架 / 笔记 / 我的。
  ///   · **无「统计」tab**——统计页入口收进「我的」页（`onOpenStats`）；
  ///   · **「设置」改名「我的」**（图标 `SmileyBeretIconPainter`）。
  /// 图标 painter 的墨色随明暗模式（[MiColors.foregroundFor]）⇒ 在 build 里
  /// 组装，不是常量。
  List<MiGlassNavItem> _navItems(MiThemeMode mode) {
    final Color ink = MiColors.foregroundFor(mode);
    return <MiGlassNavItem>[
      MiGlassNavItem(label: '书架', painter: ShelfBooksIconPainter(ink)),
      MiGlassNavItem(label: '笔记', painter: NotesIconPainter(ink)),
      MiGlassNavItem(label: '我的', painter: SmileyBeretIconPainter(ink)),
    ];
  }

  /// 三个 tab 的内容页。每页**自带** mi_like 壳（顶栏 + 不透明正文），
  /// 本壳层只负责「选哪一页」与「底栏」。**统计页不在其中**（移出底栏）——
  /// 入口收进「我的」页（`SettingsPage.onOpenStats`），从那里推入。
  List<Widget> _buildPages() => <Widget>[
    ShelfPage(
      key: _shelfKey,
      repository: widget.repository,
      coverStore: widget.coverStore,
      progressStore: widget.progressStore,
      shelfPrefs: widget.shelfPrefs,
      shelfLayout: widget.shelfLayout,
      statsService: widget.statsService,
      aiStore: widget.aiStore,
      aiClient: widget.aiClient,
      vocabStore: widget.vocabStore,
      summaryCache: widget.summaryCache,
      ragStore: widget.ragStore,
      ttsSettings: widget.ttsSettings,
      onlineTts: widget.onlineTts,
      bookmarkStore: widget.bookmarkStore,
      readingPrefsStore: widget.readingPrefsStore,
      onSearchActiveChanged: (bool active) {
        if (active == _shelfSearching) return;
        setState(() => _shelfSearching = active);
      },
    ),
    NotesPage(
      key: _notesKey,
      vocabStore: widget.vocabStore,
      bookmarkStore: widget.bookmarkStore,
      repository: widget.repository,
      // 生词本页依赖全在壳层（仓库 / 进度 / AI / 统计），由回调就地组装——
      // 笔记页只留「计数 + 入口」两个字段，不背开书管道的依赖。
      onOpenVocab: widget.vocabStore == null
          ? null
          : () => unawaited(_openVocabPage()),
      onOpenBookmark: widget.bookmarkStore == null
          ? null
          : _openBookmark,
    ),
    SettingsPage(
      settings: widget.settings,
      aiStore: widget.aiStore,
      aiClient: widget.aiClient,
      onlineTts: widget.onlineTts,
      backupService: widget.backupService,
      onOpenStats: () => unawaited(_openStatsPage()),
    ),
  ];

  /// push 生词本页（词条点击跳回原文的开书依赖在此组装）。
  Future<void> _openVocabPage() {
    final VocabStore? vocab = widget.vocabStore;
    if (vocab == null) return Future<void>.value();
    return Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => VocabPage(
          repository: widget.repository,
          progressStore: widget.progressStore,
          vocabStore: vocab,
          aiStore: widget.aiStore,
          aiClient: widget.aiClient,
          statsService: widget.statsService,
          summaryCache: widget.summaryCache,
          ragStore: widget.ragStore,
          ttsSettings: widget.ttsSettings,
          onlineTts: widget.onlineTts,
          bookmarkStore: widget.bookmarkStore,
          readingPrefsStore: widget.readingPrefsStore,
        ),
      ),
    );
  }

  /// push 统计页（统计移出底栏后，「我的」页的唯一入口）。依赖同源（组合根
  /// 注入的 [StatsService] / [LibraryRepository]）；统计页自带 mi_like 壳
  /// 顶栏与返回键（`canPop` 时显示）。
  Future<void> _openStatsPage() {
    return Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => StatsPage(
          service: widget.statsService,
          repository: widget.repository,
        ),
      ),
    );
  }

  void _select(int index) {
    if (index == _index) return;
    // 切走会连圆钮一起收走 ⇒ 菜单跟着收，否则面板会留在新 tab 的页面上。
    _shelfMoreMenu.close();
    setState(() => _index = index);
    if (index == 1) {
      // 笔记页常驻 IndexedStack；切回时刷新书签聚合（阅读页新增的书签）。
      unawaited(_notesKey.currentState?.reload() ?? Future<void>.value());
    }
  }

  /// 笔记页书签点击：复用书架开书管道，并把书签坐标作为初始落点。
  Future<void> _openBookmark(Bookmark bookmark) async {
    final ShelfPageState? shelf = _shelfKey.currentState;
    if (shelf == null) return;
    await shelf.openBookmark(bookmark);
  }

  /// 导入书籍 / 排序的入口圆钮（**两种导航形态共用同一份声明**，上游口径）：
  /// 窄窗挂底栏右侧（栏体左移让位）、宽屏挂侧栏栏尾下方；显隐契约、弹出曲线与
  /// 直径/间距 token 两种形态逐帧同源（选中「书架」= `tabIndex 0` 时弹出）。
  ///
  /// glyph = **竖点「更多」**，点开 mi_like [MiMenu]（`添加图书` / `排序 →` 级联
  /// 各排序规则）。锚点取整枚圆钮：面板右缘与圆钮右缘对齐（只包 glyph 会内缩），
  /// 圆钮贴着屏底 ⇒ 下方放不下，面板自然翻到圆钮**上方**。
  MiGlassNavFab _buildFab() {
    final MiThemeMode mode = navThemeModeOf(context);
    return MiGlassNavFab(
      tabIndex: 0,
      // [MiMenu] **不劫持**触发器点按：圆钮自己的 onTap 负责开合。
      onTap: _shelfMoreMenu.toggle,
      child: MiMenu(
        controller: _shelfMoreMenu,
        themeMode: mode,
        groups: _shelfMoreMenuGroups(),
        onSelected: _onShelfMoreSelected,
        child: SizedBox(
          width: MiGlassNavMetrics.fabDiameter,
          height: MiGlassNavMetrics.fabDiameter,
          child: Center(
            child: Semantics(
              label: '更多',
              button: true,
              child: CustomPaint(
                painter: MoreVerticalIconPainter(Colors.white),
                size: const Size(4, 18),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// 「更多」菜单内容（`value` 槽：`ShelfSortField` = 排序规则，其余见
  /// [_ShelfMoreAction]）。排序项带子菜单 ⇒ 点开第二级，首行返回上级。
  /// **只做降序**（2026-11-05 拍板）：不给方向切换入口，方向一律保持降序。
  List<MiMenuGroup> _shelfMoreMenuGroups() {
    final ShelfPrefs prefs = widget.shelfPrefs.prefs;
    return <MiMenuGroup>[
      MiMenuGroup(<MiMenuItem>[
        // 「排序」在上、「添加图书」在下（2026-11-05 拍板）。
        MiMenuItem(
          label: '排序',
          // 二级页看不到一级项的副标题 ⇒ 当前生效的规则挂在触发器这行。
          subtitle: shelfSortLabel(prefs.sortField),
          children: <MiMenuItem>[
            // 「手动排序」当前没有重排入口（拖拽已下线），先不提供该选项；
            // 枚举与旧数据读取保留，等重排 UI 落地后再恢复。
            for (final ShelfSortField field in ShelfSortField.values
                .where((ShelfSortField f) => f != ShelfSortField.manual))
              MiMenuItem(
                label: shelfSortLabel(field),
                selected: prefs.sortField == field,
                value: field,
              ),
          ],
        ),
        const MiMenuItem(
          label: '添加图书',
          value: _ShelfMoreAction.importBook,
        ),
      ]),
    ];
  }

  void _onShelfMoreSelected(MiMenuSelection selection) {
    final Object? value = selection.item.value;
    if (value is ShelfSortField) {
      unawaited(_setShelfSort(value));
      return;
    }
    if (value == _ShelfMoreAction.importBook) {
      _shelfKey.currentState?.pickAndImport();
    }
  }

  /// 按 [field] 排序，**方向恒为降序**。
  ///
  /// `setSortField` 在「同字段再点」时会翻方向（列表界面的通行手感），这里
  /// 刻意不走它：升序没有 UI 入口（拍板），只在残留旧数据时把方向拉回降序。
  Future<void> _setShelfSort(ShelfSortField field) async {
    final ShelfPrefs prefs = widget.shelfPrefs.prefs;
    if (prefs.sortField != field) {
      // 换规则时 `setSortField` 自带 `sortAscending = false`。
      await widget.shelfPrefs.setSortField(field);
      return;
    }
    if (prefs.sortAscending) {
      await widget.shelfPrefs.setSortAscending(false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final List<Widget> pages = _buildPages();
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        // 与上游 `MiBreakpoints.usesSideNav` 同口径：**严格大于** 600 才切侧栏。
        final bool sideNav = constraints.maxWidth > kShellRailBreakpoint;
        // 弹层单点渲染层（`MiPopupHost`）：书架「更多」菜单注册到它、由它在
        // 整块壳层之上渲染 —— 不往页面栈里插子级（插子级会让后续子树重建）。
        return MiPopupHost(child: _buildLayout(pages, sideNav));
      },
    );
  }

  /// 统一布局（上游 `demo_app.dart` 同构）：底栏 ⇄ 侧栏切换时**页面恒为
  /// Stack 第一个子级、位置只改 `left`**——Element 不重建，切形态时各页
  /// 滚动位置与页内状态保留。
  Widget _buildLayout(List<Widget> pages, bool sideNav) {
    final MiThemeMode mode = navThemeModeOf(context);
    final List<MiGlassNavItem> items = _navItems(mode);
    // edge-to-edge 后内容铺到状态栏 / 手势条下面，浮层类元素要让开顶部安全区
    // （侧栏顶）。底栏**不需要** bottom inset——浮起口径本身就是距物理屏底 24.2
    // （见 [kShellNavBarBottomLift]）。
    final double safeTop = MediaQuery.paddingOf(context).top;
    // 页底色：与各页（书架 [shelfGradientBackground] 的 base）同源取
    // `scaffoldBackgroundColor`，铺满**整个窗口**（含侧栏那一列）——侧栏列
    // 若不铺页底色，露出的就是窗口底色，浅色下与页面之间会出现一道色差。
    final Color pageBg = Theme.of(context).scaffoldBackgroundColor;
    return ColoredBox(
      color: pageBg,
      child: Stack(
        children: <Widget>[
          Positioned(
            // 搜索态：整页让满宽（底栏 / 侧栏都卸掉，见 [_shelfSearching]）。
            left: sideNav && !_shelfSearching
                ? MiGlassSideNavMetrics.gutterWidth
                : 0,
            top: 0,
            right: 0,
            bottom: 0,
            // [IndexedStack] 让三页都保活（切回书架时滚动位置与筛选不丢），
            // 非当前页不绘制、不参与命中测试。
            child: IndexedStack(index: _index, children: pages),
          ),
          if (sideNav && !_shelfSearching)
            // 侧栏贴顶对齐、距画面左缘与安全区各一档留白（与底部栏距屏底一档
            // 留白同一口径）；栏体自身收缩到内容高。一定要让开状态栏：铺满窗口
            // 后侧栏顶就在状态栏那一带。
            Positioned(
              left: 0,
              top: 0,
              bottom: 0,
              width: MiGlassSideNavMetrics.gutterWidth,
              child: Padding(
                padding: EdgeInsets.only(
                  left: MiGlassSideNavMetrics.railMargin,
                  top: safeTop + MiGlassSideNavMetrics.railMargin,
                ),
                child: Align(
                  alignment: Alignment.topLeft,
                  child: ValueListenableBuilder<double>(
                    // 栏体磨砂的 σ 随滚动速度降档（`ScrollSigma.shared`：书架
                    // 滚动时 backdrop 每帧重算，运动掩蔽下压 σ、停稳回满档）。
                    valueListenable: ScrollSigma.shared,
                    builder: (BuildContext context, double sigmaScale, _) =>
                        GlassSideNavHost(
                      items: items,
                      selectedIndex: _index,
                      onTabSelected: _select,
                      themeMode: mode,
                      // 绿色圆钮挂在栏尾下方（选中「书架」时弹出）。
                      fab: _buildFab(),
                      sigmaScale: sigmaScale,
                    ),
                  ),
                ),
              ),
            )
          else if (!_shelfSearching)
            // 窄屏（手机 / 窄窗）：内容 + 浮动胶囊底栏 + 绿色圆钮。
            // 搜索态不画（见 [_shelfSearching]）。
            //
            // ⚠️ **必须是 `Stack + Positioned` 而非 `Scaffold.bottomNavigationBar`**：
            // 玻璃底栏的 [BackdropFilter] 需要采样**栏下方**的内容才能出磨砂效果；
            // 放进 `bottomNavigationBar` 时底栏在内容**之上**，采样不到正文，
            // 磨砂会退化成一块纯色。
            //
            // 栏体浮起 24.2dp：edge-to-edge 下 `bottom` 直接量到物理屏底，
            // **不叠手势条 inset**（叠了会整抬一个手势条，见 [kShellNavBarBottomLift] 注）。
            Positioned(
              left: 0,
              right: 0,
              bottom: kShellNavBarBottomLift,
              child: ValueListenableBuilder<double>(
                // 栏体磨砂的 σ 随滚动速度降档（同侧栏；`ScrollSigma.shared`）。
                valueListenable: ScrollSigma.shared,
                builder: (BuildContext context, double sigmaScale, _) =>
                    GlassNavHost(
                  items: items,
                  selectedIndex: _index,
                  onTabSelected: _select,
                  themeMode: mode,
                  fab: _buildFab(),
                  sigmaScale: sigmaScale,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
