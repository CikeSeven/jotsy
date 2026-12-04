import 'package:flutter/foundation.dart';

import '../../../core/database/app_database.dart';
import 'todo_achievements.dart';

/// 里程碑量的是什么。
enum TodoMilestoneMetric { goal, streak, todos, focusHours, checkins }

/// 成就页的里程碑，按难易排（也是页面上的顺序与“同类下一个”的顺序）。
/// 枚举名会写进设置（庆祝过的里程碑），改名等于改存储格式。
enum TodoMilestoneId {
  firstGoal(TodoMilestoneMetric.goal, 1),
  streak7(TodoMilestoneMetric.streak, 7),
  todos100(TodoMilestoneMetric.todos, 100),
  focus10(TodoMilestoneMetric.focusHours, 10),
  streak30(TodoMilestoneMetric.streak, 30),
  checkins365(TodoMilestoneMetric.checkins, 365),
  focus100(TodoMilestoneMetric.focusHours, 100),
  streak100(TodoMilestoneMetric.streak, 100),
  todos1000(TodoMilestoneMetric.todos, 1000);

  const TodoMilestoneId(this.metric, this.target);

  final TodoMilestoneMetric metric;
  final int target;
}

/// 一个里程碑现在的样子。
@immutable
class TodoMilestone {
  const TodoMilestone({
    required this.id,
    required this.current,
    this.unlockedOn,
    this.habitTitle,
  });

  final TodoMilestoneId id;

  /// 走到了多少：连续为进行中打卡里最长的当前连续，专注为整小时数。
  final int current;

  /// 解锁的那天（本地零点）；还没解锁为 null。
  final DateTime? unlockedOn;

  /// 第一次达成与连续：是哪个打卡（解锁的，或还没解锁时连续最长的）。
  final String? habitTitle;

  int get target => id.target;
  bool get unlocked => unlockedOn != null;
  double get fraction =>
      unlocked ? 1 : (current / target).clamp(0.0, 1.0).toDouble();

  @override
  bool operator ==(Object other) =>
      other is TodoMilestone &&
      other.id == id &&
      other.current == current &&
      other.unlockedOn == unlockedOn &&
      other.habitTitle == habitTitle;

  @override
  int get hashCode => Object.hash(id, current, unlockedOn, habitTitle);
}

/// 全部里程碑在 [today] 的样子（纯函数）。
///
/// 解锁日按记录现算、不另存：第一次达成为最早的达成时刻；连续为任一按天
/// 连续的打卡第一次数到目标的那天（按周数连续的打卡不算）；完成待办、打卡
/// 次数为第 N 件 / 笔所在的那天；专注为累计秒数越过目标那段的结束日。记录
/// 被删掉后可能重新变回没解锁。专注计时关着时不列专注的里程碑。
@immutable
class TodoMilestoneBoard {
  const TodoMilestoneBoard._(this.today, this.milestones);

  factory TodoMilestoneBoard.build(
    TodoAchievements data, {
    required bool focusEnabled,
  }) {
    return TodoMilestoneBoard._(data.today, <TodoMilestone>[
      for (final id in TodoMilestoneId.values)
        if (focusEnabled || id.metric != TodoMilestoneMetric.focusHours)
          _build(id, data),
    ]);
  }

  final DateTime today;
  final List<TodoMilestone> milestones;

  int get unlockedCount => milestones.where((m) => m.unlocked).length;

  TodoMilestone? operator [](TodoMilestoneId id) {
    for (final milestone in milestones) {
      if (milestone.id == id) return milestone;
    }
    return null;
  }

  /// 解锁了 [id] 之后的下一个：同类里还没解锁的第一个；同类都解锁了时取
  /// 进度最高的那个没解锁的；全都解锁了为 null。
  TodoMilestone? nextAfter(TodoMilestoneId id) {
    final locked = milestones.where((m) => !m.unlocked).toList();
    for (final milestone in locked) {
      if (milestone.id.metric == id.metric) return milestone;
    }
    if (locked.isEmpty) return null;
    return locked.reduce((a, b) => b.fraction > a.fraction ? b : a);
  }

  /// 页面上的顺序：解锁的按解锁日从早到晚，然后是进度高的在前。
  List<TodoMilestone> get ordered {
    final unlocked = milestones.where((m) => m.unlocked).toList()
      ..sort((a, b) => a.unlockedOn!.compareTo(b.unlockedOn!));
    final locked = milestones.where((m) => !m.unlocked).toList()
      ..sort((a, b) => b.fraction.compareTo(a.fraction));
    return <TodoMilestone>[...unlocked, ...locked];
  }

  static TodoMilestone _build(TodoMilestoneId id, TodoAchievements data) {
    final target = id.target;
    DateTime? nth(List<int> days) =>
        days.length >= target ? TodoAchievements.dayOf(days[target - 1]) : null;
    switch (id.metric) {
      case TodoMilestoneMetric.goal:
        final first = data.moments.isEmpty ? null : data.moments.first;
        return TodoMilestone(
          id: id,
          current: data.moments.length.clamp(0, target),
          unlockedOn: first?.day,
          habitTitle: first?.title,
        );
      case TodoMilestoneMetric.streak:
        DateTime? reached;
        String? reachedBy;
        var current = 0;
        String? currentBy;
        for (final entry in data.habits) {
          final progress = entry.progress;
          if (progress.streakUnit != TodoHabitStreakUnit.day) continue;
          final day = progress.dayStreakReachedOn(target);
          if (day != null && (reached == null || day.isBefore(reached))) {
            reached = day;
            reachedBy = entry.row.title;
          }
          if (!entry.ended && progress.currentStreak > current) {
            current = progress.currentStreak;
            currentBy = entry.row.title;
          }
        }
        return TodoMilestone(
          id: id,
          current: current,
          unlockedOn: reached,
          habitTitle: reachedBy ?? currentBy,
        );
      case TodoMilestoneMetric.todos:
        return TodoMilestone(
          id: id,
          current: data.totalTodos,
          unlockedOn: nth(data.completionDays),
        );
      case TodoMilestoneMetric.checkins:
        return TodoMilestone(
          id: id,
          current: data.totalCheckins,
          unlockedOn: nth(data.checkinDays),
        );
      case TodoMilestoneMetric.focusHours:
        final goal = target * Duration.secondsPerHour;
        var sum = 0;
        DateTime? reached;
        for (final span in data.focusByEnd) {
          sum += span.seconds;
          if (sum >= goal) {
            reached = TodoAchievements.dayOf(span.day);
            break;
          }
        }
        return TodoMilestone(
          id: id,
          current: data.totalFocusSeconds ~/ Duration.secondsPerHour,
          unlockedOn: reached,
        );
    }
  }

  @override
  bool operator ==(Object other) =>
      other is TodoMilestoneBoard &&
      other.today == today &&
      listEquals(other.milestones, milestones);

  @override
  int get hashCode => Object.hash(today, Object.hashAll(milestones));
}
