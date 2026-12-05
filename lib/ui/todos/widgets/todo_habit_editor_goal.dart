import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../../app/theme/expressive_motion.dart';
import '../../../app/theme/expressive_surfaces.dart';
import '../../../core/database/app_database.dart';
import '../../../core/services/todo_reminders/todo_habit_format.dart';
import '../../app_surface/widgets/app_glass_field.dart';
import '../../widgets/app_modal/app_dialog.dart';
import '../../widgets/text_selection_menu/app_text_context_menu.dart';
import '../viewmodels/todo_habit_draft.dart';
import '../viewmodels/todo_habit_style.dart';
import 'todo_habit_editor_fields.dart';
import 'todo_habit_motion.dart';

/// 打卡编辑面板的目标配置卡（对齐设计稿《新建打卡》）：
///
/// - [TodoHabitAmountGoalCard]：计量目标卡（至少/至多、44px 大步进 + 直接输入、单位快选、
///   可删除快捷加量胶囊与虚线 `+ 添加`）；
/// - [TodoHabitDurationGoalCard]：计时目标卡（至少/至多、常用分钟快选 + 自定义、快捷加量）；
/// - [TodoHabitCheckGoalCard]：打勾次数单行步进卡。

const List<String> _kQuickUnits = <String>['L', 'ml', 'km', '个', '页', '次', '杯'];
const List<int> _kQuickMinutes = <int>[5, 10, 15, 20, 30, 45];

/// 计量目标卡。
class TodoHabitAmountGoalCard extends StatefulWidget {
  const TodoHabitAmountGoalCard({
    super.key,
    required this.draft,
    required this.colors,
    required this.goalController,
    required this.unitController,
    required this.onChanged,
  });

  final TodoHabitDraft draft;
  final TodoHabitColors colors;
  final TextEditingController goalController;
  final TextEditingController unitController;
  final ValueChanged<TodoHabitDraft> onChanged;

  @override
  State<TodoHabitAmountGoalCard> createState() =>
      _TodoHabitAmountGoalCardState();
}

class _TodoHabitAmountGoalCardState extends State<TodoHabitAmountGoalCard> {
  bool _customUnitOpen = false;

  @override
  void initState() {
    super.initState();
    _customUnitOpen =
        widget.draft.unitText.isNotEmpty &&
        !_kQuickUnits.contains(widget.draft.unitText);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final glassField = AppGlassField.of(context);
    final cardColor = ExpressiveSurfaces.cardColor(scheme);
    final draft = widget.draft;
    final colors = widget.colors;
    final isDaily = draft.period == TodoHabitPeriod.day;
    final goalLabel = isDaily
        ? l10n.todoHabitDailyGoalLabel
        : l10n.todoHabitWeeklyGoalLabel;
    final isCustomUnit =
        _customUnitOpen ||
        (draft.unitText.isNotEmpty && !_kQuickUnits.contains(draft.unitText));
    final goalSummary = draft.unitText.trim().isEmpty
        ? (draft.goalText.trim().isEmpty ? '—' : draft.goalText.trim())
        : '${draft.goalText.trim().isEmpty ? '—' : draft.goalText.trim()} ${draft.unitText.trim()}';

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: glassField?.fill ?? scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(24),
        border: switch (glassField?.border) {
          final BorderSide side => Border.fromBorderSide(side),
          null => null,
        },
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Text(
                goalLabel,
                style: theme.textTheme.labelLarge?.copyWith(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const Spacer(),
              _DirectionToggle(
                mode: draft.mode,
                colors: colors,
                trackColor: cardColor,
                onChanged: (TodoHabitGoalMode mode) =>
                    widget.onChanged(draft.copyWith(mode: mode)),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(0, 14, 0, 6),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                HabitPressable(
                  onTap: () => widget.onChanged(draft.stepAmountGoal(-1)),
                  minWidth: 52,
                  minHeight: 52,
                  borderRadius: 26,
                  pressedRadius: 12,
                  backgroundColor: cardColor,
                  child: SizedBox(
                    width: 52,
                    height: 52,
                    child: Center(
                      child: FaIcon(
                        FontAwesomeIcons.minus,
                        size: 16,
                        color: scheme.onSurface,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Flexible(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      minWidth: 112,
                      maxWidth: 184,
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: <Widget>[
                        Flexible(
                          child: IntrinsicWidth(
                            child: ValueListenableBuilder<TextEditingValue>(
                              valueListenable: widget.goalController,
                              builder:
                                  (
                                    BuildContext context,
                                    TextEditingValue value,
                                    Widget? child,
                                  ) {
                                    // 留空时与 22px 提示字阶保持一致，避免 44px 数字基线
                                    // 把“数值”往下拽出步进器中线。
                                    final empty = value.text.isEmpty;
                                    return TextField(
                                      controller: widget.goalController,
                                      keyboardType:
                                          const TextInputType.numberWithOptions(
                                            decimal: true,
                                          ),
                                      textAlign: TextAlign.center,
                                      contextMenuBuilder:
                                          appTextContextMenuBuilder,
                                      style: empty
                                          ? theme.textTheme.titleLarge
                                                ?.copyWith(
                                                  color: scheme.onSurface,
                                                )
                                          : habitDigitsStyle(
                                              theme.textTheme.displayMedium,
                                              fontSize: 44,
                                              fontWeight: FontWeight.w700,
                                              height: 1.1,
                                              color: scheme.onSurface,
                                            ),
                                      decoration: habitBareInputDecoration(
                                        hintText: l10n.todoHabitGoalHint,
                                        hintStyle: theme.textTheme.titleLarge
                                            ?.copyWith(
                                              color: scheme.onSurfaceVariant
                                                  .withValues(alpha: 0.45),
                                            ),
                                        hintFadeDuration: Duration.zero,
                                      ),
                                    );
                                  },
                            ),
                          ),
                        ),
                        if (draft.unitText.trim().isNotEmpty) ...<Widget>[
                          const SizedBox(width: 6),
                          Text(
                            draft.unitText.trim(),
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontSize: 17,
                              fontWeight: FontWeight.w600,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                HabitPressable(
                  onTap: () => widget.onChanged(draft.stepAmountGoal(1)),
                  minWidth: 52,
                  minHeight: 52,
                  borderRadius: 26,
                  pressedRadius: 12,
                  backgroundColor: colors.container,
                  child: SizedBox(
                    width: 52,
                    height: 52,
                    child: Center(
                      child: FaIcon(
                        FontAwesomeIcons.plus,
                        size: 16,
                        color: colors.onContainer,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              for (final u in _kQuickUnits)
                _SelectablePill(
                  label: u,
                  selected: !isCustomUnit && draft.unitText == u,
                  colors: colors,
                  onTap: () {
                    setState(() => _customUnitOpen = false);
                    final nextGoal = u == 'ml' && draft.unitText == 'L'
                        ? '2000'
                        : u == 'L' && draft.unitText == 'ml'
                        ? '2'
                        : draft.goalText;
                    widget.onChanged(
                      draft.copyWith(unitText: u, goalText: nextGoal),
                    );
                  },
                ),
              _SelectablePill(
                label: l10n.todoHabitLogCustom,
                selected: isCustomUnit,
                colors: colors,
                onTap: () => setState(() => _customUnitOpen = !_customUnitOpen),
              ),
            ],
          ),
          HabitFold(
            open: isCustomUnit,
            child: Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Container(
                height: 44,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                decoration: BoxDecoration(
                  color: cardColor,
                  borderRadius: BorderRadius.circular(14),
                ),
                alignment: Alignment.centerLeft,
                child: TextField(
                  controller: widget.unitController,
                  maxLength: TodoHabit.maxUnit,
                  contextMenuBuilder: appTextContextMenuBuilder,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                  decoration: habitBareInputDecoration(
                    hintText: l10n.todoHabitUnitHint,
                    counterText: '',
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          TodoHabitEditorLabel(l10n.todoHabitPresetsLabel),
          _PresetPillsRow(
            draft: draft,
            colors: colors,
            unitSuffix: draft.unitText.trim(),
            onChanged: widget.onChanged,
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(2, 14, 2, 0),
            child: Text(
              draft.mode == TodoHabitGoalMode.atLeast
                  ? l10n.todoHabitModeAtLeastDesc(goalSummary)
                  : l10n.todoHabitModeAtMostDesc(goalSummary),
              style: theme.textTheme.bodySmall?.copyWith(
                fontSize: 12.5,
                height: 1.45,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 计时目标卡（常用分钟芯片 + 自定义输入 + 快捷加量 + 专注说明）。
class TodoHabitDurationGoalCard extends StatefulWidget {
  const TodoHabitDurationGoalCard({
    super.key,
    required this.draft,
    required this.colors,
    required this.goalController,
    required this.onChanged,
  });

  final TodoHabitDraft draft;
  final TodoHabitColors colors;
  final TextEditingController goalController;
  final ValueChanged<TodoHabitDraft> onChanged;

  @override
  State<TodoHabitDurationGoalCard> createState() =>
      _TodoHabitDurationGoalCardState();
}

class _TodoHabitDurationGoalCardState extends State<TodoHabitDurationGoalCard> {
  bool _customMinutesOpen = false;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final glassField = AppGlassField.of(context);
    final cardColor = ExpressiveSurfaces.cardColor(scheme);
    final draft = widget.draft;
    final colors = widget.colors;
    final parsed = TodoHabitDraft.parseNumber(draft.goalText)?.round();
    final isCustom =
        _customMinutesOpen ||
        (parsed != null && !_kQuickMinutes.contains(parsed));
    final heading = draft.period == TodoHabitPeriod.day
        ? l10n.todoHabitDailyFocusLabel
        : l10n.todoHabitWeeklyFocusLabel;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: glassField?.fill ?? scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(24),
        border: switch (glassField?.border) {
          final BorderSide side => Border.fromBorderSide(side),
          null => null,
        },
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Text(
                heading,
                style: theme.textTheme.labelLarge?.copyWith(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const Spacer(),
              _DirectionToggle(
                mode: draft.mode,
                colors: colors,
                trackColor: cardColor,
                onChanged: (TodoHabitGoalMode mode) =>
                    widget.onChanged(draft.copyWith(mode: mode)),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              for (final minutes in _kQuickMinutes)
                _SelectablePill(
                  label: l10n.todoFocusMinutes(minutes),
                  selected: !isCustom && parsed == minutes,
                  colors: colors,
                  height: 40,
                  paddingHorizontal: 16,
                  onTap: () {
                    setState(() => _customMinutesOpen = false);
                    widget.onChanged(draft.copyWith(goalText: '$minutes'));
                  },
                ),
              _SelectablePill(
                label: l10n.todoHabitLogCustom,
                selected: isCustom,
                colors: colors,
                height: 40,
                paddingHorizontal: 16,
                onTap: () =>
                    setState(() => _customMinutesOpen = !_customMinutesOpen),
              ),
            ],
          ),
          HabitFold(
            open: isCustom,
            child: Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Container(
                height: 44,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                decoration: BoxDecoration(
                  color: cardColor,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: TextField(
                        controller: widget.goalController,
                        keyboardType: TextInputType.number,
                        contextMenuBuilder: appTextContextMenuBuilder,
                        style: habitDigitsStyle(
                          theme.textTheme.titleMedium,
                          fontWeight: FontWeight.w700,
                          color: scheme.onSurface,
                        ),
                        decoration: habitBareInputDecoration(
                          hintText: l10n.todoHabitGoalHint,
                        ),
                      ),
                    ),
                    Text(
                      l10n.todoHabitMinutesUnit,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 14),
          TodoHabitEditorLabel(l10n.todoHabitPresetsLabel),
          _PresetPillsRow(
            draft: draft,
            colors: colors,
            unitSuffix: l10n.todoHabitMinutesUnit,
            onChanged: widget.onChanged,
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(2, 12, 2, 0),
            child: Text(
              l10n.todoHabitTimerGoalHint,
              style: theme.textTheme.bodySmall?.copyWith(
                fontSize: 12.5,
                height: 1.45,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 打勾型的轻量单行次数步进卡（默认为 1 次，保留多次打勾能力）。
class TodoHabitCheckGoalCard extends StatelessWidget {
  const TodoHabitCheckGoalCard({
    super.key,
    required this.draft,
    required this.colors,
    required this.onChanged,
  });

  final TodoHabitDraft draft;
  final TodoHabitColors colors;
  final ValueChanged<TodoHabitDraft> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final glassField = AppGlassField.of(context);
    final cardColor = ExpressiveSurfaces.cardColor(scheme);
    final label = draft.period == TodoHabitPeriod.day
        ? l10n.todoHabitDailyGoalLabel
        : l10n.todoHabitWeeklyGoalLabel;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: glassField?.fill ?? scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(20),
        border: switch (glassField?.border) {
          final BorderSide side => Border.fromBorderSide(side),
          null => null,
        },
      ),
      child: Row(
        children: <Widget>[
          Text(
            label,
            style: theme.textTheme.labelLarge?.copyWith(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: scheme.onSurfaceVariant,
            ),
          ),
          const Spacer(),
          HabitPressable(
            onTap: draft.checkGoal > 1
                ? () =>
                      onChanged(draft.copyWith(checkGoal: draft.checkGoal - 1))
                : null,
            minWidth: 36,
            minHeight: 36,
            borderRadius: 18,
            pressedRadius: 10,
            backgroundColor: cardColor,
            child: SizedBox(
              width: 36,
              height: 36,
              child: Center(
                child: FaIcon(
                  FontAwesomeIcons.minus,
                  size: 12,
                  color: draft.checkGoal > 1
                      ? scheme.onSurface
                      : scheme.onSurfaceVariant.withValues(alpha: 0.4),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: <Widget>[
                Text(
                  '${draft.checkGoal}',
                  style: habitDigitsStyle(
                    theme.textTheme.titleLarge,
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    color: scheme.onSurface,
                  ),
                ),
                const SizedBox(width: 4),
                Text(
                  l10n.todoHabitTimesUnit(draft.checkGoal),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          HabitPressable(
            onTap: draft.checkGoal < TodoHabitRules.maxCheckGoal
                ? () =>
                      onChanged(draft.copyWith(checkGoal: draft.checkGoal + 1))
                : null,
            minWidth: 36,
            minHeight: 36,
            borderRadius: 18,
            pressedRadius: 10,
            backgroundColor: colors.container,
            child: SizedBox(
              width: 36,
              height: 36,
              child: Center(
                child: FaIcon(
                  FontAwesomeIcons.plus,
                  size: 12,
                  color: colors.onContainer,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DirectionToggle extends StatelessWidget {
  const _DirectionToggle({
    required this.mode,
    required this.colors,
    required this.trackColor,
    required this.onChanged,
  });

  final TodoHabitGoalMode mode;
  final TodoHabitColors colors;
  final Color trackColor;
  final ValueChanged<TodoHabitGoalMode> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final duration = ExpressiveMotion.duration(
      context,
      ExpressiveMotion.medium,
    );

    Widget btn(TodoHabitGoalMode value, String label) {
      final on = mode == value;
      return Material(
        type: MaterialType.transparency,
        borderRadius: BorderRadius.circular(15),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => onChanged(value),
          child: AnimatedContainer(
            duration: duration,
            curve: ExpressiveMotion.habitEffectsCurve,
            height: 30,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: on ? colors.container : Colors.transparent,
              borderRadius: BorderRadius.circular(15),
            ),
            child: Text(
              label,
              style: theme.textTheme.labelMedium?.copyWith(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: on ? colors.onContainer : scheme.onSurfaceVariant,
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      height: 36,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: trackColor,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          btn(TodoHabitGoalMode.atLeast, l10n.todoHabitModeAtLeast),
          btn(TodoHabitGoalMode.atMost, l10n.todoHabitModeAtMost),
        ],
      ),
    );
  }
}

class _SelectablePill extends StatelessWidget {
  const _SelectablePill({
    required this.label,
    required this.selected,
    required this.colors,
    required this.onTap,
    this.height = 36,
    this.paddingHorizontal = 14,
  });

  final String label;
  final bool selected;
  final TodoHabitColors colors;
  final VoidCallback onTap;
  final double height;
  final double paddingHorizontal;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final glassField = AppGlassField.of(context);
    return HabitPressable(
      onTap: onTap,
      minHeight: height,
      borderRadius: selected ? 12 : height / 2,
      pressedRadius: 12,
      backgroundColor: selected
          ? colors.container
          : (glassField != null
                ? ExpressiveSurfaces.cardColor(scheme).withValues(alpha: 0.5)
                : Colors.transparent),
      border: Border.all(
        color: selected
            ? colors.container
            : glassField != null
            ? scheme.outline.withValues(alpha: 0.28)
            : scheme.outlineVariant,
        width: 0.9,
      ),
      padding: EdgeInsets.symmetric(horizontal: paddingHorizontal),
      semanticPressed: selected,
      child: Center(
        widthFactor: 1,
        child: Text(
          label,
          style: theme.textTheme.labelMedium?.copyWith(
            fontSize: 13,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
            color: selected ? colors.onContainer : scheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

class _PresetPillsRow extends StatelessWidget {
  const _PresetPillsRow({
    required this.draft,
    required this.colors,
    required this.unitSuffix,
    required this.onChanged,
  });

  final TodoHabitDraft draft;
  final TodoHabitColors colors;
  final String unitSuffix;
  final ValueChanged<TodoHabitDraft> onChanged;

  Future<void> _addPreset(BuildContext context) async {
    final controller = TextEditingController();
    final added = await showAppDialog<double>(
      context: context,
      builder: (BuildContext dialogContext) {
        final l10n = dialogContext.l10n;
        final scheme = Theme.of(dialogContext).colorScheme;
        return StatefulBuilder(
          builder: (BuildContext ctx, StateSetter setLocal) {
            final parsed = TodoHabitDraft.parseNumber(controller.text);
            final valid =
                parsed != null &&
                parsed > 0 &&
                parsed <= TodoHabitRules.maxValue;
            return AlertDialog(
              title: Text(l10n.todoHabitPresetsLabel),
              content: TextField(
                controller: controller,
                autofocus: true,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                contextMenuBuilder: appTextContextMenuBuilder,
                onChanged: (_) => setLocal(() {}),
                onSubmitted: (_) {
                  if (valid) Navigator.of(dialogContext).pop(parsed);
                },
                decoration: InputDecoration(
                  hintText: l10n.todoHabitGoalHint,
                  prefixText: '+ ',
                  suffixText: unitSuffix.isEmpty ? null : unitSuffix,
                ),
              ),
              actions: <Widget>[
                TextButton(
                  style: TextButton.styleFrom(
                    foregroundColor: scheme.onSurfaceVariant,
                  ),
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  child: Text(l10n.commonCancel),
                ),
                TextButton(
                  onPressed: valid
                      ? () => Navigator.of(dialogContext).pop(parsed)
                      : null,
                  child: Text(l10n.commonConfirm),
                ),
              ],
            );
          },
        );
      },
    );
    controller.dispose();
    if (added != null) {
      onChanged(draft.withPresetAdded(added));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final presets = draft.parsedPresets;

    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: <Widget>[
        for (var i = 0; i < presets.length; i++)
          Container(
            height: 36,
            padding: const EdgeInsetsDirectional.fromSTEB(14, 0, 4, 0),
            decoration: BoxDecoration(
              color: colors.container,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  unitSuffix.isEmpty
                      ? '+${TodoHabitFormat.number(presets[i])}'
                      : '+${TodoHabitFormat.number(presets[i])} $unitSuffix',
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: colors.onContainer,
                  ),
                ),
                const SizedBox(width: 2),
                SizedBox(
                  width: 28,
                  height: 28,
                  child: IconButton(
                    padding: EdgeInsets.zero,
                    tooltip: l10n.commonDelete,
                    onPressed: () => onChanged(draft.withPresetRemoved(i)),
                    icon: FaIcon(
                      FontAwesomeIcons.xmark,
                      size: 11,
                      color: colors.onContainer,
                    ),
                  ),
                ),
              ],
            ),
          ),
        if (presets.length < TodoHabit.maxPresets)
          CustomPaint(
            painter: _DashedPillPainter(color: scheme.outline, radius: 18),
            child: HabitPressable(
              onTap: () => unawaited(_addPreset(context)),
              minHeight: 36,
              borderRadius: 18,
              pressedRadius: 12,
              backgroundColor: Colors.transparent,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Center(
                widthFactor: 1,
                child: Text(
                  l10n.todoHabitPresetAdd,
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _DashedPillPainter extends CustomPainter {
  const _DashedPillPainter({required this.color, required this.radius});

  final Color color;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          (Offset.zero & size).deflate(0.5),
          Radius.circular(radius),
        ),
      );
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.9
      ..color = color;
    const dash = 4.0;
    const gap = 3.0;
    for (final metric in path.computeMetrics()) {
      var d = 0.0;
      while (d < metric.length) {
        canvas.drawPath(
          metric.extractPath(d, math.min(d + dash, metric.length)),
          paint,
        );
        d += dash + gap;
      }
    }
  }

  @override
  bool shouldRepaint(_DashedPillPainter old) =>
      old.color != color || old.radius != radius;
}
