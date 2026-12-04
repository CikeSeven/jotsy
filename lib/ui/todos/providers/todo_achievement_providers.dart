import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../../../core/services/app_service.dart';
import '../../settings/providers/app_features_provider.dart';
import '../viewmodels/todo_achievements.dart';
import '../viewmodels/todo_milestones.dart';
import 'todo_habit_providers.dart';
import 'todo_providers.dart';

/// 成就的数据。与待办的 provider 一样基于 drift `.watch()`：本机记录、局域网
/// 同步写入与导入备份后都会自动刷新。都是 autoDispose：只在成就页、探索页
/// 成就卡或里程碑庆祝（开着弹窗时）用到时才订阅全部记录。

/// 全部已完成待办的完成时刻。
final todoCompletionTimesProvider = StreamProvider.autoDispose<List<DateTime>>(
  (Ref ref) => ref.watch(appDatabaseProvider).watchTodoCompletionTimes(),
);

/// 全部专注记录。
final todoFocusAllProvider = StreamProvider.autoDispose<List<TodoFocusRow>>(
  (Ref ref) => ref.watch(appDatabaseProvider).watchAllTodoFocus(),
);

/// 成就页的数字；还在加载时为 null。专注计时关着时不算专注（与“关闭只
/// 隐藏累计时长”一致：有动静的日子也不数专注）。
final todoAchievementsProvider = Provider.autoDispose<TodoAchievements?>((
  Ref ref,
) {
  final focusOn = ref.watch(
    appFeaturesProvider.select((features) => features.todoFocusEnabled),
  );
  final board = ref.watch(todoHabitBoardProvider);
  final completions = ref.watch(todoCompletionTimesProvider).value;
  final focus = focusOn
      ? ref.watch(todoFocusAllProvider).value
      : const <TodoFocusRow>[];
  if (board == null || completions == null || focus == null) return null;
  // 没有打卡时看板不订阅记录表，这里也不订阅。
  final checkins = board.isEmpty
      ? const <TodoCheckinRow>[]
      : ref.watch(todoHabitCheckinsProvider).value ?? const <TodoCheckinRow>[];
  return TodoAchievements.build(
    board: board,
    checkins: checkins,
    moments: ref.watch(todoHabitCalendarIndexProvider).allMoments,
    completions: completions,
    focus: focus,
    today: ref.watch(todoTodayProvider),
  );
});

/// 全部里程碑；还在加载时为 null。
final todoMilestoneBoardProvider = Provider.autoDispose<TodoMilestoneBoard?>((
  Ref ref,
) {
  final data = ref.watch(todoAchievementsProvider);
  if (data == null) return null;
  return TodoMilestoneBoard.build(
    data,
    focusEnabled: ref.watch(
      appFeaturesProvider.select((features) => features.todoFocusEnabled),
    ),
  );
});

/// 刚解锁、该庆祝的里程碑；没有时为 null。首页的庆祝宿主看着它，首页是
/// 当前页时弹窗并 [TodoMilestoneCelebration.take]。
final todoMilestoneCelebrationProvider =
    NotifierProvider.autoDispose<TodoMilestoneCelebration, TodoMilestone?>(
      TodoMilestoneCelebration.new,
    );

/// 只庆祝“这次打开应用以后、因为记录变了而刚解锁”的里程碑。
///
/// 状态切换：第一次读到里程碑（打开应用、刚打开开关、待办刚开启）与换了
/// 一天时只记下已解锁的、不弹——所以同步或恢复带来的旧成就、“至多”打卡
/// 过了零点自然连上的天数都不会弹。之后新解锁的里程碑中，解锁日是今天、
/// 没庆祝过（设置里 `celebrated`）的才弹，同时解锁几个时弹最难的那个，其余
/// 一并记作庆祝过。删掉记录变回没解锁、再解锁时不重弹（[_known] 只增不减，
/// 设置里也记着）。
///
/// 待办关闭或弹窗开关关掉时不订阅任何数据。
class TodoMilestoneCelebration extends Notifier<TodoMilestone?> {
  Set<TodoMilestoneId>? _known;
  DateTime? _knownDay;
  Set<TodoMilestoneId> _pending = <TodoMilestoneId>{};

  @override
  TodoMilestone? build() {
    _known = null;
    _knownDay = null;
    _pending = <TodoMilestoneId>{};
    final todosOn = ref.watch(
      appFeaturesProvider.select((features) => features.todos),
    );
    final popup = ref.watch(
      todoSettingsProvider.select((settings) => settings.milestones.popup),
    );
    if (!todosOn || !popup) return null;
    ref.listen<TodoMilestoneBoard?>(
      todoMilestoneBoardProvider,
      (_, TodoMilestoneBoard? next) => _update(next),
      fireImmediately: true,
    );
    return null;
  }

  void _update(TodoMilestoneBoard? board) {
    if (board == null) return;
    final unlocked = <TodoMilestoneId>{
      for (final milestone in board.milestones)
        if (milestone.unlocked) milestone.id,
    };
    final known = _known;
    if (known == null || _knownDay != board.today) {
      _known = <TodoMilestoneId>{...?known, ...unlocked};
      _knownDay = board.today;
      return;
    }
    final fresh = unlocked.difference(known);
    known.addAll(unlocked);
    if (fresh.isEmpty) return;
    final celebrated = ref.read(todoSettingsProvider).milestones.celebrated;
    final eligible = <TodoMilestone>[
      for (final id in fresh)
        if (board[id] case final TodoMilestone milestone
            when milestone.unlockedOn == board.today &&
                !celebrated.contains(id.name))
          milestone,
    ];
    if (eligible.isEmpty) return;
    eligible.sort((a, b) => a.id.index.compareTo(b.id.index));
    _pending = <TodoMilestoneId>{..._pending, for (final m in eligible) m.id};
    state = eligible.last;
  }

  /// 取走要庆祝的里程碑（弹窗时调用）：清空状态，把它与同时解锁的一并记作
  /// 庆祝过（写进设置）。没有时为 null。
  TodoMilestone? take() {
    final milestone = state;
    if (milestone == null) return null;
    state = null;
    final ids = _pending;
    _pending = <TodoMilestoneId>{};
    unawaited(_remember(ids));
    return milestone;
  }

  Future<void> _remember(Set<TodoMilestoneId> ids) async {
    final service = ref.read(settingsServiceProvider).asData?.value;
    if (service == null || ids.isEmpty) return;
    final latest = ref.read(todoSettingsProvider);
    await saveTodoSettings(
      service,
      latest.copyWith(
        milestones: latest.milestones.copyWith(
          celebrated: <String>{
            ...latest.milestones.celebrated,
            for (final id in ids) id.name,
          },
        ),
      ),
    );
  }
}
