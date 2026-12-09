// 字号 / 行距 / 字体 → TextStyle 的单一出口（`TYP-01` ~ `TYP-04`）：收敛 reader 侧
// 散落的 `TextStyle(fontSize: ..., height: ...)` 构造。纯函数，不依赖 IO。
import 'package:flutter/material.dart';

import 'reader_settings.dart';

/// 从 [settings] 产出正文 [TextStyle]。[theme] 预留（当前未使用）：未来按主题取
/// letter-spacing / word-spacing 时在本函数内扩展，避免改调用方。
TextStyle resolveTextStyle(ReaderSettings settings, {required ThemeData theme}) {
  return TextStyle(
    fontSize: settings.fontSize,
    height: settings.lineHeight,
    fontFamily: settings.fontFamily,
  );
}

/// 章标题字号倍率（相对正文）：章标题必须**明显大于**正文（负责人2026-12-01
/// 明示「章节字体太小、不够明显」）——旧口径钉死主题 `titleMedium`（16 号）比
/// 正文默认 20 号还小，且不随字号设置缩放。1.3× 后默认 26 号、加粗，任何字号档
/// 都保持「标题 > 正文」。
const double kHeadingFontScale = 1.3;

/// 章标题行高倍率：独立钉 1.5，**不随**用户正文行距拉开（单行标题保持紧凑）。
const double kHeadingLineHeight = 1.5;

/// 由**正文样式**推导章标题样式：字号 × [kHeadingFontScale]、加粗、行高
/// [kHeadingLineHeight]；字体族 / 回退链 / 颜色随正文（`TYP-07` / `TYP-08`）。
///
/// 测量（`_headingHeightOf`）与渲染（`_headingWidget` / ListView 路径
/// `_buildChapterItem`）共用本函数 ⇒ 占高恒等、两条渲染路径样式同源。
TextStyle resolveHeadingStyle(TextStyle bodyStyle) {
  return bodyStyle.copyWith(
    fontSize: (bodyStyle.fontSize ?? 20) * kHeadingFontScale,
    fontWeight: FontWeight.bold,
    height: kHeadingLineHeight,
  );
}
