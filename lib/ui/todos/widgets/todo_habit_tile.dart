import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../../app/theme/app_spacing.dart';
import '../../../app/theme/expressive_motion.dart';
import '../../../core/database/app_database.dart';
import '../viewmodels/todo_habit_board.dart';
import '../../../core/services/todo_reminders/todo_habit_format.dart';
import '../viewmodels/todo_habit_style.dart';
import 'todo_habit_ring.dart';

/// 一个打卡在今天的配色（见 [todoHabitColors]）。
TodoHabitColors todoHabitColorsOf(TodoHabitEntry entry, ColorScheme scheme) =>
    todoHabitColors(entry.habit, scheme, over: entry.progress.current.over);

/// 打卡的配色；“至多”超了（[over]）时弧线换成 `error`，提醒超量。
TodoHabitColors todoHabitColors(
  TodoHabit habit,
  ColorScheme scheme, {
  required bool over,
}) {
  final colors = TodoHabitStyle.colorsOf(habit.colorKey, scheme);
  if (!over) return colors;
  return TodoHabitColors(
    accent: scheme.error,
    onAccent: scheme.onError,
    container: colors.container,
    onContainer: colors.onContainer,
    track: scheme.error.withValues(alpha: 0.16),
  );
}

/// 进度环该不该变成“打完”的饼干形：只有“至少”达到目标的才算；“至多”
/// 的整天都在“还没超”，不提前庆祝；请了休息的也不算完成。
bool todoHabitRingSettled(TodoHabitEntry entry) =>
    entry.habit.atLeast && !entry.restToday && entry.settledToday;

/// 今天的进度说法：休息为“休息”，其余为“750 / 2000 ml”。
String todoHabitTodayText(AppLocalizations l10n, TodoHabitEntry entry) {
  if (entry.restToday) return l10n.todoHabitRestLabel;
  final current = entry.progress.current;
  return TodoHabitFormat.progress(
    l10n,
    entry.habit,
    current.value,
    current.goal,
  );
}

/// “今日打卡”里的一格：进度环（右下角是记一次的小圆钮）、名字、今天的
/// 进度。点格子打开详情，点小圆钮记一次（[onQuickLog]）。
class TodoHabitTile extends StatelessWidget {
  const TodoHabitTile({
    super.key,
    required this.entry,
    required this.onOpen,
    required this.onQuickLog,
  });

  static const double width = 92;

  final TodoHabitEntry entry;
  final VoidCallback onOpen;
  final VoidCallback onQuickLog;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = todoHabitColorsOf(entry, scheme);
    final settled = todoHabitRingSettled(entry);
    return Semantics(
      button: true,
      label: '${entry.row.title}, ${todoHabitTodayText(l10n, entry)}',
      excludeSemantics: false,
      child: InkWell(
        onTap: onOpen,
        borderRadius: BorderRadius.circular(20),
        child: SizedBox(
          width: width,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.s),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Stack(
                  clipBehavior: Clip.none,
                  children: <Widget>[
                    TodoHabitRing(
                      fraction: entry.progress.current.fraction,
                      settled: settled,
                      colors: colors,
                      icon: TodoHabitStyle.iconOf(entry.habit).data,
                      size: 60,
                    ),
                    PositionedDirectional(
                      end: -6,
                      bottom: -4,
                      child: TodoHabitQuickButton(
                        entry: entry,
                        colors: colors,
                        settled: settled,
                        onPressed: onQuickLog,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.s),
                Text(
                  entry.row.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  todoHabitTodayText(l10n, entry),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: settled ? colors.accent : scheme.onSurfaceVariant,
                    fontFeatures: const <FontFeature>[
                      FontFeature.tabularFigures(),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 记一次的小圆钮：没打完时是强调色实心“＋”（打勾为对勾），打完后退成
/// 色调底，仍可再记。图标切换以 `fast` 交叉淡入。
class TodoHabitQuickButton extends StatelessWidget {
  const TodoHabitQuickButton({
    super.key,
    required this.entry,
    required this.colors,
    required this.settled,
    required this.onPressed,
    this.size = 30,
  });

  final TodoHabitEntry entry;
  final TodoHabitColors colors;
  final bool settled;
  final VoidCallback onPressed;
  final double size;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final habit = entry.habit;
    final background = settled ? colors.container : colors.accent;
    final foreground = settled ? colors.onContainer : colors.onAccent;
    final tooltip = habit.kind == TodoHabitKind.check
        ? l10n.todoHabitCheckIn
        : habit.presets.isNotEmpty
        ? TodoHabitFormat.increment(l10n, habit, habit.presets.first)
        : l10n.todoHabitLogCustomTitle;
    return Tooltip(
      message: tooltip,
      child: Material(
        color: background,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          child: SizedBox.square(
            dimension: size,
            child: Center(
              child: AnimatedSwitcher(
                duration: ExpressiveMotion.duration(
                  context,
                  ExpressiveMotion.fast,
                ),
                child: FaIcon(
                  habit.kind == TodoHabitKind.check && !settled
                      ? FontAwesomeIcons.check
                      : FontAwesomeIcons.plus,
                  key: ValueKey<bool>(settled),
                  size: size * 0.42,
                  color: foreground,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
