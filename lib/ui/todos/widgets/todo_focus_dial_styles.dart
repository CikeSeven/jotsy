import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../app/theme/app_fonts.dart';
import '../models/todo_focus_settings.dart';
import '../viewmodels/todo_focus_motion.dart';
import '../viewmodels/todo_focus_palette.dart';
import 'todo_focus_shapes.dart';

const double _tau = math.pi * 2;

/// 表盘当前帧的绘制输入参数。
class FocusDialDrawState {
  const FocusDialDrawState({
    required this.frac,
    required this.amp,
    required this.phase,
    required this.lt,
    required this.waveMul,
    required this.isIdle,
    required this.isRunning,
    required this.elapsedSec,
    required this.remainSec,
    required this.planMin,
    this.ticks,
    this.beads,
  });

  final double frac;
  final double amp;
  final double phase;
  final double lt;
  final double waveMul;
  final bool isIdle;
  final bool isRunning;
  final double elapsedSec;
  final double remainSec;
  final double planMin;
  final List<FocusSpring>? ticks;
  final List<FocusSpring>? beads;
}

/// 单颗分钟豆的圆心与半径。
class FocusBeadPos {
  const FocusBeadPos(this.x, this.y, this.r);

  final double x;
  final double y;
  final double r;
}

/// 六种表盘画法（波纹、液面、刻度、扇面、分钟豆、极简）的纯绘制集合。
///
/// 坐标系：`0..S` 为表盘本体，调用方应平移 `(0.08*S, 0.08*S)` 后绘制，使四周
/// 各留 8% 给波峰、刻度、豆子与微粒子。
abstract final class TodoFocusDialStyles {
  static double _hash(int k) {
    final x = math.sin(k * 12.9898 + 4.1) * 43758.5453;
    return x - x.floorToDouble();
  }

  static bool usesCoverDigits(TodoFocusDialStyle style) =>
      style == TodoFocusDialStyle.liquid || style == TodoFocusDialStyle.sector;

  static int beadRings(int n) => n <= 36 ? 1 : 2;

  static List<FocusBeadPos> beadLayout(int n, double s) {
    final count = math.max(1, n);
    final rings = beadRings(count);
    final radii = <double>[
      for (var k = 0; k < rings; k++) s * (0.45 - k * 0.085),
    ];
    final totalR = radii.fold<double>(0, (double a, double b) => a + b);
    final counts = radii
        .map((double r) => (count * r / totalR).round())
        .toList();
    counts[counts.length - 1] +=
        count - counts.fold<int>(0, (int a, int b) => a + b);
    final out = <FocusBeadPos>[];
    for (var k = 0; k < radii.length; k++) {
      final rr = radii[k];
      final c = math.max(1, counts[k]);
      final br = math.min(s * 0.03, _tau * rr / c * 0.34);
      for (var i = 0; i < c; i++) {
        final a = -math.pi / 2 + _tau * i / c;
        out.add(
          FocusBeadPos(s / 2 + rr * math.cos(a), s / 2 + rr * math.sin(a), br),
        );
      }
    }
    return out;
  }

  /// 每种表盘样式的容器基础半径。
  static double containerRadius(
    TodoFocusDialStyle style,
    double s,
    double planMin,
  ) => switch (style) {
    TodoFocusDialStyle.wave => s * 0.355,
    TodoFocusDialStyle.liquid => s * 0.47,
    TodoFocusDialStyle.ticks => s * 0.335,
    TodoFocusDialStyle.sector => s * 0.47,
    TodoFocusDialStyle.beads =>
      s * (beadRings(planMin.round()) == 1 ? 0.33 : 0.245),
    TodoFocusDialStyle.minimal => s * 0.40,
  };

  /// 每种表盘样式的容器底色。
  static Color containerFill(TodoFocusDialStyle style, TodoFocusColors c) =>
      switch (style) {
        TodoFocusDialStyle.ticks || TodoFocusDialStyle.beads => c.surfHigh,
        _ => c.actC,
      };

  /// 绘制指定表盘样式的进度层；若需要反色覆盖数字（液面 / 扇面），返回表盘坐标系下的裁剪 [Path]。
  static Path? drawLayer({
    required Canvas canvas,
    required TodoFocusDialStyle style,
    required double s,
    required FocusDialDrawState st,
    required TodoFocusColors c,
    required double alpha,
    required Path shapePath,
    required double radius,
  }) => switch (style) {
    TodoFocusDialStyle.wave => _drawWave(canvas, s, st, c, alpha),
    TodoFocusDialStyle.liquid => _drawLiquid(
      canvas,
      s,
      st,
      c,
      alpha,
      shapePath,
      radius,
    ),
    TodoFocusDialStyle.ticks => _drawTicks(canvas, s, st, c, alpha),
    TodoFocusDialStyle.sector => _drawSector(
      canvas,
      s,
      st,
      c,
      alpha,
      shapePath,
    ),
    TodoFocusDialStyle.beads => _drawBeads(canvas, s, st, c, alpha),
    TodoFocusDialStyle.minimal => _drawMinimal(canvas, s, st, c, alpha),
  };

  static Color _withAlpha(Color color, double a) =>
      color.withValues(alpha: (color.a * a).clamp(0.0, 1.0));

  static Path? _drawWave(
    Canvas canvas,
    double s,
    FocusDialDrawState st,
    TodoFocusColors c,
    double alpha,
  ) {
    final cx = s / 2;
    final cy = s / 2;
    final rr = s * 0.465;
    final lw = s * 0.026;
    final f = math.max(0.0, st.frac);
    final f1 = math.min(1.0, f);
    const start = -math.pi / 2;
    final gap = lw * 1.5 / rr;
    final end = start + _tau * f1;
    final rect = Rect.fromCircle(center: Offset(cx, cy), radius: rr);

    if (f1 < 0.999) {
      final ts = f1 > 0.004 ? end + gap : start + gap * 0.5;
      final te = start + _tau - gap;
      if (te > ts) {
        canvas.drawArc(
          rect,
          ts,
          te - ts,
          false,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeWidth = lw
            ..color = _withAlpha(c.track, alpha),
        );
      }
      canvas.drawCircle(
        Offset(cx + rr * math.cos(te), cy + rr * math.sin(te)),
        lw * 0.28,
        Paint()..color = _withAlpha(c.act, alpha),
      );
    }

    if (f1 > 0.004) {
      final len = _tau * f1;
      final arcLen = len * rr;
      final amp = s * 0.012 * st.amp * st.waveMul;
      final waves = math.max(6, (_tau * rr / (s * 0.09)).round());
      final steps = math.max(12, (arcLen / 1.5).ceil());
      final ramp = s * 0.07;
      final path = Path();
      for (var i = 0; i <= steps; i++) {
        final u = i / steps;
        final dist = u * arcLen;
        final env = math
            .min(1.0, math.min(dist / ramp, (arcLen - dist) / ramp))
            .clamp(0.0, 1.0);
        final ang = start + len * u;
        final r = rr + amp * env * math.sin(waves * (ang - start) - st.phase);
        final x = cx + r * math.cos(ang);
        final y = cy + r * math.sin(ang);
        if (i == 0) {
          path.moveTo(x, y);
        } else {
          path.lineTo(x, y);
        }
      }
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = lw
          ..color = _withAlpha(c.act, alpha),
      );
    }

    if (f > 1.001) {
      // 超过 60 分钟时在内侧画第二圈弧。
      final innerR = rr - lw * 1.7;
      canvas.drawArc(
        Rect.fromCircle(center: Offset(cx, cy), radius: innerR),
        start,
        _tau * math.min(1.0, f - 1),
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = lw * 0.55
          ..color = _withAlpha(c.act, alpha),
      );
    }
    return null;
  }

  static Path? _drawLiquid(
    Canvas canvas,
    double s,
    FocusDialDrawState st,
    TodoFocusColors c,
    double alpha,
    Path shapePath,
    double radius,
  ) {
    final f = st.frac.clamp(0.0, 1.0);
    final top = s / 2 - radius;
    final bot = s / 2 + radius;
    final level = bot - (bot - top) * f;
    final t = st.lt;
    final amp =
        s *
        0.024 *
        st.waveMul *
        math.max(st.amp, 0.06) *
        (0.35 + 0.65 * math.sin(math.pi * f.clamp(0.04, 0.96)));

    double yb(double x) =>
        level + amp * 0.8 * math.sin(x / s * _tau * 1.6 + t * 1.25 + 1.3);
    double yf(double x) =>
        level +
        amp * math.sin(x / s * _tau * 1.15 - t * 1.7) +
        amp * 0.35 * math.sin(x / s * _tau * 2.9 + t * 2.3);

    Path buildWavePoly(double Function(double) fy, int segs) {
      final p = Path()..moveTo(0, s * 1.1);
      for (var i = 0; i <= segs; i++) {
        final x = i / segs * s;
        p.lineTo(x, fy(x));
      }
      p
        ..lineTo(s, s * 1.1)
        ..close();
      return p;
    }

    final backPoly = buildWavePoly(yb, 40);
    final frontPoly = buildWavePoly(yf, 40);

    canvas.save();
    canvas.clipPath(shapePath);
    canvas.drawPath(backPoly, Paint()..color = _withAlpha(c.act, alpha * 0.38));
    canvas.drawPath(frontPoly, Paint()..color = _withAlpha(c.act, alpha));
    // 液面下缓缓上浮的 6 颗气泡
    for (var k = 0; k < 6; k++) {
      final cyc = 3.2 + k * 0.7;
      final u = (t / cyc + _hash(k + 9)) % 1.0;
      final x = s / 2 + (_hash(k) - 0.5) * radius * 1.2;
      final y = bot - u * (bot - level);
      if (y < level + s * 0.03) continue;
      final r = s * (0.008 + _hash(k + 3) * 0.008);
      canvas.drawCircle(
        Offset(x + math.sin(t * 2 + k) * 3, y),
        r,
        Paint()..color = _withAlpha(c.onAct, alpha * 0.22 * (1 - u * 0.6)),
      );
    }
    canvas.restore();

    if (f <= 0.001) return Path();
    return buildWavePoly(yf, 28);
  }

  /// 纯函数计算液面 / 扇面的反色数字裁剪区域（无画布副作用，供 [CustomClipper] 同帧调用）。
  static Path? buildCoverPath({
    required TodoFocusDialStyle style,
    required double s,
    required FocusDialDrawState st,
    required double radius,
  }) {
    final f = st.frac.clamp(0.0, 1.0);
    if (f <= 0.001) return Path();
    if (style == TodoFocusDialStyle.liquid) {
      final top = s / 2 - radius;
      final bot = s / 2 + radius;
      final level = bot - (bot - top) * f;
      final t = st.lt;
      final amp =
          s *
          0.024 *
          st.waveMul *
          math.max(st.amp, 0.06) *
          (0.35 + 0.65 * math.sin(math.pi * f.clamp(0.04, 0.96)));
      double yf(double x) =>
          level +
          amp * math.sin(x / s * _tau * 1.15 - t * 1.7) +
          amp * 0.35 * math.sin(x / s * _tau * 2.9 + t * 2.3);
      final p = Path()..moveTo(0, s * 1.1);
      for (var i = 0; i <= 28; i++) {
        final x = i / 28 * s;
        p.lineTo(x, yf(x));
      }
      return p
        ..lineTo(s, s * 1.1)
        ..close();
    }
    if (style == TodoFocusDialStyle.sector) {
      final cx = s / 2;
      final cy = s / 2;
      const start = -math.pi / 2;
      final cover = Path()..moveTo(cx, cy);
      final segs = math.max(2, (f * 90).ceil());
      for (var i = 0; i <= segs; i++) {
        final ang = start + _tau * f * i / segs;
        cover.lineTo(
          cx + s * 0.8 * math.cos(ang),
          cy + s * 0.8 * math.sin(ang),
        );
      }
      return cover..close();
    }
    return null;
  }

  static Path? _drawTicks(
    Canvas canvas,
    double s,
    FocusDialDrawState st,
    TodoFocusColors c,
    double alpha,
  ) {
    final cx = s / 2;
    final cy = s / 2;
    final ro = s * 0.485;
    final f = st.frac.clamp(0.0, 1.0);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    for (var i = 0; i < 60; i++) {
      final major = i % 5 == 0;
      final rawOn = st.ticks != null
          ? st.ticks![i].x
          : ((i + 0.5) / 60 < f ? 1.0 : 0.0);
      final on = rawOn.clamp(-0.15, 1.35);
      final ang = -math.pi / 2 + _tau * i / 60;
      final w = s * (major ? 0.017 : 0.011);
      final len = math.max(
        0.0,
        s * 0.001 + (s * (major ? 0.085 : 0.058) - s * 0.001) * on,
      );
      paint
        ..strokeWidth = w
        ..color = _withAlpha(on > 0.5 ? c.act : c.outlineV, alpha);
      final cosA = math.cos(ang);
      final sinA = math.sin(ang);
      final r0 = ro - w / 2;
      final r1 = r0 - len;
      canvas.drawLine(
        Offset(cx + cosA * r0, cy + sinA * r0),
        Offset(cx + cosA * r1, cy + sinA * r1),
        paint,
      );
    }

    if (st.isRunning) {
      // 秒珠：一分钟绕内圈一圈
      final ang = -math.pi / 2 + _tau * ((st.elapsedSec % 60) / 60);
      final rb = s * 0.366;
      canvas.drawCircle(
        Offset(cx + rb * math.cos(ang), cy + rb * math.sin(ang)),
        s * 0.014,
        Paint()..color = _withAlpha(c.act, alpha),
      );
    }
    return null;
  }

  static Path? _drawSector(
    Canvas canvas,
    double s,
    FocusDialDrawState st,
    TodoFocusColors c,
    double alpha,
    Path shapePath,
  ) {
    final cx = s / 2;
    final cy = s / 2;
    final f = st.frac.clamp(0.0, 1.0);
    const start = -math.pi / 2;
    final sweep = _tau * f;
    final end = start + sweep;

    canvas.save();
    canvas.clipPath(shapePath);
    if (f > 0.001) {
      final wedge = Path()
        ..moveTo(cx, cy)
        ..arcTo(
          Rect.fromCircle(center: Offset(cx, cy), radius: s),
          start,
          sweep >= _tau - 1e-4 ? _tau - 1e-4 : sweep,
          false,
        )
        ..close();
      canvas.drawPath(wedge, Paint()..color = _withAlpha(c.act, alpha));
      canvas.drawLine(
        Offset(cx + s * 0.05 * math.cos(end), cy + s * 0.05 * math.sin(end)),
        Offset(cx + s * math.cos(end), cy + s * math.sin(end)),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = s * 0.008
          ..color = _withAlpha(c.onAct, alpha * 0.40),
      );
    }
    canvas.restore();

    if (f <= 0.001) return Path();
    final cover = Path()..moveTo(cx, cy);
    final segs = math.max(2, (f * 90).ceil());
    for (var i = 0; i <= segs; i++) {
      final ang = start + _tau * f * i / segs;
      cover.lineTo(cx + s * 0.8 * math.cos(ang), cy + s * 0.8 * math.sin(ang));
    }
    return cover..close();
  }

  static Path? _drawBeads(
    Canvas canvas,
    double s,
    FocusDialDrawState st,
    TodoFocusColors c,
    double alpha,
  ) {
    final n = math.max(1, st.planMin.round());
    final lay = beadLayout(n, s);
    final m = st.isIdle ? n.toDouble() : st.remainSec / 60.0;
    final full = m.floor();
    final part = m - full;

    for (var i = 0; i < lay.length; i++) {
      final b = lay[i];
      if (i == full && st.isRunning && part > 0.001) {
        canvas.drawCircle(
          Offset(b.x, b.y),
          b.r,
          Paint()..color = _withAlpha(c.track, alpha),
        );
        canvas.drawCircle(
          Offset(b.x, b.y),
          b.r * math.sqrt(part),
          Paint()..color = _withAlpha(c.act, alpha),
        );
        continue;
      }
      final springVal = st.beads != null && i < st.beads!.length
          ? st.beads![i].x
          : (i < full ? 1.0 : 0.0);
      final r = math.max(0.5, b.r * (0.3 + 0.7 * springVal.clamp(0.0, 1.5)));
      canvas.drawCircle(
        Offset(b.x, b.y),
        r,
        Paint()
          ..color = _withAlpha(springVal > 0.5 ? c.act : c.outlineV, alpha),
      );
    }
    return null;
  }

  static Path? _drawMinimal(
    Canvas canvas,
    double s,
    FocusDialDrawState st,
    TodoFocusColors c,
    double alpha,
  ) {
    final y = s;
    final x0 = s * 0.18;
    final x1 = s * 0.82;
    final f = st.frac.clamp(0.0, 1.0);
    final lw = s * 0.022;
    final xe = x0 + (x1 - x0) * f;
    final gap = lw * 1.6;

    if (f < 0.999) {
      final xs = f > 0.004 ? xe + gap : x0;
      if (x1 > xs) {
        canvas.drawLine(
          Offset(xs, y),
          Offset(x1, y),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeWidth = lw
            ..color = _withAlpha(c.track, alpha),
        );
      }
      canvas.drawCircle(
        Offset(x1, y),
        lw * 0.28,
        Paint()..color = _withAlpha(c.act, alpha),
      );
    }

    if (f > 0.004) {
      final len = xe - x0;
      final amp = s * 0.012 * st.amp * st.waveMul;
      final k = _tau / (s * 0.09);
      final ramp = s * 0.06;
      final steps = math.max(8, (len / 1.5).ceil());
      final path = Path();
      for (var i = 0; i <= steps; i++) {
        final dist = i / steps * len;
        final env = math
            .min(1.0, math.min(dist / ramp, (len - dist) / ramp))
            .clamp(0.0, 1.0);
        final yy = y + amp * env * math.sin(k * dist - st.phase);
        if (i == 0) {
          path.moveTo(x0 + dist, yy);
        } else {
          path.lineTo(x0 + dist, yy);
        }
      }
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = lw
          ..color = _withAlpha(c.act, alpha),
      );
    }
    return null;
  }
}

/// 自定义面板内“主题预设”与“表盘样式”共用的实时动态小样画布。
class FocusDialMiniPainter extends CustomPainter {
  FocusDialMiniPainter({
    required this.clock,
    required this.style,
    required this.shape,
    required this.colors,
    this.seedOffset = 0,
    this.previewText,
    this.previewWeight = 600,
    this.fallbackFontFamily,
  }) : super(repaint: clock);

  final ValueNotifier<double> clock;
  final TodoFocusDialStyle style;
  final TodoFocusShape shape;
  final TodoFocusColors colors;
  final double seedOffset;
  final String? previewText;
  final int previewWeight;
  final String? fallbackFontFamily;

  @override
  void paint(Canvas canvas, Size size) {
    final t = clock.value;
    final s = size.shortestSide / 1.16;
    canvas.save();
    canvas.translate(s * 0.08, s * 0.08);
    final frac = 0.6 + 0.2 * math.sin(t * 0.55 + seedOffset);
    final st = FocusDialDrawState(
      frac: frac,
      amp: 1.0,
      phase: t * _tau / 4.2,
      lt: t,
      waveMul: 1.3,
      isIdle: false,
      isRunning: true,
      elapsedSec: t * 9,
      remainSec: frac * 25 * 60,
      planMin: 25,
    );
    final r = TodoFocusDialStyles.containerRadius(style, s, 25);
    final radii = TodoFocusShapes.radiiOf(shape);
    final path = TodoFocusShapes.buildPath(
      radii,
      cx: s / 2,
      cy: s / 2,
      radius: r,
      rotation: t * _tau / 40,
      step: 2,
    );
    canvas.drawPath(
      path,
      Paint()..color = TodoFocusDialStyles.containerFill(style, colors),
    );
    TodoFocusDialStyles.drawLayer(
      canvas: canvas,
      style: style,
      s: s,
      st: st,
      c: colors,
      alpha: 1,
      shapePath: path,
      radius: r,
    );
    final text = previewText;
    if (text != null) {
      final textColor =
          style == TodoFocusDialStyle.ticks || style == TodoFocusDialStyle.beads
          ? colors.onSurface
          : colors.onActC;
      final tp = TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(
            fontFamily: kFocusDigitsFontFamily,
            fontFamilyFallback: fallbackFontFamily == null
                ? null
                : <String>[fallbackFontFamily!],
            fontSize: s * (style == TodoFocusDialStyle.minimal ? 0.30 : 0.24),
            color: textColor,
            fontVariations: <FontVariation>[
              FontVariation('wght', previewWeight.toDouble()),
              const FontVariation('opsz', 48),
            ],
          ),
        ),
        textDirection: TextDirection.ltr,
      );
      try {
        tp.layout();
        tp.paint(
          canvas,
          Offset((s - tp.width) / 2, (s - tp.height) / 2 + s * 0.01),
        );
      } finally {
        tp.dispose();
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(FocusDialMiniPainter old) =>
      old.style != style ||
      old.shape != shape ||
      old.colors != colors ||
      old.previewText != previewText ||
      old.previewWeight != previewWeight;
}

/// 形状选择器 6×3 网格里单枚形状的小样画布（选中态慢速旋转）。
class FocusShapeMiniPainter extends CustomPainter {
  FocusShapeMiniPainter({
    required this.clock,
    required this.shape,
    required this.selected,
    required this.color,
  }) : super(repaint: selected ? clock : null);

  final ValueNotifier<double> clock;
  final TodoFocusShape shape;
  final bool selected;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide;
    final path = TodoFocusShapes.buildPath(
      TodoFocusShapes.radiiOf(shape),
      cx: size.width / 2,
      cy: size.height / 2,
      radius: s * 0.46,
      rotation: selected ? clock.value * _tau / 10 : 0,
      step: 2,
    );
    canvas.drawPath(
      path,
      Paint()..color = color.withValues(alpha: selected ? 1.0 : 0.55),
    );
  }

  @override
  bool shouldRepaint(FocusShapeMiniPainter old) =>
      old.shape != shape || old.selected != selected || old.color != color;
}
