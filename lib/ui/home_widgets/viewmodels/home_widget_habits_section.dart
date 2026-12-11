// 快照的「打卡」一节：进行中的打卡项、今日/本周进度、本周七天状态点、连续记录与配色。
//
// 口径完全复用应用内的 `TodoHabitBoard`、`TodoHabitWeekSummary`、`TodoHabitStyle`
// 与 `TodoHabitFormat`（docs/rules/todos.md）；不属于日记内容，应用锁开启时照常显示。
//
// 隐私与规则：
// - 只列出未结束（进行中）的打卡，最多 [kHomeWidgetHabitLimit] 项；
// - “至多”打卡不在小组件上变形成九瓣饼干，超量时由原生切换 danger 色；
// - 数值 / 计时打卡未配置快捷加量（`quickLogValue == null`）时不传 `step`，原生点按退化为打开详情；
// - 颜色由 `TodoHabitStyle.colorsOf` 按明暗分别展开为 ARGB，未设颜色时省略，原生跟随小组件主题。

import 'package:flutter/material.dart' show Brightness, Color, ColorScheme;

import '../../../app/theme/app_color_scheme.dart';
import '../../../core/database/app_database.dart';
import '../../../core/services/day_start_settings.dart';
import '../../../core/services/todo_reminders/todo_habit_format.dart';
import '../../../l10n/app_localizations.dart';
import '../../todos/viewmodels/todo_habit_board.dart';
import '../../todos/viewmodels/todo_habit_style.dart';
import '../../todos/viewmodels/todo_habit_week_summary.dart';
import 'home_widget_today_section.dart';

/// 快照里最多保留几个活跃打卡（4×4 最多展示 5–6 行，留足余量供单选引用）。
const int kHomeWidgetHabitLimit = 16;

Map<String, Object?> buildHomeWidgetHabitsSection({
  required DateTime now,
  required AppLocalizations l10n,
  required Color appSeed,
  required List<TodoRow> habits,
  required List<TodoCheckinRow> checkins,
  DayBoundary boundary = DayBoundary.midnight,
}) {
  final today = boundary.dayOf(now);
  final board = TodoHabitBoard.build(
    habits: habits,
    checkins: checkins,
    today: today,
    boundary: boundary,
  );
  final active = board.active;
  final todayCount = board.todayCount;
  final weekSummary = TodoHabitWeekSummary.build(active, today);
  final lightScheme = appColorSchemeFromSeed(appSeed, Brightness.light);
  final darkScheme = appColorSchemeFromSeed(appSeed, Brightness.dark);
  final monday = TodoHabitRules.weekStart(today);
  final todayIdx = TodoHabitRules.dayIndex(today);

  return <String, Object?>{
    'date': homeWidgetDayKey(today),
    'doneCount': todayCount.done,
    'dueCount': todayCount.total,
    'weekPercent': weekSummary.completionPercent,
    'items': <Object?>[
      for (final entry in active.take(kHomeWidgetHabitLimit))
        _habitItem(
          entry: entry,
          l10n: l10n,
          today: today,
          monday: monday,
          todayIdx: todayIdx,
          lightScheme: lightScheme,
          darkScheme: darkScheme,
        ),
    ],
  };
}

Map<String, Object?> _habitItem({
  required TodoHabitEntry entry,
  required AppLocalizations l10n,
  required DateTime today,
  required DateTime monday,
  required int todayIdx,
  required ColorScheme lightScheme,
  required ColorScheme darkScheme,
}) {
  final habit = entry.habit;
  final span = entry.spanOn(today);
  final step = habit.quickLogValue;
  final icon = TodoHabitStyle.iconOf(habit);
  final scheduledToday =
      habit.period == TodoHabitPeriod.week ||
      habit.schedule.kind == TodoHabitScheduleKind.timesPerWeek ||
      habit.schedule.isScheduledOn(today);

  // 本周 7 天（周一到周日）单字符编码：
  // o = 达成、x = 未达成、t = 今天未达成、f = 未来、r = 休息、n = 非打卡日/开始前。
  final dots = StringBuffer();
  var weekDoneCount = 0;
  final startIdx = TodoHabitRules.dayIndex(entry.progress.start);
  for (var i = 0; i < 7; i++) {
    final day = DateTime(monday.year, monday.month, monday.day + i);
    final idx = TodoHabitRules.dayIndex(day);
    if (idx > todayIdx) {
      dots.write('f');
      continue;
    }
    if (idx < startIdx) {
      dots.write('n');
      continue;
    }
    final total = entry.progress.dayTotal(day);
    if (total.rest) {
      dots.write('r');
      continue;
    }
    final met = entry.progress.metOn(day);
    if (met && (total.count > 0 || !habit.atLeast)) {
      if (total.count > 0) weekDoneCount++;
      dots.write('o');
    } else if (idx == todayIdx) {
      dots.write('t');
    } else if (habit.period == TodoHabitPeriod.day &&
        habit.schedule.kind == TodoHabitScheduleKind.weekdays &&
        !habit.schedule.isScheduledOn(day)) {
      dots.write('n');
    } else {
      dots.write('x');
    }
  }

  Map<String, Object?>? colorMap;
  if (habit.colorKey.isNotEmpty) {
    final light = TodoHabitStyle.colorsOf(habit.colorKey, lightScheme);
    final dark = TodoHabitStyle.colorsOf(habit.colorKey, darkScheme);
    colorMap = <String, Object?>{
      'light': _encodeColors(light),
      'dark': _encodeColors(dark),
    };
  }

  final stepLabel = step == null
      ? null
      : habit.kind == TodoHabitKind.check
      ? '+${TodoHabitFormat.value(l10n, habit, step)}'
      : '+${TodoHabitFormat.value(l10n, habit, step)}';

  final valueShort = _compactHabitValue(l10n, habit, span.value);
  final goalShort = _compactHabitGoal(l10n, habit);
  final progressLabel = TodoHabitFormat.progress(
    l10n,
    habit,
    span.value,
    habit.goal,
  );
  final streak = entry.progress.currentStreak;

  return <String, Object?>{
    'id': entry.id,
    'title': entry.row.title.trim(),
    'icon': 'habit_${icon.name}',
    'kind': habit.kind.name,
    'atLeast': habit.atLeast,
    'period': habit.period.name,
    'dueToday': entry.dueToday,
    'scheduledToday': scheduledToday,
    'restToday': span.rest,
    'value': span.value,
    'goal': habit.goal,
    'unit': habit.unit,
    if (step != null) 'step': step,
    if (stepLabel != null) 'stepLabel': stepLabel,
    'valueShort': valueShort,
    'goalShort': goalShort,
    'progressLabel': progressLabel,
    'streak': streak,
    'streakUnit': entry.progress.streakUnit.name,
    'weekDoneCount': weekDoneCount,
    'weekDots': dots.toString(),
    'colors': ?colorMap,
  };
}

Map<String, int> _encodeColors(TodoHabitColors c) => <String, int>{
  'accent': c.accent.toARGB32(),
  'onAccent': c.onAccent.toARGB32(),
  'container': c.container.toARGB32(),
  'onContainer': c.onContainer.toARGB32(),
  'track': c.track.toARGB32(),
};

String _compactHabitValue(AppLocalizations l10n, TodoHabit habit, double v) {
  return switch (habit.kind) {
    TodoHabitKind.check => '${v.round()}',
    TodoHabitKind.amount =>
      habit.unit.isEmpty
          ? TodoHabitFormat.number(v)
          : '${TodoHabitFormat.number(v)} ${habit.unit}',
    TodoHabitKind.duration => TodoHabitFormat.value(l10n, habit, v),
  };
}

String _compactHabitGoal(AppLocalizations l10n, TodoHabit habit) {
  return switch (habit.kind) {
    TodoHabitKind.check =>
      '/ ${TodoHabitFormat.value(l10n, habit, habit.goal)}',
    TodoHabitKind.amount =>
      habit.unit.isEmpty
          ? '/ ${TodoHabitFormat.number(habit.goal)}'
          : '/ ${TodoHabitFormat.number(habit.goal)} ${habit.unit}',
    TodoHabitKind.duration =>
      '/ ${TodoHabitFormat.value(l10n, habit, habit.goal)}',
  };
}
