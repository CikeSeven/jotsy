import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import '../models/todo_focus_settings.dart';
import '../viewmodels/todo_focus_motion.dart';

/// 极坐标采样点数（与原型 NS = 240 逐点一致，保证形变顺滑且无锯齿）。
const int kFocusShapeSamples = 240;
const double _tau = math.pi * 2;

/// 18 种 Material 3 Expressive 有机形状的极坐标半径采样库与形变插值器。
abstract final class TodoFocusShapes {
  static final Map<TodoFocusShape, Float32List> _cache =
      <TodoFocusShape, Float32List>{};

  static Float32List radiiOf(TodoFocusShape shape) =>
      _cache.putIfAbsent(shape, () => _buildFor(shape));

  static Float32List _buildFor(TodoFocusShape shape) => switch (shape) {
    TodoFocusShape.circle => _build((_) => 1.0),
    TodoFocusShape.squircle => _build(_superEl(4.2), smooth: 2),
    TodoFocusShape.cookie4 => _build(_cookie(4, 0.13, 2.4, _tau / 8)),
    TodoFocusShape.cookie6 => _build(_cookie(6, 0.10, 2.6)),
    TodoFocusShape.cookie9 => _build(_cookie(9, 0.085, 2.8)),
    TodoFocusShape.cookie12 => _build(_cookie(12, 0.065, 3.0)),
    TodoFocusShape.clover4 => _build(_cookie(4, 0.34, 2.2, _tau / 8)),
    TodoFocusShape.clover8 => _build(_cookie(8, 0.20, 2.2)),
    TodoFocusShape.flower => _build(_cookie(8, 0.22, 4.0)),
    TodoFocusShape.puffy => _build(_cookie(5, 0.09, 2.2)),
    TodoFocusShape.sunny => _build(_burst(8, 0.09, 2.4)),
    TodoFocusShape.verySunny => _build(_burst(8, 0.17, 3.4)),
    TodoFocusShape.softBurst => _build(_burst(10, 0.15, 2.8)),
    TodoFocusShape.burst => _build(_burst(12, 0.24, 6.0)),
    TodoFocusShape.pentagon => _build(_poly(5), smooth: 9),
    TodoFocusShape.hexagon => _build(_poly(6), smooth: 8),
    TodoFocusShape.diamond => _build(_poly(4), smooth: 12),
    TodoFocusShape.triangle => _build(_poly(3), smooth: 16),
  };

  static double Function(double) _cookie(
    int n,
    double d,
    double k, [
    double rot = 0,
  ]) =>
      (double th) =>
          1 - d * math.pow(math.sin(n * (th - rot) / 2).abs(), k).toDouble();

  static double Function(double) _burst(
    int n,
    double d,
    double k, [
    double rot = 0,
  ]) =>
      (double th) =>
          (1 - d) +
          d * math.pow(math.cos(n * (th - rot) / 2).abs(), k).toDouble();

  static double Function(double) _superEl(double m) => (double th) {
    final c = math.pow(math.cos(th).abs(), m).toDouble();
    final s = math.pow(math.sin(th).abs(), m).toDouble();
    return math.pow(c + s, -1 / m).toDouble();
  };

  static double Function(double) _poly(int n) => (double th) {
    final seg = _tau / n;
    final a = ((th % seg) + seg) % seg - seg / 2;
    return math.cos(math.pi / n) / math.cos(a);
  };

  static Float32List _smooth(Float32List r, double sigma) {
    final out = Float32List(kFocusShapeSamples);
    final radius = (sigma * 3).ceil();
    final weights = Float64List(radius * 2 + 1);
    var sum = 0.0;
    for (var j = -radius; j <= radius; j++) {
      final w = math.exp(-(j * j) / (2 * sigma * sigma));
      weights[j + radius] = w;
      sum += w;
    }
    for (var i = 0; i < kFocusShapeSamples; i++) {
      var acc = 0.0;
      for (var j = -radius; j <= radius; j++) {
        final idx = (i + j + kFocusShapeSamples) % kFocusShapeSamples;
        acc += r[idx] * weights[j + radius];
      }
      out[i] = acc / sum;
    }
    return out;
  }

  static Float32List _build(double Function(double) fn, {double smooth = 0}) {
    var r = Float32List(kFocusShapeSamples);
    for (var i = 0; i < kFocusShapeSamples; i++) {
      r[i] = fn(i / kFocusShapeSamples * _tau);
    }
    if (smooth > 0) r = _smooth(r, smooth);
    var maxVal = 0.0;
    for (var i = 0; i < kFocusShapeSamples; i++) {
      if (r[i] > maxVal) maxVal = r[i];
    }
    if (maxVal > 0) {
      for (var i = 0; i < kFocusShapeSamples; i++) {
        r[i] /= maxVal;
      }
    }
    return r;
  }

  /// 用极坐标半径数组构造闭合 [Path]；[step] > 1 可用于小样或彩屑降低顶点数。
  static Path buildPath(
    Float32List radii, {
    required double cx,
    required double cy,
    required double radius,
    double rotation = 0,
    int step = 1,
  }) {
    final path = Path();
    for (var i = 0; i < kFocusShapeSamples; i += step) {
      final a = i / kFocusShapeSamples * _tau + rotation - math.pi / 2;
      final r = radii[i] * radius;
      final x = cx + r * math.cos(a);
      final y = cy + r * math.sin(a);
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    return path..close();
  }
}

/// 两个有机形状之间的弹簧形变器：切换目标时从当前中间态接着插值，永不跳变。
class FocusShapeMorph {
  FocusShapeMorph(TodoFocusShape initial)
    : _shape = initial,
      _from = TodoFocusShapes.radiiOf(initial),
      _to = TodoFocusShapes.radiiOf(initial),
      cur = Float32List.fromList(TodoFocusShapes.radiiOf(initial)),
      _progress = FocusSpring(1);

  TodoFocusShape _shape;
  Float32List _from;
  Float32List _to;
  final Float32List cur;
  final FocusSpring _progress;

  TodoFocusShape get shape => _shape;
  bool get isSettled => _progress.isSettled;

  bool set(TodoFocusShape next, FocusSpringSpec spec) {
    if (next == _shape) return false;
    _from = Float32List.fromList(cur);
    _to = TodoFocusShapes.radiiOf(next);
    _shape = next;
    _progress
      ..spec(spec)
      ..snap(0)
      ..to(1);
    return true;
  }

  Float32List step(double dt, {bool reduceMotion = false}) {
    final p = _progress.step(dt, reduceMotion: reduceMotion);
    for (var i = 0; i < kFocusShapeSamples; i++) {
      final v = _from[i] + (_to[i] - _from[i]) * p;
      cur[i] = v < 0.25 ? 0.25 : v;
    }
    return cur;
  }
}
