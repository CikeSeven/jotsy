import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:node_diary/ui/diaries/widgets/diary_media_viewport_gate.dart';
import 'package:node_diary/ui/widgets/expressive_image_frame.dart';
import 'package:node_diary/ui/widgets/long_image/long_image_capture_scope.dart';
import 'package:node_diary/ui/widgets/long_image/long_image_source_builder.dart';
import 'package:node_diary/ui/widgets/long_image/offscreen_long_image_capture.dart';
import 'package:node_diary/ui/widgets/long_image/tiled_boundary_capture.dart';

/// 推进异步光栅化与 Flutter 帧循环，直到 [capture] 完成。
Future<Uint8List> _drive(WidgetTester tester, Future<Uint8List> capture) async {
  var done = false;
  capture.whenComplete(() => done = true).ignore();
  for (var i = 0; i < 600 && !done; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 2)),
    );
    await tester.pump(const Duration(milliseconds: 16));
  }
  expect(done, isTrue, reason: 'capture did not finish');
  return capture;
}

/// 生成指定纯色的 PNG 字节，供异步 [ImageProvider] 解码测试。
Uint8List _solidPng(int width, int height, int r, int g, int b) {
  final image = img.Image(width: width, height: height);
  img.fill(image, color: img.ColorRgb8(r, g, b));
  return Uint8List.fromList(img.encodePng(image));
}

/// 模拟需要异步耗时解码的本地图片，验证分带捕获会精确等待首帧落定。
class _DelayedMemoryImage extends ImageProvider<_DelayedMemoryImage> {
  const _DelayedMemoryImage(this.id, this.bytes);

  final String id;
  final Uint8List bytes;

  @override
  Future<_DelayedMemoryImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture<_DelayedMemoryImage>(this);

  @override
  ImageStreamCompleter loadImage(
    _DelayedMemoryImage key,
    ImageDecoderCallback decode,
  ) {
    return OneFrameImageStreamCompleter(_decodeAsync(decode));
  }

  Future<ImageInfo> _decodeAsync(ImageDecoderCallback decode) async {
    await Future<void>.delayed(const Duration(milliseconds: 25));
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    // Flutter 的 ImageDecoderCallback 接管并负责释放 ImmutableBuffer。
    final codec = await decode(buffer);
    try {
      final frame = await codec.getNextFrame();
      return ImageInfo(image: frame.image);
    } finally {
      codec.dispose();
    }
  }

  @override
  bool operator ==(Object other) =>
      other is _DelayedMemoryImage && other.id == id;

  @override
  int get hashCode => id.hashCode;
}

/// 总是解码失败的 [ImageProvider]，验证坏图不会拖死或破坏捕获流程。
class _FailingImage extends ImageProvider<_FailingImage> {
  const _FailingImage(this.id);

  final String id;

  @override
  Future<_FailingImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture<_FailingImage>(this);

  @override
  ImageStreamCompleter loadImage(
    _FailingImage key,
    ImageDecoderCallback decode,
  ) {
    return OneFrameImageStreamCompleter(
      Future<ImageInfo>.delayed(
        const Duration(milliseconds: 10),
        () => throw StateError('broken image $id'),
      ),
    );
  }

  @override
  bool operator ==(Object other) => other is _FailingImage && other.id == id;

  @override
  int get hashCode => id.hashCode;
}

/// 绘制密集横线与圆角块，验证文字、水平线与圆角均无拼接错位。
class _SeamStressPainter extends CustomPainter {
  const _SeamStressPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final rule = Paint()
      ..color = const Color(0xFFD84315)
      ..strokeWidth = 1.0;
    for (double y = 7; y < size.height; y += 13) {
      canvas.drawLine(Offset(12, y), Offset(size.width - 12, y), rule);
    }

    final fill = Paint()..color = const Color(0xFF00695C);
    for (double y = 20; y < size.height - 40; y += 95) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(24, y, size.width - 48, 36),
          const Radius.circular(10),
        ),
        fill,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _SeamStressPainter oldDelegate) => false;
}

void main() {
  test('normalizeLongImagePixelRatio quantizes to binary-exact 0.25 steps', () {
    expect(normalizeLongImagePixelRatio(0.5), 1.0);
    expect(normalizeLongImagePixelRatio(1.0), 1.0);
    expect(normalizeLongImagePixelRatio(1.25), 1.25);
    expect(normalizeLongImagePixelRatio(1.5), 1.5);
    expect(normalizeLongImagePixelRatio(2.0), 2.0);
    expect(normalizeLongImagePixelRatio(2.625), 2.25);
    expect(normalizeLongImagePixelRatio(3.0), 2.25);
  });

  testWidgets(
    'rasterizeBoundaryInBands matches single-pass toImage pixel-for-pixel at '
    'fractional DPR 2.2 with odd band cuts across text and diagonals',
    (WidgetTester tester) async {
      const bg = Color(0xFFFBF7EE);
      final key = GlobalKey();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: Center(
                child: SizedBox(
                  width: 311,
                  child: TiledCaptureBoundary(
                    key: key,
                    child: ColoredBox(
                      color: bg,
                      child: Stack(
                        children: <Widget>[
                          const Positioned.fill(
                            child: CustomPaint(painter: _SeamStressPainter()),
                          ),
                          Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                for (var i = 0; i < 28; i++) ...<Widget>[
                                  Padding(
                                    padding: const EdgeInsets.only(bottom: 6),
                                    child: Text(
                                      'Line $i — The quick brown fox jumps over '
                                      'the lazy dog 0123456789',
                                      style: const TextStyle(
                                        fontSize: 15,
                                        height: 1.45,
                                        color: Color(0xFF1C1B1F),
                                      ),
                                    ),
                                  ),
                                  if (i % 7 == 3)
                                    Container(
                                      height: 44,
                                      margin: const EdgeInsets.only(bottom: 10),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFFFFFFF),
                                        borderRadius: BorderRadius.circular(14),
                                        boxShadow: const <BoxShadow>[
                                          BoxShadow(
                                            color: Color(0x33000000),
                                            blurRadius: 10,
                                            offset: Offset(0, 3),
                                          ),
                                        ],
                                      ),
                                    ),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final boundary =
          key.currentContext!.findRenderObject()! as RenderTiledCaptureBoundary;
      const ratio = 2.2;
      // 137 是奇数像素带高，故意切穿多行文字、斜线与圆角块正中。
      final pngBytes = await _drive(
        tester,
        rasterizeBoundaryInBands(
          boundary,
          pixelRatio: ratio,
          background: bg,
          bandPixelHeight: 137,
        ),
      );
      final stitched = img.decodePng(pngBytes)!;

      // 同一棵渲染树做一次性整张光栅化作为像素真值基准。
      final refImage = (await tester.runAsync(
        () => boundary.toImage(pixelRatio: ratio),
      ))!;
      final refRgba = (await tester.runAsync(
        () => refImage.toByteData(format: ui.ImageByteFormat.rawRgba),
      ))!;
      addTearDown(refImage.dispose);

      expect(stitched.width, refImage.width);
      expect(stitched.height, refImage.height);
      final refBytes = refRgba.buffer.asUint8List(
        refRgba.offsetInBytes,
        refRgba.lengthInBytes,
      );
      final bgR = (bg.r * 255).round();
      final bgG = (bg.g * 255).round();
      final bgB = (bg.b * 255).round();

      var maxChannelDiff = 0;
      var seamMismatches = 0;
      const bandHeight = 137;
      for (var y = 0; y < stitched.height; y++) {
        final onSeam =
            y > 0 && (y % bandHeight == 0 || (y + 1) % bandHeight == 0);
        for (var x = 0; x < stitched.width; x++) {
          final p = (y * refImage.width + x) * 4;
          final a = refBytes[p + 3];
          final expR = a == 255
              ? refBytes[p]
              : (refBytes[p] + ((bgR * (255 - a) + 127) ~/ 255)).clamp(0, 255);
          final expG = a == 255
              ? refBytes[p + 1]
              : (refBytes[p + 1] + ((bgG * (255 - a) + 127) ~/ 255)).clamp(
                  0,
                  255,
                );
          final expB = a == 255
              ? refBytes[p + 2]
              : (refBytes[p + 2] + ((bgB * (255 - a) + 127) ~/ 255)).clamp(
                  0,
                  255,
                );
          final px = stitched.getPixel(x, y);
          final dr = (px.r.toInt() - expR).abs();
          final dg = (px.g.toInt() - expG).abs();
          final db = (px.b.toInt() - expB).abs();
          final diff = dr > dg ? (dr > db ? dr : db) : (dg > db ? dg : db);
          if (diff > maxChannelDiff) {
            maxChannelDiff = diff;
          }
          if (onSeam && diff > 0) {
            seamMismatches++;
          }
        }
      }
      // 每一条跨带接缝行均与单次整图渲染 0 误差，全图（含高斯模糊阴影）最多
      // 1/255 的浮点舍入。
      expect(seamMismatches, 0, reason: 'zero pixel diff on every band seam');
      expect(maxChannelDiff, lessThanOrEqualTo(1));
    },
  );

  testWidgets(
    'captureOffscreenLongImage captures tall multi-band content without '
    'scrolling or altering host page',
    (WidgetTester tester) async {
      final hostScroll = ScrollController();
      addTearDown(hostScroll.dispose);
      late BuildContext hostContext;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (BuildContext context) {
                hostContext = context;
                return SizedBox(
                  height: 300,
                  child: ListView.builder(
                    controller: hostScroll,
                    itemCount: 20,
                    itemExtent: 100,
                    itemBuilder: (_, int i) => Text('Host item $i'),
                  ),
                );
              },
            ),
          ),
        ),
      );
      hostScroll.jumpTo(240);
      await tester.pumpAndSettle();

      final bytes = await _drive(
        tester,
        captureOffscreenLongImage(
          context: hostContext,
          logicalWidth: 200,
          pixelRatio: 2,
          background: const Color(0xFFFFFFFF),
          bandPixelHeight: 350,
          builder: (_) => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              for (var i = 0; i < 10; i++)
                SizedBox(
                  height: 100,
                  child: ColoredBox(
                    color: i.isEven
                        ? const Color(0xFF2E7D32)
                        : const Color(0xFF1565C0),
                  ),
                ),
            ],
          ),
        ),
      );

      final decoded = img.decodePng(bytes)!;
      expect((decoded.width, decoded.height), (400, 2000));
      for (var item = 0; item < 10; item++) {
        final px = decoded.getPixel(200, item * 200 + 100);
        expect(
          item.isEven
              ? px.g.toInt() > px.b.toInt()
              : px.b.toInt() > px.g.toInt(),
          isTrue,
          reason: 'band color mismatch at item $item',
        );
      }
      // 宿主页面滚动位置与状态毫发未损。
      expect(hostScroll.offset, 240);
    },
  );

  testWidgets(
    'lowers pixelRatio smoothly under maxOutputHeight without truncating bottom',
    (WidgetTester tester) async {
      late BuildContext hostContext;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (BuildContext context) {
                hostContext = context;
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );

      final bytes = await _drive(
        tester,
        captureOffscreenLongImage(
          context: hostContext,
          logicalWidth: 200,
          pixelRatio: 3,
          background: const Color(0xFFFFFFFF),
          maxOutputHeight: 1500,
          bandPixelHeight: 400,
          builder: (_) => const Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              SizedBox(
                height: 800,
                child: ColoredBox(color: Color(0xFF1E88E5)),
              ),
              SizedBox(
                height: 200,
                child: ColoredBox(color: Color(0xFFE53935)),
              ),
            ],
          ),
        ),
      );

      final decoded = img.decodePng(bytes)!;
      // 逻辑尺寸 200 × 1000，上限 1500px → pixelRatio 降为 1.5 → 300 × 1500。
      expect((decoded.width, decoded.height), (300, 1500));
      // 底部红色块完整保留，绝不截断。
      final bottomPx = decoded.getPixel(150, 1450);
      expect(bottomPx.r.toInt(), greaterThan(200));
      expect(bottomPx.b.toInt(), lessThan(80));
    },
  );

  testWidgets(
    'band-gated media decodes per band, releases earlier bands, and survives '
    'broken images without blank placeholders',
    (WidgetTester tester) async {
      final redBytes = _solidPng(120, 120, 220, 30, 30);
      final blueBytes = _solidPng(120, 120, 25, 90, 230);
      final topEvents = <bool>[];
      final bottomEvents = <bool>[];
      final activeGates = <String>{};
      var maxConcurrentActive = 0;

      void record(String id, List<bool> log, bool active) {
        log.add(active);
        if (active) {
          activeGates.add(id);
        } else {
          activeGates.remove(id);
        }
        if (activeGates.length > maxConcurrentActive) {
          maxConcurrentActive = activeGates.length;
        }
      }

      late BuildContext hostContext;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (BuildContext context) {
                hostContext = context;
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );

      final bytes = await _drive(
        tester,
        captureOffscreenLongImage(
          context: hostContext,
          logicalWidth: 200,
          pixelRatio: 1,
          background: const Color(0xFFFFFFFF),
          bandPixelHeight: 300,
          builder: (_) => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              // 顶部带内：延迟解码的红色图片。
              SizedBox(
                height: 120,
                child: DiaryMediaViewportGate(
                  onActiveChanged: (bool active) =>
                      record('top', topEvents, active),
                  builder: (_, bool active) => active
                      ? Image(
                          image: _DelayedMemoryImage('red', redBytes),
                          width: 200,
                          height: 120,
                          fit: BoxFit.fill,
                          frameBuilder: expressiveImageFrameBuilder,
                        )
                      : const ColoredBox(color: Color(0xFF9E9E9E)),
                ),
              ),
              // 中间带：一张解码必然失败的坏图，给出绿色错误兜底。
              SizedBox(
                height: 500,
                child: Center(
                  child: SizedBox(
                    width: 120,
                    height: 80,
                    child: Image(
                      image: const _FailingImage('missing'),
                      width: 120,
                      height: 80,
                      errorBuilder: (_, _, _) =>
                          const ColoredBox(color: Color(0xFF2E7D32)),
                    ),
                  ),
                ),
              ),
              // 底部带内：延迟解码的蓝色图片，与顶部带相距 620dp（不会同时激活）。
              SizedBox(
                height: 120,
                child: DiaryMediaViewportGate(
                  onActiveChanged: (bool active) =>
                      record('bottom', bottomEvents, active),
                  builder: (_, bool active) => active
                      ? Image(
                          image: _DelayedMemoryImage('blue', blueBytes),
                          width: 200,
                          height: 120,
                          fit: BoxFit.fill,
                          frameBuilder: expressiveImageFrameBuilder,
                        )
                      : const ColoredBox(color: Color(0xFF9E9E9E)),
                ),
              ),
            ],
          ),
        ),
      );

      final decoded = img.decodePng(bytes)!;
      expect((decoded.width, decoded.height), (200, 740));

      // 顶部红图已等待解码完成并画成红色（非占位灰）。
      final topPx = decoded.getPixel(100, 60);
      expect(topPx.r.toInt(), greaterThan(200));
      expect(topPx.g.toInt(), lessThan(60));
      expect(topPx.b.toInt(), lessThan(60));

      // 中间坏图正常渲染出绿色 errorBuilder 兜底，不卡死也不空白。
      final errPx = decoded.getPixel(100, 120 + 250);
      expect(errPx.g.toInt(), greaterThan(100));
      expect(errPx.r.toInt(), lessThan(70));

      // 底部蓝图已等待解码完成并画成蓝色（非占位灰）。
      final botPx = decoded.getPixel(100, 620 + 60);
      expect(botPx.b.toInt(), greaterThan(200));
      expect(botPx.r.toInt(), lessThan(60));

      // 分带门控真正生效：相距较远的顶部与底部图片不同时处于激活态。
      expect(topEvents, containsAllInOrder(<bool>[true, false]));
      expect(bottomEvents, contains(true));
      expect(maxConcurrentActive, 1);
    },
  );

  testWidgets(
    'band settle waits for post-frame setState rebuilds (e.g. LongImageScrollRange) '
    'and two-stage SvgPicture decoding on band 0',
    (WidgetTester tester) async {
      final redBytes = _solidPng(120, 120, 230, 35, 45);
      const greenSvg =
          '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 40 40">'
          '<rect width="40" height="40" fill="#1E9E45"/></svg>';
      late BuildContext hostContext;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (BuildContext context) {
                hostContext = context;
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );

      final bytes = await _drive(
        tester,
        captureOffscreenLongImage(
          context: hostContext,
          logicalWidth: 200,
          pixelRatio: 1,
          background: const Color(0xFFFFFFFF),
          bandPixelHeight: 200,
          builder: (_) => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              // 模拟 LongImageScrollRange：被带 0 首次激活时，先画空占位，并在
              // addPostFrameCallback 中 setState 才挂载真正的 Image。
              SizedBox(
                height: 160,
                child: DiaryMediaViewportGate(
                  builder: (_, bool active) => active
                      ? _PostFrameMountedImage(
                          provider: _DelayedMemoryImage('band0-red', redBytes),
                        )
                      : const ColoredBox(color: Color(0xFF9E9E9E)),
                ),
              ),
              // 底部放置未预加载的 SvgPicture，验证 loadBytes + decodeVectorGraphics
              // 两阶段解码完成再落帧。
              SizedBox(
                height: 120,
                child: Center(
                  child: SvgPicture.string(greenSvg, width: 80, height: 80),
                ),
              ),
            ],
          ),
        ),
      );

      final decoded = img.decodePng(bytes)!;
      expect((decoded.width, decoded.height), (200, 280));
      // 第 0 带必须是后挂载并解码完成的红色图像，而非灰色占位。
      final topPx = decoded.getPixel(100, 80);
      expect(topPx.r.toInt(), greaterThan(200));
      expect(topPx.g.toInt(), lessThan(60));
      expect(topPx.b.toInt(), lessThan(60));

      // 底部 SVG 必须已完成矢量解码并绘制为绿色。
      final svgPx = decoded.getPixel(100, 220);
      expect(svgPx.g.toInt(), greaterThan(130));
      expect(svgPx.r.toInt(), lessThan(60));
    },
  );

  testWidgets(
    'waitForPendingTasks drops timed-out futures so hung tasks never stall '
    'subsequent rounds or bands',
    (WidgetTester tester) async {
      final controller = LongImageCaptureController();
      addTearDown(controller.dispose);
      final hung = Completer<void>();
      controller.track(hung.future);

      // 首次超时返回 false 并立刻把挂起任务移出 _pending。
      final firstWaited = await tester.runAsync(
        () => controller.waitForPendingTasks(
          timeout: const Duration(milliseconds: 30),
        ),
      );
      expect(firstWaited, isFalse);

      // 再次调用应瞬时返回，绝不再等 5 秒超时。
      final sw = Stopwatch()..start();
      final secondWaited = await tester.runAsync(
        () =>
            controller.waitForPendingTasks(timeout: const Duration(seconds: 5)),
      );
      sw.stop();
      expect(secondWaited, isFalse);
      expect(sw.elapsedMilliseconds, lessThan(200));

      // 端到端离屏捕获中即使有挂起任务，也只等待一次超时即迅速收敛完成。
      late BuildContext hostContext;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (BuildContext context) {
                hostContext = context;
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );

      final captureSw = Stopwatch()..start();
      final bytes = await _drive(
        tester,
        captureOffscreenLongImage(
          context: hostContext,
          logicalWidth: 160,
          pixelRatio: 1,
          background: const Color(0xFFFFFFFF),
          bandPixelHeight: 100,
          mediaTimeout: const Duration(milliseconds: 40),
          builder: (_) => const _HungTrackedWidget(),
        ),
      );
      captureSw.stop();
      final decoded = img.decodePng(bytes)!;
      expect((decoded.width, decoded.height), (160, 300));
      expect(captureSw.elapsedMilliseconds, lessThan(1500));
    },
  );

  testWidgets(
    'same-key SvgPicture remounted in a later band after eviction still settles '
    'its own VectorGraphic before rasterization',
    (WidgetTester tester) async {
      const greenSvg =
          '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 40 40">'
          '<rect width="40" height="40" fill="#1E9E45"/></svg>';
      final sharedLoader = _DelayedSvgStringLoader(greenSvg);
      late BuildContext hostContext;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (BuildContext context) {
                hostContext = context;
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );

      final bytes = await _drive(
        tester,
        captureOffscreenLongImage(
          context: hostContext,
          logicalWidth: 160,
          pixelRatio: 1,
          background: const Color(0xFFFFFFFF),
          bandPixelHeight: 200,
          builder: (_) => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              // 带 0 挂载同款 SVG；进入中间带后门控卸载，触发 _livePictureCache 回收。
              SizedBox(
                height: 120,
                child: DiaryMediaViewportGate(
                  builder: (_, bool active) => active
                      ? Center(
                          child: SvgPicture(
                            sharedLoader,
                            width: 80,
                            height: 80,
                          ),
                        )
                      : const ColoredBox(color: Color(0xFF9E9E9E)),
                ),
              ),
              const SizedBox(height: 500),
              // 尾部带重新挂载同 cacheKey 的第二个 SvgPicture 实例。
              SizedBox(
                height: 120,
                child: DiaryMediaViewportGate(
                  builder: (_, bool active) => active
                      ? Center(
                          child: SvgPicture(
                            sharedLoader,
                            width: 80,
                            height: 80,
                          ),
                        )
                      : const ColoredBox(color: Color(0xFF9E9E9E)),
                ),
              ),
            ],
          ),
        ),
      );

      final decoded = img.decodePng(bytes)!;
      expect((decoded.width, decoded.height), (160, 740));
      final topPx = decoded.getPixel(80, 60);
      expect(topPx.g.toInt(), greaterThan(130));
      expect(topPx.r.toInt(), lessThan(60));
      final bottomPx = decoded.getPixel(80, 680);
      expect(
        bottomPx.g.toInt(),
        greaterThan(130),
        reason: 'remounted same-key SVG in later band must decode and paint',
      );
      expect(bottomPx.r.toInt(), lessThan(60));
    },
  );

  testWidgets(
    'extreme downscale below 0.5 keeps MediaQuery DPR consistent with output '
    'layout and does not clamp back up to 0.5',
    (WidgetTester tester) async {
      final observedDprs = <double>[];
      late BuildContext hostContext;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (BuildContext context) {
                hostContext = context;
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );

      final bytes = await _drive(
        tester,
        captureOffscreenLongImage(
          context: hostContext,
          logicalWidth: 200,
          pixelRatio: 2,
          background: const Color(0xFFFFFFFF),
          // 逻辑高 800、上限 300px → 降采样比例 = 0.375 (< 0.5)。
          maxOutputHeight: 300,
          bandPixelHeight: 120,
          builder: (BuildContext context) {
            observedDprs.add(MediaQuery.devicePixelRatioOf(context));
            return const Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                SizedBox(
                  height: 600,
                  child: ColoredBox(color: Color(0xFF1565C0)),
                ),
                SizedBox(
                  height: 200,
                  child: ColoredBox(color: Color(0xFFE53935)),
                ),
              ],
            );
          },
        ),
      );

      final decoded = img.decodePng(bytes)!;
      expect((decoded.width, decoded.height), (75, 300));
      expect(observedDprs.last, closeTo(0.375, 1e-4));
      final bottomPx = decoded.getPixel(37, 280);
      expect(bottomPx.r.toInt(), greaterThan(200));
      expect(bottomPx.b.toInt(), lessThan(80));
    },
  );

  testWidgets(
    'rasterizeBoundaryInBands aborts encoder cleanly if onBeforeBand throws',
    (WidgetTester tester) async {
      final key = GlobalKey();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: TiledCaptureBoundary(
                key: key,
                child: const SizedBox(
                  width: 100,
                  height: 300,
                  child: ColoredBox(color: Color(0xFF1E88E5)),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      final boundary =
          key.currentContext!.findRenderObject()! as RenderTiledCaptureBoundary;
      var call = 0;
      await tester.runAsync(
        () => expectLater(
          () => rasterizeBoundaryInBands(
            boundary,
            pixelRatio: 1,
            background: const Color(0xFFFFFFFF),
            bandPixelHeight: 100,
            onBeforeBand: (_) async {
              call++;
              if (call == 2) {
                throw StateError('mid-band failure');
              }
            },
          ),
          throwsStateError,
        ),
      );
      expect(call, 2);
    },
  );

  test(
    'resolveLongImageOutputLayout rejects non-finite or non-positive DPR',
    () {
      for (final bad in <double>[
        double.nan,
        double.infinity,
        double.negativeInfinity,
        0,
        -1.5,
      ]) {
        expect(
          () => resolveLongImageOutputLayout(
            const Size(300, 600),
            requestedPixelRatio: bad,
          ),
          throwsArgumentError,
        );
      }
    },
  );

  testWidgets(
    'captureOffscreenLongImage aborts promptly with LongImageCaptureCancelledException '
    'when host unmounts mid-capture and cleans up root overlay entry',
    (WidgetTester tester) async {
      late BuildContext hostContext;
      final showHost = ValueNotifier<bool>(true);
      addTearDown(showHost.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ValueListenableBuilder<bool>(
              valueListenable: showHost,
              builder: (_, bool visible, _) {
                if (!visible) {
                  return const SizedBox.shrink();
                }
                return Builder(
                  builder: (BuildContext context) {
                    hostContext = context;
                    return const SizedBox.shrink();
                  },
                );
              },
            ),
          ),
        ),
      );

      final redBytes = _solidPng(120, 120, 220, 30, 30);
      Object? caught;
      final future =
          captureOffscreenLongImage(
            context: hostContext,
            logicalWidth: 200,
            pixelRatio: 1,
            background: const Color(0xFFFFFFFF),
            bandPixelHeight: 100,
            builder: (_) => Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                for (var i = 0; i < 6; i++)
                  SizedBox(
                    height: 100,
                    child: DiaryMediaViewportGate(
                      builder: (_, bool active) => active
                          ? Image(
                              image: _DelayedMemoryImage('cancel-$i', redBytes),
                              width: 200,
                              height: 100,
                              fit: BoxFit.fill,
                            )
                          : const ColoredBox(color: Color(0xFF9E9E9E)),
                    ),
                  ),
              ],
            ),
          ).catchError((Object e) {
            caught = e;
            return Uint8List(0);
          });

      // 先推进 2 帧让离屏子树挂载并开始预布局，然后卸载宿主页面。
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump(const Duration(milliseconds: 16));
      showHost.value = false;
      await tester.pump();
      await _drive(tester, future);

      expect(caught, isA<LongImageCaptureCancelledException>());
      // OverlayEntry 已从根 Overlay 移除，不再残留离屏 TiledCaptureBoundary。
      expect(find.byType(TiledCaptureBoundary), findsNothing);
    },
  );

  testWidgets(
    'slow uncached SvgPicture exceeding 12 frames still settles within mediaTimeout',
    (WidgetTester tester) async {
      const blueSvg =
          '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 40 40">'
          '<rect width="40" height="40" fill="#1E60D5"/></svg>';
      // 模拟无缓存慢速 SVG loader：VectorGraphic 自己的第一次 loadBytes 延迟
      // 240ms（16ms/帧下约 15 帧，超过 12 帧结构上限），而 settler 的第二次探测
      // 立即返回，验证 _settleBand 按 mediaTimeout 继续推进帧而非在 12 帧放弃。
      final counter = _MutableCounter();
      final loader = _UncachedSlowFirstCallSvgLoader(
        blueSvg,
        counter,
        const Duration(milliseconds: 240),
      );
      late BuildContext hostContext;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (BuildContext context) {
                hostContext = context;
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );

      final bytes = await _drive(
        tester,
        captureOffscreenLongImage(
          context: hostContext,
          logicalWidth: 160,
          pixelRatio: 1,
          background: const Color(0xFFFFFFFF),
          bandPixelHeight: 200,
          mediaTimeout: const Duration(seconds: 3),
          builder: (_) => SizedBox(
            height: 160,
            child: Center(child: SvgPicture(loader, width: 80, height: 80)),
          ),
        ),
      );
      final decoded = img.decodePng(bytes)!;
      final px = decoded.getPixel(80, 80);
      expect(
        px.b.toInt(),
        greaterThan(180),
        reason: 'slow SVG must settle beyond 12 frames within mediaTimeout',
      );
      expect(px.r.toInt(), lessThan(60));
    },
  );

  testWidgets(
    'LongImageSourceBuilder tracks async dimension resolution on LongImageCaptureController',
    (WidgetTester tester) async {
      final controller = LongImageCaptureController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: LongImageCaptureScope(
              controller: controller,
              child: LongImageSourceBuilder(
                source: '/nonexistent/long_image_source_track_test.png',
                builder: (_, LongImageSnapshot snapshot) =>
                    Text(snapshot.sizeResolved ? 'resolved' : 'pending'),
              ),
            ),
          ),
        ),
      );
      final waited = await tester.runAsync(
        () =>
            controller.waitForPendingTasks(timeout: const Duration(seconds: 5)),
      );
      expect(waited, isTrue);
      await tester.pump();
      expect(find.text('resolved'), findsOneWidget);
    },
  );
}

class _HungTrackedWidget extends StatefulWidget {
  const _HungTrackedWidget();

  @override
  State<_HungTrackedWidget> createState() => _HungTrackedWidgetState();
}

class _HungTrackedWidgetState extends State<_HungTrackedWidget> {
  final Completer<void> _never = Completer<void>();

  @override
  void initState() {
    super.initState();
    LongImageCaptureScope.readOf(context)?.track(_never.future);
  }

  @override
  Widget build(BuildContext context) {
    return const SizedBox(
      height: 300,
      child: ColoredBox(color: Color(0xFF43A047)),
    );
  }
}

/// 异步延迟编译 SVG 的自定义 loader：模拟冷启动首次通过平台通道加载 SVG 资产。
class _DelayedSvgStringLoader extends SvgStringLoader {
  const _DelayedSvgStringLoader(super.svg);

  @override
  Future<ByteData> loadBytes(BuildContext? context) async {
    await Future<void>.delayed(const Duration(milliseconds: 15));
    return super.loadBytes(context);
  }
}

class _MutableCounter {
  int value = 0;
}

/// 模拟无共享缓存的慢速 BytesLoader：第一次调用（VectorGraphic 自己发起）耗时
/// 超过 12 帧，第二次调用（settler 探测）立即返回，验证 _settleBand 按
/// mediaTimeout 而不是 12 轮结构上限等待慢速矢量渲染就绪。
class _UncachedSlowFirstCallSvgLoader extends SvgStringLoader {
  const _UncachedSlowFirstCallSvgLoader(super.svg, this._counter, this.delay);

  final _MutableCounter _counter;
  final Duration delay;

  @override
  Future<ByteData> loadBytes(BuildContext? context) async {
    final call = ++_counter.value;
    if (call == 1) {
      await Future<void>.delayed(delay);
    }
    return super.loadBytes(context);
  }
}

/// 复现 LongImageScrollRange 时序：首次挂载时只画空占位，在 addPostFrameCallback
/// 中 setState 后才挂载 Image（检验 _settleBand 的脏节点检测）。
class _PostFrameMountedImage extends StatefulWidget {
  const _PostFrameMountedImage({required this.provider});

  final ImageProvider provider;

  @override
  State<_PostFrameMountedImage> createState() => _PostFrameMountedImageState();
}

class _PostFrameMountedImageState extends State<_PostFrameMountedImage> {
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_ready) {
        setState(() => _ready = true);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_ready) {
      return const ColoredBox(color: Color(0xFF9E9E9E));
    }
    return Image(
      image: widget.provider,
      width: double.infinity,
      height: double.infinity,
      fit: BoxFit.fill,
      frameBuilder: expressiveImageFrameBuilder,
    );
  }
}
