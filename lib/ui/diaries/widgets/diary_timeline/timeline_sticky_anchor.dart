import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../../../app/theme/expressive_motion.dart';
import '../../../../app/theme/expressive_surfaces.dart';
import '../../../app_surface/widgets/app_glass_scope.dart';
import '../../../app_surface/widgets/app_glass_surface.dart';

/// 吸顶日期锚（48×58）：滚动时停在左轨顶部，随当前可见日期作纵轴滚轮翻动，
/// 支持单击、长按与纵向拨盘换天（对应设计稿《动效》与《跳到…》）。
class TimelineStickyAnchor extends StatefulWidget {
  const TimelineStickyAnchor({
    super.key,
    required this.date,
    required this.movingDown,
    required this.isToday,
    required this.dialEnabled,
    required this.onTap,
    required this.onLongPress,
    required this.onDialStep,
  });

  final DateTime date;
  final bool movingDown;
  final bool isToday;
  final bool dialEnabled;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  /// `delta = -1` 往更新的一天，`+1` 往更早的一天。
  final ValueChanged<int> onDialStep;

  @override
  State<TimelineStickyAnchor> createState() => _TimelineStickyAnchorState();
}

class _TimelineStickyAnchorState extends State<TimelineStickyAnchor> {
  double _dialAccumulated = 0;
  static const double _dialStepPx = 28;

  void _onVerticalDragUpdate(DragUpdateDetails details) {
    if (!widget.dialEnabled) return;
    _dialAccumulated += details.delta.dy;
    while (_dialAccumulated >= _dialStepPx) {
      _dialAccumulated -= _dialStepPx;
      HapticFeedback.selectionClick();
      widget.onDialStep(1);
    }
    while (_dialAccumulated <= -_dialStepPx) {
      _dialAccumulated += _dialStepPx;
      HapticFeedback.selectionClick();
      widget.onDialStep(-1);
    }
  }

  void _resetDial() => _dialAccumulated = 0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final l10n = context.l10n;
    final locale = Localizations.localeOf(context).toLanguageTag();
    final glass = AppGlass.of(context).isGlass(AppGlassComponent.controls);
    final borderRadius = BorderRadius.circular(14);

    final dayNumber = widget.date.day.toString().padLeft(2, '0');
    final monthText = DateFormat.MMM(locale).format(widget.date);

    final inner = SizedBox(
      width: 48,
      height: 58,
      child: Material(
        color: Colors.transparent,
        borderRadius: borderRadius,
        clipBehavior: Clip.antiAlias,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onVerticalDragStart: widget.dialEnabled ? (_) => _resetDial() : null,
          onVerticalDragUpdate: widget.dialEnabled
              ? _onVerticalDragUpdate
              : null,
          onVerticalDragEnd: widget.dialEnabled ? (_) => _resetDial() : null,
          onVerticalDragCancel: widget.dialEnabled ? _resetDial : null,
          child: InkWell(
            onTap: widget.onTap,
            onLongPress: widget.onLongPress,
            child: ClipRect(
              child: AnimatedSwitcher(
                duration: ExpressiveMotion.duration(
                  context,
                  ExpressiveMotion.medium,
                ),
                switchInCurve: ExpressiveMotion.timelineOdometerCurve,
                switchOutCurve: ExpressiveMotion.exit,
                transitionBuilder: (Widget child, Animation<double> animation) {
                  final dir = widget.movingDown ? 1.0 : -1.0;
                  final slide = Tween<Offset>(
                    begin: Offset(0, 0.42 * dir),
                    end: Offset.zero,
                  ).animate(animation);
                  return SlideTransition(
                    position: slide,
                    child: FadeTransition(opacity: animation, child: child),
                  );
                },
                child: Column(
                  key: ValueKey<String>(
                    '${widget.date.year}_${widget.date.month}_${widget.date.day}',
                  ),
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: <Widget>[
                    Text(
                      dayNumber,
                      maxLines: 1,
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        height: 1.05,
                        color: widget.isToday
                            ? colorScheme.primary
                            : colorScheme.onSurface,
                        fontFeatures: const <FontFeature>[
                          FontFeature.tabularFigures(),
                        ],
                      ),
                    ),
                    Text(
                      monthText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontSize: 10,
                        color: widget.isToday
                            ? colorScheme.primary
                            : colorScheme.onSurfaceVariant,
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

    return Semantics(
      button: true,
      label: l10n.timelineAnchorSemantics(
        DateFormat.yMd(locale).format(widget.date),
      ),
      child: glass
          ? AppGlassSurface(
              component: AppGlassComponent.controls,
              borderRadius: borderRadius,
              shadow: true,
              child: inner,
            )
          : Container(
              decoration: BoxDecoration(
                color: ExpressiveSurfaces.cardColor(colorScheme),
                borderRadius: borderRadius,
                border: Border.all(
                  color: ExpressiveSurfaces.cardBorderColor(colorScheme),
                  width: 0.8,
                ),
                boxShadow: <BoxShadow>[
                  BoxShadow(
                    color: colorScheme.shadow.withValues(alpha: 0.08),
                    blurRadius: 10,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: inner,
            ),
    );
  }
}
