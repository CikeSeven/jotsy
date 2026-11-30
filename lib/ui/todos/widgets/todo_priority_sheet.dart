import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../../core/database/app_database.dart';
import 'todo_labels.dart';
import 'todo_sheet.dart';

/// 选优先级（侧滑设为更改优先级时使用）：按高 / 中 / 低 / 无排，旗子配色经
/// `TodoPriorityColors`（不跟随主题色）。关闭面板不改动时为 null。
Future<TodoPriority?> showTodoPrioritySheet(
  BuildContext context, {
  required TodoPriority current,
}) {
  return showTodoSheet<TodoPriority>(
    context: context,
    builder: (BuildContext sheetContext) {
      final l10n = sheetContext.l10n;
      final scheme = Theme.of(sheetContext).colorScheme;
      return TodoSheetBody(
        title: l10n.todoFieldPriority,
        children: <Widget>[
          for (final priority in TodoPriority.values.reversed)
            TodoSheetOption(
              icon: FontAwesomeIcons.solidFlag,
              iconColor:
                  TodoLabels.priorityColor(scheme, priority) ??
                  scheme.onSurfaceVariant,
              label: TodoLabels.priority(l10n, priority),
              selected: priority == current,
              onTap: () => Navigator.of(sheetContext).pop(priority),
            ),
        ],
      );
    },
  );
}
