import '../../../l10n/app_localizations.dart';
import 'todo_habit_reminder_format.dart';
import 'todo_system_calendar_planner.dart';

/// 按界面语言组装系统日历事件备注与 `.ics` 导出共用的本地化标签。
TodoCalendarEventLabels todoCalendarEventLabelsOf(AppLocalizations l10n) =>
    TodoCalendarEventLabels(
      sourceFooter: l10n.todoCalendarEventSourceFooter,
      snoozedHeader: l10n.todoNotificationSnoozedBody,
      formatDueDateLine: (DateTime dueDay) =>
          l10n.todoCalendarEventDueDate(l10n.formatFullDate(dueDay)),
      formatHabitBody: (plan) => formatTodoHabitReminderBody(l10n, plan),
    );
