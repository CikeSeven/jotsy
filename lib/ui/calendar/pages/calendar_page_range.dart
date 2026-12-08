part of 'calendar_page.dart';

/// 范围统计区块：替换日历卡片底部的月度概览，标题行写起止日期与天数。
///
/// 统计口径与月度概览一致（[CalendarMonthStats.computeRange]，未解封胶囊
/// 不计，筛选同样生效）；范围可跨月跨年，打点经 [calendarRangeMarkersProvider] 按区间单独
/// 查询。改选终点时新区间的数据到达前沿用上一份打点，统计不会先清零再
/// 出现。
extension _CalendarPageRangeSection on _CalendarPageState {
  Widget _buildRangeSummary(
    CalendarRangeSelection range, {
    required CalendarMarkerFilter filter,
    required List<String> moodOptions,
    required DateTime now,
  }) {
    final markers = ref
        .watch(calendarRangeMarkersProvider((range.first, range.endExclusive)))
        .asData
        ?.value;
    if (markers != null) {
      _cachedRangeMarkers = markers;
    }
    final boundary = ref.watch(diaryDayBoundaryProvider);
    final today = ref.watch(diaryTodayProvider);
    final stats = CalendarMonthStats.computeRange(
      CalendarDaySummary.groupByDay(
        filter.apply(_cachedRangeMarkers, now: now),
        now: now,
        moodOptions: moodOptions,
        boundary: boundary,
      ),
      start: range.first,
      end: range.endExclusive,
      now: today,
      moodOptions: moodOptions,
    );
    return CalendarMonthSummary(
      stats: stats,
      isFuture: range.first.isAfter(today),
      period: CalendarSummaryPeriod.range,
      header: CalendarRangeHeader(
        range: range,
        now: today,
        onExit: _controller.exitRange,
        // 日记本功能关闭时隐藏入口，数据保留：没有“存为日记本”。
        onSaveAsNotebook:
            ref.watch(
              appFeaturesProvider.select((features) => features.notebooks),
            )
            ? () => unawaited(
                runSaveDateRangeAsNotebook(
                  context,
                  ref,
                  first: range.first,
                  last: range.last,
                ),
              )
            : null,
      ),
    );
  }
}
