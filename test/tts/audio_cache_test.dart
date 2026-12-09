// 在线 TTS 音频缓存容量上限（P1）。
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mreader/tts/audio_cache.dart';

void main() {
  late Directory dir;
  late TtsAudioCache cache;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('mreader_tts_cache_');
    cache = TtsAudioCache(dir, maxBytes: 100);
  });

  tearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  test('超过字节上限时淘汰最旧条目', () async {
    await cache.store('a', Uint8List(60));
    await cache.store('b', Uint8List(60));
    await cache.prune();

    expect(await cache.find('a'), isNull, reason: '最旧的 a 应被淘汰');
    expect(await cache.find('b'), isNotNull, reason: '最新写入的 b 必须保留');
    expect(await cache.totalBytes(), lessThanOrEqualTo(100));
  });

  test('单条超过上限时保留最新一条，避免写进去立刻被删', () async {
    final TtsAudioCache tiny = TtsAudioCache(dir, maxBytes: 1);
    await tiny.store('only', Uint8List(60));
    expect(await tiny.find('only'), isNotNull);
    expect(await tiny.count(), 1);
  });

  test('clear 后目录与计数归零', () async {
    await cache.store('a', Uint8List(60));
    await cache.clear();
    expect(await cache.count(), 0);
    expect(await cache.totalBytes(), 0);
    expect(await cache.find('a'), isNull);
  });
}
