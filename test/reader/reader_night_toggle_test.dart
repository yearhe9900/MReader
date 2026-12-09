// 阅读页底部「日间 / 夜间」快捷开关的回归护栏。
//
// 背景（用户反馈）：点底部悬浮栏末格，图标 / 文案会变，但**页面配色不换**。
// 根因是快捷开关只改了阅读偏好里的本地 `themeMode`，没有写回驱动
// `MaterialApp.themeMode` 的 `SettingsStore` —— 应用主题没变，`_isNight` 自然
// 一直读到同一个亮度。
//
// 本文件钉住：
//   ① 点「夜间」后 `SettingsStore` 真的切成 dark，整树 `Theme.brightness` 变暗；
//   ② 页面底色切到夜间映射（不再白底——`TYP-08` 验收③）；
//   ③ 再点一次回到显式 light（即使系统是深色也得真的变亮，不能回落 system
//      造成「点了没反应」）；
//   ④ 末格文案始终表达**下一步动作**：暗色态显示「日间」，亮色态显示「夜间」。
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mreader/reader/progress_store.dart';
import 'package:mreader/reader/reader_page.dart';
import 'package:mreader/settings/settings_store.dart';
import 'package:mreader/theme/app_theme.dart';

import 'reader_harness.dart';
import '../test_config.dart';

/// 模拟 `app.dart` 的接线：设置一变就重建 `MaterialApp`（主题三态驱动整树）。
class _AppHost extends StatefulWidget {
  const _AppHost({
    required this.settings,
    required this.progressStore,
    required this.paths,
  });

  final SettingsStore settings;
  final ProgressStore progressStore;
  final TestAppPaths paths;

  @override
  State<_AppHost> createState() => _AppHostState();
}

class _AppHostState extends State<_AppHost> {
  @override
  void initState() {
    super.initState();
    widget.settings.addListener(_onSettingsChanged);
  }

  @override
  void dispose() {
    widget.settings.removeListener(_onSettingsChanged);
    super.dispose();
  }

  void _onSettingsChanged() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: resolveThemeMode(widget.settings.settings.themeMode),
      home: ReaderPage(
        source: FakeBookSource(),
        record: fakeRecord(),
        progressStore: widget.progressStore,
        repository: fakeRepository(widget.paths),
        settings: widget.settings,
      ),
    );
  }
}

void main() {
  capTestTimeout(); // 30s 超时兜底（见 test/test_config.dart）。

  testWidgets('底部「日间 / 夜间」切换真正换主题（SettingsStore + 页面配色）',
      (WidgetTester tester) async {
    final Directory tempDir =
        Directory.systemTemp.createTempSync('mreader_night_');
    addTearDown(() {
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    final TestAppPaths paths = TestAppPaths(tempDir);
    final SettingsStore settings = SettingsStore(tempDir);
    final ProgressStore progressStore = ProgressStore(paths);

    await tester.pumpWidget(_AppHost(
      settings: settings,
      progressStore: progressStore,
      paths: paths,
    ));
    await settle(tester);

    Brightness readerBrightness() => Theme.of(
          tester.element(find.byType(ReaderPage)),
        ).brightness;

    expect(readerBrightness(), Brightness.light, reason: '默认跟随系统亮色');
    expect(find.text('夜间'), findsNothing, reason: '夜间未开时按钮不在树上（先唤出 chrome）');

    await showChrome(tester);
    expect(find.text('夜间'), findsOneWidget, reason: '亮色态末格应是「切到夜间」');

    // ① 开夜间：写回应用设置 + 整树变暗。
    await tester.tap(find.byKey(const Key('reader-night')));
    await tester.pumpAndSettle();
    expect(settings.settings.themeMode, AppThemeMode.dark);
    expect(readerBrightness(), Brightness.dark, reason: '快捷开关必须驱动应用主题');
    expect(find.text('日间'), findsOneWidget, reason: '暗色态末格应是「切到日间」');

    // ② 页面底色走夜间映射（白底预设 → 深色，不产生白底）。
    final Scaffold scaffold = tester.widget<Scaffold>(
      find.descendant(
        of: find.byType(ReaderPage),
        matching: find.byType(Scaffold),
      ),
    );
    expect(scaffold.backgroundColor, isNotNull);
    expect(scaffold.backgroundColor!.computeLuminance(), lessThan(0.2),
        reason: '夜间页面底色必须是暗底（TYP-08 验收③）');

    // ③ 再点一次：回到显式日间（不回落 system，系统深色时也能真的变亮）。
    await tester.tap(find.byKey(const Key('reader-night')));
    await tester.pumpAndSettle();
    expect(settings.settings.themeMode, AppThemeMode.light);
    expect(readerBrightness(), Brightness.light);
    expect(find.text('夜间'), findsOneWidget);

    await closeBook(tester);
  });
}
