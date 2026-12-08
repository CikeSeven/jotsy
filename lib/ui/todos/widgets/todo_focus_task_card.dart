import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../../app/theme/app_fonts.dart';
import '../../../app/theme/expressive_motion.dart';
import '../../../core/database/app_database.dart';
import '../../../core/services/day_start_settings.dart';
import '../../app_surface/widgets/app_card_surface.dart';
import '../models/todo_focus_settings.dart';
import '../../../core/services/todo_reminders/todo_focus_format.dart';
import '../viewmodels/todo_focus_motion.dart';
import '../viewmodels/todo_focus_palette.dart';
import '../viewmodels/todo_priority_colors.dart';
import 'todo_focus_journey.dart';

/// 准备态右侧 / 下方的三张卡片：关联待办、节奏概览、今日专注时间线。
class TodoFocusIdleCards extends StatelessWidget {
  const TodoFocusIdleCards({
    super.key,
    required this.settings,
    required this.colors,
    required this.currentRound,
    required this.selectedTodo,
    required this.selectedTodoListName,
    required this.selectedTodoFocusSeconds,
    required this.todaySessions,
    required this.now,
    required this.onPickTodo,
    required this.onOpenRhythm,
    this.boundary = DayBoundary.midnight,
  });

  final TodoFocusSettings settings;
  final TodoFocusColors colors;
  final int currentRound;
  final TodoRow? selectedTodo;
  final String? selectedTodoListName;
  final int selectedTodoFocusSeconds;
  final List<TodoFocusRow> todaySessions;
  final DateTime now;
  final VoidCallback onPickTodo;
  final VoidCallback onOpenRhythm;
  final DayBoundary boundary;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final todo = selectedTodo;
    final todoMeta = todo == null
        ? l10n.todoFocusNoTodoSubtitle
        : _formatTodoMeta(
            l10n,
            listName: selectedTodoListName,
            focusSeconds: selectedTodoFocusSeconds,
          );

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _FocusActionCard(
          colors: colors,
          icon: FontAwesomeIcons.listCheck,
          title: todo?.title ?? l10n.todoFocusNoTodoTitle,
          subtitle: todoMeta,
          trailingIcon: FontAwesomeIcons.chevronDown,
          onTap: onPickTodo,
        ),
        const SizedBox(height: 12),
        _FocusActionCard(
          colors: colors,
          icon: FontAwesomeIcons.repeat,
          title: l10n.todoFocusCycleCardTitle(
            settings.longBreakEvery,
            currentRound.clamp(1, settings.longBreakEvery),
          ),
          subtitle: l10n.todoFocusCycleCardMeta(
            settings.focusMinutes,
            settings.shortBreakMinutes,
            settings.longBreakMinutes,
          ),
          extra: Padding(
            padding: const EdgeInsets.only(top: 8),
            child: TodoFocusMiniJourney(
              every: settings.longBreakEvery,
              colors: colors,
              completedBeforeRound: currentRound.clamp(
                1,
                settings.longBreakEvery,
              ),
            ),
          ),
          trailingIcon: FontAwesomeIcons.chevronRight,
          onTap: onOpenRhythm,
        ),
        const SizedBox(height: 12),
        _FocusTodayTimelineCard(
          colors: colors,
          sessions: todaySessions,
          now: now,
          theme: theme,
          boundary: boundary,
        ),
      ],
    );
  }
}

class _FocusActionCard extends StatefulWidget {
  const _FocusActionCard({
    required this.colors,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.trailingIcon,
    required this.onTap,
    this.extra,
  });

  final TodoFocusColors colors;
  final FaIconData icon;
  final String title;
  final String subtitle;
  final FaIconData trailingIcon;
  final VoidCallback onTap;
  final Widget? extra;

  @override
  State<_FocusActionCard> createState() => _FocusActionCardState();
}

class _FocusActionCardState extends State<_FocusActionCard> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AppCardSurface(
      borderRadius: BorderRadius.circular(24),
      color: widget.colors.card,
      border: BorderSide(
        color: widget.colors.outlineV.withValues(alpha: 0.45),
        width: 0.8,
      ),
      shadow: false,
      child: InkWell(
        onTap: widget.onTap,
        onHighlightChanged: (bool v) {
          if (_pressed != v) setState(() => _pressed = v);
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: <Widget>[
              AnimatedContainer(
                duration: ExpressiveMotion.duration(
                  context,
                  ExpressiveMotion.fast,
                ),
                curve: ExpressiveMotion.spatial,
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: widget.colors.phC,
                  borderRadius: BorderRadius.circular(_pressed ? 20 : 14),
                ),
                alignment: Alignment.center,
                child: FaIcon(
                  widget.icon,
                  size: 15,
                  color: widget.colors.onPhC,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      widget.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w600,
                        color: widget.colors.onSurface,
                        height: 1.3,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      widget.subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontSize: 12.5,
                        color: widget.colors.onSurfaceV,
                        height: 1.35,
                        fontFeatures: const <FontFeature>[
                          FontFeature.tabularFigures(),
                        ],
                      ),
                    ),
                    ?widget.extra,
                  ],
                ),
              ),
              const SizedBox(width: 8),
              FaIcon(
                widget.trailingIcon,
                size: 13,
                color: widget.colors.onSurfaceV,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FocusTodayTimelineCard extends StatelessWidget {
  const _FocusTodayTimelineCard({
    required this.colors,
    required this.sessions,
    required this.now,
    required this.theme,
    required this.boundary,
  });

  final TodoFocusColors colors;
  final List<TodoFocusRow> sessions;
  final DateTime now;
  final ThemeData theme;
  final DayBoundary boundary;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final totalSec = sessions.fold<int>(
      0,
      (int sum, TodoFocusRow r) => sum + r.focusedSeconds,
    );
    final totalMin = (totalSec / 60).round();
    final hours = totalMin ~/ 60;
    final mins = totalMin % 60;
    final fallbackFont =
        theme.textTheme.bodyMedium?.fontFamily ?? kAppBundledFontFamily;
    final bigNumStyle = TextStyle(
      fontFamily: kFocusDigitsFontFamily,
      fontFamilyFallback: <String>[fallbackFont],
      fontSize: 22,
      height: 1.1,
      color: colors.onSurface,
      fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
      fontVariations: const <FontVariation>[
        FontVariation('wght', 700),
        FontVariation('wdth', 108),
      ],
    );
    final unitStyle = theme.textTheme.labelMedium?.copyWith(
      fontSize: 13,
      fontWeight: FontWeight.w600,
      color: colors.onSurfaceV,
    );

    return AppCardSurface(
      borderRadius: BorderRadius.circular(24),
      color: colors.card,
      border: BorderSide(
        color: colors.outlineV.withValues(alpha: 0.45),
        width: 0.8,
      ),
      shadow: false,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      l10n.todoFocusTodayHeading,
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontSize: 12.5,
                        color: colors.onSurfaceV,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text.rich(
                      hours > 0
                          ? TextSpan(
                              children: <InlineSpan>[
                                TextSpan(text: '$hours', style: bigNumStyle),
                                TextSpan(
                                  text: l10n.todoFocusHourUnit,
                                  style: unitStyle,
                                ),
                                if (mins > 0) ...<InlineSpan>[
                                  TextSpan(text: ' $mins', style: bigNumStyle),
                                  TextSpan(
                                    text: l10n.todoFocusMinuteUnit,
                                    style: unitStyle,
                                  ),
                                ],
                              ],
                            )
                          : TextSpan(
                              children: <InlineSpan>[
                                TextSpan(text: '$mins', style: bigNumStyle),
                                TextSpan(
                                  text: l10n.todoFocusMinutesUnit,
                                  style: unitStyle,
                                ),
                              ],
                            ),
                    ),
                  ],
                ),
              ),
              Text(
                l10n.todoFocusSessionsCount(sessions.length),
                style: theme.textTheme.bodySmall?.copyWith(
                  fontSize: 12.5,
                  color: colors.onSurfaceV,
                  fontFeatures: const <FontFeature>[
                    FontFeature.tabularFigures(),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 22,
            child: CustomPaint(
              painter: _TodayTimelinePainter(
                sessions: sessions,
                now: now,
                boundary: boundary,
                trackColor: colors.scheme.surfaceContainerHighest,
                segColor: colors.ph,
                nowColor: colors.onSurface.withValues(alpha: 0.55),
              ),
            ),
          ),
          const SizedBox(height: 2),
          DefaultTextStyle(
            style:
                theme.textTheme.labelSmall?.copyWith(
                  fontSize: 11,
                  color: colors.onSurfaceV,
                  fontFeatures: const <FontFeature>[
                    FontFeature.tabularFigures(),
                  ],
                ) ??
                TextStyle(fontSize: 11, color: colors.onSurfaceV),
            child: LayoutBuilder(
              builder: (BuildContext context, BoxConstraints constraints) {
                final w = constraints.maxWidth;
                // 与 _TodayTimelinePainter 使用同一时间比例定位中间刻度，避免
                // 开启跨日扩展后 12:00 / 18:00 仍等距摆放导致刻度与记录错位。
                final noonX =
                    _TodayTimelinePainter.ratioOf(12 * 60, boundary) * w;
                final duskX =
                    _TodayTimelinePainter.ratioOf(18 * 60, boundary) * w;
                return SizedBox(
                  width: w,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: <Widget>[
                      const Text('6:00'),
                      Positioned(
                        left: noonX,
                        top: 0,
                        child: const FractionalTranslation(
                          translation: Offset(-0.5, 0),
                          child: Text('12:00'),
                        ),
                      ),
                      Positioned(
                        left: duskX,
                        top: 0,
                        child: const FractionalTranslation(
                          translation: Offset(-0.5, 0),
                          child: Text('18:00'),
                        ),
                      ),
                      Positioned(
                        right: 0,
                        top: 0,
                        child: Text('${24 + boundary.startHour}:00'),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _TodayTimelinePainter extends CustomPainter {
  const _TodayTimelinePainter({
    required this.sessions,
    required this.now,
    required this.boundary,
    required this.trackColor,
    required this.segColor,
    required this.nowColor,
  });

  final List<TodoFocusRow> sessions;
  final DateTime now;
  final DayBoundary boundary;
  final Color trackColor;
  final Color segColor;
  final Color nowColor;

  static double ratioOf(double minuteOfDay, DayBoundary boundary) {
    final endMinute = (24 + boundary.startHour) * 60.0;
    return ((minuteOfDay - 360) / (endMinute - 360)).clamp(0.0, 1.0);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    if (w <= 0) return;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(0, 9, w, 4),
        const Radius.circular(2),
      ),
      Paint()..color = trackColor,
    );

    final segPaint = Paint()..color = segColor;
    for (final s in sessions) {
      final startLocal = s.startedAt.toLocal();
      final startMin =
          boundary.minuteOfDay(startLocal) + startLocal.second / 60;
      final durMin = s.focusedSeconds / 60.0;
      final left = ratioOf(startMin, boundary) * w;
      final right = ratioOf(startMin + durMin, boundary) * w;
      // 接近轨道右端时剩余宽度可能小于 6px，最小条宽受剩余空间约束以免 clamp 抛异常。
      final maxSegW = (w - left).clamp(0.0, w);
      if (maxSegW <= 0) continue;
      final minSegW = math.min(6.0, maxSegW);
      final segW = (right - left).clamp(minSegW, maxSegW);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(left, 6, segW, 10),
          const Radius.circular(5),
        ),
        segPaint,
      );
    }

    final nowLocal = now.toLocal();
    final nowMin = boundary.minuteOfDay(nowLocal) + nowLocal.second / 60;
    final maxNowX = math.max(0.0, w - 2);
    final nowX = (ratioOf(nowMin, boundary) * w).clamp(0.0, maxNowX);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(nowX, 2, 2, 18),
        const Radius.circular(1),
      ),
      Paint()..color = nowColor,
    );
  }

  @override
  bool shouldRepaint(_TodayTimelinePainter old) =>
      old.sessions != sessions ||
      old.now.minute != now.minute ||
      old.boundary != boundary ||
      old.trackColor != trackColor ||
      old.segColor != segColor ||
      old.nowColor != nowColor;
}

/// 运行态关联待办工作卡：
/// - 未关联待办时显示可点击空卡，随时补选待办并记到它上面；
/// - 已关联待办时展示优先级方框、标题、实时递增的累计专注时长、详情跳转与可就地勾选的步骤清单。
class TodoFocusTaskCard extends StatelessWidget {
  const TodoFocusTaskCard({
    super.key,
    required this.title,
    required this.todo,
    required this.listName,
    required this.focusSeconds,
    required this.colors,
    required this.motionScheme,
    required this.onToggleStep,
    required this.onPickTodo,
    this.onOpenDetail,
  });

  final String title;
  final TodoRow? todo;
  final String? listName;
  final int focusSeconds;
  final TodoFocusColors colors;
  final TodoFocusMotionScheme motionScheme;
  final void Function(String stepId, bool done) onToggleStep;
  final VoidCallback onPickTodo;
  final VoidCallback? onOpenDetail;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final row = todo;
    final displayTitle = (row?.title ?? title).trim();

    if (row == null && displayTitle.isEmpty) {
      return _FocusActionCard(
        colors: colors,
        icon: FontAwesomeIcons.listCheck,
        title: l10n.todoFocusRunNoTodoTitle,
        subtitle: l10n.todoFocusRunNoTodoSubtitle,
        trailingIcon: FontAwesomeIcons.chevronRight,
        onTap: onPickTodo,
      );
    }

    final steps = row == null ? const <TodoStep>[] : decodeTodoSteps(row.steps);
    final priority = row == null
        ? TodoPriority.none
        : TodoPriority.of(row.priority);
    final prioColor =
        TodoPriorityColors.of(colors.scheme, priority)?.accent ??
        colors.scheme.outline;

    return AppCardSurface(
      borderRadius: BorderRadius.circular(24),
      color: colors.card,
      border: BorderSide(
        color: colors.outlineV.withValues(alpha: 0.45),
        width: 0.8,
      ),
      shadow: false,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                width: 22,
                height: 22,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(7),
                  border: Border.all(color: prioColor, width: 2),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      displayTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w600,
                        color: colors.onSurface,
                        height: 1.3,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _formatTodoMeta(
                        l10n,
                        listName: listName,
                        focusSeconds: focusSeconds,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontSize: 12.5,
                        color: colors.onSurfaceV,
                        height: 1.35,
                        fontFeatures: const <FontFeature>[
                          FontFeature.tabularFigures(),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              if (onOpenDetail != null)
                IconButton(
                  tooltip: l10n.todoFocusOpenTodoDetails,
                  onPressed: onOpenDetail,
                  icon: FaIcon(
                    FontAwesomeIcons.angleRight,
                    size: 16,
                    color: colors.onSurfaceV,
                  ),
                ),
            ],
          ),
          if (steps.isNotEmpty) ...<Widget>[
            const SizedBox(height: 10),
            for (final step in steps)
              _AnimatedFocusStepRow(
                step: step,
                colors: colors,
                motionScheme: motionScheme,
                onTap: () {
                  unawaited(HapticFeedback.selectionClick());
                  onToggleStep(step.id, !step.done);
                },
              ),
          ],
        ],
      ),
    );
  }
}

class _AnimatedFocusStepRow extends StatefulWidget {
  const _AnimatedFocusStepRow({
    required this.step,
    required this.colors,
    required this.motionScheme,
    required this.onTap,
  });

  final TodoStep step;
  final TodoFocusColors colors;
  final TodoFocusMotionScheme motionScheme;
  final VoidCallback onTap;

  @override
  State<_AnimatedFocusStepRow> createState() => _AnimatedFocusStepRowState();
}

class _AnimatedFocusStepRowState extends State<_AnimatedFocusStepRow>
    with TickerProviderStateMixin {
  late final AnimationController _checkCtrl = AnimationController(
    vsync: this,
    duration: ExpressiveMotion.focusStepCheck,
    value: widget.step.done ? 1 : 0,
  );
  late final AnimationController _strikeCtrl = AnimationController(
    vsync: this,
    duration: ExpressiveMotion.focusStepStrike,
    value: widget.step.done ? 1 : 0,
  );
  bool _pressed = false;

  @override
  void didUpdateWidget(covariant _AnimatedFocusStepRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.step.done != oldWidget.step.done) {
      final reduce = ExpressiveMotion.reduceMotion(context);
      if (reduce) {
        _checkCtrl.value = widget.step.done ? 1 : 0;
        _strikeCtrl.value = widget.step.done ? 1 : 0;
      } else if (widget.step.done) {
        unawaited(_checkCtrl.forward());
        unawaited(_strikeCtrl.forward());
      } else {
        unawaited(_checkCtrl.reverse());
        unawaited(_strikeCtrl.reverse());
      }
    }
  }

  @override
  void dispose() {
    _checkCtrl.dispose();
    _strikeCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final done = widget.step.done;
    final fast = FocusMotionSpec.sampled(
      FocusMotionSpec.of(widget.motionScheme).fast,
    );
    final reduce = ExpressiveMotion.reduceMotion(context);

    return Semantics(
      checked: done,
      button: true,
      label: widget.step.title,
      hint: done ? l10n.todoMarkUndone : l10n.todoMarkDone,
      excludeSemantics: true,
      child: Material(
        type: MaterialType.transparency,
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: widget.onTap,
          onHighlightChanged: (bool v) {
            if (_pressed != v) setState(() => _pressed = v);
          },
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
              child: Row(
                children: <Widget>[
                  AnimatedScale(
                    scale: _pressed ? 0.88 : 1.0,
                    duration: reduce ? Duration.zero : fast.duration,
                    curve: fast.curve,
                    child: AnimatedContainer(
                      duration: ExpressiveMotion.duration(
                        context,
                        ExpressiveMotion.fast,
                      ),
                      curve: ExpressiveMotion.effects,
                      width: 20,
                      height: 20,
                      decoration: BoxDecoration(
                        color: done ? widget.colors.ph : Colors.transparent,
                        borderRadius: BorderRadius.circular(6),
                        border: done
                            ? null
                            : Border.all(
                                color: widget.colors.scheme.outline,
                                width: 2,
                              ),
                      ),
                      child: CustomPaint(
                        painter: _StepCheckPainter(
                          progress: _checkCtrl,
                          color: widget.colors.onPh,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: AnimatedBuilder(
                      animation: _strikeCtrl,
                      builder: (BuildContext context, Widget? child) {
                        return CustomPaint(
                          foregroundPainter: _StepStrikePainter(
                            progress: Curves.easeOutCubic.transform(
                              _strikeCtrl.value,
                            ),
                            color: widget.colors.onSurfaceV,
                          ),
                          child: child,
                        );
                      },
                      child: AnimatedDefaultTextStyle(
                        duration: ExpressiveMotion.duration(
                          context,
                          ExpressiveMotion.fast,
                        ),
                        style:
                            theme.textTheme.bodyMedium?.copyWith(
                              fontSize: 14.5,
                              height: 1.35,
                              color: done
                                  ? widget.colors.onSurfaceV
                                  : widget.colors.onSurface,
                            ) ??
                            TextStyle(
                              fontSize: 14.5,
                              color: done
                                  ? widget.colors.onSurfaceV
                                  : widget.colors.onSurface,
                            ),
                        child: Text(
                          widget.step.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _StepCheckPainter extends CustomPainter {
  _StepCheckPainter({required this.progress, required this.color})
    : super(repaint: progress);

  final Animation<double> progress;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final t = Curves.easeOutCubic.transform(progress.value.clamp(0.0, 1.0));
    if (t <= 0.01) return;
    final sx = size.width / 14;
    final sy = size.height / 14;
    final full = Path()
      ..moveTo(2.5 * sx, 7.4 * sy)
      ..lineTo(5.4 * sx, 10.3 * sy)
      ..lineTo(11.4 * sx, 3.9 * sy);
    final drawn = Path();
    for (final metric in full.computeMetrics()) {
      drawn.addPath(metric.extractPath(0, metric.length * t), Offset.zero);
    }
    canvas.drawPath(
      drawn,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = 2.4
        ..color = color,
    );
  }

  @override
  bool shouldRepaint(_StepCheckPainter old) => old.color != color;
}

class _StepStrikePainter extends CustomPainter {
  const _StepStrikePainter({required this.progress, required this.color});

  final double progress;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (progress <= 0.01) return;
    final y = size.height * 0.52;
    canvas.drawLine(
      Offset(0, y),
      Offset(size.width * progress, y),
      Paint()
        ..color = color
        ..strokeWidth = 1.5,
    );
  }

  @override
  bool shouldRepaint(_StepStrikePainter old) =>
      old.progress != progress || old.color != color;
}

String _formatTodoMeta(
  AppLocalizations l10n, {
  required String? listName,
  required int focusSeconds,
}) {
  final total = l10n.todoFocusTotal(
    TodoFocusFormat.durationSmart(l10n, focusSeconds),
  );
  final name = listName?.trim();
  if (name == null || name.isEmpty) return total;
  return '$name · $total';
}
