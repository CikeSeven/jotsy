import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../../app/theme/app_fonts.dart';
import '../../../app/theme/expressive_motion.dart';
import '../models/todo_focus_settings.dart';
import '../viewmodels/todo_focus_motion.dart';
import '../viewmodels/todo_focus_palette.dart';

/// 专注页 M3E 连接按钮组条目。
class FocusSegmentItem<T> {
  const FocusSegmentItem({required this.value, required this.label, this.icon});

  final T value;
  final String label;
  final FaIconData? icon;
}

/// 专注页专属 M3E 连接按钮组：首尾外圆角 20dp、内圆角 8dp、选中态弹变为全圆 20dp
/// `ph` 底 + `onPh` 字，按压微缩 0.95 并收紧圆角至 12dp。
class FocusConnectedGroup<T> extends StatelessWidget {
  const FocusConnectedGroup({
    super.key,
    required this.items,
    required this.selected,
    required this.colors,
    required this.motionScheme,
    required this.onSelect,
    this.expand = false,
    this.useDigitsFont = false,
  });

  final List<FocusSegmentItem<T>> items;
  final T selected;
  final TodoFocusColors colors;
  final TodoFocusMotionScheme motionScheme;
  final ValueChanged<T> onSelect;
  final bool expand;
  final bool useDigitsFont;

  @override
  Widget build(BuildContext context) {
    final children = <Widget>[];
    for (var i = 0; i < items.length; i++) {
      if (i > 0) children.add(const SizedBox(width: 3));
      final item = items[i];
      final tile = _FocusSegmentButton(
        label: item.label,
        icon: item.icon,
        selected: item.value == selected,
        first: i == 0,
        last: i == items.length - 1,
        colors: colors,
        motionScheme: motionScheme,
        useDigitsFont: useDigitsFont,
        compact: expand,
        onTap: () => onSelect(item.value),
      );
      children.add(expand ? Expanded(child: tile) : tile);
    }
    return Row(
      mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
      children: children,
    );
  }
}

class _FocusSegmentButton extends StatefulWidget {
  const _FocusSegmentButton({
    required this.label,
    required this.selected,
    required this.first,
    required this.last,
    required this.colors,
    required this.motionScheme,
    required this.useDigitsFont,
    required this.compact,
    required this.onTap,
    this.icon,
  });

  final String label;
  final FaIconData? icon;
  final bool selected;
  final bool first;
  final bool last;
  final TodoFocusColors colors;
  final TodoFocusMotionScheme motionScheme;
  final bool useDigitsFont;
  final bool compact;
  final VoidCallback onTap;

  @override
  State<_FocusSegmentButton> createState() => _FocusSegmentButtonState();
}

class _FocusSegmentButtonState extends State<_FocusSegmentButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final reduce = ExpressiveMotion.reduceMotion(context);
    final fast = FocusMotionSpec.sampled(
      FocusMotionSpec.of(widget.motionScheme).fast,
    );
    final BorderRadius radius;
    if (_pressed) {
      radius = BorderRadius.circular(12);
    } else if (widget.selected) {
      radius = BorderRadius.circular(20);
    } else {
      const outer = Radius.circular(20);
      const inner = Radius.circular(8);
      radius = BorderRadiusDirectional.horizontal(
        start: widget.first ? outer : inner,
        end: widget.last ? outer : inner,
      ).resolve(Directionality.of(context));
    }

    final bg = widget.selected ? widget.colors.ph : widget.colors.surfHigh;
    final fg = widget.selected ? widget.colors.onPh : widget.colors.onSurface;
    final fallback =
        theme.textTheme.labelLarge?.fontFamily ?? kAppBundledFontFamily;

    return Semantics(
      selected: widget.selected,
      button: true,
      label: widget.label,
      excludeSemantics: true,
      child: AnimatedScale(
        scale: _pressed ? 0.95 : 1.0,
        duration: reduce ? Duration.zero : fast.duration,
        curve: fast.curve,
        child: AnimatedContainer(
          duration: reduce ? Duration.zero : fast.duration,
          curve: fast.curve,
          constraints: BoxConstraints(
            minWidth: widget.compact ? 0 : 52,
            minHeight: 40,
          ),
          decoration: BoxDecoration(color: bg, borderRadius: radius),
          child: Material(
            type: MaterialType.transparency,
            borderRadius: radius,
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: widget.onTap,
              onHighlightChanged: (bool v) {
                if (_pressed != v) setState(() => _pressed = v);
              },
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: widget.compact ? 8 : 14,
                ),
                child: SizedBox(
                  height: 40,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: <Widget>[
                      if (widget.icon != null) ...<Widget>[
                        FaIcon(widget.icon!, size: 13, color: fg),
                        const SizedBox(width: 6),
                      ],
                      Flexible(
                        child: Text(
                          widget.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelLarge?.copyWith(
                            fontFamily: widget.useDigitsFont
                                ? kFocusDigitsFontFamily
                                : null,
                            fontFamilyFallback: widget.useDigitsFont
                                ? <String>[fallback]
                                : null,
                            fontSize: widget.useDigitsFont ? 14.5 : 14,
                            fontWeight: FontWeight.w600,
                            color: fg,
                            fontFeatures: const <FontFeature>[
                              FontFeature.tabularFigures(),
                            ],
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
      ),
    );
  }
}

/// 专注自定义面板 M3E 粗轨道滑块：16dp 粗轨道 + 44dp 竖条滑块（拖动收细至 2dp）+
/// 离散停靠点 + 拖动上方气泡数值提示。
class FocusExpressiveSlider extends StatefulWidget {
  const FocusExpressiveSlider({
    super.key,
    required this.label,
    required this.valueText,
    required this.ratio,
    required this.colors,
    required this.motionScheme,
    required this.onChangedRatio,
    this.stopsCount,
  });

  final String label;
  final String valueText;

  /// 当前归一化位置（0..1）。
  final double ratio;
  final TodoFocusColors colors;
  final TodoFocusMotionScheme motionScheme;
  final ValueChanged<double> onChangedRatio;

  /// 若提供且 ≤ 13，轨道上画出停靠圆点。
  final int? stopsCount;

  @override
  State<FocusExpressiveSlider> createState() => _FocusExpressiveSliderState();
}

class _FocusExpressiveSliderState extends State<FocusExpressiveSlider> {
  bool _dragging = false;

  void _updateFromDx(double dx, double width) {
    if (width <= 0) return;
    widget.onChangedRatio((dx / width).clamp(0.0, 1.0));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final reduce = ExpressiveMotion.reduceMotion(context);
    final fast = FocusMotionSpec.sampled(
      FocusMotionSpec.of(widget.motionScheme).fast,
    );
    final ratio = widget.ratio.clamp(0.0, 1.0);
    final showStops =
        widget.stopsCount != null &&
        widget.stopsCount! > 1 &&
        widget.stopsCount! <= 13;

    return Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: <Widget>[
              Expanded(
                child: Text(
                  widget.label,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontSize: 15,
                    fontWeight: FontWeight.w500,
                    color: widget.colors.onSurface,
                  ),
                ),
              ),
              Text(
                widget.valueText,
                style: theme.textTheme.labelMedium?.copyWith(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: widget.colors.ph,
                  fontFeatures: const <FontFeature>[
                    FontFeature.tabularFigures(),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          LayoutBuilder(
            builder: (BuildContext context, BoxConstraints constraints) {
              final w = constraints.maxWidth;
              final thumbX = ratio * w;
              final activeW = (thumbX - 6).clamp(0.0, w);
              final inactiveW = ((1 - ratio) * w - 6).clamp(0.0, w);
              final thumbW = _dragging ? 2.0 : 4.0;

              return Semantics(
                slider: true,
                label: widget.label,
                value: widget.valueText,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onHorizontalDragDown: (DragDownDetails d) {
                    setState(() => _dragging = true);
                    _updateFromDx(d.localPosition.dx, w);
                  },
                  onHorizontalDragUpdate: (DragUpdateDetails d) =>
                      _updateFromDx(d.localPosition.dx, w),
                  onHorizontalDragEnd: (_) => setState(() => _dragging = false),
                  onHorizontalDragCancel: () =>
                      setState(() => _dragging = false),
                  onTapDown: (TapDownDetails d) {
                    _updateFromDx(d.localPosition.dx, w);
                  },
                  child: SizedBox(
                    height: 44,
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: <Widget>[
                        if (activeW > 0)
                          Positioned(
                            left: 0,
                            top: 14,
                            width: activeW,
                            height: 16,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: widget.colors.ph,
                                borderRadius: const BorderRadius.horizontal(
                                  left: Radius.circular(8),
                                  right: Radius.circular(3),
                                ),
                              ),
                            ),
                          ),
                        if (inactiveW > 0)
                          Positioned(
                            right: 0,
                            top: 14,
                            width: inactiveW,
                            height: 16,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: widget.colors.phC,
                                borderRadius: const BorderRadius.horizontal(
                                  left: Radius.circular(3),
                                  right: Radius.circular(8),
                                ),
                              ),
                            ),
                          ),
                        if (showStops)
                          for (var i = 0; i < widget.stopsCount!; i++)
                            Positioned(
                              left: (i / (widget.stopsCount! - 1) * w - 2)
                                  .clamp(2.0, (w - 6).clamp(2.0, w)),
                              top: 20,
                              child: IgnorePointer(
                                child: Container(
                                  width: 4,
                                  height: 4,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color:
                                        i / (widget.stopsCount! - 1) <
                                            ratio - 0.001
                                        ? widget.colors.onPh
                                        : widget.colors.ph,
                                  ),
                                ),
                              ),
                            ),
                        Positioned(
                          left: (thumbX - thumbW / 2).clamp(0.0, w - thumbW),
                          top: 0,
                          height: 44,
                          child: AnimatedContainer(
                            duration: reduce ? Duration.zero : fast.duration,
                            curve: fast.curve,
                            width: thumbW,
                            decoration: BoxDecoration(
                              color: widget.colors.ph,
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                        ),
                        // 拖动气泡
                        if (_dragging)
                          Positioned(
                            left: (thumbX - 42).clamp(
                              0.0,
                              (w - 84).clamp(0, w),
                            ),
                            bottom: 48,
                            child: IgnorePointer(
                              child: Container(
                                constraints: const BoxConstraints(minWidth: 52),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 7,
                                ),
                                decoration: BoxDecoration(
                                  color: widget.colors.scheme.inverseSurface,
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                alignment: Alignment.center,
                                child: Text(
                                  widget.valueText,
                                  style: theme.textTheme.labelMedium?.copyWith(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                    color:
                                        widget.colors.scheme.onInverseSurface,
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
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

/// 专注自定义面板 M3E 开关行（52×32 轨道 + 16→24 带对勾圆柄，按压圆柄变宽至 28dp）。
class FocusExpressiveSwitchRow extends StatefulWidget {
  const FocusExpressiveSwitchRow({
    super.key,
    required this.title,
    this.subtitle,
    required this.value,
    required this.colors,
    required this.motionScheme,
    required this.onChanged,
  });

  final String title;
  final String? subtitle;
  final bool value;
  final TodoFocusColors colors;
  final TodoFocusMotionScheme motionScheme;
  final ValueChanged<bool> onChanged;

  @override
  State<FocusExpressiveSwitchRow> createState() =>
      _FocusExpressiveSwitchRowState();
}

class _FocusExpressiveSwitchRowState extends State<FocusExpressiveSwitchRow> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final reduce = ExpressiveMotion.reduceMotion(context);
    final fast = FocusMotionSpec.sampled(
      FocusMotionSpec.of(widget.motionScheme).fast,
    );
    final on = widget.value;
    final knobSize = _pressed ? 28.0 : (on ? 24.0 : 16.0);
    final knobCenterX = on ? 36.0 : 16.0;

    return Semantics(
      toggled: on,
      label: widget.title,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () {
          unawaited(HapticFeedback.selectionClick());
          widget.onChanged(!on);
        },
        onHighlightChanged: (bool v) {
          if (_pressed != v) setState(() => _pressed = v);
        },
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text(
                        widget.title,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontSize: 15,
                          fontWeight: FontWeight.w500,
                          color: widget.colors.onSurface,
                          height: 1.3,
                        ),
                      ),
                      if (widget.subtitle != null &&
                          widget.subtitle!.isNotEmpty) ...<Widget>[
                        const SizedBox(height: 2),
                        Text(
                          widget.subtitle!,
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontSize: 12.5,
                            color: widget.colors.onSurfaceV,
                            height: 1.4,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 16),
                AnimatedContainer(
                  duration: ExpressiveMotion.duration(
                    context,
                    ExpressiveMotion.fast,
                  ),
                  curve: ExpressiveMotion.effects,
                  width: 52,
                  height: 32,
                  decoration: BoxDecoration(
                    color: on
                        ? widget.colors.ph
                        : widget.colors.scheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(16),
                    border: on
                        ? null
                        : Border.all(
                            color: widget.colors.scheme.outline,
                            width: 2,
                          ),
                  ),
                  child: Stack(
                    children: <Widget>[
                      AnimatedPositioned(
                        duration: reduce ? Duration.zero : fast.duration,
                        curve: fast.curve,
                        left: knobCenterX - knobSize / 2,
                        top: 16 - knobSize / 2,
                        width: knobSize,
                        height: knobSize,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: on
                                ? widget.colors.onPh
                                : widget.colors.scheme.outline,
                            shape: BoxShape.circle,
                          ),
                          child: Center(
                            child: AnimatedOpacity(
                              opacity: on ? 1 : 0,
                              duration: ExpressiveMotion.duration(
                                context,
                                ExpressiveMotion.fast,
                              ),
                              child: FaIcon(
                                FontAwesomeIcons.check,
                                size: 12,
                                color: widget.colors.ph,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 专注自定义面板滤选胶囊组（环境声选择）。
class FocusChoiceChips<T> extends StatelessWidget {
  const FocusChoiceChips({
    super.key,
    required this.items,
    required this.selected,
    required this.colors,
    required this.motionScheme,
    required this.onSelect,
  });

  final List<FocusSegmentItem<T>> items;
  final T selected;
  final TodoFocusColors colors;
  final TodoFocusMotionScheme motionScheme;
  final ValueChanged<T> onSelect;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: <Widget>[
        for (final item in items)
          _FocusFilterChip(
            label: item.label,
            icon: item.icon,
            selected: item.value == selected,
            colors: colors,
            motionScheme: motionScheme,
            onTap: () => onSelect(item.value),
          ),
      ],
    );
  }
}

class _FocusFilterChip extends StatefulWidget {
  const _FocusFilterChip({
    required this.label,
    required this.selected,
    required this.colors,
    required this.motionScheme,
    required this.onTap,
    this.icon,
  });

  final String label;
  final FaIconData? icon;
  final bool selected;
  final TodoFocusColors colors;
  final TodoFocusMotionScheme motionScheme;
  final VoidCallback onTap;

  @override
  State<_FocusFilterChip> createState() => _FocusFilterChipState();
}

class _FocusFilterChipState extends State<_FocusFilterChip> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final reduce = ExpressiveMotion.reduceMotion(context);
    final fast = FocusMotionSpec.sampled(
      FocusMotionSpec.of(widget.motionScheme).fast,
    );
    final radius = widget.selected ? 19.0 : 12.0;
    final bg = widget.selected ? widget.colors.phC : Colors.transparent;
    final fg = widget.selected ? widget.colors.onPhC : widget.colors.onSurfaceV;

    return Semantics(
      selected: widget.selected,
      button: true,
      label: widget.label,
      excludeSemantics: true,
      child: AnimatedScale(
        scale: _pressed ? 0.95 : 1.0,
        duration: reduce ? Duration.zero : fast.duration,
        curve: fast.curve,
        child: AnimatedContainer(
          duration: reduce ? Duration.zero : fast.duration,
          curve: fast.curve,
          height: 38,
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(radius),
            border: widget.selected
                ? null
                : Border.all(color: widget.colors.outlineV, width: 1),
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
              child: Padding(
                padding: const EdgeInsets.only(left: 11, right: 14),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    if (widget.icon != null) ...<Widget>[
                      FaIcon(widget.icon!, size: 13, color: fg),
                      const SizedBox(width: 8),
                    ],
                    Text(
                      widget.label,
                      style: theme.textTheme.labelLarge?.copyWith(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: fg,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 自定义面板内分区小标题。
class FocusSectionHeader extends StatelessWidget {
  const FocusSectionHeader({
    super.key,
    required this.title,
    required this.colors,
  });

  final String title;
  final TodoFocusColors colors;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Text(
        title,
        style: Theme.of(context).textTheme.labelMedium?.copyWith(
          fontSize: 13,
          fontWeight: FontWeight.w700,
          color: colors.onSurfaceV,
          letterSpacing: 0.4,
        ),
      ),
    );
  }
}
