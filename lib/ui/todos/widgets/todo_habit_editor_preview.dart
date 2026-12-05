import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../../app/theme/app_effects.dart';
import '../../../app/theme/expressive_surfaces.dart';
import '../../../core/database/app_database.dart';
import '../../../core/services/todo_reminders/todo_habit_format.dart';
import '../../app_surface/widgets/app_glass_field.dart';
import '../viewmodels/todo_habit_draft.dart';
import '../viewmodels/todo_habit_style.dart';
import 'todo_habit_motion.dart';
import 'todo_habit_ring.dart';

/// 打卡编辑面板顶部的 188dp 实时预览台（对齐设计稿《新建打卡》）：
///
/// 随名称、图标、颜色、打卡方式、目标、快捷加量与频率实时更新，向用户展示该打卡
/// 在“今日打卡”区块里呈现为表达力卡片还是 56dp 打勾胶囊。
class TodoHabitEditorPreview extends StatelessWidget {
  const TodoHabitEditorPreview({
    super.key,
    required this.title,
    required this.draft,
  });

  final String title;
  final TodoHabitDraft draft;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final glassField = AppGlassField.of(context);
    final colors = TodoHabitStyle.colorsOf(draft.colorKey, scheme);
    final isSingleCheck =
        draft.kind == TodoHabitKind.check && draft.checkGoal <= 1;
    final nameShown = title.trim().isEmpty
        ? l10n.todoHabitUntitledPreview
        : title.trim();

    return Container(
      height: 188,
      decoration: BoxDecoration(
        color: glassField?.fill ?? scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(28),
        border: switch (glassField?.border) {
          final BorderSide side => Border.fromBorderSide(side),
          null => null,
        },
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          if (isSingleCheck)
            _CheckPillPreview(
              name: nameShown,
              freqText: _freqSummary(l10n),
              colors: colors,
            )
          else
            _CardPreview(name: nameShown, draft: draft, colors: colors),
          const SizedBox(height: 10),
          Text(
            l10n.todoHabitPreviewCaption,
            style: theme.textTheme.labelSmall?.copyWith(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  String _freqSummary(AppLocalizations l10n) {
    final built = draft.build();
    if (built != null) return TodoHabitFormat.schedule(l10n, built);
    return switch (draft.scheduleKind) {
      TodoHabitScheduleKind.daily => l10n.todoHabitScheduleDaily,
      TodoHabitScheduleKind.timesPerWeek => l10n.todoHabitTimesPerWeek(
        draft.times,
      ),
      TodoHabitScheduleKind.weekdays => l10n.todoHabitScheduleWeekdays,
    };
  }
}

class _CardPreview extends StatelessWidget {
  const _CardPreview({
    required this.name,
    required this.draft,
    required this.colors,
  });

  final String name;
  final TodoHabitDraft draft;
  final TodoHabitColors colors;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final cardColor = ExpressiveSurfaces.cardColor(scheme);
    final goal = _goalSuffix(l10n);
    final actionText = _actionLabel(l10n);

    return Container(
      width: 186,
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: scheme.outlineVariant.withValues(alpha: 0.35),
          width: 0.8,
        ),
        boxShadow: AppEffects.restingCardShadow(scheme),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              TodoHabitRing(
                fraction: 0.62,
                settled: false,
                colors: colors,
                icon: draft.effectiveIcon.data,
                size: 52,
                strokeWidth: 4.5,
              ),
              const Spacer(),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 96),
                child: Container(
                  height: 44,
                  padding: const EdgeInsets.symmetric(horizontal: 11),
                  decoration: BoxDecoration(
                    color: colors.container,
                    borderRadius: BorderRadius.circular(22),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      if (draft.kind == TodoHabitKind.duration) ...<Widget>[
                        FaIcon(
                          FontAwesomeIcons.play,
                          size: 10,
                          color: colors.onContainer,
                        ),
                        const SizedBox(width: 4),
                      ],
                      Flexible(
                        child: Text(
                          actionText,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelLarge?.copyWith(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: colors.onContainer,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.titleSmall?.copyWith(
              fontSize: 15,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 4),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: <Widget>[
              Text(
                '0',
                style: habitDigitsStyle(
                  theme.textTheme.headlineSmall,
                  fontSize: 26,
                  fontWeight: FontWeight.w700,
                  height: 1.15,
                  color: scheme.onSurface,
                ),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  goal,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontSize: 13,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  String _actionLabel(AppLocalizations l10n) {
    if (draft.kind == TodoHabitKind.duration) return l10n.todoHabitStartTimer;
    if (draft.kind == TodoHabitKind.check) return '+1';
    final presets = draft.parsedPresets;
    final amount = presets.isNotEmpty
        ? presets.first
        : TodoHabitDraft.stepForUnit(draft.unitText);
    final unit = draft.unitText.trim();
    return unit.isEmpty
        ? '+${TodoHabitFormat.number(amount)}'
        : '+${TodoHabitFormat.number(amount)} $unit';
  }

  String _goalSuffix(AppLocalizations l10n) {
    final built = draft.build();
    if (built != null) {
      return '/ ${TodoHabitFormat.value(l10n, built, built.goal)}';
    }
    if (draft.kind == TodoHabitKind.duration) {
      final t = draft.goalText.trim().isEmpty ? '15' : draft.goalText.trim();
      return '/ $t ${l10n.todoHabitMinutesUnit}';
    }
    final numText = draft.goalText.trim().isEmpty ? '—' : draft.goalText.trim();
    final unit = draft.unitText.trim();
    return unit.isEmpty ? '/ $numText' : '/ $numText $unit';
  }
}

class _CheckPillPreview extends StatelessWidget {
  const _CheckPillPreview({
    required this.name,
    required this.freqText,
    required this.colors,
  });

  final String name;
  final String freqText;
  final TodoHabitColors colors;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final cardColor = ExpressiveSurfaces.cardColor(scheme);
    return Container(
      width: 204,
      height: 56,
      padding: const EdgeInsets.fromLTRB(12, 0, 14, 0),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(28),
        border: Border.all(
          color: scheme.outlineVariant.withValues(alpha: 0.35),
          width: 0.8,
        ),
        boxShadow: AppEffects.restingCardShadow(scheme),
      ),
      child: Row(
        children: <Widget>[
          TodoHabitCheckMorph(checked: false, colors: colors, size: 30),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                    height: 1.2,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  freqText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(
                    fontSize: 11.5,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
