part of 'todo_notification_actions.dart';

/// 普通待办在后台补排也受同一个系统上限约束。没有空位时，优先释放
/// 最远的打卡通知，免得系统自行挤掉下一条即将投递的提醒。
Future<void> scheduleBackgroundOrdinaryTodo({
  required TodoNotificationGateway gateway,
  required TodoNotificationRequest request,
  required Map<int, String> pending,
  required int limit,
}) async {
  if (pending[request.id] == request.payload) return;
  final replacing = isScheduledTodoPayload(pending[request.id] ?? '');
  if (!replacing && pending.length >= limit) {
    MapEntry<int, String>? latest;
    var latestTime = -1;
    for (final entry in pending.entries) {
      if (!entry.value.startsWith(kTodoHabitPayloadPrefix)) continue;
      final time = decodeTodoNotificationExtras(entry.value)?.habitFireAt ?? 0;
      if (time > latestTime) {
        latest = entry;
        latestTime = time;
      }
    }
    if (latest == null) return;
    await gateway.cancel(latest.key);
    pending.remove(latest.key);
  }
  await gateway.schedule(request);
  pending[request.id] = request.payload;
}

/// 后台排“稍后提醒”：主 isolate 不在，没人按库里的 `snoozed_until` 重排。
Future<void> _scheduleSnooze(
  AppDatabase database,
  PluginTodoNotificationGateway gateway,
  AppLocalizations l10n,
  TodoNotificationEvent event,
  TodoNotificationExtras? extras,
) async {
  final row = await database.getTodo(event.todoId);
  if (row == null) return;
  final reminder = planTodoReminders(
    todos: [row],
    now: DateTime.now(),
  ).where((reminder) => reminder.snooze).firstOrNull;
  if (reminder == null) return;

  final request = TodoNotificationRequest(
    reminder: reminder,
    body: l10n.todoNotificationSnoozedBody,
    languageCode: l10n.localeName,
    snoozeMinutes: event.snoozeMinutes,
    hideOnLockScreen: extras?.hide ?? false,
    androidExact: AppPlatform.isAndroid
        ? await gateway.exactAlarmsAllowed()
        : null,
  );
  await scheduleBackgroundOrdinaryTodo(
    gateway: gateway,
    request: request,
    pending: await gateway.pending(),
    limit: AppPlatform.isIOS ? 60 : 200,
  );
}

/// 后台完成重复待办后立刻为其下一次排好提醒，避免用户不打开应用时漏掉后续周期。
Future<void> _rescheduleRepeatingTodo(
  AppDatabase database,
  PluginTodoNotificationGateway gateway,
  String todoId,
  TodoNotificationExtras? extras,
) async {
  final row = await database.getTodo(todoId);
  if (row == null || row.completedAt != null) return;
  final settingsService = await SettingsService.create();
  if (!AppFeatures.decode(settingsService.appFeaturesRawNotifier.value).todos) {
    return;
  }
  final todoSettings = decodeTodoReminderPrefs(
    settingsService.todoSettingsRawNotifier.value,
  );
  final l10n = lookupAppLocalizations(
    _notificationLocale(
      settingsService.appLocaleCode.isNotEmpty
          ? settingsService.appLocaleCode
          : extras?.languageCode,
    ),
  );
  await initializeDateFormatting(l10n.localeName);
  final pending = await gateway.pending();
  final exact = AppPlatform.isAndroid
      ? await gateway.exactAlarmsAllowed()
      : null;
  final now = DateTime.now();
  final limit = AppPlatform.isIOS ? 60 : 200;
  final planned = planTodoReminders(
    todos: [row],
    now: now,
    limit: limit,
    pendingIds: pending.keys.toSet(),
  );
  for (final reminder in planned) {
    if (!reminder.fireAt.isAfter(now)) continue;
    final body = formatTodoReminderNotificationBody(l10n, reminder);
    final request = TodoNotificationRequest(
      reminder: reminder,
      body: body,
      languageCode: l10n.localeName,
      snoozeMinutes: todoSettings.snoozeMinutes,
      hideOnLockScreen: todoSettings.hideContentOnLockScreen,
      androidExact: exact,
    );
    await scheduleBackgroundOrdinaryTodo(
      gateway: gateway,
      request: request,
      pending: pending,
      limit: limit,
    );
  }
}
