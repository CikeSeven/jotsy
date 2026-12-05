import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../../app/theme/app_spacing.dart';
import '../../../app/theme/expressive_surfaces.dart';
import '../../../core/database/app_database.dart';
import '../../../core/services/app_platform.dart';
import '../../app_surface/widgets/app_glass_field.dart';
import '../../widgets/desktop_horizontal_scroll.dart';
import '../../widgets/keyboard_visibility.dart';
import '../../widgets/text_selection_menu/app_text_context_menu.dart';
import '../viewmodels/todo_habit_draft.dart';
import '../viewmodels/todo_habit_style.dart';
import 'todo_habit_editor_fields.dart';
import 'todo_habit_editor_goal.dart';
import 'todo_habit_editor_preview.dart';
import 'todo_habit_motion.dart';
import 'todo_habit_reminder_fields.dart';
import 'todo_sheet.dart';

/// 编辑面板交出的结果：名字与配置。
@immutable
class TodoHabitEditResult {
  const TodoHabitEditResult({required this.title, required this.habit});

  final String title;
  final TodoHabit habit;
}

/// 新建 / 编辑打卡底部面板（对齐设计稿《新建打卡》）：
///
/// 顶部栏（关闭 `×`、标题、主色实心胶囊“保存”）→ 188dp 实时预览台 → 名称输入与
/// 横向模板胶囊 → 图标与颜色分组卡 → 56dp 打卡方式连接条 → 按方式折叠的目标卡 →
/// 频率与统计口径 → 提醒分组卡 → 底部说明框。
///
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

  bool get _creating => widget.initial == null;

  @override
  void initState() {
    super.initState();
    _title.addListener(_onTitleChanged);
    _goal.addListener(_onGoalChanged);
    _unit.addListener(_onUnitChanged);
  }

  void _onTitleChanged() {
    if (mounted) setState(() {});
  }

  void _onGoalChanged() {
    if (!mounted || _goal.text == _draft.goalText) return;
    setState(() => _draft = _draft.copyWith(goalText: _goal.text));
  }

  void _onUnitChanged() {
    if (!mounted || _unit.text == _draft.unitText) return;
    setState(() => _draft = _draft.copyWith(unitText: _unit.text));
  }

  @override
  void dispose() {
    _title
      ..removeListener(_onTitleChanged)
      ..dispose();
    _goal
      ..removeListener(_onGoalChanged)
      ..dispose();
    _unit
      ..removeListener(_onUnitChanged)
      ..dispose();
    super.dispose();
  }

  /// 换草稿；方式或模板改了输入框原文时同步回输入框。
  void _set(TodoHabitDraft next) {
    setState(() => _draft = next);
    if (_goal.text != next.goalText) _goal.text = next.goalText;
    if (_unit.text != next.unitText) _unit.text = next.unitText;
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
    final glassField = AppGlassField.of(context);
    final habit = _built;
    final canSave = _title.text.trim().isNotEmpty && habit != null;
    final colors = TodoHabitStyle.colorsOf(_draft.colorKey, scheme);
    final showBasis =
        _draft.kind != TodoHabitKind.check ||
        _draft.period == TodoHabitPeriod.week;

    return KeyboardInsetPadding(
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.only(bottom: AppSpacing.xxl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 0, 16, 0),
                child: Row(
                  children: <Widget>[
                    IconButton(
                      tooltip: l10n.commonCancel,
                      onPressed: () => Navigator.of(context).pop(),
                      icon: FaIcon(
                        FontAwesomeIcons.xmark,
                        size: 18,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Semantics(
                        header: true,
                        child: Text(
                          _creating ? l10n.todoHabitNew : l10n.todoHabitEdit,
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontSize: 20,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                    HabitPressable(
                      onTap: canSave ? _save : null,
                      minHeight: 40,
                      borderRadius: 20,
                      pressedRadius: 12,
                      backgroundColor: canSave
                          ? scheme.primary
                          : scheme.primary.withValues(alpha: 0.38),
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      child: Center(
                        child: Text(
                          l10n.commonSave,
                          style: theme.textTheme.labelLarge?.copyWith(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w700,
                            color: scheme.onPrimary,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    const SizedBox(height: 12),
                    TodoHabitEditorPreview(title: _title.text, draft: _draft),
                    const SizedBox(height: 20),
                    TodoHabitEditorLabel(l10n.todoHabitNameLabel),
                    Container(
                      height: 52,
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      decoration: BoxDecoration(
                        color: glassField?.fill ?? scheme.surfaceContainerLow,
                        borderRadius: BorderRadius.circular(16),
                        border: switch (glassField?.border) {
                          final BorderSide side => Border.fromBorderSide(side),
                          null => null,
                        },
                      ),
                      alignment: Alignment.centerLeft,
                      child: TextField(
                        controller: _title,
                        maxLength: 50,
                        textInputAction: TextInputAction.done,
                        contextMenuBuilder: appTextContextMenuBuilder,
                        style: theme.textTheme.bodyLarge?.copyWith(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                        decoration: habitBareInputDecoration(
                          hintText: l10n.todoHabitNamePlaceholder,
                          hintStyle: theme.textTheme.bodyLarge?.copyWith(
                            fontSize: 15,
                            color: scheme.onSurfaceVariant.withValues(
                              alpha: 0.6,
                            ),
                          ),
                          counterText: '',
                        ),
                      ),
                    ),
                    if (_creating) ...<Widget>[
                      const SizedBox(height: 10),
                      DesktopHorizontalScroll(
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsets.only(bottom: 2),
                          child: Row(
                            children: <Widget>[
                              for (final (i, tpl)
                                  in TodoHabitTemplate
                                      .values
                                      .indexed) ...<Widget>[
                                if (i > 0) const SizedBox(width: 8),
                                HabitPressable(
                                  onTap: () => _applyTemplate(tpl),
                                  minHeight: 36,
                                  borderRadius: 18,
                                  pressedRadius: 12,
                                  backgroundColor:
                                      glassField?.fill ??
                                      ExpressiveSurfaces.cardColor(scheme),
                                  border: Border.all(
                                    color: glassField != null
                                        ? scheme.outline.withValues(alpha: 0.28)
                                        : scheme.outlineVariant,
                                    width: 0.9,
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                  ),
                                  child: Center(
                                    child: Text(
                                      TodoHabitDraft.templateChipLabel(
                                        l10n,
                                        tpl,
                                      ),
                                      style: theme.textTheme.labelMedium
                                          ?.copyWith(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w600,
                                            color: scheme.onSurfaceVariant,
                                          ),
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 20),
                    TodoHabitIconColorCard(
                      draft: _draft,
                      colors: colors,
                      onChanged: _set,
                    ),
                    const SizedBox(height: 20),
                    TodoHabitKindField(
                      kind: _draft.kind,
                      onChanged: (TodoHabitKind kind) =>
                          _set(_draft.withKind(kind)),
                    ),
                    HabitFold(
                      open: _draft.kind == TodoHabitKind.amount,
                      child: Padding(
                        padding: const EdgeInsets.only(top: 20),
                        child: TodoHabitAmountGoalCard(
                          draft: _draft,
                          colors: colors,
                          goalController: _goal,
                          unitController: _unit,
                          onChanged: _set,
                        ),
                      ),
                    ),
                    HabitFold(
                      open: _draft.kind == TodoHabitKind.duration,
                      child: Padding(
                        padding: const EdgeInsets.only(top: 20),
                        child: TodoHabitDurationGoalCard(
                          draft: _draft,
                          colors: colors,
                          goalController: _goal,
                          onChanged: _set,
                        ),
                      ),
                    ),
                    HabitFold(
                      open: _draft.kind == TodoHabitKind.check,
                      child: Padding(
                        padding: const EdgeInsets.only(top: 16),
                        child: TodoHabitCheckGoalCard(
                          draft: _draft,
                          colors: colors,
                          onChanged: _set,
                        ),
                      ),
                    ),
                    HabitFold(
                      open: _draft.period == TodoHabitPeriod.day,
                      child: Padding(
                        padding: const EdgeInsets.only(top: 20),
                        child: TodoHabitScheduleField(
                          draft: _draft,
                          colors: colors,
                          onChanged: _set,
                        ),
                      ),
                    ),
                    HabitFold(
                      open: showBasis,
                      child: Padding(
                        padding: const EdgeInsets.only(top: 20),
                        child: TodoHabitBasisField(
                          draft: _draft,
                          onChanged: _set,
                        ),
                      ),
                    ),
                    if (AppPlatform.supportsReminders) ...<Widget>[
                      const SizedBox(height: 20),
                      TodoHabitReminderFields(
                        reminders: _draft.reminders,
                        allowsInterval: _draft.allowsInterval,
                        onChanged: (TodoHabitReminders value) =>
                            _set(_draft.copyWith(reminders: value)),
                        onReminderAdded: () =>
                            widget.onReminderAdded?.call(context),
                      ),
                    ],
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 14,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: scheme.outlineVariant,
                          width: 0.8,
                        ),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: FaIcon(
                              FontAwesomeIcons.circleInfo,
                              size: 16,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              l10n.todoHabitNoOverdueNote,
                              style: theme.textTheme.bodySmall?.copyWith(
                                fontSize: 12.5,
                                height: 1.5,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
