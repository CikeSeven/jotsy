import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../../../core/services/app_service.dart';
import '../../settings/providers/app_features_provider.dart';
import '../../settings/providers/day_start_settings_provider.dart';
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
    boundary: ref.watch(todoDayBoundaryProvider),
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
    final known = _known;
    if (board == null) {
      if (known == null) return;
      if (_pending.isNotEmpty) {
        known.removeAll(_pending);
        _pending = <TodoMilestoneId>{};
      }
      if (state != null) state = null;
      return;
    }
    final unlocked = <TodoMilestoneId>{
      for (final milestone in board.milestones)
        if (milestone.unlocked) milestone.id,
    };
    if (known == null) {
      _known = unlocked;
      _knownDay = board.today;
      return;
    }
    if (_knownDay != board.today) {
      _known = <TodoMilestoneId>{...known.difference(_pending), ...unlocked};
      _knownDay = board.today;
      _pending = <TodoMilestoneId>{};
      if (state != null) state = null;
      return;
    }
    // 尚未弹窗的待弹项若已被撤销（不再解锁），同时从待弹与已认知里移走，
    // 这样回到首页不会误庆祝，以后真正达成时仍会正常弹出。
    final revoked = _pending.difference(unlocked);
    if (revoked.isNotEmpty) {
      known.removeAll(revoked);
      _pending.removeAll(revoked);
    }
    final fresh = unlocked.difference(known);
    known.addAll(unlocked);
    final celebrated = ref.read(todoSettingsProvider).milestones.celebrated;
    for (final id in fresh) {
      final milestone = board[id];
      if (milestone != null &&
          milestone.unlockedOn == board.today &&
          !celebrated.contains(id.name)) {
        _pending.add(id);
      }
    }
    final valid = _validPending(board, celebrated);
    _pending = <TodoMilestoneId>{for (final m in valid) m.id};
    if (valid.isEmpty) {
      if (state != null) state = null;
      return;
    }
    valid.sort((a, b) => a.id.index.compareTo(b.id.index));
    state = valid.last;
  }

  List<TodoMilestone> _validPending(
    TodoMilestoneBoard? board,
    Set<String> celebrated,
  ) {
    if (board == null || _pending.isEmpty) return const <TodoMilestone>[];
    return <TodoMilestone>[
      for (final id in _pending)
        if (board[id] case final TodoMilestone milestone
            when milestone.unlockedOn == board.today &&
                !celebrated.contains(id.name))
          milestone,
    ];
  }

  /// 取走要庆祝的里程碑（弹窗时调用）：按最新看板与已庆祝记录复核后再清空
  /// 状态，并把它与同时解锁且仍有效的项一并记作庆祝过（写进设置）。没有时
  /// 为 null。
  TodoMilestone? take() {
    if (state == null && _pending.isEmpty) return null;
    final board = ref.read(todoMilestoneBoardProvider);
    final celebrated = ref.read(todoSettingsProvider).milestones.celebrated;
    final valid = _validPending(board, celebrated);
    final validIds = <TodoMilestoneId>{for (final m in valid) m.id};
    final stale = _pending.difference(validIds);
    if (stale.isNotEmpty) {
      final unlocked = board == null
          ? const <TodoMilestoneId>{}
          : <TodoMilestoneId>{
              for (final m in board.milestones)
                if (m.unlocked) m.id,
            };
      _known?.removeAll(stale.difference(unlocked));
    }
    state = null;
    _pending = <TodoMilestoneId>{};
    if (valid.isEmpty) return null;
    valid.sort((a, b) => a.id.index.compareTo(b.id.index));
    unawaited(_remember(validIds));
    return valid.last;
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
