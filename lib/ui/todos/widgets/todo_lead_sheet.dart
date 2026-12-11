import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../../app/theme/app_spacing.dart';
import '../../../core/database/app_database.dart';
import 'todo_labels.dart';
import 'todo_sheet.dart';

/// 选显示时机的结果。
@immutable
class TodoLeadChoice {
  const TodoLeadChoice(this.lead);

  final TodoLead lead;
}

/// 选一条待办从哪天起出现在“接下来”（[TodoLead.choices]）：当前生效的
/// [current] 打勾，与默认 [defaultLead] 相同的一项名称后写“默认”。给出截止日
/// [due] 时各项第二行写出按它算的显示日（已经到了写“现在就显示”）；设置里
/// 选重复待办的默认时不给。[title] / [hint] 缺省为详情里的说法。关掉面板不
/// 选时为 null。
Future<TodoLeadChoice?> showTodoLeadSheet(
  BuildContext context, {
  required TodoLead current,
  required TodoLead defaultLead,
  required DateTime today,
  DateTime? due,
  String? title,
  String? hint,
}) {
  return showTodoSheet<TodoLeadChoice>(
    context: context,
    builder: (BuildContext sheetContext) {
      final l10n = sheetContext.l10n;
      final theme = Theme.of(sheetContext);
      String? preview(TodoLead lead) {
        if (due == null) return null;
        final from = TodoLead.showsFrom(due, lead);
        return from == null || !from.isAfter(today)
            ? l10n.todoLeadShowingNow
            : l10n.todoLeadShowsFrom(TodoLabels.relativeDay(l10n, from, today));
      }

      return TodoSheetBody(
        title: title ?? l10n.todoLeadSheetTitle,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.l,
              0,
              AppSpacing.l,
              AppSpacing.s,
            ),
            child: Text(
              hint ?? l10n.todoLeadSheetHint,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          for (final lead in TodoLead.choices)
            TodoSheetOption(
              icon: switch (lead.daysBefore) {
                null => FontAwesomeIcons.bolt,
                0 => FontAwesomeIcons.calendarDay,
                _ => FontAwesomeIcons.hourglassHalf,
              },
              label: lead == defaultLead
                  ? l10n.todoLeadDefault(TodoLabels.lead(l10n, lead))
                  : TodoLabels.lead(l10n, lead),
              detail: preview(lead),
              selected: lead == current,
              onTap: () => Navigator.of(sheetContext).pop(TodoLeadChoice(lead)),
            ),
        ],
      );
    },
  );
}
