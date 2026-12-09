// 阅读页底部「AI」入口的集成护栏。
//
// 旧形态是「操作」菜单 → 四行 AI 功能列表；新口径（2026-12-07）：
//   · 底部六格第 4 格直接是「AI」，不再有「操作」；
//   · 点 AI 直接进对话栏（`showAskSheet` 的问答界面），摘要 / 人物 / 回顾
//     收进对话空态的快捷建议（见 `test/ai/ask_panel_test.dart`）。
//
// 同时保留 §2.122 顶栏契约：顶栏只留返回 + 听书胶囊，页面入口全在底部六格。
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mreader/ai/ai_client.dart';
import 'package:mreader/ai/chat_history.dart';
import 'package:mreader/ai/provider_store.dart';
import 'package:mreader/ai/rag.dart';
import 'package:mreader/ai/secure_key_store.dart';
import 'package:mreader/library/library_repository.dart';
import 'package:mreader/platform/secure_store_io.dart';
import 'package:mreader/reader/progress_store.dart';
import 'package:mreader/reader/reader_page.dart';
import 'package:mreader/ui/mi_like_ui/mi_like_ui.dart';

import 'reader_harness.dart';
import '../test_config.dart';

void main() {
  capTestTimeout(); // 30s 超时兜底（见 test/test_config.dart）。

  late Directory tempDir;
  late TestAppPaths paths;
  late LibraryRepository repo;
  late ProviderStore aiStore;
  late RagIndexStore ragStore;
  late AiClient aiClient;
  late AiChatHistoryStore aiChatHistory;

  setUp(() async {
    tempDir = Directory.systemTemp.createTempSync('mreader_ai_entry_');
    paths = TestAppPaths(tempDir);
    repo = fakeRepository(paths);
    aiStore = ProviderStore(
      tempDir,
      AiKeyVault(FileSecureStore(directory: tempDir)),
    );
    await aiStore.load();
    ragStore = RagIndexStore(); // 纯内存索引（入口测试不落盘）
    aiClient = AiClient();
    aiChatHistory = AiChatHistoryStore(tempDir);
  });

  tearDown(() {
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  Widget buildReader() => MaterialApp(
        home: ReaderPage(
          source: FakeBookSource(),
          record: fakeRecord(),
          progressStore: ProgressStore(paths),
          repository: repo,
          aiStore: aiStore,
          aiClient: aiClient,
          ragStore: ragStore,
          aiChatHistory: aiChatHistory,
        ),
      );

  group('阅读页 AI 入口', () {
    testWidgets('底部六格第 4 格是 AI（「操作」入口已移除）',
        (WidgetTester tester) async {
      // 不注入 AI 依赖：入口仍占格，但降禁用态。
      await tester.pumpWidget(MaterialApp(
        home: ReaderPage(
          source: FakeBookSource(),
          record: fakeRecord(),
          progressStore: ProgressStore(paths),
          repository: repo,
        ),
      ));
      await settle(tester);
      await showChrome(tester); // 默认沉浸全屏：顶栏要主动唤出（TYP-09）

      expect(find.byKey(const Key('reader-ai')), findsOneWidget);
      expect(find.byKey(const Key('reader-more')), findsNothing);
      expect(find.text('AI'), findsOneWidget);
      expect(find.text('操作'), findsNothing);

      // 未接线 AI 时降禁用态、但不从六格里摘掉。
      expect(
        tester
            .widget<MiActionEntry>(find.byKey(const Key('reader-ai')))
            .onPressed,
        isNull,
      );
    });

    testWidgets('点 AI 直接进对话栏（不是功能列表面板）',
        (WidgetTester tester) async {
      await tester.pumpWidget(buildReader());
      await settle(tester);
      await showChrome(tester);

      await tester.tap(find.byKey(const Key('reader-ai')));
      await settle(tester, rounds: 20); // 读历史是真 IO
      await tester.pumpAndSettle();

      expect(find.text('AI 阅读助手'), findsOneWidget,
          reason: 'AI 入口应直接打开对话界面');
      expect(find.byKey(const Key('ask-input')), findsOneWidget);
      expect(find.byKey(const Key('ask-context')), findsOneWidget);
      expect(find.textContaining('书架书名'), findsWidgets,
          reason: '上下文行应带上当前书名');
      expect(find.byKey(const Key('ask-conversation')), findsNothing,
          reason: '尚未提问时是空态，不渲染消息列表');
      expect(find.byKey(const Key('reader-ai-panel')), findsNothing,
          reason: '旧「操作」抽屉已下线');
    });

    testWidgets('打开时按书加载历史；新对话清空持久化',
        (WidgetTester tester) async {
      final String bookId = fakeRecord().bookId;
      await tester.runAsync(() => aiChatHistory.save(bookId, <AiChatTurn>[
            const AiChatTurn(
              question: '上次的问题',
              answer: '上次的回答',
              snippets: <RagSnippet>[],
            ),
          ]));

      await tester.pumpWidget(buildReader());
      await settle(tester);
      await showChrome(tester);
      await tester.tap(find.byKey(const Key('reader-ai')));
      await settle(tester, rounds: 20); // 读历史是真 IO
      await tester.pumpAndSettle();

      // 未配置 AI 会先弹引导框，关掉后继续验证历史区。
      if (find.text('知道了').evaluate().isNotEmpty) {
        await tester.tap(find.text('知道了'));
        await tester.pumpAndSettle();
      }

      expect(find.byKey(const Key('ask-conversation')), findsOneWidget);
      expect(find.text('上次的问题'), findsOneWidget);
      expect(find.text('上次的回答'), findsOneWidget);

      await tester.tap(find.byKey(const Key('ask-new-chat')));
      await tester.pump();
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)));

      expect(find.text('上次的问题'), findsNothing);
      final List<AiChatTurn>? reloaded = await tester.runAsync(
          () => AiChatHistoryStore(tempDir).load(bookId));
      expect(reloaded, isEmpty);
    });
  });

  group('阅读页顶栏分组（AppBar）', () {
    testWidgets('§2.122 顶栏只留胶囊导航；原顶栏入口全部在底部六格',
        (WidgetTester tester) async {
      await tester.pumpWidget(buildReader());
      await settle(tester);
      await showChrome(tester); // 默认沉浸全屏：顶栏要主动唤出（TYP-09）

      final AppBar bar = tester.widget<AppBar>(find.byType(AppBar));
      // §2.122：顶栏动作区清空，返回 / 听书两枚圆钮放进胶囊 title 里。
      expect(bar.actions, isEmpty,
          reason: '顶栏动作过多会把中间章节读数挤没');
      expect(find.byType(MiFloatingActionButton), findsNWidgets(2),
          reason: '左返回 + 右听书各一枚 MiFloatingActionButton');
      expect(find.byKey(const Key('reader-top-bar')), findsOneWidget);

      // 中间只显示「当前章节名 · 进度」；书名已从顶栏下线。
      expect(find.byKey(const Key('reader-top-title')), findsOneWidget);
      expect(find.text('书架书名'), findsNothing);
      expect(find.text('第一章'), findsWidgets);
      expect(find.textContaining('%'), findsWidgets);

      // 关键入口 Key 全在场（原顶栏 4 个已迁到底部六格）。
      for (final String key in <String>[
        'reader-search',
        'reader-bookmarks',
        'reader-appearance',
        'reader-toc',
        'reader-ai',
        'reader-night',
      ]) {
        expect(find.byKey(Key(key)), findsOneWidget, reason: '缺入口 $key');
      }
      // 全屏切换按钮**已移除**（默认即全屏、点正文切换）。
      expect(find.byKey(const Key('reader-fullscreen-enter')), findsNothing);
      expect(find.byKey(const Key('reader-fullscreen-exit')), findsNothing);
    });
  });
}
