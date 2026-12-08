import '../../../l10n/app_localizations.dart';
import '../../database/app_database.dart';
import '../day_start_settings.dart';
import 'todo_digest_planner.dart';
import 'todo_habit_reminder_format.dart';
import 'todo_habit_reminder_planner.dart';
import 'todo_notification_gateway.dart';
import 'todo_reminder_format.dart';
import 'todo_reminder_planner.dart';

/// 同一轮里为普通提醒、每日摘要、打卡分配系统通知名额。
Map<int, TodoNotificationRequest> planTodoNotificationRequests({
  required List<TodoRow> todos,
  required List<TodoRow> habits,
  required List<TodoCheckinRow> checkins,
  required DateTime now,
  required int limit,
  required Set<int> pendingIds,
  required int? digestMinute,
  required int snoozeMinutes,
  required bool hideOnLockScreen,
  required bool? androidExact,
  required AppLocalizations l10n,
  DayBoundary boundary = DayBoundary.midnight,
}) {
  // 摘要沿用已有的预留名额。打卡只能用普通提醒和摘要排完后的余量。
  final digests = digestMinute == null
      ? const <PlannedTodoDigest>[]
      : planTodoDigests(
          todos: todos,
          now: now,
          minute: digestMinute,
          pendingIds: pendingIds,
          boundary: boundary,
        ).take(limit).toList();
  TodoNotificationRequest request(PlannedReminder reminder, String body) =>
      TodoNotificationRequest(
        reminder: reminder,
        body: body,
        languageCode: l10n.localeName,
        snoozeMinutes: snoozeMinutes,
        hideOnLockScreen: hideOnLockScreen,
        androidExact: androidExact,
      );
  final requests = <int, TodoNotificationRequest>{
    for (final reminder in planTodoReminders(
      todos: todos,
      now: now,
      limit: limit - digests.length,
      pendingIds: pendingIds,
    ))
      reminder.id: request(
        reminder,
        formatTodoReminderNotificationBody(l10n, reminder),
      ),
  };
  for (final digest in digests) {
    final text = formatTodoDigestNotification(l10n, digest);
    requests[digest.id] = request(digest.toReminder(text.title), text.body);
  }
  if (requests.length >= limit) return requests;
  for (final plan in planTodoHabitReminders(
    habits: habits,
    checkins: checkins,
    now: now,
    pendingIds: pendingIds,
    boundary: boundary,
  )) {
    requests.putIfAbsent(
      plan.reminder.id,
      () => todoHabitNotificationRequest(
        l10n: l10n,
        plan: plan,
        hideOnLockScreen: hideOnLockScreen,
        androidExact: androidExact,
      ),
    );
    if (requests.length >= limit) break;
  }
  return requests;
}
