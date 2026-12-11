// 快照的「心情年历」一节：今年 365/366 天每天的心情档位编码串（`0` 未记、
// `1`..`5` 对应五档心情由低到高）、各月短名、一周起始日与年度统计。
//
// 口径与心情月历、日历年视图完全一致：长按日期记下的“这天的心情”优先，其次是
// 当天非私密日记的平均心情折成五段；应用锁开着也照常显示（不含日记正文）。

import 'package:flutter/material.dart' show DateUtils;
import 'package:intl/intl.dart';

import '../../../core/database/app_database.dart';
import '../../../core/services/day_start_settings.dart';
import '../../../l10n/app_localizations.dart';
import '../../calendar/models/calendar_display_options.dart';
import '../../calendar/viewmodels/calendar_day_summary.dart';
import '../../widgets/mood_band_palette.dart';
import 'home_widget_month_section.dart';
import 'home_widget_today_section.dart';

/// 心情年历 2×2 的近几周数（13 列 × 7 行）。
const int kHomeWidgetYearMoodRecentWeeks = 13;

/// 近 13 周的起始日（含本周第一天往前推 12 周）。
DateTime homeWidgetYearRecentStart(DateTime today, int firstWeekday) {
  final offset = (today.weekday - firstWeekday + 7) % 7;
  return DateTime(
    today.year,
    today.month,
    today.day - offset - 7 * (kHomeWidgetYearMoodRecentWeeks - 1),
  );
}

/// 心情年历查询范围：覆盖当年全年以及跨年时的近 13 周。
(DateTime, DateTime) homeWidgetYearRange(
  DateTime now, {
  DayBoundary boundary = DayBoundary.midnight,
  int firstWeekday = DateTime.monday,
}) {
  final today = boundary.dayOf(now);
  final (yearStart, yearEnd) = boundary.yearRange(today.year);
  final recentStart = boundary
      .dayRange(homeWidgetYearRecentStart(today, firstWeekday))
      .$1;
  return (recentStart.isBefore(yearStart) ? recentStart : yearStart, yearEnd);
}

Map<String, Object?> buildHomeWidgetYearMoodsSection({
  required DateTime now,
  required AppLocalizations l10n,
  required List<DiaryCalendarMarker> markers,
  required Map<String, DayMood> dayMoods,
  required List<String> moodOptions,
  required CalendarWeekStart weekStart,
  DayBoundary boundary = DayBoundary.midnight,
}) {
  final summaries = CalendarDaySummary.groupByDay(
    markers,
    now: now,
    moodOptions: moodOptions,
    boundary: boundary,
  );
  final today = boundary.dayOf(now);
  final year = today.year;
  final firstWeekday = homeWidgetFirstWeekday(weekStart, l10n.localeName);
  int? bandOf(DateTime day) {
    if (day.isAfter(today)) return null;
    final dayMood = dayMoods[homeWidgetDayKey(day)];
    final summary = summaries[day];
    final band = switch ((dayMood, summary?.averageMoodWeight)) {
      (final DayMood mood, _) => mood.index,
      (null, final int weight) => MoodBandPalette.bandForWeight(weight),
      _ => null,
    };
    return band != null && band >= 0 && band < 5 ? band : null;
  }

  final buffer = StringBuffer();
  var logged = 0;
  var happy = 0;
  for (var m = 1; m <= 12; m++) {
    final daysInMonth = DateUtils.getDaysInMonth(year, m);
    for (var d = 1; d <= daysInMonth; d++) {
      final day = DateTime(year, m, d);
      final band = bandOf(day);
      if (band != null) {
        buffer.write('${band + 1}');
        logged++;
        if (band >= 3) happy++;
      } else {
        buffer.write('0');
      }
    }
  }
  final recentStart = homeWidgetYearRecentStart(today, firstWeekday);
  final recentBuffer = StringBuffer();
  var recentHappy = 0;
  for (
    var day = recentStart;
    !day.isAfter(today);
    day = DateTime(day.year, day.month, day.day + 1)
  ) {
    final band = bandOf(day);
    if (band != null) {
      recentBuffer.write('${band + 1}');
      if (band >= 3) recentHappy++;
    } else {
      recentBuffer.write('0');
    }
  }
  final monthLabels = <String>[
    for (var m = 1; m <= 12; m++)
      l10n.isZh
          ? '$m月'
          : DateFormat.MMM(l10n.localeName).format(DateTime(year, m)),
  ];
  final happyPercent = logged > 0 ? '${(happy * 100 / logged).round()}%' : '';
  return <String, Object?>{
    'year': year,
    'days': buffer.toString(),
    'recentStart': homeWidgetDayKey(recentStart),
    'recentDays': recentBuffer.toString(),
    'recentHappyCount': recentHappy,
    'firstWeekday': firstWeekday,
    'monthLabels': monthLabels,
    'loggedCount': logged,
    'happyCount': happy,
    'loggedLabel': l10n.homeWidgetYearPixelsLogged(logged),
    if (happyPercent.isNotEmpty)
      'happyShareLabel': l10n.homeWidgetYearPixelsHappyShare(happyPercent),
  };
}
