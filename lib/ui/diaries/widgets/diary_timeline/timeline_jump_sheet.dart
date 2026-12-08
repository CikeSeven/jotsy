import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:intl/intl.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../../../app/theme/app_spacing.dart';
import '../../../../app/theme/expressive_motion.dart';
import '../../../../core/database/notebook_payload.dart';
import '../../../app_surface/widgets/app_glass_field.dart';
import '../../../widgets/app_modal/app_modal_bottom_sheet.dart';
import '../../../widgets/day_boundary_scope.dart';
import '../../../widgets/desktop_horizontal_scroll.dart';
import '../../viewmodels/diary_timeline_stats.dart';

/// 时间线“跳到…”底部面板（严格对齐设计稿《跳到…》）。
///
/// 包含：总篇数与最早日期、“在日历中打开”快捷入口、6 枚快捷胶囊、年份切换、
/// 6×2 月份热力网格、7 列迷你日历与图例；经 `showAppModalBottomSheet` 展示。
Future<void> showTimelineJumpSheet(
  BuildContext context, {
  required TimelineJumpIndex index,
  required DateTime? currentDate,
  required int firstWeekday,
  required bool showOpenInCalendar,
  required ValueChanged<DateTime> onSelectDate,
  ValueChanged<DateTime>? onOpenInCalendar,
}) {
  return showAppModalBottomSheet<void>(
    context: context,
    useSafeArea: true,
    showDragHandle: true,
    isScrollControlled: true,
    sheetAnimationStyle: ExpressiveMotion.reduceMotion(context)
        ? AnimationStyle.noAnimation
        : null,
    builder: (BuildContext sheetContext) => _TimelineJumpSheetBody(
      index: index,
      currentDate: currentDate,
      firstWeekday: firstWeekday,
      showOpenInCalendar: showOpenInCalendar,
      onSelectDate: (DateTime d) {
        Navigator.of(sheetContext).pop();
        onSelectDate(d);
      },
      onOpenInCalendar: onOpenInCalendar == null
          ? null
          : (DateTime d) {
              Navigator.of(sheetContext).pop();
              onOpenInCalendar(d);
            },
    ),
  );
}

class _TimelineJumpSheetBody extends StatefulWidget {
  const _TimelineJumpSheetBody({
    required this.index,
    required this.currentDate,
    required this.firstWeekday,
    required this.showOpenInCalendar,
    required this.onSelectDate,
    this.onOpenInCalendar,
  });

  final TimelineJumpIndex index;
  final DateTime? currentDate;
  final int firstWeekday;
  final bool showOpenInCalendar;
  final ValueChanged<DateTime> onSelectDate;
  final ValueChanged<DateTime>? onOpenInCalendar;

  @override
  State<_TimelineJumpSheetBody> createState() => _TimelineJumpSheetBodyState();
}

class _TimelineJumpSheetBodyState extends State<_TimelineJumpSheetBody> {
  late int _year;
  late int _month;

  @override
  void initState() {
    super.initState();
    final initial =
        widget.currentDate ?? widget.index.latestDate ?? DateTime.now();
    _year = initial.year;
    _month = initial.month;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final l10n = context.l10n;
    final locale = Localizations.localeOf(context).toLanguageTag();
    final today = DiaryDayBoundaryScope.of(context).dayOf(DateTime.now());
    final index = widget.index;
    final earliest = index.earliestDate;
    final years = index.years.isEmpty ? <int>[today.year] : index.years;
    if (!years.contains(_year)) _year = years.first;

    final maxMonthCount = <int>[
      for (var m = 1; m <= 12; m += 1) index.countInMonth(_year, m),
    ].fold<int>(1, (int a, int b) => a > b ? a : b);

    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.l,
          0,
          AppSpacing.l,
          AppSpacing.xl,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        l10n.timelineJumpTitle,
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      if (earliest != null) ...<Widget>[
                        const SizedBox(height: 2),
                        Text(
                          l10n.timelineJumpSummary(
                            index.totalCount,
                            DateFormat.yMMM(locale).format(earliest),
                          ),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (widget.showOpenInCalendar &&
                    widget.onOpenInCalendar != null)
                  FilledButton.tonalIcon(
                    onPressed: () =>
                        widget.onOpenInCalendar!(DateTime(_year, _month, 1)),
                    icon: const FaIcon(FontAwesomeIcons.calendarDay, size: 12),
                    label: Text(l10n.timelineJumpOpenInCalendar),
                    style:
                        AppGlassField.tonalButtonStyle(context)?.merge(
                          FilledButton.styleFrom(
                            textStyle: theme.textTheme.labelMedium,
                            visualDensity: VisualDensity.compact,
                          ),
                        ) ??
                        FilledButton.styleFrom(
                          textStyle: theme.textTheme.labelMedium,
                          visualDensity: VisualDensity.compact,
                        ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            // 快捷日期胶囊行
            SizedBox(
              height: 34,
              child: DesktopHorizontalScroll(
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: <Widget>[
                    _QuickChip(
                      label: l10n.timelineJumpQuickToday,
                      onTap: () => widget.onSelectDate(today),
                    ),
                    _QuickChip(
                      label: l10n.timelineJumpQuickYesterday,
                      onTap: () => widget.onSelectDate(
                        today.subtract(const Duration(days: 1)),
                      ),
                    ),
                    _QuickChip(
                      label: l10n.timelineJumpQuickWeekAgo,
                      onTap: () => widget.onSelectDate(
                        today.subtract(const Duration(days: 7)),
                      ),
                    ),
                    _QuickChip(
                      label: l10n.timelineJumpQuickMonthAgo,
                      onTap: () => widget.onSelectDate(
                        DateTime(today.year, today.month - 1, today.day),
                      ),
                    ),
                    _QuickChip(
                      label: l10n.timelineJumpQuickYearAgo,
                      onTap: () => widget.onSelectDate(
                        DateTime(today.year - 1, today.month, today.day),
                      ),
                    ),
                    if (earliest != null)
                      _QuickChip(
                        label: l10n.timelineJumpQuickEarliest,
                        onTap: () => widget.onSelectDate(earliest),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),
            // 年份切换条
            SizedBox(
              height: 32,
              child: DesktopHorizontalScroll(
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: years.length,
                  separatorBuilder: (BuildContext _, int _) =>
                      const SizedBox(width: 6),
                  itemBuilder: (BuildContext context, int i) {
                    final y = years[i];
                    final selected = y == _year;
                    return InkWell(
                      onTap: () => setState(() => _year = y),
                      borderRadius: BorderRadius.circular(16),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: selected
                              ? colorScheme.primary
                              : colorScheme.surfaceContainerHigh,
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Text(
                          '$y',
                          style: theme.textTheme.labelMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: selected
                                ? colorScheme.onPrimary
                                : colorScheme.onSurface,
                            fontFeatures: const <FontFeature>[
                              FontFeature.tabularFigures(),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
            const SizedBox(height: 12),
            // 6×2 月份热力网格
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: 12,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 6,
                mainAxisSpacing: 6,
                crossAxisSpacing: 6,
                childAspectRatio: 1.12,
              ),
              itemBuilder: (BuildContext context, int i) {
                final m = i + 1;
                final count = index.countInMonth(_year, m);
                final selected = m == _month;
                final ratio = count == 0 ? 0.0 : (count / maxMonthCount);
                final fill = count == 0
                    ? colorScheme.surfaceContainerLow
                    : colorScheme.primaryContainer.withValues(
                        alpha: 0.32 + 0.68 * ratio,
                      );
                return InkWell(
                  onTap: () {
                    if (selected && count > 0) {
                      final firstInMonth = index.sortedDaysDesc.firstWhere(
                        (DateTime d) => d.year == _year && d.month == m,
                        orElse: () => DateTime(_year, m, 1),
                      );
                      widget.onSelectDate(firstInMonth);
                    } else {
                      setState(() => _month = m);
                    }
                  },
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    decoration: BoxDecoration(
                      color: fill,
                      borderRadius: BorderRadius.circular(12),
                      border: selected
                          ? Border.all(color: colorScheme.primary, width: 1.6)
                          : null,
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: <Widget>[
                        Text(
                          DateFormat.MMM(locale).format(DateTime(_year, m)),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelSmall?.copyWith(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: count > 0
                                ? colorScheme.onPrimaryContainer
                                : colorScheme.onSurfaceVariant,
                          ),
                        ),
                        Text(
                          count > 0 ? l10n.timelineJumpMonthCount(count) : '·',
                          maxLines: 1,
                          style: theme.textTheme.labelSmall?.copyWith(
                            fontSize: 9.5,
                            color: count > 0
                                ? colorScheme.onPrimaryContainer.withValues(
                                    alpha: 0.85,
                                  )
                                : colorScheme.onSurfaceVariant.withValues(
                                    alpha: 0.5,
                                  ),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
            const SizedBox(height: 14),
            _buildMiniCalendar(context, locale),
            const SizedBox(height: 12),
            // 图例
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                _LegendDot(
                  color: colorScheme.surfaceContainerHighest,
                  label: l10n.timelineJumpLegendEmpty,
                ),
                const SizedBox(width: 14),
                _LegendDot(
                  color: colorScheme.primaryContainer,
                  label: l10n.timelineJumpLegendHasEntries,
                ),
                const SizedBox(width: 14),
                _LegendDot(
                  color: colorScheme.primary,
                  label: l10n.timelineJumpLegendSelected,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMiniCalendar(BuildContext context, String locale) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final firstDay = DateTime(_year, _month, 1);
    final daysInMonth = DateUtils.getDaysInMonth(_year, _month);
    final leadingBlanks = (firstDay.weekday - widget.firstWeekday + 7) % 7;
    final totalCells = leadingBlanks + daysInMonth;
    final currentDay = widget.currentDate == null
        ? null
        : DateUtils.dateOnly(widget.currentDate!);

    // 星期表头按 firstWeekday 排列
    final monday = DateTime(2024, 1, 1);
    final weekdays = <String>[
      for (var i = 0; i < 7; i += 1)
        DateFormat.E(
          locale,
        ).format(monday.add(Duration(days: (widget.firstWeekday - 1 + i) % 7))),
    ];

    return Column(
      children: <Widget>[
        Row(
          children: <Widget>[
            for (final wd in weekdays)
              Expanded(
                child: Center(
                  child: Text(
                    wd,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall?.copyWith(
                      fontSize: 10.5,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 6),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: totalCells,
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 7,
            mainAxisSpacing: 4,
            crossAxisSpacing: 4,
            childAspectRatio: 1.15,
          ),
          itemBuilder: (BuildContext context, int i) {
            if (i < leadingBlanks) return const SizedBox.shrink();
            final d = i - leadingBlanks + 1;
            final date = DateTime(_year, _month, d);
            final count = widget.index.countOnDay(date);
            final isCurrent = currentDay == date;
            return InkWell(
              onTap: () => widget.onSelectDate(date),
              borderRadius: BorderRadius.circular(10),
              child: Container(
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: isCurrent
                      ? colorScheme.primary
                      : (count > 0
                            ? colorScheme.primaryContainer.withValues(
                                alpha: 0.55,
                              )
                            : Colors.transparent),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: <Widget>[
                    Text(
                      '$d',
                      style: theme.textTheme.labelMedium?.copyWith(
                        fontWeight: isCurrent || count > 0
                            ? FontWeight.w700
                            : FontWeight.w400,
                        color: isCurrent
                            ? colorScheme.onPrimary
                            : (count > 0
                                  ? colorScheme.onPrimaryContainer
                                  : colorScheme.onSurfaceVariant.withValues(
                                      alpha: 0.55,
                                    )),
                        fontFeatures: const <FontFeature>[
                          FontFeature.tabularFigures(),
                        ],
                      ),
                    ),
                    if (count > 0 && !isCurrent)
                      Container(
                        width: 4,
                        height: 4,
                        margin: const EdgeInsets.only(top: 1),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: colorScheme.primary,
                        ),
                      ),
                  ],
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}

class _QuickChip extends StatelessWidget {
  const _QuickChip({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(17),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: colorScheme.secondaryContainer.withValues(alpha: 0.72),
            borderRadius: BorderRadius.circular(17),
          ),
          child: Text(
            label,
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
              fontWeight: FontWeight.w600,
              color: colorScheme.onSecondaryContainer,
            ),
          ),
        ),
      ),
    );
  }
}

class _LegendDot extends StatelessWidget {
  const _LegendDot({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(3),
          ),
        ),
        const SizedBox(width: 5),
        Text(
          label,
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

/// 成书顺序日记本的章节目录跳转面板（在书序下代替“跳到…”日期面板）。
Future<void> showTimelineChapterDirectorySheet(
  BuildContext context, {
  required List<NotebookChapter> chapters,
  required Map<String?, int> countsByChapterId,
  required ValueChanged<String?> onSelectChapterId,
}) {
  return showAppModalBottomSheet<void>(
    context: context,
    useSafeArea: true,
    showDragHandle: true,
    isScrollControlled: true,
    sheetAnimationStyle: ExpressiveMotion.reduceMotion(context)
        ? AnimationStyle.noAnimation
        : null,
    builder: (BuildContext sheetContext) {
      final theme = Theme.of(sheetContext);
      final colorScheme = theme.colorScheme;
      final l10n = sheetContext.l10n;
      final unassignedCount = countsByChapterId[null] ?? 0;

      return SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.l,
            0,
            AppSpacing.l,
            AppSpacing.xl,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                l10n.timelineChapterDirectoryTitle,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 10),
              for (var i = 0; i < chapters.length; i += 1)
                ListTile(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  leading: Container(
                    width: 32,
                    height: 32,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: colorScheme.primaryContainer,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      (i + 1).toString().padLeft(2, '0'),
                      style: theme.textTheme.labelMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                        color: colorScheme.onPrimaryContainer,
                      ),
                    ),
                  ),
                  title: Text(chapters[i].title),
                  trailing: Text(
                    l10n.timelineChapterEntryCount(
                      countsByChapterId[chapters[i].id] ?? 0,
                    ),
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    onSelectChapterId(chapters[i].id);
                  },
                ),
              if (unassignedCount > 0)
                ListTile(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  leading: Container(
                    width: 32,
                    height: 32,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: colorScheme.surfaceContainerHigh,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      '—',
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  title: Text(l10n.notebookChapterUnassigned),
                  trailing: Text(
                    l10n.timelineChapterEntryCount(unassignedCount),
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    onSelectChapterId(null);
                  },
                ),
            ],
          ),
        ),
      );
    },
  );
}
