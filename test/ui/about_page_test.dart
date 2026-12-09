// 关于页（P2）：版本 / 许可 / 隐私入口与文案。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mreader/ui/about_page.dart';
import 'package:mreader/ui/glass_runtime.dart';

void main() {
  setUp(GlassRuntime.resetForTest);
  tearDown(GlassRuntime.resetForTest);

  testWidgets('关于页显示版本、许可与隐私入口', (WidgetTester tester) async {
    await tester.pumpWidget(const MaterialApp(home: AboutPage()));
    await tester.pumpAndSettle();

    expect(find.text('阅读M'), findsOneWidget);
    expect(find.text('版本 $kAppVersion'), findsOneWidget);
    expect(find.text('开源许可'), findsOneWidget);
    expect(find.text('隐私说明'), findsOneWidget);

    await tester.tap(find.text('隐私说明'));
    await tester.pumpAndSettle();
    expect(find.textContaining('API 密钥'), findsOneWidget);
  });
}
