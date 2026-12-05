import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../../app/theme/app_spacing.dart';
import '../../../app/theme/expressive_motion.dart';
import '../models/todo_focus_settings.dart';
import '../viewmodels/todo_focus_today.dart';
import 'todo_focus_shape_box.dart';
import 'todo_habit_motion.dart';

/// “今天”视图专注卡（`TodoFocusTodayCard`）的部件：主键、运行态波浪条与底部番茄行。

/// 56dp 的主键（对齐设计稿 `.shp`）：没在计时时是主色四角饼干形 + 播放图标，
/// 按下时底盘旋转 45° 并缩到 0.90 弹性回弹。
class TodoFocusTodayMainButton extends StatefulWidget {
  const TodoFocusTodayMainButton({
    super.key,
    required this.idle,
    required this.tooltip,
    required this.onPressed,
  });

  final bool idle;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  State<TodoFocusTodayMainButton> createState() =>
      _TodoFocusTodayMainButtonState();
}

class _TodoFocusTodayMainButtonState extends State<TodoFocusTodayMainButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final icon = widget.idle
        ? FontAwesomeIcons.play
        : FontAwesomeIcons.upRightAndDownLeftFromCenter;
    final pressDuration = ExpressiveMotion.duration(
      context,
      ExpressiveMotion.standard,
    );
    return Tooltip(
      message: widget.tooltip,
      child: Semantics(
        button: true,
        label: widget.tooltip,
        excludeSemantics: true,
        child: InkResponse(
          onTap: widget.onPressed,
          onHighlightChanged: (bool value) {
            if (_pressed != value) setState(() => _pressed = value);
          },
          radius: 30,
          child: SizedBox.square(
            dimension: 56,
            child: Stack(
              alignment: Alignment.center,
              children: <Widget>[
                AnimatedRotation(
                  turns: _pressed ? 0.125 : 0,
                  duration: pressDuration,
                  curve: ExpressiveMotion.habitPressCurve,
                  child: AnimatedScale(
                    scale: _pressed ? 0.90 : 1.0,
                    duration: pressDuration,
                    curve: ExpressiveMotion.habitPressCurve,
                    child: TodoFocusShapeBox(
                      shape: widget.idle
                          ? TodoFocusShape.cookie4
                          : TodoFocusShape.circle,
                      color: scheme.primary,
                      size: 56,
                      child: const SizedBox.shrink(),
                    ),
                  ),
                ),
                AnimatedSwitcher(
                  duration: ExpressiveMotion.duration(
                    context,
                    ExpressiveMotion.medium,
                  ),
                  switchInCurve: ExpressiveMotion.effects,
                  switchOutCurve: ExpressiveMotion.exit,
                  transitionBuilder:
                      (Widget child, Animation<double> animation) =>
                          ScaleTransition(
                            scale: animation,
                            child: FadeTransition(
                              opacity: animation,
                              child: child,
                            ),
                          ),
                  child: FaIcon(
                    icon,
                    key: ValueKey<FaIconData>(icon),
                    size: widget.idle ? 20 : 17,
                    color: scheme.onPrimary,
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

/// 底部一行（对齐设计稿《今天 · 打卡区》专注卡底栏）：
/// 本组番茄进度豆（`24×8`，圆角 4，间距 6，完成 `primary` / 未完成 `secondaryContainer`）
/// 与右侧“番茄 X / Y · 连续专注 N 天”（数字用粗体 Roboto Flex）。
class TodoFocusTodayFooter extends StatelessWidget {
  const TodoFocusTodayFooter({
    super.key,
    required this.done,
    required this.every,
    required this.today,
  });

  final int done;
  final int every;
  final TodoFocusToday today;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final duration = ExpressiveMotion.duration(
      context,
      ExpressiveMotion.standard,
    );
    final baseStyle = theme.textTheme.bodySmall?.copyWith(
      fontSize: 12,
      color: scheme.onSurfaceVariant,
    );
    final boldDigits = habitDigitsStyle(
      baseStyle,
      fontWeight: FontWeight.w700,
      color: scheme.onSurface,
    );
    final parts = <String>[
      l10n.todoFocusSessionsCount(today.sessions),
      if (today.streakDays > 1) l10n.todoFocusStreakDays(today.streakDays),
    ];
    return Row(
      children: <Widget>[
        for (var i = 0; i < every; i++) ...<Widget>[
          if (i > 0) const SizedBox(width: 6),
          AnimatedScale(
            scale: i < done ? 1.0 : 0.92,
            duration: duration,
            curve: ExpressiveMotion.habitPressCurve,
            child: AnimatedContainer(
              duration: duration,
              curve: ExpressiveMotion.habitEffectsCurve,
              width: 24,
              height: 8,
              decoration: BoxDecoration(
                color: i < done ? scheme.primary : scheme.secondaryContainer,
                borderRadius: BorderRadius.circular(4),
              ),
            ),
          ),
        ],
        const SizedBox(width: AppSpacing.s),
        Expanded(
          child: Text(
            parts.join(' · '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.end,
            style: baseStyle?.merge(
              TextStyle(fontFeatures: boldDigits?.fontFeatures),
            ),
          ),
        ),
      ],
    );
  }
}

/// 运行态底部的 12dp 波浪进度线（静态比例快照，待办页不走秒，符合 `todos.md:63`）。
class TodoFocusStaticWaveBar extends StatelessWidget {
  const TodoFocusStaticWaveBar({
    super.key,
    required this.fraction,
    required this.activeColor,
    required this.trackColor,
  });

  final double fraction;
  final Color activeColor;
  final Color trackColor;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 12,
      width: double.infinity,
      child: CustomPaint(
        painter: _FocusWaveLinePainter(
          fraction: fraction.clamp(0.0, 1.0),
          activeColor: activeColor,
          trackColor: trackColor,
        ),
      ),
    );
  }
}

class _FocusWaveLinePainter extends CustomPainter {
  const _FocusWaveLinePainter({
    required this.fraction,
    required this.activeColor,
    required this.trackColor,
  });

  final double fraction;
  final Color activeColor;
  final Color trackColor;

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 4.0;
    const gap = 8.0;
    const wavelength = 24.0;
    const amplitude = 2.2;
    final mid = size.height / 2;
    final start = stroke / 2;
    final end = size.width - stroke / 2;
    if (end <= start) return;
    final split = start + (end - start) * fraction;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;

    if (split > start + 1) {
      final path = Path()..moveTo(start, mid);
      for (var x = start; x <= split; x += 2) {
        final y =
            mid + amplitude * math.sin((x - start) / wavelength * math.pi * 2);
        path.lineTo(x, y);
      }
      canvas.drawPath(path, paint..color = activeColor);
    }

    final trackStart = split <= start + 1 ? start : split + gap;
    if (trackStart < end) {
      canvas.drawLine(
        Offset(trackStart, mid),
        Offset(end, mid),
        paint..color = trackColor,
      );
    }
  }

  @override
  bool shouldRepaint(_FocusWaveLinePainter old) =>
      old.fraction != fraction ||
      old.activeColor != activeColor ||
      old.trackColor != trackColor;
}
