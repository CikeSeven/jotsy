import 'dart:math' as math;

import 'package:flutter/animation.dart';

import '../models/todo_focus_settings.dart';

/// 弹簧阻尼比与刚度规格（对齐 M3 Expressive / Standard motion scheme）。
class FocusSpringSpec {
  const FocusSpringSpec(this.zeta, this.stiffness);

  final double zeta;
  final double stiffness;

  SpringDescription toDescription() => SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: stiffness,
    ratio: zeta,
  );
}

/// 专注页两套完整弹簧方案（快速空间、默认空间、慢速空间、效果、慢效果）。
class FocusMotionSpec {
  const FocusMotionSpec({
    required this.fast,
    required this.def,
    required this.slow,
    required this.ef,
    required this.efSlow,
  });

  static const FocusMotionSpec expressive = FocusMotionSpec(
    fast: FocusSpringSpec(0.6, 800),
    def: FocusSpringSpec(0.8, 380),
    slow: FocusSpringSpec(0.8, 200),
    ef: FocusSpringSpec(1.0, 1600),
    efSlow: FocusSpringSpec(1.0, 800),
  );

  static const FocusMotionSpec standard = FocusMotionSpec(
    fast: FocusSpringSpec(0.9, 1400),
    def: FocusSpringSpec(0.9, 700),
    slow: FocusSpringSpec(0.9, 300),
    ef: FocusSpringSpec(1.0, 1600),
    efSlow: FocusSpringSpec(1.0, 800),
  );

  static FocusMotionSpec of(TodoFocusMotionScheme scheme) => switch (scheme) {
    TodoFocusMotionScheme.expressive => expressive,
    TodoFocusMotionScheme.standard => standard,
  };

  final FocusSpringSpec fast;
  final FocusSpringSpec def;
  final FocusSpringSpec slow;
  final FocusSpringSpec ef;
  final FocusSpringSpec efSlow;

  /// 将弹簧近似为用于隐式动画组件的固定时长曲线与对应自然收敛时长。
  static ({Curve curve, Duration duration}) sampled(FocusSpringSpec spec) {
    final key = (spec.zeta, spec.stiffness);
    return _sampledCache.putIfAbsent(key, () => _buildSampled(spec));
  }

  static final Map<(double, double), ({Curve curve, Duration duration})>
  _sampledCache = <(double, double), ({Curve curve, Duration duration})>{};

  static ({Curve curve, Duration duration}) _buildSampled(
    FocusSpringSpec spec,
  ) {
    final c = 2 * spec.zeta * math.sqrt(spec.stiffness);
    const dt = 1 / 1000.0;
    var x = 0.0;
    var v = 0.0;
    var t = 0.0;
    final xs = <double>[0.0];
    while (t < 2.5) {
      final acc = -spec.stiffness * (x - 1) - c * v;
      v += acc * dt;
      x += v * dt;
      t += dt;
      xs.add(x);
      if (t > 0.05 && (x - 1).abs() < 0.002 && v.abs() < 0.02) break;
    }
    const n = 48;
    final samples = List<double>.generate(n + 1, (int i) {
      if (i == 0) return 0.0;
      if (i == n) return 1.0;
      final idx = (i / n * (xs.length - 1)).round();
      return xs[idx];
    });
    return (
      curve: _SampledSpringCurve(samples),
      duration: Duration(microseconds: (t * 1000000).round()),
    );
  }
}

class _SampledSpringCurve extends Curve {
  const _SampledSpringCurve(this.samples);

  final List<double> samples;

  @override
  double transformInternal(double t) {
    final scaled = t * (samples.length - 1);
    final i = scaled.floor().clamp(0, samples.length - 2);
    final frac = scaled - i;
    return samples[i] + (samples[i + 1] - samples[i]) * frac;
  }
}

/// 240Hz 子步进一维物理弹簧（供表盘、刻度、豆子、图标形变、背景浮游等每帧推进）。
class FocusSpring {
  FocusSpring(this.x, [FocusSpringSpec? spec])
    : t = x,
      _z = (spec ?? FocusMotionSpec.expressive.def).zeta,
      _k = (spec ?? FocusMotionSpec.expressive.def).stiffness;

  double x;
  double v = 0;
  double t;
  double _z;
  double _k;

  bool get isSettled => x == t && v == 0;

  FocusSpring spec(FocusSpringSpec s) {
    _z = s.zeta;
    _k = s.stiffness;
    return this;
  }

  FocusSpring to(double target) {
    t = target;
    return this;
  }

  FocusSpring snap(double value) {
    x = value;
    t = value;
    v = 0;
    return this;
  }

  FocusSpring kick(double velocity) {
    v += velocity;
    return this;
  }

  double step(double dt, {bool reduceMotion = false}) {
    if (reduceMotion) {
      x = t;
      v = 0;
      return x;
    }
    if (x == t && v == 0) return x;
    final c = 2 * _z * math.sqrt(_k);
    final n = math.max(1, (dt * 240).ceil());
    final hdt = dt / n;
    for (var i = 0; i < n; i++) {
      final acc = -_k * (x - t) - c * v;
      v += acc * hdt;
      x += v * hdt;
    }
    if ((x - t).abs() < 1e-4 && v.abs() < 1e-3) {
      x = t;
      v = 0;
    }
    return x;
  }
}
