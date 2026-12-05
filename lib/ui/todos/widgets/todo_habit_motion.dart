import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../../app/theme/app_fonts.dart';
import '../../../app/theme/expressive_motion.dart';

/// 每日打卡与成就共用的几何路径、数字字形与微交互原语。
///
/// 职责边界：纯视觉组件与路径构造器，不持有业务状态，也不触发数据库写操作；
/// 动画时长与曲线一律取自 [ExpressiveMotion]，并尊重系统减少动画设置。

/// 为打卡数字套用内置 Roboto Flex 可变数字字体与等宽特性（从主题样式派生，
/// 避免丢掉默认中文字体回退）。
TextStyle? habitDigitsStyle(
  TextStyle? base, {
  double width = 110,
  double? opticalSize,
  FontWeight? fontWeight,
  double? fontSize,
  double? height,
  Color? color,
}) {
  final weight = fontWeight ?? base?.fontWeight;
  return base?.copyWith(
    fontFamily: kFocusDigitsFontFamily,
    fontFamilyFallback: const <String>[kAppBundledFontFamily],
    fontSize: fontSize,
    fontWeight: fontWeight,
    height: height,
    color: color,
    fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
    fontVariations: <FontVariation>[
      if (weight != null) FontVariation.weight(weight.value.toDouble()),
      FontVariation.width(width),
      if (opticalSize != null) FontVariation.opticalSize(opticalSize),
    ],
  );
}

/// 打卡自定义容器内的无边框输入框装饰：显式清除全局 `InputDecorationTheme`
/// 自带的描边与填充（`InputDecoration.collapsed` 不会覆盖主题里的
/// `enabledBorder` / `focusedBorder`）。
InputDecoration habitBareInputDecoration({
  String? hintText,
  TextStyle? hintStyle,
  String? counterText,
  Duration? hintFadeDuration,
}) => InputDecoration(
  hintText: hintText,
  hintStyle: hintStyle,
  hintFadeDuration: hintFadeDuration,
  counterText: counterText,
  border: InputBorder.none,
  enabledBorder: InputBorder.none,
  focusedBorder: InputBorder.none,
  disabledBorder: InputBorder.none,
  errorBorder: InputBorder.none,
  focusedErrorBorder: InputBorder.none,
  filled: false,
  fillColor: Colors.transparent,
  isDense: true,
  contentPadding: EdgeInsets.zero,
);

/// 生成 M3 Expressive 饼干 / 有机花瓣闭合路径：
/// `r(a) = radius * (1 + amplitude * cos(lobes * a + rotation))`。
Path buildHabitCookiePath({
  required double cx,
  required double cy,
  required double radius,
  required double amplitude,
  required int lobes,
  double rotation = 0,
  int samples = 96,
}) {
  final path = Path();
  if (radius <= 0) return path;
  for (var i = 0; i <= samples; i++) {
    final a = (i / samples) * math.pi * 2;
    final rr = radius * (1 + amplitude * math.cos(lobes * a + rotation));
    final x = cx + rr * math.cos(a);
    final y = cy + rr * math.sin(a);
    if (i == 0) {
      path.moveTo(x, y);
    } else {
      path.lineTo(x, y);
    }
  }
  return path..close();
}

/// 带首尾留白的圆形轨道路径（从 12 点顺时针避开已完成波浪弧两端）。
Path buildHabitGappedTrackPath({
  required double cx,
  required double cy,
  required double radius,
  required double progress,
  required double gap,
}) {
  final path = Path();
  final rect = Rect.fromCircle(center: Offset(cx, cy), radius: radius);
  if (progress <= 0.004) {
    path.addOval(rect);
    return path;
  }
  final start = progress + gap;
  final end = 1.0 - gap;
  if (end - start <= 0.002) return path;
  path.addArc(
    rect,
    -math.pi / 2 + start * math.pi * 2,
    (end - start) * math.pi * 2,
  );
  return path;
}

/// 从 12 点顺时针绘制正弦波浪进度弧；弧长很短时自动收小波幅，起步不生硬。
Path buildHabitWavyArcPath({
  required double cx,
  required double cy,
  required double radius,
  required double amplitude,
  required int waves,
  required double progress,
  double phase = 0,
  int maxSamples = 160,
}) {
  final path = Path();
  final p = progress.clamp(0.0, 1.0);
  if (p <= 0.004) return path;
  final pts = math.max(10, (maxSamples * p).ceil());
  final amp = amplitude * math.min(1.0, p * 6.0);
  for (var i = 0; i <= pts; i++) {
    final t = (i / pts) * p;
    final ang = -math.pi / 2 + t * math.pi * 2;
    final rr = radius + amp * math.sin(waves * t * math.pi * 2 + phase);
    final x = cx + rr * math.cos(ang);
    final y = cy + rr * math.sin(ang);
    if (i == 0) {
      path.moveTo(x, y);
    } else {
      path.lineTo(x, y);
    }
  }
  return path;
}

/// 按笔画进度（0~1）提取对勾路径，用于达成态从左下描向右上。
Path buildHabitCheckmarkPath({
  required Offset start,
  required Offset mid,
  required Offset end,
  required double progress,
}) {
  final t = progress.clamp(0.0, 1.0);
  if (t <= 0) return Path();
  final full = Path()
    ..moveTo(start.dx, start.dy)
    ..lineTo(mid.dx, mid.dy)
    ..lineTo(end.dx, end.dy);
  if (t >= 1) return full;
  final out = Path();
  for (final metric in full.computeMetrics()) {
    out.addPath(metric.extractPath(0, metric.length * t), Offset.zero);
  }
  return out;
}

/// 九瓣有机饼干底徽章（打卡详情页头、打卡视图行首、成就“一路走来”共用）。
class HabitCookieBadge extends StatelessWidget {
  const HabitCookieBadge({
    super.key,
    required this.background,
    required this.foreground,
    required this.icon,
    this.size = 44,
    this.iconSize,
    this.lobes = 9,
    this.amplitude = 0.08,
    this.rotation = 0,
  });

  final Color background;
  final Color foreground;
  final FaIconData icon;
  final double size;
  final double? iconSize;
  final int lobes;
  final double amplitude;
  final double rotation;

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: size,
      child: CustomPaint(
        painter: _CookieBadgePainter(
          color: background,
          lobes: lobes,
          amplitude: amplitude,
          rotation: rotation,
        ),
        child: Center(
          child: FaIcon(icon, size: iconSize ?? size * 0.4, color: foreground),
        ),
      ),
    );
  }
}

class _CookieBadgePainter extends CustomPainter {
  const _CookieBadgePainter({
    required this.color,
    required this.lobes,
    required this.amplitude,
    required this.rotation,
  });

  final Color color;
  final int lobes;
  final double amplitude;
  final double rotation;

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final cy = size.height / 2;
    final r = size.shortestSide * (22 / 48);
    canvas.drawPath(
      buildHabitCookiePath(
        cx: cx,
        cy: cy,
        radius: r,
        amplitude: amplitude,
        lobes: lobes,
        rotation: rotation,
      ),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(_CookieBadgePainter old) =>
      old.color != color ||
      old.lobes != lobes ||
      old.amplitude != amplitude ||
      old.rotation != rotation;
}

/// 按压形变按钮壳（对齐设计稿 `.pr`）：按下时缩到 [pressedScale]、圆角收小到
/// [pressedRadius]，松手按 [ExpressiveMotion.habitPressCurve] 弹性回弹。
class HabitPressable extends StatefulWidget {
  const HabitPressable({
    super.key,
    required this.onTap,
    required this.child,
    this.onLongPress,
    this.borderRadius = 22,
    this.pressedRadius = 12,
    this.pressedScale = 0.95,
    this.backgroundColor,
    this.border,
    this.shadows,
    this.padding,
    this.minHeight,
    this.minWidth,
    this.semanticLabel,
    this.semanticPressed,
  });

  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final Widget child;
  final double borderRadius;
  final double pressedRadius;
  final double pressedScale;
  final Color? backgroundColor;
  final BoxBorder? border;
  final List<BoxShadow>? shadows;
  final EdgeInsetsGeometry? padding;
  final double? minHeight;
  final double? minWidth;
  final String? semanticLabel;
  final bool? semanticPressed;

  @override
  State<HabitPressable> createState() => _HabitPressableState();
}

class _HabitPressableState extends State<HabitPressable> {
  bool _pressed = false;

  void _setPressed(bool value) {
    if (_pressed == value) return;
    setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null || widget.onLongPress != null;
    final active = enabled && _pressed;
    final radius = BorderRadius.circular(
      active ? widget.pressedRadius : widget.borderRadius,
    );
    final pressDuration = ExpressiveMotion.duration(
      context,
      ExpressiveMotion.medium,
    );
    Widget body = AnimatedScale(
      scale: active ? widget.pressedScale : 1.0,
      duration: pressDuration,
      curve: ExpressiveMotion.habitPressCurve,
      child: AnimatedContainer(
        duration: ExpressiveMotion.duration(context, ExpressiveMotion.standard),
        curve: ExpressiveMotion.habitEffectsCurve,
        constraints: BoxConstraints(
          minHeight: widget.minHeight ?? 0,
          minWidth: widget.minWidth ?? 0,
        ),
        decoration: BoxDecoration(
          color: widget.backgroundColor,
          borderRadius: radius,
          border: widget.border,
          boxShadow: widget.shadows,
        ),
        child: Material(
          type: MaterialType.transparency,
          borderRadius: radius,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: widget.onTap,
            onLongPress: widget.onLongPress,
            onHighlightChanged: enabled ? _setPressed : null,
            borderRadius: radius,
            child: widget.padding == null
                ? widget.child
                : Padding(padding: widget.padding!, child: widget.child),
          ),
        ),
      ),
    );
    if (widget.semanticLabel != null || widget.semanticPressed != null) {
      body = Semantics(
        button: true,
        enabled: enabled,
        toggled: widget.semanticPressed,
        label: widget.semanticLabel,
        child: body,
      );
    }
    return body;
  }
}

/// 折叠展开容器（对齐设计稿 `.fold`）：用于详情自定义输入区与编辑面板无关分区的
/// 平滑收放（不包裹玻璃表面）。
class HabitFold extends StatelessWidget {
  const HabitFold({super.key, required this.open, required this.child});

  final bool open;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ClipRect(
      child: AnimatedSize(
        duration: ExpressiveMotion.durationNonZero(
          context,
          ExpressiveMotion.standard,
        ),
        curve: ExpressiveMotion.habitSpatialCurve,
        alignment: AlignmentDirectional.topCenter,
        child: open
            ? AnimatedOpacity(
                opacity: 1,
                duration: ExpressiveMotion.duration(
                  context,
                  ExpressiveMotion.medium,
                ),
                curve: ExpressiveMotion.habitEffectsCurve,
                child: child,
              )
            : const SizedBox(width: double.infinity, height: 0),
      ),
    );
  }
}

/// 呼吸状态圆点（对齐设计稿 `.pulse`）：用于计时打卡正在专注时的圆点；减少动画时
/// 静止不闪烁。
class HabitPulseDot extends StatefulWidget {
  const HabitPulseDot({
    super.key,
    required this.color,
    this.size = 8,
    this.animate = true,
  });

  final Color color;
  final double size;
  final bool animate;

  @override
  State<HabitPulseDot> createState() => _HabitPulseDotState();
}

class _HabitPulseDotState extends State<HabitPulseDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: ExpressiveMotion.habitPulseLoop,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(HabitPulseDot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.animate != widget.animate) _sync();
  }

  void _sync() {
    final shouldRun = widget.animate && !ExpressiveMotion.reduceMotion(context);
    if (shouldRun) {
      if (!_controller.isAnimating) {
        _controller.repeat(reverse: true);
      }
    } else {
      _controller
        ..stop()
        ..value = 0;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (BuildContext context, Widget? child) {
        final alpha =
            1.0 - 0.75 * Curves.easeInOut.transform(_controller.value);
        return Container(
          width: widget.size,
          height: widget.size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: widget.color.withValues(alpha: alpha),
          ),
        );
      },
    );
  }
}

/// 连接动作按钮组（对齐设计稿 `.seg`）：相邻按钮间距 3dp、外侧全圆角、内侧 8dp；
/// 选中或按下时该格弹性变宽（邻格让位）且圆角变成全圆角。
class HabitConnectedBar extends StatefulWidget {
  const HabitConnectedBar({
    super.key,
    required this.items,
    this.height = 56,
    this.gap = 3,
    this.innerRadius = 8,
    this.pressedFlexMultiplier = 1.35,
  });

  final List<HabitConnectedBarItem> items;
  final double height;
  final double gap;
  final double innerRadius;
  final double pressedFlexMultiplier;

  @override
  State<HabitConnectedBar> createState() => _HabitConnectedBarState();
}

class _HabitConnectedBarState extends State<HabitConnectedBar> {
  int? _pressedIndex;

  @override
  Widget build(BuildContext context) {
    final outer = widget.height / 2;
    final items = widget.items;
    final flexDuration = ExpressiveMotion.duration(
      context,
      ExpressiveMotion.standard,
    );
    final colorDuration = ExpressiveMotion.duration(
      context,
      ExpressiveMotion.standard,
    );
    return SizedBox(
      height: widget.height,
      child: Row(
        children: <Widget>[
          for (var i = 0; i < items.length; i++) ...<Widget>[
            if (i > 0) SizedBox(width: widget.gap),
            _AnimatedFlexSegment(
              flex:
                  items[i].flex *
                  (_pressedIndex == i ? widget.pressedFlexMultiplier : 1.0),
              duration: flexDuration,
              child: _buildSegment(
                context,
                item: items[i],
                index: i,
                count: items.length,
                outer: outer,
                colorDuration: colorDuration,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildSegment(
    BuildContext context, {
    required HabitConnectedBarItem item,
    required int index,
    required int count,
    required double outer,
    required Duration colorDuration,
  }) {
    final pressed = _pressedIndex == index && item.onTap != null;
    final fullRound = item.selected || pressed;
    final first = index == 0;
    final last = index == count - 1;
    final radius = fullRound
        ? BorderRadius.circular(outer)
        : BorderRadiusDirectional.horizontal(
            start: Radius.circular(first ? outer : widget.innerRadius),
            end: Radius.circular(last ? outer : widget.innerRadius),
          ).resolve(Directionality.of(context));
    final enabled = item.onTap != null;
    Widget button = AnimatedContainer(
      duration: colorDuration,
      curve: ExpressiveMotion.habitEffectsCurve,
      height: widget.height,
      decoration: BoxDecoration(
        color: enabled
            ? item.background
            : item.background.withValues(alpha: 0.45),
        borderRadius: radius,
      ),
      child: Material(
        type: MaterialType.transparency,
        borderRadius: radius,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: item.onTap,
          onHighlightChanged: enabled
              ? (bool value) {
                  setState(() {
                    if (value) {
                      _pressedIndex = index;
                    } else if (_pressedIndex == index) {
                      _pressedIndex = null;
                    }
                  });
                }
              : null,
          borderRadius: radius,
          child: Center(
            child: DefaultTextStyle.merge(
              style: TextStyle(
                color: enabled
                    ? item.foreground
                    : item.foreground.withValues(alpha: 0.42),
              ),
              child: IconTheme.merge(
                data: IconThemeData(
                  color: enabled
                      ? item.foreground
                      : item.foreground.withValues(alpha: 0.42),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: item.child,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    if (item.tooltip != null) {
      button = Tooltip(message: item.tooltip!, child: button);
    }
    return Semantics(
      button: true,
      enabled: enabled,
      selected: item.selected,
      label: item.semanticLabel ?? item.tooltip,
      child: button,
    );
  }
}

@immutable
class HabitConnectedBarItem {
  const HabitConnectedBarItem({
    required this.background,
    required this.foreground,
    required this.child,
    this.onTap,
    this.flex = 1.0,
    this.selected = false,
    this.tooltip,
    this.semanticLabel,
  });

  final Color background;
  final Color foreground;
  final Widget child;
  final VoidCallback? onTap;
  final double flex;
  final bool selected;
  final String? tooltip;
  final String? semanticLabel;
}

class _AnimatedFlexSegment extends StatelessWidget {
  const _AnimatedFlexSegment({
    required this.flex,
    required this.duration,
    required this.child,
  });

  final double flex;
  final Duration duration;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (duration == Duration.zero) {
      return Expanded(flex: (flex * 1000).round(), child: child);
    }
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(end: flex),
      duration: duration,
      curve: ExpressiveMotion.habitPressCurve,
      builder: (BuildContext context, double value, Widget? child) =>
          Expanded(flex: math.max(100, (value * 1000).round()), child: child!),
      child: child,
    );
  }
}
