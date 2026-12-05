import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../../app/theme/app_radii.dart';
import '../../../core/database/app_database.dart';
import '../../../core/services/todo_reminders/todo_habit_format.dart';
import '../../app_surface/widgets/app_card_surface.dart';
import '../viewmodels/todo_habit_board.dart';
import '../viewmodels/todo_habit_style.dart';
import 'todo_habit_motion.dart';
import 'todo_habit_tile.dart';

/// “打卡”视图里的一张卡（对齐设计稿《「打卡」视图》）：
///
/// - 左侧 44dp 九瓣饼干底图标徽章；
/// - 中间标题（`15px w600`）+ 单行副标题（频率·目标 + 强调色火焰与连续天数/周数）；
/// - 右侧与列表上方 `一 二 三 四 五 六 日` 严格对齐的 7 颗 14×14 周状态点（周一至周日，
///   支持 7 种状态：达成实心、进行中局部弧、今天待打空心彩圈、未完成灰圈、休息日虚线圈、
///   无需打卡极小点、未到淡圆点）。
class TodoHabitRow extends StatelessWidget {
  const TodoHabitRow({
    super.key,
    required this.entry,
    required this.onOpen,
    this.onQuickLog,
  });

  /// 右侧 7 颗周圆点的总宽度（`7 × 14 + 6 × 6 = 134`），与上方星期表头逐像素对齐。
  static const double dotsTrackWidth = 134;

  final TodoHabitEntry entry;
  final VoidCallback onOpen;
  final VoidCallback? onQuickLog;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = todoHabitColorsOf(entry, scheme);
    final ended = entry.ended;
    final streak = entry.progress.currentStreak;
    final weeklyStreak = entry.progress.streakUnit == TodoHabitStreakUnit.week;

    final String subText;
    if (ended) {
      subText = l10n.todoHabitEndedLabel;
    } else if (entry.habit.kind == TodoHabitKind.check &&
        entry.habit.goal <= 1) {
      subText = TodoHabitFormat.schedule(l10n, entry.habit);
    } else {
      subText =
          '${TodoHabitFormat.schedule(l10n, entry.habit)} · '
          '${TodoHabitFormat.value(l10n, entry.habit, entry.habit.goal)}';
    }

    return AppCardSurface(
      shadow: false,
      borderRadius: const BorderRadius.all(Radius.circular(AppRadii.card)),
      child: InkWell(
        onTap: onOpen,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 72),
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(12, 10, 16, 10),
            child: Row(
              children: <Widget>[
                HabitCookieBadge(
                  size: 44,
                  background: ended
                      ? scheme.surfaceContainerHighest
                      : colors.container,
                  foreground: ended
                      ? scheme.onSurfaceVariant
                      : colors.onContainer,
                  icon: TodoHabitStyle.iconOf(entry.habit).data,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: <Widget>[
                      Text(
                        entry.row.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: ended ? scheme.onSurfaceVariant : null,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Row(
                        children: <Widget>[
                          Flexible(
                            child: Text(
                              subText,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall?.copyWith(
                                fontSize: 12,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                          if (!ended && streak > 0) ...<Widget>[
                            const SizedBox(width: 6),
                            FaIcon(
                              FontAwesomeIcons.fire,
                              size: 11,
                              color: colors.accent,
                            ),
                            const SizedBox(width: 2),
                            Text(
                              weeklyStreak
                                  ? l10n.todoHabitStreakWeeks(streak)
                                  : l10n.todoHabitStreakDays(streak),
                              style: habitDigitsStyle(
                                theme.textTheme.labelSmall,
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: colors.accent,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                TodoHabitWeekDots(entry: entry, colors: colors),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 本周（周一到周日）7 颗 14×14 状态圆点（对齐设计稿《「打卡」视图》）：
/// - `full`：实心 12dp 强调色；
/// - `part`：容器色外环 + 强调色局部进度弧；
/// - `today`：今天待打卡，强调色空心环；
/// - `miss`：过去未达成，浅灰空心环；
/// - `rest`：休息日，虚线描边环；
/// - `off`：无需打卡 / 起始前 / 结束后，4dp 淡点；
/// - `fut`：本周尚未到的日子，6dp 柔和灰点。
class TodoHabitWeekDots extends StatelessWidget {
  const TodoHabitWeekDots({
    super.key,
    required this.entry,
    required this.colors,
  });

  final TodoHabitEntry entry;
  final TodoHabitColors colors;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final today = entry.today;
    final todayKey = TodoHabitRules.dayIndex(today);
    final monday = TodoHabitRules.weekStart(today);
    final progress = entry.progress;
    final habit = entry.habit;
    final startKey = TodoHabitRules.dayIndex(progress.start);
    final untilKey = TodoHabitRules.dayIndex(progress.until);

    return SizedBox(
      width: TodoHabitRow.dotsTrackWidth,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: <Widget>[
          for (var i = 0; i < 7; i++)
            () {
              final day = DateTime(monday.year, monday.month, monday.day + i);
              final dayKey = TodoHabitRules.dayIndex(day);
              final total = progress.dayTotal(day);
              final isFuture = dayKey > todayKey;
              final isToday = dayKey == todayKey;
              final before = dayKey < startKey;
              final after = dayKey > untilKey;
              final scheduled =
                  habit.period == TodoHabitPeriod.week ||
                  habit.schedule.isScheduledOn(day);

              final _DotKind kind;
              var fraction = 0.0;
              if (isFuture) {
                kind = scheduled ? _DotKind.future : _DotKind.off;
              } else if (before || after) {
                kind = _DotKind.off;
              } else if (total.rest) {
                kind = _DotKind.rest;
              } else if (progress.metOn(day)) {
                kind = _DotKind.full;
              } else if (!scheduled) {
                kind = _DotKind.off;
              } else if (total.value > 0 && habit.goal > 0) {
                kind = _DotKind.part;
                fraction = (total.value / habit.goal).clamp(0.05, 0.99);
              } else if (isToday) {
                kind = _DotKind.today;
              } else {
                kind = _DotKind.miss;
              }

              return SizedBox.square(
                dimension: 14,
                child: CustomPaint(
                  painter: _WeekDotPainter(
                    kind: kind,
                    fraction: fraction,
                    colors: colors,
                    outline: scheme.outline,
                    outlineVariant: scheme.outlineVariant,
                    surfaceHighest: scheme.surfaceContainerHighest,
                  ),
                ),
              );
            }(),
        ],
      ),
    );
  }
}

enum _DotKind { full, part, today, miss, rest, off, future }

class _WeekDotPainter extends CustomPainter {
  const _WeekDotPainter({
    required this.kind,
    required this.fraction,
    required this.colors,
    required this.outline,
    required this.outlineVariant,
    required this.surfaceHighest,
  });

  final _DotKind kind;
  final double fraction;
  final TodoHabitColors colors;
  final Color outline;
  final Color outlineVariant;
  final Color surfaceHighest;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    switch (kind) {
      case _DotKind.full:
        canvas.drawCircle(center, 6.0, Paint()..color = colors.accent);
      case _DotKind.part:
        canvas.drawCircle(
          center,
          5.2,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.6
            ..color = colors.container,
        );
        canvas.drawArc(
          Rect.fromCircle(center: center, radius: 5.2),
          -math.pi / 2,
          fraction * math.pi * 2,
          false,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.4
            ..strokeCap = StrokeCap.round
            ..color = colors.accent,
        );
      case _DotKind.today:
        canvas.drawCircle(
          center,
          5.2,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.6
            ..color = colors.accent,
        );
      case _DotKind.miss:
        canvas.drawCircle(
          center,
          5.2,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.6
            ..color = outlineVariant,
        );
      case _DotKind.rest:
        final paint = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6
          ..color = outline;
        const segments = 8;
        final rect = Rect.fromCircle(center: center, radius: 5.2);
        for (var i = 0; i < segments; i++) {
          final start = (i / segments) * math.pi * 2;
          canvas.drawArc(
            rect,
            start,
            (math.pi * 2 / segments) * 0.5,
            false,
            paint,
          );
        }
      case _DotKind.off:
        canvas.drawCircle(
          center,
          2.0,
          Paint()..color = outlineVariant.withValues(alpha: 0.8),
        );
      case _DotKind.future:
        canvas.drawCircle(center, 3.0, Paint()..color = surfaceHighest);
    }
  }

  @override
  bool shouldRepaint(_WeekDotPainter old) =>
      old.kind != kind ||
      old.fraction != fraction ||
      old.colors != colors ||
      old.outline != outline ||
      old.outlineVariant != outlineVariant ||
      old.surfaceHighest != surfaceHighest;
}
