// `TTS-04` / `TTS-05` / `TTS-07`：朗读设置面板（引擎 / 语速 / 音色 / 定时停止）。
//
// 与 [ReadingAppearanceSheet] 同款形制：面板只做 UI——本地副本 + `_emit`
// 整份回传，落盘与引擎应用都在调用方（`ReaderPage._onTtsSettingsChanged`）。
//
// 验收映射：
//   · `TTS-04` ① 语速滑块拖动中即回传（调用方立即应用引擎）；② 音色 chip
//     切换回传 voiceName/locale；「跟随系统语速」开时滑块禁用；
//     音色列表为空（Linux 等无引擎平台）→ 音色区整体隐藏（诚实降级）；
//   · `TTS-05` 定时 chips 关闭 / 10~180 分钟（10 步进），设定持久化在 store；
//   · `TTS-07` 引擎 chips 系统 / 在线（[onlineTts] 缺席 = 未接线，引擎区
//     整体隐藏）+「在线 TTS 配置」入口推进配置页。
import 'package:flutter/material.dart';

import '../ai/provider_store.dart';
import '../tts/online_tts.dart';
import '../tts/tts_engine.dart';
import '../tts/tts_settings.dart';
import '../ui/content_kit.dart';
import '../ui/mi_like_ui/mi_like_ui.dart';
import '../ui/settings_kit.dart';
import '../ui/tts_settings_page.dart';

/// 朗读设置面板（引擎 / 语速 / 音色 / 定时停止）。
class TtsSettingsSheet extends StatefulWidget {
  const TtsSettingsSheet({
    super.key,
    required this.settings,
    required this.onChanged,
    this.voices,
    this.onlineTts,
    this.aiStore,
  });

  /// 当前朗读设置（打开面板时的快照）。
  final TtsSettings settings;

  /// 每次调整**立即**回传整份新设置（实时生效；持久化由调用方负责）。
  final ValueChanged<TtsSettings> onChanged;

  /// 系统可用音色；`null` / 空 = 平台不支持或查询失败 → 音色区整体隐藏。
  final List<TtsVoice>? voices;

  /// 在线 TTS 配置存储；`null` = 未接线 → 引擎区与配置入口整体隐藏。
  final OnlineTtsStore? onlineTts;

  /// AI 配置存储（配置页「从 AI 配置导入」用）；随 [onlineTts] 透传。
  final ProviderStore? aiStore;

  @override
  State<TtsSettingsSheet> createState() => _TtsSettingsSheetState();
}

class _TtsSettingsSheetState extends State<TtsSettingsSheet> {
  late TtsSettings _settings = widget.settings;

  /// 更新设置并立即回传（实时生效）。
  void _emit(TtsSettings next) {
    setState(() => _settings = next);
    widget.onChanged(next);
  }

  /// 换音色（[TtsSettings.copyWith] 无法显式置空可空字段 → 直接构造；
  /// 引擎等其余字段照抄现值，不被重置）。
  void _emitVoice(TtsVoice? voice) {
    _emit(TtsSettings(
      engine: _settings.engine,
      rate: _settings.rate,
      followSystemRate: _settings.followSystemRate,
      voiceName: voice?.name,
      voiceLocale: voice?.locale,
      sleepMinutes: _settings.sleepMinutes,
    ));
  }

  /// 打开在线 TTS 配置页（`TTS-07`）。
  Future<void> _openOnlineConfig() async {
    final OnlineTtsStore? store = widget.onlineTts;
    if (store == null) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => TtsSettingsPage(
          store: store,
          aiStore: widget.aiStore,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final List<TtsVoice>? voices = widget.voices;
    final bool hasVoices = voices != null && voices.isNotEmpty;

    return SingleChildScrollView(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            // 面板大标题由抽屉标题行承担（「朗读设置」，`reader_page._openTtsSettings`），
            // 与设置面板（`reading_appearance_sheet`）同口径：内容直接从分区起排。
            // 引擎（`TTS-07`）：store 缺席 = 未接线 → 整区隐藏（诚实降级）。
            if (widget.onlineTts != null) ...<Widget>[
              Text('引擎', style: theme.textTheme.labelLarge),
              const SizedBox(height: 8),
              // mi_like 胶囊分段（ChoiceChip 退场；段带测试 key）。
              MiSegmented<TtsEngineKind>(
                segments: <MiSegment<TtsEngineKind>>[
                  MiSegment<TtsEngineKind>(
                    key: const Key('tts-engine-system'),
                    value: TtsEngineKind.system,
                    label: TtsEngineKind.system.label,
                  ),
                  MiSegment<TtsEngineKind>(
                    key: const Key('tts-engine-online'),
                    value: TtsEngineKind.online,
                    label: TtsEngineKind.online.label,
                  ),
                ],
                value: _settings.engine,
                onChanged: (TtsEngineKind next) =>
                    _emit(_settings.copyWith(engine: next)),
                themeMode: MiTheme.modeOf(context),
                maxItemWidth: 140,
              ),
              // 配置入口：设置行（彩色图标块 + 主文案 + 副文 + 前进箭头），
              // Material `ListTile` 退场。
              SettingsTile(
                key: const Key('tts-online-config'),
                icon: Icons.settings_input_component_outlined,
                accent: SettingsAccents.blue,
                title: '在线 TTS 配置',
                subtitle: 'URL 模板 / OpenAI 兼容、请求头与编码',
                onTap: _openOnlineConfig,
              ),
              const SizedBox(height: 8),
            ],
            Text('语速', style: theme.textTheme.labelLarge),
            Row(
              children: <Widget>[
                const Icon(Icons.slow_motion_video, size: 20),
                Expanded(
                  child: MiSlider(
                    key: const Key('tts-rate-slider'),
                    value: TtsSettings.clampRate(_settings.rate),
                    min: TtsSettings.minRate,
                    max: TtsSettings.maxRate,
                    divisions: 30,
                    themeMode: MiTheme.modeOf(context),
                    // 跟随系统语速时禁用（`TTS-04` 开关语义）。
                    onChanged: _settings.followSystemRate
                        ? null
                        : (double value) =>
                            _emit(_settings.copyWith(rate: value)),
                  ),
                ),
                const Icon(Icons.speed, size: 20),
              ],
            ),
            // 跟随系统语速（`TTS-04` 开关语义）：内容行 + `MiSwitch` 尾随
            //（点开关或点整行都能切，同设置页「开关行」口径）。
            ContentRow(
              title: '跟随系统语速',
              trailing: MiSwitch(
                key: const Key('tts-follow-rate'),
                value: _settings.followSystemRate,
                onChanged: (bool value) =>
                    _emit(_settings.copyWith(followSystemRate: value)),
              ),
              onTap: () => _emit(_settings.copyWith(
                followSystemRate: !_settings.followSystemRate,
              )),
            ),
            // 音色（`TTS-04`②）：列表为空 = 平台无引擎查询面 → 不摆空区块。
            if (hasVoices) ...<Widget>[
              const SizedBox(height: 8),
              Text('音色', style: theme.textTheme.labelLarge),
              const SizedBox(height: 8),
              // mi_like 胶囊分段（ChoiceChip 退场；默认段带测试 key）。
              MiSegmented<String?>(
                segments: <MiSegment<String?>>[
                  MiSegment<String?>(
                    key: const Key('tts-voice-default'),
                    value: null,
                    label: '系统默认',
                  ),
                  for (final TtsVoice voice in voices)
                    MiSegment<String?>(
                      value: voice.name,
                      label: voice.name.isEmpty ? voice.locale : voice.name,
                    ),
                ],
                value: _settings.voiceName,
                onChanged: (String? name) {
                  if (name == null) {
                    _emitVoice(null);
                    return;
                  }
                  _emitVoice(voices.firstWhere(
                    (TtsVoice v) => v.name == name,
                    orElse: () => voices.first,
                  ));
                },
                themeMode: MiTheme.modeOf(context),
                maxItemWidth: 160,
              ),
            ],
            const SizedBox(height: 16),
            Text('定时停止', style: theme.textTheme.labelLarge),
            const SizedBox(height: 8),
            // mi_like 胶囊分段（ChoiceChip 退场；段多时自动换行）。
            MiSegmented<int>(
              segments: <MiSegment<int>>[
                MiSegment<int>(
                  key: const Key('tts-sleep-off'),
                  value: 0,
                  label: '关闭',
                ),
                for (int m = TtsSettings.minSleepMinutes;
                    m <= TtsSettings.maxSleepMinutes;
                    m += TtsSettings.sleepStepMinutes)
                  MiSegment<int>(
                    key: Key('tts-sleep-$m'),
                    value: m,
                    label: '$m 分钟',
                  ),
              ],
              value: _settings.sleepMinutes,
              onChanged: (int minutes) =>
                  _emit(_settings.copyWith(sleepMinutes: minutes)),
              themeMode: MiTheme.modeOf(context),
              maxItemWidth: 120,
            ),
          ],
        ),
      ),
    );
  }
}
