import 'package:flutter/material.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../../core/database/app_database.dart';
import '../../widgets/app_modal/app_dialog.dart';
import '../../widgets/text_selection_menu/app_text_context_menu.dart';
import '../viewmodels/todo_habit_draft.dart';

/// 记一个自定义的量（计量为单位量，计时为分钟）：输入框后缀是单位，点
/// “记录”返回数值，取消或不是正数时为 null。
Future<double?> showTodoHabitAmountDialog(
  BuildContext context,
  TodoHabit habit,
) {
  return showAppDialog<double>(
    context: context,
    builder: (BuildContext dialogContext) => _AmountDialog(habit: habit),
  );
}

class _AmountDialog extends StatefulWidget {
  const _AmountDialog({required this.habit});

  final TodoHabit habit;

  @override
  State<_AmountDialog> createState() => _AmountDialogState();
}

class _AmountDialogState extends State<_AmountDialog> {
  final TextEditingController _text = TextEditingController();

  @override
  void initState() {
    super.initState();
    _text.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  double? get _value {
    final value = TodoHabitDraft.parseNumber(_text.text);
    if (value == null || value <= 0 || value > TodoHabitRules.maxValue) {
      return null;
    }
    return value;
  }

  void _submit() {
    final value = _value;
    if (value != null) Navigator.of(context).pop(value);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final habit = widget.habit;
    return AlertDialog(
      title: Text(l10n.todoHabitLogCustomTitle),
      content: TextField(
        controller: _text,
        autofocus: true,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        textInputAction: TextInputAction.done,
        onSubmitted: (_) => _submit(),
        contextMenuBuilder: appTextContextMenuBuilder,
        decoration: InputDecoration(
          hintText: l10n.todoHabitGoalHint,
          suffixText: habit.kind == TodoHabitKind.duration
              ? l10n.todoHabitMinutesUnit
              : habit.unit.isEmpty
              ? null
              : habit.unit,
        ),
      ),
      actions: <Widget>[
        TextButton(
          style: TextButton.styleFrom(foregroundColor: scheme.onSurfaceVariant),
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.commonCancel),
        ),
        TextButton(
          onPressed: _value == null ? null : _submit,
          child: Text(l10n.todoHabitLogAction),
        ),
      ],
    );
  }
}
