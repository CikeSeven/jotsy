import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:intl/intl.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../../../app/theme/expressive_motion.dart';
import '../../../../core/database/app_database.dart';
import '../../../app_surface/widgets/app_card_surface.dart';
import '../../../app_surface/widgets/app_glass_field.dart';
import '../../../widgets/mood_band_palette.dart';
import '../../models/diary_card_style/diary_card_style.dart';
import '../../models/diary_card_style/diary_timeline_behavior.dart';
import '../../models/time_capsule.dart';
import '../../viewmodels/diary_timeline_rows.dart';
import '../../viewmodels/diary_timeline_stats.dart';
import 'timeline_rail.dart';

/// 月份分隔卡：支持“交互式 30 天心情色带”与“纯统计”两种样式。
class TimelineMonthCard extends StatefulWidget {
  const TimelineMonthCard({
    super.key,
    required this.row,
    required this.cardStyle,
    this.onJumpToDate,
  });

  final TimelineMonthCardRow row;
  final TimelineMonthCardStyle cardStyle;
  final ValueChanged<DateTime>? onJumpToDate;

  @override
  State<TimelineMonthCard> createState() => _TimelineMonthCardState();
}

class _TimelineMonthCardState extends State<TimelineMonthCard> {
  int? _scrubIndex;

  void _updateScrub(double dx, double width) {
    final days = widget.row.summary.days;
    if (days.isEmpty || width <= 0) return;
    final idx = ((dx / width) * days.length).floor().clamp(0, days.length - 1);
    if (idx != _scrubIndex) {
      HapticFeedback.selectionClick();
      setState(() => _scrubIndex = idx);
    }
  }

  void _commitScrub() {
    final idx = _scrubIndex;
    setState(() => _scrubIndex = null);
    if (idx == null) return;
    final day = widget.row.summary.days[idx];
    if (day.entryCount > 0) {
      widget.onJumpToDate?.call(day.date);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final l10n = context.l10n;
    final locale = Localizations.localeOf(context).toLanguageTag();
    final summary = widget.row.summary;
    final monthTitle = DateFormat.yMMMM(
      locale,
    ).format(DateTime(widget.row.year, widget.row.month));
    final wordsText = NumberFormat.decimalPattern(
      locale,
    ).format(summary.wordCount);
    final statsText = widget.row.isFiltered
        ? l10n.timelineMonthMoodCaptionFiltered(
            summary.filteredEntryCount ?? summary.entryCount,
          )
        : (summary.photoCount > 0
              ? l10n.timelineMonthStatsSummary(
                  summary.entryCount,
                  wordsText,
                  summary.photoCount,
                )
              : l10n.timelineMonthStatsNoPhotos(summary.entryCount, wordsText));

    final showRibbon = widget.cardStyle == TimelineMonthCardStyle.mood;
    final scrubbed = _scrubIndex != null && _scrubIndex! < summary.days.length
        ? summary.days[_scrubIndex!]
        : null;

    return Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 14),
      child: AppCardSurface(
        borderRadius: const BorderRadius.all(Radius.circular(20)),
        shadow: false,
        padding: const EdgeInsets.fromLTRB(16, 13, 16, 13),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                Text(
                  monthTitle,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                    color: colorScheme.onSurface,
                  ),
                ),
                const Spacer(),
                Flexible(
                  child: Text(
                    statsText,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall?.copyWith(
                      fontSize: 11.5,
                      color: colorScheme.onSurfaceVariant,
                      fontFeatures: const <FontFeature>[
                        FontFeature.tabularFigures(),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            if (showRibbon) ...<Widget>[
              const SizedBox(height: 10),
              if (scrubbed != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: colorScheme.inverseSurface,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        l10n.timelineMonthRibbonDayTooltip(
                          DateFormat.MMMd(locale).format(scrubbed.date),
                          scrubbed.entryCount,
                        ),
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: colorScheme.onInverseSurface,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ),
              LayoutBuilder(
                builder: (BuildContext context, BoxConstraints constraints) {
                  final width = constraints.maxWidth;
                  return GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapDown: (TapDownDetails d) =>
                        _updateScrub(d.localPosition.dx, width),
                    onTapUp: (TapUpDetails _) => _commitScrub(),
                    onTapCancel: () => setState(() => _scrubIndex = null),
                    onHorizontalDragStart: (DragStartDetails d) =>
                        _updateScrub(d.localPosition.dx, width),
                    onHorizontalDragUpdate: (DragUpdateDetails d) =>
                        _updateScrub(d.localPosition.dx, width),
                    onHorizontalDragEnd: (DragEndDetails _) => _commitScrub(),
                    onHorizontalDragCancel: () =>
                        setState(() => _scrubIndex = null),
                    child: SizedBox(
                      height: 22,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: <Widget>[
                          for (
                            var i = 0;
                            i < summary.days.length;
                            i += 1
                          ) ...<Widget>[
                            if (i > 0) const SizedBox(width: 2),
                            Expanded(
                              child: _RibbonBar(
                                day: summary.days[i],
                                active: _scrubIndex == i,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  );
                },
              ),
              const SizedBox(height: 6),
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      l10n.timelineMonthMoodCaption,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontSize: 10.5,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  for (var band = 0; band < 5; band += 1)
                    Container(
                      width: 8,
                      height: 8,
                      margin: const EdgeInsets.only(left: 3),
                      decoration: BoxDecoration(
                        color: MoodBandPalette.color(colorScheme, band),
                        borderRadius: BorderRadius.circular(2.5),
                      ),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _RibbonBar extends StatelessWidget {
  const _RibbonBar({required this.day, required this.active});

  final TimelineMonthDayMood day;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final Color barColor;
    if (day.moodBand case final band?) {
      barColor = MoodBandPalette.color(colorScheme, band);
    } else if (day.entryCount > 0) {
      barColor = colorScheme.primary.withValues(alpha: 0.42);
    } else {
      barColor = colorScheme.surfaceContainerHighest;
    }

    return AnimatedContainer(
      duration: ExpressiveMotion.duration(context, ExpressiveMotion.fast),
      height: active ? 20 : (day.entryCount > 0 ? 14 : 8),
      decoration: BoxDecoration(
        color: barColor,
        borderRadius: BorderRadius.circular(3),
      ),
    );
  }
}

/// 当天完成的待办与打卡汇总行（支持折成一行点击弹簧展开，或直接逐条列出）。
class TimelineTodoSummaryRowWidget extends StatefulWidget {
  const TimelineTodoSummaryRowWidget({
    super.key,
    required this.row,
    required this.railStyle,
    required this.todayRail,
    required this.mode,
    this.onOpenTodo,
    this.onOpenHabit,
  });

  final TimelineTodoSummaryRow row;
  final TimelineRailStyle railStyle;
  final bool todayRail;
  final TimelineTodosMode mode;
  final ValueChanged<TodoRow>? onOpenTodo;
  final ValueChanged<String>? onOpenHabit;

  @override
  State<TimelineTodoSummaryRowWidget> createState() =>
      _TimelineTodoSummaryRowWidgetState();
}

class _TimelineTodoSummaryRowWidgetState
    extends State<TimelineTodoSummaryRowWidget> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final l10n = context.l10n;
    final row = widget.row;
    final showList = widget.mode == TimelineTodosMode.list || _expanded;

    final parts = <String>[
      if (row.completedTodos.isNotEmpty)
        l10n.timelineTodosCompletedSummary(row.completedTodos.length),
      if (row.completedHabits.isNotEmpty)
        l10n.timelineHabitsCheckInSummary(
          row.completedHabits.length,
          math.max(row.completedHabits.length, row.totalHabitsDue),
        ),
    ];

    return TimelineRailRow(
      railStyle: widget.railStyle,
      isTodayRail: row.isToday && widget.todayRail,
      connectTop: row.connectTop,
      connectBottom: row.connectBottom,
      nodeTopOffset: 8,
      nodeExtent: 22,
      bottomGap: 12,
      node: Container(
        width: 22,
        height: 22,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: colorScheme.secondaryContainer,
          borderRadius: BorderRadius.circular(7),
        ),
        child: FaIcon(
          FontAwesomeIcons.check,
          size: 10,
          color: colorScheme.onSecondaryContainer,
        ),
      ),
      child: AppCardSurface(
        borderRadius: const BorderRadius.all(Radius.circular(16)),
        shadow: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            InkWell(
              onTap: widget.mode == TimelineTodosMode.fold
                  ? () => setState(() => _expanded = !_expanded)
                  : null,
              borderRadius: BorderRadius.circular(16),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        parts.join(' · '),
                        style: theme.textTheme.labelLarge?.copyWith(
                          fontWeight: FontWeight.w600,
                          color: colorScheme.onSurface,
                        ),
                      ),
                    ),
                    if (widget.mode == TimelineTodosMode.fold)
                      AnimatedRotation(
                        turns: _expanded ? 0.5 : 0,
                        duration: ExpressiveMotion.duration(
                          context,
                          ExpressiveMotion.fast,
                        ),
                        child: FaIcon(
                          FontAwesomeIcons.angleDown,
                          size: 12,
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              ),
            ),
            AnimatedSize(
              duration: ExpressiveMotion.durationNonZero(
                context,
                ExpressiveMotion.medium,
              ),
              curve: ExpressiveMotion.timelineExpandCurve,
              alignment: Alignment.topCenter,
              child: showList
                  ? Padding(
                      padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
                      child: Column(
                        children: <Widget>[
                          Divider(
                            height: 1,
                            color: colorScheme.outlineVariant.withValues(
                              alpha: 0.6,
                            ),
                          ),
                          const SizedBox(height: 6),
                          for (final todo in row.completedTodos)
                            _TodoSubItem(
                              title: todo.row.title,
                              timeLabel: _formatCompletedMinute(
                                todo.row.completedAt,
                              ),
                              onTap: widget.onOpenTodo == null
                                  ? null
                                  : () => widget.onOpenTodo!(todo.row),
                            ),
                          for (final habit in row.completedHabits)
                            _TodoSubItem(
                              title: habit.title,
                              badge: l10n.timelineHabitCompletedLabel,
                              timeLabel: habit.minute == null
                                  ? null
                                  : _formatMinuteOfDay(habit.minute!),
                              onTap: widget.onOpenHabit == null
                                  ? null
                                  : () => widget.onOpenHabit!(habit.todoId),
                            ),
                        ],
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
          ],
        ),
      ),
    );
  }

  static String? _formatCompletedMinute(DateTime? dt) {
    if (dt == null) return null;
    final l = dt.toLocal();
    return '${l.hour.toString().padLeft(2, '0')}:'
        '${l.minute.toString().padLeft(2, '0')}';
  }

  static String _formatMinuteOfDay(int minute) {
    final h = (minute ~/ 60).clamp(0, 23);
    final m = (minute % 60).clamp(0, 59);
    return '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}';
  }
}

class _TodoSubItem extends StatelessWidget {
  const _TodoSubItem({
    required this.title,
    this.badge,
    this.timeLabel,
    this.onTap,
  });

  final String title;
  final String? badge;
  final String? timeLabel;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
        child: Row(
          children: <Widget>[
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: colorScheme.primary.withValues(alpha: 0.72),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  fontSize: 13,
                  color: colorScheme.onSurface,
                ),
              ),
            ),
            if (badge != null) ...<Widget>[
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                decoration: BoxDecoration(
                  color: colorScheme.tertiaryContainer,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  badge!,
                  style: theme.textTheme.labelSmall?.copyWith(
                    fontSize: 10,
                    color: colorScheme.onTertiaryContainer,
                  ),
                ),
              ),
            ],
            if (timeLabel != null) ...<Widget>[
              const SizedBox(width: 8),
              Text(
                timeLabel!,
                style: theme.textTheme.labelSmall?.copyWith(
                  fontSize: 11,
                  color: colorScheme.onSurfaceVariant,
                  fontFeatures: const <FontFeature>[
                    FontFeature.tabularFigures(),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// 每周 AI 回顾横幅行（仅在开启 `weeklyRecap` 且 AI 回顾可用时出现）。
class TimelineWeeklyRecapBanner extends StatelessWidget {
  const TimelineWeeklyRecapBanner({
    super.key,
    required this.row,
    required this.onOpenRecap,
  });

  final TimelineWeeklyRecapRow row;
  final VoidCallback onOpenRecap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final l10n = context.l10n;
    final locale = Localizations.localeOf(context).toLanguageTag();
    final title = row.isCurrentWeek
        ? l10n.timelineWeeklyRecapTitle
        : l10n.timelineWeeklyRecapPastTitle(row.weekNumber);
    final wordsText = NumberFormat.decimalPattern(locale).format(row.wordCount);

    return Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 12),
      child: AppCardSurface(
        borderRadius: const BorderRadius.all(Radius.circular(18)),
        color: colorScheme.primaryContainer.withValues(alpha: 0.48),
        border: BorderSide(
          color: colorScheme.primary.withValues(alpha: 0.2),
          width: 1,
        ),
        shadow: false,
        child: InkWell(
          onTap: onOpenRecap,
          borderRadius: BorderRadius.circular(18),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            child: Row(
              children: <Widget>[
                Container(
                  width: 30,
                  height: 30,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: colorScheme.primary.withValues(alpha: 0.14),
                  ),
                  child: FaIcon(
                    FontAwesomeIcons.wandMagicSparkles,
                    size: 13,
                    color: colorScheme.primary,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        title,
                        style: theme.textTheme.labelLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: colorScheme.onSurface,
                        ),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        l10n.timelineWeeklyRecapSubtitle(
                          row.entryCount,
                          wordsText,
                        ),
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      l10n.timelineWeeklyRecapAction,
                      style: theme.textTheme.labelMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: colorScheme.primary,
                      ),
                    ),
                    const SizedBox(width: 4),
                    FaIcon(
                      FontAwesomeIcons.angleRight,
                      size: 11,
                      color: colorScheme.primary,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 时间胶囊行：支持“未解封锁定态（零剧透）”与“今天刚解封的拆信态”。
class TimelineCapsuleCard extends StatelessWidget {
  const TimelineCapsuleCard({
    super.key,
    required this.row,
    required this.style,
    required this.capsuleMode,
    required this.now,
    required this.onTap,
  });

  final TimelineCapsuleRow row;
  final DiaryTimelineStyle style;
  final TimelineCapsuleMode capsuleMode;
  final DateTime now;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final l10n = context.l10n;
    final locale = Localizations.localeOf(context).toLanguageTag();
    final diary = row.item.diary;
    final state = TimeCapsuleState.fromFields(
      lockedAt: diary.capsuleLockedAt,
      unlockAt: diary.capsuleUnlockAt,
      now: now,
    );
    final metrics = timelineDensityMetrics(style.density);

    if (row.isSealed) {
      final unlockText = state.unlockAt == null
          ? ''
          : DateFormat.yMMMd(locale).format(state.unlockAt!.toLocal());
      final remaining = state.remainingDays;
      double progress = 0;
      if (state.lockedAt != null && state.unlockAt != null) {
        final total = state.unlockAt!.difference(state.lockedAt!).inMinutes;
        final elapsed = now.difference(state.lockedAt!).inMinutes;
        if (total > 0) {
          progress = (elapsed / total).clamp(0.0, 1.0);
        }
      }

      return TimelineRailRow(
        railStyle: style.rail,
        isTodayRail: row.isToday && style.todayRail,
        connectTop: row.connectTop,
        connectBottom: row.connectBottom,
        nodeTopOffset: 10,
        nodeExtent: 28,
        bottomGap: metrics.rowBottomGap,
        node: TimelineDashedCircleNode(
          diameter: 28,
          borderColor: colorScheme.tertiary.withValues(alpha: 0.7),
          fillColor: colorScheme.tertiaryContainer.withValues(alpha: 0.45),
          child: FaIcon(
            FontAwesomeIcons.hourglassHalf,
            size: 12,
            color: colorScheme.tertiary,
          ),
        ),
        child: CustomPaint(
          painter: _DashedRRectBorderPainter(
            color: colorScheme.tertiary.withValues(alpha: 0.45),
            radius: style.radius.clamp(12, 24),
          ),
          child: Material(
            color: colorScheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(style.radius.clamp(12, 24)),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        FaIcon(
                          FontAwesomeIcons.lock,
                          size: 12,
                          color: colorScheme.tertiary,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            l10n.timelineCapsuleSealedTitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                              color: colorScheme.onSurface,
                            ),
                          ),
                        ),
                        if (capsuleMode ==
                            TimelineCapsuleMode.countdown) ...<Widget>[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: colorScheme.tertiaryContainer,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              l10n.timelineCapsuleDaysLeft(remaining),
                              style: theme.textTheme.labelSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                                color: colorScheme.onTertiaryContainer,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      capsuleMode == TimelineCapsuleMode.countdown
                          ? l10n.timelineCapsuleUnlockDate(unlockText)
                          : l10n.timelineCapsuleLockedOnlyHint(unlockText),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                    if (capsuleMode ==
                        TimelineCapsuleMode.countdown) ...<Widget>[
                      const SizedBox(height: 8),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(3),
                        child: LinearProgressIndicator(
                          value: progress,
                          minHeight: 4,
                          backgroundColor: colorScheme.surfaceContainerHighest,
                          valueColor: AlwaysStoppedAnimation<Color>(
                            colorScheme.tertiary,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    // 今天刚解封的胶囊拆信卡片
    final sealedDate =
        diary.capsuleLockedAt?.toLocal() ?? diary.createdAt.toLocal();
    final waitedDays = math.max(
      1,
      (diary.capsuleUnlockAt?.toLocal() ?? now).difference(sealedDate).inDays,
    );
    return TimelineRailRow(
      railStyle: style.rail,
      isTodayRail: row.isToday && style.todayRail,
      connectTop: row.connectTop,
      connectBottom: row.connectBottom,
      nodeTopOffset: 10,
      nodeExtent: 28,
      bottomGap: metrics.rowBottomGap,
      node: Container(
        width: 28,
        height: 28,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: colorScheme.primaryContainer,
          border: Border.all(color: colorScheme.primary, width: 1.6),
        ),
        child: FaIcon(
          FontAwesomeIcons.envelopeOpenText,
          size: 12,
          color: colorScheme.primary,
        ),
      ),
      child: AppCardSurface(
        borderRadius: BorderRadius.all(
          Radius.circular(style.radius.clamp(12, 28)),
        ),
        color: colorScheme.primaryContainer.withValues(alpha: 0.45),
        border: BorderSide(
          color: colorScheme.primary.withValues(alpha: 0.35),
          width: 1.2,
        ),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(style.radius.clamp(12, 28)),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: colorScheme.primary,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        l10n.timelineCapsuleUnlockedTodayBadge,
                        style: theme.textTheme.labelSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: colorScheme.onPrimary,
                        ),
                      ),
                    ),
                    const Spacer(),
                    FaIcon(
                      FontAwesomeIcons.hourglassEnd,
                      size: 12,
                      color: colorScheme.primary,
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  l10n.timelineCapsuleSealedMeta(
                    DateFormat.yMMMd(locale).format(sealedDate),
                    waitedDays,
                  ),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 10),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: FilledButton.tonalIcon(
                    onPressed: onTap,
                    icon: const FaIcon(FontAwesomeIcons.envelopeOpen, size: 13),
                    label: Text(l10n.timelineCapsuleOpenLetter),
                    style:
                        AppGlassField.tonalButtonStyle(context)?.merge(
                          FilledButton.styleFrom(
                            textStyle: theme.textTheme.labelLarge,
                            visualDensity: VisualDensity.compact,
                          ),
                        ) ??
                        FilledButton.styleFrom(
                          textStyle: theme.textTheme.labelLarge,
                          visualDensity: VisualDensity.compact,
                        ),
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

class _DashedRRectBorderPainter extends CustomPainter {
  const _DashedRRectBorderPainter({required this.color, required this.radius});

  final Color color;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(
      rect.deflate(0.8),
      Radius.circular(radius),
    );
    final path = Path()..addRRect(rrect);
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4;
    for (final metric in path.computeMetrics()) {
      const dash = 6.0;
      const gap = 4.5;
      var dist = 0.0;
      while (dist < metric.length) {
        final end = math.min(dist + dash, metric.length);
        canvas.drawPath(metric.extractPath(dist, end), paint);
        dist += dash + gap;
      }
    }
  }

  @override
  bool shouldRepaint(_DashedRRectBorderPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.radius != radius;
}
