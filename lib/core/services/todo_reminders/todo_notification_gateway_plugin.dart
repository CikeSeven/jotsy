import 'dart:async';
import 'dart:convert';
import 'dart:ui' show PluginUtilities;

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;

import '../../database/app_database.dart' show formatAnniversaryDate;
import '../app_platform.dart';
import 'todo_focus_notifications.dart';
import 'todo_notification_actions.dart';
import 'todo_notification_gateway.dart';
import 'todo_reminder_planner.dart';

part 'todo_notification_platform.dart';
part 'todo_notification_android.dart';

/// 待办提醒的通知渠道（Android 8+）。id 一经发布不能改：用户在系统里对渠道
/// 做的设置（静音、关闭）跟着 id 走。
const String kTodoNotificationChannelId = 'todo_reminders';

/// 待办提醒与权限的原生通道（Android：`TodoNotificationsChannel.kt`，iOS：`AppDelegate.swift`）。
const MethodChannel todoNotificationsChannel = MethodChannel(
  'com.jotsy.diary/notifications',
);

/// 手机端通知网关：
/// - Android：经原生 `TodoReminderManager` 使用 `AlarmManager.setAlarmClock` +
///   自愈系统接收器 + WorkManager 巡检，划掉后台后仍能唤醒推送；点开与冷启动
///   仍由插件的 `SELECT_NOTIFICATION` 接住；
/// - iOS / 桌面：走 `flutter_local_notifications`。
class PluginTodoNotificationGateway
    with TodoFocusPluginNotifications
    implements TodoNotificationGateway {
  PluginTodoNotificationGateway({FlutterLocalNotificationsPlugin? plugin})
    : plugin = plugin ?? FlutterLocalNotificationsPlugin(),
      _background = false;

  // 后台动作的引擎已由原生/插件启动，不需要再次注册通知回调。
  PluginTodoNotificationGateway.forBackground(this._texts)
    : plugin = FlutterLocalNotificationsPlugin(),
      _background = true;

  @override
  final FlutterLocalNotificationsPlugin plugin;
  TodoNotificationTexts? _texts;
  void Function(TodoNotificationEvent event)? _onEvent;
  bool _initialized = false;
  final bool _background;
  final Set<String> _registeredHabitCategories = <String>{};

  @protected
  TodoNotificationTexts get texts => _texts!;

  @override
  Future<void> initialize({
    required TodoNotificationTexts texts,
    required void Function(TodoNotificationEvent event) onEvent,
  }) async {
    _texts = texts;
    _onEvent = onEvent;
    if (_initialized) return;

    // Darwin 的插件初始化会整组覆盖分类。保留系统里已有的打卡按钮分类，
    // 其中可能还有上次运行排程或已经投递的通知在引用。
    const darwin = DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
    );
    final initialized = await plugin.initialize(
      settings: InitializationSettings(
        android: const AndroidInitializationSettings('ic_stat_todo'),
        iOS: darwin,
        macOS: darwin,
        linux: LinuxInitializationSettings(defaultActionName: texts.open),
        windows: const WindowsInitializationSettings(
          appName: 'Jotsy',
          appUserModelId: 'com.jotsy.diary',
          // 固定的 GUID：Windows 用它把通知点按交回本应用，不能改。
          guid: 'a6f1d8f2-5c2e-4b1d-9c43-2e7d4f0c9b17',
        ),
      ),
      onDidReceiveNotificationResponse: (NotificationResponse response) {
        final event = TodoNotificationEvent.fromResponse(
          actionId: response.actionId,
          payload: response.payload,
        );
        if (event != null) _onEvent?.call(event);
      },
      onDidReceiveBackgroundNotificationResponse:
          todoNotificationBackgroundHandler,
    );
    // Darwin 在初始化不请求权限时也会返回 false，Android 的结果表示初始化状态。
    if (AppPlatform.isAndroid && initialized != true) {
      throw StateError('Could not initialize local notifications');
    }
    if (AppPlatform.isAndroid) {
      todoNotificationsChannel.setMethodCallHandler(_handleAndroidChannelCall);
      final callbackHandle = PluginUtilities.getCallbackHandle(
        todoNotificationBackgroundMain,
      )?.toRawHandle();
      await todoNotificationsChannel
          .invokeMethod<bool>('initialize', <String, Object?>{
            'channelName': texts.channelName,
            'channelDescription': texts.channelDescription,
            if (callbackHandle != null) 'actionCallbackHandle': callbackHandle,
          });
      await _cancelLegacyAndroidPluginReminders();
    } else if (AppPlatform.isIOS || AppPlatform.isMacOS) {
      await _registerDarwinCategory(kTodoDarwinCategoryId, {
        kTodoCompleteActionId: texts.complete,
        todoNotificationActionId(10): texts.snooze,
      });
    }
    _initialized = true;
  }

  Future<void> _registerDarwinCategory(
    String id,
    Map<String, String> actions,
  ) => todoNotificationsChannel.invokeMethod<void>('registerTodoCategory', {
    'id': id,
    'actions': [
      for (final entry in actions.entries)
        {'id': entry.key, 'title': entry.value},
    ],
  });

  Future<NotificationDetails> notificationDetailsFor(
    TodoNotificationRequest request,
  ) async {
    final label = request.habitAction?.label;
    if (label != null &&
        !_background &&
        (AppPlatform.isIOS || AppPlatform.isMacOS)) {
      final category = _habitCategory(label);
      if (!_registeredHabitCategories.contains(category)) {
        await _registerDarwinCategory(category, {
          kTodoHabitCheckInActionId: label,
        });
        _registeredHabitCategories.add(category);
      }
    }
    return todoNotificationDetails(
      texts: texts,
      snoozeMinutes: request.snoozeMinutes,
      hideOnLockScreen: request.hideOnLockScreen,
      actions: request.hasTodoActions,
      habitActionLabel: label,
      payload: request.payload,
    );
  }

  @override
  Future<TodoNotificationEvent?> takeLaunchEvent() async {
    try {
      final details = await plugin.getNotificationAppLaunchDetails();
      final response = details?.notificationResponse;
      if (details == null || !details.didNotificationLaunchApp) return null;
      return TodoNotificationEvent.fromResponse(
        actionId: response?.actionId,
        payload: response?.payload,
      );
    } catch (error) {
      debugPrint('todo reminders: launch details failed: $error');
      return null;
    }
  }

  AndroidFlutterLocalNotificationsPlugin? get _android => plugin
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >();

  IOSFlutterLocalNotificationsPlugin? get _ios => plugin
      .resolvePlatformSpecificImplementation<
        IOSFlutterLocalNotificationsPlugin
      >();

  @override
  Future<bool> notificationsEnabled() async {
    try {
      if (AppPlatform.isAndroid) {
        return await todoNotificationsChannel.invokeMethod<bool>(
              'notificationsEnabled',
            ) ??
            false;
      }
      if (AppPlatform.isIOS) {
        final options = await _ios?.checkPermissions();
        return options?.isEnabled ?? false;
      }
      return true;
    } catch (error) {
      debugPrint('todo reminders: permission check failed: $error');
      return false;
    }
  }

  @override
  Future<bool> requestPermission() async {
    try {
      if (AppPlatform.isAndroid) {
        await _android?.requestNotificationsPermission();
        return await notificationsEnabled();
      }
      if (AppPlatform.isIOS) {
        return await _ios?.requestPermissions(alert: true, sound: true) ??
            false;
      }
      return true;
    } catch (error) {
      debugPrint('todo reminders: permission request failed: $error');
      return false;
    }
  }

  @override
  Future<bool> exactAlarmsAllowed() async {
    try {
      if (AppPlatform.isAndroid) {
        return await todoNotificationsChannel.invokeMethod<bool>(
              'canScheduleExactAlarms',
            ) ??
            false;
      }
      return true;
    } catch (error) {
      return false;
    }
  }

  @override
  Future<Map<int, String>> pending() async {
    if (AppPlatform.isAndroid) {
      final entries = await todoNotificationsChannel
          .invokeListMethod<Map<dynamic, dynamic>>('getPendingReminders');
      return <int, String>{
        for (final entry in entries ?? const <Map<dynamic, dynamic>>[])
          if (entry['id'] is int && entry['payload'] is String)
            if (isScheduledTodoPayload(entry['payload'] as String))
              entry['id'] as int: entry['payload'] as String,
      };
    }
    final requests = await plugin.pendingNotificationRequests();
    return <int, String>{
      for (final request in requests)
        if (request.payload case final payload?)
          if (isScheduledTodoPayload(payload)) request.id: payload,
    };
  }

  @override
  Future<void> schedule(TodoNotificationRequest request) async {
    if (AppPlatform.isAndroid) {
      await _scheduleAndroidNative(request);
      return;
    }

    final details = await notificationDetailsFor(request);
    // 规划器已用本地日期计算出绝对时刻。传 UTC 可防止平台在夏令时回拨
    // 的重叠时段重新解释本地时刻。
    final fireAt = tz.TZDateTime.from(request.reminder.fireAt, tz.UTC);
    Future<void> scheduleWithMode(bool? exact) => plugin.zonedSchedule(
      id: request.id,
      title: request.reminder.title,
      body: request.body,
      scheduledDate: fireAt,
      notificationDetails: details,
      androidScheduleMode: exact == true
          ? AndroidScheduleMode.exactAllowWhileIdle
          : AndroidScheduleMode.inexactAllowWhileIdle,
      payload: request.payloadForAlarmMode(exact),
    );

    final exact = request.androidExact;
    try {
      await scheduleWithMode(exact);
    } on PlatformException catch (error) {
      // 权限可能在检查后、AlarmManager 接到闹钟前被收回。
      if (exact != true ||
          (error.code != 'exact_alarms_not_permitted' &&
              await exactAlarmsAllowed())) {
        rethrow;
      }
      await scheduleWithMode(false);
    }
  }

  @override
  Future<void> cancel(int id) {
    if (AppPlatform.isAndroid) {
      return todoNotificationsChannel.invokeMethod<void>(
        'cancelReminder',
        <String, Object?>{'id': id},
      );
    }
    return plugin.cancel(id: id);
  }
}
