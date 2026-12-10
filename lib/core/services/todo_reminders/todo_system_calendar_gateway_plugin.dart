import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'todo_system_calendar_gateway.dart';

/// 系统本地日历原生通道名：
/// - Android：`TodoSystemCalendarChannel.kt` (`CalendarContract`)
/// - iOS：`ios/Runner/SystemCalendarBridge.swift` (`EventKit`)
/// - macOS：`macos/Runner/SystemCalendarBridge.swift` (`EventKit`)
const MethodChannel todoSystemCalendarChannel = MethodChannel(
  'com.jotsy.diary/system_calendar',
);

/// 通过原生通道与系统本地日历交互的网关实现。
///
/// 通道调用前始终校验运行时平台（`Platform.isAndroid / isIOS / isMacOS`），
/// 即使测试覆盖了 `debugDefaultTargetPlatformOverride` 也不会误调未注册的通道。
class PluginTodoSystemCalendarGateway implements TodoSystemCalendarGateway {
  PluginTodoSystemCalendarGateway({MethodChannel? channel})
    : _channel = channel ?? todoSystemCalendarChannel;

  final MethodChannel _channel;

  bool get _hasNativeChannel =>
      !kIsWeb && (Platform.isAndroid || Platform.isIOS || Platform.isMacOS);

  @override
  Future<SystemCalendarPermissionStatus> checkPermission() async {
    if (!_hasNativeChannel) return SystemCalendarPermissionStatus.unsupported;
    try {
      final raw = await _channel.invokeMethod<String>('checkPermission');
      return SystemCalendarPermissionStatus.parse(raw);
    } on MissingPluginException {
      return SystemCalendarPermissionStatus.unsupported;
    } catch (error) {
      debugPrint('todo system calendar: checkPermission failed: $error');
      return SystemCalendarPermissionStatus.denied;
    }
  }

  @override
  Future<SystemCalendarPermissionStatus> requestPermission() async {
    if (!_hasNativeChannel) return SystemCalendarPermissionStatus.unsupported;
    try {
      final raw = await _channel.invokeMethod<String>('requestPermission');
      return SystemCalendarPermissionStatus.parse(raw);
    } on MissingPluginException {
      return SystemCalendarPermissionStatus.unsupported;
    } catch (error) {
      debugPrint('todo system calendar: requestPermission failed: $error');
      return SystemCalendarPermissionStatus.denied;
    }
  }

  @override
  Future<bool> openCalendarSettings() async {
    if (!_hasNativeChannel) return false;
    try {
      return await _channel.invokeMethod<bool>('openCalendarSettings') ?? false;
    } on MissingPluginException {
      return false;
    } catch (error) {
      debugPrint('todo system calendar: openCalendarSettings failed: $error');
      return false;
    }
  }

  @override
  Future<List<SystemCalendarAccount>> listWritableCalendars() async {
    if (!_hasNativeChannel) return const <SystemCalendarAccount>[];
    try {
      final rows = await _channel.invokeListMethod<Map<Object?, Object?>>(
        'listWritableCalendars',
      );
      if (rows == null) return const <SystemCalendarAccount>[];
      return <SystemCalendarAccount>[
        for (final row in rows)
          if (SystemCalendarAccount.fromMap(row) case final account?) account,
      ];
    } on MissingPluginException {
      return const <SystemCalendarAccount>[];
    }
  }

  @override
  Future<SystemCalendarAccount?> createAppCalendar({
    required String displayName,
    required int colorValue,
  }) async {
    if (!_hasNativeChannel) return null;
    try {
      final map = await _channel.invokeMapMethod<Object?, Object?>(
        'createAppCalendar',
        <String, Object?>{'displayName': displayName, 'colorValue': colorValue},
      );
      return SystemCalendarAccount.fromMap(map);
    } on MissingPluginException {
      return null;
    }
  }

  @override
  Future<Set<String>> syncedKeys() async {
    if (!_hasNativeChannel) return const <String>{};
    try {
      final list = await _channel.invokeListMethod<String>('getSyncedKeys');
      return list == null ? const <String>{} : list.toSet();
    } on MissingPluginException {
      return const <String>{};
    } catch (error) {
      debugPrint('todo system calendar: getSyncedKeys failed: $error');
      return const <String>{};
    }
  }

  @override
  Future<CalendarSyncResult> reconcile({
    required List<PlannedCalendarEvent> events,
    required String? preferredCalendarId,
    required String appCalendarName,
    required int appCalendarColor,
    bool allowCreateFallbackCalendar = true,
  }) async {
    if (!_hasNativeChannel) return CalendarSyncResult.empty;
    final map = await _channel.invokeMapMethod<Object?, Object?>(
      'reconcileEvents',
      <String, Object?>{
        'preferredCalendarId': preferredCalendarId,
        'appCalendarName': appCalendarName,
        'appCalendarColor': appCalendarColor,
        'allowCreateFallbackCalendar': allowCreateFallbackCalendar,
        'events': <Map<String, Object?>>[
          for (final event in events) event.toMethodMap(),
        ],
      },
    );
    return CalendarSyncResult.fromMap(map);
  }

  @override
  Future<int> clearAllManagedEvents() async {
    if (!_hasNativeChannel) return 0;
    try {
      return await _channel.invokeMethod<int>('clearAllManagedEvents') ?? 0;
    } on MissingPluginException {
      return 0;
    }
  }

  @override
  Future<void> cancelOccurrence({
    required String todoId,
    String? occurrence,
  }) async {
    if (!_hasNativeChannel) return;
    try {
      await _channel.invokeMethod<void>('cancelOccurrence', <String, Object?>{
        'todoId': todoId,
        'occurrence': occurrence,
      });
    } on MissingPluginException {
      // 忽略未注册的后台通道。
    } catch (error) {
      debugPrint('todo system calendar: cancelOccurrence failed: $error');
    }
  }
}
