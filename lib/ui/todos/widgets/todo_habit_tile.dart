import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../../app/theme/app_radii.dart';
import '../../../app/theme/expressive_motion.dart';
import '../../../app/theme/expressive_surfaces.dart';
import '../../../core/database/app_database.dart';
import '../../../core/services/todo_reminders/todo_habit_format.dart';
import '../../app_surface/widgets/app_card_surface.dart';
import '../../app_surface/widgets/app_glass_scope.dart';
import '../../app_surface/widgets/app_glass_surface.dart';
import '../../widgets/animated_rolling_text.dart';
import '../viewmodels/todo_habit_board.dart';
import '../viewmodels/todo_habit_style.dart';
import 'todo_habit_motion.dart';
import 'todo_habit_ring.dart';
import 'todo_time_picker.dart';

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

/// 进度环与卡片该不该变成“打完”的完成态：只有“至少”达到目标的才算；“至多”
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

/// “今日打卡”2 列卡片网格里的一张表达力卡片（对齐设计稿《今天 · 打卡区》浅/深色）：
///
/// - 顶行：左侧 52dp 波浪进度环（未达成露图标，达成弹出九瓣强调色饼干 + 描边对勾），
///   右侧 44dp 按压形变胶囊按钮（计量为 `+步长`，计时为 `▶ 开始` / `● 专注中`）；
/// - 底区：打卡名 + 火焰连续天数，下方 26px Roboto Flex 逐位滚动数值 + `/ 目标`；
/// - 达成后整卡底色平滑补间到打卡容器色，按钮底色反转为卡片表面色，原地变形不换位。
class TodoHabitTile extends StatelessWidget {
  const TodoHabitTile({
    super.key,
    required this.entry,
    required this.onOpen,
    required this.onQuickLog,
    this.focusEnabled = false,
    this.focusing = false,
    this.onStartFocus,
  });

  final TodoHabitEntry entry;
  final VoidCallback onOpen;
  final VoidCallback onQuickLog;
  final bool focusEnabled;
  final bool focusing;
  final VoidCallback? onStartFocus;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final glass = AppCardSurface.isGlass(context);
    final colors = todoHabitColorsOf(entry, scheme);
    final settled = todoHabitRingSettled(entry);
    final current = entry.progress.current;
    final streak = entry.progress.currentStreak;
    final weeklyStreak = entry.progress.streakUnit == TodoHabitStreakUnit.week;
    final isTimer =
        entry.habit.kind == TodoHabitKind.duration &&
        focusEnabled &&
        onStartFocus != null;

    final fg = (!glass && settled) ? colors.onContainer : scheme.onSurface;
    final sub = (!glass && settled)
        ? colors.onContainer.withValues(alpha: 0.85)
        : scheme.onSurfaceVariant;
    final cardColor = ExpressiveSurfaces.cardColor(scheme);
    final bg = settled ? colors.container : cardColor;
    final borderColor = settled
        ? colors.container
        : ExpressiveSurfaces.cardBorderColor(scheme);

    final body = Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: <Widget>[
              TodoHabitRing(
                fraction: current.fraction,
                settled: settled,
                colors: colors,
                icon: TodoHabitStyle.iconOf(entry.habit).data,
                size: 52,
                strokeWidth: 4.5,
              ),
              const SizedBox(width: 6),
              Flexible(
                child: TodoHabitQuickButton(
                  entry: entry,
                  colors: colors,
                  settled: settled,
                  isTimer: isTimer,
                  focusing: focusing,
                  onPressed: isTimer ? onStartFocus! : onQuickLog,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  entry.row.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: fg,
                  ),
                ),
              ),
              if (streak > 0) ...<Widget>[
                const SizedBox(width: 6),
                FaIcon(FontAwesomeIcons.fire, size: 11, color: sub),
                const SizedBox(width: 2),
                AnimatedRollingText.sentence(
                  weeklyStreak
                      ? l10n.todoHabitStreakWeeks(streak)
                      : l10n.todoHabitStreakDays(streak),
                  number: streak,
                  style: habitDigitsStyle(
                    theme.textTheme.labelSmall,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: sub,
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 4),
          if (entry.restToday)
            Text(
              l10n.todoHabitRestLabel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
                color: sub,
              ),
            )
          else
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: <Widget>[
                AnimatedRollingText(
                  TodoHabitFormat.number(current.value),
                  style: habitDigitsStyle(
                    theme.textTheme.headlineSmall,
                    fontSize: 26,
                    fontWeight: FontWeight.w700,
                    height: 1.15,
                    color: fg,
                  ),
                ),
                const SizedBox(width: 4),
                Flexible(
                  child: Text(
                    '/ ${TodoHabitFormat.value(l10n, entry.habit, current.goal)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontSize: 13,
                      color: sub,
                    ),
                  ),
                ),
              ],
            ),
        ],
      ),
    );

    final radius = const BorderRadius.all(Radius.circular(AppRadii.card));
    final Widget surface = glass
        ? AppGlassSurface(
            component: AppGlassComponent.cards,
            borderRadius: radius,
            shadow: false,
            child: Material(
              type: MaterialType.transparency,
              borderRadius: radius,
              clipBehavior: Clip.antiAlias,
              child: InkWell(onTap: onOpen, borderRadius: radius, child: body),
            ),
          )
        : AnimatedContainer(
            duration: ExpressiveMotion.duration(context, ExpressiveMotion.long),
            curve: ExpressiveMotion.habitEffectsCurve,
            decoration: BoxDecoration(
              color: bg,
              borderRadius: radius,
              border: Border.all(color: borderColor, width: 0.8),
            ),
            child: Material(
              type: MaterialType.transparency,
              borderRadius: radius,
              clipBehavior: Clip.antiAlias,
              child: InkWell(onTap: onOpen, borderRadius: radius, child: body),
            ),
          );

    return Semantics(
      button: true,
      label: '${entry.row.title}, ${todoHabitTodayText(l10n, entry)}',
      child: surface,
    );
  }
}

/// 今日打卡卡片右上角的 44dp 按压形变胶囊按钮：
/// - 计量 / 多次打勾：`+ 250 ml`（无快捷加量时显示 `+ 记一笔`）；
/// - 计时（专注开启）：`▶ 开始`（正在专注此打卡时为呼吸圆点 + `专注中`）；
/// - 达成后底色从容器色切回卡片表面色，仍可继续加量。
class TodoHabitQuickButton extends StatelessWidget {
  const TodoHabitQuickButton({
    super.key,
    required this.entry,
    required this.colors,
    required this.settled,
    required this.onPressed,
    this.isTimer = false,
    this.focusing = false,
  });

  final TodoHabitEntry entry;
  final TodoHabitColors colors;
  final bool settled;
  final VoidCallback onPressed;
  final bool isTimer;
  final bool focusing;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final habit = entry.habit;
    final background = settled
        ? ExpressiveSurfaces.cardColor(scheme)
        : colors.container;
    final foreground = colors.onContainer;

    final String label;
    final String tooltip;
    if (isTimer) {
      label = focusing ? l10n.todoHabitFocusing : l10n.todoHabitStartTimer;
      tooltip = focusing ? l10n.todoFocusBackToPage : l10n.todoFocusAction;
    } else if (habit.kind == TodoHabitKind.check) {
      label = '1';
      tooltip = l10n.todoHabitCheckIn;
    } else if (habit.presets.isNotEmpty) {
      final step = habit.presets.first;
      label = habit.kind == TodoHabitKind.duration
          ? '${TodoHabitFormat.number(step)} ${l10n.todoFocusMinuteUnit}'
          : TodoHabitFormat.value(l10n, habit, step);
      tooltip = TodoHabitFormat.increment(l10n, habit, step);
    } else {
      label = l10n.todoHabitLogOne;
      tooltip = l10n.todoHabitLogCustomTitle;
    }

    return Tooltip(
      message: tooltip,
      child: HabitPressable(
        onTap: onPressed,
        borderRadius: 22,
        pressedRadius: 12,
        pressedScale: 0.95,
        backgroundColor: background,
        minHeight: 44,
        padding: const EdgeInsetsDirectional.fromSTEB(10, 0, 12, 0),
        semanticLabel: tooltip,
        child: SizedBox(
          height: 44,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              if (isTimer && focusing)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: HabitPulseDot(color: foreground, size: 8),
                )
              else if (isTimer)
                FaIcon(FontAwesomeIcons.play, size: 12, color: foreground)
              else
                FaIcon(FontAwesomeIcons.plus, size: 13, color: foreground),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelLarge?.copyWith(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: foreground,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 今日打卡底部的 56dp 打勾型胶囊（对齐设计稿《今天 · 打卡区》“吃维生素 / 早睡”）：
/// 点按切换打卡状态（外圈淡出 → 八瓣饼干弹簧弹出 + 对勾描出 + 整颗胶囊补间到容器色），
/// 长按打开打卡详情。
class TodoHabitCheckPill extends StatelessWidget {
  const TodoHabitCheckPill({
    super.key,
    required this.entry,
    required this.onToggle,
    required this.onOpen,
  });

  final TodoHabitEntry entry;
  final VoidCallback onToggle;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final glass = AppCardSurface.isGlass(context);
    final colors = todoHabitColorsOf(entry, scheme);
    final settled = todoHabitRingSettled(entry);
    final streak = entry.progress.currentStreak;
    final weeklyStreak = entry.progress.streakUnit == TodoHabitStreakUnit.week;

    final fg = (!glass && settled) ? colors.onContainer : scheme.onSurface;
    final sub = (!glass && settled)
        ? colors.onContainer.withValues(alpha: 0.85)
        : scheme.onSurfaceVariant;
    final bg = settled
        ? colors.container
        : ExpressiveSurfaces.cardColor(scheme);
    final borderColor = settled
        ? colors.container
        : ExpressiveSurfaces.cardBorderColor(scheme);

    final String meta;
    if (entry.restToday) {
      meta = l10n.todoHabitRestLabel;
    } else if (settled) {
      meta = streak > 0
          ? (weeklyStreak
                ? l10n.todoHabitCheckedWeekStreak(streak)
                : l10n.todoHabitCheckedStreak(streak))
          : l10n.todoHabitChecked;
    } else {
      final schedule = TodoHabitFormat.schedule(l10n, entry.habit);
      final fixed = entry.habit.reminders.fixedMinutes;
      meta = fixed.isNotEmpty
          ? '${todoTimeOfDay(fixed.first).format(context)} · $schedule'
          : schedule;
    }

    final inner = SizedBox(
      height: 56,
      child: Row(
        children: <Widget>[
          TodoHabitCheckMorph(checked: settled, colors: colors, size: 30),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  entry.row.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                    color: fg,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  meta,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(
                    fontSize: 11.5,
                    color: sub,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );

    if (glass) {
      return Semantics(
        button: true,
        toggled: settled,
        label: '${entry.row.title}, $meta',
        child: AppGlassSurface(
          component: AppGlassComponent.cards,
          borderRadius: BorderRadius.circular(28),
          shadow: false,
          child: Material(
            type: MaterialType.transparency,
            borderRadius: BorderRadius.circular(28),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onToggle,
              onLongPress: onOpen,
              borderRadius: BorderRadius.circular(28),
              child: Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(12, 0, 14, 0),
                child: inner,
              ),
            ),
          ),
        ),
      );
    }

    return HabitPressable(
      onTap: onToggle,
      onLongPress: onOpen,
      borderRadius: 28,
      pressedRadius: 12,
      pressedScale: 0.95,
      minHeight: 56,
      backgroundColor: bg,
      border: Border.all(color: borderColor, width: 0.8),
      padding: const EdgeInsetsDirectional.fromSTEB(12, 0, 14, 0),
      semanticLabel: '${entry.row.title}, $meta',
      semanticPressed: settled,
      child: inner,
    );
  }
}
