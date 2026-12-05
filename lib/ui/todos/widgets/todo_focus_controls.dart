import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../../app/theme/app_fonts.dart';
import '../../../app/theme/expressive_motion.dart';
import '../../../core/services/hold_haptic_service.dart';
import '../models/todo_focus_run.dart';
import '../models/todo_focus_settings.dart';
import '../viewmodels/todo_focus_motion.dart';
import '../viewmodels/todo_focus_palette.dart';

/// 专注页核心操控栏：一枚主按钮演完整段（开始专注 ⇄ 暂停 ⇄ 继续），左右侧按钮
/// 在开始后从主按钮身后弹性弹出（左：长按/单击结束；右：+5 分钟或跳过休息）。
class TodoFocusControls extends StatefulWidget {
  const TodoFocusControls({
    super.key,
    required this.run,
    required this.colors,
    required this.settings,
    required this.extendPulseToken,
    required this.onStart,
    required this.onPause,
    required this.onResume,
    required this.onExtend,
    required this.onStop,
    required this.onShortStopTap,
    required this.onSkipBreak,
  });

  final TodoFocusRun? run;
  final TodoFocusColors colors;
  final TodoFocusSettings settings;

  /// 每次加时成功递增，用于在右侧按钮上方浮起 `+5 分钟` 动效标签。
  final int extendPulseToken;
  final VoidCallback onStart;
  final VoidCallback onPause;
  final VoidCallback onResume;
  final VoidCallback onExtend;
  final VoidCallback onStop;
  final VoidCallback onShortStopTap;
  final VoidCallback onSkipBreak;

  @override
  State<TodoFocusControls> createState() => _TodoFocusControlsState();
}

class _TodoFocusControlsState extends State<TodoFocusControls>
    with TickerProviderStateMixin {
  // 主按钮播放 ⇄ 暂停逐顶点形变弹簧（1 = 播放三角，0 = 暂停双竖条）
  late final Ticker _morphTicker = createTicker(_onMorphTick);
  late final FocusSpring _ppSpring = FocusSpring(
    _targetPlayValue,
    FocusMotionSpec.of(widget.settings.motion.scheme).def,
  );
  final ValueNotifier<double> _ppProgress = ValueNotifier<double>(1);
  Duration _lastMorphTick = Duration.zero;

  // 加时浮动标签
  late final AnimationController _floatTag = AnimationController(
    vsync: this,
    duration: ExpressiveMotion.focusFloatTag,
  );
  bool _showFloatTag = false;

  double get _targetPlayValue =>
      widget.run == null || widget.run!.paused ? 1.0 : 0.0;

  @override
  void initState() {
    super.initState();
    _ppSpring.snap(_targetPlayValue);
    _ppProgress.value = _targetPlayValue;
  }

  @override
  void didUpdateWidget(covariant TodoFocusControls oldWidget) {
    super.didUpdateWidget(oldWidget);
    final motion = FocusMotionSpec.of(widget.settings.motion.scheme);
    final target = _targetPlayValue;
    if (_ppSpring.t != target) {
      _ppSpring.spec(motion.def).to(target);
      if (ExpressiveMotion.reduceMotion(context)) {
        _ppSpring.snap(target);
        _ppProgress.value = target;
      } else if (!_morphTicker.isActive) {
        _lastMorphTick = Duration.zero;
        unawaited(_morphTicker.start());
      }
    }
    if (widget.extendPulseToken != oldWidget.extendPulseToken &&
        widget.extendPulseToken > 0) {
      if (!ExpressiveMotion.reduceMotion(context)) {
        setState(() => _showFloatTag = true);
        _floatTag.forward(from: 0).whenComplete(() {
          if (mounted) setState(() => _showFloatTag = false);
        });
      }
    }
  }

  void _onMorphTick(Duration elapsed) {
    final dt = _lastMorphTick == Duration.zero
        ? 1 / 60.0
        : ((elapsed - _lastMorphTick).inMicroseconds / 1e6).clamp(0.0, 0.05);
    _lastMorphTick = elapsed;
    final val = _ppSpring.step(dt);
    _ppProgress.value = val.clamp(-0.08, 1.08);
    if (_ppSpring.isSettled) {
      _morphTicker.stop();
    }
  }

  @override
  void dispose() {
    _morphTicker.dispose();
    _ppProgress.dispose();
    _floatTag.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final reduce = ExpressiveMotion.reduceMotion(context);
    final run = widget.run;
    final idle = run == null;
    final paused = run != null && run.paused;
    final isBreak = run != null && run.phase.isBreak;
    final motion = FocusMotionSpec.of(widget.settings.motion.scheme);
    final spDef = FocusMotionSpec.sampled(motion.def);
    final spFast = FocusMotionSpec.sampled(motion.fast);
    final spEf = FocusMotionSpec.sampled(motion.ef);

    final mainLabel = idle
        ? l10n.todoFocusStartAction
        : paused
        ? l10n.todoFocusResume
        : l10n.todoFocusPause;

    final sideDur = reduce ? Duration.zero : spDef.duration;
    final efDur = reduce ? Duration.zero : spEf.duration;

    // 两侧按钮的槽：准备态收成 0 宽（按钮本身已透明、缩到主按钮背后），
    // 否则 224dp 的“开始专注”加上两侧看不见的 152dp 会在 420dp 以下的手机
    // 上溢出、主按钮也被挤偏；开始后与主按钮收窄同一条曲线展开，整行宽度
    // 一路单调地从 224 长到 292，窄屏也放得下。
    Widget sideSlot({
      required Alignment alignment,
      required Widget child,
      required bool gapAfter,
    }) => TweenAnimationBuilder<double>(
      tween: Tween<double>(end: idle ? 0 : 1),
      duration: sideDur,
      curve: spDef.curve,
      // 弹簧曲线会越过终点：宽度系数夹在 0–1，不出现负宽或多占位。
      builder: (BuildContext context, double t, Widget? child) => Align(
        alignment: alignment,
        widthFactor: t.clamp(0.0, 1.0),
        child: child,
      ),
      child: Padding(
        padding: EdgeInsets.only(
          left: gapAfter ? 0 : 12,
          right: gapAfter ? 12 : 0,
        ),
        child: child,
      ),
    );

    return Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: <Widget>[
        // 左侧结束按钮（准备态向主按钮背后缩入并透明不可点）
        sideSlot(
          alignment: Alignment.centerRight,
          child: IgnorePointer(
            ignoring: idle,
            child: ExcludeSemantics(
              excluding: idle,
              child: AnimatedOpacity(
                opacity: idle ? 0 : 1,
                duration: efDur,
                curve: spEf.curve,
                child: AnimatedSlide(
                  offset: idle ? const Offset(1.18, 0) : Offset.zero,
                  duration: sideDur,
                  curve: spDef.curve,
                  child: AnimatedScale(
                    scale: idle ? 0.3 : 1.0,
                    duration: sideDur,
                    curve: spDef.curve,
                    child: _StopHoldButton(
                      enabled: !idle,
                      holdToStop: widget.settings.holdToStop,
                      colors: widget.colors,
                      fastDuration: reduce ? Duration.zero : spFast.duration,
                      fastCurve: spFast.curve,
                      tooltip: widget.settings.holdToStop
                          ? l10n.todoFocusHoldToStopLabel
                          : l10n.todoFocusStop,
                      onStop: widget.onStop,
                      onShortTap: widget.onShortStopTap,
                    ),
                  ),
                ),
              ),
            ),
          ),
          gapAfter: true,
        ),
        // 中央形变主按钮
        _MorphingMainButton(
          idle: idle,
          paused: paused,
          label: mainLabel,
          colors: widget.colors,
          ppProgress: _ppProgress,
          defDuration: reduce ? Duration.zero : spDef.duration,
          defCurve: spDef.curve,
          fastDuration: reduce ? Duration.zero : spFast.duration,
          fastCurve: spFast.curve,
          efDuration: efDur,
          efCurve: spEf.curve,
          onTap: () {
            unawaited(HapticFeedback.lightImpact());
            if (idle) {
              widget.onStart();
            } else if (paused) {
              widget.onResume();
            } else {
              widget.onPause();
            }
          },
        ),
        // 右侧 +5 / 跳过按钮（带浮动 +5 分钟动画标签）
        sideSlot(
          alignment: Alignment.centerLeft,
          child: IgnorePointer(
            ignoring: idle,
            child: ExcludeSemantics(
              excluding: idle,
              child: AnimatedOpacity(
                opacity: idle ? 0 : 1,
                duration: efDur,
                curve: spEf.curve,
                child: AnimatedSlide(
                  offset: idle ? const Offset(-1.0, 0) : Offset.zero,
                  duration: sideDur,
                  curve: spDef.curve,
                  child: AnimatedScale(
                    scale: idle ? 0.3 : 1.0,
                    duration: sideDur,
                    curve: spDef.curve,
                    child: Stack(
                      clipBehavior: Clip.none,
                      alignment: Alignment.topCenter,
                      children: <Widget>[
                        _ExtendOrSkipButton(
                          isBreak: isBreak,
                          colors: widget.colors,
                          fastDuration: reduce
                              ? Duration.zero
                              : spFast.duration,
                          fastCurve: spFast.curve,
                          tooltip: isBreak
                              ? l10n.todoFocusSkipBreak
                              : l10n.todoFocusExtend,
                          skipLabel: l10n.todoFocusSkipShort,
                          onTap: () {
                            unawaited(HapticFeedback.selectionClick());
                            (isBreak ? widget.onSkipBreak : widget.onExtend)();
                          },
                        ),
                        if (_showFloatTag)
                          Positioned(
                            top: -8,
                            child: IgnorePointer(
                              child: AnimatedBuilder(
                                animation: _floatTag,
                                builder: (BuildContext context, Widget? child) {
                                  final u = _floatTag.value;
                                  final opacity = u < 0.2
                                      ? u / 0.2
                                      : (1 - (u - 0.2) / 0.8).clamp(0.0, 1.0);
                                  final dy = u < 0.2
                                      ? 8 - 14 * (u / 0.2)
                                      : -6 - 28 * ((u - 0.2) / 0.8);
                                  final sc = u < 0.2
                                      ? 0.8 + 0.25 * (u / 0.2)
                                      : 1.05 - 0.05 * ((u - 0.2) / 0.8);
                                  return Transform.translate(
                                    offset: Offset(0, dy),
                                    child: Transform.scale(
                                      scale: sc,
                                      child: Opacity(
                                        opacity: opacity,
                                        child: child,
                                      ),
                                    ),
                                  );
                                },
                                child: Text(
                                  l10n.todoFocusExtendFloat,
                                  style: Theme.of(context).textTheme.labelLarge
                                      ?.copyWith(
                                        fontFamily: kFocusDigitsFontFamily,
                                        fontFamilyFallback: <String>[
                                          kAppBundledFontFamily,
                                        ],
                                        fontSize: 14,
                                        fontWeight: FontWeight.w700,
                                        color: widget.colors.ph,
                                      ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          gapAfter: false,
        ),
      ],
    );
  }
}

class _MorphingMainButton extends StatefulWidget {
  const _MorphingMainButton({
    required this.idle,
    required this.paused,
    required this.label,
    required this.colors,
    required this.ppProgress,
    required this.defDuration,
    required this.defCurve,
    required this.fastDuration,
    required this.fastCurve,
    required this.efDuration,
    required this.efCurve,
    required this.onTap,
  });

  final bool idle;
  final bool paused;
  final String label;
  final TodoFocusColors colors;
  final ValueNotifier<double> ppProgress;
  final Duration defDuration;
  final Curve defCurve;
  final Duration fastDuration;
  final Curve fastCurve;
  final Duration efDuration;
  final Curve efCurve;
  final VoidCallback onTap;

  @override
  State<_MorphingMainButton> createState() => _MorphingMainButtonState();
}

class _MorphingMainButtonState extends State<_MorphingMainButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final filled = widget.idle || widget.paused;
    final bg = filled ? widget.colors.ph : widget.colors.phC;
    final fg = filled ? widget.colors.onPh : widget.colors.onPhC;
    final width = widget.idle ? 224.0 : (widget.paused ? 148.0 : 128.0);
    final radius = _pressed ? 18.0 : (filled ? 36.0 : 24.0);

    return Tooltip(
      message: widget.label,
      child: Semantics(
        button: true,
        label: widget.label,
        excludeSemantics: true,
        child: AnimatedScale(
          scale: _pressed ? 0.95 : 1.0,
          duration: widget.fastDuration,
          curve: widget.fastCurve,
          child: AnimatedContainer(
            duration: widget.defDuration,
            curve: widget.defCurve,
            width: width,
            height: 72,
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(radius),
            ),
            child: Material(
              type: MaterialType.transparency,
              borderRadius: BorderRadius.circular(radius),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: widget.onTap,
                onHighlightChanged: (bool v) {
                  if (_pressed != v) setState(() => _pressed = v);
                },
                child: Center(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: <Widget>[
                      SizedBox.square(
                        dimension: 30,
                        child: CustomPaint(
                          painter: _PlayPauseMorphPainter(
                            progress: widget.ppProgress,
                            color: fg,
                          ),
                        ),
                      ),
                      AnimatedSize(
                        duration: widget.defDuration == Duration.zero
                            ? ExpressiveMotion.nearInstant
                            : widget.defDuration,
                        curve: widget.defCurve,
                        child: widget.idle
                            ? Row(
                                mainAxisSize: MainAxisSize.min,
                                children: <Widget>[
                                  const SizedBox(width: 10),
                                  AnimatedOpacity(
                                    opacity: widget.idle ? 1 : 0,
                                    duration: widget.efDuration,
                                    curve: widget.efCurve,
                                    child: Text(
                                      widget.label,
                                      maxLines: 1,
                                      softWrap: false,
                                      style: theme.textTheme.titleMedium
                                          ?.copyWith(
                                            fontSize: 17,
                                            fontWeight: FontWeight.w700,
                                            color: fg,
                                          ),
                                    ),
                                  ),
                                ],
                              )
                            : const SizedBox.shrink(),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 播放三角形 ⇄ 暂停双竖条逐顶点平滑形变画笔（与原型 `PP_PAUSE` / `PP_PLAY` 坐标完全一致）。
class _PlayPauseMorphPainter extends CustomPainter {
  _PlayPauseMorphPainter({required this.progress, required this.color})
    : super(repaint: progress);

  final ValueNotifier<double> progress;
  final Color color;

  static const List<List<Offset>> _pause = <List<Offset>>[
    <Offset>[
      Offset(6.5, 5),
      Offset(10.5, 5),
      Offset(10.5, 19),
      Offset(6.5, 19),
    ],
    <Offset>[
      Offset(13.5, 5),
      Offset(17.5, 5),
      Offset(17.5, 19),
      Offset(13.5, 19),
    ],
  ];

  static const List<List<Offset>> _play = <List<Offset>>[
    <Offset>[
      Offset(7.5, 4.5),
      Offset(13.6, 8.2),
      Offset(13.6, 15.8),
      Offset(7.5, 19.5),
    ],
    <Offset>[
      Offset(13.6, 8.2),
      Offset(19.8, 12),
      Offset(19.8, 12),
      Offset(13.6, 15.8),
    ],
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final p = progress.value;
    final sx = size.width / 24;
    final sy = size.height / 24;
    final path = Path();
    for (var k = 0; k < 2; k++) {
      for (var i = 0; i < 4; i++) {
        final a = _pause[k][i];
        final b = _play[k][i];
        final x = (a.dx + (b.dx - a.dx) * p) * sx;
        final y = (a.dy + (b.dy - a.dy) * p) * sy;
        if (i == 0) {
          path.moveTo(x, y);
        } else {
          path.lineTo(x, y);
        }
      }
      path.close();
    }
    canvas.drawPath(path, Paint()..color = color);
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6 * sx
        ..strokeJoin = StrokeJoin.round
        ..color = color,
    );
  }

  @override
  bool shouldRepaint(_PlayPauseMorphPainter old) => old.color != color;
}

/// 左侧结束按钮：支持长按 700ms 填满外圈圆环防误触（伴随渐强持续触觉与满额落定
/// 反馈），或关闭长按保护时单击直接结束。
class _StopHoldButton extends StatefulWidget {
  const _StopHoldButton({
    required this.enabled,
    required this.holdToStop,
    required this.colors,
    required this.fastDuration,
    required this.fastCurve,
    required this.tooltip,
    required this.onStop,
    required this.onShortTap,
  });

  final bool enabled;
  final bool holdToStop;
  final TodoFocusColors colors;
  final Duration fastDuration;
  final Curve fastCurve;
  final String tooltip;
  final VoidCallback onStop;
  final VoidCallback onShortTap;

  @override
  State<_StopHoldButton> createState() => _StopHoldButtonState();
}

class _StopHoldButtonState extends State<_StopHoldButton>
    with SingleTickerProviderStateMixin {
  static const double _dragCancelSlop = 24;

  late final AnimationController _hold = AnimationController(
    vsync: this,
    duration: ExpressiveMotion.focusHoldStop,
  );
  final HoldHapticSession _haptics = HoldHapticSession();
  DateTime? _downAt;
  int? _activePointer;
  bool _holding = false;
  bool _triggered = false;

  @override
  void initState() {
    super.initState();
    _hold.addListener(_onHoldProgress);
    _hold.addStatusListener((AnimationStatus status) {
      if (status == AnimationStatus.completed && _holding && !_triggered) {
        _triggered = true;
        _holding = false;
        _activePointer = null;
        _downAt = null;
        setState(() {});
        _haptics.complete();
        _hold.value = 0;
        widget.onStop();
      }
    });
  }

  @override
  void didUpdateWidget(covariant _StopHoldButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 计时自然结束或长按保护被关闭时，立即中止进行中的按住与震动。
    if (_holding && (!widget.enabled || !widget.holdToStop)) {
      _holding = false;
      _activePointer = null;
      _downAt = null;
      _haptics.cancel();
      _hold.stop();
      _hold.value = 0;
    }
  }

  @override
  void dispose() {
    _haptics.cancel();
    _hold.removeListener(_onHoldProgress);
    _hold.dispose();
    super.dispose();
  }

  void _onHoldProgress() {
    // 满额那一帧交由状态监听触发完成落点震动，避免同一帧叠出两拍。
    if (_holding && !_triggered && _hold.value < 1.0) {
      _haptics.updateProgress(_hold.value);
    }
  }

  void _onDown(PointerDownEvent event) {
    if (!widget.enabled || !widget.holdToStop) return;
    if (_activePointer != null) return;
    _activePointer = event.pointer;
    _triggered = false;
    _downAt = DateTime.now();
    setState(() => _holding = true);
    final startProgress = _hold.value;
    _haptics.start(
      totalDuration: ExpressiveMotion.focusHoldStop,
      startProgress: startProgress,
    );
    unawaited(_hold.forward(from: startProgress));
  }

  void _onMove(PointerMoveEvent event) {
    if (!_holding || _activePointer != event.pointer) return;
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    final bounds = (Offset.zero & box.size).inflate(_dragCancelSlop);
    if (!bounds.contains(event.localPosition)) {
      _onUp(event.pointer, cancelled: true);
    }
  }

  void _onUp(int pointer, {required bool cancelled}) {
    if (_activePointer != pointer) return;
    _activePointer = null;
    if (!widget.holdToStop) return;
    if (!_holding) return;
    final held = _downAt == null
        ? Duration.zero
        : DateTime.now().difference(_downAt!);
    _downAt = null;
    setState(() => _holding = false);
    _haptics.cancel();
    if (!_triggered) {
      unawaited(
        _hold.animateBack(
          0,
          duration: ExpressiveMotion.fast,
          curve: Curves.easeOutCubic,
        ),
      );
      if (!cancelled && held < ExpressiveMotion.focusHoldHintThreshold) {
        widget.onShortTap();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final radius = _holding ? 22.0 : 32.0;
    return Tooltip(
      message: widget.tooltip,
      // 长按结束模式下关闭 Tooltip 的默认长按触发与系统长按震动，避免按到 500ms 时
      // 弹出气泡并插入突兀的系统 vibrate 打断持续渐强震动；桌面悬停提示照常生效。
      triggerMode: widget.holdToStop ? TooltipTriggerMode.manual : null,
      enableFeedback: !widget.holdToStop,
      child: Semantics(
        button: true,
        label: widget.tooltip,
        excludeSemantics: true,
        child: Listener(
          onPointerDown: _onDown,
          onPointerMove: _onMove,
          onPointerUp: (PointerUpEvent event) =>
              _onUp(event.pointer, cancelled: false),
          onPointerCancel: (PointerCancelEvent event) =>
              _onUp(event.pointer, cancelled: true),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.holdToStop
                ? null
                : () {
                    unawaited(HapticFeedback.lightImpact());
                    widget.onStop();
                  },
            child: SizedBox.square(
              dimension: 64,
              child: Stack(
                clipBehavior: Clip.none,
                alignment: Alignment.center,
                children: <Widget>[
                  Positioned(
                    left: -5,
                    top: -5,
                    right: -5,
                    bottom: -5,
                    child: IgnorePointer(
                      child: CustomPaint(
                        painter: _HoldRingPainter(
                          progress: _hold,
                          color: widget.colors.ph,
                        ),
                      ),
                    ),
                  ),
                  AnimatedScale(
                    scale: _holding ? 0.90 : 1.0,
                    duration: widget.fastDuration,
                    curve: widget.fastCurve,
                    child: AnimatedContainer(
                      duration: widget.fastDuration,
                      curve: widget.fastCurve,
                      width: 64,
                      height: 64,
                      decoration: BoxDecoration(
                        color: widget.colors.tonal,
                        borderRadius: BorderRadius.circular(radius),
                      ),
                      alignment: Alignment.center,
                      child: Container(
                        width: 14,
                        height: 14,
                        decoration: BoxDecoration(
                          color: widget.colors.onPhC,
                          borderRadius: BorderRadius.circular(3.5),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _HoldRingPainter extends CustomPainter {
  _HoldRingPainter({required this.progress, required this.color})
    : super(repaint: progress);

  final Animation<double> progress;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final v = progress.value;
    if (v <= 0.005) return;
    final rect = Offset.zero & size;
    canvas.drawArc(
      rect.deflate(2),
      -math.pi / 2,
      math.pi * 2 * v.clamp(0.0, 1.0),
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 3
        ..color = color,
    );
  }

  @override
  bool shouldRepaint(_HoldRingPainter old) => old.color != color;
}

class _ExtendOrSkipButton extends StatefulWidget {
  const _ExtendOrSkipButton({
    required this.isBreak,
    required this.colors,
    required this.fastDuration,
    required this.fastCurve,
    required this.tooltip,
    required this.skipLabel,
    required this.onTap,
  });

  final bool isBreak;
  final TodoFocusColors colors;
  final Duration fastDuration;
  final Curve fastCurve;
  final String tooltip;
  final String skipLabel;
  final VoidCallback onTap;

  @override
  State<_ExtendOrSkipButton> createState() => _ExtendOrSkipButtonState();
}

class _ExtendOrSkipButtonState extends State<_ExtendOrSkipButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final radius = _pressed ? 18.0 : 32.0;
    return Tooltip(
      message: widget.tooltip,
      child: Semantics(
        button: true,
        label: widget.tooltip,
        excludeSemantics: true,
        child: AnimatedScale(
          scale: _pressed ? 0.94 : 1.0,
          duration: widget.fastDuration,
          curve: widget.fastCurve,
          child: AnimatedContainer(
            duration: widget.fastDuration,
            curve: widget.fastCurve,
            width: 76,
            height: 64,
            decoration: BoxDecoration(
              color: widget.colors.tonal,
              borderRadius: BorderRadius.circular(radius),
            ),
            child: Material(
              type: MaterialType.transparency,
              borderRadius: BorderRadius.circular(radius),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: widget.onTap,
                onHighlightChanged: (bool v) {
                  if (_pressed != v) setState(() => _pressed = v);
                },
                child: Center(
                  child: widget.isBreak
                      ? Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            FaIcon(
                              FontAwesomeIcons.forwardStep,
                              size: 13,
                              color: widget.colors.onPhC,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              widget.skipLabel,
                              style: theme.textTheme.labelLarge?.copyWith(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: widget.colors.onPhC,
                              ),
                            ),
                          ],
                        )
                      : Text(
                          '+5',
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontFamily: kFocusDigitsFontFamily,
                            fontFamilyFallback: <String>[kAppBundledFontFamily],
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            color: widget.colors.onPhC,
                            fontFeatures: const <FontFeature>[
                              FontFeature.tabularFigures(),
                            ],
                          ),
                        ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
