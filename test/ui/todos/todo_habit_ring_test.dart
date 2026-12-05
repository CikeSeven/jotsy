import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:node_diary/ui/todos/viewmodels/todo_habit_style.dart';
import 'package:node_diary/ui/todos/widgets/todo_habit_ring.dart';

class _PaintedPath {
  const _PaintedPath({
    required this.bounds,
    required this.style,
    required this.color,
    required this.strokeWidth,
  });

  final Rect bounds;
  final PaintingStyle style;
  final Color color;
  final double strokeWidth;
}

class _PathRecordingCanvas implements Canvas {
  final List<_PaintedPath> paths = <_PaintedPath>[];

  @override
  void drawPath(Path path, Paint paint) {
    paths.add(
      _PaintedPath(
        bounds: path.getBounds(),
        style: paint.style,
        color: paint.color,
        strokeWidth: paint.strokeWidth,
      ),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

Future<List<_PaintedPath>> _captureRingPaths(
  WidgetTester tester, {
  required Brightness brightness,
  required double fraction,
  required bool settled,
  required double size,
  required double strokeWidth,
  Widget? center,
}) async {
  final scheme = ColorScheme.fromSeed(
    seedColor: const Color(0xFF4F6F52),
    brightness: brightness,
  );
  final colors = TodoHabitStyle.colorsOf('', scheme);
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(colorScheme: scheme, useMaterial3: true),
      home: Scaffold(
        body: Center(
          child: TodoHabitRing(
            fraction: fraction,
            settled: settled,
            colors: colors,
            icon: FontAwesomeIcons.droplet,
            size: size,
            strokeWidth: strokeWidth,
            center: center,
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  final paintFinder = find.descendant(
    of: find.byType(TodoHabitRing),
    matching: find.byType(CustomPaint),
  );
  final painter = tester.widget<CustomPaint>(paintFinder).painter!;
  final canvas = _PathRecordingCanvas();
  painter.paint(canvas, Size.square(size));
  return canvas.paths;
}

void main() {
  testWidgets('未达成时待办卡片环与详情大环绘制轨道和波浪弧，不绘制实体徽章', (tester) async {
    final scheme = ColorScheme.fromSeed(seedColor: const Color(0xFF4F6F52));
    final colors = TodoHabitStyle.colorsOf('', scheme);

    final cardPaths = await _captureRingPaths(
      tester,
      brightness: Brightness.light,
      fraction: 0.6,
      settled: false,
      size: 52,
      strokeWidth: 4.5,
    );
    expect(cardPaths.where((p) => p.style == PaintingStyle.fill), isEmpty);
    expect(
      cardPaths.where(
        (p) =>
            p.style == PaintingStyle.stroke &&
            p.color.toARGB32() == colors.container.toARGB32(),
      ),
      hasLength(1),
    );
    expect(
      cardPaths.where(
        (p) =>
            p.style == PaintingStyle.stroke &&
            p.color.toARGB32() == colors.accent.toARGB32(),
      ),
      hasLength(1),
    );

    final detailPaths = await _captureRingPaths(
      tester,
      brightness: Brightness.light,
      fraction: 0.6,
      settled: false,
      size: 216,
      strokeWidth: 10,
      center: const SizedBox.shrink(),
    );
    expect(detailPaths.where((p) => p.style == PaintingStyle.fill), isEmpty);
    expect(
      detailPaths.where(
        (p) =>
            p.style == PaintingStyle.stroke &&
            p.color.toARGB32() == colors.accent.toARGB32(),
      ),
      hasLength(1),
    );
  });

  testWidgets('达成后待办卡片环与详情大环移除外层波浪圈，只保留放大的实体徽章（明暗主题）', (tester) async {
    for (final brightness in Brightness.values) {
      final scheme = ColorScheme.fromSeed(
        seedColor: const Color(0xFF4F6F52),
        brightness: brightness,
      );
      final colors = TodoHabitStyle.colorsOf('', scheme);

      // 1) 待办页面 52dp 卡片：仅实体徽章 + 对勾，无轨道与外层波浪圈。
      final cardPaths = await _captureRingPaths(
        tester,
        brightness: brightness,
        fraction: 1.0,
        settled: true,
        size: 52,
        strokeWidth: 4.5,
      );
      final cardFills = cardPaths
          .where((p) => p.style == PaintingStyle.fill)
          .toList();
      final cardStrokes = cardPaths
          .where((p) => p.style == PaintingStyle.stroke)
          .toList();
      expect(cardFills, hasLength(1));
      expect(cardFills.single.color.toARGB32(), colors.accent.toARGB32());
      expect(
        cardFills.single.bounds.width,
        greaterThan(44),
        reason: '移除波浪圈后卡片实体徽章应比原内嵌尺寸明显放大',
      );
      expect(cardFills.single.bounds.width, lessThanOrEqualTo(52));
      expect(cardStrokes, hasLength(1), reason: '卡片完成态只允许保留对勾描边，不能再画外层波浪圈或轨道');
      expect(cardStrokes.single.color.toARGB32(), colors.onAccent.toARGB32());

      // 2) 详情卡片 216dp 大环：仅实体徽章，无任何波浪圈或轨道描边。
      final detailPaths = await _captureRingPaths(
        tester,
        brightness: brightness,
        fraction: 1.0,
        settled: true,
        size: 216,
        strokeWidth: 10,
        center: const SizedBox.shrink(),
      );
      final detailFills = detailPaths
          .where((p) => p.style == PaintingStyle.fill)
          .toList();
      final detailStrokes = detailPaths
          .where((p) => p.style == PaintingStyle.stroke)
          .toList();
      expect(detailFills, hasLength(1));
      expect(detailFills.single.color.toARGB32(), colors.container.toARGB32());
      expect(
        detailFills.single.bounds.width,
        greaterThan(196),
        reason: '移除波浪圈后详情实体徽章应比原内嵌尺寸明显放大',
      );
      expect(detailFills.single.bounds.width, lessThanOrEqualTo(216));
      expect(detailStrokes, isEmpty, reason: '详情完成态不应再画外层波浪圈或轨道');
    }
  });

  testWidgets('满进度但未达成态（如至多型打卡）仍保留波浪圈且不画实体徽章', (tester) async {
    final scheme = ColorScheme.fromSeed(seedColor: const Color(0xFF4F6F52));
    final colors = TodoHabitStyle.colorsOf('', scheme);

    final paths = await _captureRingPaths(
      tester,
      brightness: Brightness.light,
      fraction: 1.0,
      settled: false,
      size: 52,
      strokeWidth: 4.5,
    );
    expect(paths.where((p) => p.style == PaintingStyle.fill), isEmpty);
    expect(
      paths.where(
        (p) =>
            p.style == PaintingStyle.stroke &&
            p.color.toARGB32() == colors.accent.toARGB32(),
      ),
      hasLength(1),
    );
  });
}
