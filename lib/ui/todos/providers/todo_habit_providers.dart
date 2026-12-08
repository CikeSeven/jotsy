import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../../../core/services/app_service.dart';
import '../../settings/providers/day_start_settings_provider.dart';
import '../viewmodels/todo_habit_board.dart';
import '../viewmodels/todo_habit_calendar.dart';
import 'todo_providers.dart';

/// 打卡的数据。与待办的 provider 一样基于 drift `.watch()`：本机记录、局域网
/// 同步写入与导入备份后都会自动刷新，不必登记到 `syncedDataRefreshProvider`。

/// 全部打卡行（含已结束的），按拖动顺序。
final todoHabitRowsProvider = StreamProvider<List<TodoRow>>((Ref ref) {
  return ref.watch(appDatabaseProvider).watchTodoHabits();
});

/// 全部打卡记录（进度、连续与成就按全部记录现算）。
final todoHabitCheckinsProvider = StreamProvider<List<TodoCheckinRow>>((
  Ref ref,
) {
  return ref.watch(appDatabaseProvider).watchAllTodoCheckins();
});

/// 全部打卡在今天的样子；还在加载时为 null。“今天”只经 [todoTodayProvider]，
/// 跨零点自动换天。
final todoHabitBoardProvider = Provider<TodoHabitBoard?>((Ref ref) {
  final habits = ref.watch(todoHabitRowsProvider).value;
  if (habits == null) return null;
  // 没有打卡时不订阅记录表：大多数人用不到打卡，不必为它多开一条查询。
  if (habits.isEmpty) return TodoHabitBoard.empty;
  final checkins = ref.watch(todoHabitCheckinsProvider).value;
  if (checkins == null) return null;
  return TodoHabitBoard.build(
    habits: habits,
    checkins: checkins,
    today: ref.watch(todoTodayProvider),
    boundary: ref.watch(todoDayBoundaryProvider),
  );
});

/// 日历用的打卡索引：每天哪些打卡达到了目标（日期格角标与选中日时间线）。
/// 还在加载或没有打卡时为空索引；只在日历显示待办时订阅。
final todoHabitCalendarIndexProvider = Provider<TodoHabitCalendarIndex>((
  Ref ref,
) {
  final habits = ref.watch(todoHabitRowsProvider).value;
  if (habits == null || habits.isEmpty) return TodoHabitCalendarIndex.empty;
  final checkins = ref.watch(todoHabitCheckinsProvider).value;
  if (checkins == null) return TodoHabitCalendarIndex.empty;
  return TodoHabitCalendarIndex.build(
    habits: habits,
    checkins: checkins,
    boundary: ref.watch(todoDayBoundaryProvider),
  );
});

/// 今天还没打完的打卡个数（视图面板、左栏与打卡视图概览卡上的数字）；
/// 还在加载时为 null。单独一个 provider：数字不变时待办页不必跟着每次记录
/// 重建。
final todoHabitRemainingTodayProvider = Provider<int?>((Ref ref) {
  final count = ref.watch(todoHabitBoardProvider)?.todayCount;
  return count == null ? null : count.total - count.done;
});

/// 可以拿来专注的打卡：进行中的“计时”打卡，按拖动顺序（专注页“关联待办”
/// 里列在待办前面；专注结束时把分钟数记成一笔）。还在加载时为空。
final todoFocusHabitsProvider = Provider<List<TodoHabitEntry>>((Ref ref) {
  final board = ref.watch(todoHabitBoardProvider);
  if (board == null) return const <TodoHabitEntry>[];
  return <TodoHabitEntry>[
    for (final entry in board.active)
      if (entry.habit.kind == TodoHabitKind.duration) entry,
  ];
});

/// 一个打卡的全部记录，按天分好（详情里切到补记的那天时列出那天的记录）。
final todoHabitLogsByDayProvider =
    Provider.family<Map<String, List<TodoCheckinRow>>, String>((
      Ref ref,
      String todoId,
    ) {
      final rows =
          ref.watch(todoHabitCheckinsProvider).value ??
          const <TodoCheckinRow>[];
      final byDay = <String, List<TodoCheckinRow>>{};
      for (final row in rows) {
        if (row.todoId != todoId) continue;
        (byDay[row.day] ??= <TodoCheckinRow>[]).add(row);
      }
      return byDay;
    });
