import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderImage, RenderRepaintBoundary;
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:node_diary/core/services/long_image_isolate_slicer.dart';
import 'package:node_diary/core/services/long_image_tile_service.dart';
import 'package:node_diary/ui/widgets/long_image/long_image_capture_scope.dart';
import 'package:node_diary/ui/widgets/long_image/long_image_policy.dart';
import 'package:node_diary/ui/widgets/long_image/long_image_tile_cache.dart';
import 'package:node_diary/ui/widgets/long_image/long_image_tile_window.dart';
import 'package:node_diary/ui/widgets/long_image/long_image_tiled_viewport.dart';
import 'package:node_diary/ui/widgets/long_image/long_image_tiles_view.dart';
import 'package:path/path.dart' as p;

LongImageTiles _syntheticTiles({
  int count = 12,
  int width = 1000,
  int tileHeight = 1000,
  int overlap = 2,
}) {
  final totalHeight = count * tileHeight;
  return LongImageTiles(
    width: width,
    height: totalHeight,
    tiles: <LongImageTile>[
      for (var i = 0; i < count; i += 1)
        LongImageTile(
          path: '/virtual/tile_$i.webp',
          top: i * tileHeight,
          height: i == count - 1 ? tileHeight : tileHeight + overlap,
        ),
    ],
  );
}

void main() {
  group('quantizeLongImageDecodeWidth', () {
    test('caps to sourceWidth and snaps smaller widths to 64px buckets', () {
      expect(quantizeLongImageDecodeWidth(1200, sourceWidth: 1080), 1080);
      expect(quantizeLongImageDecodeWidth(1080, sourceWidth: 1080), 1080);
      expect(quantizeLongImageDecodeWidth(710, sourceWidth: 2000), 768);
      expect(quantizeLongImageDecodeWidth(720, sourceWidth: 2000), 768);
      expect(quantizeLongImageDecodeWidth(768, sourceWidth: 2000), 768);
      expect(
        quantizeLongImageDecodeWidth(20000, sourceWidth: 12000),
        kSafeImageDecodeExtent,
      );
      expect(quantizeLongImageDecodeWidth(0, sourceWidth: 1080), 64);
    });
  });

  group('longImageTilesInNormalizedRange & computeLongImageTileWindow', () {
    final tiles = _syntheticTiles(count: 20, tileHeight: 1000);

    test('binary search finds exact intersecting tiles across 20 tiles', () {
      expect(
        longImageTilesInNormalizedRange(tiles, 2, -1),
        LongImageTileRange.empty,
      );
      expect(
        longImageTilesInNormalizedRange(tiles, 0, 0),
        const LongImageTileRange(0, 0),
      );
      // 0.25..0.35 对应 5000..7000：包含 tile 4（底 5002 >= 5000）到 tile 7（顶 7000）。
      expect(
        longImageTilesInNormalizedRange(tiles, 0.25, 0.35),
        const LongImageTileRange(4, 7),
      );
      expect(
        longImageTilesInNormalizedRange(tiles, 0.99, 1.0),
        const LongImageTileRange(19, 19),
      );
    });

    test('directional prefetch favors the travel direction', () {
      // 图片高 10000dp（每片 500dp），视口 1000dp，当前显示中间 5000..6000（tile 10..11）。
      final down = computeLongImageTileWindow(
        tiles: tiles,
        boxTop: -5000,
        boxHeight: 10000,
        viewportHeight: 1000,
        previous: LongImageTileRange.empty,
        scrollDirection: 1,
      );
      final up = computeLongImageTileWindow(
        tiles: tiles,
        boxTop: -5000,
        boxHeight: 10000,
        viewportHeight: 1000,
        previous: LongImageTileRange.empty,
        scrollDirection: -1,
      );
      // 向下滚多预取底部（+750dp 触及 tile 13），向上滚多预取顶部（-750dp 触及 tile 8）。
      expect(down.end, greaterThan(up.end));
      expect(up.start, lessThan(down.start));
    });

    test('hysteresis prevents tile churn when jiggling near a boundary', () {
      // 初始挂载 tile 2..4。
      const initial = LongImageTileRange(2, 4);
      // 微微向下滑过激活边界但仍在 deactivateMargin(1.25 屏) 内，tile 2 不卸载。
      final kept = computeLongImageTileWindow(
        tiles: tiles,
        boxTop: -1700,
        boxHeight: 10000,
        viewportHeight: 500,
        previous: initial,
        scrollDirection: 1,
      );
      expect(kept.contains(2), isTrue);
      expect(kept.contains(3), isTrue);
      expect(kept.contains(4), isTrue);
    });

    test('fling suppresses offscreen prefetch and trims trailing tiles', () {
      // 图片高 20000dp（每片 1000dp），视口 1000dp，当前正显示 10300..11300（tile 10..11）。
      final normal = computeLongImageTileWindow(
        tiles: tiles,
        boxTop: -10300,
        boxHeight: 20000,
        viewportHeight: 1000,
        previous: LongImageTileRange.empty,
        scrollDirection: 1,
        flinging: false,
      );
      final flinging = computeLongImageTileWindow(
        tiles: tiles,
        boxTop: -10300,
        boxHeight: 20000,
        viewportHeight: 1000,
        previous: LongImageTileRange.empty,
        scrollDirection: 1,
        flinging: true,
      );
      expect(flinging.count, lessThan(normal.count));
      // 甩动时只挂与视口直接相交的分片（tile 10..11），绝不提前预取视口外的 tile 12。
      expect(flinging, const LongImageTileRange(10, 11));
      expect(normal.contains(12), isTrue);
    });

    test('returns empty immediately when completely offscreen', () {
      expect(
        computeLongImageTileWindow(
          tiles: tiles,
          boxTop: 5000,
          boxHeight: 10000,
          viewportHeight: 500,
          previous: const LongImageTileRange(0, 2),
        ),
        LongImageTileRange.empty,
      );
    });
  });

  group('LongImageTileCache bounded LRU', () {
    test(
      'retains active tiles and evicts oldest inactive tiles over budget',
      () {
        final evicted = <Object>[];
        final cache = LongImageTileCache(
          maxBytes: 1000,
          maxEntries: 3,
          evict: (key) {
            evicted.add(key);
            return true;
          },
        );
        cache.markActive('t0', estimatedBytes: 400);
        cache.markActive('t1', estimatedBytes: 400);
        cache.markInactive('t0');
        // t0 不活跃但仍在预算（800 <= 1000）内，保留热缓存。
        expect(evicted, isEmpty);
        expect(cache.trackedCount, 2);

        // 加入 t2 后总字节 1200 > 1000：t0 最旧且不活跃，应被驱逐；活跃的 t1/t2 不受影响。
        cache.markActive('t2', estimatedBytes: 400);
        expect(evicted, <Object>['t0']);
        expect(cache.trackedCount, 2);
        expect(cache.activeCount, 2);

        // 所有条目都活跃且超预算时绝不驱逐活跃条目。
        cache.markActive('t3', estimatedBytes: 400);
        expect(evicted, <Object>['t0']);
        expect(cache.activeCount, 3);

        // 释放 t1 与 t2 后自动把最旧的非活跃条目裁剪回预算内。
        cache.markInactive('t1');
        cache.markInactive('t2');
        expect(evicted, <Object>['t0', 't1']);
        expect(cache.trackedBytes, lessThanOrEqualTo(1000));
      },
    );

    testWidgets(
      'evicts ResizeImage entries from Flutter ImageCache using obtained ResizeImageKey',
      (tester) async {
        final imageCache = PaintingBinding.instance.imageCache;
        imageCache.clear();
        imageCache.clearLiveImages();

        Future<Uint8List> solidPng(int r, int g, int b) async {
          final picture = img.Image(width: 64, height: 64, numChannels: 4);
          img.fill(picture, color: img.ColorRgba8(r, g, b, 255));
          return img.encodePng(picture);
        }

        Future<void> decodeIntoCache(ImageProvider provider) async {
          final completer = Completer<void>();
          final stream = provider.resolve(ImageConfiguration.empty);
          late final ImageStreamListener listener;
          listener = ImageStreamListener(
            (ImageInfo info, bool _) {
              stream.removeListener(listener);
              info.dispose();
              if (!completer.isCompleted) completer.complete();
            },
            onError: (Object error, StackTrace? stack) {
              stream.removeListener(listener);
              if (!completer.isCompleted) {
                completer.completeError(error, stack);
              }
            },
          );
          stream.addListener(listener);
          await completer.future;
        }

        final p0 = boundedImageProvider(
          MemoryImage(await solidPng(20, 40, 60)),
          width: 64,
        );
        final p1 = boundedImageProvider(
          MemoryImage(await solidPng(80, 100, 120)),
          width: 64,
        );
        await tester.runAsync(() async {
          await decodeIntoCache(p0);
          await decodeIntoCache(p1);
        });

        final key0 = await p0.obtainKey(ImageConfiguration.empty);
        final key1 = await p1.obtainKey(ImageConfiguration.empty);
        // ResizeImage 的实际缓存键不是 provider 本体。
        expect(key0, isNot(equals(p0)));
        expect(imageCache.containsKey(key0), isTrue);
        expect(imageCache.containsKey(key1), isTrue);
        final bytesBefore = imageCache.currentSizeBytes;

        final tileCache = LongImageTileCache(
          maxBytes: 16 * 1024,
          maxEntries: 1,
        );
        tileCache.markActive(p0, estimatedBytes: 16 * 1024);
        tileCache.markInactive(p0);
        // 仍有预算（1 片 <= 1 片），尚未淘汰。
        expect(imageCache.containsKey(key0), isTrue);

        // 加入 p1 超出预算：必须通过 ResizeImageKey 从真实 ImageCache 淘汰 p0。
        tileCache.markActive(p1, estimatedBytes: 16 * 1024);
        expect(tileCache.trackedCount, 1);
        expect(imageCache.containsKey(key0), isFalse);
        expect(imageCache.containsKey(key1), isTrue);
        expect(imageCache.currentSizeBytes, lessThan(bytesBefore));

        // 主动 evict 也会通过实际缓存键清掉剩余分片。
        tileCache.evict(p1);
        expect(imageCache.containsKey(key1), isFalse);
      },
    );

    testWidgets(
      'skips stale async obtainKey eviction when tile becomes active again',
      (tester) async {
        final imageCache = PaintingBinding.instance.imageCache;
        imageCache.clear();
        imageCache.clearLiveImages();

        final keyCompleter = Completer<_AsyncKey>();
        final asyncProvider = _DeferredKeyImageProvider(keyCompleter.future);
        final bytes = img.encodePng(
          img.fill(
            img.Image(width: 16, height: 16, numChannels: 4),
            color: img.ColorRgba8(10, 20, 30, 255),
          ),
        );
        final realKey = _AsyncKey('slot-0');
        final realProvider = MemoryImage(bytes);
        await tester.runAsync(() async {
          final done = Completer<void>();
          final stream = realProvider.resolve(ImageConfiguration.empty);
          late final ImageStreamListener listener;
          listener = ImageStreamListener((info, _) {
            stream.removeListener(listener);
            // 手动以 realKey 放入真实缓存以观察是否被误淘汰。
            imageCache.putIfAbsent(
              realKey,
              () => OneFrameImageStreamCompleter(
                Future<ImageInfo>.value(info.clone()),
              ),
            );
            info.dispose();
            done.complete();
          });
          stream.addListener(listener);
          await done.future;
        });
        expect(imageCache.containsKey(realKey), isTrue);

        final tileCache = LongImageTileCache(maxBytes: 100, maxEntries: 1);
        tileCache.markActive(asyncProvider, estimatedBytes: 100);
        tileCache.markInactive(asyncProvider);
        // 触发淘汰 asyncProvider（此时 obtainKey 尚未完成）。
        tileCache.markActive('other', estimatedBytes: 100);
        // 在异步 obtainKey 完成前又重新激活 asyncProvider。
        tileCache.markActive(asyncProvider, estimatedBytes: 100);
        keyCompleter.complete(realKey);
        await tester.runAsync(() => Future<void>.delayed(Duration.zero));

        expect(imageCache.containsKey(realKey), isTrue);
      },
    );
  });

  group('LongImageTilesView & LongImageTiledViewport widget optimizations', () {
    setUp(() => LongImageTileCache.instance.debugReset());

    testWidgets(
      'reuses ImageProvider instances, skips mipmaps at 1:1, and excludes tile semantics',
      (tester) async {
        final tiles = _syntheticTiles(count: 6, width: 400, tileHeight: 400);
        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(devicePixelRatio: 1),
            child: Directionality(
              textDirection: TextDirection.ltr,
              child: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: 400,
                  height: 2400,
                  child: LongImageTilesView(
                    tiles: tiles,
                    decodeWidth: 400,
                    visibleStart: 0,
                    visibleEnd: 0.3,
                  ),
                ),
              ),
            ),
          ),
        );

        final firstTileImage = tester.widget<Image>(
          find.descendant(
            of: find.byKey(const ValueKey<String>('/virtual/tile_1.webp')),
            matching: find.byType(Image),
          ),
        );
        expect(firstTileImage.filterQuality, FilterQuality.low);
        expect(firstTileImage.excludeFromSemantics, isTrue);
        final providerBefore = firstTileImage.image;

        // 区间平移但仍包含 tile_1：必须复用完全同一个 ImageProvider 实例。
        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(devicePixelRatio: 1),
            child: Directionality(
              textDirection: TextDirection.ltr,
              child: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: 400,
                  height: 2400,
                  child: LongImageTilesView(
                    tiles: tiles,
                    decodeWidth: 400,
                    visibleStart: 0.2,
                    visibleEnd: 0.5,
                  ),
                ),
              ),
            ),
          ),
        );

        final afterTileImage = tester.widget<Image>(
          find.descendant(
            of: find.byKey(const ValueKey<String>('/virtual/tile_1.webp')),
            matching: find.byType(Image),
          ),
        );
        expect(identical(afterTileImage.image, providerBefore), isTrue);

        // 当显示宽度缩到解码宽度一半以下时，自动切到 FilterQuality.medium 防止锯齿。
        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(devicePixelRatio: 1),
            child: Directionality(
              textDirection: TextDirection.ltr,
              child: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: 120,
                  height: 720,
                  child: LongImageTilesView(
                    tiles: tiles,
                    decodeWidth: 400,
                    visibleStart: 0,
                    visibleEnd: 0.3,
                  ),
                ),
              ),
            ),
          ),
        );
        final shrunk = tester.widget<Image>(find.byType(Image).first);
        expect(shrunk.filterQuality, FilterQuality.medium);
      },
    );

    testWidgets(
      'LongImageTiledViewport mounts zero tiles on frame 0, never decodes tile 0 when entering from bottom, and avoids rebuilds within a tile',
      (tester) async {
        final tiles = _syntheticTiles(count: 10, width: 400, tileHeight: 1000);
        final scroll = ScrollController(initialScrollOffset: 9600);
        addTearDown(scroll.dispose);
        final requestedPaths = <String>[];
        final ticker = ValueNotifier<bool>(true);
        addTearDown(ticker.dispose);

        await tester.pumpWidget(
          ValueListenableBuilder<bool>(
            valueListenable: ticker,
            builder: (context, enabled, _) => TickerMode(
              enabled: enabled,
              child: Directionality(
                textDirection: TextDirection.ltr,
                child: Align(
                  alignment: Alignment.topLeft,
                  child: SizedBox(
                    width: 400,
                    height: 400,
                    child: SingleChildScrollView(
                      controller: scroll,
                      child: SizedBox(
                        width: 400,
                        height: 10000,
                        child: LongImageTiledViewport(
                          tiles: tiles,
                          decodeWidth: 400,
                          providerOf: (path) {
                            requestedPaths.add(path);
                            return FileImage(File(path));
                          },
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );

        // 首帧测量前不提前挂载 tile 0。
        expect(find.byType(Image), findsNothing);
        expect(requestedPaths, isEmpty);

        // 帧后测量落位到最底部：只挂载底部末尾几片，绝不触碰 tile_0。
        await tester.pump();
        expect(find.byType(Image), findsWidgets);
        expect(requestedPaths, isNot(contains('/virtual/tile_0.webp')));
        expect(requestedPaths, contains('/virtual/tile_9.webp'));

        // 在末尾同一批分片内做 10 次小幅滚动：不触发新的 provider 请求。
        final countBefore = requestedPaths.length;
        for (var i = 1; i <= 10; i += 1) {
          scroll.jumpTo(9600 - i * 10);
          await tester.pump();
        }
        expect(requestedPaths.length, countBefore);

        // TickerMode 关闭：立刻卸载全部活跃分片。
        ticker.value = false;
        await tester.pump();
        expect(find.byType(Image), findsNothing);
      },
    );

    testWidgets(
      'LongImageTiledViewport follows LongImageCaptureScope bands without pre-decoding all tiles',
      (tester) async {
        tester.view.physicalSize = const Size(400, 3200);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final tiles = _syntheticTiles(count: 10, width: 400, tileHeight: 300);
        final capture = LongImageCaptureController();
        addTearDown(capture.dispose);

        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: Align(
              alignment: Alignment.topLeft,
              child: RepaintBoundary(
                key: capture.boundaryKey,
                child: LongImageCaptureScope(
                  controller: capture,
                  child: SizedBox(
                    width: 400,
                    height: 3000,
                    child: LongImageTiledViewport(
                      tiles: tiles,
                      decodeWidth: 400,
                      providerOf: (path) => FileImage(File(path)),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        // 预布局阶段（band == null）绝不挂载任何分片。
        expect(find.byType(Image), findsNothing);

        // 切到顶部条带 0..500：仅挂载顶部相交分片（不含末尾 tile_9）。
        capture.setBand(const LongImageCaptureBand(top: 0, bottom: 500));
        await tester.pump();
        expect(
          find.byKey(const ValueKey<String>('/virtual/tile_0.webp')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('/virtual/tile_9.webp')),
          findsNothing,
        );

        // 切到底部条带 2600..3000：卸载 tile_0、仅挂载底部相交分片。
        capture.setBand(const LongImageCaptureBand(top: 2600, bottom: 3000));
        await tester.pump();
        expect(
          find.byKey(const ValueKey<String>('/virtual/tile_0.webp')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey<String>('/virtual/tile_9.webp')),
          findsOneWidget,
        );

        // 回到预布局/无带态：全部分片卸载。
        capture.setBand(null);
        await tester.pump();
        expect(find.byType(Image), findsNothing);
      },
    );

    testWidgets(
      'LongImageTilesView memoizes subtree across sub-tile scroll drift and notifies error at most once',
      (tester) async {
        final tiles = _syntheticTiles(count: 6, width: 400, tileHeight: 400);
        var providerCalls = 0;
        var errorCallbacks = 0;
        ImageProvider providerOf(String path) {
          providerCalls += 1;
          return FileImage(File(path));
        }

        Widget buildAt(double start, double end) => MediaQuery(
          data: const MediaQueryData(devicePixelRatio: 1),
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 400,
                height: 2400,
                child: LongImageTilesView(
                  tiles: tiles,
                  decodeWidth: 400,
                  visibleStart: start,
                  visibleEnd: end,
                  providerOf: providerOf,
                  onTileLoadError: () => errorCallbacks += 1,
                ),
              ),
            ),
          ),
        );

        await tester.pumpWidget(buildAt(0.01, 0.10));
        final layoutBefore = tester.widget<LayoutBuilder>(
          find.byType(LayoutBuilder),
        );
        final callsBefore = providerCalls;

        // 连续微幅改变 visibleStart/visibleEnd 但仍落在同一片 tile_0 内：
        // 必须返回完全相同的 LayoutBuilder 实例且零新增 provider 构造。
        for (var i = 1; i <= 5; i += 1) {
          await tester.pumpWidget(buildAt(0.01 + i * 0.005, 0.10 + i * 0.005));
          final layoutAfter = tester.widget<LayoutBuilder>(
            find.byType(LayoutBuilder),
          );
          expect(identical(layoutAfter, layoutBefore), isTrue);
          expect(providerCalls, callsBefore);
        }

        // 磁盘分片缺失触发 errorBuilder 时，onTileLoadError 至多上报一次防止死循环。
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump();
        await tester.pump();
        expect(errorCallbacks, lessThanOrEqualTo(1));
      },
    );
  });

  group('LongImageIsolateSlicer & LongImageTileService', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('jotsy_isolate_slice_');
    });

    tearDown(() async {
      if (tempDir.existsSync()) {
        await tempDir.delete(recursive: true);
      }
    });

    test(
      'slices opaque tall PNG into cached JPEG tiles and skips small images',
      () async {
        final opaque = img.Image(width: 240, height: 2600, numChannels: 4);
        img.fill(opaque, color: img.ColorRgba8(40, 120, 200, 255));
        final opaqueFile = File(p.join(tempDir.path, 'opaque_tall.png'))
          ..writeAsBytesSync(img.encodePng(opaque));

        final cacheDir = await Directory(
          p.join(tempDir.path, 'cache'),
        ).create();
        final service = LongImageTileService(
          cacheDirectory: () async => cacheDir,
          supported: true,
          slicer: ({required source, required outDir, required tileHeight}) =>
              LongImageIsolateSlicer.slice(
                sourcePath: source,
                outDir: outDir,
                tileHeight: tileHeight,
              ),
        );

        final sliced = await service.tilesFor(opaqueFile.path);
        expect(sliced, isNotNull);
        expect(sliced!.width, 240);
        expect(sliced.height, 2600);
        expect(sliced.tiles, hasLength(3));
        expect(sliced.tiles.map((t) => t.top), <int>[0, 1024, 2048]);
        // 不透明 PNG 自动编码为高速 JPEG。
        expect(sliced.tiles.first.path, endsWith('.jpg'));
        for (final tile in sliced.tiles) {
          expect(File(tile.path).existsSync(), isTrue);
        }

        // 删除某一片并调用 invalidate 后自动重切恢复。
        await File(sliced.tiles[1].path).delete();
        service.invalidate(opaqueFile.path);
        final healed = await service.tilesFor(opaqueFile.path);
        expect(healed, isNotNull);
        expect(File(healed!.tiles[1].path).existsSync(), isTrue);

        // 小型长图（高 <= 1024）直接短路返回 null，不产生冗余磁盘缓存。
        final small = img.Image(width: 200, height: 800, numChannels: 3);
        final smallFile = File(p.join(tempDir.path, 'small_tall.png'))
          ..writeAsBytesSync(img.encodePng(small));
        expect(await service.tilesFor(smallFile.path), isNull);
      },
    );

    test(
      'preserves alpha channel as PNG tiles for transparent tall images',
      () async {
        final transparent = img.Image(width: 200, height: 2200, numChannels: 4);
        img.fill(transparent, color: img.ColorRgba8(10, 20, 30, 128));
        final sourceFile = File(p.join(tempDir.path, 'alpha_tall.png'))
          ..writeAsBytesSync(img.encodePng(transparent));
        final outDir = p.join(tempDir.path, 'alpha_out');

        final manifest = await LongImageIsolateSlicer.slice(
          sourcePath: sourceFile.path,
          outDir: outDir,
          tileHeight: 1024,
        );
        expect(manifest, isNotNull);
        final tiles = LongImageTiles.fromManifest(manifest!, outDir)!;
        expect(tiles.tiles, hasLength(3));
        expect(tiles.tiles.first.path, endsWith('.png'));
      },
    );

    test(
      'detects transparency via palette for 8-bit indexed PNGs and preserves alpha 0',
      () async {
        // 256 色 RGBA 调色板：索引 0 为全透明 (a=0)，其余 1..255 为完全不透明 (a=255)。
        final palette = img.PaletteUint8(256, 4);
        palette.setRgba(0, 0, 0, 0, 0);
        for (var i = 1; i < 256; i += 1) {
          palette.setRgba(i, 40, 120, 200, 255);
        }
        // 全图填满索引 255，只在像素 0（字节偏移 0，避开每 4 字节一次的 i=3,7,... 抽检）
        // 放入透明索引 0，确保逐字节按 RGBA 抽检必漏、按调色板检测必命中。
        final indexed = img.Image(
          width: 40,
          height: 2200,
          palette: palette,
          format: img.Format.uint8,
        );
        indexed.data!.toUint8List().fillRange(0, 40 * 2200, 255);
        indexed.data!.toUint8List()[0] = 0;

        final transparentFile = File(
          p.join(tempDir.path, 'indexed_transparent.png'),
        )..writeAsBytesSync(img.encodePng(indexed));
        final outDir = p.join(tempDir.path, 'indexed_alpha_out');

        final manifest = await LongImageIsolateSlicer.slice(
          sourcePath: transparentFile.path,
          outDir: outDir,
          tileHeight: 1024,
        );
        expect(manifest, isNotNull);
        final tiles = LongImageTiles.fromManifest(manifest!, outDir)!;
        expect(tiles.tiles, hasLength(3));
        expect(tiles.tiles.first.path, endsWith('.png'));

        final decodedTile0 = img.decodePng(
          File(tiles.tiles.first.path).readAsBytesSync(),
        )!;
        expect(decodedTile0.getPixel(0, 0).a, 0);
        expect(decodedTile0.getPixel(1, 0).a, 255);

        // 同样带透明调色板项但整图实际未引用透明索引的 8 位索引图仍可走高速 JPEG。
        indexed.data!.toUint8List()[0] = 255;
        final opaqueIndexedFile = File(
          p.join(tempDir.path, 'indexed_opaque.png'),
        )..writeAsBytesSync(img.encodePng(indexed));
        final opaqueOutDir = p.join(tempDir.path, 'indexed_opaque_out');
        final opaqueManifest = await LongImageIsolateSlicer.slice(
          sourcePath: opaqueIndexedFile.path,
          outDir: opaqueOutDir,
          tileHeight: 1024,
        );
        expect(opaqueManifest, isNotNull);
        final opaqueTiles = LongImageTiles.fromManifest(
          opaqueManifest!,
          opaqueOutDir,
        )!;
        expect(opaqueTiles.tiles.first.path, endsWith('.jpg'));
      },
    );

    testWidgets(
      'does not double-composite overlapping rows across translucent tile seams',
      (tester) async {
        tester.view.physicalSize = const Size(200, 2400);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final translucent = img.Image(width: 40, height: 2200, numChannels: 4);
        img.fill(translucent, color: img.ColorRgba8(40, 120, 200, 128));
        final sourceFile = File(p.join(tempDir.path, 'translucent_seam.png'));
        final outDir = p.join(tempDir.path, 'translucent_seam_out');
        final manifest = await tester.runAsync(() async {
          await sourceFile.writeAsBytes(img.encodePng(translucent));
          return LongImageIsolateSlicer.slice(
            sourcePath: sourceFile.path,
            outDir: outDir,
            tileHeight: 1024,
          );
        });
        expect(manifest, isNotNull);
        final tiles = LongImageTiles.fromManifest(manifest!, outDir)!;
        expect(tiles.tiles[0].height, 1026);
        expect(tiles.tiles[1].top, 1024);

        // 分别验证 1:1 整数接缝（高 2200）与非整数缩放接缝（高 733）下每行 alpha 均匀。
        for (final targetSize in const <Size>[Size(40, 2200), Size(20, 733)]) {
          final boundaryKey = GlobalKey();
          await tester.pumpWidget(
            MediaQuery(
              data: const MediaQueryData(
                devicePixelRatio: 1,
                disableAnimations: true,
              ),
              child: Directionality(
                textDirection: TextDirection.ltr,
                child: Align(
                  alignment: Alignment.topLeft,
                  child: RepaintBoundary(
                    key: boundaryKey,
                    child: SizedBox(
                      width: targetSize.width,
                      height: targetSize.height,
                      child: LongImageTilesView(
                        tiles: tiles,
                        decodeWidth: targetSize.width.round(),
                        visibleStart: 0,
                        visibleEnd: 1,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );

          for (var attempt = 0; attempt < 40; attempt += 1) {
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 15)),
            );
            await tester.pump();
            final rawImages = find.byType(RawImage).evaluate();
            if (rawImages.length == 3 &&
                rawImages.every(
                  (e) => (e.renderObject! as RenderImage).image != null,
                )) {
              break;
            }
          }
          await tester.pumpAndSettle();

          final rgba = (await tester.runAsync(() async {
            final boundary =
                boundaryKey.currentContext!.findRenderObject()!
                    as RenderRepaintBoundary;
            final rendered = await boundary.toImage(pixelRatio: 1);
            try {
              final data = await rendered.toByteData(
                format: ui.ImageByteFormat.rawRgba,
              );
              return data!.buffer.asUint8List();
            } finally {
              rendered.dispose();
            }
          }))!;

          final w = targetSize.width.round();
          final h = targetSize.height.round();
          expect(rgba.length, w * h * 4);
          final sampleX = w ~/ 2;
          // 两条接缝位置换算到当前渲染高度，检查上下各 6 行。
          for (final seamSourceY in const <int>[1024, 2048]) {
            final seamY = (seamSourceY / 2200 * h).round();
            for (var y = seamY - 6; y <= seamY + 6; y += 1) {
              if (y < 0 || y >= h) continue;
              final alpha = rgba[(y * w + sampleX) * 4 + 3];
              expect(
                alpha,
                128,
                reason:
                    'Size $targetSize seam $seamSourceY row y=$y got alpha=$alpha (expected 128 without double compositing or gap)',
              );
            }
          }
        }
      },
    );
  });
}

class _AsyncKey {
  const _AsyncKey(this.id);
  final String id;

  @override
  bool operator ==(Object other) => other is _AsyncKey && other.id == id;

  @override
  int get hashCode => id.hashCode;
}

class _DeferredKeyImageProvider extends ImageProvider<_AsyncKey> {
  const _DeferredKeyImageProvider(this.futureKey);
  final Future<_AsyncKey> futureKey;

  @override
  Future<_AsyncKey> obtainKey(ImageConfiguration configuration) => futureKey;

  @override
  ImageStreamCompleter loadImage(_AsyncKey key, ImageDecoderCallback decode) =>
      throw UnimplementedError();
}
