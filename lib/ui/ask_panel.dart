// 跟书问答面板（`AI-06` / F5 流程的 UI 收口）。
//
// 验收映射：
//   · F5 逐字流程：输入问题 → 本地检索 Top-K 片段 → 范围行「将发送 K 个片段，
//     共 X 字」→ 流式答案 + 引用条目 → 点引用关面板跳原文；零片段时直接展示
//     「书中未提及」（不发请求，`AI-06` ②）；
//   · `AI-06` ③ 不发全书：范围行字数即实际发送字数（rag 层已封顶）；
//   · `AI-08` ① 流式 / 可取消 / ② 失败回显可重试（[RagJob] + 底座错误分类）；
//   · `AI-09` ① 范围行常驻（本次实际发送的片段数与字数）。
//
// 形制照 [showSummarySheet]（五态 body + 范围行 + 动作行）+
// [SearchSheet]（输入框 + 提交按钮 + 引用列表 onJump 回调）。
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../ai/ai_client.dart';
import '../ai/chat_history.dart';
import '../ai/provider_config.dart';
import '../ai/provider_store.dart';
import '../ai/rag.dart';
import '../format/book_source.dart';
import 'mi_like_ui/mi_like_ui.dart'
    show
        MiButton,
        MiButtonPalette,
        MiButtonVariant,
        MiColors,
        MiDialog,
        MiDialogAction,
        MiDialogActionStyle,
        MiDimens,
        MiFloatingActionButton,
        MiPressable,
        MiSearchBarPalette,
        MiSettingsPalette,
        MiSnackbar,
        MiTheme,
        MiThemeMode,
        MiTypography,
        showMiDialog;
import 'mi_sheet.dart';
import 'settings_kit.dart' show SettingsKitMetrics;

/// 弹出 AI 对话面板（mi_like 抽屉；对话栏形态：消息记录 + 底部输入条）。
///
/// 引用跳转的关面板由**本函数**经抽屉 `close()` 收口（滑出动画后摘路由），
/// [onJump] 只负责跳转 —— 与 [SearchSheet.onJump] 的「调用方关面板」契约等价，
/// 收口动画归抽屉统一播放。
///
/// [onSummary] / [onEntities] / [onRecap] 为**空态快捷建议**（旧 AI 功能面板的
/// 三个入口）：非 null 时在对话为空时渲染为建议胶囊，点击后先收起本抽屉再执行。
void showAskSheet(
  BuildContext context, {
  required ProviderStore aiStore,
  required AiClient aiClient,
  required Future<RagIndex> Function() ensureIndex,
  required Future<String> Function(int) loadText,
  required void Function(SearchHit hit, String query) onJump,
  String? bookTitle,
  String? chapterTitle,
  int? progressPercent,
  List<AiChatTurn>? history,
  ValueChanged<List<AiChatTurn>>? onHistoryChanged,
  VoidCallback? onSummary,
  VoidCallback? onEntities,
  VoidCallback? onRecap,
}) {
  showMiSheet(
    context: context,
    // Agent 对话抽屉：默认接近全屏（88%），保留阅读页上沿可见。
    maxHeightFactor: 0.88,
    builder: (BuildContext sheetContext, VoidCallback close) {
      // 快捷建议：先收起抽屉（滑出动画交给抽屉），再执行原功能入口。
      VoidCallback? wrap(VoidCallback? action) {
        if (action == null) return null;
        return () {
          close();
          action();
        };
      }

      return _AskSheet(
        aiStore: aiStore,
        aiClient: aiClient,
        ensureIndex: ensureIndex,
        loadText: loadText,
        onJump: (SearchHit hit, String query) {
          close();
          onJump(hit, query);
        },
        bookTitle: bookTitle,
        chapterTitle: chapterTitle,
        progressPercent: progressPercent,
        history: history,
        onHistoryChanged: onHistoryChanged,
        onSummary: wrap(onSummary),
        onEntities: wrap(onEntities),
        onRecap: wrap(onRecap),
      );
    },
  );
}

class _AskSheet extends StatefulWidget {
  const _AskSheet({
    required this.aiStore,
    required this.aiClient,
    required this.ensureIndex,
    required this.loadText,
    required this.onJump,
    this.bookTitle,
    this.chapterTitle,
    this.progressPercent,
    this.history,
    this.onHistoryChanged,
    this.onSummary,
    this.onEntities,
    this.onRecap,
  });

  final ProviderStore aiStore;
  final AiClient aiClient;
  final Future<RagIndex> Function() ensureIndex;
  final Future<String> Function(int) loadText;

  /// 点引用：调用方负责关弹窗 + 跳转（与 [SearchSheet.onJump] 同契约；
  /// query = 当前问题，阅读页写入高亮）。
  final void Function(SearchHit hit, String query) onJump;

  /// 顶部上下文行：书名 / 当前章 / 已读百分比（null = 不显示对应片段）。
  final String? bookTitle;
  final String? chapterTitle;
  final int? progressPercent;

  /// 跨抽屉开关保留的对话记录（阅读页持有；null = 仅本抽屉生命周期）。
  final List<AiChatTurn>? history;

  /// 对话记录变化回传（阅读页保存，下次打开可继续）。
  final ValueChanged<List<AiChatTurn>>? onHistoryChanged;

  /// 空态快捷建议（均为 null 时不显示建议区）。
  final VoidCallback? onSummary;
  final VoidCallback? onEntities;
  final VoidCallback? onRecap;

  @override
  State<_AskSheet> createState() => _AskSheetState();
}

class _AskSheetState extends State<_AskSheet> {
  final TextEditingController _input = TextEditingController();
  final ScrollController _scroll = ScrollController();

  AiProviderConfig? _config;
  String? _key;
  bool _preparing = true;

  /// 已完成的轮次（对话记录；当前轮仍走下面这组「单轮」字段以便流式更新）。
  late final List<AiChatTurn> _history =
      List<AiChatTurn>.of(widget.history ?? const <AiChatTurn>[]);

  /// 输入条左侧「+」的快捷指令托盘是否展开。
  bool _showTools = false;

  /// 已提交的问题（重试沿用；`''` = 尚未提问）。
  String _question = '';

  bool _retrieving = false;
  List<RagSnippet> _snippets = <RagSnippet>[];
  int _sentChars = 0;

  bool _running = false;
  String _out = '';
  String? _err;

  /// 零片段直答「书中未提及」（`AI-06` ②：不发请求）。
  bool _localAnswer = false;

  RagJob? _job;

  @override
  void initState() {
    super.initState();
    _prepare();
  }

  @override
  void dispose() {
    _job?.cancel(); // 离开面板即中止在途请求（`AI-08` ①）。
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  /// 配置路由（`AI-01`：对话用途优先，回退摘要）→ 读密钥。
  Future<void> _prepare() async {
    final AiProviderConfig? cfg =
        widget.aiStore.configFor(AiUseCase.chat) ??
            widget.aiStore.configFor(AiUseCase.summarize);
    if (cfg == null) {
      if (!mounted) return;
      final String msg =
          '尚未配置 AI 服务：请先在「设置 → AI 服务」中添加配置并勾选用途';
      setState(() {
        _preparing = false;
        _err = msg;
      });
      _showErrorDialog('提示', msg);
      return;
    }
    String? key;
    try {
      key = await widget.aiStore.readApiKey(cfg.id);
    } catch (_) {
      key = null;
    }
    if (!mounted) return;
    if (key == null || key.isEmpty) {
      final String msg = '尚未设置 API Key：请在该配置中填写密钥';
      setState(() {
        _config = cfg;
        _preparing = false;
        _err = msg;
      });
      _showErrorDialog('提示', msg);
      return;
    }
    setState(() {
      _config = cfg;
      _key = key;
      _preparing = false;
    });
  }

  bool get _canSend =>
      !_preparing &&
      !_running &&
      !_retrieving &&
      _config != null &&
      _key != null;

  /// 提交（或重试）当前问题：检索 → 范围行 → 流式作答。
  ///
  /// 输入框非空时以输入为准（新问题，上一轮归档进对话记录）；为空时回落上一次
  /// 问题（重试当前轮）。
  Future<void> _submit() async {
    final String typed = _input.text.trim();
    final String raw = typed.isNotEmpty ? typed : _question;
    final AiProviderConfig? cfg = _config;
    final String? key = _key;
    if (raw.isEmpty || cfg == null || key == null || !_canSend) return;
    _job?.cancel();
    if (typed.isNotEmpty) {
      _archiveCurrent();
      _input.clear();
    }
    setState(() {
      _question = raw;
      _retrieving = true;
      _running = false;
      _err = null;
      _out = '';
      _snippets = <RagSnippet>[];
      _sentChars = 0;
      _localAnswer = false;
    });
    _scrollToBottom();

    List<RagSnippet> snippets;
    try {
      final RagIndex index = await widget.ensureIndex();
      snippets = await retrieveSnippets(
        question: raw,
        index: index,
        loadText: widget.loadText,
      );
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _retrieving = false;
        _err = '检索失败：$error';
      });
      _showErrorDialog('问答失败', '检索失败：$error');
      return;
    }
    if (!mounted) return;
    if (snippets.isEmpty) {
      // `AI-06` ②：书内无相关信息 → 不发请求，直接「书中未提及」。
      setState(() {
        _retrieving = false;
        _localAnswer = true;
        _out = '书中未提及。';
      });
      _scrollToBottom();
      _notifyHistory();
      return;
    }
    setState(() {
      _retrieving = false;
      _snippets = snippets;
      _sentChars =
          snippets.fold(0, (int sum, RagSnippet s) => sum + s.text.length);
    });
    _scrollToBottom();
    _start(cfg, key);
  }

  /// 把当前轮归档进对话记录（仅在已有答案时；失败 / 空轮不占位）。
  void _archiveCurrent() {
    if (_question.isEmpty || _out.isEmpty) return;
    _history.add(AiChatTurn(
      question: _question,
      answer: _out,
      snippets: _snippets,
    ));
    widget.onHistoryChanged?.call(List<AiChatTurn>.unmodifiable(_history));
  }

  /// 回传「历史 + 当前已完成轮」：收起抽屉后重新打开仍能看到刚才的回答。
  void _notifyHistory() {
    final List<AiChatTurn> turns = List<AiChatTurn>.of(_history);
    if (_question.isNotEmpty && _out.isNotEmpty) {
      turns.add(AiChatTurn(
        question: _question,
        answer: _out,
        snippets: _snippets,
      ));
    }
    widget.onHistoryChanged?.call(List<AiChatTurn>.unmodifiable(turns));
  }

  /// 新内容落地后把对话滚到底（帧后执行，避免 build 期访问 position）。
  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      _scroll.jumpTo(_scroll.position.maxScrollExtent);
    });
  }

  /// 发起流式作答（`AI-08` ①③：单作业在途，连点不并发）。
  void _start(AiProviderConfig cfg, String key) {
    final RagJob job = RagJob(
      client: widget.aiClient,
      config: cfg,
      apiKey: key,
    );
    _job = job;
    setState(() {
      _running = true;
      _err = null;
      _out = '';
    });
    job
        .ask(
          question: _question,
          snippets: _snippets,
          onDelta: (String d) {
            if (!mounted) return;
            setState(() => _out += d);
            _scrollToBottom();
          },
        )
        .then((RagOutcome outcome) {
          if (!mounted) return;
          setState(() {
            _running = false;
            // 「已停止」是用户主动中断的回执、不是错误 → 不弹框（静默回空闲）。
            if (outcome.cancelled && _out.isEmpty) _err = '已停止';
          });
          _scrollToBottom();
          _notifyHistory();
        })
        .catchError((Object error) {
          if (!mounted) return;
          final String msg = error is AiException ? error.message : '$error';
          setState(() {
            _running = false;
            _err = msg;
          });
          _notifyHistory();
          _showErrorDialog('问答失败', msg);
        });
  }

  /// 中途停止（`AI-08` ①）：保留已生成的部分。
  void _stop() {
    _job?.cancel();
    if (mounted) {
      setState(() => _running = false);
      _notifyHistory();
    }
  }

  /// 复制答案。
  void _copy() {
    if (_out.isEmpty) return;
    Clipboard.setData(ClipboardData(text: _out));
    MiSnackbar.show(context, message: '答案已复制');
  }

  /// 本次上下文范围说明（`AI-09` ①：面板常驻可见；F5 原文措辞）。
  String get _scopeLine {
    if (_localAnswer) {
      return '未检索到相关片段（0 个），已直接回答「书中未提及」';
    }
    if (_snippets.isNotEmpty) {
      return '将发送 ${_snippets.length} 个片段，共 $_sentChars 字';
    }
    return '本地 BM25 检索 Top-$kRagTopK 片段作答，不发送全书';
  }

  bool get _doneOk =>
      !_preparing && !_retrieving && !_running && _err == null && _out.isNotEmpty;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final bool hasQuickActions = widget.onSummary != null ||
        widget.onEntities != null ||
        widget.onRecap != null;
    final bool showActions = _err != null || _doneOk;
    return Column(
      mainAxisSize: MainAxisSize.max,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _buildAgentHeader(theme),
        _buildContextRow(theme),
        Expanded(child: _buildConversation(theme, hasQuickActions)),
        if (_showTools && hasQuickActions)
          _buildToolTray(theme),
        if (showActions) ...<Widget>[
          const SizedBox(height: 6),
          _buildActions(theme),
        ],
        const SizedBox(height: 8),
        _buildComposer(theme),
        const SizedBox(height: 6),
      ],
    );
  }

  /// Agent 头部：身份 + 在线状态 + 新对话 / 关闭（mi_like 明暗配方）。
  Widget _buildAgentHeader(ThemeData theme) {
    final MiThemeMode mode = MiTheme.modeOf(context);
    final Color ink = MiSettingsPalette.labelFor(mode);
    final Color secondary = MiSettingsPalette.secondaryFor(mode);
    final Color surface = MiSettingsPalette.cardFor(mode);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 2, 10, 4),
      child: Row(
        children: <Widget>[
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: MiColors.foregroundFor(mode),
              borderRadius: BorderRadius.circular(MiDimens.radiusMd),
            ),
            child: Icon(Icons.auto_awesome, size: 17, color: surface),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  'AI 阅读助手',
                  key: const Key('ask-title'),
                  style: MiTypography.dialogAction.copyWith(color: ink),
                ),
                const SizedBox(height: 3),
                Row(
                  children: <Widget>[
                    Container(
                      width: 5,
                      height: 5,
                      decoration: BoxDecoration(
                        color: MiColors.fabGreenFor(mode),
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                    const SizedBox(width: 5),
                    Text(
                      '已读本书 · 上下文已同步',
                      style: MiTypography.navLabelFor(mode)
                          .copyWith(color: secondary),
                    ),
                  ],
                ),
              ],
            ),
          ),
          _miIconButton(
            key: const Key('ask-new-chat'),
            tooltip: '新对话',
            icon: Icons.add_comment_outlined,
            onPressed: _newChat,
          ),
          const SizedBox(width: 4),
          _miIconButton(
            key: const Key('ask-close'),
            tooltip: '关闭',
            icon: Icons.close,
            onPressed: () => Navigator.of(context).maybePop(),
          ),
        ],
      ),
    );
  }

  /// mi_like 圆形图标钮（底色 = 设置行按压灰；墨色 = 主前景）。
  Widget _miIconButton({
    required Key key,
    required String tooltip,
    required IconData icon,
    required VoidCallback onPressed,
    double size = 32,
  }) {
    final MiThemeMode mode = MiTheme.modeOf(context);
    return Tooltip(
      message: tooltip,
      child: MiFloatingActionButton(
        key: key,
        size: size,
        showShadow: false,
        color: MiSettingsPalette.pressFor(mode),
        themeMode: mode,
        onPressed: onPressed,
        child: Icon(
          icon,
          size: 18,
          color: MiSettingsPalette.labelFor(mode),
        ),
      ),
    );
  }

  /// 上下文行：书名 · 当前章 · 已读进度（mi_like 搜索栏灰语言）。
  Widget _buildContextRow(ThemeData theme) {
    final MiThemeMode mode = MiTheme.modeOf(context);
    final MiSearchBarPalette palette = MiSearchBarPalette.of(mode);
    final List<String> parts = <String>[
      if (widget.bookTitle != null && widget.bookTitle!.trim().isNotEmpty)
        '《${widget.bookTitle!.trim()}》',
      if (widget.chapterTitle != null && widget.chapterTitle!.trim().isNotEmpty)
        widget.chapterTitle!.trim(),
      if (widget.progressPercent != null &&
          widget.progressPercent! >= 0 &&
          widget.progressPercent! <= 100)
        '已读 ${widget.progressPercent!}%',
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (parts.isNotEmpty)
            Container(
              key: const Key('ask-context'),
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
              decoration: BoxDecoration(
                color: palette.fill,
                borderRadius: BorderRadius.circular(MiDimens.radiusPill),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Icon(
                    Icons.menu_book_outlined,
                    size: 13,
                    color: palette.icon,
                  ),
                  const SizedBox(width: 5),
                  Flexible(
                    child: Text(
                      parts.join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: MiTypography.navLabelFor(mode).copyWith(
                        color: MiSettingsPalette.secondaryFor(mode),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          Text(
            _scopeLine,
            key: const Key('ask-scope'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: MiTypography.navLabelFor(mode).copyWith(
              color: MiSettingsPalette.secondaryFor(mode),
            ),
          ),
        ],
      ),
    );
  }

  /// 输入条「+」展开的快捷指令托盘（关闭整个抽屉后执行原功能）。
  Widget _buildToolTray(ThemeData theme) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 2),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: <Widget>[
          if (widget.onSummary != null)
            _quickAction(
              key: const Key('reader-summary'),
              label: '本章摘要',
              onPressed: widget.onSummary!,
            ),
          if (widget.onEntities != null)
            _quickAction(
              key: const Key('reader-entities'),
              label: '人物与设定',
              onPressed: widget.onEntities!,
            ),
          if (widget.onRecap != null)
            _quickAction(
              key: const Key('reader-recap'),
              label: '前情回顾',
              onPressed: widget.onRecap!,
            ),
        ],
      ),
    );
  }

  Widget _quickAction({
    required Key key,
    required String label,
    required VoidCallback onPressed,
  }) {
    return MiButton(
      key: key,
      label: label,
      variant: MiButtonVariant.tonal,
      themeMode: MiTheme.modeOf(context),
      onPressed: onPressed,
    );
  }

  /// 开新对话：清空当前轮与历史（不退出抽屉）。
  void _newChat() {
    _job?.cancel();
    setState(() {
      _history.clear();
      _question = '';
      _out = '';
      _snippets = <RagSnippet>[];
      _sentChars = 0;
      _localAnswer = false;
      _err = null;
      _running = false;
      _retrieving = false;
      _showTools = false;
      _input.clear();
    });
    widget.onHistoryChanged?.call(const <AiChatTurn>[]);
  }

  /// 对话记录：历史轮次（只读）+ 当前轮（流式更新）。
  Widget _buildConversation(ThemeData theme, bool hasQuickActions) {
    final List<Widget> children = <Widget>[];
    for (final AiChatTurn turn in _history) {
      children.add(_userBubble(theme, turn.question));
      children.add(_assistantBubble(
        theme,
        answer: turn.answer,
        snippets: turn.snippets,
        question: turn.question,
        latest: false,
      ));
    }
    if (_question.isNotEmpty || _retrieving || _running) {
      if (_question.isNotEmpty) children.add(_userBubble(theme, _question));
      children.add(_assistantBubble(
        theme,
        answer: _out,
        snippets: _snippets,
        question: _question,
        latest: true,
      ));
    }
    if (children.isEmpty) {
      return _buildEmptyState(theme, hasQuickActions);
    }
    return ListView(
      key: const Key('ask-conversation'),
      controller: _scroll,
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
      children: children,
    );
  }

  /// 空态：Agent 欢迎语 + 旧 AI 功能的快捷建议。
  Widget _buildEmptyState(ThemeData theme, bool hasQuickActions) {
    if (_preparing) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
        child: _statusRow(theme, '正在准备…'),
      );
    }
    final MiThemeMode mode = MiTheme.modeOf(context);
    final Color secondary = MiSettingsPalette.secondaryFor(mode);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: MiColors.foregroundFor(mode),
              borderRadius: BorderRadius.circular(MiDimens.radiusMd),
            ),
            child: Icon(
              Icons.auto_awesome,
              size: 22,
              color: MiSettingsPalette.cardFor(mode),
            ),
          ),
          const SizedBox(height: 14),
          Text(
            '今天想从书里知道什么？',
            style: MiTypography.topBarCompactTitleFor(mode),
          ),
          const SizedBox(height: 6),
          Text(
            '我会带上当前章节和阅读进度，回答时尽量附上原文位置。',
            style: MiTypography.dialogItemSubtitle.copyWith(
              color: secondary,
              height: 1.6,
            ),
          ),
          if (hasQuickActions && _err == null) ...<Widget>[
            const SizedBox(height: 18),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                if (widget.onSummary != null)
                  MiButton(
                    key: const Key('ask-suggest-summary'),
                    label: '本章摘要',
                    variant: MiButtonVariant.tonal,
                    themeMode: mode,
                    onPressed: widget.onSummary,
                  ),
                if (widget.onEntities != null)
                  MiButton(
                    key: const Key('ask-suggest-entities'),
                    label: '人物与设定',
                    variant: MiButtonVariant.tonal,
                    themeMode: mode,
                    onPressed: widget.onEntities,
                  ),
                if (widget.onRecap != null)
                  MiButton(
                    key: const Key('ask-suggest-recap'),
                    label: '前情回顾',
                    variant: MiButtonVariant.tonal,
                    themeMode: mode,
                    onPressed: widget.onRecap,
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _userBubble(ThemeData theme, String text) {
    final MiThemeMode mode = MiTheme.modeOf(context);
    return Align(
      alignment: Alignment.centerRight,
      child: Container(
        margin: const EdgeInsets.only(top: 10, left: 48),
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
        decoration: BoxDecoration(
          // 主色 = mi_like 强调蓝；文字用主按钮同档纯白。
          color: MiTheme.accentOf(context),
          borderRadius: const BorderRadius.only(
            topLeft: Radius.circular(MiDimens.radiusMd),
            topRight: Radius.circular(MiDimens.radiusMd),
            bottomLeft: Radius.circular(MiDimens.radiusMd),
            bottomRight: Radius.circular(MiDimens.spaceXs),
          ),
        ),
        child: Text(
          text,
          style: MiTypography.dialogMessage.copyWith(
            color: MiButtonPalette.of(mode).filledLabel,
            height: 1.55,
          ),
        ),
      ),
    );
  }

  Widget _assistantBubble(
    ThemeData theme, {
    required String answer,
    required List<RagSnippet> snippets,
    required String question,
    required bool latest,
  }) {
    final MiThemeMode mode = MiTheme.modeOf(context);
    final Color ink = MiSettingsPalette.labelFor(mode);
    final Color secondary = MiSettingsPalette.secondaryFor(mode);
    final Widget body;
    if (latest && _preparing) {
      body = _statusRow(theme, '正在准备…');
    } else if (latest && _retrieving) {
      body = _statusRow(theme, '正在检索相关片段…');
    } else if (latest && _running && answer.isEmpty) {
      body = _statusRow(theme, '正在生成回答…');
    } else if (answer.isEmpty) {
      body = Text(
        latest && _err != null ? '回答失败，可点下方「重试」' : '…',
        style: MiTypography.dialogMessage.copyWith(color: secondary),
      );
    } else {
      body = Text(
        answer,
        key: latest ? const Key('ask-output') : null,
        style: MiTypography.dialogMessage.copyWith(
          color: ink,
          height: 1.62,
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: 12, right: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Container(
            width: 24,
            height: 24,
            decoration: BoxDecoration(
              color: MiSettingsPalette.pressFor(mode),
              borderRadius: BorderRadius.circular(MiDimens.radiusSm),
            ),
            child: Icon(
              Icons.auto_awesome,
              size: 14,
              color: secondary,
            ),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                body,
                if (latest && _running && answer.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      '正在生成回答…',
                      style: MiTypography.navLabelFor(mode)
                          .copyWith(color: secondary),
                    ),
                  ),
                if (latest && snippets.isNotEmpty)
                  _buildCitations(theme, snippets, question),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// 底部对话输入条（输入 + 发送；回车即发送）。
  Widget _buildComposer(ThemeData theme) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 2),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
        decoration: BoxDecoration(
          color: MiSearchBarPalette.of(MiTheme.modeOf(context)).fill,
          borderRadius: BorderRadius.circular(MiDimens.radiusPill),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: <Widget>[
            _miIconButton(
              key: const Key('ask-tools'),
              tooltip: '快捷指令',
              icon: _showTools ? Icons.close : Icons.add,
              onPressed: () => setState(() => _showTools = !_showTools),
            ),
            Expanded(
              child: TextField(
                key: const Key('ask-input'),
                controller: _input,
                textInputAction: TextInputAction.send,
                minLines: 1,
                maxLines: 4,
                cursorColor: MiSearchBarPalette.of(MiTheme.modeOf(context)).caret,
                style: MiTypography.dialogMessage.copyWith(
                  color: MiSettingsPalette.labelFor(MiTheme.modeOf(context)),
                  height: 1.4,
                ),
                decoration: InputDecoration(
                  hintText: '问问这本书…',
                  hintStyle: MiTypography.searchHint.copyWith(
                    fontSize: 14.5,
                    color: MiSearchBarPalette.of(MiTheme.modeOf(context)).hint,
                  ),
                  border: InputBorder.none,
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(vertical: 9),
                ),
                onSubmitted: (_) => _submit(),
              ),
            ),
            _sendButton(),
          ],
        ),
      ),
    );
  }

  /// 输入条右侧发送 / 停止（mi_like 圆形按钮；强调蓝 = 可发送，灰 = 停止）。
  Widget _sendButton() {
    final MiThemeMode mode = MiTheme.modeOf(context);
    final bool running = _running;
    final bool canSend = !running && _canSend;
    final Color fill = running
        ? MiSettingsPalette.pressFor(mode)
        : canSend
            ? MiTheme.accentOf(context)
            : MiSettingsPalette.pressFor(mode);
    final Color ink = canSend
        ? MiButtonPalette.of(mode).filledLabel
        : MiSettingsPalette.labelFor(mode);
    return Tooltip(
      message: running ? '停止' : '发送',
      child: MiFloatingActionButton(
        key: running ? const Key('ask-stop') : const Key('ask-submit'),
        size: 34,
        showShadow: false,
        color: fill,
        themeMode: mode,
        onPressed: running ? _stop : (canSend ? _submit : null),
        child: Icon(
          running ? Icons.stop : Icons.arrow_upward,
          size: 19,
          color: ink,
        ),
      ),
    );
  }

  /// 错误 → 弹框提醒（2026-11-25 取代输出区驻留红字：面积大且只能靠重试/
  /// 关闭才消）。弹框点「知道了」/ 遮罩 / 系统返回即关；[_err] 仍照常记录，
  /// 驱动底部「重试」钮与空闲态回落。
  void _showErrorDialog(String title, String message) {
    // 错误可能在 initState 的同步链上触发（无配置即同步出错）：路由 push 不能
    // 发生在 build 期（navigator._debugLocked 断言），推迟到帧后弹。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      showMiDialog(
        context,
        dialog: MiDialog(
          title: title,
          message: message,
          messageAlign: TextAlign.start,
          actions: <MiDialogAction>[
            MiDialogAction(
              label: '知道了',
              style: MiDialogActionStyle.filled,
              onPressed: () {},
            ),
          ],
        ),
      );
    });
  }

  /// 引用条目（F5「附引用条目 → 点引用跳原文」；编号与答案中的 [n] 对齐）。
  Widget _buildCitations(
    ThemeData theme,
    List<RagSnippet> snippets,
    String question,
  ) {
    final MiThemeMode mode = MiTheme.modeOf(context);
    final Color ink = MiSettingsPalette.labelFor(mode);
    final Color secondary = MiSettingsPalette.secondaryFor(mode);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        const SizedBox(height: 8),
        Text(
          '引用：',
          style: MiTypography.navLabelFor(mode).copyWith(color: secondary),
        ),
        const SizedBox(height: 4),
        for (int i = 0; i < snippets.length; i++)
          // 引用条目：mi_like 设置卡面 + 按压高亮带。
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: MiPressable(
              key: Key('ask-citation-$i'),
              onPressed: () =>
                  widget.onJump(snippets[i].hit, question),
              mode: mode,
              borderRadius: BorderRadius.circular(MiDimens.radiusMd),
              pressBuilder: (BuildContext _, bool pressed, Widget child) =>
                  AnimatedContainer(
                    duration: SettingsKitMetrics.pressDuration,
                    curve: Curves.easeOut,
                    decoration: BoxDecoration(
                      color: pressed
                          ? MiSettingsPalette.pressFor(mode)
                          : MiSettingsPalette.cardFor(mode),
                      borderRadius: BorderRadius.circular(MiDimens.radiusMd),
                    ),
                    child: child,
                  ),
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      '[${i + 1}]',
                      style: MiTypography.dialogItemSubtitle.copyWith(
                        color: MiTheme.accentOf(context),
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            snippets[i].hit.chapterTitle.isNotEmpty
                                ? snippets[i].hit.chapterTitle
                                : '第 ${snippets[i].hit.chapterIndex + 1} 节',
                            style: MiTypography.dialogAction.copyWith(
                              fontSize: 13,
                              color: ink,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            snippets[i].text,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: MiTypography.dialogItemSubtitle.copyWith(
                              color: secondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _statusRow(ThemeData theme, String label) {
    return Row(
      children: <Widget>[
        SizedBox(
          width: 16,
          height: 16,
          child: CircularProgressIndicator(
            strokeWidth: 2,
            color: MiTheme.accentOf(context),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          label,
          style: MiTypography.dialogMessage.copyWith(
            color: MiSettingsPalette.secondaryFor(MiTheme.modeOf(context)),
          ),
        ),
      ],
    );
  }

  /// 回答动作行：重试 / 复制（停止已收进输入条右侧圆形按钮）。
  Widget _buildActions(ThemeData theme) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children: <Widget>[
          if (!_running &&
              !_retrieving &&
              _err != null &&
              _config != null &&
              _key != null)
            MiButton(
              key: const Key('ask-retry'),
              label: '重试',
              icon: const Icon(Icons.replay),
              variant: MiButtonVariant.tonal,
              themeMode: MiTheme.modeOf(context),
              onPressed: _submit,
            ),
          if (_doneOk)
            MiButton(
              key: const Key('ask-copy'),
              label: '复制',
              icon: const Icon(Icons.copy),
              variant: MiButtonVariant.tonal,
              themeMode: MiTheme.modeOf(context),
              onPressed: _copy,
            ),
        ],
      ),
    );
  }
}
