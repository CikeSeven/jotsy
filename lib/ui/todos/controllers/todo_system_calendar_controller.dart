import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../../core/database/app_database.dart';
import '../../../core/services/day_start_settings.dart';
import '../../../core/services/todo_reminders/todo_system_calendar_format.dart';
import '../../../core/services/todo_reminders/todo_system_calendar_gateway.dart';
import '../../../core/services/todo_reminders/todo_system_calendar_planner.dart';
import '../../../core/services/todo_reminders/todo_system_calendar_settings.dart';
import 'todo_reminder_scheduler.dart';

// 定期补齐新滑入同步窗口的待办日程（与通知调度器保持同一节拍）。
const _reconcileInterval = Duration(minutes: 15);
const _retryIntervals = <Duration>[
  Duration(seconds: 2),
  Duration(seconds: 10),
  Duration(minutes: 1),
];

/// 系统本地日历同步的实时状态快照（供设置页与可靠性面板展示）。
@immutable
class TodoSystemCalendarSyncState {
  const TodoSystemCalendarSyncState({
    this.permission = SystemCalendarPermissionStatus.denied,
    this.syncing = false,
    this.lastResult,
    this.lastSyncedAt,
    this.errorCode,
  });

  static const TodoSystemCalendarSyncState initial =
      TodoSystemCalendarSyncState();

  final SystemCalendarPermissionStatus permission;
  final bool syncing;
  final CalendarSyncResult? lastResult;
  final DateTime? lastSyncedAt;

  /// 最近一次失败原因码（`no_writable_calendar` / `permission_denied` / `sync_failed`）。
  final String? errorCode;

  TodoSystemCalendarSyncState copyWith({
    SystemCalendarPermissionStatus? permission,
    bool? syncing,
    CalendarSyncResult? lastResult,
    bool clearResult = false,
    DateTime? lastSyncedAt,
    String? errorCode,
    bool clearError = false,
  }) {
    return TodoSystemCalendarSyncState(
      permission: permission ?? this.permission,
      syncing: syncing ?? this.syncing,
      lastResult: clearResult ? null : (lastResult ?? this.lastResult),
      lastSyncedAt: clearResult ? null : (lastSyncedAt ?? this.lastSyncedAt),
      errorCode: clearError ? null : (errorCode ?? this.errorCode),
    );
  }
}

/// 待办提醒 → 系统本地日历的串行对账控制器。
///
/// 输入：待办功能开关、本机日历联动设置、未完成待办与打卡数据、界面语言、
/// 跨日分界与主题色。输出：对系统日历的差量增删改与 [onStateChanged] 状态回调。
/// 副作用：只在用户主动开启并已授予日历权限时写入系统日历；从不在后台或启动时
/// 主动弹权限框。
class TodoSystemCalendarController {
  TodoSystemCalendarController({
    required this.gateway,
    this.onStateChanged,
    this.now = DateTime.now,
    int initialCalendarColor = 0xFF1E6586,
  }) : _appCalendarColor = initialCalendarColor;

  final TodoSystemCalendarGateway gateway;
  final void Function(TodoSystemCalendarSyncState state)? onStateChanged;

  /// 只供测试注入的时钟。
  final DateTime Function() now;

  bool? _featureEnabled;
  TodoSystemCalendarSettings? _calendarSettings;
  List<TodoRow>? _todos;
  TodoHabitReminderData? _habitData = (habits: const [], checkins: const []);
  Locale _locale = const Locale('en');
  DayBoundary _dayBoundary = DayBoundary.midnight;
  int _appCalendarColor;

  bool _disposed = false;
  bool _needsCleanupWhenDisabled = false;
  Timer? _scheduleTimer;
  Timer? _retryTimer;
  int _retryStep = 0;
  Timer? _periodic;
  AppLifecycleListener? _lifecycle;

  Future<void> _running = Future<void>.value();
  Future<void>? _queued;

  TodoSystemCalendarSyncState _state = TodoSystemCalendarSyncState.initial;
  TodoSystemCalendarSyncState get state => _state;

  bool get _active =>
      _featureEnabled == true && (_calendarSettings?.enabled == true);

  set featureEnabled(bool value) {
    if (_featureEnabled == value) return;
    final wasActive = _active;
    _featureEnabled = value;
    if (wasActive && !_active) {
      _needsCleanupWhenDisabled = true;
    }
    _syncTimersAndSchedule();
  }

  set calendarSettings(TodoSystemCalendarSettings value) {
    if (_calendarSettings == value) return;
    final wasActive = _active;
    _calendarSettings = value;
    if (wasActive && !_active) {
      _needsCleanupWhenDisabled = true;
    }
    _syncTimersAndSchedule();
  }

  set todos(List<TodoRow> value) {
    _todos = value;
    if (_active) _scheduleReconcile();
  }

  set habitData(TodoHabitReminderData? value) {
    _habitData = value;
    if (_active) _scheduleReconcile();
  }

  set locale(Locale value) {
    if (_locale == value) return;
    _locale = value;
    if (_active) _scheduleReconcile();
  }

  set dayBoundary(DayBoundary value) {
    if (_dayBoundary == value) return;
    _dayBoundary = value;
    if (_active) _scheduleReconcile();
  }

  set appCalendarColor(int value) {
    if (_appCalendarColor == value) return;
    _appCalendarColor = value;
  }

  AppLocalizations get _l10n {
    final locale = AppLocalizations.delegate.isSupported(_locale)
        ? _locale
        : const Locale('en');
    return lookupAppLocalizations(locale);
  }

  void _syncTimersAndSchedule() {
    if (_disposed) return;
    if (_featureEnabled == null || _calendarSettings == null) return;
    _lifecycle ??= AppLifecycleListener(
      onResume: () {
        if (_active) _scheduleReconcile();
      },
    );
    _periodic?.cancel();
    _periodic = _active
        ? Timer.periodic(_reconcileInterval, (_) => _scheduleReconcile())
        : null;
    if (_active || _needsCleanupWhenDisabled) {
      _scheduleReconcile();
    }
  }

  void _scheduleReconcile() {
    if (_disposed || _featureEnabled == null || _calendarSettings == null) {
      return;
    }
    _scheduleTimer ??= Timer(Duration.zero, () => unawaited(syncNow()));
  }

  /// 立即串行执行一轮对账（进行中的一轮至多积一轮后续对账）。
  Future<void> syncNow() {
    _scheduleTimer?.cancel();
    _scheduleTimer = null;
    return _queued ??= _running = _running.then((_) {
      _queued = null;
      return _reconcile();
    });
  }

  /// 关闭联动后立即清理所有 Jotsy 托管的系统日历日程。
  Future<void> clearManagedEventsNow() {
    _needsCleanupWhenDisabled = true;
    return syncNow();
  }

  Future<void> _reconcile() async {
    _retryTimer?.cancel();
    _retryTimer = null;
    if (_disposed || _featureEnabled == null || _calendarSettings == null) {
      return;
    }

    if (!_active) {
      if (!_needsCleanupWhenDisabled) return;
      await _cleanupWhenDisabled();
      return;
    }

    final todos = _todos;
    final settings = _calendarSettings!;
    final habitData = _habitData;
    if (todos == null || (settings.includeHabits && habitData == null)) {
      return;
    }

    final permission = await gateway.checkPermission();
    if (_disposed) return;
    if (!permission.isGranted) {
      _retryStep = 0;
      _emit(
        _state.copyWith(
          permission: permission,
          syncing: false,
          clearError: true,
        ),
      );
      return;
    }

    _emit(
      _state.copyWith(permission: permission, syncing: true, clearError: true),
    );

    try {
      final l10n = _l10n;
      await initializeDateFormatting(l10n.localeName);
      final existingKeys = await gateway.syncedKeys();
      if (_disposed || !_active) return;

      final clock = now();
      final planned = planTodoCalendarEvents(
        todos: todos,
        habits: settings.includeHabits
            ? (habitData?.habits ?? const <TodoRow>[])
            : const <TodoRow>[],
        checkins: settings.includeHabits
            ? (habitData?.checkins ?? const <TodoCheckinRow>[])
            : const <TodoCheckinRow>[],
        now: clock,
        horizonDays: settings.horizonDays,
        includeHabits: settings.includeHabits,
        labels: todoCalendarEventLabelsOf(l10n),
        boundary: _dayBoundary,
        existingKeys: existingKeys,
      );

      final result = await gateway.reconcile(
        events: planned,
        preferredCalendarId: settings.calendarId,
        appCalendarName: l10n.todoSettingsCalendarDedicatedName,
        appCalendarColor: _appCalendarColor,
      );
      if (_disposed) return;

      _retryStep = 0;
      _needsCleanupWhenDisabled = false;
      _emit(
        TodoSystemCalendarSyncState(
          permission: SystemCalendarPermissionStatus.granted,
          syncing: false,
          lastResult: result,
          lastSyncedAt: clock,
        ),
      );
      return;
    } on PlatformException catch (error) {
      debugPrint('todo system calendar: reconcile platform error: $error');
      final code = error.code;
      if (code == 'permission_denied') {
        final latest = await gateway.checkPermission();
        _retryStep = 0;
        _emit(
          _state.copyWith(
            permission: latest,
            syncing: false,
            errorCode: 'permission_denied',
          ),
        );
        return;
      }
      _emit(
        _state.copyWith(
          permission: SystemCalendarPermissionStatus.granted,
          syncing: false,
          errorCode: code == 'no_writable_calendar'
              ? 'no_writable_calendar'
              : 'sync_failed',
        ),
      );
      if (code == 'no_writable_calendar') {
        _retryStep = 0;
        return;
      }
    } catch (error) {
      debugPrint('todo system calendar: reconcile failed: $error');
      _emit(
        _state.copyWith(
          permission: SystemCalendarPermissionStatus.granted,
          syncing: false,
          errorCode: 'sync_failed',
        ),
      );
    }

    if (_disposed) return;
    _retryTimer = Timer(_retryIntervals[_retryStep], _scheduleReconcile);
    if (_retryStep < _retryIntervals.length - 1) _retryStep++;
  }

  Future<void> _cleanupWhenDisabled() async {
    try {
      final permission = await gateway.checkPermission();
      if (_disposed) return;
      if (permission.isGranted) {
        await gateway.clearAllManagedEvents();
      }
      _needsCleanupWhenDisabled = false;
      _retryStep = 0;
      _emit(
        TodoSystemCalendarSyncState(permission: permission, syncing: false),
      );
    } catch (error) {
      debugPrint('todo system calendar: cleanup failed: $error');
    }
  }

  void _emit(TodoSystemCalendarSyncState next) {
    _state = next;
    onStateChanged?.call(next);
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _scheduleTimer?.cancel();
    _retryTimer?.cancel();
    _periodic?.cancel();
    _lifecycle?.dispose();
  }
}
