// 删书统一收口（P1）：书架 / 详情页共用同一服务，所有附属数据一次清干净。
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mreader/ai/rag.dart';
import 'package:mreader/ai/summary_cache.dart';
import 'package:mreader/ai/vocab_store.dart';
import 'package:mreader/library/book_deletion_service.dart';
import 'package:mreader/library/book_record.dart';
import 'package:mreader/library/library_repository.dart';
import 'package:mreader/meta/cover_store.dart';
import 'package:mreader/reader/bookmark.dart';
import 'package:mreader/reader/bookmark_store.dart';
import 'package:mreader/reader/progress_store.dart';
import 'package:mreader/reader/reading_progress.dart';
import 'package:mreader/settings/shelf_layout_store.dart';
import 'package:mreader/stats/reading_session.dart';
import 'package:mreader/stats/stats_service.dart';

import '../reader/reader_harness.dart' show TestAppPaths;

Uint8List _txtBytes() => Uint8List.fromList(utf8.encode('第一行\n第二行\n'));

void main() {
  late Directory root;
  late TestAppPaths paths;
  late LibraryRepository repo;
  late ProgressStore progress;
  late BookmarkStore bookmarks;
  late VocabStore vocab;
  late SummaryCache summaries;
  late RagIndexStore rag;
  late StatsService stats;
  late ShelfLayoutStore layout;
  late BookDeletionService service;
  late BookRecord record;

  setUp(() async {
    root = Directory.systemTemp.createTempSync('mreader_delete_');
    paths = TestAppPaths(root);
    repo = LibraryRepository(
      paths: paths,
      coverStore: FileCoverStore(paths),
    );
    progress = ProgressStore(paths);
    bookmarks = BookmarkStore(paths);
    vocab = VocabStore(root);
    summaries = SummaryCache(await paths.subDir('aiCache'));
    rag = RagIndexStore(await paths.subDir('aiCache'));
    stats = StatsService(paths);
    layout = ShelfLayoutStore(root);
    service = BookDeletionService(
      repository: repo,
      progressStore: progress,
      bookmarkStore: bookmarks,
      vocabStore: vocab,
      summaryCache: summaries,
      ragStore: rag,
      statsService: stats,
      shelfLayout: layout,
    );
    await vocab.load();
    await summaries.load();
    await layout.load();

    final ImportResult imported = await repo.importFile(
      bytes: _txtBytes(),
      fileName: '删我.txt',
    );
    record = imported.record;
  });

  tearDown(() {
    if (root.existsSync()) root.deleteSync(recursive: true);
  });

  test('删书级联清理副本外，还清进度 / 书签 / 生词 / 摘要 / RAG / 统计 / 分组', () async {
    await progress.save(ReadingProgress(
      bookId: record.bookId,
      chapterHref: 'h1',
      chapterIndex: 0,
      chapterPos: 0.5,
      updatedAt: 1,
    ));
    await bookmarks.save(record.bookId, <Bookmark>[
      Bookmark(
        bookId: record.bookId,
        chapterHref: 'h1',
        chapterIndex: 0,
        chapterPos: 0.5,
        chapterTitle: '第一章',
        createdAt: 1,
      ),
    ]);
    await vocab.add(VocabEntry(
      id: 'v1',
      word: '词',
      meaning: '释义',
      bookId: record.bookId,
      bookTitle: record.title,
      chapterHref: 'h1',
      paraIndex: 0,
      createdAt: DateTime(2026),
    ));
    await summaries.putChapter(ChapterSummaryEntry(
      bookId: record.bookId,
      chapterHref: 'h1',
      contentHash: 'h',
      model: 'm',
      maxChars: 200,
      text: '摘要',
      updatedAt: 1,
    ));
    await rag.ensure(
      bookId: record.bookId,
      titles: const <String>['第一章'],
      loadText: (int i) async => '正文',
    );
    await stats.ingest(<ReadingSession>[
      ReadingSession(
        id: 's1',
        bookId: record.bookId,
        dayKey: '2026-12-09',
        startedAt: 1,
        endedAt: 2000,
        duration: 1,
        start: SessionPosition(chapterHref: 'h1', chapterPos: 0),
        end: SessionPosition(chapterHref: 'h1', chapterPos: 0.5),
      ),
    ]);
    await layout.assignByName(record.bookId, '分组');

    await service.delete(record);

    expect(await repo.loadBooks(), isEmpty);
    expect(await progress.load(record.bookId), isNull);
    expect(await bookmarks.load(record.bookId), isEmpty);
    expect(vocab.entries, isEmpty);
    expect(summaries.chapterEntries, isEmpty);
    expect(stats.sessions, isEmpty);
    expect(layout.layout.groups, isEmpty);
    // RAG 内存与磁盘都清：再次 ensure 必须重新取文。
    bool rebuilt = false;
    await rag.ensure(
      bookId: record.bookId,
      titles: const <String>['第一章'],
      loadText: (int i) async {
        rebuilt = true;
        return '正文';
      },
    );
    expect(rebuilt, isTrue);
  });
}
