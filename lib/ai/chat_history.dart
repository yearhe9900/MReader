// AI 阅读助手对话历史（按书持久化）。
//
// 设计口径：
//   · 与 `RagIndexStore` / `SummaryCache` 同目录（`<dataDir>/aiCache/`），
//     按书分文件 `chat_<bookId>.json`——重开某本书只读该书的小文件，
//     `SYNC-03` 全量备份按目录整体收；
//   · 落盘经 `JsonStore` → `AtomicFile`（`DATA-01` 原子写入 + 损坏回退）；
//   · 只保存**已完成轮次**（问题 + 回答 + 引用位置），流式中途 / 失败轮次不落盘；
//   · 每本最多保留 [maxTurns] 轮（旧轮从头部淘汰），防单书文件无限增长；
//   · `removeBook` 供书架删书连带清理（内存 + 磁盘含备份 / 隔离文件）。
import 'dart:io';

import '../format/book_source.dart';
import '../storage/atomic_file.dart';
import '../storage/json_store.dart';
import 'rag.dart';

/// 一轮已完成的问答（只读快照；UI 与持久化共用同一模型）。
class AiChatTurn {
  const AiChatTurn({
    required this.question,
    required this.answer,
    required this.snippets,
  });

  final String question;
  final String answer;

  /// 本轮回答引用的检索片段（含可跳转的 [SearchHit] 与展示文本）。
  final List<RagSnippet> snippets;

  Map<String, Object?> toJson() => <String, Object?>{
        'question': question,
        'answer': answer,
        'snippets': <Object?>[
          for (final RagSnippet snippet in snippets)
            <String, Object?>{
              'chapterIndex': snippet.hit.chapterIndex,
              'chapterTitle': snippet.hit.chapterTitle,
              'offset': snippet.hit.offset,
              'context': snippet.hit.context,
              'text': snippet.text,
            },
        ],
      };

  /// 防御式反序列化：问题 / 回答缺失则不还原该轮；引用逐条容错。
  static AiChatTurn? fromJson(Object? json) {
    if (json is! Map) return null;
    final Object? question = json['question'];
    final Object? answer = json['answer'];
    if (question is! String ||
        question.isEmpty ||
        answer is! String ||
        answer.isEmpty) {
      return null;
    }
    final List<RagSnippet> snippets = <RagSnippet>[];
    final Object? rawSnippets = json['snippets'];
    if (rawSnippets is List) {
      for (final Object? item in rawSnippets) {
        if (item is! Map) continue;
        final Object? chapterIndex = item['chapterIndex'];
        final Object? chapterTitle = item['chapterTitle'];
        final Object? offset = item['offset'];
        final Object? text = item['text'];
        if (chapterIndex is! num || offset is! num || text is! String) {
          continue;
        }
        final Object? context = item['context'];
        snippets.add(RagSnippet(
          hit: SearchHit(
            chapterIndex: chapterIndex.toInt(),
            chapterTitle: chapterTitle is String ? chapterTitle : '',
            offset: offset.toInt(),
            context: context is String ? context : '',
          ),
          text: text,
        ));
      }
    }
    return AiChatTurn(
      question: question,
      answer: answer,
      snippets: List<RagSnippet>.unmodifiable(snippets),
    );
  }
}

/// 按书持久化的 AI 对话历史服务（进程内共享，显式注入）。
class AiChatHistoryStore {
  AiChatHistoryStore([Directory? dir])
      : _dir = dir,
        _sep = Platform.pathSeparator;

  /// 单本最多保留轮数（超出淘汰最早轮次）。
  static const int maxTurns = 40;

  static const String _prefix = 'chat_';

  final Directory? _dir;
  final String _sep;

  /// 已加载 / 已保存的书籍历史（按 bookId）。
  final Map<String, List<AiChatTurn>> _mem = <String, List<AiChatTurn>>{};

  /// 在途读盘去重（同一本书并发打开只读一次）。
  final Map<String, Future<List<AiChatTurn>>> _pending =
      <String, Future<List<AiChatTurn>>>{};

  /// 读取某书的对话历史；无文件 / 损坏回退 → 空表（不抛）。
  Future<List<AiChatTurn>> load(String bookId) {
    if (bookId.isEmpty) {
      return Future<List<AiChatTurn>>.value(const <AiChatTurn>[]);
    }
    final List<AiChatTurn>? cached = _mem[bookId];
    if (cached != null) {
      return Future<List<AiChatTurn>>.value(cached);
    }
    final Future<List<AiChatTurn>>? pending = _pending[bookId];
    if (pending != null) return pending;
    final Future<List<AiChatTurn>> future = _loadImpl(bookId);
    _pending[bookId] = future;
    return future.whenComplete(() {
      if (identical(_pending[bookId], future)) _pending.remove(bookId);
    });
  }

  Future<List<AiChatTurn>> _loadImpl(String bookId) async {
    final JsonStore? store = _store(bookId);
    if (store == null) {
      final List<AiChatTurn> empty = <AiChatTurn>[];
      _mem[bookId] = empty;
      return empty;
    }
    try {
      final Object? json = await store.read();
      final List<AiChatTurn> turns = _parse(json);
      _mem[bookId] = turns;
      return turns;
    } catch (_) {
      // 读盘失败按空历史处理（下次保存重新写）。
      final List<AiChatTurn> empty = <AiChatTurn>[];
      _mem[bookId] = empty;
      return empty;
    }
  }

  /// 保存某书的对话历史（空表 = 清除该书历史）。
  ///
  /// 只截取最后 [maxTurns] 轮；写盘失败静默（内存仍可用，下次再试）。
  Future<void> save(String bookId, List<AiChatTurn> turns) async {
    if (bookId.isEmpty) return;
    if (turns.isEmpty) {
      await removeBook(bookId);
      return;
    }
    final List<AiChatTurn> capped = turns.length <= maxTurns
        ? List<AiChatTurn>.of(turns)
        : turns.sublist(turns.length - maxTurns);
    _mem[bookId] = List<AiChatTurn>.unmodifiable(capped);
    final JsonStore? store = _store(bookId);
    if (store == null) return;
    try {
      await store.write(<String, Object?>{
        'version': 1,
        'updatedAt': DateTime.now().millisecondsSinceEpoch,
        'turns': <Object?>[
          for (final AiChatTurn turn in capped) turn.toJson(),
        ],
      });
    } catch (_) {
      // 保存失败不影响当前会话（下次有变化再试）。
    }
  }

  /// 删除某书的对话历史（书架删书连带清理）。
  Future<void> removeBook(String bookId) async {
    _mem.remove(bookId);
    _pending.remove(bookId);
    final Directory? dir = _dir;
    if (dir == null || bookId.isEmpty) return;
    for (final String suffix in <String>['', '.bak', '.corrupt', '.tmp']) {
      final File file = File(
        '${dir.path}$_sep$_prefix$bookId.json$suffix',
      );
      try {
        if (await file.exists()) await file.delete();
      } catch (_) {
        // 清理失败不阻断删书主流程。
      }
    }
  }

  List<AiChatTurn> _parse(Object? json) {
    if (json is! Map) return <AiChatTurn>[];
    final Object? rawTurns = json['turns'];
    if (rawTurns is! List) return <AiChatTurn>[];
    final List<AiChatTurn> turns = <AiChatTurn>[];
    for (final Object? item in rawTurns) {
      final AiChatTurn? turn = AiChatTurn.fromJson(item);
      if (turn != null) turns.add(turn);
    }
    if (turns.length > maxTurns) {
      return turns.sublist(turns.length - maxTurns);
    }
    return turns;
  }

  JsonStore? _store(String bookId) {
    final Directory? dir = _dir;
    if (dir == null || bookId.isEmpty) return null;
    return JsonStore(
      AtomicFile(
        '${dir.path}$_sep$_prefix$bookId.json',
      ),
    );
  }
}
