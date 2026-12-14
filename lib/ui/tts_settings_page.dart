// 在线 TTS 配置页（`TTS-07`）：URL 模板 / OpenAI 兼容双模式 +
// 请求头 + 编码 + 密钥 + 音频缓存管理。
//
// 形制复用 `AI-01` Provider 配置页（PRD §8.2「TTS 复用」的界面落点）：
// 玻璃顶栏（导航层）+ [OpaqueContentSurface] 不透明内容；分组卡片与行复用
// [SettingsGroupCard] / [SettingsTile]；保存前 [OnlineTtsConfig.validate]
// 中文校验弹窗；API Key 不回显、不进配置 JSON（`DATA-02`，经
// [OnlineTtsStore] → `AiKeyVault` 安全存储）。
//
// 引擎切换（系统 / 在线）在朗读设置面板（`TtsSettingsSheet`），本页只管
// 「怎么连」；页脚提示两者的关系。
import 'dart:async';

import 'package:flutter/material.dart';

import '../ai/provider_config.dart';
import '../ai/provider_store.dart';
import '../tts/online_tts.dart';
import 'home_shell.dart' show kShellBottomInset;
import 'content_kit.dart';
import 'mi_like_ui/mi_like_ui.dart'
    show MiButton,
        MiButtonVariant,
        MiColors,
        MiDialog,
        MiDialogAction,
        MiDialogActionStyle,
        MiScrollBinder,
        MiSettingsPalette,
        MiTheme,
        MiTypography,
        MiThemeMode,
        MiTopBar,
        MiTopBarMetrics,
        showMiDialog;
import 'settings_kit.dart';

/// 页面内容左右留白（与设置页同一左边缘口径）。
const double _kPageInset = 16;

/// 在线 TTS 配置页（单页表单，新建 / 编辑同一形态——只有一套配置）。
class TtsSettingsPage extends StatefulWidget {
  /// 创建页面（[aiStore] 可空 = 未接线 AI → 隐藏「从 AI 配置导入」）。
  const TtsSettingsPage({
    super.key,
    required this.store,
    this.aiStore,
  });

  /// 在线 TTS 配置存储。
  final OnlineTtsStore store;

  /// AI 配置存储（导入 baseUrl / apiKey 复用，PRD §8.2「TTS 复用」）。
  final ProviderStore? aiStore;

  @override
  State<TtsSettingsPage> createState() => _TtsSettingsPageState();
}

class _TtsSettingsPageState extends State<TtsSettingsPage> {
  late final TextEditingController _urlTemplate;
  late final TextEditingController _headers;
  late final TextEditingController _baseUrl;
  late final TextEditingController _model;
  late final TextEditingController _voice;
  late final TextEditingController _format;
  late final TextEditingController _timeout;
  late final TextEditingController _apiKey;

  late OnlineTtsMode _mode;
  late OnlineTtsEncoding _encoding;

  /// 是否已有存储的密钥（决定「留空保持」提示）。
  bool _hasStoredKey = false;

  /// 缓存计数代际（清理后 +1 触发 FutureBuilder 重查）。
  int _cacheEpoch = 0;

  @override
  void initState() {
    super.initState();
    final OnlineTtsConfig c = widget.store.value;
    _mode = c.mode;
    _encoding = c.textEncoding;
    _urlTemplate = TextEditingController(text: c.urlTemplate);
    _headers = TextEditingController(text: formatHeaderLines(c.headers));
    _baseUrl = TextEditingController(text: c.baseUrl);
    _model = TextEditingController(text: c.model);
    _voice = TextEditingController(text: c.voice);
    _format = TextEditingController(text: c.audioFormat);
    _timeout = TextEditingController(text: '${c.timeoutSeconds}');
    _apiKey = TextEditingController();
    widget.store.readApiKey().then((String? key) {
      if (mounted) {
        setState(() => _hasStoredKey = key != null && key.isNotEmpty);
      }
    });
  }

  @override
  void dispose() {
    _urlTemplate.dispose();
    _headers.dispose();
    _baseUrl.dispose();
    _model.dispose();
    _voice.dispose();
    _format.dispose();
    _timeout.dispose();
    _apiKey.dispose();
    super.dispose();
  }

  /// 保存（校验通过才落盘；key 留空保持已存值——同 `AI-01` 口径）。
  Future<void> _save() async {
    final ({Map<String, String> headers, String? error}) parsed =
        parseHeaderLines(_headers.text);
    if (parsed.error != null) {
      await _showError('无法保存', parsed.error!);
      return;
    }
    final OnlineTtsConfig config = OnlineTtsConfig(
      mode: _mode,
      urlTemplate: _urlTemplate.text.trim(),
      headers: parsed.headers,
      textEncoding: _encoding,
      baseUrl: _baseUrl.text.trim(),
      model: _model.text.trim(),
      voice: _voice.text.trim(),
      audioFormat: _format.text.trim(),
      timeoutSeconds: int.tryParse(_timeout.text.trim()) ??
          OnlineTtsConfig.defaultTimeoutSeconds,
    );
    final String? error = config.validate();
    if (error != null) {
      await _showError('无法保存', error);
      return;
    }
    await widget.store.setConfig(config);
    final String key = _apiKey.text.trim();
    if (key.isNotEmpty) {
      await widget.store.writeApiKey(key);
    }
    if (mounted) {
      Navigator.of(context).pop();
    }
  }

  /// 从 AI 配置导入 baseUrl + apiKey（`AI-01` 多套 → 选一套）。
  Future<void> _importFromAi() async {
    final ProviderStore? aiStore = widget.aiStore;
    if (aiStore == null) return;
    // 多配置选择改形：MiDialog 按钮下标反查（configs.length = 取消行；
    // 遮罩 / 返回键 = null），与原「点配置取对象、点取消取 null」等价。
    final List<AiProviderConfig> configs = aiStore.configs;
    final int? picked = await showMiDialog(
      context,
      dialog: MiDialog(
        title: '从 AI 配置导入',
        message: '选择要复用的服务配置：地址与密钥将写入在线 TTS。',
        actions: <MiDialogAction>[
          for (final AiProviderConfig c in configs)
            MiDialogAction(label: c.name, onPressed: () {}),
          MiDialogAction(label: '取消', onPressed: () {}),
        ],
      ),
    );
    if (picked == null ||
        picked >= configs.length ||
        !mounted) {
      return;
    }
    final AiProviderConfig config = configs[picked];
    setState(() {
      _mode = OnlineTtsMode.openaiSpeech;
      _baseUrl.text = config.baseUrl;
    });
    final String? key = await aiStore.readApiKey(config.id);
    if (key != null && key.isNotEmpty) {
      await widget.store.writeApiKey(key);
    }
    if (mounted) {
      setState(() => _hasStoredKey = _hasStoredKey || (key?.isNotEmpty ?? false));
    }
  }

  /// 清理音频缓存（`TTS-07` ② 的管理面）。
  Future<void> _clearCache() async {
    await widget.store.cache.clear();
    if (mounted) {
      setState(() => _cacheEpoch++);
    }
  }

  Future<void> _showError(String title, String message) async {
    await showMiDialog(
      context,
      dialog: MiDialog(
        title: title,
        message: message,
        actions: <MiDialogAction>[
          MiDialogAction(
            label: '知道了',
            style: MiDialogActionStyle.filled,
            onPressed: () {},
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ProviderStore? aiStore = widget.aiStore;
    // 壳换 mi_like（`settings_page` 同款）：push 页返回圆钮；「保存」经
    // Stack 叠顶栏右侧（[MiTopBar.actions] 为搜索栏行专用槽），按
    // `backCenterY` 与返回钮同排对齐。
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
                child: ListView(
                  padding: EdgeInsets.fromLTRB(
                    _kPageInset,
                    MiTopBarMetrics.contentTopInset,
                    _kPageInset,
                    kShellBottomInset,
                  ),
                  children: <Widget>[
                    _buildModeGroup(),
                    if (_mode == OnlineTtsMode.urlTemplate) ...<Widget>[
                      _buildTemplateGroup(),
                    ] else ...<Widget>[
                      _buildOpenAiGroup(aiStore),
                      _buildKeyGroup(),
                    ],
                    _buildGeneralGroup(),
                    _buildCacheGroup(),
                    _buildHintGroup(),
                  ],
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                child: MiTopBar(
                  title: '在线 TTS',
                  showBack: true,
                  onBack: () => Navigator.of(context).maybePop(),
                ),
              ),
              Positioned(
                top: MiTopBarMetrics.backCenterY -
                    MiTopBarMetrics.backDiameter / 2,
                right: 12,
                child: SizedBox(
                  height: MiTopBarMetrics.backDiameter,
                  child: Center(
                    // 顶栏动作钮：mi_like 胶囊文本形态（TextButton 退场）。
                    child: MiButton(
                      label: '保存',
                      variant: MiButtonVariant.text,
                      themeMode: MiTheme.modeOf(context),
                      onPressed: _save,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 「模式」组：URL 模板 / OpenAI 兼容二选一。
  Widget _buildModeGroup() {
    return SettingsGroupCard(
      header: '模式',
      footer: 'URL 模板适合自建 / 第三方朗读接口；OpenAI 兼容走 audio/speech 端点，可复用 AI 的地址与密钥。',
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          // 模式切换：mi_like 胶囊分段（ChoiceChip 退场；段带测试 key，
          // 长标签放宽段宽上限）。
          child: MiSegmented<OnlineTtsMode>(
            segments: <MiSegment<OnlineTtsMode>>[
              MiSegment<OnlineTtsMode>(
                key: const Key('tts-online-mode-url'),
                value: OnlineTtsMode.urlTemplate,
                label: OnlineTtsMode.urlTemplate.label,
              ),
              MiSegment<OnlineTtsMode>(
                key: const Key('tts-online-mode-openai'),
                value: OnlineTtsMode.openaiSpeech,
                label: OnlineTtsMode.openaiSpeech.label,
              ),
            ],
            value: _mode,
            onChanged: (OnlineTtsMode next) => setState(() => _mode = next),
            themeMode: MiTheme.modeOf(context),
            maxItemWidth: 160,
          ),
        ),
      ],
    );
  }

  /// 「URL 模板」组：模板 + 编码 + 请求头。
  Widget _buildTemplateGroup() {
    return SettingsGroupCard(
      header: 'URL 模板',
      footer: '{text} 会被替换为朗读文本（按所选编码百分号编码）；每行一个请求头。',
      children: <Widget>[
        _field('URL 模板', _urlTemplate, hint: 'https://example.com/tts?q={text}'),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                '编码',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
              ),
              const SizedBox(height: 4),
              // 编码切换：mi_like 胶囊分段（ChoiceChip 退场；段带测试 key）。
              MiSegmented<OnlineTtsEncoding>(
                segments: <MiSegment<OnlineTtsEncoding>>[
                  MiSegment<OnlineTtsEncoding>(
                    key: const Key('tts-online-enc-utf8'),
                    value: OnlineTtsEncoding.utf8,
                    label: OnlineTtsEncoding.utf8.label,
                  ),
                  MiSegment<OnlineTtsEncoding>(
                    key: const Key('tts-online-enc-gbk'),
                    value: OnlineTtsEncoding.gbk,
                    label: OnlineTtsEncoding.gbk.label,
                  ),
                ],
                value: _encoding,
                onChanged: (OnlineTtsEncoding next) =>
                    setState(() => _encoding = next),
                themeMode: MiTheme.modeOf(context),
              ),
            ],
          ),
        ),
        _field(
          '请求头（每行「名称: 值」，可选）',
          _headers,
          hint: 'Authorization: Bearer xxx',
          maxLines: 4,
        ),
      ],
    );
  }

  /// 「OpenAI 兼容」组：地址 / 模型 / 音色 / 格式 + 导入入口。
  Widget _buildOpenAiGroup(ProviderStore? aiStore) {
    return SettingsGroupCard(
      header: 'OpenAI 兼容',
      footer: '请求 POST {Base URL}/audio/speech；语速跟随朗读设置的语速滑块。',
      children: <Widget>[
        _field('Base URL', _baseUrl, hint: 'https://api.openai.com/v1'),
        _field('模型', _model, hint: OnlineTtsConfig.defaultModel),
        _field('音色', _voice, hint: OnlineTtsConfig.defaultVoice),
        _field('音频格式', _format, hint: OnlineTtsConfig.defaultFormat),
        if (aiStore != null) ...<Widget>[
          SettingsTile(
            key: const Key('tts-online-import-ai'),
            icon: Icons.plagiarism_outlined,
            accent: SettingsAccents.blue,
            title: '从 AI 配置导入',
            subtitle: aiStore.configs.isEmpty
                ? '尚未配置 AI 服务（先在 AI 设置中添加）'
                : '复用所选配置的地址与密钥',
            onTap: aiStore.configs.isEmpty ? null : _importFromAi,
          ),
        ],
      ],
    );
  }

  /// 「API Key」组（OpenAI 模式；不回显，`DATA-02`）。
  Widget _buildKeyGroup() {
    final bool secure = widget.store.keyIsSecure;
    return SettingsGroupCard(
      header: 'API Key',
      footer: _hasStoredKey
          ? (secure
              ? '已保存密钥；输入框留空则保持不变。密钥写入系统安全存储，不进日志。'
              : '已保存密钥；输入框留空则保持不变。当前为明文存储，请勿在共享设备上使用。')
          : widget.store.keySecurityNotice,
      children: <Widget>[
        _field(
          'API Key',
          _apiKey,
          hint: _hasStoredKey ? '••••（留空保持不变）' : 'sk-…',
          obscure: true,
        ),
      ],
    );
  }

  /// 「通用」组：超时。
  Widget _buildGeneralGroup() {
    return SettingsGroupCard(
      header: '通用',
      children: <Widget>[
        _field('超时（秒）', _timeout, hint: '60', numeric: true),
      ],
    );
  }

  /// 「音频缓存」组：计数 + 清理（`TTS-07` ②）。
  Widget _buildCacheGroup() {
    return SettingsGroupCard(
      header: '音频缓存',
      footer: '同一段文本二次朗读直接命中本地音频，不重复请求。',
      children: <Widget>[
        // 形制 = 内容行 + 尾随动作钮（Material `ListTile` / `TextButton`
        // 退场）；副文是动态计数，走 [ContentRow.subtitleWidget]。
        ContentRow(
          title: '清理音频缓存',
          subtitleWidget: FutureBuilder<int>(
            key: Key('tts-online-cache-count-$_cacheEpoch'),
            future: widget.store.cache.count(),
            builder: (BuildContext context, AsyncSnapshot<int> snap) {
              final int? n = snap.data;
              final TextStyle style =
                  ContentStyles.rowSubtitle(Theme.of(context));
              if (n == null) return Text('统计中…', style: style);
              return Text('已缓存 $n 段音频', style: style);
            },
          ),
          trailing: MiButton(
            key: const Key('tts-online-clear-cache'),
            label: '清理',
            variant: MiButtonVariant.text,
            themeMode: MiTheme.modeOf(context),
            onPressed: _clearCache,
          ),
        ),
      ],
    );
  }

  /// 页脚提示卡：引擎切换入口在朗读设置面板。
  Widget _buildHintGroup() {
    return SettingsGroupCard(
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Text(
            '保存后，在阅读页「朗读设置」里把引擎切到「在线 TTS」即可生效。',
            style: TextStyle(
              fontSize: 13,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }

  /// 单字段行（label 小字 + 无边框 TextField；同 `AI-01` 编辑页口径）。
  Widget _field(
    String label,
    TextEditingController controller, {
    String? hint,
    bool obscure = false,
    bool numeric = false,
    int maxLines = 1,
  }) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            label,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
          ),
          TextField(
            controller: controller,
            obscureText: obscure,
            maxLines: maxLines,
            keyboardType: numeric ? TextInputType.number : null,
            // mi 行内输入：字色 / hint 吃 token（审计 B5）。
            style: MiTypography.dialogMessage.copyWith(
              color: MiSettingsPalette.labelFor(MiTheme.modeOf(context)),
            ),
            cursorColor: MiColors.accent,
            decoration: InputDecoration(
              isDense: true,
              hintText: hint,
              hintStyle: MiTypography.searchHint.copyWith(
                color: MiSettingsPalette.chevronFor(MiTheme.modeOf(context)),
              ),
              border: InputBorder.none,
            ),
          ),
        ],
      ),
    );
  }
}
