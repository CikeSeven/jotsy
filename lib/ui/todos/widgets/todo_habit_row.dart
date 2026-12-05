import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../../app/theme/app_spacing.dart';
import '../../../app/theme/expressive_motion.dart';
import '../../../core/database/app_database.dart';
import '../../app_surface/widgets/app_card_surface.dart';
import '../viewmodels/todo_habit_board.dart';
import '../../../core/services/todo_reminders/todo_habit_format.dart';
import '../viewmodels/todo_habit_style.dart';
import 'todo_habit_ring.dart';
import 'todo_habit_tile.dart';

/// “打卡”视图里的一张卡：进度环、名字与摘要、最近 7 天的圆点、记一次的
/// 圆钮（已结束的没有圆钮、整张卡降低强调）。点卡片打开详情。
class TodoHabitRow extends StatelessWidget {
  const TodoHabitRow({
    super.key,
    required this.entry,
    required this.onOpen,
    required this.onQuickLog,
  });

  final TodoHabitEntry entry;
  final VoidCallback onOpen;
  final VoidCallback onQuickLog;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = todoHabitColorsOf(entry, scheme);
    final settled = todoHabitRingSettled(entry);
    final ended = entry.ended;
    final secondary = theme.textTheme.bodySmall?.copyWith(
      color: scheme.onSurfaceVariant,
    );
    return AppCardSurface(
      shadow: false,
      child: InkWell(
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.l,
            AppSpacing.m,
            AppSpacing.m,
            AppSpacing.m,
          ),
          child: Row(
            children: <Widget>[
              TodoHabitRing(
                fraction: ended ? 0 : entry.progress.current.fraction,
                settled: !ended && settled,
                colors: colors,
                icon: TodoHabitStyle.iconOf(entry.habit).data,
                size: 52,
                strokeWidth: 4,
              ),
              const SizedBox(width: AppSpacing.m),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      entry.row.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: ended ? scheme.onSurfaceVariant : null,
                      ),
                    ),
                    Text(
                      ended
                          ? l10n.todoHabitEndedLabel
                          : '${todoHabitTodayText(l10n, entry)} · '
                                '${TodoHabitFormat.schedule(l10n, entry.habit)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: secondary,
                    ),
                    const SizedBox(height: AppSpacing.s),
                    TodoHabitWeekDots(entry: entry, colors: colors),
                  ],
                ),
              ),
              if (!ended) ...<Widget>[
                const SizedBox(width: AppSpacing.s),
                TodoHabitQuickButton(
                  entry: entry,
                  colors: colors,
                  settled: settled,
                  onPressed: onQuickLog,
                  size: 40,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// 最近 7 天（今天在最右）的圆点：达成为强调色实心（“至多”没超过就算），
/// 休息为强调色描边，没要求的日子与开始之前是小点，没达成是轨道色；今天
/// 的圆点外面多一圈。圆点下面是星期。状态变化以 `medium` 补间。
class TodoHabitWeekDots extends StatelessWidget {
  const TodoHabitWeekDots({
    super.key,
    required this.entry,
    required this.colors,
  });

  final TodoHabitEntry entry;
  final TodoHabitColors colors;

  static const double _dot = 12;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final today = entry.today;
    final progress = entry.progress;
    final habit = entry.habit;
    final duration = ExpressiveMotion.duration(
      context,
      ExpressiveMotion.medium,
    );
    // 最窄的星期写法（“一”“M”“月”“П”）。
    final narrow = DateFormat('EEEEE', l10n.localeName);
    final labelStyle = theme.textTheme.labelSmall?.copyWith(
      color: scheme.onSurfaceVariant,
      fontSize: 10,
    );
    return Row(
      children: <Widget>[
        for (var i = 6; i >= 0; i--)
          () {
            final day = DateTime(today.year, today.month, today.day - i);
            final total = progress.dayTotal(day);
            final scheduled =
                habit.period == TodoHabitPeriod.week ||
                habit.schedule.isScheduledOn(day);
            final dayKey = TodoHabitRules.dayIndex(day);
            final before = dayKey < TodoHabitRules.dayIndex(progress.start);
            final after = dayKey > TodoHabitRules.dayIndex(progress.until);
            final met = !before && !after && progress.metOn(day);
            final isToday = i == 0;
            final Color fill;
            final Color? stroke;
            final double size;
            if (met) {
              (fill, stroke, size) = (colors.accent, null, _dot);
            } else if (total.rest) {
              (fill, stroke, size) = (Colors.transparent, colors.accent, _dot);
            } else if (!scheduled || before || after) {
              (fill, stroke, size) = (colors.track, null, 5);
            } else {
              (fill, stroke, size) = (colors.track, null, _dot);
            }
            return Padding(
              padding: const EdgeInsetsDirectional.only(end: 6),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Container(
                    width: _dot + 4,
                    height: _dot + 4,
                    alignment: Alignment.center,
                    decoration: isToday
                        ? BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: colors.accent.withValues(alpha: 0.5),
                              width: 1.2,
                            ),
                          )
                        : null,
                    child: AnimatedContainer(
                      duration: duration,
                      curve: ExpressiveMotion.effects,
                      width: size,
                      height: size,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: fill,
                        border: stroke == null
                            ? null
                            : Border.all(color: stroke, width: 1.6),
                      ),
                    ),
                  ),
                  Text(narrow.format(day), style: labelStyle),
                ],
              ),
            );
          }(),
      ],
    );
  }
}
