import 'package:flutter/material.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../../app/theme/app_spacing.dart';
import '../../../core/database/app_database.dart';
import '../../widgets/expressive_button_group.dart';
import '../../widgets/text_selection_menu/app_text_context_menu.dart';
import '../viewmodels/todo_habit_draft.dart';
import 'todo_count_stepper.dart';
import 'todo_labels.dart';

/// 打卡编辑面板的分区与各组字段（面板本身见 `todo_habit_editor_sheet.dart`）。
/// 字段只读草稿、经 `onChanged` 交出新草稿，不自己持有状态。

/// 一个分区：粗体小标题 + 内容。
class TodoHabitEditorSection extends StatelessWidget {
  const TodoHabitEditorSection({
    super.key,
    required this.label,
    required this.child,
  });

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.l,
        AppSpacing.l,
        AppSpacing.l,
        0,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            label,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: AppSpacing.s),
          child,
        ],
      ),
    );
  }
}

/// 方式：打勾 / 计量 / 计时。
class TodoHabitKindPicker extends StatelessWidget {
  const TodoHabitKindPicker({
    super.key,
    required this.kind,
    required this.onChanged,
  });

  final TodoHabitKind kind;
  final ValueChanged<TodoHabitKind> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return ExpressiveButtonGroup<TodoHabitKind>(
      segments: <ButtonSegment<TodoHabitKind>>[
        ButtonSegment<TodoHabitKind>(
          value: TodoHabitKind.check,
          label: Text(l10n.todoHabitKindCheck),
        ),
        ButtonSegment<TodoHabitKind>(
          value: TodoHabitKind.amount,
          label: Text(l10n.todoHabitKindAmount),
        ),
        ButtonSegment<TodoHabitKind>(
          value: TodoHabitKind.duration,
          label: Text(l10n.todoHabitKindDuration),
        ),
      ],
      selected: <TodoHabitKind>{kind},
      onSelectionChanged: (Set<TodoHabitKind> value) => onChanged(value.first),
    );
  }
}

/// 目标：按天 / 按周、至少 / 至多（打勾没有至多），以及目标量。
class TodoHabitGoalFields extends StatelessWidget {
  const TodoHabitGoalFields({
    super.key,
    required this.draft,
    required this.goal,
    required this.unit,
    required this.onChanged,
  });

  final TodoHabitDraft draft;
  final TextEditingController goal;
  final TextEditingController unit;
  final ValueChanged<TodoHabitDraft> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final hintStyle = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final hint = draft.period == TodoHabitPeriod.week
        ? l10n.todoHabitPeriodWeekHint
        : draft.kind != TodoHabitKind.check &&
              draft.mode == TodoHabitGoalMode.atMost
        ? l10n.todoHabitModeAtMostHint
        : null;
    const number = TextInputType.numberWithOptions(decimal: true);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Wrap(
          spacing: AppSpacing.s,
          runSpacing: AppSpacing.s,
          children: <Widget>[
            ExpressiveButtonGroup<TodoHabitPeriod>(
              dense: true,
              segments: <ButtonSegment<TodoHabitPeriod>>[
                ButtonSegment<TodoHabitPeriod>(
                  value: TodoHabitPeriod.day,
                  label: Text(l10n.todoHabitPeriodDayShort),
                ),
                ButtonSegment<TodoHabitPeriod>(
                  value: TodoHabitPeriod.week,
                  label: Text(l10n.todoHabitPeriodWeekShort),
                ),
              ],
              selected: <TodoHabitPeriod>{draft.period},
              onSelectionChanged: (Set<TodoHabitPeriod> value) =>
                  onChanged(draft.copyWith(period: value.first)),
            ),
            if (draft.kind != TodoHabitKind.check)
              ExpressiveButtonGroup<TodoHabitGoalMode>(
                dense: true,
                segments: <ButtonSegment<TodoHabitGoalMode>>[
                  ButtonSegment<TodoHabitGoalMode>(
                    value: TodoHabitGoalMode.atLeast,
                    label: Text(l10n.todoHabitModeAtLeast),
                  ),
                  ButtonSegment<TodoHabitGoalMode>(
                    value: TodoHabitGoalMode.atMost,
                    label: Text(l10n.todoHabitModeAtMost),
                  ),
                ],
                selected: <TodoHabitGoalMode>{draft.mode},
                onSelectionChanged: (Set<TodoHabitGoalMode> value) =>
                    onChanged(draft.copyWith(mode: value.first)),
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.m),
        switch (draft.kind) {
          TodoHabitKind.check => TodoCountStepper(
            value: draft.checkGoal,
            max: TodoHabitRules.maxCheckGoal,
            trailing: l10n.todoHabitTimesUnit(draft.checkGoal),
            onChanged: (int value) =>
                onChanged(draft.copyWith(checkGoal: value)),
          ),
          TodoHabitKind.amount => Row(
            children: <Widget>[
              Expanded(
                child: TextField(
                  controller: goal,
                  keyboardType: number,
                  contextMenuBuilder: appTextContextMenuBuilder,
                  decoration: InputDecoration(hintText: l10n.todoHabitGoalHint),
                ),
              ),
              const SizedBox(width: AppSpacing.s),
              SizedBox(
                width: 104,
                child: TextField(
                  controller: unit,
                  maxLength: TodoHabit.maxUnit,
                  contextMenuBuilder: appTextContextMenuBuilder,
                  decoration: InputDecoration(
                    hintText: l10n.todoHabitUnitHint,
                    counterText: '',
                  ),
                ),
              ),
            ],
          ),
          TodoHabitKind.duration => TextField(
            controller: goal,
            keyboardType: number,
            contextMenuBuilder: appTextContextMenuBuilder,
            decoration: InputDecoration(
              hintText: l10n.todoHabitGoalHint,
              suffixText: l10n.todoHabitMinutesUnit,
            ),
          ),
        },
        if (hint != null) ...<Widget>[
          const SizedBox(height: AppSpacing.xs),
          Text(hint, style: hintStyle),
        ],
      ],
    );
  }
}

/// 打卡日（只在按天时出现）：每天 / 固定几天 / 每周几天。
class TodoHabitScheduleFields extends StatelessWidget {
  const TodoHabitScheduleFields({
    super.key,
    required this.draft,
    required this.onChanged,
  });

  final TodoHabitDraft draft;
  final ValueChanged<TodoHabitDraft> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        ExpressiveButtonGroup<TodoHabitScheduleKind>(
          segments: <ButtonSegment<TodoHabitScheduleKind>>[
            ButtonSegment<TodoHabitScheduleKind>(
              value: TodoHabitScheduleKind.daily,
              label: Text(l10n.todoHabitScheduleDaily),
            ),
            ButtonSegment<TodoHabitScheduleKind>(
              value: TodoHabitScheduleKind.weekdays,
              label: Text(l10n.todoHabitScheduleWeekdays),
            ),
            ButtonSegment<TodoHabitScheduleKind>(
              value: TodoHabitScheduleKind.timesPerWeek,
              label: Text(l10n.todoHabitScheduleTimes),
            ),
          ],
          selected: <TodoHabitScheduleKind>{draft.scheduleKind},
          onSelectionChanged: (Set<TodoHabitScheduleKind> value) =>
              onChanged(draft.copyWith(scheduleKind: value.first)),
        ),
        const SizedBox(height: AppSpacing.s),
        switch (draft.scheduleKind) {
          TodoHabitScheduleKind.daily => const SizedBox.shrink(),
          TodoHabitScheduleKind.weekdays => Wrap(
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xs,
            children: <Widget>[
              for (var day = DateTime.monday; day <= DateTime.sunday; day++)
                FilterChip(
                  label: Text(TodoLabels.weekdayName(l10n, day)),
                  selected: draft.weekdays.contains(day),
                  onSelected: (bool on) {
                    final next = draft.weekdays.toSet();
                    on ? next.add(day) : next.remove(day);
                    onChanged(draft.copyWith(weekdays: next));
                  },
                ),
            ],
          ),
          TodoHabitScheduleKind.timesPerWeek => TodoCountStepper(
            value: draft.times,
            max: 6,
            trailing: l10n.todoHabitDaysPerWeekUnit(draft.times),
            onChanged: (int value) => onChanged(draft.copyWith(times: value)),
          ),
        },
      ],
    );
  }
}
