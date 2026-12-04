import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../../app/theme/app_spacing.dart';
import '../../todos/viewmodels/todo_habit_calendar.dart';
import '../../../core/services/todo_reminders/todo_habit_format.dart';
import '../../todos/viewmodels/todo_habit_style.dart';
import '../../todos/widgets/todo_habit_ring.dart';
import 'calendar_timeline_rail.dart';

/// 时间线上的一个打卡达成：40dp 的完成态进度环（打卡自己的颜色与图标）、
/// 名字与“已达成 · 2000 ml”，行尾是达成的时刻（补记的写“补记”）。点开打卡
/// 详情。线上节点为打卡强调色的实心小圆点。
CalendarRailEntry calendarHabitRailEntry(
  BuildContext context,
  TodoHabitMoment moment, {
  required ValueChanged<String> onOpen,
}) {
  return CalendarRailEntry(
    id: 'habit_${moment.key}',
    // 上下内边距 xs + 40dp 环的一半。
    anchor: AppSpacing.xs + 20,
    node: _HabitRailNode(moment: moment),
    child: CalendarTimelineHabitTile(
      moment: moment,
      onTap: () => onOpen(moment.todoId),
    ),
  );
}

class CalendarTimelineHabitTile extends StatelessWidget {
  const CalendarTimelineHabitTile({
    super.key,
    required this.moment,
    required this.onTap,
  });

  final TodoHabitMoment moment;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final habit = moment.habit;
    final colors = TodoHabitStyle.colorsOf(habit.colorKey, scheme);
    final minute = moment.minute;
    final trailing = minute == null
        ? l10n.todoHabitBackfilled
        : DateFormat.Hm(
            l10n.localeName,
          ).format(DateTime(2000, 1, 1, minute ~/ 60, minute % 60));
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
        child: Row(
          children: <Widget>[
            TodoHabitRing(
              fraction: 1,
              settled: true,
              colors: colors,
              icon: TodoHabitStyle.iconOf(habit).data,
              size: 40,
              strokeWidth: 3,
            ),
            const SizedBox(width: AppSpacing.m),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    moment.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyLarge?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    '${l10n.todoHabitReached} · '
                    '${TodoHabitFormat.value(l10n, habit, moment.value)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.accent,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: AppSpacing.s),
            Text(
              trailing,
              style: theme.textTheme.labelMedium?.copyWith(
                color: scheme.onSurfaceVariant,
                fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 打卡在线上的节点：与待办的空心小圆环同大，实心、用打卡的强调色。
class _HabitRailNode extends StatelessWidget {
  const _HabitRailNode({required this.moment});

  final TodoHabitMoment moment;

  @override
  Widget build(BuildContext context) {
    final colors = TodoHabitStyle.colorsOf(
      moment.habit.colorKey,
      Theme.of(context).colorScheme,
    );
    return Container(
      width: 8,
      height: 8,
      decoration: BoxDecoration(color: colors.accent, shape: BoxShape.circle),
    );
  }
}
