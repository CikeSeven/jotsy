import 'package:flutter/services.dart';
import 'package:node_diary/core/services/todo_reminders/todo_system_calendar_gateway.dart';

/// 系统本地日历网关的测试假实现，供控制器与设置页测试共用。
class FakeTodoSystemCalendarGateway implements TodoSystemCalendarGateway {
  SystemCalendarPermissionStatus permission =
      SystemCalendarPermissionStatus.granted;
  SystemCalendarPermissionStatus permissionAfterRequest =
      SystemCalendarPermissionStatus.granted;

  List<SystemCalendarAccount> calendars = <SystemCalendarAccount>[
    const SystemCalendarAccount(
      id: '1',
      name: 'Personal',
      accountName: 'me@example.com',
      accountType: 'com.google',
      colorValue: 0xFF1E6586,
      isPrimary: true,
    ),
    const SystemCalendarAccount(
      id: '2',
      name: 'Work',
      accountName: 'work@example.com',
      accountType: 'com.exchange',
      colorValue: 0xFF3F51B5,
    ),
  ];

  final Map<String, PlannedCalendarEvent> synced =
      <String, PlannedCalendarEvent>{};
  String? activeCalendarId;

  int checkPermissionCalls = 0;
  int requestPermissionCalls = 0;
  int openSettingsCalls = 0;
  int reconcileCalls = 0;
  int clearAllCalls = 0;
  int createAppCalendarCalls = 0;
  final List<({String todoId, String? occurrence})> cancelledOccurrences =
      <({String todoId, String? occurrence})>[];

  PlatformException? nextReconcilePlatformError;
  int reconcileFailuresRemaining = 0;
  bool failCreateAppCalendar = false;

  @override
  Future<SystemCalendarPermissionStatus> checkPermission() async {
    checkPermissionCalls++;
    return permission;
  }

  @override
  Future<SystemCalendarPermissionStatus> requestPermission() async {
    requestPermissionCalls++;
    permission = permissionAfterRequest;
    return permission;
  }

  @override
  Future<bool> openCalendarSettings() async {
    openSettingsCalls++;
    return true;
  }

  @override
  Future<List<SystemCalendarAccount>> listWritableCalendars() async {
    if (!permission.isGranted) return const <SystemCalendarAccount>[];
    return List<SystemCalendarAccount>.unmodifiable(calendars);
  }

  @override
  Future<SystemCalendarAccount?> createAppCalendar({
    required String displayName,
    required int colorValue,
  }) async {
    createAppCalendarCalls++;
    if (!permission.isGranted || failCreateAppCalendar) return null;
    for (final existing in calendars) {
      if (existing.isAppOwned) return existing;
    }
    final created = SystemCalendarAccount(
      id: 'app-${calendars.length + 1}',
      name: displayName,
      accountName: 'jotsy_local_calendar',
      accountType: 'LOCAL',
      colorValue: colorValue,
      isLocal: true,
      isAppOwned: true,
    );
    calendars = <SystemCalendarAccount>[...calendars, created];
    return created;
  }

  @override
  Future<Set<String>> syncedKeys() async => synced.keys.toSet();

  @override
  Future<CalendarSyncResult> reconcile({
    required List<PlannedCalendarEvent> events,
    required String? preferredCalendarId,
    required String appCalendarName,
    required int appCalendarColor,
    bool allowCreateFallbackCalendar = true,
  }) async {
    reconcileCalls++;
    if (nextReconcilePlatformError != null) {
      final error = nextReconcilePlatformError!;
      nextReconcilePlatformError = null;
      throw error;
    }
    if (reconcileFailuresRemaining > 0) {
      reconcileFailuresRemaining--;
      throw StateError('transient calendar sync error');
    }
    if (!permission.isGranted) {
      throw PlatformException(code: 'permission_denied');
    }

    SystemCalendarAccount? target;
    if (preferredCalendarId != null) {
      for (final cal in calendars) {
        if (cal.id == preferredCalendarId) {
          target = cal;
          break;
        }
      }
    }
    target ??= calendars.isNotEmpty ? calendars.first : null;
    if (target == null && allowCreateFallbackCalendar) {
      target = await createAppCalendar(
        displayName: appCalendarName,
        colorValue: appCalendarColor,
      );
    }
    if (target == null) {
      if (events.isEmpty) {
        synced.clear();
        return CalendarSyncResult.empty;
      }
      throw PlatformException(code: 'no_writable_calendar');
    }

    final desired = <String, PlannedCalendarEvent>{
      for (final event in events) event.syncKey: event,
    };
    var created = 0;
    var updated = 0;
    var deleted = 0;
    final calendarChanged =
        activeCalendarId != null && activeCalendarId != target.id;

    for (final key in synced.keys.toList()) {
      if (!desired.containsKey(key)) {
        synced.remove(key);
        deleted++;
      }
    }
    for (final entry in desired.entries) {
      final existing = synced[entry.key];
      if (existing == null || calendarChanged) {
        created++;
      } else if (existing.fingerprint != entry.value.fingerprint) {
        updated++;
      }
      synced[entry.key] = entry.value;
    }
    activeCalendarId = target.id;
    return CalendarSyncResult(
      syncedCount: synced.length,
      createdCount: created,
      updatedCount: updated,
      deletedCount: deleted,
      calendarId: target.id,
      calendarName: target.name,
    );
  }

  @override
  Future<int> clearAllManagedEvents() async {
    clearAllCalls++;
    final count = synced.length;
    synced.clear();
    return count;
  }

  @override
  Future<void> cancelOccurrence({
    required String todoId,
    String? occurrence,
  }) async {
    cancelledOccurrences.add((todoId: todoId, occurrence: occurrence));
    synced.removeWhere(
      (key, value) =>
          value.todoId == todoId &&
          (occurrence == null ||
              value.occurrence == occurrence ||
              key.endsWith(':snooze')),
    );
  }
}
