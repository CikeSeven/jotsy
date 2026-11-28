import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models/todo_focus_settings.dart';
import '../viewmodels/todo_focus_motion.dart';
import 'todo_focus_shapes.dart';

const double _tau = math.pi * 2;

/// 专注页背景浮游形状层：三枚极淡的大有机形状在底层缓缓漂移旋转。
class TodoFocusAmbientController extends ChangeNotifier {
  TodoFocusAmbientController({required bool initiallyVisible})
    : _vis = FocusSpring(
        initiallyVisible ? 1 : 0,
        FocusMotionSpec.expressive.efSlow,
      );

  static const List<_AmbientItem> _items = <_AmbientItem>[
    _AmbientItem(
      shape: TodoFocusShape.cookie9,
      x: -0.16,
      y: 0.10,
      scale: 0.62,
      speed: 0.60,
      phase: 0,
    ),
    _AmbientItem(
      shape: TodoFocusShape.clover4,
      x: 1.12,
      y: 0.56,
      scale: 0.74,
      speed: -0.45,
      phase: 2,
    ),
    _AmbientItem(
      shape: TodoFocusShape.flower,
      x: 0.12,
      y: 1.04,
      scale: 0.52,
      speed: 0.35,
      phase: 4,
    ),
  ];

  final FocusSpring _vis;
  double _t = 0;

  double get visibility => _vis.x;
  double get time => _t;

  bool step(
    double dt, {
    required bool enabled,
    required bool zen,
    required bool reduceMotion,
  }) {
    final target = enabled ? (zen ? 0.55 : 1.0) : 0.0;
    final beforeVis = _vis.x;
    _vis.to(target).step(dt, reduceMotion: reduceMotion);
    if (_vis.x < 0.004 && beforeVis < 0.004) return false;
    if (!reduceMotion && _vis.x >= 0.004) {
      _t += dt;
    }
    notifyListeners();
    return true;
  }
}

class _AmbientItem {
  const _AmbientItem({
    required this.shape,
    required this.x,
    required this.y,
    required this.scale,
    required this.speed,
    required this.phase,
  });

  final TodoFocusShape shape;
  final double x;
  final double y;
  final double scale;
  final double speed;
  final double phase;
}

class TodoFocusAmbientPainter extends CustomPainter {
  TodoFocusAmbientPainter({
    required this.controller,
    required this.color,
    required this.isDark,
  }) : super(repaint: controller);

  final TodoFocusAmbientController controller;
  final Color color;
  final bool isDark;

  @override
  void paint(Canvas canvas, Size size) {
    final vis = controller.visibility;
    if (vis < 0.004) return;
    final t = controller.time;
    final w = math.min(size.width, 520.0);
    final paint = Paint()
      ..color = color.withValues(
        alpha: (vis * (isDark ? 0.32 : 0.42)).clamp(0, 1),
      );
    for (final it in TodoFocusAmbientController._items) {
      final cx = it.x * size.width + 16 * math.sin(t * 0.05 + it.phase);
      final cy = it.y * size.height + 20 * math.cos(t * 0.04 + it.phase);
      final path = TodoFocusShapes.buildPath(
        TodoFocusShapes.radiiOf(it.shape),
        cx: cx,
        cy: cy,
        radius: it.scale * w * 0.5,
        rotation: t * _tau / 160 * it.speed + it.phase,
        step: 2,
      );
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(TodoFocusAmbientPainter old) =>
      old.color != color || old.isDark != isDark;
}
