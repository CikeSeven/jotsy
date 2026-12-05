import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:intl/intl.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../../app/theme/expressive_motion.dart';
import '../../../core/database/app_database.dart';
import '../../../core/services/todo_reminders/todo_habit_format.dart';
import '../../app_surface/widgets/app_glass_field.dart';
import '../../widgets/color_palette_families.dart';
import '../../widgets/color_palette_picker.dart';
import '../viewmodels/todo_habit_draft.dart';
import '../viewmodels/todo_habit_style.dart';
import '../viewmodels/todo_list_style.dart';
import 'todo_habit_motion.dart';
import 'todo_labels.dart';

/// 打卡编辑面板各分组控件（对齐设计稿《新建打卡》）：
///
/// 包含分区小标题、图标与颜色分组卡、打卡方式连接条、频率选择与统计口径。

/// 13px 粗体小标题（对齐设计稿 `.lbl`）。
class TodoHabitEditorLabel extends StatelessWidget {
  const TodoHabitEditorLabel(this.text, {super.key, this.bottomSpacing = 8});

  final String text;
  final double bottomSpacing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: bottomSpacing),
      child: Text(
        text,
        style: theme.textTheme.labelLarge?.copyWith(
          fontSize: 13,
          fontWeight: FontWeight.w700,
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

/// 图标 + 颜色分组卡（24dp 圆角，`surfaceContainerLow` 底）。
///
/// 首行陈列设计稿里的 8 个高频图标，点“更多图标”可平滑展开全部 24 个图标；
/// 颜色色点选中时由圆变圆角方并带 2px 外圈与白色对勾。
class TodoHabitIconColorCard extends StatefulWidget {
  const TodoHabitIconColorCard({
    super.key,
    required this.draft,
    required this.colors,
    required this.onChanged,
  });

  final TodoHabitDraft draft;
  final TodoHabitColors colors;
  final ValueChanged<TodoHabitDraft> onChanged;

  @override
  State<TodoHabitIconColorCard> createState() => _TodoHabitIconColorCardState();
}

class _TodoHabitIconColorCardState extends State<TodoHabitIconColorCard> {
  static const List<TodoHabitIcon> _primaryIcons = <TodoHabitIcon>[
    TodoHabitIcon.water,
    TodoHabitIcon.run,
    TodoHabitIcon.book,
    TodoHabitIcon.leaf,
    TodoHabitIcon.sleep,
    TodoHabitIcon.pill,
    TodoHabitIcon.dumbbell,
    TodoHabitIcon.pen,
  ];

  /// 首行展示的 6 个设计稿主色（蓝、橙、紫、绿、青、粉，连同首位“跟随主题”共 7 个），
  /// 覆盖所有起手模板配色；点“更多颜色”展开完整的 [ColorPalettePicker] 两级调色板
  /// （10 个色系 × 8 档深浅，共 80 色）。
  static const List<int> _primaryColorIndices = <int>[6, 2, 7, 4, 5, 1];

  bool _iconsExpanded = false;
  bool _colorsExpanded = false;

  static String _keyOfFamily(int index) => TodoListStyle.keyOfSeed(
    kColorPaletteFamilies[index].colors[5].toARGB32(),
  );

  /// 选中了非首行 7 色的任意调色板颜色时自动展开完整调色板。
  static bool _isExtraColor(String colorKey) {
    if (colorKey.isEmpty) return false;
    for (final index in _primaryColorIndices) {
      if (_keyOfFamily(index) == colorKey) return false;
    }
    return true;
  }

  @override
  void initState() {
    super.initState();
    _iconsExpanded =
        widget.draft.icon != null && !_primaryIcons.contains(widget.draft.icon);
    _colorsExpanded = _isExtraColor(widget.draft.colorKey);
  }

  @override
  void didUpdateWidget(TodoHabitIconColorCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.draft.icon != oldWidget.draft.icon &&
        widget.draft.icon != null &&
        !_primaryIcons.contains(widget.draft.icon)) {
      _iconsExpanded = true;
    }
    if (widget.draft.colorKey != oldWidget.draft.colorKey &&
        _isExtraColor(widget.draft.colorKey)) {
      _colorsExpanded = true;
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final glassField = AppGlassField.of(context);
    final colors = widget.colors;
    final selectedIcon = widget.draft.effectiveIcon;
    final extraIcons = TodoHabitIcon.values
        .where((TodoHabitIcon i) => !_primaryIcons.contains(i))
        .toList(growable: false);

    Widget sectionToggle({
      required String title,
      required String toggleLabel,
      required bool expanded,
      required VoidCallback onToggle,
    }) => Row(
      children: <Widget>[
        Text(
          title,
          style: theme.textTheme.labelLarge?.copyWith(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: scheme.onSurfaceVariant,
          ),
        ),
        const Spacer(),
        TextButton(
          style: TextButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            minimumSize: const Size(0, 28),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            textStyle: theme.textTheme.labelSmall?.copyWith(
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          onPressed: onToggle,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(toggleLabel),
              const SizedBox(width: 4),
              FaIcon(
                expanded
                    ? FontAwesomeIcons.angleUp
                    : FontAwesomeIcons.angleDown,
                size: 11,
              ),
            ],
          ),
        ),
      ],
    );

    Widget familySwatch(int index) {
      final family = kColorPaletteFamilies[index];
      final key = _keyOfFamily(index);
      return _ColorSwatch(
        color: TodoHabitStyle.colorsOf(key, scheme).accent,
        selected: widget.draft.colorKey == key,
        label: family.label,
        onTap: () => widget.onChanged(widget.draft.copyWith(colorKey: key)),
      );
    }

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
          sectionToggle(
            title: l10n.todoListIcon,
            toggleLabel: l10n.todoHabitMoreIcons,
            expanded: _iconsExpanded,
            onToggle: () => setState(() => _iconsExpanded = !_iconsExpanded),
          ),
          const SizedBox(height: 8),
          Row(
            children: <Widget>[
              for (final icon in _primaryIcons)
                Expanded(
                  child: Center(
                    child: _IconButton(
                      icon: icon,
                      selected: selectedIcon == icon,
                      colors: colors,
                      onTap: () =>
                          widget.onChanged(widget.draft.copyWith(icon: icon)),
                    ),
                  ),
                ),
            ],
          ),
          HabitFold(
            open: _iconsExpanded,
            child: Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Wrap(
                spacing: 4,
                runSpacing: 4,
                children: <Widget>[
                  for (final icon in extraIcons)
                    _IconButton(
                      icon: icon,
                      selected: selectedIcon == icon,
                      colors: colors,
                      onTap: () =>
                          widget.onChanged(widget.draft.copyWith(icon: icon)),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          sectionToggle(
            title: l10n.todoListColor,
            toggleLabel: l10n.todoHabitMoreColors,
            expanded: _colorsExpanded,
            onToggle: () => setState(() => _colorsExpanded = !_colorsExpanded),
          ),
          const SizedBox(height: 8),
          Row(
            children: <Widget>[
              Expanded(
                child: Center(
                  child: _ColorSwatch(
                    color: scheme.primary,
                    selected: widget.draft.colorKey.isEmpty,
                    label: l10n.diaryTemplateEditorAccentTheme,
                    onTap: () =>
                        widget.onChanged(widget.draft.copyWith(colorKey: '')),
                  ),
                ),
              ),
              for (final index in _primaryColorIndices)
                Expanded(child: Center(child: familySwatch(index))),
            ],
          ),
          HabitFold(
            open: _colorsExpanded,
            child: Padding(
              padding: const EdgeInsets.only(top: 10),
              child: ColorPalettePicker(
                selectedColor: TodoListStyle.seedOf(widget.draft.colorKey),
                fallbackFamilyIndex: 6,
                onSelected: (int color) => widget.onChanged(
                  widget.draft.copyWith(
                    colorKey: TodoListStyle.keyOfSeed(color),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _IconButton extends StatelessWidget {
  const _IconButton({
    required this.icon,
    required this.selected,
    required this.colors,
    required this.onTap,
  });

  final TodoHabitIcon icon;
  final bool selected;
  final TodoHabitColors colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return HabitPressable(
      onTap: onTap,
      minWidth: 34,
      minHeight: 42,
      borderRadius: selected ? 14 : 18,
      pressedRadius: 12,
      backgroundColor: selected ? colors.container : Colors.transparent,
      semanticLabel: icon.name,
      semanticPressed: selected,
      child: SizedBox(
        width: 36,
        height: 42,
        child: Center(
          child: FaIcon(
            icon.data,
            size: 18,
            color: selected ? colors.onContainer : scheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

class _ColorSwatch extends StatelessWidget {
  const _ColorSwatch({
    required this.color,
    required this.selected,
    required this.label,
    required this.onTap,
  });

  final Color color;
  final bool selected;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final radiusDuration = ExpressiveMotion.duration(
      context,
      ExpressiveMotion.standard,
    );
    final ringDuration = ExpressiveMotion.duration(
      context,
      ExpressiveMotion.medium,
    );
    final scheme = Theme.of(context).colorScheme;
    final checkColor =
        ThemeData.estimateBrightnessForColor(color) == Brightness.dark
        ? Colors.white
        : scheme.onPrimary;

    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: InkResponse(
        onTap: onTap,
        radius: 22,
        child: AnimatedContainer(
          duration: ringDuration,
          curve: ExpressiveMotion.habitEffectsCurve,
          width: 40,
          height: 40,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: selected ? Border.all(color: color, width: 2) : null,
          ),
          child: AnimatedContainer(
            duration: radiusDuration,
            curve: ExpressiveMotion.habitPressCurve,
            width: 32,
            height: 32,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(selected ? 11 : 16),
            ),
            child: AnimatedOpacity(
              opacity: selected ? 1 : 0,
              duration: ringDuration,
              child: FaIcon(
                FontAwesomeIcons.check,
                size: 13,
                color: checkColor,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 打卡方式 56dp 连接动作组（打勾 / 计量 / 计时）+ 说明句。
class TodoHabitKindField extends StatelessWidget {
  const TodoHabitKindField({
    super.key,
    required this.kind,
    required this.onChanged,
  });

  final TodoHabitKind kind;
  final ValueChanged<TodoHabitKind> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final glassField = AppGlassField.of(context);
    final idleBg = glassField?.fill ?? scheme.surfaceContainerLow;
    final labelStyle = theme.textTheme.labelLarge?.copyWith(
      fontSize: 14.5,
      fontWeight: FontWeight.w700,
    );

    HabitConnectedBarItem seg(
      TodoHabitKind value,
      FaIconData icon,
      String text,
    ) {
      final on = kind == value;
      final fg = on ? scheme.onPrimary : scheme.onSurface;
      return HabitConnectedBarItem(
        selected: on,
        background: on ? scheme.primary : idleBg,
        foreground: fg,
        onTap: () => onChanged(value),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            FaIcon(icon, size: 14, color: fg),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: labelStyle?.copyWith(color: fg),
              ),
            ),
          ],
        ),
      );
    }

    final desc = switch (kind) {
      TodoHabitKind.check => l10n.todoHabitKindDescCheck,
      TodoHabitKind.amount => l10n.todoHabitKindDescAmount,
      TodoHabitKind.duration => l10n.todoHabitKindDescDuration,
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        TodoHabitEditorLabel(l10n.todoHabitKindLabel),
        HabitConnectedBar(
          height: 56,
          items: <HabitConnectedBarItem>[
            seg(
              TodoHabitKind.check,
              FontAwesomeIcons.check,
              l10n.todoHabitKindCheck,
            ),
            seg(
              TodoHabitKind.amount,
              FontAwesomeIcons.barsStaggered,
              l10n.todoHabitKindAmount,
            ),
            seg(
              TodoHabitKind.duration,
              FontAwesomeIcons.stopwatch,
              l10n.todoHabitKindDuration,
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
          child: Text(
            desc,
            style: theme.textTheme.bodySmall?.copyWith(
              fontSize: 12.5,
              height: 1.4,
              color: scheme.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }
}

/// 频率（每天 / 每周几天 / 固定几天）+ 折叠步进器或 7 天星期按钮。
class TodoHabitScheduleField extends StatelessWidget {
  const TodoHabitScheduleField({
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
    final narrowWeekday = DateFormat('EEEEE', l10n.localeName);
    final stepperBg = glassField?.fill ?? scheme.surfaceContainerLow;
    final morphDuration = ExpressiveMotion.duration(
      context,
      ExpressiveMotion.standard,
    );

    Widget freqChip(TodoHabitScheduleKind kind, String label) {
      final on = draft.scheduleKind == kind;
      return HabitPressable(
        onTap: () => onChanged(draft.copyWith(scheduleKind: kind)),
        minHeight: 40,
        borderRadius: on ? 12 : 20,
        pressedRadius: 12,
        backgroundColor: on
            ? scheme.secondaryContainer
            : (glassField?.fill ?? Colors.transparent),
        border: Border.all(
          color: on
              ? scheme.secondaryContainer
              : glassField != null
              ? scheme.outline.withValues(alpha: 0.28)
              : scheme.outlineVariant,
          width: 0.9,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 16),
        semanticPressed: on,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            if (on) ...<Widget>[
              FaIcon(
                FontAwesomeIcons.check,
                size: 12,
                color: scheme.onSecondaryContainer,
              ),
              const SizedBox(width: 6),
            ],
            Text(
              label,
              style: theme.textTheme.labelLarge?.copyWith(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: on
                    ? scheme.onSecondaryContainer
                    : scheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        TodoHabitEditorLabel(l10n.todoHabitScheduleLabel),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            freqChip(TodoHabitScheduleKind.daily, l10n.todoHabitScheduleDaily),
            freqChip(
              TodoHabitScheduleKind.timesPerWeek,
              l10n.todoHabitScheduleTimes,
            ),
            freqChip(
              TodoHabitScheduleKind.weekdays,
              l10n.todoHabitScheduleWeekdays,
            ),
          ],
        ),
        HabitFold(
          open: draft.scheduleKind == TodoHabitScheduleKind.timesPerWeek,
          child: Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Row(
              children: <Widget>[
                Text(
                  l10n.todoHabitScheduleWeeklyPrefix,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontSize: 14,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(width: 12),
                HabitPressable(
                  onTap: draft.times > 1
                      ? () => onChanged(draft.copyWith(times: draft.times - 1))
                      : null,
                  minWidth: 40,
                  minHeight: 40,
                  borderRadius: 20,
                  pressedRadius: 12,
                  backgroundColor: stepperBg,
                  child: SizedBox(
                    width: 40,
                    height: 40,
                    child: Center(
                      child: FaIcon(
                        FontAwesomeIcons.minus,
                        size: 13,
                        color: draft.times > 1
                            ? scheme.onSurface
                            : scheme.onSurfaceVariant.withValues(alpha: 0.4),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                SizedBox(
                  width: 24,
                  child: Text(
                    '${draft.times}',
                    textAlign: TextAlign.center,
                    style: habitDigitsStyle(
                      theme.textTheme.titleLarge,
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                      color: scheme.onSurface,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                HabitPressable(
                  onTap: draft.times < 6
                      ? () => onChanged(draft.copyWith(times: draft.times + 1))
                      : null,
                  minWidth: 40,
                  minHeight: 40,
                  borderRadius: 20,
                  pressedRadius: 12,
                  backgroundColor: stepperBg,
                  child: SizedBox(
                    width: 40,
                    height: 40,
                    child: Center(
                      child: FaIcon(
                        FontAwesomeIcons.plus,
                        size: 13,
                        color: draft.times < 6
                            ? scheme.onSurface
                            : scheme.onSurfaceVariant.withValues(alpha: 0.4),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Flexible(
                  child: Text(
                    l10n.todoHabitScheduleAnyDays,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontSize: 14,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        HabitFold(
          open: draft.scheduleKind == TodoHabitScheduleKind.weekdays,
          child: Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: <Widget>[
                for (var wd = DateTime.monday; wd <= DateTime.sunday; wd++)
                  () {
                    final on = draft.weekdays.contains(wd);
                    return Semantics(
                      button: true,
                      selected: on,
                      label: TodoLabels.weekdayName(l10n, wd),
                      child: Material(
                        type: MaterialType.transparency,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(on ? 14 : 22),
                          onTap: () {
                            final next = draft.weekdays.toSet();
                            if (on) {
                              if (next.length <= 1) return;
                              next.remove(wd);
                            } else {
                              next.add(wd);
                            }
                            onChanged(draft.copyWith(weekdays: next));
                          },
                          child: AnimatedContainer(
                            duration: morphDuration,
                            curve: ExpressiveMotion.habitPressCurve,
                            width: 44,
                            height: 44,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: on ? colors.accent : stepperBg,
                              borderRadius: BorderRadius.circular(on ? 14 : 22),
                            ),
                            child: Text(
                              // 2026-06-01 是周一。
                              narrowWeekday.format(DateTime(2026, 6, wd)),
                              style: theme.textTheme.labelLarge?.copyWith(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                color: on
                                    ? colors.onAccent
                                    : scheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  }(),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// 怎么算达成（48dp 连接按钮：每天各自达成 | 按周累计）+ 说明句。
class TodoHabitBasisField extends StatelessWidget {
  const TodoHabitBasisField({
    super.key,
    required this.draft,
    required this.onChanged,
  });

  final TodoHabitDraft draft;
  final ValueChanged<TodoHabitDraft> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final glassField = AppGlassField.of(context);
    final idleBg = glassField?.fill ?? scheme.surfaceContainerLow;
    final isDay = draft.period == TodoHabitPeriod.day;
    final labelStyle = theme.textTheme.labelLarge?.copyWith(
      fontSize: 14,
      fontWeight: FontWeight.w700,
    );
    final built = draft.build();
    final goalText = built != null
        ? TodoHabitFormat.value(l10n, built, built.goal)
        : draft.goalText.trim();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        TodoHabitEditorLabel(l10n.todoHabitBasisLabel),
        HabitConnectedBar(
          height: 48,
          items: <HabitConnectedBarItem>[
            HabitConnectedBarItem(
              selected: isDay,
              background: isDay ? scheme.primary : idleBg,
              foreground: isDay ? scheme.onPrimary : scheme.onSurface,
              onTap: () =>
                  onChanged(draft.copyWith(period: TodoHabitPeriod.day)),
              child: Text(
                l10n.todoHabitBasisDaily,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: labelStyle?.copyWith(
                  color: isDay ? scheme.onPrimary : scheme.onSurface,
                ),
              ),
            ),
            HabitConnectedBarItem(
              selected: !isDay,
              background: !isDay ? scheme.primary : idleBg,
              foreground: !isDay ? scheme.onPrimary : scheme.onSurface,
              onTap: () =>
                  onChanged(draft.copyWith(period: TodoHabitPeriod.week)),
              child: Text(
                l10n.todoHabitBasisWeekly,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: labelStyle?.copyWith(
                  color: !isDay ? scheme.onPrimary : scheme.onSurface,
                ),
              ),
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
          child: Text(
            isDay
                ? l10n.todoHabitBasisDailyDesc
                : l10n.todoHabitBasisWeeklyDesc(goalText),
            style: theme.textTheme.bodySmall?.copyWith(
              fontSize: 12.5,
              height: 1.4,
              color: scheme.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }
}
