import 'package:flutter/material.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../../app/theme/expressive_surfaces.dart';
import '../../../core/services/day_start_settings.dart';
import '../../../core/services/todo_reminders/todo_habit_format.dart';
import '../../app_surface/widgets/app_card_surface.dart';
import '../../todos/viewmodels/todo_habit_board.dart';
import '../../todos/viewmodels/todo_habit_calendar.dart';
import '../../todos/viewmodels/todo_habit_style.dart';
import '../../todos/widgets/todo_habit_motion.dart';
import '../../todos/widgets/todo_habit_ring.dart';
import '../../todos/widgets/todo_habit_tile.dart';
import '../../widgets/desktop_horizontal_scroll.dart';
import 'calendar_timeline_rail.dart';

/// 时间线上的一个打卡达成（对齐设计稿《日历 · 选中日时间线》）：
///
/// 左侧竖线节点为 20×20 八瓣饼干（打卡强调色 + 白色描边对勾）；右侧为清爽的
/// 里程碑行：标题、达成的量与行尾时刻（补记写“补记”），点开打卡详情。
CalendarRailEntry calendarHabitRailEntry(
  BuildContext context,
  TodoHabitMoment moment, {
  required ValueChanged<String> onOpen,
  DayBoundary boundary = DayBoundary.midnight,
}) {
  return CalendarRailEntry(
    id: 'habit_${moment.key}',
    anchor: 22,
    node: _HabitRailNode(moment: moment),
    child: CalendarTimelineHabitTile(
      moment: moment,
      onTap: () => onOpen(moment.todoId),
      boundary: boundary,
    ),
  );
}

/// 时间线顶端的“今日打卡”总览卡（对齐设计稿《日历 · 选中日时间线》）：
///
/// 仅在选中今天且存在今日应打项时加入时间线顶端；横向排开 34dp 迷你波浪环，
/// 点任一打卡打开它的详情。
CalendarRailEntry calendarHabitSummaryRailEntry(
  BuildContext context,
  List<TodoHabitEntry> dueToday, {
  required ValueChanged<String> onOpen,
}) {
  final scheme = Theme.of(context).colorScheme;
  return CalendarRailEntry(
    id: 'habit_today_summary',
    anchor: 22,
    node: Container(
      width: 12,
      height: 12,
      decoration: BoxDecoration(
        color: ExpressiveSurfaces.cardColor(scheme),
        shape: BoxShape.circle,
        border: Border.all(color: scheme.outline, width: 1.6),
      ),
    ),
    child: CalendarTimelineHabitSummaryCard(
      entries: dueToday,
      onOpenHabit: onOpen,
    ),
  );
}

class CalendarTimelineHabitSummaryCard extends StatelessWidget {
  const CalendarTimelineHabitSummaryCard({
    super.key,
    required this.entries,
    required this.onOpenHabit,
  });

  final List<TodoHabitEntry> entries;
  final ValueChanged<String> onOpenHabit;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final done = entries.where((TodoHabitEntry e) => e.settledToday).length;
    final total = entries.length;

    return AppCardSurface(
      borderRadius: const BorderRadius.all(Radius.circular(22)),
      padding: const EdgeInsets.fromLTRB(16, 14, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: <Widget>[
              Text(
                l10n.todoHabitTodayTitle,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                '$done / $total',
                style: habitDigitsStyle(
                  theme.textTheme.bodySmall,
                  fontSize: 13,
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const Spacer(),
              Text(
                l10n.calendarHabitAllDay,
                style: theme.textTheme.labelSmall?.copyWith(
                  fontSize: 12,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (entries.length <= 6)
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: <Widget>[
                for (final entry in entries)
                  _MiniHabitRingItem(
                    entry: entry,
                    onTap: () => onOpenHabit(entry.id),
                  ),
              ],
            )
          else
            DesktopHorizontalScroll(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: <Widget>[
                    for (final (i, entry) in entries.indexed) ...<Widget>[
                      if (i > 0) const SizedBox(width: 8),
                      _MiniHabitRingItem(
                        entry: entry,
                        onTap: () => onOpenHabit(entry.id),
                      ),
                    ],
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _MiniHabitRingItem extends StatelessWidget {
  const _MiniHabitRingItem({required this.entry, required this.onTap});

  final TodoHabitEntry entry;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = todoHabitColorsOf(entry, scheme);
    final done = entry.settledToday;
    final fraction = done ? 1.0 : entry.progress.current.fraction;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: SizedBox(
        width: 46,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            TodoHabitRing(
              fraction: fraction,
              settled: done,
              colors: colors,
              icon: TodoHabitStyle.iconOf(entry.habit).data,
              size: 34,
              strokeWidth: 3.5,
              waves: 6,
              waveAmplitude: 1.1,
              trackGap: 0.07,
              showIcon: false,
            ),
            const SizedBox(height: 4),
            Text(
              entry.row.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: theme.textTheme.labelSmall?.copyWith(
                fontSize: 11,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class CalendarTimelineHabitTile extends StatelessWidget {
  const CalendarTimelineHabitTile({
    super.key,
    required this.moment,
    required this.onTap,
    this.boundary = DayBoundary.midnight,
  });

  final TodoHabitMoment moment;
  final VoidCallback onTap;
  final DayBoundary boundary;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final habit = moment.habit;
    final minute = moment.minute;
    final trailing = minute == null
        ? l10n.todoHabitBackfilled
        : l10n.formatLogicalMinuteOfDay(minute, boundary: boundary);

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(2, 6, 4, 6),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      moment.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyLarge?.copyWith(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${l10n.todoHabitReached} · '
                      '${TodoHabitFormat.value(l10n, habit, moment.value)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontSize: 12.5,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                trailing,
                style: habitDigitsStyle(
                  theme.textTheme.labelMedium,
                  fontSize: 12.5,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 打卡达成在线上的节点（20×20 八瓣强调色饼干 + 白色对勾）。
class _HabitRailNode extends StatelessWidget {
  const _HabitRailNode({required this.moment});

  final TodoHabitMoment moment;

  @override
  Widget build(BuildContext context) {
    final colors = TodoHabitStyle.colorsOf(
      moment.habit.colorKey,
      Theme.of(context).colorScheme,
    );
    return SizedBox.square(
      dimension: 20,
      child: CustomPaint(
        painter: _HabitCookieNodePainter(
          fill: colors.accent,
          check: colors.onAccent,
        ),
      ),
    );
  }
}

class _HabitCookieNodePainter extends CustomPainter {
  const _HabitCookieNodePainter({required this.fill, required this.check});

  final Color fill;
  final Color check;

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final cy = size.height / 2;
    final s = size.shortestSide / 20;
    canvas.drawPath(
      buildHabitCookiePath(
        cx: cx,
        cy: cy,
        radius: 8.5 * s,
        amplitude: 0.1,
        lobes: 8,
        samples: 72,
      ),
      Paint()..color = fill,
    );
    canvas.drawPath(
      buildHabitCheckmarkPath(
        start: Offset(6.6 * s, 10.2 * s),
        mid: Offset(8.9 * s, 12.5 * s),
        end: Offset(13.4 * s, 7.7 * s),
        progress: 1,
      ),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.8 * s
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = check,
    );
  }

  @override
  bool shouldRepaint(_HabitCookieNodePainter old) =>
      old.fill != fill || old.check != check;
}
