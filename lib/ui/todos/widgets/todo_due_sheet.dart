import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../widgets/app_modal/app_date_time_picker.dart';
import '../../widgets/app_modal/ios_choice_sheet.dart';
import '../../widgets/app_modal/ios_picker_sheet.dart';
import '../viewmodels/todo_reschedule.dart';
import 'todo_labels.dart';
import 'todo_sheet.dart';
import 'todo_time_picker.dart';

/// 截止日面板的结果：新的日期与时刻；[date] 为 null 即移除日期。
@immutable
class TodoDueChoice {
  const TodoDueChoice({required this.date, this.minute});

  const TodoDueChoice.remove() : date = null, minute = null;

  final DateTime? date;
  final int? minute;
}

/// 选截止日（改期面板，滑动、右键、多选、详情与规划今天共用）：今天 / 明天
/// / 本周末 / 下周一 / 一周后 / 选择日期…，每项写出具体的星期与日子
/// （日子见 [TodoRescheduleDays]）；再给“设置时间”（或“全天”）与已有日期时
/// 的“移除日期”。选日子时保留原来的时刻。关闭面板不改动时为 null。
Future<TodoDueChoice?> showTodoDueSheet(
  BuildContext context, {
  required DateTime? date,
  required int? minute,
  required DateTime today,
}) {
  final l10n = context.l10n;
  final days = TodoRescheduleDays.of(today);
  String dayOf(DateTime day) => l10n.todoHeroDate(
    TodoLabels.weekdayName(l10n, day.weekday),
    l10n.formatMonthDay(day),
  );
  bool same(DateTime a) => date != null && DateUtils.isSameDay(a, date);
  TodoDueChoice pick(DateTime day) => TodoDueChoice(date: day, minute: minute);
  TodoDueChoice timed(TimeOfDay time) =>
      TodoDueChoice(date: date ?? today, minute: time.hour * 60 + time.minute);
  final initialDay = DateUtils.dateOnly(date ?? today);
  // 导入的旧截止日也要能原样打开，不让系统滚轮静默夹到另一天。
  final lower = DateTime(today.year - 10);
  final upper = DateTime(today.year + 30, 12, 31);
  final first = initialDay.isBefore(lower) ? initialDay : lower;
  final last = initialDay.isAfter(upper) ? initialDay : upper;
  final initialTime = todoTimeOfDay(minute ?? 9 * 60);
  final datePicker = iosDateSheet(
    context,
    initial: initialDay,
    first: first,
    last: last,
  ).map(pick);
  final timePicker = iosTimeSheet(
    context,
    initial: initialTime,
    use24Hour: iosUses24Hours(context),
  ).map(timed);
  final presets = [
    (FontAwesomeIcons.solidSun, l10n.todoDueToday, days.today),
    (FontAwesomeIcons.arrowRight, l10n.todoDueTomorrow, days.tomorrow),
    (FontAwesomeIcons.mugHot, l10n.todoDueThisWeekend, days.weekend),
    (FontAwesomeIcons.forward, l10n.todoDueNextWeek, days.nextMonday),
    (FontAwesomeIcons.calendarWeek, l10n.todoDueInAWeek, days.inAWeek),
  ];
  final rows = <AppSheetChoice<TodoDueChoice>>[
    for (final (icon, label, day) in presets)
      AppSheetChoice(
        icon: icon,
        title: label,
        detail: dayOf(day),
        selected: same(day),
        value: pick(day),
      ),
    AppSheetChoice(
      icon: FontAwesomeIcons.calendarDays,
      title: l10n.todoDuePickDate,
      detail: date == null || presets.any((p) => same(p.$3))
          ? null
          : dayOf(date),
      picker: datePicker,
    ),
    AppSheetChoice(
      icon: FontAwesomeIcons.clock,
      title: l10n.todoDueSetTime,
      detail: minute == null
          ? null
          : TodoLabels.formatTodoTime(context, minute),
      picker: timePicker,
    ),
    if (date != null && minute != null)
      AppSheetChoice(
        icon: FontAwesomeIcons.solidCalendar,
        title: l10n.todoDueAllDay,
        value: TodoDueChoice(date: date),
      ),
    if (date != null)
      AppSheetChoice(
        icon: FontAwesomeIcons.xmark,
        title: l10n.todoDueRemove,
        destructive: true,
        value: const TodoDueChoice.remove(),
      ),
  ];
  return showTodoSheet<TodoDueChoice>(
    context: context,
    iosSheet: iosChoiceSheet(context, l10n.todoFieldDue, rows),
    builder: (BuildContext sheetContext) {
      Future<void> select(AppSheetChoice<TodoDueChoice> row) async {
        var choice = row.value;
        if (row.picker == datePicker) {
          final picked = await showAppDatePicker(
            context: sheetContext,
            initialDate: initialDay,
            firstDate: first,
            lastDate: last,
          );
          if (picked != null) choice = pick(picked);
        } else if (row.picker == timePicker) {
          final picked = await showAppTimePicker(
            context: sheetContext,
            initialTime: initialTime,
          );
          if (picked != null) choice = timed(picked);
        }
        if (choice != null && sheetContext.mounted) {
          Navigator.of(sheetContext).pop(choice);
        }
      }

      return TodoSheetBody(
        title: l10n.todoFieldDue,
        children: [
          for (final row in rows) ...[
            if (row.picker == timePicker)
              const Divider(indent: 16, endIndent: 16),
            TodoSheetOption(
              icon: row.icon,
              label: row.title,
              detail: row.detail,
              selected: row.selected,
              destructive: row.destructive,
              onTap: () => select(row),
            ),
          ],
        ],
      );
    },
  );
}
