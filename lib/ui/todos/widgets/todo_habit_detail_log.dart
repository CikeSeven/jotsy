import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:intl/intl.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../../app/theme/app_spacing.dart';
import '../../../core/database/app_database.dart';
import '../../app_surface/widgets/app_glass_field.dart';
import '../../widgets/animated_rolling_text.dart';
import '../../widgets/desktop_horizontal_scroll.dart';
import '../../settings/providers/app_features_provider.dart';
import '../controllers/todo_focus_flow.dart';
import '../controllers/todo_habit_actions.dart';
import '../providers/todo_habit_providers.dart';
import '../viewmodels/todo_habit_board.dart';
import '../../../core/services/todo_reminders/todo_habit_format.dart';
import '../viewmodels/todo_habit_style.dart';
import 'todo_habit_ring.dart';
import 'todo_habit_tile.dart';
import 'todo_labels.dart';

/// 打卡详情的记录区：大进度环（中间是那天 / 那周的量）、一句状态、可补记
/// 的日子（今天与之前 [TodoHabitRules.backfillDays] 天）、记一次的按钮与那
/// 天的每条记录（可删）。切到别的日子时按钮与记录都算在那天。
class TodoHabitDetailLog extends ConsumerWidget {
  const TodoHabitDetailLog({
    super.key,
    required this.entry,
    required this.day,
    required this.onDayChanged,
  });

  final TodoHabitEntry entry;
  final DateTime day;
  final ValueChanged<DateTime> onDayChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final habit = entry.habit;
    final span = entry.spanOn(day);
    final colors = todoHabitColors(habit, scheme, over: span.over);
    final reached = span.reached && !span.rest;
    final logs =
        ref.watch(todoHabitLogsByDayProvider(entry.id))[formatAnniversaryDate(
          day,
        )] ??
        const <TodoCheckinRow>[];
    final sortedLogs = <TodoCheckinRow>[...logs]
      ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    final canLog = !entry.ended && TodoHabitRules.canLogOn(day, entry.today);
    final canRest = !entry.ended && entry.progress.canRestOn(day);
    // 计时打卡今天可以直接开始专注，结束时自动记一笔（补记别的日子时不出）。
    final canFocus =
        canLog &&
        habit.kind == TodoHabitKind.duration &&
        TodoHabitRules.dayIndex(day) == TodoHabitRules.dayIndex(entry.today) &&
        ref.watch(
          appFeaturesProvider.select((features) => features.todoFocusEnabled),
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Center(
          child: TodoHabitRing(
            fraction: span.fraction,
            settled: reached,
            colors: colors,
            icon: TodoHabitStyle.iconOf(habit).data,
            size: 168,
            strokeWidth: 10,
            center: _RingCenter(
              entry: entry,
              value: span.value,
              foreground: reached ? colors.onAccent : scheme.onSurface,
              secondary: reached
                  ? colors.onAccent.withValues(alpha: 0.8)
                  : scheme.onSurfaceVariant,
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.m),
        Text(
          _status(l10n, span),
          textAlign: TextAlign.center,
          style: theme.textTheme.titleSmall?.copyWith(
            color: span.over
                ? scheme.error
                : reached
                ? colors.accent
                : scheme.onSurfaceVariant,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: AppSpacing.l),
        _DayStrip(today: entry.today, day: day, onChanged: onDayChanged),
        const SizedBox(height: AppSpacing.m),
        if (canLog)
          Wrap(
            alignment: WrapAlignment.center,
            spacing: AppSpacing.s,
            runSpacing: AppSpacing.s,
            children: <Widget>[
              if (habit.kind == TodoHabitKind.check)
                FilledButton.icon(
                  onPressed: () =>
                      unawaited(logTodoHabit(context, ref, entry, 1, day: day)),
                  icon: const FaIcon(FontAwesomeIcons.check, size: 16),
                  label: Text(l10n.todoHabitCheckIn),
                )
              else ...<Widget>[
                if (canFocus)
                  FilledButton.icon(
                    onPressed: () =>
                        unawaited(startTodoFocus(context, ref, entry.row)),
                    icon: const FaIcon(FontAwesomeIcons.stopwatch, size: 15),
                    label: Text(l10n.todoFocusAction),
                  ),
                for (final preset in habit.presets)
                  FilledButton.tonal(
                    style: AppGlassField.tonalButtonStyle(context),
                    onPressed: () => unawaited(
                      logTodoHabit(context, ref, entry, preset, day: day),
                    ),
                    child: Text(TodoHabitFormat.increment(l10n, habit, preset)),
                  ),
                // 有“开始专注”时它是主按钮，自定义退为色调按钮。
                if (canFocus)
                  FilledButton.tonalIcon(
                    style: AppGlassField.tonalButtonStyle(context),
                    onPressed: () => unawaited(
                      logTodoHabitCustom(context, ref, entry, day: day),
                    ),
                    icon: const FaIcon(FontAwesomeIcons.plus, size: 14),
                    label: Text(l10n.todoHabitLogCustom),
                  )
                else
                  FilledButton.icon(
                    onPressed: () => unawaited(
                      logTodoHabitCustom(context, ref, entry, day: day),
                    ),
                    icon: const FaIcon(FontAwesomeIcons.plus, size: 14),
                    label: Text(l10n.todoHabitLogCustom),
                  ),
              ],
              if (canRest)
                TextButton.icon(
                  onPressed: () =>
                      unawaited(restTodoHabit(context, ref, entry, day)),
                  icon: const FaIcon(FontAwesomeIcons.solidMoon, size: 14),
                  label: Text(l10n.todoHabitRestAction),
                ),
            ],
          ),
        if (sortedLogs.isNotEmpty) ...<Widget>[
          const SizedBox(height: AppSpacing.m),
          for (final log in sortedLogs)
            _LogRow(
              log: log,
              habit: habit,
              onDelete: () =>
                  unawaited(deleteTodoHabitLog(context, ref, log.checkinId)),
            ),
        ],
      ],
    );
  }

  String _status(
    AppLocalizations l10n,
    ({double value, double fraction, bool reached, bool over, bool rest}) span,
  ) {
    final habit = entry.habit;
    if (span.rest) return l10n.todoHabitRestLabel;
    final gap = (habit.goal - span.value).abs();
    if (habit.atLeast) {
      return span.reached
          ? l10n.todoHabitReached
          : l10n.todoHabitRemaining(TodoHabitFormat.value(l10n, habit, gap));
    }
    return span.over
        ? l10n.todoHabitOver(TodoHabitFormat.value(l10n, habit, gap))
        : l10n.todoHabitAllowance(TodoHabitFormat.value(l10n, habit, gap));
  }
}

/// 环中间：大数字（逐位滚动）与“/ 目标”。
class _RingCenter extends StatelessWidget {
  const _RingCenter({
    required this.entry,
    required this.value,
    required this.foreground,
    required this.secondary,
  });

  final TodoHabitEntry entry;
  final double value;
  final Color foreground;
  final Color secondary;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final habit = entry.habit;
    final goal = TodoHabitFormat.value(l10n, habit, habit.goal);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        AnimatedRollingText(
          TodoHabitFormat.number(value),
          style: theme.textTheme.displaySmall?.copyWith(
            color: foreground,
            fontWeight: FontWeight.w800,
            fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
          ),
        ),
        Text(
          '/ $goal',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.labelMedium?.copyWith(color: secondary),
        ),
      ],
    );
  }
}

/// 可补记的日子：今天在最右，往左是之前几天；选中的那天实心。
class _DayStrip extends StatelessWidget {
  const _DayStrip({
    required this.today,
    required this.day,
    required this.onChanged,
  });

  final DateTime today;
  final DateTime day;
  final ValueChanged<DateTime> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final days = <DateTime>[
      for (var i = TodoHabitRules.backfillDays; i >= 0; i--)
        DateTime(today.year, today.month, today.day - i),
    ];
    return DesktopHorizontalScroll(
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        reverse: true,
        child: Row(
          children: <Widget>[
            for (final date in days)
              Padding(
                padding: const EdgeInsetsDirectional.only(end: AppSpacing.xs),
                child: ChoiceChip(
                  label: Text(
                    TodoHabitRules.dayIndex(date) ==
                            TodoHabitRules.dayIndex(today)
                        ? l10n.todoViewToday
                        : '${TodoLabels.weekdayName(l10n, date.weekday)} '
                              '${date.day}',
                  ),
                  selected:
                      TodoHabitRules.dayIndex(date) ==
                      TodoHabitRules.dayIndex(day),
                  onSelected: (_) => onChanged(date),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// 一条记录：时刻、量（休息为“休息”；由专注记下的注明“专注”）与删除。
class _LogRow extends StatelessWidget {
  const _LogRow({
    required this.log,
    required this.habit,
    required this.onDelete,
  });

  final TodoCheckinRow log;
  final TodoHabit habit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final rest = TodoCheckinKind.of(log.kind) == TodoCheckinKind.rest;
    final amount = rest
        ? l10n.todoHabitRestLabel
        : habit.kind == TodoHabitKind.check
        ? l10n.todoHabitCheckIn
        : '+${TodoHabitFormat.value(l10n, habit, log.value)}';
    return Padding(
      padding: const EdgeInsets.only(left: AppSpacing.s),
      child: Row(
        children: <Widget>[
          Text(
            DateFormat.Hm(l10n.localeName).format(log.createdAt),
            style: theme.textTheme.bodyMedium?.copyWith(
              color: scheme.onSurfaceVariant,
              fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(width: AppSpacing.m),
          Expanded(
            child: Text(
              _fromFocus(log) ? '$amount · ${l10n.todoFocusTitle}' : amount,
              style: theme.textTheme.bodyLarge,
            ),
          ),
          IconButton(
            tooltip: l10n.commonDelete,
            onPressed: onDelete,
            icon: FaIcon(
              FontAwesomeIcons.xmark,
              size: 16,
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

/// 这条记录是不是专注结束时自动记下的（`metadata` 里有来源的专注）。
bool _fromFocus(TodoCheckinRow log) {
  try {
    final meta = jsonDecode(log.metadata);
    return meta is Map &&
        meta[TodoCheckinMetadataKeys.focusSessionId] is String;
  } on FormatException {
    return false;
  }
}
