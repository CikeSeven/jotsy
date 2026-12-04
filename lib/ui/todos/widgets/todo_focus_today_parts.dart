import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../../app/theme/app_spacing.dart';
import '../../../app/theme/expressive_motion.dart';
import '../models/todo_focus_settings.dart';
import '../viewmodels/todo_focus_today.dart';
import 'todo_focus_shape_box.dart';

/// “今天”视图专注卡（`TodoFocusTodayCard`）的部件：主键与底部一行。

/// 56dp 的主键：没在计时时是饼干形的“开始”，计时中原地形变成圆形的
/// “回到专注”。
class TodoFocusTodayMainButton extends StatelessWidget {
  const TodoFocusTodayMainButton({
    super.key,
    required this.idle,
    required this.tooltip,
    required this.onPressed,
  });

  final bool idle;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final icon = idle
        ? FontAwesomeIcons.play
        : FontAwesomeIcons.upRightAndDownLeftFromCenter;
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        label: tooltip,
        excludeSemantics: true,
        child: InkResponse(
          onTap: onPressed,
          radius: 30,
          child: TodoFocusShapeBox(
            shape: idle ? TodoFocusShape.cookie4 : TodoFocusShape.circle,
            color: scheme.primary,
            size: 56,
            child: AnimatedSwitcher(
              duration: ExpressiveMotion.duration(
                context,
                ExpressiveMotion.medium,
              ),
              switchInCurve: ExpressiveMotion.effects,
              switchOutCurve: ExpressiveMotion.exit,
              transitionBuilder: (Widget child, Animation<double> animation) =>
                  ScaleTransition(
                    scale: animation,
                    child: FadeTransition(opacity: animation, child: child),
                  ),
              child: FaIcon(
                icon,
                key: ValueKey<FaIconData>(icon),
                size: idle ? 20 : 17,
                color: scheme.onPrimary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 底部一行：本组番茄的进度豆（满 [every] 个长休）与“今天几段 · 连续几天”。
class TodoFocusTodayFooter extends StatelessWidget {
  const TodoFocusTodayFooter({
    super.key,
    required this.done,
    required this.every,
    required this.today,
  });

  final int done;
  final int every;
  final TodoFocusToday today;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final duration = ExpressiveMotion.duration(context, ExpressiveMotion.long);
    final parts = <String>[
      l10n.todoFocusSessionsCount(today.sessions),
      if (today.streakDays > 1) l10n.todoFocusStreakDays(today.streakDays),
    ];
    return Row(
      children: <Widget>[
        for (var i = 0; i < every; i++) ...<Widget>[
          if (i > 0) const SizedBox(width: 5),
          AnimatedScale(
            scale: i < done ? 1 : 0.82,
            duration: duration,
            curve: ExpressiveMotion.spatial,
            child: AnimatedContainer(
              duration: duration,
              curve: ExpressiveMotion.effects,
              width: 20,
              height: 7,
              decoration: BoxDecoration(
                color: i < done
                    ? scheme.primary
                    : scheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(4),
              ),
            ),
          ),
        ],
        const SizedBox(width: AppSpacing.s),
        Expanded(
          child: Text(
            parts.join(' · '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.end,
            style: theme.textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
              fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
            ),
          ),
        ),
      ],
    );
  }
}
