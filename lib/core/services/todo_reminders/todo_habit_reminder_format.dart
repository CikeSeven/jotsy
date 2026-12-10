import '../../../l10n/app_localizations.dart';
import '../../database/app_database.dart';
import 'todo_habit_format.dart';
import 'todo_habit_reminder_planner.dart';
import 'todo_notification_gateway.dart';

/// 打卡提醒的进度正文（通知与系统日历备注共用）。
String formatTodoHabitReminderBody(
  AppLocalizations l10n,
  PlannedTodoHabitReminder plan,
) {
  final habit = plan.habit;
  final weekly = habit.period == TodoHabitPeriod.week;
  final value = plan.value;
  if (value == 0) {
    return weekly
        ? l10n.todoHabitReminderEmptyWeek
        : l10n.todoHabitReminderEmptyDay;
  }
  final progress = TodoHabitFormat.progress(l10n, habit, value, habit.goal);
  final heading = weekly
      ? l10n.todoHabitReminderProgressWeek(progress)
      : l10n.todoHabitReminderProgressDay(progress);
  final gap = TodoHabitFormat.value(l10n, habit, (habit.goal - value).abs());
  final status = habit.atLeast
      ? l10n.todoHabitRemaining(gap)
      : value > habit.goal
      ? l10n.todoHabitOver(gap)
      : l10n.todoHabitAllowance(gap);
  return '$heading · $status';
}

/// 同一份通知文案供前台排程与后台打卡后的对账使用。
TodoNotificationRequest todoHabitNotificationRequest({
  required AppLocalizations l10n,
  required PlannedTodoHabitReminder plan,
  required bool hideOnLockScreen,
  required bool? androidExact,
}) {
  final habit = plan.habit;
  final body = formatTodoHabitReminderBody(l10n, plan);
  final quickValue = habit.quickLogValue;
  return TodoNotificationRequest(
    reminder: plan.reminder,
    body: body,
    languageCode: l10n.localeName,
    snoozeMinutes: 10,
    hideOnLockScreen: hideOnLockScreen,
    androidExact: androidExact,
    habitAction: quickValue == null
        ? null
        : (
            label: habit.kind == TodoHabitKind.check
                ? l10n.todoHabitCheckIn
                : '+${TodoHabitFormat.value(l10n, habit, quickValue)}',
            value: quickValue,
          ),
  );
}
