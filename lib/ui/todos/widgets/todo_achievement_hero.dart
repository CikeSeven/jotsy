import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../../app/theme/expressive_motion.dart';
import '../../app_surface/widgets/app_card_surface.dart';
import '../../widgets/animated_rolling_text.dart';
import '../../widgets/width_layout_builder.dart';
import '../models/todo_focus_settings.dart';
import '../viewmodels/todo_achievements.dart';
import '../viewmodels/todo_habit_style.dart';
import '../viewmodels/todo_milestones.dart';
import 'todo_achievement_card.dart';
import 'todo_achievement_labels.dart';
import 'todo_focus_shapes.dart';
import 'todo_habit_motion.dart';
import 'todo_milestone_badge.dart';

/// 成就页顶上的大卡（对齐设计稿《成就》）：
///
/// 这个范围里有几天有动静（72px Roboto Flex 逐位滚动），下面一句连续天数。
/// 主色容器底，右上角一枚 250dp 十二瓣饼干形缓慢旋转（60s 一周；减少动画时静止）。
/// 玻璃材质下底色由玻璃决定，字改用普通前景色。
class TodoAchievementHero extends StatefulWidget {
  const TodoAchievementHero({
    super.key,
    required this.period,
    required this.streak,
    required this.focusEnabled,
    required this.revealed,
  });

  final TodoAchievementPeriod period;
  final int streak;
  final bool focusEnabled;

  /// 入场前先写 0，下一帧换成真数字，让数字逐位滚上去。
  final bool revealed;

  @override
  State<TodoAchievementHero> createState() => _TodoAchievementHeroState();
}

class _TodoAchievementHeroState extends State<TodoAchievementHero>
    with SingleTickerProviderStateMixin {
  late final AnimationController _spin = AnimationController(
    vsync: this,
    duration: ExpressiveMotion.achieveHeroSpinLoop,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (ExpressiveMotion.reduceMotion(context)) {
      _spin.stop();
    } else if (!_spin.isAnimating) {
      _spin.repeat();
    }
  }

  @override
  void dispose() {
    _spin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final glass = AppCardSurface.isGlass(context);
    final fg = glass ? scheme.onSurface : scheme.onPrimaryContainer;
    final decorColor = glass
        ? fg.withValues(alpha: 0.08)
        : scheme.primary.withValues(alpha: 0.12);
    final days = widget.revealed ? widget.period.totals.activeDays : 0;

    return AppCardSurface(
      shadow: false,
      color: scheme.primaryContainer,
      border: BorderSide.none,
      borderRadius: const BorderRadius.all(Radius.circular(28)),
      child: Stack(
        children: <Widget>[
          PositionedDirectional(
            end: -70,
            top: -36,
            child: IgnorePointer(
              child: AnimatedBuilder(
                animation: _spin,
                builder: (BuildContext context, Widget? child) =>
                    Transform.rotate(
                      angle: _spin.value * math.pi * 2,
                      child: child,
                    ),
                child: CustomPaint(
                  size: const Size.square(250),
                  painter: _DecorPainter(color: decorColor),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 22, 24, 22),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  TodoAchievementLabels.eyebrow(l10n, widget.period),
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: fg,
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: <Widget>[
                    AnimatedRollingText(
                      TodoAchievementLabels.integer(l10n, days),
                      style: habitDigitsStyle(
                        theme.textTheme.displayLarge,
                        fontSize: 72,
                        fontWeight: FontWeight.w800,
                        height: 1.15,
                        width: 120,
                        opticalSize: 96,
                        color: fg,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      l10n.todoAchieveDayUnit(days),
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        color: fg,
                      ),
                    ),
                  ],
                ),
                Text(
                  widget.focusEnabled
                      ? l10n.todoAchieveHeroCaption
                      : l10n.todoAchieveHeroCaptionNoFocus,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: fg,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  widget.streak > 0
                      ? l10n.todoAchieveHeroStreak(widget.streak)
                      : l10n.todoAchieveHeroStart,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontSize: 13,
                    color: fg.withValues(alpha: 0.85),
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

class _DecorPainter extends CustomPainter {
  const _DecorPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawPath(
      TodoFocusShapes.buildPath(
        TodoFocusShapes.radiiOf(TodoFocusShape.cookie12),
        cx: size.width / 2,
        cy: size.height / 2,
        radius: size.shortestSide * (110 / 250),
      ),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(covariant _DecorPainter old) => old.color != color;
}

/// 四格数字：完成待办、专注（开着时）、打卡、达成目标，各自写与上一段比
/// 的变化（“全部”写日均）。单数格时最后一格占整行。
class TodoAchievementTiles extends StatelessWidget {
  const TodoAchievementTiles({
    super.key,
    required this.period,
    required this.focusEnabled,
    required this.revealed,
  });

  final TodoAchievementPeriod period;
  final bool focusEnabled;
  final bool revealed;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final now = period.totals;
    final before = period.previous;
    String count(num value) =>
        TodoAchievementLabels.integer(l10n, value.round());
    String hours(num seconds) => TodoAchievementLabels.hours(seconds.round());
    final tiles = <_TileData>[
      _TileData(
        metric: TodoMilestoneMetric.todos,
        label: l10n.todoAchieveTileTodos,
        value: count(now.todos),
        unit: l10n.todoAchieveUnitItems(now.todos),
        delta: TodoAchievementLabels.delta(
          l10n,
          period,
          current: now.todos,
          previous: before?.todos,
          format: count,
        ),
      ),
      if (focusEnabled)
        _TileData(
          metric: TodoMilestoneMetric.focusHours,
          label: l10n.todoAchieveTileFocus,
          value: hours(now.focusSeconds),
          unit: l10n.todoAchieveUnitHours,
          delta: TodoAchievementLabels.delta(
            l10n,
            period,
            current: now.focusSeconds,
            previous: before?.focusSeconds,
            format: hours,
          ),
        ),
      _TileData(
        metric: TodoMilestoneMetric.checkins,
        label: l10n.todoAchieveTileCheckins,
        value: count(now.checkins),
        unit: l10n.todoAchieveUnitTimes(now.checkins),
        delta: TodoAchievementLabels.delta(
          l10n,
          period,
          current: now.checkins,
          previous: before?.checkins,
          format: count,
        ),
      ),
      _TileData(
        metric: TodoMilestoneMetric.goal,
        label: l10n.todoAchieveTileGoals,
        value: count(now.goals),
        unit: l10n.todoAchieveUnitTimes(now.goals),
        delta: TodoAchievementLabels.delta(
          l10n,
          period,
          current: now.goals,
          previous: before?.goals,
          format: count,
        ),
      ),
    ];
    return WidthLayoutBuilder(
      builder: (BuildContext context, double width) {
        const gap = 12.0;
        final half = (width - gap) / 2;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: <Widget>[
            for (final (index, tile) in tiles.indexed)
              SizedBox(
                width: tiles.length.isOdd && index == tiles.length - 1
                    ? width
                    : half,
                child: _Tile(data: tile, revealed: revealed),
              ),
          ],
        );
      },
    );
  }
}

class _TileData {
  const _TileData({
    required this.metric,
    required this.label,
    required this.value,
    required this.unit,
    required this.delta,
  });

  final TodoMilestoneMetric metric;
  final String label;
  final String value;
  final String unit;
  final String delta;
}

class _Tile extends StatelessWidget {
  const _Tile({required this.data, required this.revealed});

  final _TileData data;
  final bool revealed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = TodoMilestoneStyle.colorsOf(data.metric, scheme);
    final up = data.delta.contains('+');
    return TodoAchievementCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              _IconChip(
                icon: TodoMilestoneStyle.iconOf(data.metric),
                colors: colors,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  data.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelLarge?.copyWith(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: <Widget>[
              Flexible(
                child: AnimatedRollingText(
                  revealed ? data.value : '0',
                  style: habitDigitsStyle(
                    theme.textTheme.headlineMedium,
                    fontSize: 32,
                    fontWeight: FontWeight.w700,
                    height: 1.15,
                    color: scheme.onSurface,
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Text(
                data.unit,
                style: theme.textTheme.bodySmall?.copyWith(
                  fontSize: 13,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            data.delta,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.labelMedium?.copyWith(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: up ? scheme.primary : scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

/// 28dp 圆角小块上的图标（数字格的行首）。
class _IconChip extends StatelessWidget {
  const _IconChip({required this.icon, required this.colors});

  final FaIconData icon;
  final TodoHabitColors colors;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 28,
      height: 28,
      decoration: BoxDecoration(
        color: colors.container,
        borderRadius: BorderRadius.circular(10),
      ),
      alignment: Alignment.center,
      child: FaIcon(icon, size: 13, color: colors.onContainer),
    );
  }
}
