import 'dart:async';

import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../../app/theme/expressive_motion.dart';
import '../../../core/services/todo_reminders/todo_focus_format.dart';
import '../../../core/services/todo_reminders/todo_habit_format.dart';
import '../../widgets/width_layout_builder.dart';
import '../viewmodels/todo_achievement_bests.dart';
import '../viewmodels/todo_achievements.dart';
import '../viewmodels/todo_habit_style.dart';
import '../viewmodels/todo_milestones.dart';
import '../widgets/todo_achievement_card.dart';
import '../widgets/todo_achievement_labels.dart';
import '../widgets/todo_habit_motion.dart';
import '../widgets/todo_milestone_badge.dart';
import '../widgets/todo_milestone_dialog.dart';

/// “一路走来”：每个记过的打卡的累计量（记了几天、从哪天开始），再是累计
/// 专注（开着时）与完成的待办。都没有时不出现。
class TodoAchievementJourneyCard extends StatelessWidget {
  const TodoAchievementJourneyCard({
    super.key,
    required this.data,
    required this.focusEnabled,
  });

  final TodoAchievements data;
  final bool focusEnabled;

  /// 打卡最多列几个（记过的天数多的在前）。
  static const int maxHabits = 6;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final today = data.today;
    String since(DateTime day) => TodoAchievementLabels.date(l10n, day, today);
    final rows = <Widget>[
      for (final entry in data.habitTotals.take(maxHabits))
        _JourneyRow(
          icon: TodoHabitStyle.iconOf(entry.habit).data,
          colors: TodoHabitStyle.colorsOf(entry.habit.colorKey, scheme),
          value: TodoHabitFormat.value(
            l10n,
            entry.habit,
            entry.progress.totalValue,
          ),
          title: entry.row.title,
          meta: l10n.todoAchieveJourneyMeta(
            entry.progress.activeDays,
            since(entry.progress.start),
          ),
        ),
      if (focusEnabled && data.totalFocusSessions > 0)
        _JourneyRow(
          icon: TodoMilestoneStyle.iconOf(TodoMilestoneMetric.focusHours),
          colors: TodoMilestoneStyle.colorsOf(
            TodoMilestoneMetric.focusHours,
            scheme,
          ),
          value: l10n.todoAchieveHours(
            TodoAchievementLabels.hours(data.totalFocusSeconds),
          ),
          title: l10n.todoAchieveTileFocus,
          meta:
              '${l10n.todoFocusSessionsCount(data.totalFocusSessions)} · '
              '${l10n.todoAchieveSince(since(TodoAchievements.dayOf(data.focusByEnd.first.day)))}',
        ),
      if (data.totalTodos > 0)
        _JourneyRow(
          icon: TodoMilestoneStyle.iconOf(TodoMilestoneMetric.todos),
          colors: TodoMilestoneStyle.colorsOf(
            TodoMilestoneMetric.todos,
            scheme,
          ),
          value:
              '${TodoAchievementLabels.integer(l10n, data.totalTodos)} '
              '${l10n.todoAchieveUnitItems(data.totalTodos)}',
          title: l10n.todoAchieveTileTodos,
          meta: l10n.todoAchieveSince(
            since(TodoAchievements.dayOf(data.completionDays.first)),
          ),
        ),
    ];
    if (rows.isEmpty) return const SizedBox.shrink();
    return TodoAchievementCard(
      title: l10n.todoAchieveJourneyTitle,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Column(children: rows),
    );
  }
}

class _JourneyRow extends StatelessWidget {
  const _JourneyRow({
    required this.icon,
    required this.colors,
    required this.value,
    required this.title,
    required this.meta,
  });

  final FaIconData icon;
  final TodoHabitColors colors;
  final String value;
  final String title;
  final String meta;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 56),
      child: Row(
        children: <Widget>[
          HabitCookieBadge(
            size: 40,
            iconSize: 16,
            background: colors.container,
            foreground: colors.onContainer,
            icon: icon,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text.rich(
                    TextSpan(
                      children: <InlineSpan>[
                        TextSpan(
                          text: value,
                          style: habitDigitsStyle(
                            theme.textTheme.titleSmall,
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: scheme.onSurface,
                          ),
                        ),
                        TextSpan(
                          text: ' · $title',
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    meta,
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
          ),
        ],
      ),
    );
  }
}

/// 里程碑：三列徽章（解锁的按解锁日在前，再是进度高的），每枚下面写名字
/// 与解锁日 / 进度。首次出现时依次弹出。
class TodoAchievementMilestonesCard extends StatelessWidget {
  const TodoAchievementMilestonesCard({
    super.key,
    required this.board,
    required this.revealed,
  });

  final TodoMilestoneBoard board;
  final bool revealed;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final ordered = board.ordered;
    final duration = ExpressiveMotion.duration(context, ExpressiveMotion.long);
    return TodoAchievementCard(
      title: l10n.todoMilestonesTitle,
      trailing: l10n.todoMilestonesUnlocked(
        board.unlockedCount,
        board.milestones.length,
      ),
      padding: const EdgeInsets.fromLTRB(12, 16, 12, 8),
      child: WidthLayoutBuilder(
        builder: (BuildContext context, double maxWidth) {
          final width = maxWidth / 3;
          return Wrap(
            children: <Widget>[
              for (final (index, milestone) in ordered.indexed)
                SizedBox(
                  width: width,
                  child: Semantics(
                    container: true,
                    button: milestone.unlocked,
                    label:
                        '${TodoAchievementLabels.milestoneName(l10n, milestone.id)}, '
                        '${TodoAchievementLabels.milestoneMeta(l10n, milestone, board.today)}',
                    child: ExcludeSemantics(
                      child: InkWell(
                        borderRadius: BorderRadius.circular(20),
                        onTap: milestone.unlocked
                            ? () => unawaited(
                                showTodoMilestoneDialog(
                                  context,
                                  milestone: milestone,
                                  next: board.nextAfter(milestone.id),
                                ),
                              )
                            : null,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(4, 10, 4, 12),
                          child: Column(
                            children: <Widget>[
                              TweenAnimationBuilder<double>(
                                tween: Tween<double>(
                                  begin: 0,
                                  end: revealed ? 1 : 0,
                                ),
                                duration: duration,
                                curve: Interval(
                                  duration == Duration.zero
                                      ? 0
                                      : (index * 0.05).clamp(0.0, 0.45),
                                  1,
                                  curve: ExpressiveMotion.spatial,
                                ),
                                builder:
                                    (
                                      BuildContext context,
                                      double t,
                                      Widget? child,
                                    ) => Transform.scale(
                                      scale: t.clamp(0.0, 1.2),
                                      child: child,
                                    ),
                                child: TodoMilestoneBadge(milestone: milestone),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                TodoAchievementLabels.milestoneName(
                                  l10n,
                                  milestone.id,
                                ),
                                textAlign: TextAlign.center,
                                maxLines: 2,
                                style: theme.textTheme.labelLarge?.copyWith(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color:
                                      milestone.unlocked ||
                                          milestone.current > 0
                                      ? scheme.onSurface
                                      : scheme.onSurfaceVariant,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                TodoAchievementLabels.milestoneMeta(
                                  l10n,
                                  milestone,
                                  board.today,
                                ),
                                textAlign: TextAlign.center,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: habitDigitsStyle(
                                  theme.textTheme.labelSmall,
                                  fontSize: 11.5,
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

/// 个人最佳：最长连续打卡、单日专注最长（开着时）、最高产的一天、记得最多
/// 的那个打卡的单日最多。没有数据的项不列；都没有时不出现。
class TodoAchievementBestsCard extends StatelessWidget {
  const TodoAchievementBestsCard({
    super.key,
    required this.data,
    required this.focusEnabled,
  });

  final TodoAchievements data;
  final bool focusEnabled;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final bests = TodoAchievementBests.of(data);
    String date(DateTime day) =>
        TodoAchievementLabels.date(l10n, day, data.today);
    final rows = <(String, String, String, String)>[
      if (bests.longestStreak case final best?)
        (
          l10n.todoAchieveBestStreak,
          best.entry.row.title,
          TodoAchievementLabels.integer(l10n, best.days),
          l10n.todoAchieveDayUnit(best.days),
        ),
      if (focusEnabled)
        if (bests.focusDay case final best?)
          (
            l10n.todoAchieveBestFocusDay,
            '${date(best.day)} · ${l10n.todoFocusSessionsCount(best.sessions)}',
            TodoFocusFormat.durationSmart(l10n, best.seconds),
            '',
          ),
      if (bests.todoDay case final best?)
        (
          l10n.todoAchieveBestTodoDay,
          date(best.day),
          TodoAchievementLabels.integer(l10n, best.count),
          l10n.todoAchieveUnitItems(best.count),
        ),
      if (bests.habitDay case final best?)
        (
          l10n.todoAchieveBestHabitDay(best.entry.row.title),
          date(best.day),
          TodoHabitFormat.value(l10n, best.entry.habit, best.value),
          '',
        ),
    ];
    if (rows.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return TodoAchievementCard(
      title: l10n.todoAchieveBestsTitle,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      child: Column(
        children: <Widget>[
          for (final (index, (label, detail, value, unit)) in rows.indexed)
            DecoratedBox(
              decoration: BoxDecoration(
                border: index == 0
                    ? null
                    : Border(
                        top: BorderSide(
                          color: scheme.outlineVariant.withValues(alpha: 0.5),
                          width: 0.8,
                        ),
                      ),
              ),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 56),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              label,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              detail,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Text.rich(
                      TextSpan(
                        children: <InlineSpan>[
                          TextSpan(
                            text: value,
                            style: habitDigitsStyle(
                              theme.textTheme.titleMedium,
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                              color: scheme.onSurface,
                            ),
                          ),
                          if (unit.isNotEmpty)
                            TextSpan(
                              text: ' $unit',
                              style: theme.textTheme.bodySmall?.copyWith(
                                fontSize: 13,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
