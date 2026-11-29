import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:node_diary/core/services/long_image_isolate_slicer.dart';
import 'package:node_diary/core/services/long_image_tile_service.dart';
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
  });
}
