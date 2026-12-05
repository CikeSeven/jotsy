import 'dart:async';

import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../../app/theme/app_spacing.dart';
import '../../../core/database/app_database.dart';
import '../../app_surface/widgets/app_glass_field.dart';
import '../../widgets/app_modal/app_dialog.dart';
import '../../widgets/expressive_button_group.dart';
import 'todo_habit_motion.dart';
import 'todo_time_picker.dart';

/// 打卡编辑面板的提醒分组卡（对齐设计稿《新建打卡》）：
///
/// 收进同一个 24dp `surfaceContainerLow` 卡片里：
/// 1. `定时提醒` 开关行（开时折叠展开最多 3 个时间胶囊与“添加时间”）；
/// 2. `间隔提醒` 开关行（按 [allowsInterval] 平滑折叠；开时展开间隔与起止时间）。
///
/// 只编辑面板草稿；用户新增或打开提醒时通知调用方检查系统权限。
class TodoHabitReminderFields extends StatelessWidget {
  const TodoHabitReminderFields({
    super.key,
    required this.reminders,
    required this.allowsInterval,
    required this.onChanged,
    required this.onReminderAdded,
  });

  final TodoHabitReminders reminders;
  final bool allowsInterval;
  final ValueChanged<TodoHabitReminders> onChanged;
  final VoidCallback onReminderAdded;

  Future<void> _pickFixed(BuildContext context, [int? previous]) async {
    final chosen = await pickTodoTime(
      context,
      previous ?? TodoHabitReminders.defaultFixedTime,
    );
    if (chosen == null ||
        !context.mounted ||
        reminders.fixedMinutes.contains(chosen)) {
      return;
    }
    onChanged(
      reminders.copyWith(
        fixedMinutes: <int>[
          for (final minute in reminders.fixedMinutes)
            if (minute != previous) minute,
          chosen,
        ],
      ),
    );
    if (previous == null) onReminderAdded();
  }

  Future<void> _pickWindow(BuildContext context, {required bool start}) async {
    final chosen = await pickTodoTime(
      context,
      start ? reminders.startMinute : reminders.endMinute,
    );
    if (chosen == null || !context.mounted) return;
    if (start
        ? chosen >= reminders.endMinute
        : chosen <= reminders.startMinute) {
      await showAppDialog<void>(
        context: context,
        builder: (BuildContext context) => AlertDialog(
          content: Text(context.l10n.todoHabitReminderInvalidWindow),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(MaterialLocalizations.of(context).okButtonLabel),
            ),
          ],
        ),
      );
      return;
    }
    onChanged(
      start
          ? reminders.copyWith(startMinute: chosen)
          : reminders.copyWith(endMinute: chosen),
    );
  }

  void _toggleFixed(bool value) {
    if (value) {
      onChanged(
        reminders.copyWith(
          fixedMinutes: const <int>[TodoHabitReminders.defaultFixedTime],
        ),
      );
      onReminderAdded();
    } else {
      onChanged(reminders.copyWith(fixedMinutes: const <int>[]));
    }
  }

  void _toggleInterval(bool value) {
    onChanged(reminders.copyWith(intervalEnabled: value));
    if (value) onReminderAdded();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final glassField = AppGlassField.of(context);
    final fixedEnabled = reminders.fixedMinutes.isNotEmpty;
    final timesSummary = reminders.fixedMinutes
        .map((int m) => todoTimeOfDay(m).format(context))
        .join(' · ');
    final interval = formatHabitReminderInterval(
      l10n,
      reminders.intervalMinutes,
    );
    final startText = todoTimeOfDay(reminders.startMinute).format(context);
    final endText = todoTimeOfDay(reminders.endMinute).format(context);

    return Container(
      padding: const EdgeInsets.symmetric(vertical: 4),
      decoration: BoxDecoration(
        color: glassField?.fill ?? scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(24),
        border: switch (glassField?.border) {
          final BorderSide side => Border.fromBorderSide(side),
          null => null,
        },
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          _SwitchRow(
            icon: FontAwesomeIcons.bell,
            title: l10n.todoHabitReminderFixed,
            subtitle: fixedEnabled
                ? l10n.todoHabitReminderFixedSub(timesSummary)
                : l10n.todoHabitDetailRemindersOff,
            value: fixedEnabled,
            onChanged: _toggleFixed,
          ),
          HabitFold(
            open: fixedEnabled,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 0, 16, 10),
              child: Wrap(
                spacing: AppSpacing.s,
                runSpacing: AppSpacing.xs,
                children: <Widget>[
                  for (final minute in reminders.fixedMinutes)
                    InputChip(
                      avatar: const FaIcon(FontAwesomeIcons.bell, size: 12),
                      label: Text(todoTimeOfDay(minute).format(context)),
                      onPressed: () => unawaited(_pickFixed(context, minute)),
                      deleteIcon: const FaIcon(
                        FontAwesomeIcons.xmark,
                        size: 13,
                      ),
                      deleteButtonTooltipMessage: l10n.todoReminderRemove,
                      onDeleted: () => onChanged(
                        reminders.copyWith(
                          fixedMinutes: reminders.fixedMinutes.where(
                            (int time) => time != minute,
                          ),
                        ),
                      ),
                    ),
                  if (reminders.fixedMinutes.length <
                      TodoHabitReminders.maxFixedTimes)
                    TextButton.icon(
                      onPressed: () => unawaited(_pickFixed(context)),
                      icon: const FaIcon(FontAwesomeIcons.plus, size: 13),
                      label: Text(l10n.todoHabitReminderAddTime),
                    ),
                ],
              ),
            ),
          ),
          HabitFold(
            open: allowsInterval,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                _SwitchRow(
                  icon: FontAwesomeIcons.clock,
                  title: l10n.todoHabitReminderInterval,
                  subtitle: reminders.intervalEnabled
                      ? l10n.todoHabitReminderWindowSummary(
                          interval,
                          startText,
                          endText,
                        )
                      : l10n.todoHabitDetailRemindersOff,
                  value: reminders.intervalEnabled,
                  onChanged: _toggleInterval,
                ),
                HabitFold(
                  open: reminders.intervalEnabled,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(18, 0, 16, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        ExpressiveButtonGroup<int>(
                          minSegmentWidth: 62,
                          segmentPadding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 8,
                          ),
                          segments: <ButtonSegment<int>>[
                            for (final minutes in TodoHabitReminders.intervals)
                              ButtonSegment<int>(
                                value: minutes,
                                label: Text(
                                  formatHabitReminderInterval(l10n, minutes),
                                ),
                              ),
                          ],
                          selected: <int>{reminders.intervalMinutes},
                          onSelectionChanged: (Set<int> selected) => onChanged(
                            reminders.copyWith(
                              intervalMinutes: selected.single,
                            ),
                          ),
                        ),
                        const SizedBox(height: AppSpacing.s),
                        Wrap(
                          spacing: AppSpacing.s,
                          runSpacing: AppSpacing.xs,
                          children: <Widget>[
                            FilledButton.tonal(
                              style: AppGlassField.tonalButtonStyle(context),
                              onPressed: () =>
                                  unawaited(_pickWindow(context, start: true)),
                              child: Text(
                                l10n.todoHabitReminderStart(startText),
                              ),
                            ),
                            FilledButton.tonal(
                              style: AppGlassField.tonalButtonStyle(context),
                              onPressed: () =>
                                  unawaited(_pickWindow(context, start: false)),
                              child: Text(l10n.todoHabitReminderEnd(endText)),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SwitchRow extends StatelessWidget {
  const _SwitchRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final FaIconData icon;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () => onChanged(!value),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 64),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 8, 12, 8),
            child: Row(
              children: <Widget>[
                SizedBox(
                  width: 22,
                  child: Center(
                    child: FaIcon(
                      icon,
                      size: 17,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        title,
                        style: theme.textTheme.bodyLarge?.copyWith(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        maxLines: 2,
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
                Switch(value: value, onChanged: onChanged),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

String formatHabitReminderInterval(AppLocalizations l10n, int minutes) =>
    minutes == 90
    ? l10n.todoHabitReminderHourAndHalf
    : l10n.todoHabitReminderHours(minutes ~/ 60);

String? formatHabitReminderSummary(BuildContext context, TodoHabit habit) {
  if (!habit.hasReminders) return null;
  final l10n = context.l10n;
  final reminders = habit.reminders;
  final times = <String>[
    for (final minute in reminders.fixedMinutes)
      todoTimeOfDay(minute).format(context),
    if (habit.intervalRemindersEnabled)
      l10n.todoHabitReminderEvery(
        formatHabitReminderInterval(l10n, reminders.intervalMinutes),
      ),
  ];
  return l10n.todoHabitReminderSummary(times.join(' · '));
}
