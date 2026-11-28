// 快照「写作统计」一节怎么取数：取全部非私密日记打点计算当前连续记录与历史最长
// 连续记录，热力图与本月 / 今年计数仍按窗口聚合。组装见 home_widget_stats_section.dart。

import 'home_widget_data_source.dart';
import 'home_widget_month_section.dart';
import 'home_widget_snapshot_input.dart';
import 'home_widget_stats_section.dart';

Future<Map<String, Object?>> buildHomeWidgetStats(
  HomeWidgetDataSource data,
  HomeWidgetSnapshotInput input,
) async {
  final now = input.now;
  final firstWeekday = homeWidgetFirstWeekday(
    input.weekStart,
    input.l10n.localeName,
  );
  final allMarkers = await data.markersBetween(
    DateTime(1970),
    DateTime(now.year, now.month, now.day + 1),
  );
  final written = homeWidgetWrittenDays(allMarkers, now);
  final streak = homeWidgetStreak(written, now);
  final longest = homeWidgetLongestStreak(written);
  return buildHomeWidgetStatsSection(
    now: now,
    l10n: input.l10n,
    markers: allMarkers,
    firstWeekday: firstWeekday,
    streak: streak,
    longestStreak: longest,
  );
}
