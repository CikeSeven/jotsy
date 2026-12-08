import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/database/app_database.dart';
import '../../../core/services/app_service.dart';
import '../../../core/services/todo_reminders/todo_notification_gateway.dart';
import '../../../l10n/app_localizations.dart';
import '../../settings/providers/app_features_provider.dart';
import '../../settings/providers/day_start_settings_provider.dart';
import '../models/todo_focus_run.dart';
import '../models/todo_focus_settings.dart';
import '../providers/todo_providers.dart';
import '../providers/todo_reminder_providers.dart';
import '../viewmodels/todo_focus_today.dart';

/// 专注计时此刻的状态：正在走的一段（[run]），或刚走完、等用户决定下一步
/// 的一段（[ended]）；两者都没有即没在计时。
@immutable
class TodoFocusState {
  const TodoFocusState({this.run, this.ended, this.completedInCycle = 0});

  final TodoFocusRun? run;
  final TodoFocusEnded? ended;

  /// 当前番茄周期里已经完成并记录的专注轮数（0..longBreakEvery）。
  final int completedInCycle;

  bool get idle => run == null && ended == null;

  /// 下一次开始专注时处于本组的第几轮（1-based）。
  int nextRound(TodoFocusSettings settings) {
    final every = settings.longBreakEvery;
    if (ended != null) return ended!.nextRound(settings);
    if (run != null) return run!.round.clamp(1, every);
    final done = completedInCycle.clamp(0, every);
    return done >= every ? 1 : done + 1;
  }
}

/// 专注计时（整个应用只有一段）：开始、暂停 / 继续、加时、跳过休息、提前结束、休息。
///
/// - 计时按墙钟推算（[TodoFocusRun]）：退后台、被杀进程、重启后读回本机保存
///   的状态接着走；走完的那一刻按计划时刻记，不按用户回来的时刻；
/// - 状态只存本机（SharedPreferences 键 [storageKey]，不随备份、不同步），
///   专注走完或提前结束（满 60 秒）时才写一行专注记录；专注的是“计时”
///   打卡时同时给它记一笔（分钟数）；
/// - 通知只经 [TodoNotificationGateway]：开始、继续、加时、换待办时排倒计时与结束
///   提醒，暂停与提前结束时撤下；走完时不撤（结束提醒正好弹出、倒计时自己
///   收起）；
/// - 应用里每秒看一次是否走完（页面关着也看），回到前台最迟一秒内接上；
/// - 功能关掉（待办或专注计时）时停下，不记录正在走的这一段。
class TodoFocusController extends Notifier<TodoFocusState> {
  /// 本机保存进行中计时的键。
  static const String storageKey = 'app.todos.focus_run';

  Timer? _ticker;
  bool _restored = false;

  @override
  TodoFocusState build() {
    ref.onDispose(() => _ticker?.cancel());
    ref.listen<bool>(
      appFeaturesProvider.select((features) => features.todoFocusEnabled),
      (bool? before, bool on) {
        if (before == true && !on) unawaited(_clear());
      },
    );
    unawaited(_restore());
    return const TodoFocusState();
  }

  DateTime get _now => ref.read(todoNowProvider)();

  TodoFocusSettings get _settings => ref.read(todoSettingsProvider).focus;

  /// 开始专注（按周期进度延续轮次）。已经在计时时先停下上一段（满 60 秒的照样记下）。
  Future<void> start({required String? todoId, required String title}) async {
    final every = _settings.longBreakEvery;
    final ended = state.ended;
    final int round;
    final int doneInCycle;
    if (ended != null) {
      round = ended.nextRound(_settings);
      doneInCycle = round - 1;
    } else {
      final prevDone = state.completedInCycle.clamp(0, every);
      doneInCycle = prevDone >= every ? 0 : prevDone;
      round = doneInCycle + 1;
    }
    if (state.run != null) await stop();
    await _begin(
      TodoFocusRun.start(
        phase: TodoFocusPhase.focus,
        todoId: todoId,
        title: title,
        round: round,
        settings: _settings,
        now: _now,
      ),
      completedInCycle: doneInCycle,
    );
  }

  /// 专注走完后开始休息（短休或长休按轮数）。
  Future<void> startBreak() async {
    final ended = state.ended;
    if (ended == null || ended.phase != TodoFocusPhase.focus) return;
    final done = ended.round.clamp(1, _settings.longBreakEvery);
    await _begin(
      TodoFocusRun.start(
        phase: ended.nextBreak(_settings),
        todoId: ended.todoId,
        title: ended.title,
        round: ended.round,
        settings: _settings,
        now: _now,
      ),
      completedInCycle: done,
    );
  }

  /// 走完后接着专注下一轮（跳过休息，或休息完了）。
  Future<void> startNext() async {
    final ended = state.ended;
    if (ended == null) return;
    final nextRound = ended.nextRound(_settings);
    await _begin(
      TodoFocusRun.start(
        phase: TodoFocusPhase.focus,
        todoId: ended.todoId,
        title: ended.title,
        round: nextRound,
        settings: _settings,
        now: _now,
      ),
      completedInCycle: nextRound - 1,
    );
  }

  /// 休息途中跳过休息，直接进入下一轮专注。
  Future<void> skipBreak() async {
    final run = state.run;
    if (run == null || !run.phase.isBreak) return;
    final nextRound = run.phase == TodoFocusPhase.longBreak
        ? 1
        : run.round % _settings.longBreakEvery + 1;
    await _begin(
      TodoFocusRun.start(
        phase: TodoFocusPhase.focus,
        todoId: run.todoId,
        title: run.title,
        round: nextRound,
        settings: _settings,
        now: _now,
      ),
      completedInCycle: nextRound - 1,
    );
  }

  /// 运行中切换或补选关联待办，不中断计时。
  Future<void> setRunTodo({
    required String? todoId,
    required String title,
  }) async {
    final run = state.run;
    if (run == null) return;
    final next = run.withTodo(todoId: todoId, title: title);
    state = TodoFocusState(run: next, completedInCycle: state.completedInCycle);
    await _save();
    if (!next.paused) {
      await _notify(next);
    }
  }

  Future<void> pause() async {
    final run = state.run;
    if (run == null || run.paused) return;
    _ticker?.cancel();
    state = TodoFocusState(
      run: run.pause(_now),
      completedInCycle: state.completedInCycle,
    );
    await _cancelNotice();
    await _save();
  }

  Future<void> resume() async {
    final run = state.run;
    if (run == null || !run.paused) return;
    await _begin(run.resume(_now), completedInCycle: state.completedInCycle);
  }

  /// 加 5 分钟（暂停中也可以加）。已到上限时返回 false。
  Future<bool> extend() async {
    final run = state.run;
    if (run == null) return false;
    final next = run.extend();
    if (next.plannedSeconds == run.plannedSeconds) return false;
    if (next.paused) {
      state = TodoFocusState(
        run: next,
        completedInCycle: state.completedInCycle,
      );
      await _save();
      return true;
    }
    await _begin(next, completedInCycle: state.completedInCycle);
    return true;
  }

  /// 提前结束：专注满 60 秒的记下（按实际专注的秒数）；休息直接结束。
  Future<void> stop() async {
    final run = state.run;
    if (run == null) return;
    _ticker?.cancel();
    final now = _now;
    final nextDone = run.phase == TodoFocusPhase.longBreak
        ? 0
        : state.completedInCycle.clamp(0, _settings.longBreakEvery);
    state = TodoFocusState(completedInCycle: nextDone);
    await _cancelNotice();
    await _save();
    if (run.phase == TodoFocusPhase.focus) {
      await _record(
        TodoFocusInput(
          todoId: run.todoId,
          startedAt: run.startedAt,
          endedAt: run.pausedAt ?? now,
          plannedSeconds: run.plannedSeconds,
          focusedSeconds: run.elapsed(now),
          outcome: TodoFocusOutcome.stopped,
        ),
      );
    }
  }

  /// 收起“走完了”的提示，回到没在计时。
  Future<void> dismiss() async {
    final ended = state.ended;
    if (ended == null) return;
    final every = _settings.longBreakEvery;
    final nextDone =
        ended.phase == TodoFocusPhase.longBreak ||
            state.completedInCycle >= every
        ? 0
        : state.completedInCycle;
    state = TodoFocusState(completedInCycle: nextDone);
    await _save();
  }

  /// 看一下是否走完（每秒、回到前台与读回时）。
  Future<void> check() async {
    final run = state.run;
    if (run == null || !run.finished(_now)) return;
    _ticker?.cancel();
    final every = _settings.longBreakEvery;
    final focused = run.phase == TodoFocusPhase.focus ? run.plannedSeconds : 0;
    final nextDone = run.phase == TodoFocusPhase.focus
        ? run.round.clamp(1, every)
        : state.completedInCycle.clamp(0, every);
    state = TodoFocusState(
      ended: TodoFocusEnded(
        phase: run.phase,
        todoId: run.todoId,
        title: run.title,
        round: run.round,
        focusedSeconds: focused,
      ),
      completedInCycle: nextDone,
    );
    await _save();
    if (run.phase == TodoFocusPhase.focus) {
      await _record(
        TodoFocusInput(
          todoId: run.todoId,
          startedAt: run.startedAt,
          endedAt: run.endsAt,
          plannedSeconds: run.plannedSeconds,
          focusedSeconds: run.plannedSeconds,
          outcome: TodoFocusOutcome.completed,
        ),
      );
    }
  }

  /// 记下一段专注；专注的是“计时”打卡时，在同一事务里把专注的分钟数记成
  /// 这个打卡的一笔（不到 60 秒、没记下专注的不记），避免只写入专注记录而
  /// 丢失对应打卡分钟数。
  Future<void> _record(TodoFocusInput input) async {
    final database = ref.read(appDatabaseProvider);
    final boundary = ref.read(todoDayBoundaryProvider);
    await database.transaction(() async {
      final sessionId = await database.addTodoFocusSession(input);
      final todoId = input.todoId;
      if (sessionId == null || todoId == null) return;
      await database.addTodoFocusCheckin(
        todoId: todoId,
        sessionId: sessionId,
        focusedSeconds: input.focusedSeconds,
        endedAt: input.endedAt,
        day: boundary.dayOf(input.endedAt),
      );
    });
  }

  Future<void> _begin(TodoFocusRun run, {required int completedInCycle}) async {
    if (!ref.read(appFeaturesProvider).todoFocusEnabled) return;
    state = TodoFocusState(run: run, completedInCycle: completedInCycle);
    _tick();
    await _save();
    await _notify(run);
  }

  void _tick() {
    _ticker?.cancel();
    final run = state.run;
    if (run == null || run.paused) return;
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      unawaited(check());
    });
  }

  TodoNotificationGateway? get _gateway =>
      ref.read(todoNotificationGatewayProvider);

  /// 撤下倒计时与结束提醒；失败（插件出错）不影响计时。
  Future<void> _cancelNotice() async {
    try {
      await _gateway?.cancelFocus();
    } catch (error) {
      debugPrint('todo focus: cancelling the notice failed: $error');
    }
  }

  Future<void> _notify(TodoFocusRun run) async {
    final l10n = lookupAppLocalizations(_locale);
    final title = run.title.trim();
    final minutes = (run.plannedSeconds / 60).round();
    try {
      final gateway = _gateway;
      if (gateway == null) return;
      await gateway.showFocus(
        TodoFocusNotice(
          title: run.phase.isBreak
              ? l10n.todoFocusBreakRunningTitle
              : title.isEmpty
              ? l10n.todoFocusRunningUntitled
              : l10n.todoFocusRunningTitle(title),
          endsAt: run.endsAt,
          endTitle: run.phase.isBreak
              ? l10n.todoFocusBreakEndTitle
              : l10n.todoFocusEndTitle,
          endBody: run.phase.isBreak
              ? l10n.todoFocusBreakEndBody
              : l10n.todoFocusEndBody(minutes),
          channelName: l10n.todoFocusChannelName,
          channelDescription: l10n.todoFocusChannelDescription,
        ),
      );
    } catch (error) {
      // 通知只是锦上添花：排不上（没有权限、插件出错）时计时照常。
      debugPrint('todo focus: notice failed: $error');
    }
  }

  Locale get _locale =>
      ref.read(settingsServiceProvider).asData?.value.localeNotifier.value ??
      const Locale('en');

  Future<void> _save() async {
    final prefs = await SharedPreferences.getInstance();
    final run = state.run;
    final ended = state.ended;
    if (run == null && ended == null) {
      await prefs.remove(storageKey);
      return;
    }
    await prefs.setString(
      storageKey,
      jsonEncode(<String, Object?>{
        if (run != null) 'run': run.toJson(),
        if (ended != null) 'ended': ended.toJson(),
        'doneInCycle': state.completedInCycle,
      }),
    );
  }

  /// 读回本机保存的计时（只一次）：走完的按计划时刻记下，没走完的接着走。
  Future<void> _restore() async {
    if (_restored) return;
    _restored = true;
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(storageKey);
    if (raw == null || !state.idle) return;
    Object? node;
    try {
      node = jsonDecode(raw);
    } on FormatException {
      node = null;
    }
    final run = node is Map ? TodoFocusRun.fromJson(node['run']) : null;
    final ended = node is Map ? TodoFocusEnded.fromJson(node['ended']) : null;
    if (run == null && ended == null) {
      await prefs.remove(storageKey);
      return;
    }
    final rawDone = node is Map ? node['doneInCycle'] : null;
    final inferredDone = run != null
        ? (run.phase.isBreak ? run.round : run.round - 1)
        : (ended?.round ?? 0);
    final doneInCycle = rawDone is int && rawDone >= 0 ? rawDone : inferredDone;
    state = TodoFocusState(
      run: run,
      ended: run == null ? ended : null,
      completedInCycle: doneInCycle,
    );
    if (run != null) {
      await check();
      if (state.run != null) _tick();
    }
  }

  /// 功能关掉：停下、撤掉通知，不记正在走的这一段。
  Future<void> _clear() async {
    _ticker?.cancel();
    state = const TodoFocusState();
    await _cancelNotice();
    await _save();
  }
}

/// 专注计时（整个应用只有一段）。
final todoFocusProvider = NotifierProvider<TodoFocusController, TodoFocusState>(
  TodoFocusController.new,
);

/// 从 [since] 起开始的专注记录列表（专注页今日时间线与段数统计用）。
final todoFocusRowsSinceProvider = StreamProvider.autoDispose
    .family<List<TodoFocusRow>, DateTime>(
      (Ref ref, DateTime since) =>
          ref.watch(appDatabaseProvider).watchTodoFocusSince(since),
    );

/// 全部专注记录（仅在连续专注天数触及 [TodoFocusToday.lookbackDays] 边界时订阅）。
final _todoFocusAllRowsProvider =
    StreamProvider.autoDispose<List<TodoFocusRow>>(
      (Ref ref) => ref.watch(appDatabaseProvider).watchAllTodoFocus(),
    );

/// 今天视图专注卡上的数字：今天专注了多久、几段与连续专注的天数；还在
/// 加载时为 [TodoFocusToday.empty]。跨零点随 [todoTodayProvider] 换天。
/// 常规只查最近 [TodoFocusToday.lookbackDays] 天；若连续天数一路连到查询
/// 边界，再继续读取全部专注记录算出实际连续天数，与成就页保持一致。
final todoFocusTodayProvider = Provider.autoDispose<TodoFocusToday>((Ref ref) {
  final today = ref.watch(todoTodayProvider);
  final boundary = ref.watch(todoDayBoundaryProvider);
  final rows = ref
      .watch(
        todoFocusRowsSinceProvider(
          TodoFocusToday.since(today, boundary: boundary),
        ),
      )
      .value;
  if (rows == null) return TodoFocusToday.empty;
  final summary = TodoFocusToday.build(rows, today, boundary: boundary);
  if (!summary.hitLookback) return summary;
  final all = ref.watch(_todoFocusAllRowsProvider).value;
  return all == null
      ? summary
      : TodoFocusToday.build(all, today, boundary: boundary);
});

/// 从 [since]（本周一零点）起一共专注了多少秒（回顾卡的“本周专注”）。
final todoFocusSinceProvider = StreamProvider.autoDispose.family<int, DateTime>(
  (Ref ref, DateTime since) => ref
      .watch(appDatabaseProvider)
      .watchTodoFocusSince(since)
      .map(
        (List<TodoFocusRow> rows) => rows.fold<int>(
          0,
          (int sum, TodoFocusRow row) => sum + row.focusedSeconds,
        ),
      ),
);

/// 一条待办累计专注了多少秒（详情里的“累计专注”）。
final todoFocusSecondsProvider = StreamProvider.autoDispose.family<int, String>(
  (Ref ref, String todoId) =>
      ref.watch(appDatabaseProvider).watchTodoFocusSeconds(todoId),
);
