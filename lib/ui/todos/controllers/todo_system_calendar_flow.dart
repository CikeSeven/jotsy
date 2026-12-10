import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:open_filex/open_filex.dart';

import '../../../core/database/app_database.dart';
import '../../../core/services/app_service.dart';
import '../../../core/services/desktop_save_service.dart';
import '../../../core/services/todo_reminders/todo_calendar_ics_exporter.dart';
import '../../../core/services/todo_reminders/todo_system_calendar_format.dart';
import '../../../core/services/todo_reminders/todo_system_calendar_gateway.dart';
import '../../../core/services/todo_reminders/todo_system_calendar_planner.dart';
import '../../home/widgets/home_hint_visibility_scope.dart';
import '../../settings/providers/day_start_settings_provider.dart';
import '../providers/todo_system_calendar_providers.dart';

/// 待办“本地日历提醒”设置交互编排：权限申请、专属日历创建、手动同步与桌面
/// `.ics` 导出，均放在控制器层避免污染设置页装配壳。
Future<bool> toggleTodoSystemCalendar(
  BuildContext context,
  WidgetRef ref, {
  required bool enable,
}) async {
  final service = ref.read(settingsServiceProvider).asData?.value;
  final gateway = ref.read(todoSystemCalendarGatewayProvider);
  final current = ref.read(todoSystemCalendarSettingsProvider);
  if (service == null || gateway == null) return false;

  if (!enable) {
    await saveTodoSystemCalendarSettings(
      service,
      current.copyWith(enabled: false),
    );
    await ref
        .read(todoSystemCalendarControllerProvider)
        ?.clearManagedEventsNow();
    ref.invalidate(todoSystemCalendarStatusProvider);
    return true;
  }

  final granted = await _ensureCalendarPermission(
    context,
    gateway,
    showDeniedHint: true,
  );
  ref.invalidate(todoSystemCalendarStatusProvider);
  if (!granted) return false;

  await saveTodoSystemCalendarSettings(
    service,
    current.copyWith(enabled: true),
  );
  await ref.read(todoSystemCalendarControllerProvider)?.syncNow();
  ref.invalidate(todoSystemCalendarStatusProvider);
  return true;
}

/// 权限被收回或处于 iOS / macOS `writeOnly` 状态时，引导用户重新授权或打开系统设置。
Future<void> fixTodoSystemCalendarPermission(
  BuildContext context,
  WidgetRef ref,
) async {
  final gateway = ref.read(todoSystemCalendarGatewayProvider);
  if (gateway == null) return;
  final current = await gateway.checkPermission();
  if (current.isGranted) {
    ref.invalidate(todoSystemCalendarStatusProvider);
    await ref.read(todoSystemCalendarControllerProvider)?.syncNow();
    return;
  }
  if (current.needsSystemSettings) {
    await gateway.openCalendarSettings();
  } else {
    final next = await gateway.requestPermission();
    if (!next.isGranted && next != SystemCalendarPermissionStatus.restricted) {
      await gateway.openCalendarSettings();
    }
  }
  ref.invalidate(todoSystemCalendarStatusProvider);
  await ref.read(todoSystemCalendarControllerProvider)?.syncNow();
}

/// 在设备上创建 Jotsy 专属日历并切换为当前同步目标。
Future<void> createDedicatedTodoCalendar(
  BuildContext context,
  WidgetRef ref,
) async {
  final service = ref.read(settingsServiceProvider).asData?.value;
  final gateway = ref.read(todoSystemCalendarGatewayProvider);
  if (service == null || gateway == null) return;

  final l10n = context.l10n;
  final created = await gateway.createAppCalendar(
    displayName: l10n.todoSettingsCalendarDedicatedName,
    colorValue: service.themeSeedColorValue,
  );
  if (created == null) {
    if (context.mounted) {
      unawaited(
        HomeHintVisibilityScope.showTrackedSnackBar(
          context: context,
          snackBar: SnackBar(
            content: Text(l10n.todoSettingsCalendarNoWritableError),
            persist: false,
          ),
        ),
      );
    }
    return;
  }
  final current = ref.read(todoSystemCalendarSettingsProvider);
  await saveTodoSystemCalendarSettings(
    service,
    current.copyWith(calendarId: created.id, calendarName: created.name),
  );
  ref.invalidate(todoSystemCalendarStatusProvider);
  await ref.read(todoSystemCalendarControllerProvider)?.syncNow();
}

/// 立即刷新权限、可写日历清单并执行一次完整差量对账。
Future<void> syncTodoSystemCalendarNow(WidgetRef ref) async {
  ref.invalidate(todoSystemCalendarStatusProvider);
  await ref.read(todoSystemCalendarControllerProvider)?.syncNow();
  ref.invalidate(todoSystemCalendarStatusProvider);
}

/// Windows / Linux 桌面替代：将未来 30 天内有提醒的待办与打卡导出为标准 `.ics`。
Future<void> exportTodoCalendarIcs(
  BuildContext context,
  WidgetRef ref, {
  DesktopSaveService saveService = const DesktopSaveService(),
  Future<void> Function(String path)? openExportedFile,
  DateTime Function()? now,
}) async {
  final l10n = context.l10n;
  final database = ref.read(appDatabaseProvider);
  final boundary = ref.read(todoDayBoundaryProvider);
  final clock = (now ?? DateTime.now)();
  await initializeDateFormatting(l10n.localeName);

  final todos = await database.getOpenTodos();
  final habits = (await database.getTodoHabits())
      .where(
        (row) =>
            row.completedAt == null &&
            (TodoHabit.decode(row.habit)?.hasReminders ?? false),
      )
      .toList();
  final checkins = <TodoCheckinRow>[];
  if (habits.isNotEmpty) {
    final weekStart = TodoHabitRules.weekStart(boundary.dayOf(clock));
    for (final habit in habits) {
      checkins.addAll(
        await database.getTodoCheckinsSince(habit.todoId, weekStart),
      );
    }
  }

  final events = planTodoCalendarEvents(
    todos: todos,
    habits: habits,
    checkins: checkins,
    now: clock,
    horizonDays: 30,
    includeHabits: true,
    labels: todoCalendarEventLabelsOf(l10n),
    boundary: boundary,
  );
  if (!context.mounted) return;
  if (events.isEmpty) {
    unawaited(
      HomeHintVisibilityScope.showTrackedSnackBar(
        context: context,
        snackBar: SnackBar(
          content: Text(l10n.todoSettingsCalendarExportIcsEmpty),
          persist: false,
        ),
      ),
    );
    return;
  }

  final ics = buildTodoCalendarIcs(
    events,
    generatedAt: clock,
    calendarName: l10n.todoSettingsCalendarDedicatedName,
  );
  final stamp =
      '${clock.year}'
      '${clock.month.toString().padLeft(2, '0')}'
      '${clock.day.toString().padLeft(2, '0')}';
  final savedPath = await saveService.saveBytes(
    Uint8List.fromList(utf8.encode(ics)),
    fileName: 'jotsy_todos_$stamp.ics',
    dialogTitle: l10n.todoSettingsCalendarExportIcs,
    extension: 'ics',
  );
  if (savedPath == null || !context.mounted) return;

  final openFile =
      openExportedFile ?? ((String path) => OpenFilex.open(path).then((_) {}));
  unawaited(
    HomeHintVisibilityScope.showTrackedSnackBar(
      context: context,
      snackBar: SnackBar(
        content: Text(l10n.todoSettingsCalendarExportIcsDone(events.length)),
        persist: false,
        action: SnackBarAction(
          label: l10n.todoSettingsCalendarExportIcsOpen,
          onPressed: () => unawaited(openFile(savedPath)),
        ),
      ),
    ),
  );
}

Future<bool> _ensureCalendarPermission(
  BuildContext context,
  TodoSystemCalendarGateway gateway, {
  required bool showDeniedHint,
}) async {
  var status = await gateway.checkPermission();
  if (status.isGranted) return true;
  if (!status.needsSystemSettings &&
      status != SystemCalendarPermissionStatus.restricted) {
    status = await gateway.requestPermission();
    if (status.isGranted) return true;
  }
  if (showDeniedHint && context.mounted) {
    final l10n = context.l10n;
    final canOpenSettings = status != SystemCalendarPermissionStatus.restricted;
    unawaited(
      HomeHintVisibilityScope.showTrackedSnackBar(
        context: context,
        snackBar: SnackBar(
          content: Text(
            status == SystemCalendarPermissionStatus.writeOnly
                ? l10n.todoSettingsCalendarPermissionWriteOnlySubtitle
                : l10n.todoSettingsCalendarPermissionDeniedNotice,
          ),
          persist: false,
          action: canOpenSettings
              ? SnackBarAction(
                  label: l10n.todoReminderPermissionAction,
                  onPressed: () => unawaited(gateway.openCalendarSettings()),
                )
              : null,
        ),
      ),
    );
  }
  return false;
}
