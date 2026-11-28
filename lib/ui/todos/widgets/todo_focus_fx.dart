import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models/todo_focus_settings.dart';
import 'todo_focus_shapes.dart';

const double _tau = math.pi * 2;

/// 专注 / 休息完成时的全屏庆祝画布控制器：扩散冲击环 + 46 枚有机几何彩屑。
class TodoFocusFxController extends ChangeNotifier {
  final List<_FxRing> _rings = <_FxRing>[];
  final List<_FxParticle> _parts = <_FxParticle>[];
  final math.Random _rng = math.Random();

  bool get isActive => _rings.isNotEmpty || _parts.isNotEmpty;

  void celebrate({
    required Offset center,
    required double ringRadius,
    required Color ringColor,
    required List<Color> confettiColors,
    int count = 46,
  }) {
    _rings.add(
      _FxRing(
        x: center.dx,
        y: center.dy,
        r0: ringRadius,
        color: ringColor,
        maxLife: 0.7,
      ),
    );
    const kinds = <_ConfettiKind>[
      _ConfettiKind.circle,
      _ConfettiKind.squircle,
      _ConfettiKind.cookie4,
      _ConfettiKind.triangle,
      _ConfettiKind.pill,
      _ConfettiKind.flower,
    ];
    for (var i = 0; i < count; i++) {
      final angle = -math.pi / 2 + (_rng.nextDouble() - 0.5) * _tau * 0.95;
      final speed = 260 + _rng.nextDouble() * 520;
      _parts.add(
        _FxParticle(
          x: center.dx,
          y: center.dy,
          vx: math.cos(angle) * speed,
          vy: math.sin(angle) * speed - 120,
          rot: _rng.nextDouble() * _tau,
          vr: (_rng.nextDouble() - 0.5) * 10,
          size: 5 + _rng.nextDouble() * 7,
          kind: kinds[i % kinds.length],
          color: confettiColors[i % confettiColors.length],
          maxLife: 1.3 + _rng.nextDouble() * 0.9,
        ),
      );
    }
    notifyListeners();
  }

  void clear() {
    if (!isActive) return;
    _rings.clear();
    _parts.clear();
    notifyListeners();
  }

  void step(double dt) {
    if (!isActive) return;
    _rings.removeWhere((_FxRing r) {
      r.life += dt;
      return r.life >= r.maxLife;
    });
    final dragX = math.pow(0.35, dt).toDouble();
    final dragY = math.pow(0.55, dt).toDouble();
    _parts.removeWhere((_FxParticle p) {
      p.life += dt;
      if (p.life >= p.maxLife) return true;
      p.vy += 900 * dt;
      p.vx *= dragX;
      p.vy *= dragY;
      p.x += p.vx * dt;
      p.y += p.vy * dt;
      p.rot += p.vr * dt;
      return false;
    });
    notifyListeners();
  }
}

enum _ConfettiKind { circle, squircle, cookie4, triangle, pill, flower }

class _FxRing {
  _FxRing({
    required this.x,
    required this.y,
    required this.r0,
    required this.color,
    required this.maxLife,
  });

  final double x;
  final double y;
  final double r0;
  final Color color;
  final double maxLife;
  double life = 0;
}

class _FxParticle {
  _FxParticle({
    required this.x,
    required this.y,
    required this.vx,
    required this.vy,
    required this.rot,
    required this.vr,
    required this.size,
    required this.kind,
    required this.color,
    required this.maxLife,
  });

  double x;
  double y;
  double vx;
  double vy;
  double rot;
  final double vr;
  final double size;
  final _ConfettiKind kind;
  final Color color;
  final double maxLife;
  double life = 0;
}

class TodoFocusFxPainter extends CustomPainter {
  TodoFocusFxPainter({required this.controller}) : super(repaint: controller);

  final TodoFocusFxController controller;

  @override
  void paint(Canvas canvas, Size size) {
    if (!controller.isActive) return;
    for (final r in controller._rings) {
      final u = (r.life / r.maxLife).clamp(0.0, 1.0);
      final ease = 1 - math.pow(1 - u, 3).toDouble();
      canvas.drawCircle(
        Offset(r.x, r.y),
        r.r0 * (1 + 0.9 * ease),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3 + 5 * (1 - u)
          ..color = r.color.withValues(alpha: 0.55 * (1 - u)),
      );
    }

    for (final p in controller._parts) {
      final u = (p.life / p.maxLife).clamp(0.0, 1.0);
      final pop = math.min(1.0, p.life / 0.12);
      final alpha = u > 0.7 ? (1 - u) / 0.3 : 1.0;
      final s = p.size * pop;
      final paint = Paint()
        ..color = p.color.withValues(alpha: alpha.clamp(0, 1));
      canvas.save();
      canvas.translate(p.x, p.y);
      canvas.rotate(p.rot);
      switch (p.kind) {
        case _ConfettiKind.circle:
          canvas.drawCircle(Offset.zero, s * 0.55, paint);
        case _ConfettiKind.pill:
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromLTWH(-s * 0.9, -s * 0.3, s * 1.8, s * 0.6),
              Radius.circular(s * 0.3),
            ),
            paint,
          );
        case _ConfettiKind.squircle:
          _drawShape(canvas, TodoFocusShape.squircle, s * 0.7, paint);
        case _ConfettiKind.cookie4:
          _drawShape(canvas, TodoFocusShape.cookie4, s * 0.7, paint);
        case _ConfettiKind.triangle:
          _drawShape(canvas, TodoFocusShape.triangle, s * 0.7, paint);
        case _ConfettiKind.flower:
          _drawShape(canvas, TodoFocusShape.flower, s * 0.7, paint);
      }
      canvas.restore();
    }
  }

  void _drawShape(Canvas canvas, TodoFocusShape shape, double r, Paint paint) {
    final path = TodoFocusShapes.buildPath(
      TodoFocusShapes.radiiOf(shape),
      cx: 0,
      cy: 0,
      radius: r,
      step: 6,
    );
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(TodoFocusFxPainter old) => false;
}
