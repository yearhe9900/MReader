// `AiChatHistoryStore` 单测：按书分文件、轮次上限、清空 / 删书。
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mreader/ai/chat_history.dart';
import 'package:mreader/ai/rag.dart';
import 'package:mreader/format/book_source.dart';

import '../test_config.dart';

AiChatTurn _turn(String q) => AiChatTurn(
      question: q,
      answer: '回答：$q',
      snippets: <RagSnippet>[
        RagSnippet(
          hit: SearchHit(
            chapterIndex: 2,
            chapterTitle: '第三章',
            offset: 128,
            context: '上下文',
          ),
          text: '片段正文',
        ),
      ],
    );

void main() {
  capTestTimeout();

  late Directory dir;
  late AiChatHistoryStore store;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('mreader_chat_history_');
    store = AiChatHistoryStore(dir);
  });

  tearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  test('按书落盘 / 回读：问题、回答与引用位置完整保留', () async {
    await store.save('b1', <AiChatTurn>[_turn('第一个问题'), _turn('第二个问题')]);

    final File file = File('${dir.path}${Platform.pathSeparator}chat_b1.json');
    expect(file.existsSync(), isTrue);

    // 新实例模拟重启：不走内存缓存，必须从磁盘回读。
    final AiChatHistoryStore reopened = AiChatHistoryStore(dir);
    final List<AiChatTurn> loaded = await reopened.load('b1');
    expect(loaded, hasLength(2));
    expect(loaded.first.question, '第一个问题');
    expect(loaded.first.answer, '回答：第一个问题');
    expect(loaded.first.snippets, hasLength(1));
    expect(loaded.first.snippets.first.text, '片段正文');
    expect(loaded.first.snippets.first.hit.chapterIndex, 2);
    expect(loaded.first.snippets.first.hit.chapterTitle, '第三章');
    expect(loaded.first.snippets.first.hit.offset, 128);

    // bookId 隔离：另一本书为空表。
    expect(await reopened.load('b2'), isEmpty);
  });

  test('单本最多保留 maxTurns 轮，超出淘汰最早轮次', () async {
    final List<AiChatTurn> many = <AiChatTurn>[
      for (int i = 0; i < AiChatHistoryStore.maxTurns + 5; i++)
        _turn('问题$i'),
    ];
    await store.save('b1', many);

    final List<AiChatTurn> loaded = await AiChatHistoryStore(dir).load('b1');
    expect(loaded, hasLength(AiChatHistoryStore.maxTurns));
    expect(loaded.first.question, '问题5');
    expect(loaded.last.question, '问题${AiChatHistoryStore.maxTurns + 4}');
  });

  test('保存空表 = 清除该书历史（内存 + 文件）', () async {
    await store.save('b1', <AiChatTurn>[_turn('待清除')]);
    final File file = File('${dir.path}${Platform.pathSeparator}chat_b1.json');
    expect(file.existsSync(), isTrue);

    await store.save('b1', const <AiChatTurn>[]);
    expect(file.existsSync(), isFalse);
    expect(await store.load('b1'), isEmpty);
  });

  test('removeBook 连带删除磁盘文件', () async {
    await store.save('b1', <AiChatTurn>[_turn('删书')]);
    final File file = File('${dir.path}${Platform.pathSeparator}chat_b1.json');
    expect(file.existsSync(), isTrue);

    await store.removeBook('b1');
    expect(file.existsSync(), isFalse);
    expect(await AiChatHistoryStore(dir).load('b1'), isEmpty);
  });

  test('未接线目录（null）时只保留内存历史', () async {
    final AiChatHistoryStore memory = AiChatHistoryStore();
    await memory.save('b1', <AiChatTurn>[_turn('内存')]);
    expect((await memory.load('b1')).single.question, '内存');
  });
}
