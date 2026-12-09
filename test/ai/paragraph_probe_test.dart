// `TTS-01`/`TTS-02` 前置：段落定位底座纯逻辑。
//
// 覆盖：段落 key 编解码（含 href 带冒号/斜杠的歧义防御）、段落纯文本化
// （NUL 标记 + `<b>`/`<i>` 白名单标签）。
// 纯 `test()`，无 widget、无 IO。
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/widgets.dart';
import 'package:mreader/reader/paragraph_probe.dart';

void main() {
  group('paragraphKey / parseParagraphKey', () {
    test('往返：paraIndex 在前，href 原样（可含冒号 / 斜杠）', () {
      final ValueKey<String> key = paragraphKey('OEBPS/ch1.xhtml#s2', 7);
      final ({int paraIndex, String href})? parsed = parseParagraphKey(key);
      expect(parsed, isNotNull);
      expect(parsed!.paraIndex, 7);
      expect(parsed.href, 'OEBPS/ch1.xhtml#s2');
    });

    test('非段落 key（其它 ValueKey / 非 ValueKey）→ null', () {
      expect(parseParagraphKey(const ValueKey<int>(3)), isNull);
      expect(parseParagraphKey(const ValueKey<String>('other')), isNull);
      expect(parseParagraphKey(const Key('plain')), isNull);
      expect(parseParagraphKey(null), isNull);
    });

    test('结构损坏（段数不对 / 下标非数字）→ null', () {
      expect(
        parseParagraphKey(const ValueKey<String>('para\u0001abc')),
        isNull,
      );
      expect(
        parseParagraphKey(const ValueKey<String>('para\u0001x\u0001h1')),
        isNull,
      );
      expect(
        parseParagraphKey(const ValueKey<String>('para\u00011\u0001h1\u0001x')),
        isNull,
      );
    });
  });

  group('plainParagraphText', () {
    test('无标记纯文本原样', () {
      expect(plainParagraphText('普通段落'), '普通段落');
    });

    test('NUL 标记段只取偶数段（IMG/A/ID 标记不进 AI 输入）', () {
      expect(
        plainParagraphText('前\x00AOEBPS/a\x00后'),
        '前后',
      );
      // 多个标记：0/2/4 段为可见文本。
      expect(
        plainParagraphText('a\x00I1\x00b\x00IMG2\x00c'),
        'abc',
      );
    });

    test('<b>/<i> 白名单标签剥掉', () {
      expect(plainParagraphText('一<b>二</b>三<i>四</i>'), '一二三四');
      expect(plainParagraphText('<b>加粗</b>'), '加粗');
    });

    test('标记与标签混合', () {
      expect(
        plainParagraphText('见<b>注\x00N1\x00释</b>处'),
        '见注释处',
      );
    });
  });
}
