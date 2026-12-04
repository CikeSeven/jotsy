import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../widgets/color_palette_families.dart';
import '../models/todo_focus_settings.dart';
import '../viewmodels/todo_habit_style.dart';
import '../viewmodels/todo_list_style.dart';
import '../viewmodels/todo_milestones.dart';
import 'todo_focus_shapes.dart';

/// 里程碑的样子：每一类一种有机形状（专注页同一套 [TodoFocusShapes]）、一个
/// 图标与一种颜色。颜色取色板中间色作种子，经 [TodoHabitStyle.colorsOf]
/// 换算，与打卡的配色同一做法（明暗主题都满足对比度，不直接涂种子色）。
abstract final class TodoMilestoneStyle {
  static TodoFocusShape shapeOf(TodoMilestoneMetric metric) => switch (metric) {
    TodoMilestoneMetric.goal => TodoFocusShape.sunny,
    TodoMilestoneMetric.streak => TodoFocusShape.softBurst,
    TodoMilestoneMetric.todos => TodoFocusShape.cookie9,
    TodoMilestoneMetric.focusHours => TodoFocusShape.flower,
    TodoMilestoneMetric.checkins => TodoFocusShape.cookie6,
  };

  static FaIconData iconOf(TodoMilestoneMetric metric) => switch (metric) {
    TodoMilestoneMetric.goal => FontAwesomeIcons.solidFlag,
    TodoMilestoneMetric.streak => FontAwesomeIcons.fire,
    TodoMilestoneMetric.todos => FontAwesomeIcons.solidCircleCheck,
    TodoMilestoneMetric.focusHours => FontAwesomeIcons.stopwatch,
    TodoMilestoneMetric.checkins => FontAwesomeIcons.solidCalendarCheck,
  };

  /// 色板（`kColorPaletteFamilies`）的下标：蓝、橙、绿、紫、青。
  static int _family(TodoMilestoneMetric metric) => switch (metric) {
    TodoMilestoneMetric.goal => 6,
    TodoMilestoneMetric.streak => 2,
    TodoMilestoneMetric.todos => 4,
    TodoMilestoneMetric.focusHours => 7,
    TodoMilestoneMetric.checkins => 5,
  };

  static TodoHabitColors colorsOf(
    TodoMilestoneMetric metric,
    ColorScheme scheme,
  ) => TodoHabitStyle.colorsOf(
    TodoListStyle.keyOfSeed(
      kColorPaletteFamilies[_family(metric)].colors[5].toARGB32(),
    ),
    scheme,
  );
}

/// 一枚里程碑徽章：
/// - 解锁了：铺满的有机形状（容器色）+ 图标；
/// - 走了一段：收小一圈的中性底 + 外圈进度弧（强调色）+ 强调色图标；
/// - 还没开始：中性底 + 锁，整体淡一些。
///
/// 纯色填充与描边，不画渐变。
class TodoMilestoneBadge extends StatelessWidget {
  const TodoMilestoneBadge({
    super.key,
    required this.milestone,
    this.size = 64,
  });

  final TodoMilestone milestone;
  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final metric = milestone.id.metric;
    final colors = TodoMilestoneStyle.colorsOf(metric, scheme);
    final unlocked = milestone.unlocked;
    final started = !unlocked && milestone.current > 0;
    final icon = unlocked || started
        ? TodoMilestoneStyle.iconOf(metric)
        : FontAwesomeIcons.lock;
    final iconColor = unlocked
        ? colors.onContainer
        : started
        ? colors.accent
        : scheme.outline;
    return Opacity(
      opacity: unlocked || started ? 1 : 0.72,
      child: SizedBox.square(
        dimension: size,
        child: CustomPaint(
          painter: _BadgePainter(
            shape: TodoMilestoneStyle.shapeOf(metric),
            fill: unlocked ? colors.container : scheme.surfaceContainerHigh,
            scale: unlocked ? 0.92 : 0.76,
            progress: started ? milestone.fraction : null,
            arc: colors.accent,
            track: colors.track,
          ),
          child: Center(
            child: FaIcon(icon, size: size * 0.3, color: iconColor),
          ),
        ),
      ),
    );
  }
}

class _BadgePainter extends CustomPainter {
  const _BadgePainter({
    required this.shape,
    required this.fill,
    required this.scale,
    required this.progress,
    required this.arc,
    required this.track,
  });

  final TodoFocusShape shape;
  final Color fill;
  final double scale;
  final double? progress;
  final Color arc;
  final Color track;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide / 2;
    canvas.drawPath(
      TodoFocusShapes.buildPath(
        TodoFocusShapes.radiiOf(shape),
        cx: center.dx,
        cy: center.dy,
        radius: radius * scale,
      ),
      Paint()..color = fill,
    );
    final value = progress;
    if (value == null) return;
    final stroke = math.max(2.5, size.shortestSide * 0.05);
    final rect = Rect.fromCircle(center: center, radius: radius - stroke / 2);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(rect, 0, math.pi * 2, false, paint..color = track);
    canvas.drawArc(
      rect,
      -math.pi / 2,
      math.pi * 2 * value.clamp(0.02, 1.0),
      false,
      paint..color = arc,
    );
  }

  @override
  bool shouldRepaint(covariant _BadgePainter old) =>
      old.shape != shape ||
      old.fill != fill ||
      old.scale != scale ||
      old.progress != progress ||
      old.arc != arc ||
      old.track != track;
}
