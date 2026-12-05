import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../../core/database/app_database.dart';
import '../../../core/services/app_service.dart';
import '../../../core/services/editing_session_registry.dart';
import '../../widgets/app_modal/app_dialog.dart';
import '../providers/todo_providers.dart';
import '../viewmodels/todo_habit_board.dart';
import '../widgets/todo_habit_amount_dialog.dart';
import '../widgets/todo_habit_editor_sheet.dart';
import 'todo_actions.dart';
import 'todo_reminder_permission.dart';

/// 打卡的写入流程：记一次、请休息、删/恢复记录、新建 / 编辑、结束 / 恢复与删除。
///
/// 输入：界面上的打卡与操作；输出：写库。记一笔、请休息与删/恢复单条记录静默落库
/// 并给触觉反馈（不弹提示条，详情里删掉的记录原地变成“恢复”按钮直至关闭详情）；
/// 结束或删除整个打卡保留带“撤销”的提示（[showTodoUndoHint]）。“今天”只经
/// [todoTodayProvider]；能不能补记、能不能休息只经 [TodoHabitRules] /
/// [TodoHabitProgress] 判断，界面不自己算。

/// 记一次 [value]（打勾为 1，数值为量，计时为分钟），算在 [day]（null 为
/// 今天）。静默写库不弹提示；这次让今天（或本周）达到目标时给一次中等触觉，
/// 其余轻触觉。
Future<void> logTodoHabit(
  WidgetRef ref,
  TodoHabitEntry entry,
  double value, {
  DateTime? day,
}) async {
  if (!value.isFinite || value <= 0) return;
  final database = ref.read(appDatabaseProvider);
  final today = ref.read(todoTodayProvider);
  final target = day ?? today;
  if (!TodoHabitRules.canLogOn(target, today)) return;
  // 这一笔让今天（按周时本周）刚好达到目标：给一次更重的触觉。补记到
  // 别的日子 / 别的周不算。
  final current = entry.progress.current;
  final sameSpan = entry.habit.period == TodoHabitPeriod.week
      ? TodoHabitRules.dayIndex(TodoHabitRules.weekStart(target)) ==
            TodoHabitRules.dayIndex(TodoHabitRules.weekStart(today))
      : TodoHabitRules.dayIndex(target) == TodoHabitRules.dayIndex(today);
  final reaching =
      entry.habit.atLeast &&
      sameSpan &&
      !entry.progress.dayTotal(target).rest &&
      !current.reached &&
      current.value + value >= current.goal;
  final id = await database.addTodoCheckin(
    TodoCheckinInput(todoId: entry.id, day: target, value: value),
  );
  if (id == null) return;
  unawaited(
    reaching ? HapticFeedback.mediumImpact() : HapticFeedback.selectionClick(),
  );
}

/// 卡片上的“＋”：打勾记一次，有快捷加量的记第一个，都没有时弹框输入。
Future<void> quickLogTodoHabit(
  BuildContext context,
  WidgetRef ref,
  TodoHabitEntry entry,
) async {
  final value =
      entry.habit.quickLogValue ??
      await showTodoHabitAmountDialog(context, entry.habit);
  if (value == null) return;
  await logTodoHabit(ref, entry, value);
}

/// 今日打卡的打勾胶囊点按切换：未打卡时记一次，已打卡时撤销今天最后一笔普通
/// 记录（均静默落库不弹提示）；请了休息日时不做破坏性改动。
Future<void> toggleCheckTodoHabit(WidgetRef ref, TodoHabitEntry entry) async {
  if (entry.restToday) return;
  if (!entry.settledToday) {
    await logTodoHabit(ref, entry, 1);
    return;
  }
  TodoCheckinRow? latestLog;
  for (final log in entry.todayLogs.reversed) {
    if (TodoCheckinKind.of(log.kind) == TodoCheckinKind.log) {
      latestLog = log;
      break;
    }
  }
  if (latestLog == null) return;
  await deleteTodoHabitLog(ref, latestLog.checkinId);
}

/// 弹框输入一个量再记（详情里的“自定义”），算在 [day]。
Future<void> logTodoHabitCustom(
  BuildContext context,
  WidgetRef ref,
  TodoHabitEntry entry, {
  DateTime? day,
}) async {
  final value = await showTodoHabitAmountDialog(context, entry.habit);
  if (value == null) return;
  await logTodoHabit(ref, entry, value, day: day);
}

/// [day] 请休息（不打断连续、每月有名额）；静默落库，不能请时什么都不做。
Future<void> restTodoHabit(
  WidgetRef ref,
  TodoHabitEntry entry,
  DateTime day,
) async {
  if (!entry.progress.canRestOn(day)) return;
  final database = ref.read(appDatabaseProvider);
  final id = await database.addTodoCheckin(
    TodoCheckinInput(todoId: entry.id, day: day, kind: TodoCheckinKind.rest),
  );
  if (id == null) return;
  unawaited(HapticFeedback.selectionClick());
}

/// 静默删一条记录并返回被删行（供详情面板原地转为“恢复”按钮）。
Future<TodoCheckinRow?> deleteTodoHabitLog(
  WidgetRef ref,
  String checkinId,
) async {
  final database = ref.read(appDatabaseProvider);
  final row = await database.deleteTodoCheckin(checkinId);
  if (row == null) return null;
  unawaited(HapticFeedback.selectionClick());
  return row;
}

/// 静默恢复刚才在详情里删掉的一条记录。
Future<void> restoreTodoHabitLog(WidgetRef ref, TodoCheckinRow row) async {
  final database = ref.read(appDatabaseProvider);
  await database.restoreTodoCheckins(<TodoCheckinRow>[row]);
  unawaited(HapticFeedback.selectionClick());
}

/// 新建打卡：弹出编辑面板，保存后写库，返回新打卡的业务 id。
Future<String?> createTodoHabitFlow(
  BuildContext context,
  WidgetRef ref, {
  String? initialTitle,
}) => createTodoHabitFlowWithContext(context, initialTitle: initialTitle);

/// 同 [createTodoHabitFlow]，供不持有 [WidgetRef] 的快速新建面板切入打卡编辑时使用。
Future<String?> createTodoHabitFlowWithContext(
  BuildContext context, {
  String? initialTitle,
}) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final database = container.read(appDatabaseProvider);
  final result = await showTodoHabitEditorSheet(
    context,
    initialTitle: initialTitle,
    onReminderAdded: (BuildContext sheet) =>
        unawaited(ensureTodoReminderPermissionWithContainer(sheet, container)),
  );
  if (result == null) return null;
  return database.createTodoHabit(
    TodoHabitInput(title: result.title, habit: result.habit),
  );
}

/// 编辑打卡：标题与配置各写各的列，没变的不写。
///
/// 面板握着打开时的配置副本并在保存时整份写回 `todos.habit`，期间登记为
/// 局域网同步阻塞者直到保存完成或取消，避免覆盖同步进来的改动。
Future<void> editTodoHabitFlow(
  BuildContext context,
  WidgetRef ref,
  TodoHabitEntry entry,
) async {
  final database = ref.read(appDatabaseProvider);
  final lease = EditingSessionRegistry.instance.beginEditing('todo-habit-edit');
  try {
    final result = await showTodoHabitEditorSheet(
      context,
      initialTitle: entry.row.title,
      initial: entry.habit,
      onReminderAdded: (sheet) =>
          unawaited(ensureTodoReminderPermission(sheet, ref)),
    );
    if (result == null) return;
    if (result.title != entry.row.title) {
      await database.setTodoTitle(entry.id, result.title);
    }
    if (result.habit != entry.habit) {
      await database.setTodoHabit(entry.id, result.habit);
    }
  } finally {
    lease.end();
  }
}

/// 结束 / 恢复打卡，可撤销。结束后不再出现在今天，记录都保留。
Future<void> setTodoHabitEndedWithUndo(
  BuildContext context,
  WidgetRef ref,
  TodoHabitEntry entry, {
  required bool ended,
}) async {
  final database = ref.read(appDatabaseProvider);
  await database.setTodoHabitEnded(entry.id, ended: ended);
  if (!context.mounted || !ended) return;
  if (await showTodoUndoHint(context, context.l10n.todoHabitEndedNotice)) {
    await database.setTodoHabitEnded(entry.id, ended: false);
  }
}

/// 删除打卡前的确认框：写明会一起删掉几天的记录，右侧 `error`“删除”。
Future<bool> confirmDeleteTodoHabit(
  BuildContext context,
  TodoHabitEntry entry,
) async {
  final days = entry.progress.activeDays;
  final confirmed = await showAppDialog<bool>(
    context: context,
    builder: (BuildContext dialogContext) {
      final l10n = dialogContext.l10n;
      final scheme = Theme.of(dialogContext).colorScheme;
      return AlertDialog(
        title: Text(l10n.todoHabitDeleteTitle),
        content: days == 0 ? null : Text(l10n.todoHabitDeleteBody(days)),
        actions: <Widget>[
          TextButton(
            style: TextButton.styleFrom(
              foregroundColor: scheme.onSurfaceVariant,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.commonCancel),
          ),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: scheme.error),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(l10n.commonDelete),
          ),
        ],
      );
    },
  );
  return confirmed == true;
}

/// 删掉打卡与它的记录，在 [context]（打开详情的那一页）弹可撤销提示，撤销
/// 时连同记录带回。
Future<void> deleteTodoHabitWithUndo(
  BuildContext context,
  AppDatabase database,
  String todoId,
) async {
  final deletion = await database.deleteTodoHabit(todoId);
  if (deletion == null || !context.mounted) return;
  if (await showTodoUndoHint(context, context.l10n.todoHabitDeletedNotice)) {
    await database.restoreTodoHabit(deletion);
  }
}
