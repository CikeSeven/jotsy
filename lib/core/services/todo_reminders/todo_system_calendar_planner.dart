import 'package:meta/meta.dart';

import '../../../utils/text_truncate.dart';
import '../../database/app_database.dart';
import '../day_start_settings.dart';
import 'todo_habit_reminder_planner.dart';
import 'todo_system_calendar_gateway.dart';

/// 规划器用于拼装系统日历事件备注的本地化文案，避免纯核心规划器强耦合
/// 特定本地化生成类并便于单元测试直接注入。
@immutable
class TodoCalendarEventLabels {
  const TodoCalendarEventLabels({
    required this.sourceFooter,
    required this.snoozedHeader,
    required this.formatDueDateLine,
    required this.formatHabitBody,
  });

  /// 附在事件备注末尾的来源标记（如「由 Jotsy 待办同步」）。
  final String sourceFooter;

  /// 稍后提醒事件的备注前缀（如「稍后提醒」）。
  final String snoozedHeader;

  /// 全天待办提醒的截止日说明（输入本地日期，如「截止：12月10日」）。
  final String Function(DateTime dueDay) formatDueDateLine;

  /// 打卡提醒的进度说明（与系统通知正文同口径）。
  final String Function(PlannedTodoHabitReminder plan) formatHabitBody;
}

/// 系统日历事件默认时长：待办 30 分钟、稍后提醒与打卡 15 分钟。
const Duration kTodoCalendarDefaultDuration = Duration(minutes: 30);
const Duration kTodoCalendarShortDuration = Duration(minutes: 15);

/// 单次同步最多写入系统日历的事件上限，防止高频重复待办写爆系统日历库。
const int kTodoCalendarEventLimit = 150;

/// 备注正文最大长度（UTF-16 码元，按安全截断不切开 Emoji / 代理对）。
const int _maxNoteCodeUnits = 500;

/// 刚触发过的事件在系统日历中保留的宽限时长：只要对应待办仍未完成，避免
/// 提醒刚响完点进系统日历就看不到该日程；待办一旦勾选完成立即删除。
const Duration _recentTriggeredRetention = Duration(hours: 24);

/// 将未完成的待办与打卡规划为需要写入系统本地日历的定时日程（纯函数，无 IO）。
///
/// 核心兼容性规则：
/// - 一律写出**带本地墙钟起止时刻的定时事件**，不写 `ALL_DAY = 1`：
///   Android `CalendarContract` 要求全天事件为 UTC 午夜，国产 ROM 对全天
///   事件的 `Reminders.MINUTES`（尤其是晚于 00:00 所需的负偏移）解析混乱，
///   写定时事件可保证在 Android / iOS / macOS 全平台一分不差准时响铃。
/// - 有具体截止时刻的待办：以截止时刻为事件起点，将同一截止次的全部提前
///   提醒（`fireAt <= dueAt`）合并为同一条事件上的多个闹钟提醒，避免刷屏。
/// - 全天待办的提醒：以提醒触发时刻为事件起点、准时提醒（offset = 0），
///   并在备注注明原截止日期。
/// - 重复待办按 [TodoRecurrence.nextAfter] 展开未来 [horizonDays] 天内的
///   每一次（支持中国法定工作日等 RRULE 无法表达的规则）。
/// - 打卡提醒受 `min(horizonDays, 7)` 约束，复用 [planTodoHabitReminders]。
List<PlannedCalendarEvent> planTodoCalendarEvents({
  required List<TodoRow> todos,
  required List<TodoRow> habits,
  required List<TodoCheckinRow> checkins,
  required DateTime now,
  required int horizonDays,
  required bool includeHabits,
  required TodoCalendarEventLabels labels,
  DayBoundary boundary = DayBoundary.midnight,
  Set<String> existingKeys = const <String>{},
  int limit = kTodoCalendarEventLimit,
}) {
  if (horizonDays <= 0 || limit <= 0) return const <PlannedCalendarEvent>[];

  final retentionStart = now.subtract(_recentTriggeredRetention);
  final horizonEnd = now.add(Duration(days: horizonDays));
  final dayBeforeRetention = DateTime(
    retentionStart.year,
    retentionStart.month,
    retentionStart.day - 1,
  );
  // 窗口外截止的待办可能把提前提醒落进窗口内。
  final lastDueDay = DateTime(
    horizonEnd.year,
    horizonEnd.month,
    horizonEnd.day + TodoReminder.maxDaysBefore,
  );

  final planned = <String, PlannedCalendarEvent>{};

  void putEvent(PlannedCalendarEvent event) {
    final latestAlarm = event.latestAlarmAt;
    if (latestAlarm.isAfter(horizonEnd)) return;
    if (!latestAlarm.isAfter(now)) {
      // 刚过点不久且此前已同步过、待办仍未完成的事件保留 24h；未同步过的过去事件不新建。
      if (latestAlarm.isBefore(retentionStart) ||
          !existingKeys.contains(event.syncKey)) {
        return;
      }
    }
    planned.putIfAbsent(event.syncKey, () => event);
  }

  for (final row in todos) {
    if (row.completedAt != null || row.habit != null) continue;
    final title = row.title.trim();
    if (title.isEmpty) continue;

    final dueText = row.dueDate;
    final due = dueText == null ? null : parseAnniversaryDate(dueText);
    final snoozed = row.snoozedUntil?.toLocal();
    if (snoozed != null) {
      final occ = due ?? DateTime(snoozed.year, snoozed.month, snoozed.day);
      putEvent(
        PlannedCalendarEvent(
          syncKey: 'todo:${row.todoId}:snooze',
          todoId: row.todoId,
          occurrence: formatAnniversaryDate(occ),
          title: title,
          notes: _buildNotes(
            header: labels.snoozedHeader,
            userNote: row.note,
            footer: labels.sourceFooter,
          ),
          startAt: snoozed,
          endAt: snoozed.add(kTodoCalendarShortDuration),
          alarmOffsetsMinutes: const <int>[0],
        ),
      );
    }

    if (due == null) continue;
    final reminders = decodeTodoReminders(row.reminders);
    if (reminders.isEmpty) continue;

    final rule = decodeTodoRepeat(row.repeat);
    final count = rule?.count;
    final done = count == null
        ? null
        : decodeTodoMetadata(row.metadata)[TodoMetadataKeys.repeatDone];
    var remaining = count == null ? null : count - (done is int ? done : 0);
    var occurrence = due;
    if (rule != null && remaining == null && due.isBefore(dayBeforeRetention)) {
      final next = TodoRecurrence.nextAfter(rule, dayBeforeRetention);
      if (next == null) continue;
      occurrence = next;
    }

    while (!occurrence.isAfter(lastDueDay) &&
        (remaining == null || remaining > 0)) {
      if (occurrence.isAfter(dayBeforeRetention)) {
        _planOccurrence(
          row: row,
          title: title,
          occurrence: occurrence,
          reminders: reminders,
          now: now,
          retentionStart: retentionStart,
          horizonEnd: horizonEnd,
          existingKeys: existingKeys,
          labels: labels,
          emit: putEvent,
        );
      }
      if (rule == null) break;
      final next = TodoRecurrence.nextAfter(rule, occurrence);
      if (next == null) break;
      occurrence = next;
      if (remaining != null) remaining--;
    }
  }

  if (includeHabits && habits.isNotEmpty) {
    final habitPlans = planTodoHabitReminders(
      habits: habits,
      checkins: checkins,
      now: now,
      boundary: boundary,
    );
    for (final plan in habitPlans) {
      final fireAt = plan.reminder.fireAt;
      if (fireAt.isAfter(horizonEnd)) continue;
      final title = plan.reminder.title.trim();
      if (title.isEmpty) continue;
      final dayText = formatAnniversaryDate(plan.reminder.occurrence);
      final syncKey =
          'habit:${plan.reminder.todoId}:$dayText:${_stamp(fireAt)}';
      putEvent(
        PlannedCalendarEvent(
          syncKey: syncKey,
          todoId: plan.reminder.todoId,
          occurrence: dayText,
          title: title,
          notes: _buildNotes(
            header: labels.formatHabitBody(plan),
            userNote: null,
            footer: labels.sourceFooter,
          ),
          startAt: fireAt,
          endAt: fireAt.add(kTodoCalendarShortDuration),
          alarmOffsetsMinutes: const <int>[0],
          habit: true,
        ),
      );
    }
  }

  final sorted = planned.values.toList()
    ..sort((a, b) {
      final byStart = a.startAt.compareTo(b.startAt);
      if (byStart != 0) return byStart;
      return a.syncKey.compareTo(b.syncKey);
    });
  return sorted.length <= limit ? sorted : sorted.sublist(0, limit);
}

void _planOccurrence({
  required TodoRow row,
  required String title,
  required DateTime occurrence,
  required List<TodoReminder> reminders,
  required DateTime now,
  required DateTime retentionStart,
  required DateTime horizonEnd,
  required Set<String> existingKeys,
  required TodoCalendarEventLabels labels,
  required void Function(PlannedCalendarEvent event) emit,
}) {
  final occText = formatAnniversaryDate(occurrence);
  final dueMinute = row.dueMinute;

  if (dueMinute != null) {
    final dueAt = DateTime(
      occurrence.year,
      occurrence.month,
      occurrence.day,
      dueMinute ~/ 60,
      dueMinute % 60,
    );
    final offsets = <int>{};
    final afterDueReminders = <DateTime>[];
    for (final reminder in reminders) {
      final fireAt = reminder.fireAt(occurrence, dueMinute);
      if (fireAt == null) continue;
      if (fireAt.isBefore(retentionStart) || fireAt.isAfter(horizonEnd)) {
        continue;
      }
      if (!fireAt.isAfter(dueAt)) {
        offsets.add(dueAt.difference(fireAt).inMinutes);
      } else {
        afterDueReminders.add(fireAt);
      }
    }
    if (offsets.isNotEmpty) {
      final sortedOffsets = offsets.toList()..sort();
      emit(
        PlannedCalendarEvent(
          syncKey: 'todo:${row.todoId}:$occText:due',
          todoId: row.todoId,
          occurrence: occText,
          title: title,
          notes: _buildNotes(
            header: null,
            userNote: row.note,
            footer: labels.sourceFooter,
          ),
          startAt: dueAt,
          endAt: dueAt.add(kTodoCalendarDefaultDuration),
          alarmOffsetsMinutes: sortedOffsets,
        ),
      );
    }
    for (final fireAt in afterDueReminders) {
      emit(
        PlannedCalendarEvent(
          syncKey: 'todo:${row.todoId}:$occText:at:${_stamp(fireAt)}',
          todoId: row.todoId,
          occurrence: occText,
          title: title,
          notes: _buildNotes(
            header: labels.formatDueDateLine(occurrence),
            userNote: row.note,
            footer: labels.sourceFooter,
          ),
          startAt: fireAt,
          endAt: fireAt.add(kTodoCalendarDefaultDuration),
          alarmOffsetsMinutes: const <int>[0],
        ),
      );
    }
    return;
  }

  // 全天待办：每条有效提醒按实际触发时刻写入定时日程，避免各系统全天 UTC 提醒偏差。
  final dueLine = labels.formatDueDateLine(occurrence);
  final seenTimes = <String>{};
  for (final reminder in reminders) {
    final fireAt = reminder.fireAt(occurrence, null);
    if (fireAt == null) continue;
    if (fireAt.isBefore(retentionStart) || fireAt.isAfter(horizonEnd)) {
      continue;
    }
    final stamp = _stamp(fireAt);
    if (!seenTimes.add(stamp)) continue;
    final syncKey = 'todo:${row.todoId}:$occText:at:$stamp';
    if (!fireAt.isAfter(now) && !existingKeys.contains(syncKey)) continue;
    emit(
      PlannedCalendarEvent(
        syncKey: syncKey,
        todoId: row.todoId,
        occurrence: occText,
        title: title,
        notes: _buildNotes(
          header: dueLine,
          userNote: row.note,
          footer: labels.sourceFooter,
        ),
        startAt: fireAt,
        endAt: fireAt.add(kTodoCalendarDefaultDuration),
        alarmOffsetsMinutes: const <int>[0],
      ),
    );
  }
}

String _buildNotes({
  required String? header,
  required String? userNote,
  required String footer,
}) {
  final parts = <String>[];
  final cleanHeader = header?.trim();
  if (cleanHeader != null && cleanHeader.isNotEmpty) {
    parts.add(cleanHeader);
  }
  final cleanNote = userNote?.trim();
  if (cleanNote != null && cleanNote.isNotEmpty) {
    parts.add(truncateCodeUnitsWithEllipsis(cleanNote, _maxNoteCodeUnits));
  }
  final cleanFooter = footer.trim();
  if (cleanFooter.isNotEmpty) {
    parts.add(cleanFooter);
  }
  return parts.join('\n\n');
}

String _stamp(DateTime time) {
  final y = time.year.toString().padLeft(4, '0');
  final m = time.month.toString().padLeft(2, '0');
  final d = time.day.toString().padLeft(2, '0');
  final h = time.hour.toString().padLeft(2, '0');
  final min = time.minute.toString().padLeft(2, '0');
  return '$y$m$d$h$min';
}
