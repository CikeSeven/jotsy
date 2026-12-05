part of 'todo_notification_gateway_plugin.dart';

/// 打开系统里本应用的通知设置（权限被拒后从设置页跳过去）；平台不支持或
/// 打不开时返回 false。
Future<bool> openTodoNotificationSettings() =>
    _invokeSettingsMethod('openNotificationSettings', defaultValue: false);

/// 打开系统里本应用的“闹钟和提醒”权限页（Android 12+）。
Future<bool> requestTodoExactAlarmPermission() =>
    _invokeSettingsMethod('requestExactAlarmsPermission', defaultValue: false);

/// 系统是否已对本应用关闭电池优化（忽略后台限制）；非 Android 平台恒为 true。
Future<bool> isIgnoringTodoBatteryOptimizations() async {
  if (!AppPlatform.isAndroid) return true;
  return _invokeSettingsMethod(
    'isIgnoringBatteryOptimizations',
    defaultValue: true,
  );
}

/// 引导用户关闭对本应用的电池优化（Android 6+）；支持时弹出系统弹窗或跳转设置页。
Future<bool> requestIgnoreTodoBatteryOptimizations() async {
  if (!AppPlatform.isAndroid) return true;
  return _invokeSettingsMethod(
    'requestIgnoreBatteryOptimizations',
    defaultValue: false,
  );
}

/// 尽量直达厂商“自启动 / 后台运行管理”设置页，不支持时回落到系统应用详情页。
Future<bool> openTodoAutoStartSettings() =>
    _invokeSettingsMethod('openAutoStartSettings', defaultValue: false);

Future<bool> _invokeSettingsMethod(
  String method, {
  required bool defaultValue,
}) async {
  try {
    return await todoNotificationsChannel.invokeMethod<bool>(method) ??
        defaultValue;
  } on MissingPluginException {
    return defaultValue;
  } on PlatformException {
    return defaultValue;
  }
}

/// 一条待办通知在各平台上的外观：渠道、优先级、锁屏可见性与两个按钮。
/// iOS / 桌面排提醒与后台排“稍后提醒”共用，保证外观一致。每日摘要不对应
/// 某条待办，不带按钮（[actions] 为 false）。
NotificationDetails todoNotificationDetails({
  required TodoNotificationTexts texts,
  required int snoozeMinutes,
  required bool hideOnLockScreen,
  bool actions = true,
  String? habitActionLabel,
  String? payload,
}) {
  String windowsActionArgs(String actionId) => payload == null
      ? actionId
      : encodeTodoWindowsActionArguments(actionId: actionId, payload: payload);
  final darwin = DarwinNotificationDetails(
    categoryIdentifier: habitActionLabel != null
        ? _habitCategory(habitActionLabel)
        : actions
        ? kTodoDarwinCategoryId
        : null,
  );
  return NotificationDetails(
    android: AndroidNotificationDetails(
      kTodoNotificationChannelId,
      texts.channelName,
      channelDescription: texts.channelDescription,
      icon: 'ic_stat_todo',
      importance: Importance.high,
      priority: Priority.high,
      category: AndroidNotificationCategory.reminder,
      visibility: hideOnLockScreen
          ? NotificationVisibility.private
          : NotificationVisibility.public,
      actions: <AndroidNotificationAction>[
        if (habitActionLabel != null)
          AndroidNotificationAction(
            kTodoHabitCheckInActionId,
            habitActionLabel,
          ),
        if (actions) ...<AndroidNotificationAction>[
          AndroidNotificationAction(kTodoCompleteActionId, texts.complete),
          AndroidNotificationAction(
            todoNotificationActionId(snoozeMinutes),
            texts.snooze,
          ),
        ],
      ],
    ),
    iOS: darwin,
    macOS: darwin,
    linux: LinuxNotificationDetails(
      actions: <LinuxNotificationAction>[
        if (habitActionLabel != null)
          LinuxNotificationAction(
            key: kTodoHabitCheckInActionId,
            label: habitActionLabel,
          ),
        if (actions) ...<LinuxNotificationAction>[
          LinuxNotificationAction(
            key: kTodoCompleteActionId,
            label: texts.complete,
          ),
          LinuxNotificationAction(
            key: todoNotificationActionId(snoozeMinutes),
            label: texts.snooze,
          ),
        ],
      ],
    ),
    windows: WindowsNotificationDetails(
      actions: <WindowsAction>[
        if (habitActionLabel != null)
          WindowsAction(
            content: habitActionLabel,
            arguments: windowsActionArgs(kTodoHabitCheckInActionId),
          ),
        if (actions) ...<WindowsAction>[
          WindowsAction(
            content: texts.complete,
            arguments: windowsActionArgs(kTodoCompleteActionId),
          ),
          WindowsAction(
            content: texts.snooze,
            arguments: windowsActionArgs(
              todoNotificationActionId(snoozeMinutes),
            ),
          ),
        ],
      ],
    ),
  );
}

/// iOS / macOS 的通知分类（按钮在分类里预先登记）。“稍后提醒”的时长按默认
/// 10 分钟登记；分类在初始化时定下，之后改设置的时长只影响 Android 与桌面。
const String kTodoDarwinCategoryId = 'todo_reminder';

String _habitCategory(String label) =>
    'todo_habit_${sha256.convert(utf8.encode(label))}';
