import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../../app/theme/expressive_motion.dart';
import '../models/todo_focus_settings.dart';
import '../viewmodels/todo_focus_motion.dart';
import '../viewmodels/todo_focus_palette.dart';
import 'todo_focus_dial_painter.dart';
import 'todo_focus_dial_styles.dart';
import 'todo_focus_digits.dart';

/// 专注页核心表盘舞台组件：
///
/// - 承接 [TodoFocusDialEngine] 的 6 种画法与 18 种有机形状；
/// - 准备态支持沿圆周拖动调节时长（5–120 分钟，5 分钟一档，过 60 分钟自动进第二圈）；
/// - 中心三层排版：眉标（含暂停胶囊与呼吸引导）、可变字体逐位滚动数字（液面/扇面下
///   叠加实时反色裁剪层）、副标题；
/// - 完成态原地缩至 0.58× 徽章，中央描出对勾或闪电路径。
class TodoFocusDial extends StatefulWidget {
  const TodoFocusDial({
    super.key,
    required this.engine,
    required this.colors,
    required this.settings,
    required this.dialSize,
    required this.mode,
    required this.paused,
    required this.isBreakEnded,
    required this.eyebrowKind,
    required this.eyebrowText,
    required this.digitsText,
    required this.digitsUnit,
    required this.digitsDirection,
    required this.subtitle,
    this.onDragMinutes,
    this.onDragEnd,
  });

  final TodoFocusDialEngine engine;
  final TodoFocusColors colors;
  final TodoFocusSettings settings;
  final double dialSize;
  final FocusDialMode mode;
  final bool paused;
  final bool isBreakEnded;
  final String eyebrowKind;
  final String eyebrowText;
  final String digitsText;
  final String digitsUnit;
  final int digitsDirection;
  final String subtitle;
  final ValueChanged<int>? onDragMinutes;
  final VoidCallback? onDragEnd;

  @override
  State<TodoFocusDial> createState() => _TodoFocusDialState();
}

class _TodoFocusDialState extends State<TodoFocusDial>
    with TickerProviderStateMixin {
  int? _dragLap;
  double _dragLastAngleMin = 0;

  late final AnimationController _badgeDraw = AnimationController(
    vsync: this,
    duration: ExpressiveMotion.focusStrokeDraw,
  );
  Timer? _badgeDelay;

  @override
  void initState() {
    super.initState();
    if (widget.mode == FocusDialMode.ended) {
      _badgeDraw.value = 1;
    }
  }

  @override
  void didUpdateWidget(covariant TodoFocusDial oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.mode == FocusDialMode.ended &&
        oldWidget.mode != FocusDialMode.ended) {
      _badgeDelay?.cancel();
      if (ExpressiveMotion.reduceMotion(context)) {
        _badgeDraw.value = 1;
      } else {
        _badgeDraw.value = 0;
        _badgeDelay = Timer(ExpressiveMotion.focusStrokeDelay, () {
          if (mounted && widget.mode == FocusDialMode.ended) {
            unawaited(_badgeDraw.forward());
          }
        });
      }
    } else if (widget.mode != FocusDialMode.ended &&
        oldWidget.mode == FocusDialMode.ended) {
      _badgeDelay?.cancel();
      _badgeDraw.value = 0;
    }
  }

  @override
  void dispose() {
    _badgeDelay?.cancel();
    _badgeDraw.dispose();
    super.dispose();
  }

  double _angleMinutes(Offset local) {
    final half = widget.dialSize / 2;
    final dx = local.dx - half;
    final dy = local.dy - half;
    var a = math.atan2(dx, -dy);
    if (a < 0) a += math.pi * 2;
    return a / (math.pi * 2) * 60.0;
  }

  void _handleDragStart(Offset local) {
    if (widget.mode != FocusDialMode.idle || widget.onDragMinutes == null) {
      return;
    }
    final raw = _angleMinutes(local);
    var lap = widget.settings.focusMinutes > 60 ? 1 : 0;
    if (widget.settings.focusMinutes >= 60 && raw < 20) lap = 1;
    _dragLap = lap;
    _dragLastAngleMin = raw;
    _applyAngle(raw);
  }

  void _handleDragUpdate(Offset local) {
    if (_dragLap == null) return;
    final raw = _angleMinutes(local);
    var lap = _dragLap!;
    if (_dragLastAngleMin > 45 && raw < 15) lap++;
    if (_dragLastAngleMin < 15 && raw > 45) lap--;
    _dragLap = lap.clamp(0, 1);
    _dragLastAngleMin = raw;
    _applyAngle(raw);
  }

  void _applyAngle(double raw) {
    final lap = _dragLap ?? 0;
    var total = lap * 60 + raw;
    if (lap == 0 && raw > 45 && widget.settings.focusMinutes <= 10) {
      total = 5;
    }
    final snapped = ((total / 5).round() * 5).clamp(
      TodoFocusSettings.minFocusMinutes,
      TodoFocusSettings.maxFocusMinutes,
    );
    widget.onDragMinutes?.call(snapped == 0 ? 5 : snapped);
  }

  void _handleDragEnd() {
    if (_dragLap == null) return;
    _dragLap = null;
    widget.onDragEnd?.call();
  }

  static const double _endedScale = 0.58;

  @override
  Widget build(BuildContext context) {
    final reduce = ExpressiveMotion.reduceMotion(context);
    final motion = FocusMotionSpec.of(widget.settings.motion.scheme);
    final spDef = FocusMotionSpec.sampled(motion.def);
    final spEf = FocusMotionSpec.sampled(motion.ef);
    final ended = widget.mode == FocusDialMode.ended;
    final dialSize = widget.dialSize;
    final style = widget.settings.appearance.dial;
    final digits = widget.settings.digits;

    final baseDigitFactor = switch (style) {
      TodoFocusDialStyle.minimal => 0.27,
      TodoFocusDialStyle.sector || TodoFocusDialStyle.liquid => 0.23,
      _ => 0.215,
    };
    final hasHours = widget.digitsText.length > 5;
    final hourScale = hasHours ? 0.78 : 1.0;
    final fontSize = dialSize * baseDigitFactor * digits.scale * hourScale;

    final useCover =
        !ended &&
        TodoFocusDialStyles.usesCoverDigits(style) &&
        widget.engine.badge < 0.5;

    final Widget dialCore = SizedBox.square(
      dimension: dialSize,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: <Widget>[
          // 画布层（不裁切四周 8% 给波峰与刻度留白）
          Positioned.fill(
            child: CustomPaint(
              painter: TodoFocusDialPainter(
                engine: widget.engine,
                colors: widget.colors,
              ),
            ),
          ),
          // 中心三层排版（完成态淡出缩小）
          IgnorePointer(
            child: AnimatedOpacity(
              opacity: ended ? 0 : 1,
              duration: reduce ? Duration.zero : spEf.duration,
              curve: spEf.curve,
              child: AnimatedScale(
                scale: ended ? 0.7 : 1.0,
                duration: reduce ? Duration.zero : spDef.duration,
                curve: spDef.curve,
                child: _DialCenterContent(
                  dialSize: dialSize,
                  style: style,
                  colors: widget.colors,
                  settings: widget.settings,
                  paused: widget.paused,
                  eyebrowKind: widget.eyebrowKind,
                  eyebrowText: widget.eyebrowText,
                  digitsText: widget.digitsText,
                  digitsUnit: widget.digitsUnit,
                  digitsDirection: widget.digitsDirection,
                  fontSize: fontSize,
                  subtitle: widget.subtitle,
                  coverEngine: useCover ? widget.engine : null,
                  motionCurve: spDef.curve,
                  motionDuration: reduce ? Duration.zero : spDef.duration,
                ),
              ),
            ),
          ),
          // 完成态描边徽章（对勾 / 闪电）
          IgnorePointer(
            child: AnimatedOpacity(
              opacity: ended ? 1 : 0,
              duration: reduce ? Duration.zero : spEf.duration,
              curve: spEf.curve,
              child: AnimatedScale(
                scale: ended ? 1.0 : 0.3,
                duration: reduce ? Duration.zero : spDef.duration,
                curve: spDef.curve,
                child: AnimatedRotation(
                  turns: ended ? 0.0 : -25 / 360,
                  duration: reduce ? Duration.zero : spDef.duration,
                  curve: spDef.curve,
                  child: SizedBox.square(
                    dimension: dialSize * 0.34,
                    child: CustomPaint(
                      painter: _BadgeStrokePainter(
                        progress: _badgeDraw,
                        color: widget.colors.onAct,
                        isBreak: widget.isBreakEnded,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );

    final Widget interactiveDial = widget.mode == FocusDialMode.idle
        ? MouseRegion(
            cursor: _dragLap != null
                ? SystemMouseCursors.grabbing
                : SystemMouseCursors.grab,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              excludeFromSemantics: true,
              onPanDown: (DragDownDetails d) =>
                  _handleDragStart(d.localPosition),
              onPanUpdate: (DragUpdateDetails d) =>
                  _handleDragUpdate(d.localPosition),
              onPanEnd: (_) => _handleDragEnd(),
              onPanCancel: _handleDragEnd,
              child: dialCore,
            ),
          )
        : dialCore;

    // 完成态把占位高度与视觉缩放绑定在同一动画上，并用 OverflowBox 保持内部表盘始终按
    // dialSize × dialSize 布局，避免收缩外框挤压画布导致徽章二次缩放且相对对勾偏移。
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(end: ended ? _endedScale : 1.0),
      duration: reduce ? Duration.zero : spDef.duration,
      curve: spDef.curve,
      child: interactiveDial,
      builder: (BuildContext context, double scale, Widget? child) {
        final clampedScale = scale.clamp(0.01, 2.0);
        return SizedBox(
          width: dialSize,
          height: dialSize * clampedScale,
          child: OverflowBox(
            alignment: Alignment.topCenter,
            minWidth: dialSize,
            maxWidth: dialSize,
            minHeight: dialSize,
            maxHeight: dialSize,
            child: Transform.scale(
              scale: clampedScale,
              alignment: Alignment.topCenter,
              child: child,
            ),
          ),
        );
      },
    );
  }
}

class _DialCenterContent extends StatefulWidget {
  const _DialCenterContent({
    required this.dialSize,
    required this.style,
    required this.colors,
    required this.settings,
    required this.paused,
    required this.eyebrowKind,
    required this.eyebrowText,
    required this.digitsText,
    required this.digitsUnit,
    required this.digitsDirection,
    required this.fontSize,
    required this.subtitle,
    required this.coverEngine,
    required this.motionCurve,
    required this.motionDuration,
  });

  final double dialSize;
  final TodoFocusDialStyle style;
  final TodoFocusColors colors;
  final TodoFocusSettings settings;
  final bool paused;
  final String eyebrowKind;
  final String eyebrowText;
  final String digitsText;
  final String digitsUnit;
  final int digitsDirection;
  final double fontSize;
  final String subtitle;
  final TodoFocusDialEngine? coverEngine;
  final Curve motionCurve;
  final Duration motionDuration;

  @override
  State<_DialCenterContent> createState() => _DialCenterContentState();
}

class _DialCenterContentState extends State<_DialCenterContent> {
  final GlobalKey _dialCenterKey = GlobalKey();
  final GlobalKey _digitsKey = GlobalKey();

  /// 计算数字层相对表盘原点 `(0, 0)` 的偏移，用于对齐液面 / 扇面裁剪路径。
  Offset _digitsOffsetInDial() {
    final centerBox =
        _dialCenterKey.currentContext?.findRenderObject() as RenderBox?;
    final digitsBox =
        _digitsKey.currentContext?.findRenderObject() as RenderBox?;
    if (centerBox == null ||
        digitsBox == null ||
        !centerBox.hasSize ||
        !digitsBox.hasSize) {
      return Offset.zero;
    }
    return digitsBox.localToGlobal(Offset.zero, ancestor: centerBox);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final eyebrowHeight = math.max(26.0, widget.dialSize * 0.10);
    final subHeight = math.max(24.0, widget.dialSize * 0.10);
    final coverEngine = widget.coverEngine;

    final Widget eyebrowWidget = widget.eyebrowKind == 'paused'
        ? Container(
            key: const ValueKey<String>('paused'),
            height: 26,
            padding: const EdgeInsets.only(left: 9, right: 11),
            decoration: BoxDecoration(
              color: widget.colors.dig.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(13),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                FaIcon(
                  FontAwesomeIcons.pause,
                  size: 10,
                  color: widget.colors.dig,
                ),
                const SizedBox(width: 6),
                Text(
                  widget.eyebrowText,
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: widget.colors.dig,
                    letterSpacing: 0.25,
                  ),
                ),
              ],
            ),
          )
        : Text(
            widget.eyebrowText,
            key: ValueKey<String>(widget.eyebrowKind),
            style: theme.textTheme.labelMedium?.copyWith(
              fontSize: widget.style == TodoFocusDialStyle.minimal ? 14 : 13,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.5,
              color: widget.colors.digSoft,
            ),
          );

    return SizedBox.expand(
      key: _dialCenterKey,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          SizedBox(
            height: eyebrowHeight,
            child: Center(
              child: AnimatedSwitcher(
                duration: widget.motionDuration,
                switchInCurve: widget.motionCurve,
                switchOutCurve: Curves.easeOutCubic,
                transitionBuilder: (Widget child, Animation<double> anim) {
                  return FadeTransition(
                    opacity: anim,
                    child: SlideTransition(
                      position: Tween<Offset>(
                        begin: const Offset(0, 0.25),
                        end: Offset.zero,
                      ).animate(anim),
                      child: child,
                    ),
                  );
                },
                child: eyebrowWidget,
              ),
            ),
          ),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: widget.dialSize * 0.08),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: KeyedSubtree(
                key: _digitsKey,
                child: TodoFocusDigits(
                  text: widget.digitsText,
                  unit: widget.digitsUnit,
                  direction: widget.digitsDirection,
                  fontSize: widget.fontSize,
                  weight: widget.settings.digits.weight,
                  width: widget.settings.digits.width,
                  color: widget.colors.dig,
                  animMode: widget.settings.digits.anim,
                  motionScheme: widget.settings.motion.scheme,
                  paused: widget.paused,
                  pausePulse: widget.settings.motion.pausePulse,
                  coverColor: coverEngine != null
                      ? widget.colors.digCover
                      : null,
                  coverClipper: coverEngine != null
                      ? _DialCoverClipper(
                          engine: coverEngine,
                          dialSize: widget.dialSize,
                          offsetProvider: _digitsOffsetInDial,
                        )
                      : null,
                ),
              ),
            ),
          ),
          SizedBox(
            height: subHeight,
            child: Center(
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: widget.dialSize * 0.12,
                ),
                child: Text(
                  widget.subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w500,
                    color: widget.colors.digSoft,
                    fontFeatures: const <FontFeature>[
                      FontFeature.tabularFigures(),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DialCoverClipper extends CustomClipper<Path> {
  _DialCoverClipper({
    required this.engine,
    required this.dialSize,
    required this.offsetProvider,
  }) : super(reclip: engine);

  final TodoFocusDialEngine engine;
  final double dialSize;
  final Offset Function() offsetProvider;

  @override
  Path getClip(Size size) {
    final path = engine.buildCoverPath(dialSize);
    if (path == null) return Path();
    final off = offsetProvider();
    return path.shift(Offset(-off.dx, -off.dy));
  }

  @override
  bool shouldReclip(_DialCoverClipper old) =>
      old.engine != engine || old.dialSize != dialSize;
}

/// 完成态表盘徽章的逐段描边路径（对勾 / 闪电）。
class _BadgeStrokePainter extends CustomPainter {
  _BadgeStrokePainter({
    required this.progress,
    required this.color,
    required this.isBreak,
  }) : super(repaint: progress);

  final Animation<double> progress;
  final Color color;
  final bool isBreak;

  @override
  void paint(Canvas canvas, Size size) {
    final t = Curves.easeInOutCubic.transform(progress.value.clamp(0.0, 1.0));
    if (t <= 0.001) return;
    final sx = size.width / 24;
    final sy = size.height / 24;
    final full = Path();
    if (isBreak) {
      // 闪电路径：M13.5 3.5 L6.5 13.2 h5 l-1 7.3 7-9.7 h-5 z
      full
        ..moveTo(13.5 * sx, 3.5 * sy)
        ..lineTo(6.5 * sx, 13.2 * sy)
        ..lineTo(11.5 * sx, 13.2 * sy)
        ..lineTo(10.5 * sx, 20.5 * sy)
        ..lineTo(17.5 * sx, 10.8 * sy)
        ..lineTo(12.5 * sx, 10.8 * sy)
        ..close();
    } else {
      // 对勾路径：M5.5 12.5 l4.2 4.2 L18.5 7.8
      full
        ..moveTo(5.5 * sx, 12.5 * sy)
        ..lineTo(9.7 * sx, 16.7 * sy)
        ..lineTo(18.5 * sx, 7.8 * sy);
    }

    final drawn = Path();
    for (final metric in full.computeMetrics()) {
      drawn.addPath(metric.extractPath(0, metric.length * t), Offset.zero);
    }
    canvas.drawPath(
      drawn,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = 2.6 * sx
        ..color = color,
    );
  }

  @override
  bool shouldRepaint(_BadgeStrokePainter old) =>
      old.color != color || old.isBreak != isBreak;
}
