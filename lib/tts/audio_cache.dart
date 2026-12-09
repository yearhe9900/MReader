// 在线 TTS 音频本地缓存（`TTS-07` ②「同一段文本二次朗读命中音频缓存」）。
//
// 形制：目录 = `<dataDir>/tts_audio/`，一条音频一个文件，文件名 = 请求指纹的 sha256
// hex（指纹算法见 `online_tts.dart` [OnlineTts.buildCacheKey]），命中判定 = 文件存在；
// 写入走「临时文件 + rename」（半截下载绝不覆盖既有条目），Windows 上 rename 到已
// 存在文件会失败 → 先删目标再 rename（同 `AtomicFile` 轮转口径）；按总字节数
// LRU 淘汰（默认 200MB），[clear] 仍保留给设置页手动清理。
import 'dart:io';
import 'dart:typed_data';

/// 默认音频缓存上限：200MB（段落音频通常 KB 级；上限防止长书 + 多音色累积失控）。
const int kTtsAudioCacheMaxBytes = 200 * 1024 * 1024;

/// 按段落缓存的音频文件仓（目录惰性创建）。
class TtsAudioCache {
  /// 用缓存目录构造（通常 `<dataDir>/tts_audio`）。
  TtsAudioCache(this.directory, {this.maxBytes = kTtsAudioCacheMaxBytes});

  /// 缓存目录。
  final Directory directory;

  /// 总字节数上限；`<= 0` 表示不限制（测试 / 特殊场景）。
  final int maxBytes;

  /// 写入计数：每 16 段才扫一次目录（避免每段 O(N) 列文件）。
  int _storesSincePrune = 0;

  /// 查缓存；命中返回文件，未命中返回 `null`。
  Future<File?> find(String key) async {
    final File file = _fileOf(key);
    try {
      return await file.exists() ? file : null;
    } catch (_) {
      return null; // 目录不可读等异常按未命中处理，走网络重取
    }
  }

  /// 落缓存（临时文件 + rename，覆盖旧条目）。
  Future<void> store(String key, Uint8List bytes) async {
    final File file = _fileOf(key);
    await file.parent.create(recursive: true);
    final File tmp = File('${file.path}.tmp');
    await tmp.writeAsBytes(bytes, flush: true);
    try {
      if (await file.exists()) {
        await file.delete();
      }
      await tmp.rename(file.path);
      _storesSincePrune++;
      final bool largeEntry =
          maxBytes > 0 && bytes.length >= maxBytes ~/ 8;
      if (_storesSincePrune >= 16 || largeEntry) {
        _storesSincePrune = 0;
        await prune();
      }
    } catch (_) {
      // 提交失败（磁盘满等）：缓存非关键路径，丢弃临时文件即可。
      try {
        if (await tmp.exists()) await tmp.delete();
      } catch (_) {}
    }
  }

  /// 按最后修改时间从旧到新淘汰，直到总字节数 ≤ [maxBytes]。
  ///
  /// 只处理 `.audio` 条目；单个文件超过上限时保留最新写入的那一个（避免
  /// 「写进去立刻被自己删掉」），下一次写入再淘汰。
  Future<void> prune() async {
    if (maxBytes <= 0) return;
    try {
      if (!await directory.exists()) return;
      final List<File> files = <File>[];
      int total = 0;
      await for (final FileSystemEntity entity in directory.list()) {
        if (entity is! File || !entity.path.endsWith('.audio')) continue;
        try {
          final FileStat stat = await entity.stat();
          files.add(entity);
          total += stat.size;
        } catch (_) {}
      }
      if (total <= maxBytes || files.isEmpty) return;
      if (files.length <= 1) return; // 单条超限：保留，下一次写入再淘汰
      files.sort((File a, File b) {
        final DateTime ma = _modifiedOf(a);
        final DateTime mb = _modifiedOf(b);
        final int byTime = ma.compareTo(mb);
        return byTime != 0 ? byTime : a.path.compareTo(b.path);
      });
      for (int i = 0; i < files.length - 1 && total > maxBytes; i++) {
        final File file = files[i];
        try {
          final int size = (await file.stat()).size;
          await file.delete();
          total -= size;
        } catch (_) {}
      }
    } catch (_) {
      // 清理失败不影响播放；下次写入再试。
    }
  }

  /// 当前缓存总字节数（设置页展示 / 测试）。
  Future<int> totalBytes() async {
    try {
      if (!await directory.exists()) return 0;
      int total = 0;
      await for (final FileSystemEntity entity in directory.list()) {
        if (entity is File && entity.path.endsWith('.audio')) {
          try {
            total += (await entity.stat()).size;
          } catch (_) {}
        }
      }
      return total;
    } catch (_) {
      return 0;
    }
  }

  /// 清空缓存（设置页「清理音频缓存」）。
  Future<void> clear() async {
    try {
      if (await directory.exists()) {
        await directory.delete(recursive: true);
      }
    } catch (_) {}
  }

  /// 当前条目数（设置页展示用；目录不存在 = 0）。
  Future<int> count() async {
    try {
      if (!await directory.exists()) return 0;
      int n = 0;
      await for (final FileSystemEntity e in directory.list()) {
        if (e is File && e.path.endsWith('.audio')) n++;
      }
      return n;
    } catch (_) {
      return 0;
    }
  }

  File _fileOf(String key) =>
      File('${directory.path}${Platform.pathSeparator}$key.audio');

  static DateTime _modifiedOf(File file) {
    try {
      return file.lastModifiedSync();
    } catch (_) {
      return DateTime.fromMillisecondsSinceEpoch(0);
    }
  }
}
