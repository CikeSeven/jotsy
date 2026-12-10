import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../../../core/services/app_platform.dart';
import '../../../core/services/app_service.dart';
import '../../../core/services/day_start_settings.dart';
import '../../../core/services/settings_service.dart';
import '../../../core/services/todo_reminders/todo_system_calendar_gateway.dart';
import '../../../core/services/todo_reminders/todo_system_calendar_gateway_plugin.dart';
import '../../../core/services/todo_reminders/todo_system_calendar_settings.dart';
import '../../settings/providers/app_features_provider.dart';
import '../../settings/providers/day_start_settings_provider.dart';
import '../controllers/todo_reminder_scheduler.dart';
import '../controllers/todo_system_calendar_controller.dart';
import 'todo_habit_providers.dart';
import 'todo_providers.dart';

/// 原生系统日历网关（Android / iOS / macOS 可用，其余平台为 null）。测试可覆盖。
final todoSystemCalendarGatewayProvider = Provider<TodoSystemCalendarGateway?>((
  Ref ref,
) {
  if (!AppPlatform.supportsSystemCalendarSync) return null;
  return PluginTodoSystemCalendarGateway();
});

/// 本机系统日历提醒联动设置（不随备份导出、不参与局域网同步）。
final todoSystemCalendarSettingsProvider = Provider<TodoSystemCalendarSettings>(
  (Ref ref) {
    final service = ref.watch(settingsServiceProvider).asData?.value;
    if (service == null) return TodoSystemCalendarSettings.defaults;
    final notifier = service.todoSystemCalendarRawNotifier;
    void onChange() => ref.invalidateSelf();
    notifier.addListener(onChange);
    ref.onDispose(() => notifier.removeListener(onChange));
    return TodoSystemCalendarSettings.decode(notifier.value);
  },
);

Future<void> saveTodoSystemCalendarSettings(
  SettingsService service,
  TodoSystemCalendarSettings settings,
) => service.setTodoSystemCalendarRaw(settings.encode());

/// 实时同步状态（由 [todoSystemCalendarControllerProvider] 推送）。
final todoSystemCalendarSyncStateProvider =
    NotifierProvider<
      _TodoSystemCalendarSyncStateNotifier,
      TodoSystemCalendarSyncState
    >(_TodoSystemCalendarSyncStateNotifier.new);

class _TodoSystemCalendarSyncStateNotifier
    extends Notifier<TodoSystemCalendarSyncState> {
  @override
  TodoSystemCalendarSyncState build() => TodoSystemCalendarSyncState.initial;

  void update(TodoSystemCalendarSyncState next) => state = next;
}

/// 设置页读取的系统日历权限与可写日历清单。页面打开与回到前台时刷新。
typedef TodoSystemCalendarSystemStatus = ({
  SystemCalendarPermissionStatus permission,
  List<SystemCalendarAccount> calendars,
});

final todoSystemCalendarStatusProvider =
    FutureProvider.autoDispose<TodoSystemCalendarSystemStatus?>((
      Ref ref,
    ) async {
      final gateway = ref.watch(todoSystemCalendarGatewayProvider);
      if (gateway == null) return null;
      final permission = await gateway.checkPermission();
      final calendars = permission.isGranted
          ? await gateway.listWritableCalendars()
          : const <SystemCalendarAccount>[];
      return (permission: permission, calendars: calendars);
    });

final _calendarHabitDataProvider = Provider<TodoHabitReminderData?>((Ref ref) {
  final rows = ref.watch(todoHabitRowsProvider).value;
  if (rows == null) return null;
  final habits = rows
      .where(
        (row) =>
            row.completedAt == null &&
            (TodoHabit.decode(row.habit)?.hasReminders ?? false),
      )
      .toList();
  if (habits.isEmpty) {
    return (habits: habits, checkins: const <TodoCheckinRow>[]);
  }
  final checkins = ref.watch(todoHabitCheckinsProvider).value;
  return checkins == null ? null : (habits: habits, checkins: checkins);
});

/// 系统本地日历提醒联动的常驻对账控制器（由 `NodeDiaryApp` 监听）。
///
/// 只在待办功能与本地日历开关同时开启时订阅待办和打卡流；关闭时释放订阅并
/// 静默清理所有已写入系统日历的 Jotsy 托管日程。
final todoSystemCalendarControllerProvider =
    Provider<TodoSystemCalendarController?>((Ref ref) {
      final gateway = ref.watch(todoSystemCalendarGatewayProvider);
      if (gateway == null) return null;

      final controller = TodoSystemCalendarController(
        gateway: gateway,
        onStateChanged: (TodoSystemCalendarSyncState next) {
          ref.read(todoSystemCalendarSyncStateProvider.notifier).update(next);
        },
      );

      ProviderSubscription<AsyncValue<List<TodoRow>>>? openTodosSub;
      ProviderSubscription<TodoHabitReminderData?>? habitsSub;

      void syncSubscriptions({required bool active, required bool habits}) {
        if (!active) {
          openTodosSub?.close();
          openTodosSub = null;
          habitsSub?.close();
          habitsSub = null;
          controller.habitData = null;
          return;
        }
        openTodosSub ??= ref.listen<AsyncValue<List<TodoRow>>>(
          openTodosProvider,
          (_, AsyncValue<List<TodoRow>> next) {
            final rows = next.value;
            if (rows != null) controller.todos = rows;
          },
          fireImmediately: true,
        );
        if (habits) {
          habitsSub ??= ref.listen<TodoHabitReminderData?>(
            _calendarHabitDataProvider,
            (_, TodoHabitReminderData? next) => controller.habitData = next,
            fireImmediately: true,
          );
        } else {
          habitsSub?.close();
          habitsSub = null;
          controller.habitData = (
            habits: const <TodoRow>[],
            checkins: const <TodoCheckinRow>[],
          );
        }
      }

      void applyFeatureAndSettings({required bool settingsReady}) {
        final featureOn = ref.read(
          appFeaturesProvider.select((features) => features.todos),
        );
        final calendarSettings = ref.read(todoSystemCalendarSettingsProvider);
        syncSubscriptions(
          active: settingsReady && featureOn && calendarSettings.enabled,
          habits: calendarSettings.includeHabits,
        );
        if (settingsReady) {
          controller.featureEnabled = featureOn;
          controller.calendarSettings = calendarSettings;
        }
      }

      ref.onDispose(() {
        openTodosSub?.close();
        habitsSub?.close();
        controller.dispose();
      });

      ref.listen<bool>(
        appFeaturesProvider.select((features) => features.todos),
        (_, _) {
          final ready = ref.read(settingsServiceProvider).asData != null;
          applyFeatureAndSettings(settingsReady: ready);
        },
        fireImmediately: true,
      );

      ref.listen<TodoSystemCalendarSettings>(
        todoSystemCalendarSettingsProvider,
        (_, _) {
          final ready = ref.read(settingsServiceProvider).asData != null;
          applyFeatureAndSettings(settingsReady: ready);
        },
        fireImmediately: true,
      );

      ref.listen<DayBoundary>(
        todoDayBoundaryProvider,
        (_, DayBoundary boundary) => controller.dayBoundary = boundary,
        fireImmediately: true,
      );

      VoidCallback? removeSettingsListeners;
      ref.onDispose(() => removeSettingsListeners?.call());
      ref.listen<AsyncValue<SettingsService>>(settingsServiceProvider, (
        _,
        AsyncValue<SettingsService> next,
      ) {
        final settings = next.asData?.value;
        if (settings == null) return;
        removeSettingsListeners?.call();
        final locale = settings.localeNotifier;
        final seedColor = settings.themeSeedColorNotifier;
        void onLocale() => controller.locale = locale.value;
        void onSeedColor() =>
            controller.appCalendarColor = seedColor.value.toARGB32();
        locale.addListener(onLocale);
        seedColor.addListener(onSeedColor);
        removeSettingsListeners = () {
          locale.removeListener(onLocale);
          seedColor.removeListener(onSeedColor);
        };
        onLocale();
        onSeedColor();
        applyFeatureAndSettings(settingsReady: true);
      }, fireImmediately: true);

      return controller;
    });
