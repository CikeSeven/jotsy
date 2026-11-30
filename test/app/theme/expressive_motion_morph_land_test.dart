import 'package:flutter/animation.dart';
import 'package:flutter/physics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/app/theme/expressive_motion.dart';

// 新建日记整页收回的曲线：收进小控件（新建按钮、草稿箱角标）要带着速度
// 利落地落进去，不能在终点前慢慢挪；收向卡片照旧平稳。

const _steps = 2000;

/// 曲线在 [t] 处的斜率（相对平均速度的倍数）。
double _slope(Curve curve, double t) {
  const h = 1 / _steps;
  final a = (t - h).clamp(0.0, 1.0);
  final b = t.clamp(0.0, 1.0);
  return (curve.transform(b) - curve.transform(a)) / (b - a);
}

/// 曲线走完前 [fraction] 的进度之后，剩下的时间（占总时长的比例）。
double _timeLeftAfter(Curve curve, double fraction) {
  for (var i = 0; i <= _steps; i++) {
    final t = i / _steps;
    if (curve.transform(t) >= fraction) return 1 - t;
  }
  return 0;
}

Duration _scale(Duration total, double ratio) =>
    Duration(microseconds: (total.inMicroseconds * ratio).round());

void main() {
  const anchor = ExpressiveMotion.morphLandAnchorCurve;
  const card = ExpressiveMotion.morphLandCurve;

  test('anchor landing starts on the page and ends on the control', () {
    expect(anchor.transform(0), 0);
    expect(anchor.transform(1), 1);
  });

  test('anchor landing never moves backwards or past the control', () {
    var previous = 0.0;
    for (var i = 1; i <= _steps; i++) {
      final value = anchor.transform(i / _steps);
      expect(value, greaterThanOrEqualTo(previous), reason: 't ${i / _steps}');
      expect(value, lessThanOrEqualTo(1), reason: 't ${i / _steps}');
      previous = value;
    }
  });

  test('anchor landing leaves from rest instead of jumping', () {
    expect(_slope(anchor, 1 / _steps), lessThan(0.05));
  });

  test('anchor landing still carries most of its speed into the control', () {
    // 收向卡片到终点只剩平均速度四成；收进小控件要留八成左右。
    expect(_slope(card, 1), lessThan(0.5));
    expect(_slope(anchor, 1), greaterThan(0.75));
  });

  test('the last stretch into a control is much shorter than into a card', () {
    // 最后两成进度（容器只比控件大一两倍的那一段）：原先约 110ms。
    final anchorTail = _scale(
      ExpressiveMotion.morphLandAnchor,
      _timeLeftAfter(anchor, 0.8),
    );
    final cardTail = _scale(
      ExpressiveMotion.morphLand,
      _timeLeftAfter(card, 0.8),
    );
    expect(anchorTail, lessThan(const Duration(milliseconds: 75)));
    expect(
      cardTail - anchorTail,
      greaterThan(const Duration(milliseconds: 35)),
    );
    expect(
      ExpressiveMotion.morphLandAnchor,
      lessThan(ExpressiveMotion.morphLand),
    );
  });

  test('the kick squashes the control by exactly the asked amount', () {
    for (final spring in <SpringDescription>[
      ExpressiveMotion.morphLandBounce,
      ExpressiveMotion.morphLandAnchorBounce,
    ]) {
      for (final squash in <double>[0.1, 0.24]) {
        final simulation = SpringSimulation(
          spring,
          1,
          1,
          ExpressiveMotion.morphLandKick(squash, spring: spring),
        );
        var lowest = 1.0;
        for (var ms = 0; ms <= 400; ms++) {
          final x = simulation.x(ms / 1000);
          if (x < lowest) lowest = x;
        }
        expect(lowest, closeTo(1 - squash, 2e-3), reason: '$spring $squash');
      }
    }
  });

  test('the control catches the page faster than a card does', () {
    // 压到最扁所用的时间：回弹越硬越快，小控件的回弹要更利落。
    Duration deepest(SpringDescription spring) {
      final simulation = SpringSimulation(
        spring,
        1,
        1,
        ExpressiveMotion.morphLandKick(0.1, spring: spring),
      );
      var lowest = 1.0;
      var at = 0;
      for (var ms = 0; ms <= 400; ms++) {
        final x = simulation.x(ms / 1000);
        if (x < lowest) {
          lowest = x;
          at = ms;
        }
      }
      return Duration(milliseconds: at);
    }

    expect(
      deepest(ExpressiveMotion.morphLandAnchorBounce),
      lessThan(deepest(ExpressiveMotion.morphLandBounce)),
    );
  });
}
