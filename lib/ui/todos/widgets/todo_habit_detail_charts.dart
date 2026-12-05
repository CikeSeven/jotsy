import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../../app/theme/expressive_motion.dart';
import '../../../core/database/app_database.dart';
import '../../../core/services/todo_reminders/todo_habit_format.dart';
import '../../app_surface/widgets/app_glass_field.dart';
import '../../widgets/width_layout_builder.dart';
import '../viewmodels/todo_habit_board.dart';
import '../viewmodels/todo_habit_style.dart';
import 'todo_habit_motion.dart';
import 'todo_habit_tile.dart';

/// 打卡详情的图表卡（对齐设计稿《打卡详情》）：
///
/// 1. [TodoHabitLast7DaysCard]：近 7 天柱状图 + 虚线目标线 + 日均；
/// 2. [TodoHabitHeatmapCard]：4 级热力图（含虚线休息日、今日边框、月份与图例）。

/// 近 7 天柱状图卡（24dp 圆角，`surfaceContainerLow` 底）。
class TodoHabitLast7DaysCard extends StatelessWidget {
  const TodoHabitLast7DaysCard({super.key, required this.entry});

  final TodoHabitEntry entry;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final glassField = AppGlassField.of(context);
    final colors = todoHabitColorsOf(entry, scheme);
    final habit = entry.habit;
    final today = entry.today;
    final narrowWeekday = DateFormat('EEEEE', l10n.localeName);

    final days = <DateTime>[
      for (var i = 6; i >= 0; i--)
        DateTime(today.year, today.month, today.day - i),
    ];
    final values = <double>[for (final d in days) entry.progress.valueOn(d)];
    final sum = values.fold<double>(0, (double a, double b) => a + b);
    final avgValue = sum / 7.0;
    final avgText = habit.kind == TodoHabitKind.check
        ? TodoHabitFormat.number(avgValue)
        : TodoHabitFormat.value(l10n, habit, avgValue);

    final dailyGoal = habit.dailyGoal;
    final peak = values.fold<double>(0, math.max);
    final ceiling = math.max(
      dailyGoal != null ? dailyGoal * 1.5 : 1.0,
      peak > 0 ? peak * 1.15 : 1.0,
    );
    const barMaxHeight = 110.0;
    final goalBottom = dailyGoal == null
        ? null
        : 22.0 + (dailyGoal / ceiling).clamp(0.0, 1.0) * barMaxHeight;

    final duration = ExpressiveMotion.duration(context, ExpressiveMotion.long);
    final unreachedBarColor = colors.accent.withValues(
      alpha: isDark ? 0.35 : 0.28,
    );

    return Container(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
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
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: <Widget>[
              Text(
                l10n.todoHabitLast7DaysTitle,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: _BoldValueText(
                    template: dailyGoal != null
                        ? l10n.todoHabitLast7DaysSummary('\u0000')
                        : l10n.todoAchieveDailyAverage('\u0000'),
                    highlight: avgText,
                    baseStyle: theme.textTheme.bodySmall?.copyWith(
                      fontSize: 13,
                      color: scheme.onSurfaceVariant,
                    ),
                    highlightStyle: habitDigitsStyle(
                      theme.textTheme.bodySmall,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: scheme.onSurface,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 156,
            child: Stack(
              children: <Widget>[
                if (goalBottom != null)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: goalBottom,
                    child: CustomPaint(
                      size: const Size(double.infinity, 2),
                      painter: _DashedLinePainter(
                        color: scheme.outline.withValues(alpha: 0.55),
                      ),
                    ),
                  ),
                Positioned.fill(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: <Widget>[
                        for (var i = 0; i < 7; i++)
                          _DayBarColumn(
                            valueLabel: TodoHabitFormat.number(values[i]),
                            dayLabel: i == 6
                                ? l10n.todoViewToday
                                : narrowWeekday.format(days[i]),
                            barHeight: math.max(
                              4.0,
                              (values[i] / ceiling).clamp(0.0, 1.0) *
                                  barMaxHeight,
                            ),
                            barColor: entry.progress.metOn(days[i])
                                ? colors.accent
                                : unreachedBarColor,
                            isToday: i == 6,
                            duration: duration,
                          ),
                      ],
                    ),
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

class _DayBarColumn extends StatelessWidget {
  const _DayBarColumn({
    required this.valueLabel,
    required this.dayLabel,
    required this.barHeight,
    required this.barColor,
    required this.isToday,
    required this.duration,
  });

  final String valueLabel;
  final String dayLabel;
  final double barHeight;
  final Color barColor;
  final bool isToday;
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return SizedBox(
      width: 36,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.end,
        children: <Widget>[
          SizedBox(
            height: 14,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                valueLabel,
                style: habitDigitsStyle(
                  theme.textTheme.labelSmall,
                  fontSize: 11,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
          const SizedBox(height: 6),
          AnimatedContainer(
            duration: duration,
            curve: ExpressiveMotion.habitSpatialCurve,
            width: 28,
            height: barHeight,
            decoration: BoxDecoration(
              color: barColor,
              borderRadius: BorderRadius.circular(10),
            ),
          ),
          const SizedBox(height: 6),
          SizedBox(
            height: 16,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                dayLabel,
                style: theme.textTheme.labelSmall?.copyWith(
                  fontSize: 12,
                  fontWeight: isToday ? FontWeight.w700 : FontWeight.w500,
                  color: isToday ? scheme.onSurface : scheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 打卡坚持记录 4 级热力图卡（含虚线休息日、今日描边与图例）。
class TodoHabitHeatmapCard extends StatelessWidget {
  const TodoHabitHeatmapCard({super.key, required this.entry});

  final TodoHabitEntry entry;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final glassField = AppGlassField.of(context);
    final colors = todoHabitColorsOf(entry, scheme);
    final totalReached = _countTotalReachedDays(entry);

    final lv1 = colors.accent.withValues(alpha: 0.25);
    final lv2 = colors.accent.withValues(alpha: 0.55);

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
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
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: <Widget>[
              Expanded(
                child: Text(
                  l10n.todoStreakTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              _BoldValueText(
                template: l10n
                    .todoHabitHeatmapTotalReached(0)
                    .replaceFirst('0', '\u0000'),
                highlight: '$totalReached',
                baseStyle: theme.textTheme.bodySmall?.copyWith(
                  fontSize: 13,
                  color: scheme.onSurfaceVariant,
                ),
                highlightStyle: habitDigitsStyle(
                  theme.textTheme.bodySmall,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: scheme.onSurface,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          WidthLayoutBuilder(
            builder: (BuildContext context, double width) => _HeatmapBody(
              entry: entry,
              colors: colors,
              availableWidth: width,
              lv1: lv1,
              lv2: lv2,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: <Widget>[
              Text(
                l10n.todoAchieveLess,
                style: theme.textTheme.labelSmall?.copyWith(
                  fontSize: 11,
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(width: 4),
              for (final swatch in <Color>[
                scheme.surfaceContainerHighest,
                lv1,
                lv2,
                colors.accent,
              ]) ...<Widget>[
                Container(
                  width: 11,
                  height: 11,
                  decoration: BoxDecoration(
                    color: swatch,
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
                const SizedBox(width: 4),
              ],
              Text(
                l10n.todoAchieveMore,
                style: theme.textTheme.labelSmall?.copyWith(
                  fontSize: 11,
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const Spacer(),
              CustomPaint(
                size: const Size.square(11),
                painter: _DashedRoundedBoxPainter(
                  color: scheme.outline,
                  radius: 3,
                  strokeWidth: 1.5,
                ),
              ),
              const SizedBox(width: 5),
              Text(
                l10n.todoHabitRestDayLegend,
                style: theme.textTheme.labelSmall?.copyWith(
                  fontSize: 11,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _HeatmapBody extends StatelessWidget {
  const _HeatmapBody({
    required this.entry,
    required this.colors,
    required this.availableWidth,
    required this.lv1,
    required this.lv2,
  });

  final TodoHabitEntry entry;
  final TodoHabitColors colors;
  final double availableWidth;
  final Color lv1;
  final Color lv2;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    const labelWidth = 14.0;
    const labelGap = 6.0;
    const gap = 4.0;
    final gridWidth = math.max(120.0, availableWidth - labelWidth - labelGap);
    final weeks = ((gridWidth + gap) / 19.0).floor().clamp(8, 26);
    final cell = ((gridWidth - gap * (weeks - 1)) / weeks).clamp(11.0, 16.0);
    final step = cell + gap;
    final gridHeight = cell * 7 + gap * 6;

    final today = entry.today;
    final monday = TodoHabitRules.weekStart(today);
    final start = DateTime(
      monday.year,
      monday.month,
      monday.day - (weeks - 1) * 7,
    );
    final todayIndex = TodoHabitRules.dayIndex(today);

    final monthLabels = <({int col, String label})>[];
    final monthFormat = DateFormat.MMM(l10n.localeName);
    int? prevMonth;
    var lastLabelCol = -10;
    for (var col = 0; col < weeks; col++) {
      final colDate = DateTime(start.year, start.month, start.day + col * 7);
      if (colDate.month != prevMonth && (col - lastLabelCol) * step >= 28) {
        monthLabels.add((col: col, label: monthFormat.format(colDate)));
        lastLabelCol = col;
      }
      prevMonth = colDate.month;
    }

    final cells = <_HeatmapCell>[];
    final habit = entry.habit;
    final progress = entry.progress;
    final dailyGoal = habit.dailyGoal ?? (habit.goal / 7.0);
    for (var i = 0; i < weeks * 7; i++) {
      final d = DateTime(start.year, start.month, start.day + i);
      final idx = TodoHabitRules.dayIndex(d);
      if (idx > todayIndex) {
        cells.add(const _HeatmapCell.future());
        continue;
      }
      final isToday = idx == todayIndex;
      final total = progress.dayTotal(d);
      if (total.rest) {
        cells.add(_HeatmapCell(rest: true, isToday: isToday));
        continue;
      }
      final met = progress.metOn(d);
      Color fill;
      if (!habit.atLeast && total.value > (habit.dailyGoal ?? habit.goal)) {
        fill = scheme.error.withValues(alpha: 0.45);
      } else if (met) {
        fill = colors.accent;
      } else if (total.value <= 0) {
        fill = scheme.surfaceContainerHighest;
      } else {
        final f = dailyGoal <= 0 ? 1.0 : (total.value / dailyGoal);
        fill = f >= 0.5 ? lv2 : lv1;
      }
      cells.add(_HeatmapCell(fill: fill, isToday: isToday));
    }

    final narrowWeekday = DateFormat('EEEEE', l10n.localeName);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        SizedBox(
          height: 16,
          child: Stack(
            clipBehavior: Clip.none,
            children: <Widget>[
              for (final item in monthLabels)
                Positioned(
                  left: labelWidth + labelGap + item.col * step,
                  top: 0,
                  child: Text(
                    item.label,
                    style: theme.textTheme.labelSmall?.copyWith(
                      fontSize: 11,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 4),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            SizedBox(
              width: labelWidth,
              height: gridHeight,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: <Widget>[
                  for (var row = 0; row < 7; row++)
                    SizedBox(
                      height: cell,
                      child: Center(
                        child: row.isEven
                            ? Text(
                                // 2026-06-01 是周一。
                                narrowWeekday.format(
                                  DateTime(2026, 6, row + 1),
                                ),
                                style: theme.textTheme.labelSmall?.copyWith(
                                  fontSize: 10,
                                  height: 1,
                                  color: scheme.onSurfaceVariant,
                                ),
                              )
                            : const SizedBox.shrink(),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: labelGap),
            Expanded(
              child: SizedBox(
                height: gridHeight,
                child: CustomPaint(
                  painter: _HeatmapGridPainter(
                    cells: cells,
                    weeks: weeks,
                    cell: cell,
                    gap: gap,
                    outlineColor: scheme.outline,
                    todayColor: scheme.onSurface,
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _HeatmapCell {
  const _HeatmapCell({this.fill, this.rest = false, this.isToday = false})
    : future = false;

  const _HeatmapCell.future()
    : fill = null,
      rest = false,
      isToday = false,
      future = true;

  final Color? fill;
  final bool rest;
  final bool isToday;
  final bool future;
}

class _HeatmapGridPainter extends CustomPainter {
  const _HeatmapGridPainter({
    required this.cells,
    required this.weeks,
    required this.cell,
    required this.gap,
    required this.outlineColor,
    required this.todayColor,
  });

  final List<_HeatmapCell> cells;
  final int weeks;
  final double cell;
  final double gap;
  final Color outlineColor;
  final Color todayColor;

  @override
  void paint(Canvas canvas, Size size) {
    final step = cell + gap;
    const radius = Radius.circular(4);
    for (var i = 0; i < cells.length; i++) {
      final c = cells[i];
      if (c.future) continue;
      final col = i ~/ 7;
      final row = i % 7;
      final rect = Rect.fromLTWH(col * step, row * step, cell, cell);
      final rrect = RRect.fromRectAndRadius(rect, radius);
      if (c.fill != null) {
        canvas.drawRRect(rrect, Paint()..color = c.fill!);
      }
      if (c.rest) {
        _drawDashedRRect(
          canvas,
          RRect.fromRectAndRadius(
            rect.deflate(0.75),
            const Radius.circular(3.5),
          ),
          outlineColor,
          1.5,
        );
      }
      if (c.isToday) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            rect.deflate(0.75),
            const Radius.circular(3.5),
          ),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5
            ..color = todayColor,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_HeatmapGridPainter old) =>
      old.cells != cells ||
      old.weeks != weeks ||
      old.cell != cell ||
      old.outlineColor != outlineColor ||
      old.todayColor != todayColor;
}

class _DashedLinePainter extends CustomPainter {
  const _DashedLinePainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round;
    const dash = 4.5;
    const space = 3.5;
    var x = 0.0;
    while (x < size.width) {
      final end = math.min(x + dash, size.width);
      canvas.drawLine(Offset(x, 0.75), Offset(end, 0.75), paint);
      x += dash + space;
    }
  }

  @override
  bool shouldRepaint(_DashedLinePainter old) => old.color != color;
}

class _DashedRoundedBoxPainter extends CustomPainter {
  const _DashedRoundedBoxPainter({
    required this.color,
    required this.radius,
    required this.strokeWidth,
  });

  final Color color;
  final double radius;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    _drawDashedRRect(
      canvas,
      RRect.fromRectAndRadius(
        rect.deflate(strokeWidth / 2),
        Radius.circular(radius),
      ),
      color,
      strokeWidth,
    );
  }

  @override
  bool shouldRepaint(_DashedRoundedBoxPainter old) =>
      old.color != color ||
      old.radius != radius ||
      old.strokeWidth != strokeWidth;
}

void _drawDashedRRect(
  Canvas canvas,
  RRect rrect,
  Color color,
  double strokeWidth,
) {
  final path = Path()..addRRect(rrect);
  final paint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = strokeWidth
    ..strokeCap = StrokeCap.round
    ..color = color;
  const dash = 3.0;
  const gap = 2.6;
  for (final metric in path.computeMetrics()) {
    var d = 0.0;
    while (d < metric.length) {
      final end = math.min(d + dash, metric.length);
      canvas.drawPath(metric.extractPath(d, end), paint);
      d += dash + gap;
    }
  }
}

/// 在本地化文案模板中用粗体高亮数字片段（模板里用 `\u0000` 占位）。
class _BoldValueText extends StatelessWidget {
  const _BoldValueText({
    required this.template,
    required this.highlight,
    required this.baseStyle,
    required this.highlightStyle,
  });

  final String template;
  final String highlight;
  final TextStyle? baseStyle;
  final TextStyle? highlightStyle;

  @override
  Widget build(BuildContext context) {
    final idx = template.indexOf('\u0000');
    if (idx < 0) {
      return Text(
        template,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: baseStyle,
      );
    }
    return Text.rich(
      TextSpan(
        style: baseStyle,
        children: <InlineSpan>[
          if (idx > 0) TextSpan(text: template.substring(0, idx)),
          TextSpan(text: highlight, style: highlightStyle),
          if (idx + 1 < template.length)
            TextSpan(text: template.substring(idx + 1)),
        ],
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }
}

int _countTotalReachedDays(TodoHabitEntry entry) {
  final progress = entry.progress;
  final startIdx = TodoHabitRules.dayIndex(progress.start);
  final untilIdx = TodoHabitRules.dayIndex(progress.until);
  var total = 0;
  for (var i = 0; i <= untilIdx - startIdx; i++) {
    final d = DateTime(
      progress.start.year,
      progress.start.month,
      progress.start.day + i,
    );
    if (progress.metOn(d)) total++;
  }
  return total;
}
