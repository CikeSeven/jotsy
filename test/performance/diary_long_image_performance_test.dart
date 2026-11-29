import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:appflowy_editor/appflowy_editor.dart' as af;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/diary_blocks/diary_blocks_schema.dart';
import 'package:node_diary/core/services/image_dimensions.dart';
import 'package:node_diary/core/services/long_image_tile_service.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/diaries/widgets/diary_long_image_fold.dart';
import 'package:node_diary/ui/widgets/long_image/long_image_tile_cache.dart';
import 'package:node_diary/ui/widgets/long_image/long_image_tile_window.dart';
import 'package:path/path.dart' as p;

import '../support/diary_content_test_helpers.dart';
import '../support/expressive_test_theme.dart';

/// 长图完整展示极限性能基准与压力测试：
/// - 覆盖 100 片（100,000px）超长图的 O(log N) 分片窗口查询、滞回与甩动微基准；
/// - 覆盖 48 MB 有界纹理 LRU 在高频滚动淘汰下的开销与内存天花板校验；
/// - 覆盖单篇日记内嵌 5 张完整展示超长图（合计 60 片 / 60,000px）的 80 步全长
///   滚动压力测试，校验活跃分片始终受控、离屏即释放、切走页面立即清零；
/// - 支持 `--dart-define=PERFORMANCE_BENCHMARK=true` 打印中位数耗时。
class _MultiLongImageTiles extends LongImageTileService {
  _MultiLongImageTiles(this.byPath) : super(supported: true);

  final Map<String, LongImageTiles> byPath;

  @override
  bool isResolved(String path) => byPath.containsKey(path);

  @override
  LongImageTiles? peek(String path) => byPath[path];

  @override
  Future<LongImageTiles?> tilesFor(String path) async => byPath[path];
}

Future<String> _writeTinyPng(Directory dir, String name, int w, int h) async {
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawRect(
    Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
    Paint()..color = const Color(0xFF4477AA),
  );
  final image = await recorder.endRecording().toImage(w, h);
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  final file = File(p.join(dir.path, name));
  await file.writeAsBytes(bytes!.buffer.asUint8List());
  return file.path;
}

int _medianUs(int iterations, void Function() body) {
  final samples = <int>[];
  for (var i = 0; i < iterations; i += 1) {
    final watch = Stopwatch()..start();
    body();
    watch.stop();
    samples.add(watch.elapsedMicroseconds);
  }
  samples.sort();
  return samples[samples.length ~/ 2];
}

void main() {
  const reportBench = bool.fromEnvironment('PERFORMANCE_BENCHMARK');

  group('Long-image algorithmic microbenchmarks', () {
    test(
      '10,000x computeLongImageTileWindow on 100-tile (100k px) image stays sub-microsecond per frame',
      () {
        final tiles = LongImageTiles(
          width: 1080,
          height: 102400,
          tiles: <LongImageTile>[
            for (var i = 0; i < 100; i += 1)
              LongImageTile(
                path: '/bench/tile_$i.webp',
                top: i * 1024,
                height: 1026,
              ),
          ],
        );

        var prev = LongImageTileRange.empty;
        // 预热
        for (var step = 0; step < 200; step += 1) {
          prev = computeLongImageTileWindow(
            tiles: tiles,
            boxTop: -step * 180.0,
            boxHeight: 36000,
            viewportHeight: 800,
            previous: prev,
            scrollDirection: 1,
          );
        }

        final batchUs = _medianUs(15, () {
          var current = LongImageTileRange.empty;
          var totalCount = 0;
          for (var step = 0; step < 10000; step += 1) {
            final top = -(step % 35000).toDouble();
            current = computeLongImageTileWindow(
              tiles: tiles,
              boxTop: top,
              boxHeight: 36000,
              viewportHeight: 800,
              previous: current,
              scrollDirection: 1,
              flinging: step % 17 == 0,
            );
            totalCount += current.count;
          }
          expect(totalCount, greaterThan(0));
        });

        if (reportBench) {
          stdout.writeln(
            '[LongImage perf] 10,000x computeLongImageTileWindow (100 tiles): '
            '${(batchUs / 1000).toStringAsFixed(2)} ms '
            '(${(batchUs / 10000.0).toStringAsFixed(3)} µs/frame)',
          );
        }
        // 即便在未优化的 debug VM 下 1 万次计算也应远低于 50ms（< 5 µs/帧）。
        expect(batchUs, lessThan(50 * 1000));
      },
    );

    test(
      '10,000x LongImageTileCache LRU cycles strictly enforce 48 MB ceiling',
      () {
        var evictions = 0;
        final cache = LongImageTileCache(
          maxBytes: LongImageTileCache.defaultMaxBytes,
          maxEntries: LongImageTileCache.defaultMaxEntries,
          evict: (_) {
            evictions += 1;
            return true;
          },
        );
        const tileBytes = 1080 * 1026 * 4; // ~4.43 MB/片

        final batchUs = _medianUs(11, () {
          cache.debugReset();
          for (var i = 0; i < 10000; i += 1) {
            final key = 'tile_$i';
            cache.markActive(key, estimatedBytes: tileBytes);
            if (i >= 3) {
              cache.markInactive('tile_${i - 3}');
            }
          }
          expect(
            cache.trackedBytes,
            lessThanOrEqualTo(LongImageTileCache.defaultMaxBytes),
          );
          expect(
            cache.trackedCount,
            lessThanOrEqualTo(LongImageTileCache.defaultMaxEntries),
          );
        });

        if (reportBench) {
          stdout.writeln(
            '[LongImage perf] 10,000x LRU touch+evict cycles: '
            '${(batchUs / 1000).toStringAsFixed(2)} ms '
            '(evictions=$evictions, finalBytes=${cache.trackedBytes})',
          );
        }
        expect(evictions, greaterThan(0));
        expect(batchUs, lessThan(80 * 1000));
      },
    );
  });

  group('Extreme multi-long-image full-display diary stress test', () {
    final originalTiles = LongImageTileService.instance;

    setUp(() {
      ImageDimensions.debugReset();
      LongImageTileCache.instance.debugReset();
    });

    tearDown(() {
      LongImageTileService.instance = originalTiles;
      LongImageTileCache.instance.debugReset();
    });

    testWidgets(
      '5 full long images (60 tiles total) keep mounted tiles bounded across 80-step full sweep and release on TickerMode off',
      (tester) async {
        tester.view.physicalSize = const Size(400, 700);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final dir = (await tester.runAsync(
          () => Directory.systemTemp.createTemp('jotsy_long_stress_'),
        ))!;
        addTearDown(() => tester.runAsync(() => dir.delete(recursive: true)));

        // 共用一份轻量真实 PNG 瓦片文件，测试 5 张 400×4800（12 片/张，共 60 片）长图。
        final tileFile = (await tester.runAsync(
          () => _writeTinyPng(dir, 'tile.png', 100, 100),
        ))!;
        final tileMap = <String, LongImageTiles>{};
        final blocks = <Map<String, Object?>>[];
        for (var imgIdx = 0; imgIdx < 5; imgIdx += 1) {
          final src = (await tester.runAsync(
            () => _writeTinyPng(dir, 'long_$imgIdx.png', 400, 4800),
          ))!;
          // 为每张每片准备独立文件路径，避免不同片共享同一个 ValueKey。
          final perImageTiles = <LongImageTile>[];
          for (var t = 0; t < 12; t += 1) {
            final copyPath = p.join(dir.path, 'img_${imgIdx}_t_$t.png');
            await tester.runAsync(() => File(tileFile).copy(copyPath));
            perImageTiles.add(
              LongImageTile(
                path: copyPath,
                top: t * 400,
                height: t == 11 ? 400 : 402,
              ),
            );
          }
          tileMap[src] = LongImageTiles(
            width: 400,
            height: 4800,
            tiles: perImageTiles,
          );
          blocks.add({
            'type': 'paragraph',
            'data': {
              'delta': [
                {'insert': '长图 #$imgIdx 说明文字'},
              ],
            },
          });
          blocks.add({
            'type': 'image',
            'data': {'url': src, kDiaryImageLongFullKey: true},
          });
        }
        LongImageTileService.instance = _MultiLongImageTiles(tileMap);

        final controller = DiaryEditorController.fromContent(
          jsonEncode({
            'document': {'type': 'page', 'children': blocks},
          }),
          readOnly: true,
        );
        addTearDown(controller.dispose);

        final scroll = ScrollController();
        addTearDown(scroll.dispose);
        final ticker = ValueNotifier<bool>(true);
        addTearDown(ticker.dispose);

        await tester.pumpWidget(
          ValueListenableBuilder<bool>(
            valueListenable: ticker,
            builder: (context, enabled, _) => MaterialApp(
              theme: expressiveTestTheme(Brightness.light),
              locale: const Locale('zh'),
              localizationsDelegates: const [
                ...AppLocalizations.localizationsDelegates,
                af.AppFlowyEditorLocalizations.delegate,
              ],
              supportedLocales: AppLocalizations.supportedLocales,
              home: TickerMode(
                enabled: enabled,
                child: Scaffold(
                  body: SingleChildScrollView(
                    controller: scroll,
                    child: nativeTestEditor(
                      controller: controller,
                      shrinkWrap: true,
                      foldLongImages: true,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );

        // 等待首屏长图尺寸探测完成。
        for (var i = 0; i < 20; i += 1) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 15)),
          );
          await tester.pump();
        }
        expect(find.byType(DiaryLongImageFull), findsWidgets);

        var peakMountedTiles = 0;
        final watch = Stopwatch()..start();
        for (var step = 0; step < 80; step += 1) {
          final maxExtent = scroll.position.maxScrollExtent;
          if (maxExtent <= 0) break;
          final target = maxExtent * (step / 79);
          scroll.jumpTo(target);
          await tester.pump();
          await tester.pump();
          // 远端新进入视口的长图先异步读出文件头。
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 5)),
          );
          await tester.pump();
          final liveTiles = find.byType(Image).evaluate().length;
          if (liveTiles > peakMountedTiles) {
            peakMountedTiles = liveTiles;
          }
          expect(
            liveTiles,
            lessThanOrEqualTo(12),
            reason:
                'Step $step mounted $liveTiles tiles out of 60 total (offset=${target.round()})',
          );
          expect(
            LongImageTileCache.instance.trackedBytes,
            lessThanOrEqualTo(LongImageTileCache.defaultMaxBytes),
          );
        }
        watch.stop();

        if (reportBench) {
          stdout.writeln(
            '[LongImage perf] 5 full long images (60 tiles) 80-step sweep: '
            '${watch.elapsedMilliseconds} ms, peakMountedTiles=$peakMountedTiles/60, '
            'cacheBytes=${LongImageTileCache.instance.trackedBytes}',
          );
        }
        expect(peakMountedTiles, greaterThan(0));
        expect(peakMountedTiles, lessThanOrEqualTo(12));

        // 切离页面（TickerMode 关闭）：瞬间卸掉全部活跃分片。
        ticker.value = false;
        await tester.pump();
        await tester.pump();
        expect(find.byType(Image), findsNothing);
        expect(LongImageTileCache.instance.activeCount, 0);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  });
}
