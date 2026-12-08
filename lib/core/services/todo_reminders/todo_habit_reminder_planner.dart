import '../../database/app_database.dart';
import '../day_start_settings.dart';
import 'todo_reminder_planner.dart';

/// 输入打卡、记录和本地时钟，输出从今天起七天内的候选通知。统计沿用
/// TodoHabitProgress，名额由统一对账按时间分配。
///
/// 只新排 [now] 之后的提醒；今天仍在系统队列中（[pendingIds]）且依然有效
/// 的提醒会保留在规划结果里，避免 Android 非精确闹钟延迟投递期间被对账取消。
typedef PlannedTodoHabitReminder = ({
  PlannedReminder reminder,
  TodoHabit habit,
  double value,
});

List<PlannedTodoHabitReminder> planTodoHabitReminders({
  required Iterable<TodoRow> habits,
  required Iterable<TodoCheckinRow> checkins,
  required DateTime now,
  Set<int> pendingIds = const <int>{},
  DayBoundary boundary = DayBoundary.midnight,
}) {
  final today = boundary.dayOf(now);
  final todayText = formatAnniversaryDate(today);
  final monday = formatAnniversaryDate(TodoHabitRules.weekStart(today));
  final logs = <String, List<TodoHabitLog>>{};
  for (final row in checkins) {
    // 排程只需要本周截至今天的数据，未来的记录不能让未来提醒提前消失。
    if (row.day.compareTo(monday) < 0 || row.day.compareTo(todayText) > 0) {
      continue;
    }
    final log = todoHabitLogOf(row);
    if (log != null) (logs[row.todoId] ??= <TodoHabitLog>[]).add(log);
  }

  final planned = <PlannedTodoHabitReminder>[];
  for (final row in habits) {
    if (row.completedAt != null) continue;
    final habit = TodoHabit.decode(row.habit);
    if (habit == null || !habit.hasReminders) continue;
    final progress = TodoHabitProgress.build(
      habit: habit,
      start: boundary.dayOf(row.createdAt),
      logs: logs[row.todoId] ?? const <TodoHabitLog>[],
      today: today,
    );
    for (var offset = 0; offset < 7; offset++) {
      final day = DateTime(today.year, today.month, today.day + offset);
      if (!habit.schedule.isScheduledOn(day) || progress.dayTotal(day).rest) {
        continue;
      }
      final weekly = habit.period == TodoHabitPeriod.week;
      final value = weekly ? progress.weekValue(day) : progress.valueOn(day);
      if (habit.atLeast &&
          (value >= habit.goal ||
              (habit.schedule.kind == TodoHabitScheduleKind.timesPerWeek &&
                  progress.weekMet(day)))) {
        continue;
      }
      final config = habit.reminders;
      final minutes = config.fixedMinutes.toSet();
      if (habit.intervalRemindersEnabled) {
        final window = config.endMinute - config.startMinute;
        // 两侧用相同的整数尺度，边界上刚好达标时不因浮点除法误差多响一次。
        final current = (value * 100).round();
        final goal = (habit.goal * 100).round();
        for (
          var elapsed = config.intervalMinutes;
          elapsed <= window;
          elapsed += config.intervalMinutes
        ) {
          if (current * window < goal * elapsed) {
            minutes.add(config.startMinute + elapsed);
          }
        }
      }
      for (final minute in minutes) {
        final hour = minute ~/ 60;
        // 跨日分界开启且提醒时刻早于分界整点：该逻辑日对应的凌晨触发点在
        // 次日，保证计划、达标判断与通知“记一笔”写库落入同一个逻辑日。
        final dayOffset = boundary.isShifted && hour < boundary.startHour
            ? 1
            : 0;
        final fireAt = DateTime(
          day.year,
          day.month,
          day.day + dayOffset,
          hour,
          minute % 60,
        );
        // 夏令时跳过的本地时刻不会被挪到用户没选的另一个时刻，也不会跨出逻辑日。
        if (fireAt.hour * 60 + fireAt.minute != minute ||
            boundary.dayOf(fireAt) != day) {
          continue;
        }
        final id = todoReminderNotificationId(
          '$kTodoHabitPayloadPrefix${row.todoId}',
          fireAt,
        );
        // 正常对账保留仍在系统队列里的有效提醒（如 Android 非精确闹钟延迟
        // 投递），调度器不会重排已过点提醒，设备重启恢复仍会跳过它们。
        if (!fireAt.isAfter(now) && !pendingIds.contains(id)) {
          continue;
        }
        planned.add((
          reminder: PlannedReminder(
            id: id,
            todoId: row.todoId,
            title: row.title,
            occurrence: day,
            dueMinute: null,
            fireAt: fireAt,
            habit: true,
          ),
          habit: habit,
          value: value,
        ));
      }
    }
  }
  return planned..sort((a, b) {
    final time = a.reminder.fireAt.compareTo(b.reminder.fireAt);
    return time != 0 ? time : a.reminder.id.compareTo(b.reminder.id);
  });
}
