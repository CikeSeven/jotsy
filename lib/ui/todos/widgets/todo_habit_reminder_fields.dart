import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../../app/theme/app_spacing.dart';
import '../../../core/database/app_database.dart';
import '../../app_surface/widgets/app_glass_field.dart';
import '../../widgets/app_modal/app_dialog.dart';
import '../../widgets/expressive_button_group.dart';
import 'todo_time_picker.dart';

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
        fixedMinutes: [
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
        builder: (context) => AlertDialog(
          content: Text(context.l10n.todoHabitReminderInvalidWindow),
          actions: [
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

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final interval = formatHabitReminderInterval(
      l10n,
      reminders.intervalMinutes,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(l10n.todoHabitReminderFixed, style: theme.textTheme.labelLarge),
        const SizedBox(height: AppSpacing.xs),
        Wrap(
          spacing: AppSpacing.s,
          runSpacing: AppSpacing.xs,
          children: [
            for (final minute in reminders.fixedMinutes)
              InputChip(
                avatar: const FaIcon(FontAwesomeIcons.bell, size: 12),
                label: Text(todoTimeOfDay(minute).format(context)),
                onPressed: () => _pickFixed(context, minute),
                deleteIcon: const FaIcon(FontAwesomeIcons.xmark, size: 14),
                deleteButtonTooltipMessage: l10n.todoReminderRemove,
                onDeleted: () => onChanged(
                  reminders.copyWith(
                    fixedMinutes: reminders.fixedMinutes.where(
                      (time) => time != minute,
                    ),
                  ),
                ),
              ),
            if (reminders.fixedMinutes.length <
                TodoHabitReminders.maxFixedTimes)
              TextButton.icon(
                onPressed: () => _pickFixed(context),
                icon: const FaIcon(FontAwesomeIcons.plus, size: 14),
                label: Text(l10n.todoHabitReminderAddTime),
              ),
          ],
        ),
        if (allowsInterval) ...[
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(l10n.todoHabitReminderInterval),
            value: reminders.intervalEnabled,
            onChanged: (value) {
              onChanged(reminders.copyWith(intervalEnabled: value));
              if (value) onReminderAdded();
            },
          ),
          if (reminders.intervalEnabled) ...[
            ExpressiveButtonGroup<int>(
              minSegmentWidth: 66,
              segmentPadding: const EdgeInsets.symmetric(
                horizontal: 6,
                vertical: 8,
              ),
              segments: [
                for (final minutes in TodoHabitReminders.intervals)
                  ButtonSegment(
                    value: minutes,
                    label: Text(formatHabitReminderInterval(l10n, minutes)),
                  ),
              ],
              selected: {reminders.intervalMinutes},
              onSelectionChanged: (selected) => onChanged(
                reminders.copyWith(intervalMinutes: selected.single),
              ),
            ),
            const SizedBox(height: AppSpacing.s),
            Wrap(
              spacing: AppSpacing.s,
              children: [
                FilledButton.tonal(
                  style: AppGlassField.tonalButtonStyle(context),
                  onPressed: () => _pickWindow(context, start: true),
                  child: Text(
                    l10n.todoHabitReminderStart(
                      todoTimeOfDay(reminders.startMinute).format(context),
                    ),
                  ),
                ),
                FilledButton.tonal(
                  style: AppGlassField.tonalButtonStyle(context),
                  onPressed: () => _pickWindow(context, start: false),
                  child: Text(
                    l10n.todoHabitReminderEnd(
                      todoTimeOfDay(reminders.endMinute).format(context),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              l10n.todoHabitReminderWindowSummary(
                interval,
                todoTimeOfDay(reminders.startMinute).format(context),
                todoTimeOfDay(reminders.endMinute).format(context),
              ),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ],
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
  final times = [
    for (final minute in reminders.fixedMinutes)
      todoTimeOfDay(minute).format(context),
    if (habit.intervalRemindersEnabled)
      l10n.todoHabitReminderEvery(
        formatHabitReminderInterval(l10n, reminders.intervalMinutes),
      ),
  ];
  return l10n.todoHabitReminderSummary(times.join(' · '));
}
