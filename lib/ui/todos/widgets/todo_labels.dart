import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:intl/intl.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../../core/database/app_database.dart';
import '../../../core/services/todo_reminders/todo_reminder_format.dart';
import '../models/todo_settings.dart';
import '../models/todo_view.dart';
import '../viewmodels/todo_priority_colors.dart';

/// 待办的展示文案（列表行、详情页、选择面板、提示共用），保证各处说法一致。
///
/// 时刻统一经 [formatTodoTime] 按系统的 12 / 24 小时制格式化；星期与月日
/// 经 intl 按界面语言格式化，不手写图案。
abstract final class TodoLabels {
  static String smartView(AppLocalizations l10n, TodoSmartView view) =>
      switch (view) {
        TodoSmartView.next => l10n.todoViewNext,
        TodoSmartView.today => l10n.todoViewToday,
        TodoSmartView.planned => l10n.todoViewPlanned,
        TodoSmartView.important => l10n.todoViewImportant,
        TodoSmartView.all => l10n.todoViewAll,
        TodoSmartView.inbox => l10n.todoViewInbox,
        TodoSmartView.completed => l10n.todoViewCompleted,
        TodoSmartView.habits => l10n.todoViewHabits,
      };

  /// 视图的名称：智能视图为其名称，清单为清单名（在 [lists] 里找不到时为
  /// [missing]），标签为标签名。
  static String viewName(
    AppLocalizations l10n,
    TodoView view,
    Iterable<TodoListRow> lists, {
    required String missing,
  }) {
    if (view.tag case final tag?) return tag;
    final listId = view.listId;
    if (listId == null) return smartView(l10n, view.smart!);
    for (final list in lists) {
      if (list.listId == listId) return list.name;
    }
    return missing;
  }

  static FaIconData smartViewIcon(TodoSmartView view) => switch (view) {
    TodoSmartView.next => FontAwesomeIcons.forward,
    TodoSmartView.today => FontAwesomeIcons.solidSun,
    TodoSmartView.planned => FontAwesomeIcons.solidCalendar,
    TodoSmartView.important => FontAwesomeIcons.solidStar,
    TodoSmartView.all => FontAwesomeIcons.layerGroup,
    TodoSmartView.inbox => FontAwesomeIcons.inbox,
    TodoSmartView.completed => FontAwesomeIcons.circleCheck,
    TodoSmartView.habits => FontAwesomeIcons.solidCalendarCheck,
  };

  /// 智能视图的图标底色与图标色（视图面板的方块、概览卡的图标块）：接下来
  /// 为实心 tertiary，今天 primary、计划 tertiary、重要 error、全部 secondary
  /// 的容器色，收集箱与已完成为 `surfaceContainerHighest`，打卡为实心 primary。
  static (Color, Color) smartViewColors(
    ColorScheme scheme,
    TodoSmartView view,
  ) => switch (view) {
    TodoSmartView.next => (scheme.tertiary, scheme.onTertiary),
    TodoSmartView.today => (scheme.primaryContainer, scheme.onPrimaryContainer),
    TodoSmartView.planned => (
      scheme.tertiaryContainer,
      scheme.onTertiaryContainer,
    ),
    TodoSmartView.important => (scheme.errorContainer, scheme.onErrorContainer),
    TodoSmartView.all => (
      scheme.secondaryContainer,
      scheme.onSecondaryContainer,
    ),
    TodoSmartView.inbox || TodoSmartView.completed => (
      scheme.surfaceContainerHighest,
      scheme.onSurfaceVariant,
    ),
    TodoSmartView.habits => (scheme.primary, scheme.onPrimary),
  };

  static String sortMode(AppLocalizations l10n, TodoSortMode mode) =>
      switch (mode) {
        TodoSortMode.manual => l10n.todoSortManual,
        TodoSortMode.due => l10n.todoSortDue,
        TodoSortMode.priority => l10n.todoSortPriority,
        TodoSortMode.created => l10n.todoSortCreated,
      };

  /// 显示时机的说法：“立即显示”“截止当天显示”“截止前 3 天显示”。
  static String lead(AppLocalizations l10n, TodoLead lead) =>
      switch (lead.daysBefore) {
        null => l10n.todoLeadImmediate,
        0 => l10n.todoLeadDueDay,
        final days => l10n.todoLeadDaysBefore(days),
      };

  static String priority(AppLocalizations l10n, TodoPriority priority) =>
      switch (priority) {
        TodoPriority.none => l10n.todoPriorityNone,
        TodoPriority.low => l10n.todoPriorityLow,
        TodoPriority.medium => l10n.todoPriorityMedium,
        TodoPriority.high => l10n.todoPriorityHigh,
      };

  /// 优先级的强调色（高红、中橙、低蓝，见 [TodoPriorityColors]）：方框描边与
  /// 填充、菜单里的旗子；无优先级为 null（用默认描边）。
  static Color? priorityColor(ColorScheme scheme, TodoPriority priority) =>
      TodoPriorityColors.of(scheme, priority)?.accent;

  /// 与 [priorityColor] 配对的前景色（勾选后方框里的对勾）；无优先级为 null。
  static Color? priorityOnColor(ColorScheme scheme, TodoPriority priority) =>
      TodoPriorityColors.of(scheme, priority)?.onAccent;

  /// 一天中的分钟数 → 按系统 12 / 24 小时制的时刻文字。
  static String formatTodoTime(BuildContext context, int minute) {
    return MaterialLocalizations.of(context).formatTimeOfDay(
      TimeOfDay(hour: minute ~/ 60, minute: minute % 60),
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    );
  }

  /// 日期的相对说法：昨天 / 今天 / 明天；一周内写星期；同年写月日；跨年
  /// 写完整日期。
  static String relativeDay(
    AppLocalizations l10n,
    DateTime day,
    DateTime today,
  ) => formatTodoRelativeDay(l10n, day, today);

  /// 截止日（与时刻）的说法，如“明天 15:00”“11月20日”。
  static String due(
    BuildContext context,
    DateTime day,
    int? minute,
    DateTime today,
  ) {
    final l10n = context.l10n;
    final date = relativeDay(l10n, day, today);
    if (minute == null) return date;
    return l10n.todoDueWithTime(date, formatTodoTime(context, minute));
  }

  /// 一行待办的截止日说法；没有日期或日期坏了时为 null。
  static String? dueOfRow(BuildContext context, TodoRow row, DateTime today) {
    final text = row.dueDate;
    final day = text == null ? null : parseAnniversaryDate(text);
    if (day == null) return null;
    return due(context, day, row.dueMinute, today);
  }

  static String reminder(BuildContext context, TodoReminder reminder) =>
      reminderWith(
        context.l10n,
        reminder,
        (int minute) => formatTodoTime(context, minute),
      );

  /// 一条提醒的说法；时刻经 [formatTime] 写出（界面按系统 12 / 24 小时制，
  /// 没有 BuildContext 的地方如 AI 工具卡片的详情写 `HH:MM`）。
  static String reminderWith(
    AppLocalizations l10n,
    TodoReminder reminder,
    String Function(int minute) formatTime,
  ) {
    switch (reminder.kind) {
      case TodoReminderKind.beforeDue:
        final minutes = reminder.minutesBefore;
        if (minutes == 0) return l10n.todoReminderAtDue;
        if (minutes % (24 * 60) == 0) {
          return l10n.todoReminderDaysBefore(minutes ~/ (24 * 60));
        }
        if (minutes % 60 == 0) {
          return l10n.todoReminderHoursBefore(minutes ~/ 60);
        }
        return l10n.todoReminderMinutesBefore(minutes);
      case TodoReminderKind.onDay:
        final time = formatTime(reminder.minuteOfDay);
        if (reminder.dayOffset == 0) return l10n.todoReminderOnDayAt(time);
        return l10n.todoReminderDaysBeforeAt(-reminder.dayOffset, time);
    }
  }

  /// 星期几的名称（[weekday] 为 `DateTime.monday`..`DateTime.sunday`）。
  static String weekdayName(
    AppLocalizations l10n,
    int weekday, {
    bool short = true,
  }) {
    // 2024-01-01 是周一。
    final day = DateTime(2024, 1, weekday);
    return (short
            ? DateFormat.E(l10n.localeName)
            : DateFormat.EEEE(l10n.localeName))
        .format(day);
  }

  /// 重复规则的一句话摘要，如“每 2 周 · 周一、周四”“每月第 2 个周三”。
  static String repeat(AppLocalizations l10n, TodoRepeatRule? rule) {
    if (rule == null) return l10n.todoRepeatNone;
    final interval = rule.interval;
    final String main;
    switch (rule.frequency) {
      case TodoRepeatFrequency.daily:
        main = interval == 1
            ? l10n.todoRepeatDaily
            : l10n.todoRepeatEveryDays(interval);
      case TodoRepeatFrequency.legalWorkdays:
        main = l10n.todoRepeatLegalWorkdays;
      case TodoRepeatFrequency.weekly:
        final days = rule.weekdays.isEmpty
            ? <int>[rule.anchor.weekday]
            : rule.weekdays;
        final names = days
            .map((d) => weekdayName(l10n, d))
            .join(l10n.isZh ? '、' : ', ');
        main = interval == 1 || rule.basis == TodoRepeatBasis.completion
            ? (rule.basis == TodoRepeatBasis.completion
                  ? l10n.todoRepeatEveryWeeks(interval)
                  : l10n.todoRepeatWeeklyOn(names))
            : l10n.todoRepeatSummaryJoin(
                l10n.todoRepeatEveryWeeks(interval),
                names,
              );
      case TodoRepeatFrequency.monthly:
        final String day = switch (rule.monthlyMode) {
          TodoMonthlyMode.dayOfMonth => l10n.todoRepeatMonthlyOnDay(
            rule.anchor.day,
          ),
          TodoMonthlyMode.weekdayOrdinal => l10n.todoRepeatMonthlyOrdinal(
            '${(rule.anchor.day - 1) ~/ 7 + 1}',
            weekdayName(l10n, rule.anchor.weekday, short: false),
          ),
          TodoMonthlyMode.lastDay => l10n.todoRepeatMonthlyLastDay,
        };
        main = rule.basis == TodoRepeatBasis.completion
            ? l10n.todoRepeatEveryMonths(interval)
            : interval == 1
            ? day
            : l10n.todoRepeatSummaryJoin(
                l10n.todoRepeatEveryMonths(interval),
                day,
              );
      case TodoRepeatFrequency.yearly:
        final date = l10n.formatMonthDay(rule.anchor);
        main = rule.basis == TodoRepeatBasis.completion
            ? l10n.todoRepeatEveryYears(interval)
            : interval == 1
            ? l10n.todoRepeatYearlyOn(date)
            : l10n.todoRepeatSummaryJoin(
                l10n.todoRepeatEveryYears(interval),
                date,
              );
    }
    final parts = <String>[main];
    if (rule.basis == TodoRepeatBasis.completion) {
      parts.add(l10n.todoRepeatFromCompletion);
    }
    final until = rule.until;
    if (until != null) {
      parts.add(l10n.todoRepeatEndsOn(l10n.formatFullDate(until)));
    } else if (rule.count != null) {
      parts.add(l10n.todoRepeatEndsAfter(rule.count!));
    }
    return parts.reduce(l10n.todoRepeatSummaryJoin);
  }
}
