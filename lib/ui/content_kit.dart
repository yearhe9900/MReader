// 内容层视觉套件：无图标列表行 + 卡内紧凑分段选择器（全应用共用——
// 统计三页与下钻明细、设置子页、阅读页抽屉内容同一批换装）。
//
// 形制与 `settings_kit.dart`（上游 mi_like_ui demo「我的」页语言）**同源**，
// 内容行 / 分段器与设置卡 / 设置行逐像素同观感：
//  * **卡片容器直接用 [SettingsGroupCard]**（亮 #FFFFFF / 暗 #1E1E1E +
//    Squircle 20 + 卡间距 14），不另造卡片；
//  * 行（[ContentRow]）= [SettingsTile] 同款形态去掉彩色图标块：主文案
//    16/w400 + 副文 13 + 右侧值 14（前景墨 55% 档），点击反馈 = **整行
//    满铺高亮带**（亮 #E7E7E7 / 暗 #3A3A3A、120ms easeOut），不是
//    `InkWell` 水波纹；行内边距取 20（与统计卡 / 明细卡内容列对齐；
//    上游「我的」页行是 16，那里的行贴卡片边缘、文字列另有对齐）；
//  * 分段选择器（[MiSegmented]）= mi_like **胶囊语言**的卡内紧凑档：
//    选中 = 高不透明胶囊 + 反色标签、未选 = 低调填充 + 同墨标签
//    （[MiPillTabPalette] 同配方），胶囊 Squircle 端头（[MiDimens.radiusPill]），
//    填充切换 200ms easeOut（胶囊类控件统一淡变档，同
//    `MiPillTabMetrics.fillFadeMs`）；宽度 = 文字自然宽 + 2×内缩后
//    clamp（`MiPillTabBar` 自适应档同式）。上游只有页面级胶囊行
//    （87.6×39.9）一档，卡内几何为推导值，见 [MiSegmentedMetrics]。
//
// 红线（`UI-04`）：统计图表 / 卡片 / 列表行**一律不透明**，绝不进玻璃；
// 本套件不引任何玻璃件。
import 'package:flutter/material.dart';

import 'mi_like_ui/mi_like_ui.dart'
    show
        MiColors,
        MiDimens,
        MiFloatingActionButton,
        MiPillTabPalette,
        MiPillTabMetrics,
        MiPressable,
        MiSettingsPalette,
        MiSquircleBorder,
        MiTheme,
        MiThemeMode,
        MiTypography;
import 'settings_kit.dart';

/// 内容层文字样式（与 `settings_kit.dart` 的行 / 组标题口径逐项同源）。
abstract final class ContentStyles {
  ContentStyles._();

  /// 说明性小字（卡内组标题 / 轴标签 / 脚注；与 [SettingsGroupCard] 组
  /// 标题同款）。
  static TextStyle caption(ThemeData theme) =>
      theme.textTheme.bodySmall!.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
      );

  /// 行主文案（与 [SettingsTile] 主文案同款：16 / w400）。
  static TextStyle rowTitle(ThemeData theme) => TextStyle(
        fontSize: 16,
        fontWeight: FontWeight.w400,
        color: theme.colorScheme.onSurface,
      );

  /// 行副文（13，前景 55% 墨；与 [SettingsTile] 副标题同款）。
  static TextStyle rowSubtitle(ThemeData theme) => TextStyle(
        fontSize: 13,
        color: theme.colorScheme.onSurface.withValues(alpha: 0.55),
      );

  /// 行值（14，前景 55% 墨；与 [SettingsTile] 右侧当前值同款）。
  static TextStyle rowValue(ThemeData theme) => TextStyle(
        fontSize: 14,
        color: theme.colorScheme.onSurface.withValues(alpha: 0.55),
      );

  /// 行值强调档（14 / w500，前景主墨）：排行百分比、会话时长等正指标。
  static TextStyle rowValueStrong(ThemeData theme) => TextStyle(
        fontSize: 14,
        fontWeight: FontWeight.w500,
        color: theme.colorScheme.onSurface,
      );
}

/// mi 圆形图标钮（底色 = 设置行按压灰，墨色 = 主前景）——Material `IconButton`
/// 在内容层 / 弹层里的退场替代。形制与 `ask_panel._miIconButton` 同源：
/// [MiFloatingActionButton] 小尺寸、无阴影，外包 [Tooltip]。
class MiIconButton extends StatelessWidget {
  const MiIconButton({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.onPressed,
    this.size = 32,
    this.iconSize = 18,
  });

  /// 悬停提示（与旧 `IconButton.tooltip` 同语义）。
  final String tooltip;

  /// 图标字形。
  final IconData icon;

  /// 点按回调；null = 禁用（降透明、不响应）。
  final VoidCallback? onPressed;

  /// 圆钮直径（默认 32，行内尾随同档）。
  final double size;

  /// 图标边长（默认 18）。
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    final MiThemeMode mode = MiTheme.modeOf(context);
    // key 只挂外层（super.key）；内层 FAB 不再传 key，避免同 key 双命中。
    return Tooltip(
      message: tooltip,
      child: MiFloatingActionButton(
        size: size,
        showShadow: false,
        color: MiSettingsPalette.pressFor(mode),
        themeMode: mode,
        onPressed: onPressed,
        child: Icon(
          icon,
          size: iconSize,
          color: onPressed == null
              ? MiSettingsPalette.labelFor(mode).withValues(alpha: 0.38)
              : MiSettingsPalette.labelFor(mode),
        ),
      ),
    );
  }
}

/// 内容层列表行（[SettingsTile] 同款形态，去掉彩色图标块）：主文案
/// （+ 可选副文）+ 右侧值 / 控件。
///
/// **点击反馈 = 整行满铺高亮带**（与 [SettingsTile] 同配方：压色渐变
/// 渐隐 120ms easeOut、方角、与卡片同宽、随卡片圆角裁切）；[onTap] 为
/// null 时只展示、不起高亮带。
class ContentRow extends StatefulWidget {
  /// 创建内容层列表行。
  const ContentRow({
    super.key,
    required this.title,
    this.subtitle,
    this.subtitleWidget,
    this.subtitleStyle,
    this.trailing,
    this.onTap,
    this.indent = 0,
    this.selected = false,
  }) : assert(
          subtitle == null || subtitleWidget == null,
          'ContentRow：subtitle（字符串）与 subtitleWidget（自定义部件）互斥。',
        );

  /// 主文案（16 / w400，单行省略）。
  final String title;

  /// 副文（可选；13，前景 55% 墨；与 [subtitleWidget] 互斥）。
  final String? subtitle;

  /// 副文自定义部件（可选；如 `FutureBuilder` 动态计数；与 [subtitle] 互斥）。
  final Widget? subtitleWidget;

  /// 副文样式覆盖（只对 [subtitle] 生效；成功 / 错误状态色等）。
  final TextStyle? subtitleStyle;

  /// 右侧内容（值文本 / 「时长 + 百分比」组合 / 控件等）。
  final Widget? trailing;

  /// 整行点击；null = 只展示。
  final VoidCallback? onTap;

  /// 左缩进（目录层级等；只推文字列，高亮带仍满铺行宽）。
  final double indent;

  /// 当前项标记（目录当前章等）：主文案换强调蓝墨（同 `ListTile.selected`
  /// 观感，但走 mi 配色）。
  final bool selected;

  @override
  State<ContentRow> createState() => _ContentRowState();
}

class _ContentRowState extends State<ContentRow> {
  /// 按压态（驱动整行高亮带；松开 / 取消后渐隐）。
  bool _pressed = false;

  void _setPressed(bool value) {
    if (widget.onTap == null || _pressed == value) return;
    setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final Widget row = AnimatedContainer(
      duration: SettingsKitMetrics.pressDuration,
      curve: Curves.easeOut,
      // 高亮带经 `decoration` 传色（同 [SettingsTile]：`decoration` 是公开
      // 字段，压色可被契约测试钉住）。
      decoration: BoxDecoration(
        color: _pressed
            ? SettingsKitMetrics.pressFor(theme.brightness)
            : Colors.transparent,
      ),
      constraints: const BoxConstraints(
        minHeight: SettingsKitMetrics.rowMinHeight,
      ),
      padding: EdgeInsets.fromLTRB(
        20 + widget.indent,
        widget.subtitle == null ? 0 : 10,
        20,
        widget.subtitle == null ? 0 : 10,
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  widget.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: widget.selected
                      ? ContentStyles.rowTitle(theme)
                          .copyWith(color: MiColors.accent)
                      : ContentStyles.rowTitle(theme),
                ),
                if (widget.subtitle != null) ...<Widget>[
                  const SizedBox(height: 3),
                  Text(
                    widget.subtitle!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: widget.subtitleStyle ??
                        ContentStyles.rowSubtitle(theme),
                  ),
                ],
                if (widget.subtitleWidget != null) ...<Widget>[
                  const SizedBox(height: 3),
                  widget.subtitleWidget!,
                ],
              ],
            ),
          ),
          if (widget.trailing != null) ...<Widget>[
            const SizedBox(width: 12),
            widget.trailing!,
          ],
        ],
      ),
    );
    return Semantics(
      button: widget.onTap != null,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        onTapDown: (_) => _setPressed(true),
        onTapUp: (_) => _setPressed(false),
        onTapCancel: () => _setPressed(false),
        child: row,
      ),
    );
  }
}

/// 分段选择器几何（**卡内紧凑推导值**——上游只有页面级胶囊行
/// 87.6×39.9 / 间距 11.9 / 自适应内缩 16 一档）。
abstract final class MiSegmentedMetrics {
  MiSegmentedMetrics._();

  /// 胶囊高度（卡内紧凑档：与小档按钮 28.3 同高）。
  static const double pillHeight = 28;

  /// 相邻胶囊间距。
  static const double gap = 6;

  /// 自适应宽下限 / 上限（短标签不留大留白、长标签不截断）。
  static const double minItemWidth = 40;
  static const double maxItemWidth = 72;

  /// 标签两侧内缩（页面级自适应档 16 的紧凑档）。
  static const double textInset = 12;

  /// 段前导小圆点（背景色选择等）的边长。
  static const double avatarSize = 14;
}

/// 分段选择器的一段。
class MiSegment<T> {
  /// 创建一段。
  const MiSegment({this.key, required this.value, required this.label, this.avatar});

  /// 段部件 key（测试 / 定位用；落在整段可点区域上）。
  final Key? key;

  /// 段值（回传给 [MiSegmented.onChanged]）。
  final T value;

  /// 段标签（单行，超宽省略号截断）。
  final String label;

  /// 段前导部件（可选；如背景色小圆点，按 [MiSegmentedMetrics.avatarSize]
  /// 定尺陈列）。
  final Widget? avatar;
}

/// 卡内紧凑分段选择器（统计页的「周 / 月 / 年」「日 / 周 / 月 / 年 / 全部」、
/// 设置子页的档位切换、抽屉里的模式切换共用）。
///
/// 形制 = mi_like 胶囊语言（见文件头）：选中胶囊高不透明 + 反色标签、
/// 未选胶囊低调填充 + 同墨标签；点按即切（[MiPressable] 统一三态，悬停
/// 只给未选胶囊）。与 [MiPillTabBar] 同配方、紧凑几何——上游无卡内分段
/// 组件（色值 / 圆角 / 动效全引 token，不散落字面量）。
class MiSegmented<T> extends StatelessWidget {
  /// 创建分段选择器。
  const MiSegmented({
    super.key,
    required this.segments,
    required this.value,
    required this.onChanged,
    this.themeMode,
    this.minItemWidth = MiSegmentedMetrics.minItemWidth,
    this.maxItemWidth = MiSegmentedMetrics.maxItemWidth,
    this.textInset = MiSegmentedMetrics.textInset,
  });

  /// 段序列（按展示顺序）。
  final List<MiSegment<T>> segments;

  /// 当前选中值。
  final T value;

  /// 点按某段的回传。
  final ValueChanged<T> onChanged;

  /// 明暗模式；null = 跟随环境 `Theme` 亮度（页面未注入 [MiTheme] 时的
  /// 统一取值口径，同 `MiTheme.modeOf`）。
  final MiThemeMode? themeMode;

  /// 自适应宽下限（短标签不留大留白）。
  final double minItemWidth;

  /// 自适应宽上限（长标签场景可放宽，如「仅已读（1~12章）」这类带括号
  /// 注解的段标签）。
  final double maxItemWidth;

  /// 标签两侧内缩。
  final double textInset;

  /// 自适应宽：量取标签文字自然宽（单行，不截断；`MiPillTabBar` 同式）。
  double _labelWidth(BuildContext context, String label) {
    final TextPainter painter = TextPainter(
      text: TextSpan(text: label, style: MiTypography.pillLabel),
      maxLines: 1,
      textDirection: Directionality.of(context),
    )..layout();
    final double width = painter.width;
    painter.dispose();
    return width;
  }

  @override
  Widget build(BuildContext context) {
    assert(segments.isNotEmpty, 'segments 不能为空');
    final MiThemeMode mode =
        themeMode ??
        (Theme.of(context).brightness == Brightness.light
            ? MiThemeMode.light
            : MiThemeMode.dark);
    final MiPillTabPalette palette = MiPillTabPalette.of(mode);
    // Wrap 而非 Row：定时停止 / 音色这类多段在窄抽屉里自动换行（单行场景
    // 布局与 Row 逐像素同）。
    return Wrap(
      spacing: MiSegmentedMetrics.gap,
      runSpacing: MiSegmentedMetrics.gap,
      children: <Widget>[
        for (int i = 0; i < segments.length; i++)
          _Segment<T>(
            key: segments[i].key,
            segment: segments[i],
            width: (_labelWidth(context, segments[i].label) +
                    2 * textInset)
                .clamp(
              minItemWidth,
              maxItemWidth,
            ),
            selected: segments[i].value == value,
            palette: palette,
            mode: mode,
            onTap: () => onChanged(segments[i].value),
          ),
      ],
    );
  }
}

class _Segment<T> extends StatelessWidget {
  const _Segment({
    super.key,
    required this.segment,
    required this.width,
    required this.selected,
    required this.palette,
    required this.mode,
    required this.onTap,
  });

  final MiSegment<T> segment;
  final double width;
  final bool selected;
  final MiPillTabPalette palette;
  final MiThemeMode mode;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    // 语义选中态（读屏可感知当前选中项）+ 三态反馈统一入口（与
    // `MiPillTabBar` 胶囊同构造：悬停只给未选胶囊）。
    return Semantics(
      button: true,
      selected: selected,
      label: segment.label,
      child: MiPressable(
        onPressed: onTap,
        mode: mode,
        hover: !selected,
        borderRadius: BorderRadius.circular(MiDimens.radiusPill),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: MiPillTabMetrics.fillFadeMs),
          curve: Curves.easeOut,
          width: width,
          height: MiSegmentedMetrics.pillHeight,
          decoration: ShapeDecoration(
            color: selected ? palette.selectedFill : palette.unselectedFill,
            shape: const MiSquircleBorder(MiDimens.radiusPill),
          ),
          alignment: Alignment.center,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              if (segment.avatar != null) ...<Widget>[
                SizedBox.square(
                  dimension: MiSegmentedMetrics.avatarSize,
                  child: segment.avatar,
                ),
                const SizedBox(width: 6),
              ],
              Flexible(
                child: Text(
                  segment.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: MiTypography.pillLabel.copyWith(
                    color: selected
                        ? palette.selectedLabel
                        : palette.unselectedLabel,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
