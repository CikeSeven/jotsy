import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../app/theme/app_fonts.dart';
import '../../../app/theme/expressive_motion.dart';
import '../models/todo_focus_settings.dart';
import '../viewmodels/todo_focus_motion.dart';

/// 专注表盘中心的可变字体逐位滚动数字。
///
/// - 使用随包内置的 Roboto Flex 数字子集（`opsz: 144`, `wght: 100..1000`, `wdth: 25..151`），
///   数字之外的单位文字（如“分”）自动回落至当前界面字体；
/// - 暂停时字重自动平滑降到设定字重的 52%（最低 100），继续时再平滑涨回；
/// - 支持 `roll`（从右向左逐位 32ms 错峰上下滚入）、`fade`（缩放交叉淡入）、`none`（直接切换）；
/// - 暂停且开启 [pausePulse] 时缓慢明暗呼吸（2.6s 周期，最低透明度 0.42）。
class TodoFocusDigits extends StatefulWidget {
  const TodoFocusDigits({
    super.key,
    required this.text,
    required this.unit,
    required this.direction,
    required this.fontSize,
    required this.weight,
    required this.width,
    required this.color,
    required this.animMode,
    required this.motionScheme,
    required this.paused,
    required this.pausePulse,
    this.coverColor,
    this.coverClipper,
  });

  final String text;
  final String unit;

  /// -1 表示倒计时向下滚动，+1 表示正计时/增加向上滚动。
  final int direction;
  final double fontSize;
  final int weight;
  final int width;
  final Color color;
  final TodoFocusDigitAnim animMode;
  final TodoFocusMotionScheme motionScheme;
  final bool paused;
  final bool pausePulse;

  /// 液面 / 扇面样式时叠加的第二层反色文字颜色与实时裁剪器。
  final Color? coverColor;
  final CustomClipper<Path>? coverClipper;

  @override
  State<TodoFocusDigits> createState() => _TodoFocusDigitsState();
}

class _TodoFocusDigitsState extends State<TodoFocusDigits>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: ExpressiveMotion.focusPausePulseLoop,
  );

  String _prevText = '';
  int _changeToken = 0;
  List<int> _staggerOrders = const <int>[];

  @override
  void initState() {
    super.initState();
    _prevText = widget.text;
    _staggerOrders = List<int>.filled(widget.text.length, 0);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncPulse();
  }

  @override
  void didUpdateWidget(covariant TodoFocusDigits oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.text != _prevText) {
      if (widget.text.length == _prevText.length) {
        final orders = List<int>.filled(widget.text.length, 0);
        var order = 0;
        for (var i = widget.text.length - 1; i >= 0; i--) {
          if (widget.text[i] != _prevText[i]) {
            orders[i] = order++;
          }
        }
        _staggerOrders = orders;
      } else {
        _staggerOrders = List<int>.filled(widget.text.length, 0);
      }
      _prevText = widget.text;
      _changeToken++;
    }
    if (oldWidget.paused != widget.paused ||
        oldWidget.pausePulse != widget.pausePulse) {
      _syncPulse();
    }
  }

  void _syncPulse() {
    final reduce = ExpressiveMotion.reduceMotion(context);
    final want = widget.paused && widget.pausePulse && !reduce;
    if (want) {
      if (!_pulse.isAnimating) {
        unawaited(_pulse.repeat());
      }
    } else {
      if (_pulse.isAnimating) _pulse.stop();
      _pulse.value = 0;
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduce = ExpressiveMotion.reduceMotion(context);
    final effectiveWeight = widget.paused
        ? math.max(100, (widget.weight * 0.52).round()).toDouble()
        : widget.weight.toDouble();
    final fallbackFont =
        Theme.of(context).textTheme.displayMedium?.fontFamily ??
        kAppBundledFontFamily;
    final motion = FocusMotionSpec.of(widget.motionScheme);
    final spatialSample = FocusMotionSpec.sampled(motion.def);
    final effectsSample = FocusMotionSpec.sampled(motion.ef);

    Widget buildLayer(Color textColor, double animatedWeight) {
      final style = TextStyle(
        fontFamily: kFocusDigitsFontFamily,
        fontFamilyFallback: <String>[fallbackFont],
        fontSize: widget.fontSize,
        height: 1.0,
        letterSpacing: -widget.fontSize * 0.005,
        color: textColor,
        fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
        fontVariations: <FontVariation>[
          FontVariation('wght', animatedWeight),
          FontVariation('wdth', widget.width.toDouble()),
          const FontVariation('opsz', 144),
        ],
      );
      final unitStyle = TextStyle(
        fontFamily: fallbackFont,
        fontSize: widget.fontSize * 0.32,
        fontWeight: FontWeight.w600,
        height: 1.0,
        color: textColor.withValues(alpha: textColor.a * 0.8),
      );
      final chars = widget.text.split('');
      return Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: <Widget>[
          for (var i = 0; i < chars.length; i++)
            _DigitSlot(
              char: chars[i],
              direction: widget.direction,
              style: style,
              animMode: reduce ? TodoFocusDigitAnim.none : widget.animMode,
              spatialCurve: spatialSample.curve,
              spatialDuration: reduce ? Duration.zero : spatialSample.duration,
              effectsDuration: reduce ? Duration.zero : effectsSample.duration,
              staggerOrder: i < _staggerOrders.length ? _staggerOrders[i] : 0,
              changeToken: _changeToken,
            ),
          if (widget.unit.isNotEmpty)
            Padding(
              padding: EdgeInsets.only(
                left: widget.fontSize * 0.12,
                bottom: widget.fontSize * 0.18,
              ),
              child: Text(widget.unit, style: unitStyle),
            ),
        ],
      );
    }

    return Semantics(
      container: true,
      liveRegion: false,
      label: widget.unit.isEmpty ? widget.text : '${widget.text}${widget.unit}',
      excludeSemantics: true,
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(end: effectiveWeight),
        duration: ExpressiveMotion.duration(
          context,
          ExpressiveMotion.focusColor,
        ),
        curve: const Cubic(0.2, 0, 0, 1),
        builder: (BuildContext context, double animatedWeight, Widget? _) {
          final base = buildLayer(widget.color, animatedWeight);
          final Widget stacked;
          if (widget.coverColor != null && widget.coverClipper != null) {
            stacked = Stack(
              alignment: Alignment.center,
              children: <Widget>[
                base,
                IgnorePointer(
                  child: ClipPath(
                    clipper: widget.coverClipper,
                    child: buildLayer(widget.coverColor!, animatedWeight),
                  ),
                ),
              ],
            );
          } else {
            stacked = base;
          }
          if (!widget.paused || !widget.pausePulse || reduce) return stacked;
          return AnimatedBuilder(
            animation: _pulse,
            builder: (BuildContext context, Widget? child) {
              // 50% 处平滑降到 0.42，100% 回到 1.0。
              final wave = 0.5 - 0.5 * math.cos(2 * math.pi * _pulse.value);
              return Opacity(opacity: 1.0 - 0.58 * wave, child: child);
            },
            child: stacked,
          );
        },
      ),
    );
  }
}

class _DigitSlot extends StatefulWidget {
  const _DigitSlot({
    required this.char,
    required this.direction,
    required this.style,
    required this.animMode,
    required this.spatialCurve,
    required this.spatialDuration,
    required this.effectsDuration,
    required this.staggerOrder,
    required this.changeToken,
  });

  final String char;
  final int direction;
  final TextStyle style;
  final TodoFocusDigitAnim animMode;
  final Curve spatialCurve;
  final Duration spatialDuration;
  final Duration effectsDuration;
  final int staggerOrder;
  final int changeToken;

  @override
  State<_DigitSlot> createState() => _DigitSlotState();
}

class _DigitSlotState extends State<_DigitSlot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    value: 1,
  );
  Timer? _delayTimer;
  String? _outgoing;
  late String _current = widget.char;
  int _dir = -1;
  DateTime? _lastSwap;

  @override
  void didUpdateWidget(covariant _DigitSlot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.char == _current) return;
    final now = DateTime.now();
    final rapid =
        _lastSwap != null && now.difference(_lastSwap!).inMilliseconds < 110;
    _lastSwap = now;

    _delayTimer?.cancel();
    if (widget.animMode == TodoFocusDigitAnim.none ||
        widget.spatialDuration == Duration.zero ||
        rapid) {
      _outgoing = null;
      _current = widget.char;
      _controller.value = 1;
      return;
    }

    _outgoing = _current;
    _current = widget.char;
    _dir = widget.direction;
    _controller.duration = widget.spatialDuration;
    _controller.value = 0;

    final delay = ExpressiveMotion.focusDigitStagger * widget.staggerOrder;
    if (delay == Duration.zero) {
      unawaited(_controller.forward());
    } else {
      _delayTimer = Timer(delay, () {
        if (mounted) unawaited(_controller.forward());
      });
    }
  }

  @override
  void dispose() {
    _delayTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isColon = _current == ':';
    final fontSize = widget.style.fontSize ?? 48;
    Widget buildText(String ch) {
      final t = Text(ch, style: widget.style);
      if (!isColon) return t;
      return Transform.translate(
        offset: Offset(0, -fontSize * 0.06),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: fontSize * 0.015),
          child: t,
        ),
      );
    }

    if (_outgoing == null || _controller.value >= 1) {
      return buildText(_current);
    }

    return AnimatedBuilder(
      animation: _controller,
      builder: (BuildContext context, Widget? _) {
        final raw = _controller.value;
        final sp = widget.spatialCurve.transform(raw);
        final efRatio = widget.spatialDuration.inMicroseconds <= 0
            ? 1.0
            : (raw *
                      widget.spatialDuration.inMicroseconds /
                      math.max(1, widget.effectsDuration.inMicroseconds))
                  .clamp(0.0, 1.0);
        final ef = Curves.easeOutCubic.transform(efRatio);
        final outChar = _outgoing!;

        Widget inWidget = buildText(_current);
        Widget outWidget = buildText(outChar);
        if (widget.animMode == TodoFocusDigitAnim.roll) {
          final off = fontSize * 0.64;
          final sign = _dir < 0 ? -1.0 : 1.0;
          inWidget = Transform.translate(
            offset: Offset(0, sign * off * (1 - sp)),
            child: Opacity(opacity: ef, child: inWidget),
          );
          outWidget = Transform.translate(
            offset: Offset(0, -sign * off * sp),
            child: Opacity(opacity: 1 - ef, child: outWidget),
          );
        } else {
          inWidget = Transform.scale(
            scale: 0.8 + 0.2 * sp,
            child: Opacity(opacity: ef, child: inWidget),
          );
          outWidget = Transform.scale(
            scale: 1.0 + 0.15 * sp,
            child: Opacity(opacity: 1 - ef, child: outWidget),
          );
        }

        return Stack(
          alignment: Alignment.center,
          clipBehavior: Clip.none,
          children: <Widget>[
            // 用不可见当前字占稳宽度，滚动时不抖动。
            Opacity(opacity: 0, child: buildText(_current)),
            outWidget,
            inWidget,
          ],
        );
      },
    );
  }
}
