import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../../app/theme/expressive_motion.dart';
import '../viewmodels/todo_habit_style.dart';
import 'todo_habit_motion.dart';

/// 打卡的波浪进度环（与设计稿《今天 · 打卡区》《打卡详情》《关键动效分镜》逐项对应）：
///
/// - **进度弹簧**：弧长以物理弹簧（刚度 190 / 阻尼比 0.74）补到新进度，途中波纹
///   相位轻微流动；轨道与波浪两端留出圆头空隙；
/// - **卡片模式（[center] 为 null，如 52dp 今日打卡卡）**：未达成时波浪外环内放
///   强调色图标（无底圆）；达成（[settled]）时轨道与波浪外环淡出消失，只保留放大
///   后的九瓣强调色实体饼干徽章（刚度 320 / 阻尼比 0.48），图标淡出，同时对勾沿
///   笔画从左下描到右上；
/// - **详情模式（[center] 非空，如 216dp 详情大环）**：达成时轨道与波浪外环淡出
///   消失，只保留放大后的十二瓣容器色实体饼干徽章（不遮挡大号数字），且开启
///   [burstOnSettle] 时向外绽放一圈冲击环。
///
/// 减少动画时直接到位，不播放相位流动与冲击环。
class TodoHabitRing extends StatefulWidget {
  const TodoHabitRing({
    super.key,
    required this.fraction,
    required this.settled,
    required this.colors,
    required this.icon,
    this.size = 52,
    this.strokeWidth = 4.5,
    this.center,
    this.waves,
    this.waveAmplitude,
    this.trackGap,
    this.burstOnSettle = false,
    this.showIcon = true,
  });

  /// 0~1。
  final double fraction;
  final bool settled;
  final TodoHabitColors colors;
  final FaIconData icon;
  final double size;
  final double strokeWidth;

  /// 不为 null 时代替图标放在中间（详情大环放数字与状态胶囊）。
  final Widget? center;

  /// 自定义波数、波幅与轨道空隙；为 null 时按尺寸在卡片环与详情环两档间选取。
  final int? waves;
  final double? waveAmplitude;
  final double? trackGap;

  /// 由未达成跨到达成时向外放一圈冲击环（详情页大环使用）。
  final bool burstOnSettle;

  /// 卡片模式下未达成时是否在环心画图标（日历 34dp 迷你环传 false）。
  final bool showIcon;

  @override
  State<TodoHabitRing> createState() => _TodoHabitRingState();
}

class _TodoHabitRingState extends State<TodoHabitRing>
    with TickerProviderStateMixin {
  /// 进度弧（0~1），按物理弹簧驱动。
  late final AnimationController _arc = AnimationController.unbounded(
    vsync: this,
    value: widget.fraction.clamp(0.0, 1.0),
  );

  /// 达成态形变（0 → 1，欠阻尼弹簧略过 1）。
  late final AnimationController _morph = AnimationController.unbounded(
    vsync: this,
    value: widget.settled ? 1.0 : 0.0,
  );

  /// 达成瞬间的冲击环（0 → 1）。
  late final AnimationController _burst = AnimationController(
    vsync: this,
    duration: ExpressiveMotion.habitBurst,
  );

  double _phase = 0;
  double _lastArc = 0;
  double _lastMorph = 0;

  static const Tolerance _tolerance = Tolerance(distance: 8e-4, velocity: 3e-3);

  @override
  void initState() {
    super.initState();
    _lastArc = _arc.value;
    _lastMorph = _morph.value;
    _arc.addListener(_advancePhase);
    _morph.addListener(_advancePhase);
  }

  void _advancePhase() {
    final da = (_arc.value - _lastArc).abs();
    final dm = (_morph.value - _lastMorph).abs();
    _lastArc = _arc.value;
    _lastMorph = _morph.value;
    if (da > 0 || dm > 0) {
      // 仅在弹簧推进期间微调相位，停稳后静止不耗电。
      _phase += (da + dm) * 3.2;
    }
  }

  @override
  void didUpdateWidget(TodoHabitRing oldWidget) {
    super.didUpdateWidget(oldWidget);
    final nextFraction = widget.fraction.clamp(0.0, 1.0);
    if ((oldWidget.fraction - nextFraction).abs() > 1e-4) {
      ExpressiveMotion.springTo(
        context,
        _arc,
        nextFraction,
        spring: ExpressiveMotion.habitSpringProgress,
        tolerance: _tolerance,
      );
    }
    if (oldWidget.settled != widget.settled) {
      ExpressiveMotion.springTo(
        context,
        _morph,
        widget.settled ? 1.0 : 0.0,
        spring: ExpressiveMotion.habitSpringMorph,
        tolerance: _tolerance,
      );
      if (!oldWidget.settled && widget.settled && widget.burstOnSettle) {
        final duration = ExpressiveMotion.duration(
          context,
          ExpressiveMotion.habitBurst,
        );
        if (duration > Duration.zero) {
          _burst
            ..duration = duration
            ..forward(from: 0);
        }
      }
    }
  }

  @override
  void dispose() {
    _arc.dispose();
    _morph.dispose();
    _burst.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isHero = widget.center != null;
    final waves = widget.waves ?? (isHero ? 14 : 8);
    final amplitude =
        widget.waveAmplitude ??
        (isHero ? widget.size * (3.2 / 216) : widget.size * (1.5 / 52));
    final trackGap = widget.trackGap ?? (isHero ? 0.035 : 0.06);

    return SizedBox.square(
      dimension: widget.size,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: <Widget>[
          if (widget.burstOnSettle)
            AnimatedBuilder(
              animation: _burst,
              builder: (BuildContext context, Widget? child) {
                if (!_burst.isAnimating && _burst.value == 0) {
                  return const SizedBox.shrink();
                }
                final t = const Cubic(
                  0.2,
                  0.7,
                  0.2,
                  1.0,
                ).transform(_burst.value);
                final scale = 0.8 + 0.62 * t;
                final opacity = (0.9 * (1.0 - t)).clamp(0.0, 1.0);
                return IgnorePointer(
                  child: Transform.scale(
                    scale: scale,
                    child: Container(
                      width: widget.size,
                      height: widget.size,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: widget.colors.accent.withValues(
                            alpha: opacity,
                          ),
                          width: 3,
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          AnimatedBuilder(
            animation: Listenable.merge(<Listenable>[_arc, _morph]),
            builder: (BuildContext context, Widget? child) {
              final p = _arc.value.clamp(0.0, 1.0);
              final m = math.max(0.0, _morph.value);
              final iconOpacity = (1.0 - m * 2.2).clamp(0.0, 1.0);
              return CustomPaint(
                size: Size.square(widget.size),
                painter: _HabitRingPainter(
                  progress: p,
                  morph: m,
                  phase: _phase,
                  colors: widget.colors,
                  strokeWidth: widget.strokeWidth,
                  waves: waves,
                  amplitude: amplitude,
                  trackGap: trackGap,
                  isHero: isHero,
                ),
                child: Center(
                  child:
                      widget.center ??
                      (widget.showIcon && iconOpacity > 0.01
                          ? Opacity(
                              opacity: iconOpacity,
                              child: FaIcon(
                                widget.icon,
                                size: widget.size * 0.34,
                                color: widget.colors.accent,
                              ),
                            )
                          : const SizedBox.shrink()),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

class _HabitRingPainter extends CustomPainter {
  const _HabitRingPainter({
    required this.progress,
    required this.morph,
    required this.phase,
    required this.colors,
    required this.strokeWidth,
    required this.waves,
    required this.amplitude,
    required this.trackGap,
    required this.isHero,
  });

  final double progress;
  final double morph;
  final double phase;
  final TodoHabitColors colors;
  final double strokeWidth;
  final int waves;
  final double amplitude;
  final double trackGap;
  final bool isHero;

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final cy = size.height / 2;
    final side = size.shortestSide;
    final ringRadius = isHero ? side * (94 / 216) : side * (21 / 52);
    // 达成形变推进时让轨道与波浪外环同步淡出，落稳后仅保留实体饼干徽章。
    final ringOpacity = (1.0 - morph * 1.6).clamp(0.0, 1.0);

    // 1) 详情模式达成后：弹出放大的十二瓣容器色实体饼干（与未达成波浪环外径衔接）。
    if (isHero && morph > 0.01) {
      final cookieR = side * (96 / 216) * math.min(morph, 1.06);
      canvas.drawPath(
        buildHabitCookiePath(
          cx: cx,
          cy: cy,
          radius: cookieR,
          amplitude: 0.06,
          lobes: 12,
          rotation: phase * 0.12,
          samples: 120,
        ),
        Paint()..color = colors.container,
      );
    }

    // 2) 未达成或形变过渡期：画首尾留白轨道与波浪进度弧；达成立即淡出消失。
    if (ringOpacity > 0.01) {
      final trackPath = buildHabitGappedTrackPath(
        cx: cx,
        cy: cy,
        radius: ringRadius,
        progress: progress,
        gap: trackGap,
      );
      if (!trackPath.getBounds().isEmpty) {
        canvas.drawPath(
          trackPath,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = strokeWidth
            ..strokeCap = StrokeCap.round
            ..color = colors.container.withValues(
              alpha: colors.container.a * ringOpacity,
            ),
        );
      }

      final wavePath = buildHabitWavyArcPath(
        cx: cx,
        cy: cy,
        radius: ringRadius,
        amplitude: amplitude,
        waves: waves,
        progress: progress,
        phase: phase,
        maxSamples: isHero ? 240 : 150,
      );
      if (!wavePath.getBounds().isEmpty) {
        canvas.drawPath(
          wavePath,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = strokeWidth
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round
            ..color = colors.accent.withValues(
              alpha: colors.accent.a * ringOpacity,
            ),
        );
      }
    }

    // 3) 卡片模式达成后：环心弹出放大的九瓣强调色实体饼干。
    if (!isHero && morph > 0.01) {
      final cookieR = side * (22.5 / 52) * math.min(morph, 1.06);
      canvas.drawPath(
        buildHabitCookiePath(
          cx: cx,
          cy: cy,
          radius: cookieR,
          amplitude: 0.09,
          lobes: 9,
          rotation: phase * 0.15,
          samples: 90,
        ),
        Paint()..color = colors.accent,
      );
    }

    // 4) 卡片模式达成后：对勾随徽章等比放大并沿笔画描出（morph 0.35 → 0.90）。
    if (!isHero && morph > 0.35) {
      final checkProgress = ((morph - 0.35) / 0.55).clamp(0.0, 1.0);
      final s = side / 52;
      final checkPath = buildHabitCheckmarkPath(
        start: Offset(17.5 * s, 26.6 * s),
        mid: Offset(23.1 * s, 32.2 * s),
        end: Offset(33.6 * s, 21.0 * s),
        progress: checkProgress,
      );
      canvas.drawPath(
        checkPath,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3.6 * s
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..color = colors.onAccent,
      );
    }
  }

  @override
  bool shouldRepaint(_HabitRingPainter old) =>
      old.progress != progress ||
      old.morph != morph ||
      old.phase != phase ||
      old.colors != colors ||
      old.strokeWidth != strokeWidth ||
      old.waves != waves ||
      old.amplitude != amplitude ||
      old.trackGap != trackGap ||
      old.isHero != isHero;
}

/// 打勾型打卡胶囊里的 30dp 形变勾（对齐设计稿《关键动效分镜》第 3 栏）：
/// 未打卡为强调色空心圆环；打卡后外圈淡出、八瓣饼干以弹簧长满并沿笔画描出对勾。
class TodoHabitCheckMorph extends StatefulWidget {
  const TodoHabitCheckMorph({
    super.key,
    required this.checked,
    required this.colors,
    this.size = 30,
  });

  final bool checked;
  final TodoHabitColors colors;
  final double size;

  @override
  State<TodoHabitCheckMorph> createState() => _TodoHabitCheckMorphState();
}

class _TodoHabitCheckMorphState extends State<TodoHabitCheckMorph>
    with SingleTickerProviderStateMixin {
  late final AnimationController _morph = AnimationController.unbounded(
    vsync: this,
    value: widget.checked ? 1.0 : 0.0,
  );
  double _phase = 0;
  double _last = 0;

  static const Tolerance _tolerance = Tolerance(distance: 8e-4, velocity: 3e-3);

  @override
  void initState() {
    super.initState();
    _last = _morph.value;
    _morph.addListener(() {
      final dm = (_morph.value - _last).abs();
      _last = _morph.value;
      if (dm > 0) _phase += dm * 2.4;
    });
  }

  @override
  void didUpdateWidget(TodoHabitCheckMorph oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.checked != widget.checked) {
      ExpressiveMotion.springTo(
        context,
        _morph,
        widget.checked ? 1.0 : 0.0,
        spring: ExpressiveMotion.habitSpringMorph,
        tolerance: _tolerance,
      );
    }
  }

  @override
  void dispose() {
    _morph.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: widget.size,
      child: AnimatedBuilder(
        animation: _morph,
        builder: (BuildContext context, Widget? child) => CustomPaint(
          painter: _CheckMorphPainter(
            morph: math.max(0.0, _morph.value),
            phase: _phase,
            colors: widget.colors,
          ),
        ),
      ),
    );
  }
}

class _CheckMorphPainter extends CustomPainter {
  const _CheckMorphPainter({
    required this.morph,
    required this.phase,
    required this.colors,
  });

  final double morph;
  final double phase;
  final TodoHabitColors colors;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide / 30;
    final cx = size.width / 2;
    final cy = size.height / 2;

    final ringOpacity = (1.0 - morph * 1.6).clamp(0.0, 1.0);
    if (ringOpacity > 0.01) {
      canvas.drawCircle(
        Offset(cx, cy),
        11 * s,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.2 * s
          ..color = colors.accent.withValues(alpha: ringOpacity),
      );
    }

    if (morph > 0.01) {
      canvas.drawPath(
        buildHabitCookiePath(
          cx: cx,
          cy: cy,
          radius: 12.5 * s * math.min(morph, 1.12),
          amplitude: 0.1,
          lobes: 8,
          rotation: phase * 0.15,
          samples: 72,
        ),
        Paint()..color = colors.accent,
      );
    }

    if (morph > 0.35) {
      final checkProgress = ((morph - 0.35) / 0.55).clamp(0.0, 1.0);
      canvas.drawPath(
        buildHabitCheckmarkPath(
          start: Offset(10 * s, 15.4 * s),
          mid: Offset(13.3 * s, 18.7 * s),
          end: Offset(20 * s, 11.7 * s),
          progress: checkProgress,
        ),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.6 * s
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..color = colors.onAccent,
      );
    }
  }

  @override
  bool shouldRepaint(_CheckMorphPainter old) =>
      old.morph != morph || old.phase != phase || old.colors != colors;
}

/// 今天概览卡右侧的 56dp 波浪总进度环（对齐设计稿《今天 · 打卡区》）：
/// 首尾留白轨道（`secondaryContainer`）+ 9 波主色波浪弧（弹簧补间）。
class TodoWavyProgressRing extends StatefulWidget {
  const TodoWavyProgressRing({
    super.key,
    required this.fraction,
    required this.color,
    required this.track,
    this.size = 56,
    this.strokeWidth = 5,
    this.waves = 9,
    this.amplitude = 1.6,
    this.trackGap = 0.05,
    this.center,
  });

  final double fraction;
  final Color color;
  final Color track;
  final double size;
  final double strokeWidth;
  final int waves;
  final double amplitude;
  final double trackGap;
  final Widget? center;

  @override
  State<TodoWavyProgressRing> createState() => _TodoWavyProgressRingState();
}

class _TodoWavyProgressRingState extends State<TodoWavyProgressRing>
    with SingleTickerProviderStateMixin {
  late final AnimationController _arc = AnimationController.unbounded(
    vsync: this,
    value: widget.fraction.clamp(0.0, 1.0),
  );
  double _phase = 0;
  double _last = 0;

  static const Tolerance _tolerance = Tolerance(distance: 8e-4, velocity: 3e-3);

  @override
  void initState() {
    super.initState();
    _last = _arc.value;
    _arc.addListener(() {
      final da = (_arc.value - _last).abs();
      _last = _arc.value;
      if (da > 0) _phase += da * 3.0;
    });
  }

  @override
  void didUpdateWidget(TodoWavyProgressRing oldWidget) {
    super.didUpdateWidget(oldWidget);
    final next = widget.fraction.clamp(0.0, 1.0);
    if ((oldWidget.fraction - next).abs() > 1e-4) {
      ExpressiveMotion.springTo(
        context,
        _arc,
        next,
        spring: ExpressiveMotion.habitSpringProgress,
        tolerance: _tolerance,
      );
    }
  }

  @override
  void dispose() {
    _arc.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: widget.size,
      child: AnimatedBuilder(
        animation: _arc,
        builder: (BuildContext context, Widget? child) => CustomPaint(
          painter: _WavyRingPainter(
            progress: _arc.value.clamp(0.0, 1.0),
            phase: _phase,
            color: widget.color,
            track: widget.track,
            strokeWidth: widget.strokeWidth,
            waves: widget.waves,
            amplitude: widget.amplitude,
            trackGap: widget.trackGap,
          ),
          child: child,
        ),
        child: Center(child: widget.center),
      ),
    );
  }
}

class _WavyRingPainter extends CustomPainter {
  const _WavyRingPainter({
    required this.progress,
    required this.phase,
    required this.color,
    required this.track,
    required this.strokeWidth,
    required this.waves,
    required this.amplitude,
    required this.trackGap,
  });

  final double progress;
  final double phase;
  final Color color;
  final Color track;
  final double strokeWidth;
  final int waves;
  final double amplitude;
  final double trackGap;

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final cy = size.height / 2;
    final r = size.shortestSide / 2 - strokeWidth / 2 - amplitude * 1.1;
    final trackPath = buildHabitGappedTrackPath(
      cx: cx,
      cy: cy,
      radius: r,
      progress: progress,
      gap: trackGap,
    );
    if (!trackPath.getBounds().isEmpty) {
      canvas.drawPath(
        trackPath,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeWidth
          ..strokeCap = StrokeCap.round
          ..color = track,
      );
    }
    final wavePath = buildHabitWavyArcPath(
      cx: cx,
      cy: cy,
      radius: r,
      amplitude: amplitude,
      waves: waves,
      progress: progress,
      phase: phase,
    );
    if (!wavePath.getBounds().isEmpty) {
      canvas.drawPath(
        wavePath,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeWidth
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..color = color,
      );
    }
  }

  @override
  bool shouldRepaint(_WavyRingPainter old) =>
      old.progress != progress ||
      old.phase != phase ||
      old.color != color ||
      old.track != track ||
      old.strokeWidth != strokeWidth ||
      old.waves != waves ||
      old.amplitude != amplitude ||
      old.trackGap != trackGap;
}
