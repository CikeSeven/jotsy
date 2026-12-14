import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../../core/services/home_widgets/home_widget_content.dart';
import '../../../core/services/todo_reminders/todo_habit_format.dart';
import '../../../l10n/app_localizations.dart';
import '../../settings/widgets/settings_card_group.dart';
import '../../settings/widgets/settings_option_tiles.dart';
import '../../todos/providers/todo_habit_providers.dart';
import '../../todos/viewmodels/todo_habit_board.dart';
import '../../todos/viewmodels/todo_habit_style.dart';
import '../../widgets/expressive_button_group.dart';

/// 打卡小组件的内容选项：显示一项还是今天全部、选定哪一项，以及点圆环时的行为。
class HomeWidgetHabitsOptions extends ConsumerWidget {
  const HomeWidgetHabitsOptions({
    super.key,
    required this.content,
    required this.onChanged,
  });

  final HabitsWidgetContent content;
  final ValueChanged<HabitsWidgetContent> onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final active =
        ref.watch(todoHabitBoardProvider)?.active ?? const <TodoHabitEntry>[];
    final effectiveId = active.any((entry) => entry.id == content.habitId)
        ? content.habitId
        : active.firstOrNull?.id;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      children: <Widget>[
        SettingsCardGroup(
          children: <Widget>[
            SettingsChoiceTile(
              title: l10n.homeWidgetHabitsMode,
              child: ExpressiveButtonGroup<HabitsWidgetMode>(
                minSegmentWidth: 88,
                segments: <ButtonSegment<HabitsWidgetMode>>[
                  ButtonSegment(
                    value: HabitsWidgetMode.single,
                    label: Text(l10n.homeWidgetHabitsModeSingle),
                  ),
                  ButtonSegment(
                    value: HabitsWidgetMode.today,
                    label: Text(l10n.homeWidgetHabitsModeToday),
                  ),
                ],
                selected: <HabitsWidgetMode>{content.mode},
                onSelectionChanged: (Set<HabitsWidgetMode> value) {
                  final next = value.first;
                  onChanged(
                    content.copyWith(
                      mode: next,
                      habitId:
                          next == HabitsWidgetMode.single &&
                              content.habitId == null &&
                              active.isNotEmpty
                          ? () => active.first.id
                          : null,
                    ),
                  );
                },
              ),
            ),
            SettingsChoiceTile(
              title: l10n.homeWidgetHabitsTapRing,
              child: ExpressiveButtonGroup<HabitsTapAction>(
                minSegmentWidth: 88,
                segments: <ButtonSegment<HabitsTapAction>>[
                  ButtonSegment(
                    value: HabitsTapAction.log,
                    label: Text(l10n.homeWidgetHabitsTapLog),
                  ),
                  ButtonSegment(
                    value: HabitsTapAction.open,
                    label: Text(l10n.homeWidgetHabitsTapOpen),
                  ),
                ],
                selected: <HabitsTapAction>{content.tapAction},
                onSelectionChanged: (Set<HabitsTapAction> value) =>
                    onChanged(content.copyWith(tapAction: value.first)),
              ),
            ),
          ],
        ),
        if (content.mode == HabitsWidgetMode.single) ...<Widget>[
          const SizedBox(height: 16),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
            child: Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                Text(
                  l10n.homeWidgetHabitsPick,
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: scheme.onSurface,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  l10n.homeWidgetHabitsPickHint,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          SettingsCardGroup(
            children: <Widget>[
              if (active.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        l10n.homeWidgetHabitsEmptyTitle,
                        style: theme.textTheme.titleSmall,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        l10n.homeWidgetHabitsEmptyHint,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                )
              else
                for (final entry in active)
                  _HabitPickRow(
                    entry: entry,
                    selected: entry.id == effectiveId,
                    onTap: () =>
                        onChanged(content.copyWith(habitId: () => entry.id)),
                  ),
            ],
          ),
        ],
      ],
    );
  }
}

class _HabitPickRow extends StatelessWidget {
  const _HabitPickRow({
    required this.entry,
    required this.selected,
    required this.onTap,
  });

  final TodoHabitEntry entry;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = TodoHabitStyle.colorsOf(entry.habit.colorKey, scheme);
    final icon = TodoHabitStyle.iconOf(entry.habit);

    return ListTile(
      onTap: onTap,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
      leading: Container(
        width: 36,
        height: 36,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: colors.container,
          shape: BoxShape.circle,
        ),
        child: FaIcon(icon.data, size: 14, color: colors.onContainer),
      ),
      title: Text(
        entry.row.title.trim(),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: theme.textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w500),
      ),
      subtitle: Text(
        TodoHabitFormat.summary(l10n, entry.habit),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: theme.textTheme.bodySmall?.copyWith(
          color: scheme.onSurfaceVariant,
        ),
      ),
      trailing: FaIcon(
        selected ? FontAwesomeIcons.circleDot : FontAwesomeIcons.circle,
        size: 18,
        color: selected ? scheme.primary : scheme.onSurfaceVariant,
      ),
    );
  }
}
