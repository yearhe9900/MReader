// resolveTextStyle 单测（`TYP-01`）。
//
// 纯 Dart `test()`（非 `testWidgets`）。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mreader/typography/reader_settings.dart';
import 'package:mreader/typography/text_style_resolver.dart';

void main() {
  final ThemeData lightTheme = ThemeData.light();

  group('resolveHeadingStyle（章标题放大改版 2026-12-01）', () {
    test('默认字号 20 → 标题 26（×1.3）、加粗、行高 1.5', () {
      final TextStyle body =
          resolveTextStyle(const ReaderSettings(), theme: lightTheme);
      final TextStyle heading = resolveHeadingStyle(body);
      expect(heading.fontSize, 26.0);
      expect(heading.fontWeight, FontWeight.bold);
      expect(heading.height, 1.5);
    });

    test('任何字号档标题都比正文大（修「太小、不够明显」）', () {
      for (final double size in const <double>[12, 20, 36]) {
        final TextStyle body =
            resolveTextStyle(ReaderSettings(fontSize: size), theme: lightTheme);
        final TextStyle heading = resolveHeadingStyle(body);
        expect(heading.fontSize! / body.fontSize!, closeTo(1.3, 1e-9));
        expect(heading.fontSize, greaterThan(body.fontSize!));
      }
    });

    test('字体族 / 颜色随正文（TYP-07 / TYP-08）', () {
      final TextStyle body = resolveTextStyle(
        const ReaderSettings(fontFamily: 'serif'),
        theme: lightTheme,
      ).copyWith(color: const Color(0xFF333333));
      final TextStyle heading = resolveHeadingStyle(body);
      expect(heading.fontFamily, 'serif');
      expect(heading.color, const Color(0xFF333333));
    });
  });

  group('resolveTextStyle（TYP-01 字号/行距/字体）', () {
    test('默认设置', () {
      const ReaderSettings s = ReaderSettings();
      final TextStyle style = resolveTextStyle(s, theme: lightTheme);
      expect(style.fontSize, 20);
      expect(style.height, 1.6);
      expect(style.fontFamily, isNull);
    });

    test('字号 12', () {
      const ReaderSettings s = ReaderSettings(fontSize: 12);
      final TextStyle style = resolveTextStyle(s, theme: lightTheme);
      expect(style.fontSize, 12);
    });

    test('字号 36', () {
      const ReaderSettings s = ReaderSettings(fontSize: 36);
      final TextStyle style = resolveTextStyle(s, theme: lightTheme);
      expect(style.fontSize, 36);
    });

    test('行距 1.0', () {
      const ReaderSettings s = ReaderSettings(lineHeight: 1.0);
      final TextStyle style = resolveTextStyle(s, theme: lightTheme);
      expect(style.height, 1.0);
    });

    test('行距 2.6', () {
      const ReaderSettings s = ReaderSettings(lineHeight: 2.6);
      final TextStyle style = resolveTextStyle(s, theme: lightTheme);
      expect(style.height, 2.6);
    });

    test('字体 serif', () {
      const ReaderSettings s = ReaderSettings(fontFamily: 'serif');
      final TextStyle style = resolveTextStyle(s, theme: lightTheme);
      expect(style.fontFamily, 'serif');
    });

    test('字体 sans-serif', () {
      const ReaderSettings s = ReaderSettings(fontFamily: 'sans-serif');
      final TextStyle style = resolveTextStyle(s, theme: lightTheme);
      expect(style.fontFamily, 'sans-serif');
    });

    test('字体 null（系统默认）', () {
      const ReaderSettings s = ReaderSettings();
      final TextStyle style = resolveTextStyle(s, theme: lightTheme);
      expect(style.fontFamily, isNull);
    });
  });
}
