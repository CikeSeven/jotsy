import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../../app/theme/expressive_motion.dart';
import '../models/todo_focus_settings.dart';
import '../viewmodels/todo_habit_style.dart';
import 'todo_focus_shapes.dart';

/// 打卡的进度环：没打完时是轨道上的波浪弧（M3 Expressive 的波浪进度），
/// 中间是容器色圆底上的图标；打完（[settled]）时圆底按弹簧长成铺满整个环
/// 的九瓣饼干形、换成强调色，弧线淡出——不另弹勾，形状本身就是完成态。
///
/// - 弧长：进度变化以 `medium` + effects 从当前值补间；
/// - 形变：`springSpatialFast`，从没打完变成打完时带一点初速度，饼干形会
///   稍稍胀过头再收回；首次出现与减少动画时直接到位；
/// - 纯色描边与填充，不画渐变。
class TodoHabitRing extends StatefulWidget {
  const TodoHabitRing({
    super.key,
    required this.fraction,
    required this.settled,
    required this.colors,
    required this.icon,
    this.size = 56,
    this.strokeWidth = 5,
    this.center,
  });

  /// 0~1。
  final double fraction;
  final bool settled;
  final TodoHabitColors colors;
  final FaIconData icon;
  final double size;
  final double strokeWidth;

  /// 不为 null 时代替图标放在中间（详情里的大环放数字）。
  final Widget? center;

  @override
  State<TodoHabitRing> createState() => _TodoHabitRingState();
}

class _TodoHabitRingState extends State<TodoHabitRing>
    with TickerProviderStateMixin {
  /// 形变进度 0（圆底 + 弧线）→ 1（铺满的饼干形），弹簧会略过 1。
  late final AnimationController _morph = AnimationController.unbounded(
    vsync: this,
    value: widget.settled ? 1 : 0,
  );

  /// 弧长（0~1）。
  late final AnimationController _arc = AnimationController(
    vsync: this,
    value: widget.fraction,
  );

  static const Tolerance _tolerance = Tolerance(distance: 1e-3, velocity: 1e-2);

  @override
  void didUpdateWidget(TodoHabitRing oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.fraction != widget.fraction) {
      final duration = ExpressiveMotion.duration(
        context,
        ExpressiveMotion.medium,
      );
      if (duration == Duration.zero) {
        _arc.value = widget.fraction;
      } else {
        _arc.animateTo(
          widget.fraction,
          duration: duration,
          curve: ExpressiveMotion.effects,
        );
      }
    }
    if (oldWidget.settled != widget.settled) {
      ExpressiveMotion.springTo(
        context,
        _morph,
        widget.settled ? 1 : 0,
        spring: ExpressiveMotion.springSpatialFast,
        tolerance: _tolerance,
        kick: widget.settled ? 2.5 : 0,
      );
    }
  }

  @override
  void dispose() {
    _morph.dispose();
    _arc.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = widget.colors;
    return SizedBox.square(
      dimension: widget.size,
      child: AnimatedBuilder(
        animation: Listenable.merge(<Listenable>[_morph, _arc]),
        builder: (BuildContext context, Widget? child) {
          final t = _morph.value;
          final solid = t.clamp(0.0, 1.0);
          return CustomPaint(
            painter: _RingPainter(
              arc: _arc.value,
              morph: t,
              colors: colors,
              strokeWidth: widget.strokeWidth,
            ),
            child: Center(
              child:
                  widget.center ??
                  FaIcon(
                    widget.icon,
                    size: widget.size * 0.32,
                    color: Color.lerp(
                      colors.onContainer,
                      colors.onAccent,
                      solid,
                    ),
                  ),
            ),
          );
        },
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter({
    required this.arc,
    required this.morph,
    required this.colors,
    required this.strokeWidth,
  });

  final double arc;
  final double morph;
  final TodoHabitColors colors;
  final double strokeWidth;

  static final Float32List _cookie = TodoFocusShapes.radiiOf(
    TodoFocusShape.cookie9,
  );
  static final Float32List _blend = Float32List(kFocusShapeSamples);

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final cy = size.height / 2;
    final outer = size.shortestSide / 2;
    final ringRadius = outer - strokeWidth / 2 - 1;
    final inner = ringRadius - strokeWidth / 2 - strokeWidth * 0.6;
    final solid = morph.clamp(0.0, 1.0);

    final ringAlpha = 1 - solid;
    if (ringAlpha > 0) {
      final track = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..color = colors.track.withValues(alpha: colors.track.a * ringAlpha);
      canvas.drawCircle(Offset(cx, cy), ringRadius, track);
      if (arc > 0) {
        final paint = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeWidth
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..color = colors.accent.withValues(alpha: ringAlpha);
        canvas.drawPath(_wavyArc(cx, cy, ringRadius, arc), paint);
      }
    }

    // 圆底 → 饼干形：半径从圆底长到整个环，形状逐点从圆插值到饼干，同时
    // 转过一点角度，像被“盖章”按下去。
    for (var i = 0; i < kFocusShapeSamples; i++) {
      _blend[i] = 1 + (_cookie[i] - 1) * solid;
    }
    final radius = inner + (outer - inner) * morph.clamp(0.0, 1.15);
    final fill = Paint()
      ..color = Color.lerp(colors.container, colors.accent, solid)!;
    canvas.drawPath(
      TodoFocusShapes.buildPath(
        _blend,
        cx: cx,
        cy: cy,
        radius: radius,
        rotation: solid * math.pi / 9,
        step: 2,
      ),
      fill,
    );
  }

  /// 从 12 点顺时针的波浪弧：半径随角度做正弦起伏，波峰数随周长定（大约
  /// 每 9dp 一个波）。弧很短时波幅跟着收小，起步不会是个歪钩。
  Path _wavyArc(double cx, double cy, double radius, double fraction) {
    final sweep = fraction.clamp(0.0, 1.0) * math.pi * 2;
    final waves = (math.pi * 2 * radius / 9).roundToDouble();
    final amplitude = strokeWidth * 0.28 * (fraction * 8).clamp(0.0, 1.0);
    final steps = math.max(8, (sweep / (math.pi * 2) * 160).ceil());
    final path = Path();
    for (var i = 0; i <= steps; i++) {
      final a = sweep * i / steps;
      final r = radius + amplitude * math.sin(a * waves);
      final x = cx + r * math.cos(a - math.pi / 2);
      final y = cy + r * math.sin(a - math.pi / 2);
      i == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
    }
    return path;
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.arc != arc ||
      old.morph != morph ||
      old.colors != colors ||
      old.strokeWidth != strokeWidth;
}
