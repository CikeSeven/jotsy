import '../../../l10n/app_localizations.dart';
import '../../database/app_database.dart';
import '../day_start_settings.dart';
import 'todo_habit_reminder_format.dart';
import 'todo_habit_reminder_planner.dart';
import 'todo_notification_gateway.dart';
import 'todo_reminder_planner.dart';

/// 通知按钮算在按下时的本地今天。在同一事务校验当前配置，避免用过时的
/// 按钮记入已经变更的快捷加量，或者给已删除、已结束的打卡写入。
Future<bool> applyTodoHabitNotificationAction(
  AppDatabase database,
  TodoNotificationEvent event, {
  required DateTime now,
  DayBoundary boundary = DayBoundary.midnight,
}) => database.transaction(() async {
  final row = await database.getTodo(event.todoId);
  final habit = TodoHabit.decode(row?.habit);
  final value = event.habitValue;
  if (!event.habit ||
      row?.completedAt != null ||
      habit == null ||
      !habit.hasReminders ||
      value == null ||
      value != habit.quickLogValue) {
    return false;
  }
  return await database.addTodoCheckin(
        TodoCheckinInput(
          todoId: event.todoId,
          day: boundary.dayOf(now),
          value: value,
          at: now,
        ),
      ) !=
      null;
});

/// 主 isolate 不在时，立即重算本打卡已经占用的通知。保持其它打卡、普通
/// 待办和摘要的名额，完整补齐窗口交给下次前台对账。
Future<void> reconcileBackgroundTodoHabitReminders({
  required AppDatabase database,
  required TodoNotificationGateway gateway,
  required String todoId,
  required DateTime now,
  required AppLocalizations l10n,
  required bool hideOnLockScreen,
  required bool? androidExact,
  DayBoundary boundary = DayBoundary.midnight,
}) async {
  final row = await database.getTodo(todoId);
  final checkins = await database.getTodoCheckinsSince(
    todoId,
    TodoHabitRules.weekStart(boundary.dayOf(now)),
  );
  final pending = await gateway.pending();
  final planned = <int, PlannedTodoHabitReminder>{
    for (final plan in planTodoHabitReminders(
      habits: [?row],
      checkins: checkins,
      now: now,
      pendingIds: pending.keys.toSet(),
      boundary: boundary,
    ))
      plan.reminder.id: plan,
  };
  for (final entry in pending.entries) {
    final decoded = decodeTodoReminderPayload(entry.value, includeHabits: true);
    if (decoded == null || !decoded.habit || decoded.todoId != todoId) continue;
    final plan = planned[entry.key];
    if (plan == null) {
      await gateway.cancel(entry.key);
      continue;
    }
    if (!plan.reminder.fireAt.isAfter(now)) continue;
    final request = todoHabitNotificationRequest(
      l10n: l10n,
      plan: plan,
      hideOnLockScreen: hideOnLockScreen,
      androidExact: androidExact,
    );
    if (entry.value != request.payload) await gateway.schedule(request);
  }
}
