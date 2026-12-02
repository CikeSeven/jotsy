import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../models/todo_focus_settings.dart';
import '../viewmodels/todo_focus_motion.dart';
import '../viewmodels/todo_focus_palette.dart';
import 'todo_focus_dial_styles.dart';
import 'todo_focus_shapes.dart';

const double _tau = math.pi * 2;

/// 表盘当前所处的宏观阶段。
enum FocusDialMode { idle, run, ended }

/// 表盘每帧需要的动态输入快照。
class FocusDialInput {
  const FocusDialInput({
    required this.mode,
    required this.paused,
    required this.frac,
    required this.remainSec,
    required this.elapsedSec,
    required this.planMin,
    required this.breath,
    required this.waveMul,
    required this.spinMul,
  });

  final FocusDialMode mode;
  final bool paused;
  final double frac;
  final double remainSec;
  final double elapsedSec;
  final double planMin;
  final double breath;
  final double waveMul;
  final double spinMul;
}

class _DialSpark {
  _DialSpark({
    required this.x,
    required this.y,
    required this.vx,
    required this.vy,
    required this.maxLife,
    required this.r,
  });

  double x;
  double y;
  double vx;
  double vy;
  final double maxLife;
  final double r;
  double life = 0;
}

/// 专注表盘连续物理状态引擎（对应原型 `DialView`）：所有连续量由物理弹簧推进，
/// 只触发 [CustomPainter] 与反色数字裁剪器重绘，不逐帧重建子树。
class TodoFocusDialEngine extends ChangeNotifier {
  TodoFocusDialEngine({
    required TodoFocusDialStyle initialStyle,
    required TodoFocusShape initialShape,
    required double initialFrac,
  }) : _style = initialStyle,
       _morph = FocusShapeMorph(initialShape),
       _mix = FocusSpring(1, FocusMotionSpec.expressive.ef),
       _frac = FocusSpring(initialFrac, FocusMotionSpec.expressive.ef),
       _amp = FocusSpring(0),
       _badge = FocusSpring(0),
       _scale = FocusSpring(1, FocusMotionSpec.expressive.fast),
       _rotKick = FocusSpring(0),
       _spin = FocusSpring(0, FocusMotionSpec.expressive.slow),
       _ticks = List<FocusSpring>.generate(
         60,
         (_) => FocusSpring(0, FocusMotionSpec.expressive.fast),
       );

  TodoFocusDialStyle _style;
  TodoFocusDialStyle? _prevStyle;
  final FocusShapeMorph _morph;
  final FocusSpring _mix;
  final FocusSpring _frac;
  final FocusSpring _amp;
  final FocusSpring _badge;
  final FocusSpring _scale;
  final FocusSpring _rotKick;
  final FocusSpring _spin;

  double _orbit = 0;
  double _phase = 0;
  double _lt = 0;
  double _t = 0;
  double _lastSize = 300;
  final List<FocusSpring> _ticks;
  final Int8List _tickWant = Int8List(60)..fillRange(0, 60, -1);
  final Float64List _tickAt = Float64List(60);
  final List<FocusSpring> _beads = <FocusSpring>[];
  final List<int> _beadWant = <int>[];
  final List<_DialSpark> _parts = <_DialSpark>[];
  final math.Random _rng = math.Random();

  FocusDialInput? _lastInput;

  TodoFocusDialStyle get style => _style;
  TodoFocusDialStyle? get prevStyle => _prevStyle;
  double get mix => _mix.x;
  double get badge => _badge.x;
  double get rotation => _orbit + _rotKick.x;
  Float32List get currentRadii => _morph.cur;

  /// 无副作用地计算当前帧液面 / 扇面的反色数字裁剪路径（供 [CustomClipper] 直接读取）。
  Path? buildCoverPath(double s) {
    final inp = _lastInput;
    if (inp == null ||
        !TodoFocusDialStyles.usesCoverDigits(_style) ||
        _badge.x >= 0.5) {
      return null;
    }
    final baseR = TodoFocusDialStyles.containerRadius(_style, s, inp.planMin);
    final r =
        (baseR + (s * 0.47 - baseR) * _badge.x.clamp(0.0, 1.2)) *
        _scale.x *
        (1 + 0.045 * inp.breath);
    return TodoFocusDialStyles.buildCoverPath(
      style: _style,
      s: s,
      st: _drawState(inp),
      radius: r,
    );
  }

  void setStyle(TodoFocusDialStyle next, FocusMotionSpec motion) {
    if (next == _style) return;
    _prevStyle = _style;
    _style = next;
    _mix
      ..spec(motion.ef)
      ..snap(0)
      ..to(1);
    notifyListeners();
  }

  void setShape(TodoFocusShape next, FocusMotionSpec motion) {
    if (_morph.set(next, motion.def)) {
      _rotKick
        ..spec(motion.def)
        ..x -= _tau / 14;
      notifyListeners();
    }
  }

  void pulse(FocusMotionSpec motion, {double strength = 1.0}) {
    _scale
      ..spec(motion.fast)
      ..kick(-2.4 * strength);
    notifyListeners();
  }

  /// 推进一帧；返回是否有视觉变化需要继续保持动画。
  void step(
    double dt, {
    required FocusDialInput input,
    required FocusMotionSpec motion,
    required bool reduceMotion,
    required double dialSize,
  }) {
    _lastSize = dialSize > 0 ? dialSize : _lastSize;
    _lastInput = input;
    final running = input.mode == FocusDialMode.run && !input.paused;
    _amp.spec(motion.def).to(running ? 1 : 0);
    _badge.spec(motion.def).to(input.mode == FocusDialMode.ended ? 1 : 0);
    final spinTarget = reduceMotion
        ? 0.0
        : (running ? 1.0 : (input.mode == FocusDialMode.idle ? 0.22 : 0.0)) *
              input.spinMul;
    _spin.spec(motion.slow).to(spinTarget);
    _frac.spec(motion.ef).to(input.frac);

    _amp.step(dt, reduceMotion: reduceMotion);
    _badge.step(dt, reduceMotion: reduceMotion);
    _spin.step(dt, reduceMotion: reduceMotion);
    _frac.step(dt, reduceMotion: reduceMotion);
    _scale.step(dt, reduceMotion: reduceMotion);
    _rotKick.step(dt, reduceMotion: reduceMotion);
    _mix.step(dt, reduceMotion: reduceMotion);

    _orbit = (_orbit + _spin.x * dt * _tau / 48) % _tau;
    if (!reduceMotion) {
      _phase += dt * _tau / 4.2 * _amp.x;
      _lt += dt * (0.12 + 0.88 * _amp.x);
    }
    _t += dt;

    bool uses(TodoFocusDialStyle id) =>
        _style == id || (_prevStyle == id && _mix.x < 1);
    if (uses(TodoFocusDialStyle.ticks)) {
      _stepTicks(dt, input, motion, reduceMotion);
    }
    if (uses(TodoFocusDialStyle.beads)) {
      _stepBeads(dt, input, motion, reduceMotion);
    }
    _morph.step(dt, reduceMotion: reduceMotion);
    _stepParts(dt);
    notifyListeners();
  }

  void _stepTicks(
    double dt,
    FocusDialInput inp,
    FocusMotionSpec motion,
    bool reduceMotion,
  ) {
    final ft = inp.frac.clamp(0.0, 1.0);
    var batch = 0;
    for (var i = 0; i < 60; i++) {
      final want = (i + 0.5) / 60 < ft ? 1 : 0;
      if (want != _tickWant[i]) {
        final first = _tickWant[i] == -1;
        _tickWant[i] = want;
        _tickAt[i] = _t + (first ? 0 : batch++ * 0.012);
        if (first) _ticks[i].snap(want.toDouble());
      }
      final s = _ticks[i];
      if (_t >= _tickAt[i] && s.t != want.toDouble()) {
        s.spec(motion.fast).to(want.toDouble());
        if (want == 0) s.kick(5);
      }
      s.step(dt, reduceMotion: reduceMotion);
    }
  }

  void _stepBeads(
    double dt,
    FocusDialInput inp,
    FocusMotionSpec motion,
    bool reduceMotion,
  ) {
    final n = math.max(1, inp.planMin.round());
    while (_beads.length < n) {
      _beads.add(FocusSpring(0, motion.fast));
      _beadWant.add(-1);
    }
    final m = inp.mode == FocusDialMode.idle
        ? n.toDouble()
        : inp.remainSec / 60.0;
    final full = m.floor();
    final lay = TodoFocusDialStyles.beadLayout(n, _lastSize);
    for (var i = 0; i < n; i++) {
      final want = i <= full && (i < full || inp.mode == FocusDialMode.run)
          ? 1
          : 0;
      final s = _beads[i];
      if (want != _beadWant[i]) {
        final first = _beadWant[i] == -1;
        _beadWant[i] = want;
        if (first && inp.mode != FocusDialMode.run) s.snap(0);
        s.spec(motion.fast).to(want.toDouble());
        if (!first && want == 0) {
          s.kick(7);
          if (i < lay.length && !reduceMotion) {
            _spawnSpark(lay[i].x, lay[i].y, 5);
          }
        }
      }
      s.step(dt, reduceMotion: reduceMotion);
    }
  }

  void _spawnSpark(double x, double y, int count) {
    for (var i = 0; i < count; i++) {
      final a = _rng.nextDouble() * _tau;
      final v = _lastSize * (0.25 + _rng.nextDouble() * 0.35);
      _parts.add(
        _DialSpark(
          x: x,
          y: y,
          vx: math.cos(a) * v,
          vy: math.sin(a) * v,
          maxLife: 0.45 + _rng.nextDouble() * 0.3,
          r: _lastSize * 0.007,
        ),
      );
    }
  }

  void _stepParts(double dt) {
    if (_parts.isEmpty) return;
    _parts.removeWhere((_DialSpark p) {
      p.life += dt;
      if (p.life >= p.maxLife) return true;
      p.x += p.vx * dt;
      p.y += p.vy * dt;
      p.vx *= 0.9;
      p.vy *= 0.9;
      return false;
    });
  }

  FocusDialDrawState _drawState(FocusDialInput inp) => FocusDialDrawState(
    frac: _frac.x,
    amp: _amp.x,
    phase: _phase,
    lt: _lt,
    waveMul: inp.waveMul,
    isIdle: inp.mode == FocusDialMode.idle,
    isRunning: inp.mode == FocusDialMode.run,
    elapsedSec: inp.elapsedSec,
    remainSec: inp.remainSec,
    planMin: inp.planMin,
    ticks: _ticks,
    beads: _beads,
  );
}

/// 主表盘画笔：支持 6 种样式交叉淡化、18 种形状弹簧形变、完成态实色徽章过渡与微粒子。
class TodoFocusDialPainter extends CustomPainter {
  TodoFocusDialPainter({required this.engine, required this.colors})
    : super(repaint: engine);

  final TodoFocusDialEngine engine;
  final TodoFocusColors colors;

  @override
  void paint(Canvas canvas, Size size) {
    final inp = engine._lastInput;
    if (inp == null) return;
    final s = size.shortestSide;
    if (s <= 0) return;
    final dx = (size.width - s) / 2;
    final dy = (size.height - s) / 2;
    final needsOffset = dx != 0 || dy != 0;
    if (needsOffset) {
      canvas.save();
      canvas.translate(dx, dy);
    }
    try {
      final b = engine._badge.x;
      final sc = engine._scale.x * (1 + 0.045 * inp.breath);
      final rot = engine.rotation;
      final radii = engine.currentRadii;
      final st = engine._drawState(inp);

      Path paintOne(TodoFocusDialStyle id, double alpha) {
        final baseR = TodoFocusDialStyles.containerRadius(id, s, inp.planMin);
        final targetR = s * 0.47;
        final r = (baseR + (targetR - baseR) * b.clamp(0.0, 1.2)) * sc;
        final path = TodoFocusShapes.buildPath(
          radii,
          cx: s / 2,
          cy: s / 2,
          radius: r,
          rotation: rot,
        );
        final fill = TodoFocusDialStyles.containerFill(id, colors);
        canvas.drawPath(
          path,
          Paint()..color = fill.withValues(alpha: (fill.a * alpha).clamp(0, 1)),
        );
        final layerAlpha = alpha * (1 - b.clamp(0.0, 1.0));
        if (layerAlpha > 0.003) {
          TodoFocusDialStyles.drawLayer(
            canvas: canvas,
            style: id,
            s: s,
            st: st,
            c: colors,
            alpha: layerAlpha,
            shapePath: path,
            radius: r,
          );
        }
        return path;
      }

      if (engine._prevStyle != null && engine._mix.x < 1) {
        paintOne(engine._prevStyle!, (1 - engine._mix.x).clamp(0.0, 1.0));
      }
      final activePath = paintOne(engine._style, engine._mix.x.clamp(0.0, 1.0));

      if (b > 0.002) {
        canvas.drawPath(
          activePath,
          Paint()..color = colors.act.withValues(alpha: b.clamp(0.0, 1.0)),
        );
      }

      for (final p in engine._parts) {
        final u = (p.life / p.maxLife).clamp(0.0, 1.0);
        canvas.drawCircle(
          Offset(p.x, p.y),
          p.r * (1 - u * 0.5),
          Paint()..color = colors.act.withValues(alpha: 1 - u),
        );
      }
    } finally {
      if (needsOffset) {
        canvas.restore();
      }
    }
  }

  @override
  bool shouldRepaint(TodoFocusDialPainter old) =>
      old.engine != engine || old.colors != colors;
}
