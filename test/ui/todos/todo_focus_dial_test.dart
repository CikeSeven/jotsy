import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/ui/todos/models/todo_focus_settings.dart';
import 'package:node_diary/ui/todos/viewmodels/todo_focus_motion.dart';
import 'package:node_diary/ui/todos/viewmodels/todo_focus_palette.dart';
import 'package:node_diary/ui/todos/widgets/todo_focus_dial.dart';
import 'package:node_diary/ui/todos/widgets/todo_focus_dial_painter.dart';

/// 专注完成态表盘布局与绘制回归测试：
/// - 专注结束缩成 0.58× 徽章时，内部画布保持 dialSize × dialSize 正方形，不发生二次缩放；
/// - 有机形状徽章与中心对勾/闪电在过渡中与静止后均同心对齐；
/// - 减少动画、暗色主题、休息完成闪电徽章、窄容器与非正方形画布等边界路径表现正确。
void main() {
  TodoFocusColors buildColors({
    Brightness brightness = Brightness.light,
    bool isBreak = false,
  }) {
    final scheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFF4F5D75),
      brightness: brightness,
    );
    return TodoFocusColors.resolve(
      scheme: scheme,
      isBreak: isBreak,
      breakTertiary: true,
      paused: false,
      dialStyle: TodoFocusDialStyle.wave,
    );
  }

  TodoFocusDialEngine buildEngine({
    required FocusDialMode mode,
    required double dialSize,
    bool reduceMotion = true,
  }) {
    final engine = TodoFocusDialEngine(
      initialStyle: TodoFocusDialStyle.wave,
      initialShape: mode == FocusDialMode.ended
          ? TodoFocusShape.softBurst
          : TodoFocusShape.cookie12,
      initialFrac: mode == FocusDialMode.ended ? 0 : 0.6,
    );
    engine.step(
      0,
      input: FocusDialInput(
        mode: mode,
        paused: false,
        frac: mode == FocusDialMode.ended ? 0 : 0.6,
        remainSec: mode == FocusDialMode.ended ? 0 : 900,
        elapsedSec: mode == FocusDialMode.ended ? 0 : 600,
        planMin: 25,
        breath: 0,
        waveMul: 1,
        spinMul: 1,
      ),
      motion: FocusMotionSpec.expressive,
      reduceMotion: reduceMotion,
      dialSize: dialSize,
    );
    return engine;
  }

  Rect globalVisualRect(RenderBox box) => MatrixUtils.transformRect(
    box.getTransformTo(null),
    Offset.zero & box.size,
  );

  ({RenderBox dialBox, RenderBox strokeBox}) findDialAndStrokeBoxes(
    WidgetTester tester,
  ) {
    final customPaints = find.descendant(
      of: find.byType(TodoFocusDial),
      matching: find.byType(CustomPaint),
    );
    RenderBox? dialBox;
    RenderBox? strokeBox;
    for (final element in customPaints.evaluate()) {
      final widget = element.widget as CustomPaint;
      final box = element.renderObject! as RenderBox;
      if (widget.painter is TodoFocusDialPainter) {
        dialBox = box;
      } else if (widget.painter != null) {
        strokeBox = box;
      }
    }
    expect(dialBox, isNotNull);
    expect(strokeBox, isNotNull);
    return (dialBox: dialBox!, strokeBox: strokeBox!);
  }

  Rect pixelBounds(
    ByteData rgba, {
    required int width,
    required int height,
    required bool Function(int r, int g, int b, int a) match,
  }) {
    var minX = width;
    var minY = height;
    var maxX = -1;
    var maxY = -1;
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        final offset = (y * width + x) * 4;
        final r = rgba.getUint8(offset);
        final g = rgba.getUint8(offset + 1);
        final b = rgba.getUint8(offset + 2);
        final a = rgba.getUint8(offset + 3);
        if (match(r, g, b, a)) {
          if (x < minX) minX = x;
          if (x > maxX) maxX = x;
          if (y < minY) minY = y;
          if (y > maxY) maxY = y;
        }
      }
    }
    expect(maxX, greaterThanOrEqualTo(minX));
    expect(maxY, greaterThanOrEqualTo(minY));
    return Rect.fromLTRB(
      minX.toDouble(),
      minY.toDouble(),
      (maxX + 1).toDouble(),
      (maxY + 1).toDouble(),
    );
  }

  testWidgets(
    'ended dial keeps square canvas, single 0.58 scale, and centers badge with checkmark',
    (WidgetTester tester) async {
      const dialSize = 300.0;
      const endedScale = 0.58;
      final boundaryKey = GlobalKey();
      final engine = buildEngine(mode: FocusDialMode.run, dialSize: dialSize);
      addTearDown(engine.dispose);
      final colors = buildColors();
      const settings = TodoFocusSettings.defaults;

      Widget buildApp(FocusDialMode mode) {
        return MaterialApp(
          home: Scaffold(
            backgroundColor: Colors.transparent,
            body: Center(
              child: RepaintBoundary(
                key: boundaryKey,
                child: TodoFocusDial(
                  engine: engine,
                  colors: colors,
                  settings: settings,
                  dialSize: dialSize,
                  mode: mode,
                  paused: false,
                  isBreakEnded: false,
                  eyebrowKind: mode == FocusDialMode.ended ? 'ended' : 'focus',
                  eyebrowText: mode == FocusDialMode.ended ? '' : '专注中',
                  digitsText: '25:00',
                  digitsUnit: '',
                  digitsDirection: -1,
                  subtitle: '',
                ),
              ),
            ),
          ),
        );
      }

      await tester.pumpWidget(buildApp(FocusDialMode.run));
      await tester.pump();

      final initialOuter = tester.getSize(find.byType(TodoFocusDial));
      expect(initialOuter, const Size(dialSize, dialSize));

      // 切换到完成态并让引擎落到实色徽章（badge = 1）。
      engine.setShape(TodoFocusShape.softBurst, FocusMotionSpec.expressive);
      engine.step(
        0,
        input: const FocusDialInput(
          mode: FocusDialMode.ended,
          paused: false,
          frac: 0,
          remainSec: 0,
          elapsedSec: 0,
          planMin: 25,
          breath: 0,
          waveMul: 1,
          spinMul: 1,
        ),
        motion: FocusMotionSpec.expressive,
        reduceMotion: true,
        dialSize: dialSize,
      );
      await tester.pumpWidget(buildApp(FocusDialMode.ended));

      // 过渡中（约 150ms）：外框收缩过程中画布仍保持正方形且与对勾同心。
      await tester.pump(const Duration(milliseconds: 150));
      final midBoxes = findDialAndStrokeBoxes(tester);
      expect(midBoxes.dialBox.size, const Size(dialSize, dialSize));
      final midDialRect = globalVisualRect(midBoxes.dialBox);
      final midStrokeRect = globalVisualRect(midBoxes.strokeBox);
      expect(
        (midDialRect.center - midStrokeRect.center).distance,
        lessThan(0.01),
      );

      // 完成态收敛（含延迟启动的对勾描边动画全部完成）。
      await tester.pumpAndSettle();
      final endedOuterRect = tester.getRect(find.byType(TodoFocusDial));
      expect(endedOuterRect.width, closeTo(dialSize, 0.01));
      expect(endedOuterRect.height, closeTo(dialSize * endedScale, 0.01));

      final endedBoxes = findDialAndStrokeBoxes(tester);
      expect(endedBoxes.dialBox.size, const Size(dialSize, dialSize));

      final dialVisual = globalVisualRect(endedBoxes.dialBox);
      final strokeVisual = globalVisualRect(endedBoxes.strokeBox);
      expect(dialVisual.width, closeTo(dialSize * endedScale, 0.01));
      expect(dialVisual.height, closeTo(dialSize * endedScale, 0.01));
      expect(
        (dialVisual.center - endedOuterRect.center).distance,
        lessThan(0.01),
      );
      expect(
        (dialVisual.center - strokeVisual.center).distance,
        lessThan(0.01),
      );

      // 真实栅格化采样，确认徽章像素与对勾像素同心且对勾完整落在徽章内。
      final boundary =
          boundaryKey.currentContext!.findRenderObject()!
              as RenderRepaintBoundary;
      final image = (await tester.runAsync(() => boundary.toImage()))!;
      addTearDown(image.dispose);
      final byteData = (await tester.runAsync(
        () => image.toByteData(format: ui.ImageByteFormat.rawRgba),
      ))!;

      final actColor = colors.act;
      final strokeColor = colors.onAct;
      bool nearColor(int r, int g, int b, int a, Color target) {
        if (a < 200) return false;
        final tr = (target.r * 255).round();
        final tg = (target.g * 255).round();
        final tb = (target.b * 255).round();
        return (r - tr).abs() <= 24 &&
            (g - tg).abs() <= 24 &&
            (b - tb).abs() <= 24;
      }

      final badgeRect = pixelBounds(
        byteData,
        width: image.width,
        height: image.height,
        match: (int r, int g, int b, int a) =>
            nearColor(r, g, b, a, actColor) ||
            nearColor(r, g, b, a, strokeColor),
      );
      final checkRect = pixelBounds(
        byteData,
        width: image.width,
        height: image.height,
        match: (int r, int g, int b, int a) =>
            nearColor(r, g, b, a, strokeColor),
      );

      final expectedDiameter = dialSize * 0.94 * endedScale;
      expect(badgeRect.center.dx, closeTo(image.width / 2, 2.0));
      expect(badgeRect.center.dy, closeTo(image.height / 2, 2.0));
      // 10 瓣 softBurst 顶点位于上下极点，左右最大投影为 cos(18°)。
      expect(badgeRect.height, closeTo(expectedDiameter, 3.0));
      expect(
        badgeRect.width,
        closeTo(expectedDiameter * math.cos(math.pi / 10), 3.0),
      );
      expect(checkRect.center.dx, closeTo(badgeRect.center.dx, 2.0));
      expect(checkRect.center.dy, closeTo(badgeRect.center.dy, 3.0));
      expect(badgeRect.contains(checkRect.topLeft), isTrue);
      expect(badgeRect.contains(checkRect.bottomRight), isTrue);

      // 切回运行态时恢复完整尺寸。
      engine.step(
        0,
        input: const FocusDialInput(
          mode: FocusDialMode.run,
          paused: false,
          frac: 1,
          remainSec: 1500,
          elapsedSec: 0,
          planMin: 25,
          breath: 0,
          waveMul: 1,
          spinMul: 1,
        ),
        motion: FocusMotionSpec.expressive,
        reduceMotion: true,
        dialSize: dialSize,
      );
      await tester.pumpWidget(buildApp(FocusDialMode.run));
      await tester.pumpAndSettle();

      final restoredOuter = tester.getSize(find.byType(TodoFocusDial));
      expect(restoredOuter.width, closeTo(dialSize, 0.01));
      expect(restoredOuter.height, closeTo(dialSize, 0.01));
      final restoredVisual = globalVisualRect(
        findDialAndStrokeBoxes(tester).dialBox,
      );
      expect(restoredVisual.width, closeTo(dialSize, 0.01));
      expect(restoredVisual.height, closeTo(dialSize, 0.01));
    },
  );

  testWidgets(
    'ended dial stays aligned under reduced motion, dark break badge, and narrow width',
    (WidgetTester tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );

      const dialSize = 260.0;
      const endedScale = 0.58;
      final engine = buildEngine(mode: FocusDialMode.ended, dialSize: dialSize);
      addTearDown(engine.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(useMaterial3: true),
          home: Scaffold(
            body: Center(
              // 模拟极窄容器（可用宽度小于 dialSize），验证表盘与闪电仍水平居中同心。
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 220),
                child: TodoFocusDial(
                  engine: engine,
                  colors: buildColors(
                    brightness: Brightness.dark,
                    isBreak: true,
                  ),
                  settings: TodoFocusSettings.defaults,
                  dialSize: dialSize,
                  mode: FocusDialMode.ended,
                  paused: false,
                  isBreakEnded: true,
                  eyebrowKind: 'ended',
                  eyebrowText: '',
                  digitsText: '00:00',
                  digitsUnit: '',
                  digitsDirection: -1,
                  subtitle: '',
                ),
              ),
            ),
          ),
        ),
      );

      final outerRect = tester.getRect(find.byType(TodoFocusDial));
      expect(outerRect.width, closeTo(220, 0.01));
      expect(outerRect.height, closeTo(dialSize * endedScale, 0.01));

      final boxes = findDialAndStrokeBoxes(tester);
      expect(boxes.dialBox.size, const Size(dialSize, dialSize));

      final dialVisual = globalVisualRect(boxes.dialBox);
      final strokeVisual = globalVisualRect(boxes.strokeBox);
      expect(dialVisual.width, closeTo(dialSize * endedScale, 0.01));
      expect(dialVisual.height, closeTo(dialSize * endedScale, 0.01));
      expect((dialVisual.center - outerRect.center).distance, lessThan(0.01));
      expect(
        (dialVisual.center - strokeVisual.center).distance,
        lessThan(0.01),
      );
    },
  );

  test(
    'TodoFocusDialPainter centers badge inside non-square canvas and handles zero size',
    () async {
      final engine = buildEngine(mode: FocusDialMode.ended, dialSize: 300);
      addTearDown(engine.dispose);
      final painter = TodoFocusDialPainter(
        engine: engine,
        colors: buildColors(),
      );

      // 零尺寸画布安全返回不抛异常。
      final zeroRecorder = ui.PictureRecorder();
      painter.paint(Canvas(zeroRecorder), const Size(0, 174));
      zeroRecorder.endRecording().dispose();

      Future<Rect> paintAndMeasure(int width, int height) async {
        final recorder = ui.PictureRecorder();
        final canvas = Canvas(recorder);
        painter.paint(canvas, Size(width.toDouble(), height.toDouble()));
        final picture = recorder.endRecording();
        try {
          final image = await picture.toImage(width, height);
          try {
            final bytes = (await image.toByteData(
              format: ui.ImageByteFormat.rawRgba,
            ))!;
            return pixelBounds(
              bytes,
              width: width,
              height: height,
              match: (_, _, _, int a) => a > 128,
            );
          } finally {
            image.dispose();
          }
        } finally {
          picture.dispose();
        }
      }

      // 横向非正方形画布（复现修复前 300 × 174 场景）：徽章必须居中而非偏左。
      final wideBounds = await paintAndMeasure(300, 174);
      expect(wideBounds.center.dx, closeTo(150.0, 2.0));
      expect(wideBounds.center.dy, closeTo(87.0, 2.0));

      // 纵向非正方形画布同样居中。
      final tallBounds = await paintAndMeasure(174, 300);
      expect(tallBounds.center.dx, closeTo(87.0, 2.0));
      expect(tallBounds.center.dy, closeTo(150.0, 2.0));
    },
  );
}
