import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../models/todo_settings.dart';
import 'todo_sheet.dart';

/// 设置里“左滑 / 右滑操作”的选项说法。
String todoSwipeActionLabel(AppLocalizations l10n, TodoSwipeAction action) =>
    switch (action) {
      TodoSwipeAction.complete => l10n.todoSwipeActionComplete,
      TodoSwipeAction.reschedule => l10n.todoReschedule,
      TodoSwipeAction.moveToList => l10n.todoSwipeActionMoveToList,
      TodoSwipeAction.priority => l10n.todoSwipeActionPriority,
      TodoSwipeAction.delete => l10n.commonDelete,
      TodoSwipeAction.none => l10n.todoSwipeActionNone,
    };

/// 选某个方向侧滑一行待办做什么（完成 / 恢复、改期、移到清单、更改优先级、
/// 删除、无操作）；关掉面板时为 null。
Future<TodoSwipeAction?> showTodoSwipeActionSheet(
  BuildContext context, {
  required String title,
  required TodoSwipeAction current,
}) {
  return showTodoSheet<TodoSwipeAction>(
    context: context,
    builder: (BuildContext sheetContext) {
      final l10n = sheetContext.l10n;
      return TodoSheetBody(
        title: title,
        children: <Widget>[
          for (final action in TodoSwipeAction.values)
            TodoSheetOption(
              icon: switch (action) {
                TodoSwipeAction.complete => FontAwesomeIcons.check,
                TodoSwipeAction.reschedule => FontAwesomeIcons.calendarDay,
                TodoSwipeAction.moveToList => FontAwesomeIcons.folderOpen,
                TodoSwipeAction.priority => FontAwesomeIcons.flag,
                TodoSwipeAction.delete => FontAwesomeIcons.trashCan,
                TodoSwipeAction.none => FontAwesomeIcons.ban,
              },
              label: todoSwipeActionLabel(l10n, action),
              selected: action == current,
              onTap: () => Navigator.of(sheetContext).pop(action),
            ),
        ],
      );
    },
  );
}
