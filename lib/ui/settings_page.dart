// 设置页（PRD §12.1 页面 7，底栏 tab 名 = 「我的」）。
//
// 视觉**对齐上游 mi_like_ui demo「我的」页**（上游 `a12d6f3` + `5fb8199`，
// 2026-10-27 拍板「全跟上游」）：分组圆角卡片 + 整行按压高亮带（样式与度量
// 逐项收在 `settings_kit.dart` 的 [SettingsKitMetrics]），卡片直接自上而下
// 排列——**组标题已去掉**（上游无组标题；AI / 同步等子页仍保留各自的组标题
// 与脚注，分组语义不丢）。页底取 Mi 页底色（`MiColors.pageBackgroundFor`，
// 与书架页同先例；上游卡片色 #FFFFFF/#1E1E1E 依赖它才有对比）。
//
// **无搜索栏**：上游「我的」页首行有静态 `MiSearchBar`（demo 占位），本项目
// **不搬**——拍板④「不给能搜但搜不到的错误预期」仍有效（旧搜索占位已删），
// 故内容顶缘继续用 [MiTopBarMetrics.contentTopInset]（上游含搜索栏时才用
// `searchBarTopInset`）。
//
// 「玻璃效果」分组已移除（负责人口径）：「效果质量」「降低视觉特效」两行整组删除，
// **玻璃档位能力不删**——`PerfPrefsStore` 仍由 `main.dart` 加载并 `GlassRuntime.bind`，
// 档位恒为默认值；`UI-06` ② 的关档纯色退化路径（`GlassNavHost` / `GlassSideNavHost`）
// 继续保留，供后续重新加入口或设备自动降级复用。本页不消费 `perfPrefs`（构造参数
// 同步移除，不留无消费者的依赖）。
//
// 视觉红线（`UI-04`）不变：内容层不透明，玻璃只出现在导航层。
//
// 顶栏与内容区模糊切上游 [MiTopBar]（上游「我的」页大标题折叠形态同款）：
//   · 页面 = `Stack[Positioned.fill(滚动内容), Positioned(top: 0, MiTopBar)]`；
//   · [MiTopBar] 是受控组件：`ScrollController` 位移经 [ValueNotifier] 喂给
//     `scrollOffset`，只重建顶栏一层（上游同款做法）；
//   · **内容区顶部渐进模糊由顶栏材质自带**（`showBlur` 默认 true，内部复用
//     `MiGradientBlur`——上游设计：磨砂本体属于内容区，顶栏按材质盒高复用），
//     页面不再单独叠模糊层；
//   · 「我的」是底栏顶层页 → `showBack` 保持默认 false（顶层页无返回圆钮）。
//
// 既有拍板口径**仍然有效**（①卡片不透明③外观组④不给错误预期），仅②的大标题实现
// 载体换为 [MiTopBar]（两段式收起同源：大标题 1:1 随内容上移 + 独立淡出，紧凑标题
// 随后淡入）：
//   ① **卡片不透明**（PRD §11.2 原把「设置页内的控件 / 分组卡片」列为玻璃，与同节
//      理由①（库的设计哲学：导航层玻璃、内容层不透明）与③（`premium` 禁进滚动区、
//      滚动区渲染成本）取向相左，拍板实心卡片、§11.2 两行同步改文）。
//      **浮层仍走玻璃**（§11.2「浮层 = 玻璃」）。
//   ③ **「外观」组**：主题三态的第一个应用级入口（此前 `SettingsStore.setThemeMode`
//      除测试外零调用者、应用级没有主题入口）。
//   ④ **不给「能搜但搜不到」的错误预期**（原搜索占位已随旧顶栏移除，见文末）。
import 'dart:async';
import 'dart:io' show File, Platform;
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../ai/ai_client.dart';
import '../ai/provider_store.dart';
import '../reader/tts_settings_sheet.dart';
import '../settings/settings_store.dart';
import '../storage/reading_data_backup_service.dart';
import '../theme/app_theme.dart';
import '../tts/online_tts.dart';
import '../tts/system_tts.dart';
import '../tts/tts_engine.dart';
import '../tts/tts_settings.dart';
import 'about_page.dart';
import 'ai_settings_page.dart';
import 'content_constraints.dart';
import 'home_shell.dart' show kShellBottomInset;
import 'mi_like_ui/mi_like_ui.dart'
    show
        MiColors,
        MiDialog,
        MiDialogAction,
        MiDialogActionStyle,
        MiDimens,
        MiSnackbar,
        MiThemeMode,
        MiTopBar,
        MiTopBarMetrics,
        MiViewport,
        showMiDialog;
import 'mi_sheet.dart';
import 'settings_kit.dart';

/// 页面内容的左右留白（上游「我的」页口径：手机档 11.9、宽屏档 32）。
///
/// 上游同款断点（`MiViewport`）：compact 取素材度量 11.9，其余档取
/// `MiDimens.spaceXxxl`（32）——宽屏下 11.9 会把卡片顶到窗口边缘。
double _pageInset(BuildContext context) =>
    MiViewport.of(context).isCompact ? 11.9 : MiDimens.spaceXxxl;

/// 设置页。
class SettingsPage extends StatefulWidget {
  /// 创建设置页（依赖显式注入，非全局单例）。
  const SettingsPage({
    super.key,
    required this.settings,
    required this.aiStore,
    required this.aiClient,
    this.ttsSettings,
    this.onlineTts,
    this.ttsEngine,
    this.backupService,
    this.onOpenStats,
  });

  /// 设置服务（主题三态；`app.dart` 由它驱动 `MaterialApp.themeMode`）。
  final SettingsStore settings;

  /// AI 配置存储（「AI 服务」入口 → AI 设置页）。
  final ProviderStore aiStore;

  /// AI 客户端（注入 AI 设置页的测试连接）。
  final AiClient aiClient;

  /// 朗读设置存储（`TTS-04`/`TTS-05`）。`null` = 未接线 → 「朗读设置」行不渲染。
  ///
  /// 朗读设置是**全局偏好**（不分书），入口从阅读页「操作」菜单迁到「我的」。
  final TtsSettingsStore? ttsSettings;

  /// 在线 TTS 配置（`TTS-07`）；面板内「在线 TTS 配置」入口用。
  final OnlineTtsStore? onlineTts;

  /// 朗读引擎（取系统音色列表）；`null` = 用 [SystemTts]（测试注入假引擎）。
  final TtsEngine? ttsEngine;

  /// 阅读数据备份服务；`null` = 未接线 → 「数据」组隐藏。
  final ReadingDataBackupService? backupService;

  /// 统计页入口（统计移出底栏后收进本页的唯一入口）。
  ///
  /// `null` = 未接线 → 入口行不渲染（同款降级口径）。
  final VoidCallback? onOpenStats;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  /// 系统音色查询用引擎（注入优先；惰性建，不参与朗读会话）。
  late final TtsEngine _ttsEngine = widget.ttsEngine ?? SystemTts();

  /// 滚动位移 → 顶栏折叠的受控链（上游 `_MockPageShell` 同款）：
  /// [ScrollController] 喂 [ValueNotifier]，[MiTopBar] 只跟着这一层重建，
  /// 不整页 `setState`。
  final ScrollController _scrollController = ScrollController();
  final ValueNotifier<double> _scrollOffset = ValueNotifier<double>(0);

  /// 导出 / 恢复进行中：占用期间两行都置灰，避免并发写同一批文件。
  bool _dataBusy = false;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_syncScrollOffset);
    widget.settings.addListener(_onDepsChanged);
  }

  @override
  void dispose() {
    _scrollController.removeListener(_syncScrollOffset);
    _scrollController.dispose();
    _scrollOffset.dispose();
    widget.settings.removeListener(_onDepsChanged);
    super.dispose();
  }

  void _syncScrollOffset() => _scrollOffset.value = _scrollController.offset;

  /// 依赖任一变即重绘本页（项目既定状态管理约定）。
  void _onDepsChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  /// 弹出主题模式单选弹层；选中后写入 [SettingsStore]。
  ///
  /// 写入会通知 `MReaderApp`（`app.dart:32-56`）重建 `MaterialApp`，整树换色。
  Future<void> _pickThemeMode() async {
    final AppThemeMode current = widget.settings.settings.themeMode;
    final AppThemeMode? picked = await showSettingsPicker<AppThemeMode>(
      context: context,
      title: '主题模式',
      current: current,
      options: <SettingsPickerOption<AppThemeMode>>[
        for (final AppThemeMode mode in AppThemeMode.values)
          SettingsPickerOption<AppThemeMode>(
            value: mode,
            label: appThemeModeLabel(mode),
          ),
      ],
    );
    // 弹层关闭 + 落盘期间本页可能已卸载（`mounted` 必查）。
    if (!mounted || picked == null || picked == current) return;
    await widget.settings.setThemeMode(picked);
  }

  /// 打开全局朗读设置（`TTS-04`/`TTS-05`；入口从阅读页迁到「我的」）。
  ///
  /// 音色列表问引擎（无实现平台回空列表 → 面板隐藏音色区，诚实降级）；
  /// 设置只落盘，下次开读由阅读页按存储值应用（这里没有朗读会话）。
  Future<void> _openTtsSettings() async {
    final TtsSettingsStore? store = widget.ttsSettings;
    if (store == null) return;
    final List<TtsVoice> voices = await _ttsEngine.getVoices();
    if (!mounted) return;
    showMiSheet(
      context: context,
      title: '朗读设置',
      builder: (BuildContext sheetContext, VoidCallback close) =>
          TtsSettingsSheet(
            settings: store.value,
            voices: voices,
            onChanged: _onTtsSettingsChanged,
            onlineTts: widget.onlineTts,
            aiStore: widget.aiStore,
          ),
    );
  }

  /// 朗读设置回传：逐项落盘（store 内部等值短路）。
  void _onTtsSettingsChanged(TtsSettings next) {
    final TtsSettingsStore? store = widget.ttsSettings;
    if (store == null) return;
    unawaited(store.setEngine(next.engine));
    unawaited(store.setRate(next.rate));
    unawaited(store.setFollowSystemRate(next.followSystemRate));
    unawaited(store.setVoice(name: next.voiceName, locale: next.voiceLocale));
    unawaited(store.setSleepMinutes(next.sleepMinutes));
  }

  @override
  Widget build(BuildContext context) {
    // 上游「我的」页同款：滚动内容铺底 + 顶栏钉顶。页底取 **Mi 页底色**（上游
    // 卡片色 #FFFFFF/#1E1E1E 依赖它才有对比；与书架页同先例），
    // 页面独立成树（测试 / push 子页）时也不露窗口底色。顶栏形态 = 大标题折叠：
    // 磨砂 + 叠色 + 大/紧凑标题两段式；内容区顶部渐进模糊由顶栏材质自带
    // （`showBlur` 内部复用 `MiGradientBlur`）。
    final MiThemeMode mode = Theme.of(context).brightness == Brightness.light
        ? MiThemeMode.light
        : MiThemeMode.dark;
    return ColoredBox(
      // 定位键：契约测试按它读页底色（`find.byType(ColoredBox).first` 会撞上
      // 树里其它透明 ColoredBox）。
      key: const ValueKey<String>('settings-page-background'),
      color: MiColors.pageBackgroundFor(mode),
      child: Stack(
        children: <Widget>[
          Positioned.fill(
            child: AppContentConstraints(
              child: ListView(
              controller: _scrollController,
              // 顶部让位 = [MiTopBarMetrics.contentTopInset]（大标题墨心之下）；
              // 底部自留浮动胶囊底栏的空白（`kShellBottomInset`）。
              padding: EdgeInsets.fromLTRB(
                _pageInset(context),
                MiTopBarMetrics.contentTopInset,
                _pageInset(context),
                0,
              ),
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.only(bottom: kShellBottomInset),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      _buildStatsGroup(),
                      _buildAppearanceGroup(),
                      _buildTtsGroup(),
                      _buildAiGroup(),
                      _buildDataGroup(),
                      _buildAboutGroup(),
                    ],
                  ),
                ),
              ],
              ),
            ),
          ),
          // 顶栏必须 Positioned 钉顶（上游 ⚠️：留作非定位子级时 Stack 按它
          // 收缩，整页在 loose 约束里被垂直居中）。
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            child: ValueListenableBuilder<double>(
              valueListenable: _scrollOffset,
              builder: (BuildContext context, double offset, _) => MiTopBar(
                // 本页标题 = 「我的」（与底栏 tab 同名）。
                title: '我的',
                scrollOffset: offset,
                // 「我的」是底栏顶层页 → 无返回圆钮（默认 false）。
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// 「统计」组（统计移出底栏后的唯一入口）：push 统计页。
  ///
  /// [SettingsPage.onOpenStats] 为 `null` = 未接线 → 本组整体隐藏（同款降级口径）。
  Widget _buildStatsGroup() {
    final VoidCallback? onOpenStats = widget.onOpenStats;
    if (onOpenStats == null) {
      return const SizedBox.shrink();
    }
    return SettingsGroupCard(
      children: <Widget>[
        SettingsTile(
          icon: Icons.insights,
          accent: SettingsAccents.green,
          title: '阅读统计',
          subtitle: '阅读时长 / 读完本数 / 排行',
          onTap: onOpenStats,
        ),
      ],
    );
  }

  /// 「外观」组（主题三态的第一个应用级入口）。
  Widget _buildAppearanceGroup() {
    return SettingsGroupCard(
      children: <Widget>[
        SettingsTile(
          icon: Icons.brightness_6_outlined,
          accent: SettingsAccents.purple,
          title: '主题模式',
          subtitle: '日间 / 夜间 / 跟随系统',
          value: appThemeModeLabel(widget.settings.settings.themeMode),
          onTap: _pickThemeMode,
        ),
      ],
    );
  }

  /// 「朗读」组（全局设置）：引擎 / 语速 / 音色 / 定时停止。
  ///
  /// `ttsSettings == null` = 未接线 → 本组整体隐藏（同款降级口径）。
  Widget _buildTtsGroup() {
    if (widget.ttsSettings == null) return const SizedBox.shrink();
    return SettingsGroupCard(
      children: <Widget>[
        SettingsTile(
          icon: Icons.record_voice_over_outlined,
          accent: SettingsAccents.orange,
          title: '朗读设置',
          subtitle: '引擎 / 语速 / 音色 / 定时停止',
          onTap: _openTtsSettings,
        ),
      ],
    );
  }

  /// 「AI」组：进 AI 设置页（配置 / 密钥 / `AI-09` 开关）。
  Widget _buildAiGroup() {
    return SettingsGroupCard(
      children: <Widget>[
        SettingsTile(
          icon: Icons.auto_awesome_outlined,
          accent: SettingsAccents.purple,
          title: 'AI 服务',
          subtitle: '模型配置 / 密钥 / 隐私开关',
          value: widget.aiStore.prefs.aiEnabled ? '已启用' : '已关闭',
          onTap: () => Navigator.of(context).push<void>(
            MaterialPageRoute<void>(
              builder: (_) => AiSettingsPage(
                store: widget.aiStore,
                client: widget.aiClient,
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// 「数据」组：本地备份导出与恢复（不含书籍文件 / 凭据）。
  Widget _buildDataGroup() {
    final ReadingDataBackupService? backup = widget.backupService;
    if (backup == null) return const SizedBox.shrink();
    return SettingsGroupCard(
      children: <Widget>[
        SettingsTile(
          icon: Icons.ios_share,
          accent: SettingsAccents.blue,
          title: '导出阅读数据',
          subtitle: '进度 / 书签 / 生词 / 设置 / 统计（不含书籍）',
          value: _dataBusy ? '处理中…' : null,
          enabled: !_dataBusy,
          onTap: _exportBackup,
        ),
        SettingsTile(
          icon: Icons.settings_backup_restore,
          accent: SettingsAccents.orange,
          title: '从备份恢复',
          subtitle: '用备份覆盖当前阅读数据，需重启应用',
          enabled: !_dataBusy,
          onTap: _restoreBackup,
        ),
      ],
    );
  }

  /// 导出阅读数据：生成 zip → 系统保存对话框。
  ///
  /// 桌面端 `saveFile` 只返回目标路径（不写字节），由本方法落盘；移动端走
  /// `saveFile(bytes:)`（Android/iOS 必须传字节）。
  Future<void> _exportBackup() async {
    final ReadingDataBackupService? service = widget.backupService;
    if (service == null || _dataBusy) return;
    setState(() => _dataBusy = true);
    final bool mobile = Platform.isAndroid || Platform.isIOS;
    try {
      final Uint8List zip = await service.buildZip();
      if (!mounted) return;
      final String? target = await FilePicker.platform.saveFile(
        dialogTitle: '导出阅读数据',
        fileName: ReadingDataBackupService.suggestedFileName(),
        type: FileType.custom,
        allowedExtensions: <String>['zip'],
        bytes: mobile ? zip : null,
      );
      if (target == null) return;
      if (!mobile) {
        await File(target).writeAsBytes(zip, flush: true);
      }
      if (!mounted) return;
      _toast('已导出阅读数据（不含书籍文件）');
    } catch (error) {
      if (!mounted) return;
      _toast('导出失败：$error');
    } finally {
      if (mounted) setState(() => _dataBusy = false);
    }
  }

  /// 从备份恢复：确认 → 选 zip → 白名单恢复。
  ///
  /// 恢复会覆盖同名数据文件；各 store 的内存态不会自动重载，因此提示重启。
  Future<void> _restoreBackup() async {
    final ReadingDataBackupService? service = widget.backupService;
    if (service == null || _dataBusy) return;
    final int? confirmed = await showMiDialog(
      context,
      dialog: MiDialog(
        title: '从备份恢复',
        message: '将用备份覆盖当前的设置、进度、书签、生词与统计。\n'
            '书籍文件不在备份内，恢复后如需阅读请重新导入原书。\n'
            '恢复完成后需要重启应用。',
        actions: <MiDialogAction>[
          MiDialogAction(label: '取消', onPressed: () {}),
          MiDialogAction(
            label: '覆盖恢复',
            style: MiDialogActionStyle.destructive,
            onPressed: () {},
          ),
        ],
      ),
    );
    if (confirmed != 1 || !mounted) return;

    final FilePickerResult? result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: <String>['zip'],
      withData: false,
    );
    if (result == null || result.files.isEmpty) return;
    final PlatformFile picked = result.files.first;

    setState(() => _dataBusy = true);
    try {
      final Uint8List? bytes = picked.bytes ??
          (picked.path == null ? null : await File(picked.path!).readAsBytes());
      if (bytes == null) {
        throw const FormatException('无法读取所选文件');
      }
      final int restored = await service.restoreZip(bytes);
      if (!mounted) return;
      _toast('已恢复 $restored 个数据文件，请重启应用');
    } catch (error) {
      if (!mounted) return;
      _toast('恢复失败：$error');
    } finally {
      if (mounted) setState(() => _dataBusy = false);
    }
  }

  void _toast(String message) => MiSnackbar.show(context, message: message);

  /// 「关于」组：版本 / 开源许可 / 隐私说明。
  Widget _buildAboutGroup() {
    return SettingsGroupCard(
      children: <Widget>[
        SettingsTile(
          icon: Icons.info_outline,
          accent: SettingsAccents.gray,
          title: '关于阅读M',
          subtitle: '版本 / 开源许可 / 隐私说明',
          value: kAppVersion,
          onTap: () => Navigator.of(context).push<void>(
            MaterialPageRoute<void>(builder: (_) => const AboutPage()),
          ),
        ),
      ],
    );
  }
}

// 「搜索设置项」占位（`_SettingsSearchPlaceholder`）已随上游顶栏批移除：它挂在旧
// [GlassLargeTitle] 的 searchBar 插槽上，而新顶栏无搜索头部、占位失去挂点；其本就
// 是「未实现」的死功能（拍板④），移除不损失任何真实能力。
