import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../../../app/theme/expressive_motion.dart';
import '../../../widgets/glass/glass_reveal.dart';
import '../../models/diary_card_style/diary_card_style.dart';
import '../diary_card/diary_card_cover.dart';

/// 左侧时间轨道固定列宽、轨道到卡片的水平间距及时间线页左右边距。
const double kTimelineRailWidth = 48;
const double kTimelineRailGap = 10;
const double kTimelineHorizontalPadding = 12;

/// 根据节点尺寸枚举返回对应直径（`小 20 / 中 28 / 大 36`）。
double timelineNodeExtent(TimelineNodeSize size) => switch (size) {
  TimelineNodeSize.s => 20,
  TimelineNodeSize.m => 28,
  TimelineNodeSize.l => 36,
};

/// 根据疏密档位返回卡片内边距与条目垂直间距。
({EdgeInsets cardPadding, double rowBottomGap}) timelineDensityMetrics(
  TimelineDensity density,
) => switch (density) {
  TimelineDensity.compact => (
    cardPadding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
    rowBottomGap: 8,
  ),
  TimelineDensity.standard => (
    cardPadding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
    rowBottomGap: 14,
  ),
  TimelineDensity.relaxed => (
    cardPadding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
    rowBottomGap: 22,
  ),
};

/// 时间线行通用骨架：左侧 48dp 轨道 + 节点，右侧自适应内容。
class TimelineRailRow extends StatelessWidget {
  const TimelineRailRow({
    super.key,
    required this.railStyle,
    required this.isTodayRail,
    required this.connectTop,
    required this.connectBottom,
    required this.node,
    required this.child,
    this.nodeTopOffset = 10,
    this.nodeExtent = 28,
    this.bottomGap = 14,
  });

  final TimelineRailStyle railStyle;
  final bool isTodayRail;
  final bool connectTop;
  final bool connectBottom;
  final Widget node;
  final Widget child;
  final double nodeTopOffset;
  final double nodeExtent;
  final double bottomGap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final railColor = isTodayRail
        ? colorScheme.primary.withValues(alpha: 0.45)
        : colorScheme.outlineVariant;

    final minRowHeight = nodeTopOffset + nodeExtent + bottomGap;

    // 使用 Stack + PositionedDirectional 替代 IntrinsicHeight：
    // 右侧内容卡片内置 LayoutBuilder（正文折叠检测、多图栅格、日期锚断点），
    // Flutter 中 IntrinsicHeight 不能包裹 LayoutBuilder，且 Stack 单遍布局性能更优。
    return Stack(
      clipBehavior: Clip.none,
      children: <Widget>[
        ConstrainedBox(
          constraints: BoxConstraints(minHeight: minRowHeight),
          child: Padding(
            padding: EdgeInsetsDirectional.only(
              start: kTimelineRailWidth + kTimelineRailGap,
              bottom: bottomGap,
            ),
            child: child,
          ),
        ),
        PositionedDirectional(
          start: 0,
          top: 0,
          bottom: 0,
          width: kTimelineRailWidth,
          // 左侧轨道与节点不在玻璃表面内，通过 GlassRevealContent 与右侧玻璃卡片
          // 同步淡入淡出（玻璃表面本身不进入 Opacity）。
          child: GlassRevealContent(
            child: CustomPaint(
              painter: railStyle == TimelineRailStyle.none
                  ? null
                  : _TimelineRailLinePainter(
                      color: railColor,
                      dashed: railStyle == TimelineRailStyle.dashed,
                      connectTop: connectTop,
                      connectBottom: connectBottom,
                      nodeCenterY: nodeTopOffset + nodeExtent / 2,
                      nodeClearance: nodeExtent / 2 + 4,
                    ),
              child: Align(
                alignment: Alignment.topCenter,
                child: Padding(
                  padding: EdgeInsets.only(top: nodeTopOffset),
                  child: node,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _TimelineRailLinePainter extends CustomPainter {
  const _TimelineRailLinePainter({
    required this.color,
    required this.dashed,
    required this.connectTop,
    required this.connectBottom,
    required this.nodeCenterY,
    required this.nodeClearance,
  });

  final Color color;
  final bool dashed;
  final bool connectTop;
  final bool connectBottom;
  final double nodeCenterY;
  final double nodeClearance;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    final x = size.width / 2;

    if (connectTop) {
      final topEnd = math.max(0.0, nodeCenterY - nodeClearance);
      if (topEnd > 0) {
        _drawSegment(canvas, paint, x, 0, topEnd);
      }
    }
    if (connectBottom) {
      final bottomStart = math.min(size.height, nodeCenterY + nodeClearance);
      if (bottomStart < size.height) {
        _drawSegment(canvas, paint, x, bottomStart, size.height);
      }
    }
  }

  void _drawSegment(
    Canvas canvas,
    Paint paint,
    double x,
    double y1,
    double y2,
  ) {
    if (!dashed) {
      canvas.drawLine(Offset(x, y1), Offset(x, y2), paint);
      return;
    }
    const dash = 4.0;
    const gap = 4.0;
    var y = y1;
    while (y < y2) {
      final end = math.min(y + dash, y2);
      canvas.drawLine(Offset(x, y), Offset(x, end), paint);
      y += dash + gap;
    }
  }

  @override
  bool shouldRepaint(_TimelineRailLinePainter oldDelegate) =>
      oldDelegate.color != color ||
      oldDelegate.dashed != dashed ||
      oldDelegate.connectTop != connectTop ||
      oldDelegate.connectBottom != connectBottom ||
      oldDelegate.nodeCenterY != nodeCenterY ||
      oldDelegate.nodeClearance != nodeClearance;
}

/// 日记条目节点：按 `style.node` 呈现 5 种外观，并在多选态下按波浪延迟变形为勾选圆。
class TimelinePostNode extends StatelessWidget {
  const TimelinePostNode({
    super.key,
    required this.nodeStyle,
    required this.nodeSize,
    required this.showHalo,
    required this.isSelectionMode,
    required this.isSelected,
    required this.postIndex,
    this.moodSlot,
    this.moodEmoji,
    this.moodColor,
    this.clockLabel,
    this.thumbSource,
    this.onToggleSelect,
  });

  final TimelineNodeStyle nodeStyle;
  final TimelineNodeSize nodeSize;
  final bool showHalo;
  final bool isSelectionMode;
  final bool isSelected;
  final int postIndex;
  final int? moodSlot;
  final String? moodEmoji;
  final Color? moodColor;
  final String? clockLabel;
  final String? thumbSource;
  final VoidCallback? onToggleSelect;

  @override
  Widget build(BuildContext context) {
    final extent = timelineNodeExtent(nodeSize);
    final Widget normalNode = _buildNormalNode(context, extent);
    final Widget withHalo = showHalo && !isSelectionMode
        ? TimelineBreathingHalo(
            color: moodColor ?? Theme.of(context).colorScheme.primary,
            extent: extent,
            child: normalNode,
          )
        : normalNode;

    if (!isSelectionMode) {
      return withHalo;
    }

    return _TimelineSelectionMorphNode(
      selected: isSelected,
      staggerIndex: postIndex,
      extent: math.max(24, extent),
      onTap: onToggleSelect,
      fallback: withHalo,
    );
  }

  Widget _buildNormalNode(BuildContext context, double extent) {
    final colorScheme = Theme.of(context).colorScheme;
    final accent = moodColor ?? colorScheme.primary;

    switch (nodeStyle) {
      case TimelineNodeStyle.face:
        if (moodSlot == null) {
          return _DotNode(color: colorScheme.outline, extent: extent * 0.42);
        }
        return Container(
          width: extent,
          height: extent,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: accent.withValues(alpha: 0.16),
            border: Border.all(color: accent, width: 1.6),
          ),
          child: CustomPaint(
            painter: _MinimalMoodFacePainter(slot: moodSlot!, color: accent),
          ),
        );

      case TimelineNodeStyle.emoji:
        final symbol = moodEmoji?.trim();
        if (symbol == null || symbol.isEmpty) {
          return _DotNode(color: accent, extent: extent * 0.42);
        }
        return Container(
          width: extent,
          height: extent,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: accent.withValues(alpha: 0.16),
            borderRadius: BorderRadius.circular(extent * 0.34),
            border: Border.all(color: accent.withValues(alpha: 0.42), width: 1),
          ),
          child: Text(
            symbol,
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(fontSize: extent * 0.54, height: 1),
          ),
        );

      case TimelineNodeStyle.dot:
        final dotDiameter = switch (nodeSize) {
          TimelineNodeSize.s => 9.0,
          TimelineNodeSize.m => 12.0,
          TimelineNodeSize.l => 16.0,
        };
        return _DotNode(color: accent, extent: dotDiameter);

      case TimelineNodeStyle.time:
        return Container(
          width: 46,
          height: 22,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: colorScheme.secondaryContainer,
            borderRadius: BorderRadius.circular(11),
          ),
          child: Text(
            clockLabel ?? '--:--',
            maxLines: 1,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
              color: colorScheme.onSecondaryContainer,
              fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
            ),
          ),
        );

      case TimelineNodeStyle.thumb:
        final src = thumbSource?.trim();
        if (src == null || src.isEmpty) {
          return _DotNode(color: accent, extent: extent * 0.44);
        }
        return Container(
          width: extent,
          height: extent,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(extent * 0.32),
            border: Border.all(color: colorScheme.surface, width: 1.5),
          ),
          child: DiaryCardCoverImage(
            source: src,
            width: extent,
            height: extent,
            radius: extent * 0.28,
          ),
        );
    }
  }
}

class _DotNode extends StatelessWidget {
  const _DotNode({required this.color, required this.extent});

  final Color color;
  final double extent;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: extent,
      height: extent,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: color,
        border: Border.all(
          color: Theme.of(context).colorScheme.surface,
          width: 1.8,
        ),
      ),
    );
  }
}

class _MinimalMoodFacePainter extends CustomPainter {
  const _MinimalMoodFacePainter({required this.slot, required this.color});

  final int slot;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final eyePaint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;
    final r = math.max(1.1, w * 0.068);
    canvas.drawCircle(Offset(w * 0.37, h * 0.42), r, eyePaint);
    canvas.drawCircle(Offset(w * 0.63, h * 0.42), r, eyePaint);

    final mouthPaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1.3, w * 0.065)
      ..strokeCap = StrokeCap.round;

    final path = Path();
    if (slot >= 7) {
      path.moveTo(w * 0.35, h * 0.60);
      path.quadraticBezierTo(w * 0.50, h * 0.74, w * 0.65, h * 0.60);
    } else if (slot >= 5) {
      path.moveTo(w * 0.37, h * 0.64);
      path.lineTo(w * 0.63, h * 0.64);
    } else {
      path.moveTo(w * 0.35, h * 0.69);
      path.quadraticBezierTo(w * 0.50, h * 0.56, w * 0.65, h * 0.69);
    }
    canvas.drawPath(path, mouthPaint);
  }

  @override
  bool shouldRepaint(_MinimalMoodFacePainter oldDelegate) =>
      oldDelegate.slot != slot || oldDelegate.color != color;
}

/// 最新一篇心情节点的呼吸光晕（2.4s 循环，尊重系统减少动画与 TickerMode）。
class TimelineBreathingHalo extends StatefulWidget {
  const TimelineBreathingHalo({
    super.key,
    required this.color,
    required this.extent,
    required this.child,
  });

  final Color color;
  final double extent;
  final Widget child;

  @override
  State<TimelineBreathingHalo> createState() => _TimelineBreathingHaloState();
}

class _TimelineBreathingHaloState extends State<TimelineBreathingHalo>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: ExpressiveMotion.timelineHaloLoop,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncTicker();
  }

  void _syncTicker() {
    final active =
        !ExpressiveMotion.reduceMotion(context) &&
        TickerMode.valuesOf(context).enabled;
    if (active) {
      if (!_controller.isAnimating) {
        _controller.repeat();
      }
    } else {
      _controller.stop();
      _controller.value = 0;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (ExpressiveMotion.reduceMotion(context)) {
      return widget.child;
    }
    return SizedBox(
      width: widget.extent,
      height: widget.extent,
      child: Stack(
        alignment: Alignment.center,
        clipBehavior: Clip.none,
        children: <Widget>[
          AnimatedBuilder(
            animation: _controller,
            builder: (BuildContext context, Widget? _) {
              final t = Curves.easeOut.transform(_controller.value);
              final scale = 1.0 + 0.55 * t;
              final alpha = (1.0 - t) * 0.36;
              return Transform.scale(
                scale: scale,
                child: Container(
                  width: widget.extent,
                  height: widget.extent,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: widget.color.withValues(alpha: alpha),
                      width: 2,
                    ),
                  ),
                ),
              );
            },
          ),
          widget.child,
        ],
      ),
    );
  }
}

/// 多选态节点波浪变形：延迟 `staggerIndex * 20ms` 弹入勾选圆。
class _TimelineSelectionMorphNode extends StatefulWidget {
  const _TimelineSelectionMorphNode({
    required this.selected,
    required this.staggerIndex,
    required this.extent,
    required this.fallback,
    this.onTap,
  });

  final bool selected;
  final int staggerIndex;
  final double extent;
  final Widget fallback;
  final VoidCallback? onTap;

  @override
  State<_TimelineSelectionMorphNode> createState() =>
      _TimelineSelectionMorphNodeState();
}

class _TimelineSelectionMorphNodeState
    extends State<_TimelineSelectionMorphNode> {
  bool _entered = false;

  @override
  void initState() {
    super.initState();
    final delayMs =
        ExpressiveMotion.timelineSelectStagger.inMilliseconds *
        widget.staggerIndex.clamp(0, 12);
    if (delayMs == 0) {
      _entered = true;
    } else {
      Future<void>.delayed(
        ExpressiveMotion.timelineSelectStagger *
            widget.staggerIndex.clamp(0, 12),
        () {
          if (mounted) {
            setState(() => _entered = true);
          }
        },
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final reduce = ExpressiveMotion.reduceMotion(context);
    final showCheck = reduce || _entered;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onTap,
      child: AnimatedSwitcher(
        duration: ExpressiveMotion.duration(context, ExpressiveMotion.fast),
        switchInCurve: ExpressiveMotion.timelineNodePopCurve,
        transitionBuilder: (Widget child, Animation<double> anim) =>
            ScaleTransition(scale: anim, child: child),
        child: showCheck
            ? AnimatedContainer(
                key: ValueKey<bool>(widget.selected),
                duration: ExpressiveMotion.duration(
                  context,
                  ExpressiveMotion.fast,
                ),
                width: 24,
                height: 24,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: widget.selected
                      ? colorScheme.primary
                      : colorScheme.surface,
                  border: Border.all(
                    color: widget.selected
                        ? colorScheme.primary
                        : colorScheme.outline,
                    width: 2,
                  ),
                ),
                child: widget.selected
                    ? FaIcon(
                        FontAwesomeIcons.check,
                        size: 11,
                        color: colorScheme.onPrimary,
                      )
                    : null,
              )
            : widget.fallback,
      ),
    );
  }
}

/// 虚线圆节点（用于“此刻”新建入口与未解封时间胶囊）。
class TimelineDashedCircleNode extends StatelessWidget {
  const TimelineDashedCircleNode({
    super.key,
    required this.diameter,
    required this.borderColor,
    required this.fillColor,
    required this.child,
  });

  final double diameter;
  final Color borderColor;
  final Color fillColor;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: diameter,
      height: diameter,
      child: CustomPaint(
        painter: _DashedCirclePainter(
          borderColor: borderColor,
          fillColor: fillColor,
        ),
        child: Center(child: child),
      ),
    );
  }
}

class _DashedCirclePainter extends CustomPainter {
  const _DashedCirclePainter({
    required this.borderColor,
    required this.fillColor,
  });

  final Color borderColor;
  final Color fillColor;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide / 2 - 1;
    canvas.drawCircle(center, radius, Paint()..color = fillColor);

    final stroke = Paint()
      ..color = borderColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round;
    const segments = 12;
    const sweep = math.pi * 2 / segments;
    final rect = Rect.fromCircle(center: center, radius: radius);
    for (var i = 0; i < segments; i += 1) {
      canvas.drawArc(rect, i * sweep, sweep * 0.56, false, stroke);
    }
  }

  @override
  bool shouldRepaint(_DashedCirclePainter oldDelegate) =>
      oldDelegate.borderColor != borderColor ||
      oldDelegate.fillColor != fillColor;
}
