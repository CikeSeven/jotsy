import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../../app/theme/app_spacing.dart';
import '../../../core/database/app_database.dart';
import '../../../core/services/app_platform.dart';
import '../../widgets/accent_icon_grid.dart';
import '../../widgets/color_palette_families.dart';
import '../../widgets/color_swatch_button.dart';
import '../../widgets/text_selection_menu/app_text_context_menu.dart';
import '../viewmodels/todo_habit_draft.dart';
import '../../../core/services/todo_reminders/todo_habit_format.dart';
import '../viewmodels/todo_habit_style.dart';
import '../viewmodels/todo_list_style.dart';
import 'todo_habit_editor_fields.dart';
import 'todo_habit_reminder_fields.dart';
import 'todo_sheet.dart';

/// 编辑面板交出的结果：名字与配置。
@immutable
class TodoHabitEditResult {
  const TodoHabitEditResult({required this.title, required this.habit});

  final String title;
  final TodoHabit habit;
}

/// 新建 / 编辑打卡：名字、方式（打勾 / 计量 / 计时）、目标（按天 / 按周、
/// 至少 / 至多）、打卡日、提醒、快捷加量、颜色与图标。新建时顶上有几个起手模板。
/// 点“保存”返回结果，关闭为 null；草稿只在面板内存里。
Future<TodoHabitEditResult?> showTodoHabitEditorSheet(
  BuildContext context, {
  String? initialTitle,
  TodoHabit? initial,
  ValueChanged<BuildContext>? onReminderAdded,
}) {
  return showTodoSheet<TodoHabitEditResult>(
    context: context,
    builder: (BuildContext sheetContext) => _HabitEditorSheet(
      initialTitle: initialTitle,
      initial: initial,
      onReminderAdded: onReminderAdded,
    ),
  );
}

class _HabitEditorSheet extends StatefulWidget {
  const _HabitEditorSheet({
    required this.initialTitle,
    required this.initial,
    this.onReminderAdded,
  });

  final String? initialTitle;
  final TodoHabit? initial;
  final ValueChanged<BuildContext>? onReminderAdded;

  @override
  State<_HabitEditorSheet> createState() => _HabitEditorSheetState();
}

class _HabitEditorSheetState extends State<_HabitEditorSheet> {
  late TodoHabitDraft _draft = widget.initial == null
      ? TodoHabitDraft.blank
      : TodoHabitDraft.of(widget.initial!);
  late final TextEditingController _title = TextEditingController(
    text: widget.initialTitle ?? '',
  );
  late final TextEditingController _goal = TextEditingController(
    text: _draft.goalText,
  );
  late final TextEditingController _unit = TextEditingController(
    text: _draft.unitText,
  );
  late final TextEditingController _presets = TextEditingController(
    text: _draft.presetsText,
  );

  bool get _creating => widget.initial == null;

  @override
  void initState() {
    super.initState();
    _title.addListener(() => setState(() {}));
    _goal.addListener(
      () => setState(() => _draft = _draft.copyWith(goalText: _goal.text)),
    );
    _unit.addListener(
      () => setState(() => _draft = _draft.copyWith(unitText: _unit.text)),
    );
    _presets.addListener(
      () =>
          setState(() => _draft = _draft.copyWith(presetsText: _presets.text)),
    );
  }

  @override
  void dispose() {
    _title.dispose();
    _goal.dispose();
    _unit.dispose();
    _presets.dispose();
    super.dispose();
  }

  /// 换草稿；方式或模板改了输入框原文时同步回输入框（监听器再写一次同样
  /// 的值，无副作用）。
  void _set(TodoHabitDraft next) {
    setState(() => _draft = next);
    void sync(TextEditingController controller, String text) {
      if (controller.text != text) controller.text = text;
    }

    sync(_goal, next.goalText);
    sync(_unit, next.unitText);
    sync(_presets, next.presetsText);
  }

  void _applyTemplate(TodoHabitTemplate template) {
    _title.text = TodoHabitDraft.templateTitle(context.l10n, template);
    _set(
      TodoHabitDraft.template(template).copyWith(reminders: _draft.reminders),
    );
  }

  TodoHabit? get _built => _draft.build(base: widget.initial);

  void _save() {
    final title = _title.text.trim();
    final habit = _built;
    if (title.isEmpty || habit == null) return;
    Navigator.of(context).pop(TodoHabitEditResult(title: title, habit: habit));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final habit = _built;
    final canSave = _title.text.trim().isNotEmpty && habit != null;
    final colors = TodoHabitStyle.colorsOf(_draft.colorKey, scheme);
    return TodoSheetBody(
      title: _creating ? l10n.todoHabitNew : l10n.todoHabitEdit,
      trailing: TextButton(
        onPressed: canSave ? _save : null,
        child: Text(l10n.commonSave),
      ),
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.l),
          child: TextField(
            controller: _title,
            maxLength: 50,
            textInputAction: TextInputAction.done,
            contextMenuBuilder: appTextContextMenuBuilder,
            decoration: InputDecoration(
              hintText: l10n.todoHabitNameHint,
              counterText: '',
              prefixIcon: Padding(
                padding: const EdgeInsets.all(14),
                child: FaIcon(
                  _draft.effectiveIcon.data,
                  size: 18,
                  color: colors.accent,
                ),
              ),
            ),
          ),
        ),
        if (_creating)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.l,
              AppSpacing.s,
              AppSpacing.l,
              0,
            ),
            child: Wrap(
              spacing: AppSpacing.xs,
              runSpacing: AppSpacing.xs,
              children: <Widget>[
                for (final template in TodoHabitTemplate.values)
                  ActionChip(
                    avatar: FaIcon(
                      TodoHabitDraft.template(template).effectiveIcon.data,
                      size: 14,
                    ),
                    label: Text(TodoHabitDraft.templateTitle(l10n, template)),
                    onPressed: () => _applyTemplate(template),
                  ),
              ],
            ),
          ),
        if (habit != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.l,
              AppSpacing.m,
              AppSpacing.l,
              0,
            ),
            child: Text(
              TodoHabitFormat.summary(l10n, habit),
              style: theme.textTheme.bodyMedium?.copyWith(color: colors.accent),
            ),
          ),
        TodoHabitEditorSection(
          label: l10n.todoHabitKindLabel,
          child: TodoHabitKindPicker(
            kind: _draft.kind,
            onChanged: (TodoHabitKind kind) => _set(_draft.withKind(kind)),
          ),
        ),
        TodoHabitEditorSection(
          label: l10n.todoHabitGoalLabel,
          child: TodoHabitGoalFields(
            draft: _draft,
            goal: _goal,
            unit: _unit,
            onChanged: _set,
          ),
        ),
        if (_draft.period == TodoHabitPeriod.day)
          TodoHabitEditorSection(
            label: l10n.todoHabitScheduleLabel,
            child: TodoHabitScheduleFields(draft: _draft, onChanged: _set),
          ),
        if (AppPlatform.supportsReminders)
          TodoHabitEditorSection(
            label: l10n.todoHabitRemindersLabel,
            child: TodoHabitReminderFields(
              reminders: _draft.reminders,
              allowsInterval: _draft.allowsInterval,
              onChanged: (value) => _set(_draft.copyWith(reminders: value)),
              onReminderAdded: () => widget.onReminderAdded?.call(context),
            ),
          ),
        if (_draft.kind != TodoHabitKind.check)
          TodoHabitEditorSection(
            label: l10n.todoHabitPresetsLabel,
            child: TextField(
              controller: _presets,
              keyboardType: TextInputType.text,
              contextMenuBuilder: appTextContextMenuBuilder,
              decoration: InputDecoration(
                hintText: l10n.todoHabitPresetsHint,
                prefixText: '+ ',
              ),
            ),
          ),
        TodoHabitEditorSection(
          label: l10n.todoListColor,
          child: Wrap(
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              ColorSwatchButton(
                color: scheme.primary,
                selected: _draft.colorKey.isEmpty,
                semanticLabel: l10n.diaryTemplateEditorAccentTheme,
                onTap: () => _set(_draft.copyWith(colorKey: '')),
              ),
              for (final family in kColorPaletteFamilies)
                () {
                  final key = TodoListStyle.keyOfSeed(
                    family.colors[5].toARGB32(),
                  );
                  return ColorSwatchButton(
                    color: TodoHabitStyle.colorsOf(key, scheme).accent,
                    selected: _draft.colorKey == key,
                    semanticLabel: family.label,
                    onTap: () => _set(_draft.copyWith(colorKey: key)),
                  );
                }(),
            ],
          ),
        ),
        TodoHabitEditorSection(
          label: l10n.todoListIcon,
          child: AccentIconGrid<TodoHabitIcon>(
            items: TodoHabitIcon.values,
            iconOf: (TodoHabitIcon icon) => icon.data,
            labelOf: (TodoHabitIcon icon) => icon.name,
            selected: _draft.effectiveIcon,
            selectedFill: colors.container,
            selectedForeground: colors.onContainer,
            onSelected: (TodoHabitIcon icon) =>
                _set(_draft.copyWith(icon: icon)),
          ),
        ),
      ],
    );
  }
}
