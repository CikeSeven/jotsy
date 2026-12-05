part of 'todo_notification_actions.dart';

/// 普通待办在后台补排也受同一个系统上限约束。没有空位时，优先释放最远的
/// 打卡通知；若队列全被普通待办与摘要占满，再释放比本次请求更远的提醒，
/// 并在用户主动请求“稍后提醒”时兜底腾出最远名额，免得延后提醒悄悄丢失。
Future<void> scheduleBackgroundOrdinaryTodo({
  required TodoNotificationGateway gateway,
  required TodoNotificationRequest request,
  required Map<int, String> pending,
  required int limit,
}) async {
  if (limit <= 0) return;
  if (pending[request.id] == request.payload) return;
  final replacing = isScheduledTodoPayload(pending[request.id] ?? '');
  if (!replacing && pending.length >= limit) {
    final victim = _pickBackgroundEvictionId(
      pending: pending,
      request: request,
    );
    if (victim == null) return;
    await gateway.cancel(victim);
    pending.remove(victim);
  }
  await gateway.schedule(request);
  pending[request.id] = request.payload;
}

int? _pickBackgroundEvictionId({
  required Map<int, String> pending,
  required TodoNotificationRequest request,
}) {
  final requestTime = request.reminder.fireAt.millisecondsSinceEpoch;
  int? pickLatest(bool Function(MapEntry<int, String> entry, int time) accept) {
    int? bestId;
    var bestTime = -1;
    for (final entry in pending.entries) {
      final time = _pendingFireAtMillis(entry.value);
      if (!accept(entry, time)) continue;
      if (bestId == null ||
          time > bestTime ||
          (time == bestTime && entry.key > bestId)) {
        bestId = entry.key;
        bestTime = time;
      }
    }
    return bestId;
  }

  bool isHabit(MapEntry<int, String> entry) =>
      entry.value.startsWith(kTodoHabitPayloadPrefix);
  bool isDigest(MapEntry<int, String> entry) {
    final decoded = decodeTodoReminderPayload(entry.value, includeHabits: true);
    return decoded != null && !decoded.habit && decoded.todoId.isEmpty;
  }

  // 1. 优先让出最远的打卡通知（打卡本来只占余量）。
  final habitVictim = pickLatest((entry, _) => isHabit(entry));
  if (habitVictim != null) return habitVictim;

  // 2. 其次让出比本次请求更远的非摘要普通提醒。
  final laterOrdinary = pickLatest(
    (entry, time) => !isDigest(entry) && time > requestTime,
  );
  if (laterOrdinary != null) return laterOrdinary;

  if (!request.reminder.snooze) return null;

  // 3. 用户主动请求的稍后提醒：若无更远的普通提醒，再让出更远的摘要或最远条目。
  final laterDigest = pickLatest(
    (entry, time) => isDigest(entry) && time > requestTime,
  );
  if (laterDigest != null) return laterDigest;

  return pickLatest((entry, _) => !isDigest(entry)) ??
      pickLatest((_, _) => true);
}

int _pendingFireAtMillis(String payload) {
  final exact = decodeTodoNotificationExtras(payload)?.fireAt;
  if (exact != null) return exact;
  final decoded = decodeTodoReminderPayload(payload, includeHabits: true);
  final day = decoded == null ? null : parseAnniversaryDate(decoded.occurrence);
  return day?.millisecondsSinceEpoch ?? 0;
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
