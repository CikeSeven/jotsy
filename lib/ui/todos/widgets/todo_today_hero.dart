import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../../app/theme/app_spacing.dart';
import '../../../app/theme/expressive_motion.dart';
import '../../app_surface/widgets/app_glass_field.dart';
import '../../widgets/animated_rolling_text.dart';
import '../../widgets/expressive_icon_swap.dart';
import '../viewmodels/todo_groups.dart';
import 'todo_habit_motion.dart';
import 'todo_habit_ring.dart';
import 'todo_labels.dart';

/// 今天与全部视图共用的今日概览卡内容（对齐设计稿《今天 · 打卡区》）：
/// - 眉线：`13px w600 onSurfaceVariant`（日期与星期）；
/// - 主句：`22px w700`（“还有 N 件” / 做完了 / 没有安排），数字逐位滚动；
/// - 胶囊行：逾期（有则显示）、`打卡 done/total`（有今日打卡时，`secondaryContainer`）、
///   `待办 done/total`（有今日待办时，`surfaceContainerLow`）、“接下来”里的
///   `7 天内截止 N`（[soonCount] 大于 0 时，`primaryContainer`）与可点的 `成就 ›`
///   （`tertiaryContainer`）；
/// - 右侧：56dp 首尾留白波浪总进度环（合并今日待办与打卡进度，Roboto Flex 数字）。
///
/// “今天清零”：正看着的时候完成了今天的最后一件待办，进度环合拢后轻弹到 1.08、
/// 主句交叉淡入、配一次中等触觉；减少动画时直接到位。
class TodoTodayHero extends StatefulWidget {
  const TodoTodayHero({
    super.key,
    required this.today,
    required this.summary,
    this.habitCount,
    this.onOpenAchievements,
    this.onPlan,
    this.soonCount,
  });

  final DateTime today;
  final TodoTodaySummary summary;

  /// 今日打卡计数（`done / total`）；无今日打卡或 null 时不显示打卡胶囊。
  final ({int done, int total})? habitCount;

  /// 点击“成就 ›”胶囊进入成就页；null 时不显示该胶囊。
  final VoidCallback? onOpenAchievements;

  /// “规划今天”（有可规划的待办时由页面给出）。
  final VoidCallback? onPlan;

  /// “接下来”里明天起 7 天内截止的条数；null（其他视图）或 0 时不显示胶囊。
  final int? soonCount;

  @override
  State<TodoTodayHero> createState() => _TodoTodayHeroState();
}

class _TodoTodayHeroState extends State<TodoTodayHero>
    with SingleTickerProviderStateMixin {
  /// 清零时的轻弹：0 → 1，前一段等环合拢，后一段放大到 1.08 再回落。
  late final AnimationController _pop = AnimationController(
    vsync: this,
    value: 1,
  );

  static final Animatable<double> _popScale =
      TweenSequence<double>(<TweenSequenceItem<double>>[
        TweenSequenceItem<double>(tween: ConstantTween<double>(1), weight: 40),
        TweenSequenceItem<double>(
          tween: Tween<double>(
            begin: 1,
            end: 1.08,
          ).chain(CurveTween(curve: ExpressiveMotion.effects)),
          weight: 20,
        ),
        TweenSequenceItem<double>(
          tween: Tween<double>(
            begin: 1.08,
            end: 1,
          ).chain(CurveTween(curve: ExpressiveMotion.spatial)),
          weight: 40,
        ),
      ]);

  @override
  void didUpdateWidget(TodoTodayHero oldWidget) {
    super.didUpdateWidget(oldWidget);
    final before = oldWidget.summary;
    final now = widget.summary;
    final cleared =
        before.remaining > 0 &&
        now.remaining == 0 &&
        now.doneToday > before.doneToday;
    if (!cleared) return;
    unawaited(HapticFeedback.mediumImpact());
    final duration = ExpressiveMotion.duration(
      context,
      ExpressiveMotion.medium + ExpressiveMotion.standard,
    );
    if (duration == Duration.zero) return;
    _pop
      ..duration = duration
      ..forward(from: 0);
  }

  @override
  void dispose() {
    _pop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final glassField = AppGlassField.of(context);
    final summary = widget.summary;
    final today = widget.today;
    final habits = widget.habitCount;
    final hasHabits = habits != null && habits.total > 0;
    final allTodosDone = summary.remaining == 0 && summary.doneToday > 0;
    final combinedDone = summary.doneToday + (hasHabits ? habits.done : 0);
    final combinedTotal = summary.total + (hasHabits ? habits.total : 0);
    final combinedFraction = combinedTotal == 0
        ? 0.0
        : (combinedDone / combinedTotal).clamp(0.0, 1.0);
    final allCombinedDone = combinedTotal > 0 && combinedDone >= combinedTotal;

    final headline = summary.remaining > 0
        ? l10n.todoHeroRemaining(summary.remaining)
        : allTodosDone
        ? l10n.todoHeroAllDone
        : l10n.todoHeroNothing;

    final chips = <Widget>[
      if (summary.overdue > 0)
        _HeroChip(
          key: const ValueKey<String>('overdue'),
          text: l10n.todoHeroOverdue(summary.overdue),
          count: summary.overdue,
          background: scheme.errorContainer,
          foreground: scheme.onErrorContainer,
        ),
      if (hasHabits)
        _HeroChip(
          key: const ValueKey<String>('habits'),
          text: l10n.todoHeroHabitProgress(habits.done, habits.total),
          count: habits.done,
          background: scheme.secondaryContainer,
          foreground: scheme.onSecondaryContainer,
        ),
      if (summary.total > 0)
        _HeroChip(
          key: const ValueKey<String>('todos'),
          text: l10n.todoHeroTodoProgress(summary.doneToday, summary.total),
          count: summary.doneToday,
          background: glassField?.fill ?? scheme.surfaceContainerLow,
          foreground: scheme.onSurfaceVariant,
        ),
      if (widget.soonCount case final soon? when soon > 0)
        _HeroChip(
          key: const ValueKey<String>('soon'),
          text: l10n.todoHeroSoon(soon),
          count: soon,
          background: scheme.primaryContainer,
          foreground: scheme.onPrimaryContainer,
        ),
      if (widget.onOpenAchievements case final openAchievements?)
        _AchievementPill(
          label: l10n.todoAchievementsTitle,
          onTap: openAchievements,
        ),
    ];

    final headlineStyle = theme.textTheme.headlineSmall?.copyWith(
      fontSize: 22,
      fontWeight: FontWeight.w700,
      height: 1.25,
    );

    return Row(
      children: <Widget>[
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                l10n.todoHeroDate(
                  l10n.formatMonthDay(today),
                  TodoLabels.weekdayName(l10n, today.weekday, short: true),
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelLarge?.copyWith(
                  fontSize: 13,
                  color: scheme.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 6),
              // 还剩几件之间逐位滚动；换成别的说法（做完了 / 没有安排）时
              // 交叉淡入。
              AnimatedSwitcher(
                duration: ExpressiveMotion.duration(
                  context,
                  ExpressiveMotion.medium,
                ),
                switchInCurve: ExpressiveMotion.effects,
                switchOutCurve: ExpressiveMotion.exit,
                layoutBuilder: _stackStart,
                child: AnimatedRollingText.sentence(
                  key: ValueKey<int>(
                    summary.remaining > 0
                        ? 0
                        : allTodosDone
                        ? 1
                        : 2,
                  ),
                  headline,
                  number: summary.remaining > 0 ? summary.remaining : null,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: headlineStyle,
                ),
              ),
              if (chips.isNotEmpty) ...<Widget>[
                const SizedBox(height: 10),
                Wrap(spacing: 8, runSpacing: 6, children: chips),
              ],
              if (widget.onPlan case final onPlan?) ...<Widget>[
                const SizedBox(height: AppSpacing.xs),
                TextButton.icon(
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.s,
                    ),
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: onPlan,
                  icon: const FaIcon(
                    FontAwesomeIcons.wandMagicSparkles,
                    size: 13,
                  ),
                  label: Text(l10n.todoPlanToday),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(width: AppSpacing.l),
        ScaleTransition(
          scale: _pop.drive(_popScale),
          child: TodoWavyProgressRing(
            fraction: combinedFraction,
            color: scheme.primary,
            track: scheme.secondaryContainer,
            size: 56,
            strokeWidth: 5,
            waves: 9,
            amplitude: 1.6,
            trackGap: 0.05,
            center: ExpressiveIconSwap(
              switchKey: allCombinedDone,
              child: allCombinedDone
                  ? FaIcon(
                      FontAwesomeIcons.check,
                      size: 18,
                      color: scheme.primary,
                      semanticLabel: l10n.todoHeroAllDone,
                    )
                  : AnimatedRollingText(
                      '$combinedDone/$combinedTotal',
                      style: habitDigitsStyle(
                        theme.textTheme.labelMedium,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: scheme.onSurface,
                      ),
                    ),
            ),
          ),
        ),
      ],
    );
  }

  static Widget _stackStart(Widget? current, List<Widget> previous) => Stack(
    alignment: AlignmentDirectional.centerStart,
    children: <Widget>[...previous, ?current],
  );
}

class _HeroChip extends StatelessWidget {
  const _HeroChip({
    super.key,
    required this.text,
    required this.count,
    required this.background,
    required this.foreground,
  });

  final String text;
  final int count;
  final Color background;
  final Color foreground;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 24,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(12),
      ),
      child: AnimatedRollingText.sentence(
        text,
        number: count,
        style: Theme.of(context).textTheme.labelMedium?.copyWith(
          fontSize: 12,
          color: foreground,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

/// 成就快捷入口胶囊（对齐设计稿 `tertiaryContainer` 24dp 胶囊 + 右箭头）。
class _AchievementPill extends StatelessWidget {
  const _AchievementPill({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Material(
      color: scheme.tertiaryContainer,
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          height: 24,
          padding: const EdgeInsetsDirectional.fromSTEB(9, 0, 6, 0),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                label,
                style: theme.textTheme.labelMedium?.copyWith(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: scheme.onTertiaryContainer,
                ),
              ),
              const SizedBox(width: 2),
              FaIcon(
                FontAwesomeIcons.angleRight,
                size: 10,
                color: scheme.onTertiaryContainer,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
