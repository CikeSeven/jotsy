import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../../app/theme/expressive_motion.dart';
import '../../../core/database/app_database.dart';
import '../viewmodels/todo_achievements.dart';
import 'todo_achievement_card.dart';

/// 成就页的“近半年”热力图：26 周 × 7 天（列为周、行为周一到周日），每天
/// 按做了几件事（完成的待办 + 打卡记录 + 专注段数）分四档：0 为最浅的容器
/// 色，1–2、3–5、6 起为主色的三档浓淡；今天之后的格子不画。
///
/// 首次出现时各列从中间往两边错峰弹出（`long`，减少动画时直接画满）。
class TodoAchievementHeatmap extends StatefulWidget {
  const TodoAchievementHeatmap({super.key, required this.data});

  final TodoAchievements data;

  static const int weeks = 26;

  /// 第几档（0–3）。
  static int levelOf(int count) => count <= 0
      ? 0
      : count <= 2
      ? 1
      : count <= 5
      ? 2
      : 3;

  @override
  State<TodoAchievementHeatmap> createState() => _TodoAchievementHeatmapState();
}

class _TodoAchievementHeatmapState extends State<TodoAchievementHeatmap>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pop = AnimationController(vsync: this);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_pop.status != AnimationStatus.dismissed) return;
    final duration = ExpressiveMotion.duration(context, ExpressiveMotion.long);
    if (duration == Duration.zero) {
      _pop.value = 1;
    } else {
      _pop
        ..duration = duration * 1.6
        ..forward();
    }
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
    final today = widget.data.today;
    final start = TodoHabitRules.weekStart(
      DateTime(
        today.year,
        today.month,
        today.day - (TodoAchievementHeatmap.weeks - 1) * 7,
      ),
    );
    final counts = widget.data.activityCounts(
      start,
      TodoAchievementHeatmap.weeks * 7,
    );
    final active = counts.where((int c) => c > 0).length;
    final monthFormat = DateFormat.MMM(l10n.localeName);
    final caption = theme.textTheme.labelSmall?.copyWith(
      color: scheme.onSurfaceVariant,
    );
    final levels = <Color>[
      scheme.surfaceContainerHighest,
      scheme.primary.withValues(alpha: 0.3),
      scheme.primary.withValues(alpha: 0.6),
      scheme.primary,
    ];
    Widget swatch(Color color) => Container(
      width: 10,
      height: 10,
      margin: const EdgeInsets.symmetric(horizontal: 2),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(3),
      ),
    );
    final activeText = l10n.todoAchieveHeatmapActive(active);
    return TodoAchievementCard(
      title: l10n.todoAchieveHeatmapTitle,
      trailing: activeText,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Semantics(
            label: '${l10n.todoAchieveHeatmapTitle}, $activeText',
            child: LayoutBuilder(
              builder: (BuildContext context, BoxConstraints constraints) {
                const gap = 2.0;
                const columns = TodoAchievementHeatmap.weeks;
                final cell = math.min(
                  16.0,
                  (constraints.maxWidth - gap * (columns - 1)) / columns,
                );
                return Center(
                  child: CustomPaint(
                    size: Size(
                      cell * columns + gap * (columns - 1),
                      cell * 7 + gap * 6,
                    ),
                    painter: _HeatmapPainter(
                      counts: counts,
                      cell: cell,
                      gap: gap,
                      colors: levels,
                      pop: _pop,
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 10),
          ExcludeSemantics(
            child: Row(
              children: <Widget>[
                Text(monthFormat.format(start), style: caption),
                const Spacer(),
                Text(l10n.todoAchieveLess, style: caption),
                const SizedBox(width: 2),
                for (final color in levels) swatch(color),
                const SizedBox(width: 2),
                Text(l10n.todoAchieveMore, style: caption),
                const Spacer(),
                Text(monthFormat.format(today), style: caption),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _HeatmapPainter extends CustomPainter {
  _HeatmapPainter({
    required this.counts,
    required this.cell,
    required this.gap,
    required this.colors,
    required this.pop,
  }) : super(repaint: pop);

  final List<int> counts;
  final double cell;
  final double gap;
  final List<Color> colors;
  final Animation<double> pop;

  @override
  void paint(Canvas canvas, Size size) {
    const columns = TodoAchievementHeatmap.weeks;
    final paint = Paint();
    final radius = Radius.circular(math.min(3, cell / 4));
    for (var column = 0; column < columns; column++) {
      // 从中间往两边：中间的列先弹出，边上的最后。
      final distance = (column - (columns - 1) / 2).abs() / (columns / 2);
      final begin = distance * 0.45;
      final t = ((pop.value - begin) / 0.55).clamp(0.0, 1.0);
      final scale = ExpressiveMotion.spatial.transform(t);
      if (scale <= 0) continue;
      for (var row = 0; row < 7; row++) {
        final count = counts[column * 7 + row];
        if (count < 0) continue;
        final center = Offset(
          column * (cell + gap) + cell / 2,
          row * (cell + gap) + cell / 2,
        );
        final side = cell * scale;
        paint.color = colors[TodoAchievementHeatmap.levelOf(count)];
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(center: center, width: side, height: side),
            radius,
          ),
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _HeatmapPainter old) =>
      !identical(old.counts, counts) ||
      old.cell != cell ||
      old.gap != gap ||
      old.colors != colors;
}
