import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:intl/intl.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../../../app/theme/expressive_motion.dart';
import '../../../../app/theme/expressive_surfaces.dart';
import '../../../app_surface/widgets/app_glass_scope.dart';
import '../../../app_surface/widgets/app_glass_surface.dart';

/// 时间线悬浮胶囊：跳转后的“回到原处”返回票与远离今天时的“回到今天”。
///
/// 玻璃材质下绝不放进 `Opacity` / `FadeTransition`（改用 `ScaleTransition` 显隐，
/// 遵守 `app_surface.md` 硬约束）。
class TimelineFloatingPills extends StatelessWidget {
  const TimelineFloatingPills({
    super.key,
    required this.showReturnTicket,
    required this.returnOriginDate,
    required this.showBackToToday,
    required this.onReturnToOrigin,
    required this.onBackToToday,
    this.backToTodayPointsDown = false,
  });

  final bool showReturnTicket;
  final DateTime? returnOriginDate;
  final bool showBackToToday;
  final VoidCallback onReturnToOrigin;
  final VoidCallback onBackToToday;

  /// 最早的在前（今天在列表底端）时箭头朝下指向底端。
  final bool backToTodayPointsDown;

  @override
  Widget build(BuildContext context) {
    if (!showReturnTicket && !showBackToToday) {
      return const SizedBox.shrink();
    }
    final l10n = context.l10n;
    final locale = Localizations.localeOf(context).toLanguageTag();

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        if (showReturnTicket)
          _TimelinePillButton(
            key: const ValueKey<String>('timeline_return_ticket'),
            icon: FontAwesomeIcons.arrowRotateLeft,
            label: returnOriginDate != null
                ? l10n.timelineJumpBackTo(
                    DateFormat.MMMd(locale).format(returnOriginDate!),
                  )
                : l10n.timelineJumpBackToOrigin,
            primaryTint: true,
            onTap: onReturnToOrigin,
          ),
        if (showReturnTicket && showBackToToday) const SizedBox(height: 8),
        if (showBackToToday)
          _TimelinePillButton(
            key: const ValueKey<String>('timeline_back_to_today'),
            icon: backToTodayPointsDown
                ? FontAwesomeIcons.arrowDown
                : FontAwesomeIcons.arrowUp,
            label: l10n.timelineBackToToday,
            primaryTint: false,
            onTap: onBackToToday,
          ),
      ],
    );
  }
}

class _TimelinePillButton extends StatelessWidget {
  const _TimelinePillButton({
    super.key,
    required this.icon,
    required this.label,
    required this.primaryTint,
    required this.onTap,
  });

  final FaIconData icon;
  final String label;
  final bool primaryTint;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final glass = AppGlass.of(context).isGlass(AppGlassComponent.controls);
    final borderRadius = BorderRadius.circular(20);
    final foreground = primaryTint && !glass
        ? colorScheme.onPrimaryContainer
        : colorScheme.onSurface;

    final content = Material(
      color: Colors.transparent,
      borderRadius: borderRadius,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              FaIcon(
                icon,
                size: 12,
                color: primaryTint ? colorScheme.primary : foreground,
              ),
              const SizedBox(width: 6),
              Text(
                label,
                style: theme.textTheme.labelMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: foreground,
                ),
              ),
            ],
          ),
        ),
      ),
    );

    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0.92, end: 1),
      duration: ExpressiveMotion.duration(context, ExpressiveMotion.fast),
      curve: ExpressiveMotion.timelineNodePopCurve,
      builder: (BuildContext context, double scale, Widget? child) =>
          Transform.scale(scale: scale, child: child),
      child: glass
          ? AppGlassSurface(
              component: AppGlassComponent.controls,
              borderRadius: borderRadius,
              shadow: true,
              child: content,
            )
          : Container(
              decoration: BoxDecoration(
                color: primaryTint
                    ? colorScheme.primaryContainer
                    : ExpressiveSurfaces.cardColor(colorScheme),
                borderRadius: borderRadius,
                border: Border.all(
                  color: ExpressiveSurfaces.cardBorderColor(colorScheme),
                  width: 0.8,
                ),
                boxShadow: <BoxShadow>[
                  BoxShadow(
                    color: colorScheme.shadow.withValues(alpha: 0.12),
                    blurRadius: 12,
                    offset: const Offset(0, 3),
                  ),
                ],
              ),
              child: content,
            ),
    );
  }
}
