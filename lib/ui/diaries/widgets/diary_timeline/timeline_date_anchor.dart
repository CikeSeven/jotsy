import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:intl/intl.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../../../app/theme/app_breakpoints.dart';
import '../../../../app/theme/expressive_motion.dart';
import '../../../calendar/viewmodels/calendar_lunar_day.dart';
import '../../../calendar/widgets/day_mood_face.dart';
import '../../models/diary_card_style/diary_card_style.dart';
import '../../viewmodels/diary_timeline_rows.dart';
import 'timeline_rail.dart';

/// 时间线日期分组锚点（支持“大号日期”与“日期标签”两种样式，以及跳转落点柔光）。
class TimelineDateAnchorWidget extends StatefulWidget {
  const TimelineDateAnchorWidget({
    super.key,
    required this.row,
    required this.style,
    required this.showDayChips,
    this.highlighted = false,
    this.onTapAnchor,
    this.onLongPressAnchor,
    this.onTapDayMood,
    this.onTapAnniversary,
  });

  final TimelineDateAnchorRow row;
  final DiaryTimelineStyle style;
  final bool showDayChips;
  final bool highlighted;
  final VoidCallback? onTapAnchor;
  final VoidCallback? onLongPressAnchor;
  final VoidCallback? onTapDayMood;
  final VoidCallback? onTapAnniversary;

  @override
  State<TimelineDateAnchorWidget> createState() =>
      _TimelineDateAnchorWidgetState();
}

class _TimelineDateAnchorWidgetState extends State<TimelineDateAnchorWidget>
    with SingleTickerProviderStateMixin {
  AnimationController? _glowController;

  @override
  void initState() {
    super.initState();
    if (widget.highlighted) {
      _startGlow();
    }
  }

  @override
  void didUpdateWidget(TimelineDateAnchorWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.highlighted && !oldWidget.highlighted) {
      _startGlow();
    }
  }

  void _startGlow() {
    final ctrl = _glowController ??= AnimationController(
      vsync: this,
      duration: ExpressiveMotion.timelineAnchorGlow,
    );
    ctrl.forward(from: 0);
  }

  @override
  void dispose() {
    _glowController?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final child = widget.style.anchor == TimelineAnchorStyle.label
        ? _buildLabelAnchor(context)
        : _buildBigAnchor(context);
    final ctrl = _glowController;
    if (ctrl == null || ExpressiveMotion.reduceMotion(context)) {
      return child;
    }
    final colorScheme = Theme.of(context).colorScheme;
    return AnimatedBuilder(
      animation: ctrl,
      builder: (BuildContext context, Widget? inner) {
        if (!ctrl.isAnimating && ctrl.value == 0) {
          return inner!;
        }
        // 两次柔光呼吸，落定后归零。
        final wave = ctrl.value < 1
            ? (0.5 - 0.5 * (ctrl.value * 4 * 3.1415926535).clamp(0, 13))
            : 0.0;
        final pulse = ctrl.isAnimating
            ? (1 - ctrl.value) * (0.28 + 0.14 * (wave.abs()))
            : 0.0;
        return DecoratedBox(
          decoration: BoxDecoration(
            color: pulse > 0.01
                ? colorScheme.primaryContainer.withValues(
                    alpha: pulse.clamp(0.0, 0.35),
                  )
                : null,
            borderRadius: BorderRadius.circular(16),
          ),
          child: inner,
        );
      },
      child: child,
    );
  }

  Widget _buildBigAnchor(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final l10n = context.l10n;
    final locale = Localizations.localeOf(context).toLanguageTag();
    final row = widget.row;
    final topPad = row.isFirstAnchor ? 6.0 : 12.0;

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final sizeClass = AppBreakpoints.classOf(constraints.maxWidth);
        // 设计稿规范：中宽（600–1023）放大至 34sp，手机与宽屏左栏 27sp。
        final dayFontSize = sizeClass == AppWindowClass.medium ? 34.0 : 27.0;
        final bigNumber = switch (widget.style.group) {
          TimelineGroupBy.day => row.date.day.toString().padLeft(2, '0'),
          TimelineGroupBy.week => 'W${row.weekNumber ?? 1}',
          TimelineGroupBy.month => row.date.month.toString().padLeft(2, '0'),
        };
        final subNumber = switch (widget.style.group) {
          TimelineGroupBy.day => DateFormat.MMM(locale).format(row.date),
          TimelineGroupBy.week => '${row.date.month}/${row.date.day}',
          TimelineGroupBy.month => '${row.date.year}',
        };

        final headingText = _headingLabel(l10n, locale, row);
        final lunarText =
            widget.style.lunar && widget.style.group == TimelineGroupBy.day
            ? CalendarLunarDay.of(row.date).date
            : null;
        final statsText = widget.style.dayStats
            ? l10n.timelineDayStats(
                row.entryCount,
                NumberFormat.decimalPattern(locale).format(row.wordCount),
              )
            : null;
        final chips = _buildDayChips(context, row);

        return Padding(
          padding: EdgeInsets.only(top: topPad, bottom: 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Semantics(
                button: widget.onTapAnchor != null,
                label: l10n.timelineAnchorSemantics(
                  DateFormat.yMd(locale).format(row.date),
                ),
                child: InkWell(
                  onTap: widget.onTapAnchor,
                  onLongPress: widget.onLongPressAnchor,
                  borderRadius: BorderRadius.circular(12),
                  child: SizedBox(
                    width: kTimelineRailWidth,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Text(
                          bigNumber,
                          maxLines: 1,
                          style: theme.textTheme.headlineMedium?.copyWith(
                            fontSize: widget.style.group == TimelineGroupBy.week
                                ? 18
                                : dayFontSize,
                            fontWeight: FontWeight.w800,
                            height: 1.04,
                            letterSpacing: -0.6,
                            color: row.isToday
                                ? colorScheme.primary
                                : colorScheme.onSurface,
                            fontFeatures: const <FontFeature>[
                              FontFeature.tabularFigures(),
                            ],
                          ),
                        ),
                        const SizedBox(height: 1),
                        Text(
                          subNumber,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelSmall?.copyWith(
                            fontSize: 10.5,
                            color: row.isToday
                                ? colorScheme.primary.withValues(alpha: 0.85)
                                : colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: kTimelineRailGap),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: <Widget>[
                          Text(
                            headingText,
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                              color: colorScheme.onSurface,
                            ),
                          ),
                          if (row.isToday)
                            _AnchorPill(
                              text: l10n.timelineJumpQuickToday,
                              background: colorScheme.primaryContainer,
                              foreground: colorScheme.onPrimaryContainer,
                            ),
                          if (lunarText != null)
                            Text(
                              lunarText,
                              style: theme.textTheme.bodySmall?.copyWith(
                                fontSize: 12,
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                          if (statsText != null)
                            Text(
                              statsText,
                              style: theme.textTheme.bodySmall?.copyWith(
                                fontSize: 12,
                                color: colorScheme.onSurfaceVariant,
                                fontFeatures: const <FontFeature>[
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                        ],
                      ),
                      if (chips.isNotEmpty) ...<Widget>[
                        const SizedBox(height: 6),
                        Wrap(spacing: 6, runSpacing: 5, children: chips),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildLabelAnchor(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final l10n = context.l10n;
    final locale = Localizations.localeOf(context).toLanguageTag();
    final row = widget.row;
    final label = _headingLabel(l10n, locale, row, includeDay: true);
    final statsText = widget.style.dayStats
        ? l10n.timelineDayStats(
            row.entryCount,
            NumberFormat.decimalPattern(locale).format(row.wordCount),
          )
        : null;

    return Padding(
      padding: EdgeInsets.only(top: row.isFirstAnchor ? 4 : 10, bottom: 8),
      child: Row(
        children: <Widget>[
          InkWell(
            onTap: widget.onTapAnchor,
            onLongPress: widget.onLongPressAnchor,
            borderRadius: BorderRadius.circular(15),
            child: Container(
              height: 30,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: row.isToday
                    ? colorScheme.primaryContainer
                    : colorScheme.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(15),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    label,
                    style: theme.textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: row.isToday
                          ? colorScheme.onPrimaryContainer
                          : colorScheme.onSurface,
                    ),
                  ),
                  if (row.isToday) ...<Widget>[
                    const SizedBox(width: 6),
                    Text(
                      l10n.timelineJumpQuickToday,
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: colorScheme.primary,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (statsText != null) ...<Widget>[
            const Spacer(),
            Text(
              statsText,
              style: theme.textTheme.bodySmall?.copyWith(
                fontSize: 12,
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
  }

  String _headingLabel(
    AppLocalizations l10n,
    String locale,
    TimelineDateAnchorRow row, {
    bool includeDay = false,
  }) {
    switch (widget.style.group) {
      case TimelineGroupBy.day:
        final datePart = includeDay
            ? DateFormat.MMMd(locale).format(row.date)
            : DateFormat.MMMM(locale).format(row.date);
        if (!widget.style.weekday) return datePart;
        final wd = DateFormat.E(locale).format(row.date);
        return '$datePart · $wd';
      case TimelineGroupBy.week:
        final end = row.groupEndDate ?? row.date.add(const Duration(days: 6));
        final range =
            '${DateFormat.Md(locale).format(row.date)} – '
            '${DateFormat.Md(locale).format(end)}';
        return '${l10n.timelineWeekLabel(row.weekNumber ?? 1)} · $range';
      case TimelineGroupBy.month:
        return DateFormat.yMMMM(locale).format(row.date);
    }
  }

  List<Widget> _buildDayChips(BuildContext context, TimelineDateAnchorRow row) {
    final colorScheme = Theme.of(context).colorScheme;
    final l10n = context.l10n;
    final chips = <Widget>[];

    if (row.isToday && row.streakDays >= 2) {
      chips.add(
        _AnchorPill(
          icon: FontAwesomeIcons.fire,
          text: l10n.timelineStreakBadge(row.streakDays),
          background: colorScheme.primaryContainer.withValues(alpha: 0.72),
          foreground: colorScheme.onPrimaryContainer,
        ),
      );
    }

    if (!widget.showDayChips) return chips;

    for (final mark in row.anniversaries.take(2)) {
      chips.add(
        _AnchorPill(
          icon: FontAwesomeIcons.cakeCandles,
          text: mark.row.title,
          background: colorScheme.tertiaryContainer,
          foreground: colorScheme.onTertiaryContainer,
          onTap: widget.onTapAnniversary,
        ),
      );
    }

    if (row.holiday case final holiday?) {
      chips.add(
        _AnchorPill(
          text: holiday.name,
          background: colorScheme.secondaryContainer,
          foreground: colorScheme.onSecondaryContainer,
        ),
      );
    }

    if (row.dayMood case final dm?) {
      final dmColors = DayMoodColors.of(colorScheme, dm);
      chips.add(
        InkWell(
          onTap: widget.onTapDayMood,
          borderRadius: BorderRadius.circular(11),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: dmColors.tile,
              borderRadius: BorderRadius.circular(11),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                SizedBox(
                  width: 14,
                  height: 14,
                  child: DayMoodFace(mood: dm, color: dmColors.onTile),
                ),
                const SizedBox(width: 4),
                Text(
                  dayMoodLabel(l10n, dm),
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: dmColors.onTile,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return chips;
  }
}

class _AnchorPill extends StatelessWidget {
  const _AnchorPill({
    required this.text,
    required this.background,
    required this.foreground,
    this.icon,
    this.onTap,
  });

  final String text;
  final Color background;
  final Color foreground;
  final FaIconData? icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final pill = Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(11),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (icon != null) ...<Widget>[
            FaIcon(icon!, size: 10, color: foreground),
            const SizedBox(width: 4),
          ],
          Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: foreground,
            ),
          ),
        ],
      ),
    );
    if (onTap == null) return pill;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(11),
      child: pill,
    );
  }
}

/// 成书顺序日记本的章节锚点（左列 `01` 章节徽章，右列章节名与日期跨度）。
class TimelineChapterAnchorWidget extends StatelessWidget {
  const TimelineChapterAnchorWidget({
    super.key,
    required this.row,
    this.onTapChapter,
  });

  final TimelineChapterAnchorRow row;
  final VoidCallback? onTapChapter;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final l10n = context.l10n;
    final locale = Localizations.localeOf(context).toLanguageTag();
    final numLabel = row.chapterIndex > 0
        ? row.chapterIndex.toString().padLeft(2, '0')
        : '—';
    final title = row.title?.trim().isNotEmpty == true
        ? row.title!.trim()
        : l10n.notebookChapterUnassigned;
    String? rangeText;
    if (row.dateRangeStart != null && row.dateRangeEnd != null) {
      final s = DateFormat.Md(locale).format(row.dateRangeStart!);
      final e = DateFormat.Md(locale).format(row.dateRangeEnd!);
      rangeText = s == e ? s : '$s – $e';
    }

    return Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 8),
      child: InkWell(
        onTap: onTapChapter,
        borderRadius: BorderRadius.circular(14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: <Widget>[
            SizedBox(
              width: kTimelineRailWidth,
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: colorScheme.primaryContainer,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    numLabel,
                    style: theme.textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: colorScheme.onPrimaryContainer,
                      fontFeatures: const <FontFeature>[
                        FontFeature.tabularFigures(),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: kTimelineRailGap),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    row.chapterIndex > 0
                        ? '${l10n.timelineChapterAnchorBadge(numLabel)} · $title'
                        : title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: colorScheme.onSurface,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    [
                      l10n.timelineChapterEntryCount(row.entryCount),
                      if (rangeText != null) rangeText,
                    ].join(' · '),
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontSize: 12,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
