import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../../app/theme/expressive_motion.dart';
import '../../app_surface/widgets/app_card_surface.dart';
import '../models/todo_focus_run.dart';
import '../models/todo_focus_settings.dart';
import '../../../core/services/todo_reminders/todo_focus_format.dart';
import '../viewmodels/todo_focus_motion.dart';
import '../viewmodels/todo_focus_palette.dart';
import 'todo_focus_journey.dart';

/// 一段计时走完后的仪式感收尾面板：标题、三行摘要卡（待办 / 今天 / 这一组）与
/// 分层操作按钮（含自动开始 5 秒倒计时条与可取消按钮），每项按 55ms 错峰升起。
class TodoFocusEndedPanel extends StatefulWidget {
  const TodoFocusEndedPanel({
    super.key,
    required this.ended,
    required this.settings,
    required this.colors,
    required this.doneInCycle,
    required this.todoTitle,
    required this.hasLinkedTodo,
    required this.todoCompleted,
    required this.todaySeconds,
    required this.todaySessionCount,
    required this.autoAdvanceProgress,
    required this.autoAdvanceSecondsLeft,
    required this.onBreak,
    required this.onNext,
    required this.onComplete,
    required this.onFinish,
    required this.onCancelAutoAdvance,
  });

  final TodoFocusEnded ended;
  final TodoFocusSettings settings;
  final TodoFocusColors colors;
  final int doneInCycle;
  final String todoTitle;
  final bool hasLinkedTodo;
  final bool todoCompleted;
  final int todaySeconds;
  final int todaySessionCount;

  /// 开启自动开始时为 0..1 进度；未开启或已取消时为 null。
  final double? autoAdvanceProgress;
  final int? autoAdvanceSecondsLeft;

  final VoidCallback onBreak;
  final VoidCallback onNext;
  final VoidCallback onComplete;
  final VoidCallback onFinish;
  final VoidCallback onCancelAutoAdvance;

  @override
  State<TodoFocusEndedPanel> createState() => _TodoFocusEndedPanelState();
}

class _TodoFocusEndedPanelState extends State<TodoFocusEndedPanel> {
  bool _entered = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _entered = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final e = widget.ended;
    final focusDone = e.phase == TodoFocusPhase.focus;
    final every = widget.settings.longBreakEvery;
    final longNext = widget.doneInCycle >= every;
    final breakMin = longNext
        ? widget.settings.longBreakMinutes
        : widget.settings.shortBreakMinutes;
    final nextRound = e.nextRound(widget.settings);
    final colors = widget.colors;
    final scheme = widget.settings.motion.scheme;

    var staggerIndex = 0;
    Widget stagger(Widget child) {
      final idx = staggerIndex++;
      return _StaggerReveal(
        index: idx,
        entered: _entered,
        motionScheme: scheme,
        child: child,
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        stagger(
          Column(
            children: <Widget>[
              Text(
                focusDone
                    ? l10n.todoFocusDoneTitle
                    : l10n.todoFocusEndedBreakTitle,
                textAlign: TextAlign.center,
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontSize: 26,
                  fontWeight: FontWeight.w800,
                  height: 1.2,
                  color: colors.onSurface,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                focusDone
                    ? l10n.todoFocusEndedFocusSub(
                        TodoFocusFormat.durationSmart(l10n, e.focusedSeconds),
                        e.round.clamp(1, every),
                        every,
                      )
                    : l10n.todoFocusEndedBreakSub(
                        nextRound,
                        every,
                        widget.settings.focusMinutes,
                      ),
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontSize: 14,
                  color: colors.onSurfaceV,
                  fontFeatures: const <FontFeature>[
                    FontFeature.tabularFigures(),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        stagger(
          AppCardSurface(
            borderRadius: BorderRadius.circular(24),
            color: colors.card,
            border: BorderSide(
              color: colors.outlineV.withValues(alpha: 0.45),
              width: 0.8,
            ),
            shadow: false,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                if (widget.todoTitle.trim().isNotEmpty) ...<Widget>[
                  _SummaryRow(
                    label: l10n.todoFocusSummaryTodo,
                    colors: colors,
                    child: Text(
                      widget.todoTitle.trim(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                        color: widget.todoCompleted
                            ? colors.onSurfaceV
                            : colors.onSurface,
                        decoration: widget.todoCompleted
                            ? TextDecoration.lineThrough
                            : null,
                      ),
                    ),
                  ),
                  Divider(
                    height: 1,
                    thickness: 0.8,
                    color: colors.outlineV.withValues(alpha: 0.55),
                  ),
                ],
                _SummaryRow(
                  label: l10n.todoFocusSummaryToday,
                  colors: colors,
                  child: Text(
                    '${TodoFocusFormat.durationSmart(l10n, widget.todaySeconds)} · '
                    '${l10n.todoFocusSessionsCount(widget.todaySessionCount)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
                      color: colors.onSurface,
                      fontFeatures: const <FontFeature>[
                        FontFeature.tabularFigures(),
                      ],
                    ),
                  ),
                ),
                Divider(
                  height: 1,
                  thickness: 0.8,
                  color: colors.outlineV.withValues(alpha: 0.55),
                ),
                _SummaryRow(
                  label: l10n.todoFocusSummaryCycle,
                  colors: colors,
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TodoFocusJourney(
                      every: every,
                      doneInCycle: widget.doneInCycle,
                      run: null,
                      ended: e,
                      currentProgress: 0,
                      colors: colors,
                      motionScheme: scheme,
                      height: 12,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        if (focusDone) ...<Widget>[
          stagger(
            _EndedActionButton(
              variant: _EndedBtnVariant.filled,
              icon: longNext ? FontAwesomeIcons.moon : FontAwesomeIcons.mugHot,
              label: longNext
                  ? l10n.todoFocusStartLongBreak(breakMin)
                  : l10n.todoFocusStartBreak(breakMin),
              colors: colors,
              motionScheme: scheme,
              autoProgress: widget.autoAdvanceProgress,
              onTap: widget.onBreak,
            ),
          ),
          if (widget.hasLinkedTodo) ...<Widget>[
            const SizedBox(height: 8),
            stagger(
              _EndedActionButton(
                variant: _EndedBtnVariant.tonal,
                icon: widget.todoCompleted
                    ? FontAwesomeIcons.checkDouble
                    : FontAwesomeIcons.check,
                label: widget.todoCompleted
                    ? l10n.todoFocusTodoCompleted
                    : l10n.todoFocusCompleteTodo,
                colors: colors,
                motionScheme: scheme,
                disabled: widget.todoCompleted,
                onTap: () {
                  unawaited(HapticFeedback.mediumImpact());
                  widget.onComplete();
                },
              ),
            ),
          ],
          const SizedBox(height: 8),
          stagger(
            _EndedActionButton(
              variant: _EndedBtnVariant.text,
              icon: FontAwesomeIcons.fireFlameCurved,
              label: l10n.todoFocusAgain,
              colors: colors,
              motionScheme: scheme,
              onTap: widget.onNext,
            ),
          ),
        ] else ...<Widget>[
          stagger(
            _EndedActionButton(
              variant: _EndedBtnVariant.filled,
              icon: FontAwesomeIcons.fireFlameCurved,
              label: l10n.todoFocusStart(widget.settings.focusMinutes),
              colors: colors,
              motionScheme: scheme,
              autoProgress: widget.autoAdvanceProgress,
              onTap: widget.onNext,
            ),
          ),
        ],
        const SizedBox(height: 8),
        stagger(
          _EndedActionButton(
            variant: _EndedBtnVariant.quiet,
            icon: FontAwesomeIcons.xmark,
            label: l10n.todoFocusStop,
            colors: colors,
            motionScheme: scheme,
            onTap: widget.onFinish,
          ),
        ),
        if (widget.autoAdvanceSecondsLeft != null) ...<Widget>[
          const SizedBox(height: 4),
          stagger(
            Center(
              child: TextButton(
                onPressed: widget.onCancelAutoAdvance,
                style: TextButton.styleFrom(
                  foregroundColor: colors.onSurfaceV,
                  minimumSize: const Size(0, 32),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  textStyle: theme.textTheme.labelMedium?.copyWith(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                child: Text(
                  l10n.todoFocusAutoStartCancel(widget.autoAdvanceSecondsLeft!),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _SummaryRow extends StatelessWidget {
  const _SummaryRow({
    required this.label,
    required this.colors,
    required this.child,
  });

  final String label;
  final TodoFocusColors colors;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 44),
      child: Row(
        children: <Widget>[
          SizedBox(
            width: 64,
            child: Text(
              label,
              style: theme.textTheme.bodySmall?.copyWith(
                fontSize: 13,
                color: colors.onSurfaceV,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(child: child),
        ],
      ),
    );
  }
}

enum _EndedBtnVariant { filled, tonal, text, quiet }

class _EndedActionButton extends StatefulWidget {
  const _EndedActionButton({
    required this.variant,
    required this.icon,
    required this.label,
    required this.colors,
    required this.motionScheme,
    required this.onTap,
    this.disabled = false,
    this.autoProgress,
  });

  final _EndedBtnVariant variant;
  final FaIconData icon;
  final String label;
  final TodoFocusColors colors;
  final TodoFocusMotionScheme motionScheme;
  final VoidCallback onTap;
  final bool disabled;
  final double? autoProgress;

  @override
  State<_EndedActionButton> createState() => _EndedActionButtonState();
}

class _EndedActionButtonState extends State<_EndedActionButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final reduce = ExpressiveMotion.reduceMotion(context);
    final fast = FocusMotionSpec.sampled(
      FocusMotionSpec.of(widget.motionScheme).fast,
    );
    final height =
        widget.variant == _EndedBtnVariant.filled ||
            widget.variant == _EndedBtnVariant.tonal
        ? 56.0
        : 48.0;
    final bg = switch (widget.variant) {
      _EndedBtnVariant.filled => widget.colors.ph,
      _EndedBtnVariant.tonal => widget.colors.phC,
      _EndedBtnVariant.text || _EndedBtnVariant.quiet => Colors.transparent,
    };
    final fg = switch (widget.variant) {
      _EndedBtnVariant.filled => widget.colors.onPh,
      _EndedBtnVariant.tonal => widget.colors.onPhC,
      _EndedBtnVariant.text => widget.colors.ph,
      _EndedBtnVariant.quiet => widget.colors.onSurfaceV,
    };
    final radius = _pressed && !widget.disabled ? 14.0 : 28.0;

    return Opacity(
      opacity: widget.disabled ? 0.62 : 1.0,
      child: AnimatedScale(
        scale: _pressed && !widget.disabled ? 0.98 : 1.0,
        duration: reduce ? Duration.zero : fast.duration,
        curve: fast.curve,
        child: AnimatedContainer(
          duration: reduce ? Duration.zero : fast.duration,
          curve: fast.curve,
          height: height,
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(radius),
          ),
          clipBehavior: Clip.antiAlias,
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: widget.disabled ? null : widget.onTap,
              onHighlightChanged: (bool v) {
                if (!widget.disabled && _pressed != v) {
                  setState(() => _pressed = v);
                }
              },
              child: Stack(
                fit: StackFit.expand,
                children: <Widget>[
                  if (widget.autoProgress != null)
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: FractionallySizedBox(
                        widthFactor: widget.autoProgress!.clamp(0.0, 1.0),
                        heightFactor: 1,
                        child: ColoredBox(
                          color: widget.colors.onPh.withValues(alpha: 0.16),
                        ),
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: <Widget>[
                        FaIcon(widget.icon, size: 15, color: fg),
                        const SizedBox(width: 10),
                        Flexible(
                          child: Text(
                            widget.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                              color: fg,
                            ),
                          ),
                        ),
                      ],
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

class _StaggerReveal extends StatefulWidget {
  const _StaggerReveal({
    required this.index,
    required this.entered,
    required this.motionScheme,
    required this.child,
  });

  final int index;
  final bool entered;
  final TodoFocusMotionScheme motionScheme;
  final Widget child;

  @override
  State<_StaggerReveal> createState() => _StaggerRevealState();
}

class _StaggerRevealState extends State<_StaggerReveal> {
  Timer? _timer;
  bool _visible = false;

  @override
  void initState() {
    super.initState();
    if (widget.entered) _schedule();
  }

  @override
  void didUpdateWidget(covariant _StaggerReveal oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.entered && !oldWidget.entered) _schedule();
  }

  void _schedule() {
    final delay =
        ExpressiveMotion.focusStaggerBase +
        ExpressiveMotion.focusStaggerStep * widget.index;
    _timer?.cancel();
    _timer = Timer(delay, () {
      if (mounted) setState(() => _visible = true);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduce = ExpressiveMotion.reduceMotion(context);
    if (reduce) return widget.child;
    final spDef = FocusMotionSpec.sampled(
      FocusMotionSpec.of(widget.motionScheme).def,
    );
    final spEf = FocusMotionSpec.sampled(
      FocusMotionSpec.of(widget.motionScheme).ef,
    );
    return AnimatedOpacity(
      opacity: _visible ? 1 : 0,
      duration: spEf.duration,
      curve: spEf.curve,
      child: AnimatedSlide(
        offset: _visible ? Offset.zero : const Offset(0, 0.16),
        duration: spDef.duration,
        curve: spDef.curve,
        child: widget.child,
      ),
    );
  }
}
