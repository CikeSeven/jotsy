import 'package:flutter/foundation.dart';

import '../../../core/database/app_database.dart';
import 'todo_achievements.dart';
import 'todo_habit_board.dart';

/// 个人最佳；没有数据的项为 null。
@immutable
class TodoAchievementBests {
  const TodoAchievementBests({
    this.longestStreak,
    this.focusDay,
    this.todoDay,
    this.habitDay,
  });

  /// 按天连续最长的打卡。
  final ({TodoHabitEntry entry, int days})? longestStreak;

  /// 专注最长的一天。
  final ({DateTime day, int seconds, int sessions})? focusDay;

  /// 完成待办最多的一天。
  final ({DateTime day, int count})? todoDay;

  /// 记得最多的那个数值 / 计时打卡，单日记得最多的一天。
  final ({TodoHabitEntry entry, DateTime day, double value})? habitDay;

  bool get isEmpty =>
      longestStreak == null &&
      focusDay == null &&
      todoDay == null &&
      habitDay == null;

  factory TodoAchievementBests.of(TodoAchievements data) {
    ({TodoHabitEntry entry, int days})? streak;
    for (final entry in data.habits) {
      if (entry.progress.streakUnit != TodoHabitStreakUnit.day) continue;
      final days = entry.progress.bestStreak;
      if (days > 0 && (streak == null || days > streak.days)) {
        streak = (entry: entry, days: days);
      }
    }
    ({DateTime day, int seconds, int sessions})? focusDay;
    for (final MapEntry(key: day, value: seconds)
        in data.focusSecondsByDay.entries) {
      if (focusDay == null || seconds > focusDay.seconds) {
        focusDay = (
          day: TodoAchievements.dayOf(day),
          seconds: seconds,
          sessions: data.focusSessionsByDay[day] ?? 0,
        );
      }
    }
    ({DateTime day, int count})? todoDay;
    for (final MapEntry(key: day, value: count) in data.todosByDay.entries) {
      if (todoDay == null || count > todoDay.count) {
        todoDay = (day: TodoAchievements.dayOf(day), count: count);
      }
    }
    ({TodoHabitEntry entry, DateTime day, double value})? habitDay;
    for (final entry in data.habitTotals) {
      if (entry.habit.kind == TodoHabitKind.check) continue;
      final best = entry.progress.bestDay;
      if (best == null) continue;
      habitDay = (entry: entry, day: best.day, value: best.value);
      break;
    }
    return TodoAchievementBests(
      longestStreak: streak,
      focusDay: focusDay,
      todoDay: todoDay,
      habitDay: habitDay,
    );
  }
}
