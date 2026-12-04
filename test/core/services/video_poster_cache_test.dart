import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/services/storage/media_compressor.dart';
import 'package:node_diary/core/services/storage/storage_usage_models.dart';
import 'package:node_diary/core/services/video_poster_cache.dart';
import 'package:path/path.dart' as p;

import '../../support/fake_media_compressor.dart';

/// 取帧时写一个假的 JPEG，记录调用；[fail] 为 true 时取不到帧。
class _FrameCompressor extends FakeMediaCompressor {
  final List<(String, int)> calls = <(String, int)>[];
  final List<List<String>> probeCalls = <List<String>>[];
  final Map<String, StorageVideoInfo> probed = <String, StorageVideoInfo>{};
  bool fail = false;
  bool writeEmptyFile = false;
  Completer<void>? gate;
  int activeOps = 0;
  int maxConcurrentOps = 0;

  @override
  Future<Map<String, StorageVideoInfo>> probeVideos(List<String> paths) async {
    probeCalls.add(List<String>.of(paths));
    activeOps++;
    if (activeOps > maxConcurrentOps) maxConcurrentOps = activeOps;
    try {
      await gate?.future;
      if (fail) return const <String, StorageVideoInfo>{};
      return <String, StorageVideoInfo>{
        for (final path in paths)
          if (probed[path] case final info?) path: info,
      };
    } finally {
      activeOps--;
    }
  }

  @override
  Future<bool> videoThumbnail(
    String source, {
    required String target,
    int maxSide = 320,
  }) async {
    calls.add((source, maxSide));
    activeOps++;
    if (activeOps > maxConcurrentOps) maxConcurrentOps = activeOps;
    try {
      await gate?.future;
      if (fail) return false;
      await File(target).create(recursive: true);
      await File(target).writeAsBytes(
        writeEmptyFile ? const <int>[] : const <int>[0xFF, 0xD8, 0xFF],
      );
      return true;
    } finally {
      activeOps--;
    }
  }
}

void main() {
  late Directory root;
  late File video;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('video_poster_cache_');
    video = File(p.join(root.path, 'trip.mp4'))..writeAsBytesSync([1, 2, 3]);
  });

  tearDown(() async {
    if (root.existsSync()) await root.delete(recursive: true);
  });

  VideoPosterCache cache(MediaCompressor compressor) => VideoPosterCache(
    compressor: compressor,
    temporaryDirectory: () async => root,
  );

  test('writes one frame per file and size, then reuses it', () async {
    final compressor = _FrameCompressor()..gate = Completer<void>();
    final posters = cache(compressor);
    // 同一键的并发请求只取一次帧。
    final first = posters.posterOf(video.path, maxSide: 720);
    final second = posters.posterOf(video.path, maxSide: 720);
    compressor.gate!.complete();
    final frame = await first;
    expect(await second, frame);
    expect(frame, isNotNull);
    expect(
      p.isWithin(p.join(root.path, VideoPosterCache.directoryName), frame!),
      isTrue,
    );
    expect(File(frame).existsSync(), isTrue);
    expect(compressor.calls, [(video.path, 720)]);

    // 新的缓存实例（下次启动）直接用磁盘上的帧。
    final again = cache(compressor);
    expect(await again.posterOf(video.path, maxSide: 720), frame);
    expect(compressor.calls, hasLength(1));

    // 不同的最长边是另一帧。
    expect(await posters.posterOf(video.path), isNot(frame));
    expect(compressor.calls.last, (video.path, VideoPosterCache.listMaxSide));
  });

  test('a replaced file gets a new frame', () async {
    final compressor = _FrameCompressor();
    final posters = cache(compressor);
    final before = await posters.posterOf(video.path);
    video
      ..writeAsBytesSync([1, 2, 3, 4, 5])
      ..setLastModifiedSync(DateTime(2030));
    final after = await posters.posterOf(video.path);
    expect(after, isNot(before));
    expect(compressor.calls, hasLength(2));
  });

  test('failures are not remembered and missing files are skipped', () async {
    final compressor = _FrameCompressor()..fail = true;
    final posters = cache(compressor);
    expect(await posters.posterOf(video.path), isNull);
    compressor.fail = false;
    expect(await posters.posterOf(video.path), isNotNull);
    expect(compressor.calls, hasLength(2));

    expect(await posters.posterOf(p.join(root.path, 'missing.mp4')), isNull);
    expect(compressor.calls, hasLength(2));
  });

  test('platforms without frame extraction return null without IO', () async {
    final posters = cache(const UnsupportedMediaCompressor());
    expect(posters.isSupported, isFalse);
    expect(await posters.posterOf(video.path), isNull);
    expect(await posters.infoOf(video.path), isNull);
    expect(
      Directory(p.join(root.path, VideoPosterCache.directoryName)).existsSync(),
      isFalse,
    );
  });

  test(
    'infoOf caches and coalesces video metadata and bounds native concurrency',
    () async {
      final compressor = _FrameCompressor()
        ..gate = Completer<void>()
        ..probed[video.path] = const StorageVideoInfo(
          width: 1080,
          height: 1920,
          durationMs: 45000,
          bitrate: 1000000,
        );
      final posters = cache(compressor);
      expect(posters.peekInfo(video.path), isNull);

      final a = posters.infoOf(video.path);
      final b = posters.infoOf(video.path);
      final files = <File>[
        for (var i = 0; i < 4; i++)
          File(p.join(root.path, 'v_$i.mp4'))..writeAsBytesSync([i]),
      ];
      final thumbs = [for (final f in files) posters.posterOf(f.path)];
      await Future<void>.delayed(Duration.zero);
      // 并发上限为 2，避免多段视频同时占满原生 MediaMetadataRetriever。
      expect(compressor.maxConcurrentOps, lessThanOrEqualTo(2));

      compressor.gate!.complete();
      final info = await a;
      expect(await b, info);
      expect(info?.width, 1080);
      expect(info?.durationMs, 45000);
      expect(posters.peekInfo(video.path), info);
      expect(compressor.probeCalls, hasLength(1));
      expect((await Future.wait(thumbs)).every((p) => p != null), isTrue);
    },
  );

  test(
    'recovers from 0-byte corrupted disk cache and rejects empty thumbnail output',
    () async {
      final compressor = _FrameCompressor()..writeEmptyFile = true;
      final posters = cache(compressor);

      // 原生即便返回 true，若落盘文件为 0 字节也不应返回并应顺手清理。
      expect(await posters.posterOf(video.path, maxSide: 720), isNull);
      expect(posters.peekPoster(video.path, maxSide: 720), isNull);

      compressor.writeEmptyFile = false;
      final valid = await posters.posterOf(video.path, maxSide: 720);
      expect(valid, isNotNull);
      expect(posters.peekPoster(video.path, maxSide: 720), valid);

      // 模拟历史损坏的 0 字节磁盘缓存文件：新实例必须删掉并重新取帧。
      await File(valid!).writeAsBytes(const <int>[]);
      final freshCache = cache(compressor);
      final rebuilt = await freshCache.posterOf(video.path, maxSide: 720);
      expect(rebuilt, valid);
      expect(await File(rebuilt!).length(), greaterThan(0));
      expect(compressor.calls, hasLength(3));
    },
  );

  test('supports file:// URI, peekPoster and invalidatePoster', () async {
    final compressor = _FrameCompressor();
    final posters = cache(compressor);
    final fileUri = Uri.file(video.path).toString();

    final frame = await posters.posterOf(fileUri, maxSide: 720);
    expect(frame, isNotNull);
    expect(posters.peekPoster(video.path, maxSide: 720), frame);
    expect(posters.peekPoster(fileUri, maxSide: 720), frame);

    await posters.invalidatePoster(video.path, maxSide: 720);
    expect(posters.peekPoster(video.path, maxSide: 720), isNull);
    expect(File(frame!).existsSync(), isFalse);

    final regenerated = await posters.posterOf(video.path, maxSide: 720);
    expect(regenerated, frame);
    expect(File(regenerated!).existsSync(), isTrue);
    expect(compressor.calls, hasLength(2));
  });

  test(
    'withCancellation skips offscreen queued posters and runs newest visible first (LIFO)',
    () async {
      final compressor = _FrameCompressor()..gate = Completer<void>();
      final posters = cache(compressor);
      final files = <File>[
        for (var i = 0; i < 5; i++)
          File(p.join(root.path, 'q_$i.mp4'))..writeAsBytesSync([i + 1]),
      ];

      // 前两段占满原生 2 并发槽位。
      final running0 = posters.posterOf(files[0].path);
      final running1 = posters.posterOf(files[1].path);
      await Future<void>.delayed(const Duration(milliseconds: 10));

      // 后三段进入等待队列：q_2 已离屏取消，q_3 与 q_4 仍在视口内（q_4 最新）。
      var keep2 = true;
      final queued2 = VideoPosterCache.withCancellation(
        () => keep2,
        () => posters.posterOf(files[2].path),
      );
      final queued3 = VideoPosterCache.withCancellation(
        () => true,
        () => posters.posterOf(files[3].path),
      );
      final queued4 = VideoPosterCache.withCancellation(
        () => true,
        () => posters.posterOf(files[4].path),
      );
      await Future<void>.delayed(const Duration(milliseconds: 10));
      keep2 = false;

      compressor.gate!.complete();
      expect(await running0, isNotNull);
      expect(await running1, isNotNull);
      expect(await queued2, isNull);
      expect(await queued3, isNotNull);
      expect(await queued4, isNotNull);

      final invokedPaths = compressor.calls.map((c) => c.$1).toList();
      expect(invokedPaths, isNot(contains(files[2].path)));
      expect(
        invokedPaths.indexOf(files[4].path),
        lessThan(invokedPaths.indexOf(files[3].path)),
      );
    },
  );
}
