import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../../app/theme/expressive_motion.dart';
import '../../../l10n/app_localizations.dart';
import '../models/todo_focus_run.dart';
import '../models/todo_focus_settings.dart';
import '../viewmodels/todo_focus_motion.dart';
import '../viewmodels/todo_focus_palette.dart';

/// 专注页顶部的阶段胶囊：底色 `phC`、文字 `onPhC`、宽度随文案弹簧过渡，切换阶段时
/// 图标与文案错位弹入。
class TodoFocusPhasePill extends StatelessWidget {
  const TodoFocusPhasePill({
    super.key,
    required this.run,
    required this.ended,
    required this.longBreakEvery,
    required this.colors,
    required this.motionScheme,
  });

  final TodoFocusRun? run;
  final TodoFocusEnded? ended;
  final int longBreakEvery;
  final TodoFocusColors colors;
  final TodoFocusMotionScheme motionScheme;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final reduce = ExpressiveMotion.reduceMotion(context);
    final spDef = FocusMotionSpec.sampled(FocusMotionSpec.of(motionScheme).def);
    final spEf = FocusMotionSpec.sampled(FocusMotionSpec.of(motionScheme).ef);

    late final FaIconData icon;
    late final String label;
    final r = run;
    final e = ended;
    if (r != null) {
      switch (r.phase) {
        case TodoFocusPhase.focus:
          icon = FontAwesomeIcons.fireFlameCurved;
          label = l10n.todoFocusPhaseFocus(
            r.round.clamp(1, longBreakEvery),
            longBreakEvery,
          );
        case TodoFocusPhase.shortBreak:
          icon = FontAwesomeIcons.mugHot;
          label = l10n.todoFocusPhaseShortBreakMin(
            (r.plannedSeconds / 60).round(),
          );
        case TodoFocusPhase.longBreak:
          icon = FontAwesomeIcons.moon;
          label = l10n.todoFocusPhaseLongBreakMin(
            (r.plannedSeconds / 60).round(),
          );
      }
    } else if (e != null) {
      if (e.phase == TodoFocusPhase.focus) {
        icon = FontAwesomeIcons.check;
        label = l10n.todoFocusRoundCompleted(e.round);
      } else {
        icon = FontAwesomeIcons.bolt;
        label = l10n.todoFocusBreakDoneTitle;
      }
    } else {
      icon = FontAwesomeIcons.fireFlameCurved;
      label = l10n.todoFocusReadyHint;
    }

    return Container(
      height: 36,
      decoration: BoxDecoration(
        color: colors.phC,
        borderRadius: BorderRadius.circular(18),
      ),
      clipBehavior: Clip.antiAlias,
      child: AnimatedSize(
        duration: reduce ? ExpressiveMotion.nearInstant : spDef.duration,
        curve: spDef.curve,
        child: Padding(
          padding: const EdgeInsets.only(left: 12, right: 16),
          child: AnimatedSwitcher(
            duration: reduce ? Duration.zero : spDef.duration,
            switchInCurve: spDef.curve,
            switchOutCurve: spEf.curve,
            transitionBuilder: (Widget child, Animation<double> anim) {
              return FadeTransition(
                opacity: anim,
                child: SlideTransition(
                  position: Tween<Offset>(
                    begin: const Offset(0, 0.28),
                    end: Offset.zero,
                  ).animate(anim),
                  child: child,
                ),
              );
            },
            child: Row(
              key: ValueKey<String>(label),
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                SizedBox(
                  width: 20,
                  child: Center(
                    child: FaIcon(icon, size: 14, color: colors.onPhC),
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  label,
                  style: theme.textTheme.labelLarge?.copyWith(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: colors.onPhC,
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

/// M3 Expressive 番茄轮次旅程条：交替排布专注格（10dp）与休息格（短休 6dp，末长休 8dp 空心圈），
/// 当前进行中的格弹簧伸展为进度胶囊（专注 44dp / 休息 28dp），内部随当前阶段进度实时填充。
class TodoFocusJourney extends StatelessWidget {
  const TodoFocusJourney({
    super.key,
    required this.every,
    required this.doneInCycle,
    required this.run,
    required this.ended,
    required this.currentProgress,
    required this.colors,
    required this.motionScheme,
    this.height = 14,
  });

  final int every;
  final int doneInCycle;
  final TodoFocusRun? run;
  final TodoFocusEnded? ended;

  /// 当前阶段已走过的比例（0..1）。
  final double currentProgress;
  final TodoFocusColors colors;
  final TodoFocusMotionScheme motionScheme;
  final double height;

  @override
  Widget build(BuildContext context) {
    final reduce = ExpressiveMotion.reduceMotion(context);
    final spDef = FocusMotionSpec.sampled(FocusMotionSpec.of(motionScheme).def);
    final r = run;
    final e = ended;
    final currentRound = r != null
        ? r.round
        : e != null
        ? e.round
        : (doneInCycle >= every ? 1 : doneInCycle + 1);

    final nodes = <Widget>[];
    for (var i = 1; i <= every; i++) {
      if (i > 1) nodes.add(const SizedBox(width: 6));
      final fCur = r != null && !r.phase.isBreak && r.round == i;
      final fDone = i <= doneInCycle;
      nodes.add(
        _JourneyDot(
          kind: _DotKind.focus,
          current: fCur,
          done: fDone,
          progress: fCur ? currentProgress : 0,
          colors: colors,
          duration: reduce ? Duration.zero : spDef.duration,
          curve: spDef.curve,
        ),
      );

      nodes.add(const SizedBox(width: 6));
      final isLong = i == every;
      final bCur = r != null && r.phase.isBreak && doneInCycle == i;
      final bDone =
          i < doneInCycle ||
          (r != null && !r.phase.isBreak && i < r.round) ||
          (e != null && e.phase.isBreak && doneInCycle == i) ||
          (r == null && e == null && i < currentRound);
      nodes.add(
        _JourneyDot(
          kind: isLong ? _DotKind.longBreak : _DotKind.shortBreak,
          current: bCur,
          done: bDone,
          progress: bCur ? currentProgress : 0,
          colors: colors,
          duration: reduce ? Duration.zero : spDef.duration,
          curve: spDef.curve,
        ),
      );
    }

    return ExcludeSemantics(
      child: SizedBox(
        height: height,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: nodes,
        ),
      ),
    );
  }
}

enum _DotKind { focus, shortBreak, longBreak }

class _JourneyDot extends StatelessWidget {
  const _JourneyDot({
    required this.kind,
    required this.current,
    required this.done,
    required this.progress,
    required this.colors,
    required this.duration,
    required this.curve,
  });

  final _DotKind kind;
  final bool current;
  final bool done;
  final double progress;
  final TodoFocusColors colors;
  final Duration duration;
  final Curve curve;

  @override
  Widget build(BuildContext context) {
    final double w;
    final double h;
    if (current) {
      w = kind == _DotKind.focus ? 44 : 28;
      h = kind == _DotKind.focus ? 10 : 8;
    } else {
      switch (kind) {
        case _DotKind.focus:
          w = 10;
          h = 10;
        case _DotKind.shortBreak:
          w = 6;
          h = 6;
        case _DotKind.longBreak:
          w = 8;
          h = 8;
      }
    }

    final Color bg;
    Border? border;
    if (current) {
      bg = colors.phC;
      border = Border.all(color: colors.ph.withValues(alpha: 0.30), width: 1.5);
    } else if (done) {
      bg = colors.ph;
    } else if (kind == _DotKind.longBreak) {
      bg = Colors.transparent;
      border = Border.all(color: colors.outlineV, width: 2);
    } else {
      bg = colors.outlineV;
    }

    final fillWidth = current ? 8 + (w - 8) * progress.clamp(0.0, 1.0) : 0.0;

    return AnimatedContainer(
      duration: duration,
      curve: curve,
      width: w,
      height: h,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(h / 2),
        border: border,
      ),
      child: current
          ? Align(
              alignment: AlignmentDirectional.centerStart,
              child: Container(
                width: fillWidth,
                height: h,
                decoration: BoxDecoration(
                  color: colors.ph,
                  borderRadius: BorderRadius.circular(h / 2),
                ),
              ),
            )
          : null,
    );
  }
}

/// 节奏概览卡与自定义面板节奏页共用的迷你轮次旅程预览条。
class TodoFocusMiniJourney extends StatelessWidget {
  const TodoFocusMiniJourney({
    super.key,
    required this.every,
    required this.colors,
    this.completedBeforeRound,
    this.centered = false,
  });

  final int every;
  final TodoFocusColors colors;

  /// 若提供（1-based 当前轮），之前已完成的轮次高亮、之后柔和变淡；为 null 时全亮预览。
  final int? completedBeforeRound;
  final bool centered;

  @override
  Widget build(BuildContext context) {
    final items = <Widget>[];
    for (var i = 1; i <= every; i++) {
      if (i > 1) items.add(const SizedBox(width: 4));
      final dim = completedBeforeRound != null && i >= completedBeforeRound!;
      items.add(
        Container(
          width: 14,
          height: 6,
          decoration: BoxDecoration(
            color: colors.ph.withValues(alpha: dim ? 0.30 : 0.85),
            borderRadius: BorderRadius.circular(3),
          ),
        ),
      );
      items.add(const SizedBox(width: 4));
      if (i == every) {
        items.add(
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: colors.scheme.outline, width: 1.5),
            ),
          ),
        );
      } else {
        items.add(
          Container(
            width: 5,
            height: 5,
            decoration: BoxDecoration(
              color: colors.outlineV,
              shape: BoxShape.circle,
            ),
          ),
        );
      }
    }
    return ExcludeSemantics(
      child: Row(
        mainAxisSize: centered ? MainAxisSize.min : MainAxisSize.max,
        mainAxisAlignment: centered
            ? MainAxisAlignment.center
            : MainAxisAlignment.start,
        children: items,
      ),
    );
  }
}
