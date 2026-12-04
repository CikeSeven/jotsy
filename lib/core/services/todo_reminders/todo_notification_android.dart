part of 'todo_notification_gateway_plugin.dart';

/// Android 的原生通知回调、迁移与闹钟桥接。投递和重启恢复由原生端负责。
extension on PluginTodoNotificationGateway {
  Future<Object?> _handleAndroidChannelCall(MethodCall call) async {
    if (call.method == 'onNotificationAction') {
      final args = call.arguments as Map<dynamic, dynamic>?;
      final event = TodoNotificationEvent.fromResponse(
        actionId: args?['actionId'] as String?,
        payload: args?['payload'] as String?,
      );
      final onEvent = _onEvent;
      if (event == null || onEvent == null) return false;
      onEvent(event);
      return true;
    }
    return null;
  }

  /// 清理旧版本留在 `flutter_local_notifications` 队列里的待办闹钟，防止升级后重复响铃。
  Future<void> _cancelLegacyAndroidPluginReminders() async {
    try {
      final legacy = await plugin.pendingNotificationRequests();
      for (final request in legacy) {
        if (request.payload?.startsWith(kTodoReminderPayloadPrefix) ?? false) {
          await plugin.cancel(id: request.id);
        }
      }
    } catch (error) {
      debugPrint('todo reminders: legacy cleanup skipped: $error');
    }
  }

  Future<void> _scheduleAndroidNative(TodoNotificationRequest request) async {
    final localFireAt = request.reminder.fireAt.toLocal();
    Future<void> invokeWithMode(bool exact) => todoNotificationsChannel
        .invokeMethod<void>('scheduleReminder', <String, Object?>{
          'id': request.id,
          'todoId': request.reminder.todoId,
          'occurrence': formatAnniversaryDate(request.reminder.occurrence),
          'title': request.reminder.title,
          'body': request.body,
          'payload': request.payloadForAlarmMode(exact),
          'fireAtMillis': localFireAt.millisecondsSinceEpoch,
          'localYear': localFireAt.year,
          'localMonth': localFireAt.month,
          'localDay': localFireAt.day,
          'localHour': localFireAt.hour,
          'localMinute': localFireAt.minute,
          'snoozeMinutes': request.snoozeMinutes,
          'hideOnLockScreen': request.hideOnLockScreen,
          'exact': exact,
          'channelName': texts.channelName,
          'channelDescription': texts.channelDescription,
          'completeLabel': texts.complete,
          'snoozeLabel': texts.snooze,
          'actions': request.hasTodoActions || request.habitAction != null,
          if (request.habitAction case final action?)
            'habitActionLabel': action.label,
        });

    final exact = request.androidExact ?? true;
    try {
      await invokeWithMode(exact);
    } on PlatformException catch (error) {
      if (!exact ||
          (error.code != 'exact_alarms_not_permitted' &&
              await exactAlarmsAllowed())) {
        rethrow;
      }
      await invokeWithMode(false);
    }
  }
}
