// 段落定位设施（`TTS-01`/`TTS-02` 朗读起点与高亮跟随的前置）：段落 key
// （[paragraphKey]）挂在段落渲染盒上，[findParagraphAt] 按几何命中、
// [findParagraphBox] 按 key 精确查找，另含段落原文 → 纯文本的 [plainParagraphText]。
//
// 为什么自建：分页模式同一段落在相邻页**两处实例化**（ClipRect 各自裁切），
// 原生选区 / 语义树都跨不了实例；段落 key 在两处各挂一份，任一份都能回答
// 「这一屏上画的是哪一段」。
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

/// 段落 key 前缀（`para\u0001`）。`ValueKey<String>` 值形如
/// `para\u0001{paraIndex}\u0001{chapterHref}`——paraIndex 在前（href 可含冒号 /
/// 斜杠，split 后取第 2 段，不会歧义）。
const String kParagraphKeyPrefix = 'para\u0001';

/// 段落定位 key：挂到 [InlineParagraph] 上，供 [findParagraphAt] 命中。
///
/// 跨页同段的两处实例同 key 不同父，不冲突（key 只需在兄弟间唯一）。
ValueKey<String> paragraphKey(String chapterHref, int paraIndex) =>
    ValueKey<String>('$kParagraphKeyPrefix$paraIndex\u0001$chapterHref');

/// 解析段落 key；非段落 key 返回 null。
({int paraIndex, String href})? parseParagraphKey(Key? key) {
  if (key is! ValueKey<String>) return null;
  final String value = key.value;
  if (!value.startsWith(kParagraphKeyPrefix)) return null;
  final List<String> parts = value.split('\u0001');
  if (parts.length != 3) return null;
  final int? paraIndex = int.tryParse(parts[1]);
  if (paraIndex == null) return null;
  return (paraIndex: paraIndex, href: parts[2]);
}

/// 一次段落命中（[findParagraphAt] 的返回）。
class ParagraphHit {
  const ParagraphHit({
    required this.render,
    required this.href,
    required this.paraIndex,
  });

  /// 命中的段落渲染对象（词边界 / 选区盒 / 坐标换算都在它上面做）。
  final RenderParagraph render;

  /// 段落所在章 href。
  final String href;

  /// 章内段落下标。
  final int paraIndex;
}

/// 从 [root] 子树里找「全局坐标 [globalPosition] 落在其绘制范围内」的段落。
///
/// 深度优先，遇到带段落 key 且几何包含命中的元素即返回。分页模式同段双实例的
/// 两份几何对齐（渲染契约保证），命中任一份算出的 TextPosition 相同，故「第一个
/// 命中」即正确答案。找不到（点在标题 / 图片 / 空白上）返回 null（调用方清选区）。
ParagraphHit? findParagraphAt(BuildContext root, Offset globalPosition) {
  if (root is! Element) return null;
  return _searchParagraph(root, globalPosition);
}

ParagraphHit? _searchParagraph(Element element, Offset global) {
  final ({int paraIndex, String href})? parsed =
      parseParagraphKey(element.widget.key);
  if (parsed != null) {
    final RenderObject? render = element.renderObject;
    if (render is RenderParagraph) {
      final Rect rect = render.localToGlobal(Offset.zero) & render.size;
      if (rect.contains(global)) {
        return ParagraphHit(
          render: render,
          href: parsed.href,
          paraIndex: parsed.paraIndex,
        );
      }
    }
  }
  ParagraphHit? hit;
  element.visitChildren((Element child) {
    if (hit != null) return;
    hit = _searchParagraph(child, global);
  });
  return hit;
}

/// 从 [root] 子树里按段落 key 精确找渲染盒（`TTS-02` 可视性判定用）。
///
/// 与 [findParagraphAt] 同款 DFS，但按 key 匹配而非几何命中（「段落 X 现在渲染在
/// 哪」是跟随滚动要回答的问题）。未构建 → null（调用方按不可见处理）；`Offstage`
/// 下仍照常 layout（只不绘制），翻页态照样可测。同段双实例取**先命中**的一份
/// ——两份几何对齐，任一份都能给出正确结论。
RenderBox? findParagraphBox(
  BuildContext root,
  String chapterHref,
  int paraIndex,
) {
  if (root is! Element) return null;
  return _searchBox(root, paragraphKey(chapterHref, paraIndex));
}

RenderBox? _searchBox(Element element, ValueKey<String> target) {
  if (element.widget.key == target) {
    final RenderObject? render = element.renderObject;
    if (render is RenderBox && render.hasSize) return render;
    return null;
  }
  RenderBox? found;
  element.visitChildren((Element child) {
    if (found != null) return;
    found = _searchBox(child, target);
  });
  return found;
}

/// 段落原文 → 纯文本（AI 摘要 / 问答 / 朗读用）：吞掉 NUL 标记（IMG/A/ID）与
/// `<b>`/`<i>` 白名单标签，只留可见文字。
String plainParagraphText(String raw) {
  if (!raw.contains('\x00')) return _stripInlineTags(raw);
  final List<String> parts = raw.split('\x00');
  final StringBuffer out = StringBuffer();
  for (int i = 0; i < parts.length; i++) {
    if (i.isEven) out.write(parts[i]); // 偶数段 = 可见文本
  }
  return _stripInlineTags(out.toString());
}

String _stripInlineTags(String text) =>
    text.replaceAll(RegExp(r'</?[bi]>'), '');
