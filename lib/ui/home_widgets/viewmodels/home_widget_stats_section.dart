// 快照的「写作统计」一节：连续记录、本月与今年写了多少、最近 [kHomeWidgetHeatWeeks]
// 周每天的热力档位。
//
// 统计不是日记内容：应用锁开着也照常显示（docs/rules/home_widgets.md「隐私」）。日记
// 来自日历的打点查询（已排除私密日记；字数按 `TextStats` 口径），未到期的胶囊不算。
//
// 原生按本机日期取用，应用不在运行时日子照样过：
// - 连续天数给出到哪天为止（`streakEnd`），原生发现中间断了一天以上就显示 0；
// - 本月 / 今年的数字带着它们所属的月份与年份，换了月 / 年原生显示 0；
// - 热力档位从 `start` 起逐日一个字符（0–4），到构建当天为止，之后的日子原生画成空格。
//
// 档位与探索页热力图同一口径（`ExploreHeatmapCard.levelOf`）：篇数 1–4 篇封顶，字数按
// 200 / 600 / 1500 分档。

import 'package:intl/intl.dart';

import '../../../core/database/app_database.dart';
import '../../../core/services/day_start_settings.dart';
import '../../../l10n/app_localizations.dart';
import '../../explore/models/explore_module_data.dart';
import '../../explore/models/explore_module_options.dart';
import '../../explore/sections/explore_heatmap_card.dart';
import 'home_widget_today_section.dart';

/// 热力图最多几周（含本周）：4×4 横着放得下的上限，窄的版式由原生只画最近几周。
const int kHomeWidgetHeatWeeks = 53;

/// 热力图从哪天起：本周第一天往前推 [kHomeWidgetHeatWeeks] - 1 周。
DateTime homeWidgetHeatStart(DateTime now, int firstWeekday) {
  final offset = (now.weekday - firstWeekday + 7) % 7;
  return DateTime(
    now.year,
    now.month,
    now.day - offset - 7 * (kHomeWidgetHeatWeeks - 1),
  );
}

/// 统计要查的起点：热力图的起点与今年 1 月 1 日里较早的那个。
DateTime homeWidgetStatsStart(DateTime now, int firstWeekday) {
  final heat = homeWidgetHeatStart(now, firstWeekday);
  final year = DateTime(now.year);
  return heat.isBefore(year) ? heat : year;
}

/// 连续记录：从今天（今天还没写时从昨天）往前数连着写了几天，以及数到的最后一天
/// （连续的终点，今天或昨天）。没有连续时为 (0, null)。
(int, DateTime?) homeWidgetStreak(Set<String> writtenDays, DateTime now) {
  var probe = DateTime(now.year, now.month, now.day);
  if (!writtenDays.contains(homeWidgetDayKey(probe))) {
    probe = DateTime(probe.year, probe.month, probe.day - 1);
  }
  final end = probe;
  var streak = 0;
  while (writtenDays.contains(homeWidgetDayKey(probe))) {
    streak += 1;
    probe = DateTime(probe.year, probe.month, probe.day - 1);
  }
  return streak == 0 ? (0, null) : (streak, end);
}

/// 历史最长连续记录天数（基于全部非私密写过日记的日期集合）。
int homeWidgetLongestStreak(Set<String> writtenDays) {
  if (writtenDays.isEmpty) return 0;
  final sorted = <DateTime>[
    for (final key in writtenDays)
      if (parseAnniversaryDate(key) case final DateTime day) day,
  ]..sort();
  if (sorted.isEmpty) return 0;
  var best = 1;
  var run = 1;
  for (var i = 1; i < sorted.length; i++) {
    final prev = sorted[i - 1];
    final nextExpected = DateTime(prev.year, prev.month, prev.day + 1);
    if (sorted[i] == nextExpected) {
      run++;
      if (run > best) best = run;
    } else if (sorted[i] != prev) {
      run = 1;
    }
  }
  return best;
}

Map<String, Object?> buildHomeWidgetStatsSection({
  required DateTime now,
  required AppLocalizations l10n,
  required List<DiaryCalendarMarker> markers,
  required int firstWeekday,
  required (int, DateTime?) streak,
  int? longestStreak,
  DayBoundary boundary = DayBoundary.midnight,
}) {
  final today = boundary.dayOf(now);
  final heatStart = homeWidgetHeatStart(today, firstWeekday);
  final days = <String, ({int entries, int words})>{};
  var monthEntries = 0;
  var monthWords = 0;
  var yearEntries = 0;
  var totalEntries = 0;
  var totalWords = 0;
  DateTime? firstDay;
  for (final marker in markers) {
    if (_sealed(marker, now)) continue;
    final created = boundary.dayOf(marker.createdAt);
    final key = homeWidgetDayKey(created);
    final day = days[key];
    days[key] = (
      entries: (day?.entries ?? 0) + 1,
      words: (day?.words ?? 0) + marker.wordCount,
    );
    totalEntries += 1;
    totalWords += marker.wordCount;
    if (firstDay == null || created.isBefore(firstDay)) {
      firstDay = created;
    }
    if (created.year == today.year) {
      yearEntries += 1;
      if (created.month == today.month) {
        monthEntries += 1;
        monthWords += marker.wordCount;
      }
    }
  }
  final entryLevels = StringBuffer();
  final wordLevels = StringBuffer();
  for (
    var day = heatStart;
    !day.isAfter(today);
    day = DateTime(day.year, day.month, day.day + 1)
  ) {
    final counts = days[homeWidgetDayKey(day)];
    final heatDay = ExploreHeatDay(
      day: day,
      entries: counts?.entries ?? 0,
      words: counts?.words ?? 0,
      diaryIds: const <String>[],
    );
    entryLevels.write(
      ExploreHeatmapCard.levelOf(heatDay, ExploreHeatBasis.entries),
    );
    wordLevels.write(
      ExploreHeatmapCard.levelOf(heatDay, ExploreHeatBasis.words),
    );
  }
  final decimal = NumberFormat.decimalPattern(l10n.localeName);
  final (streakDays, streakEnd) = streak;
  final best = (longestStreak ?? homeWidgetLongestStreak(days.keys.toSet()))
      .clamp(streakDays, 100000);
  final writtenDaysCount = days.length;
  final monthEntriesText = decimal.format(monthEntries);
  final monthWordsText = _words(monthWords, l10n.localeName);
  final totalEntriesText = decimal.format(totalEntries);
  final totalWordsText = _totalWords(totalWords, l10n.localeName);
  final yearEntriesText = decimal.format(yearEntries);
  final writtenDaysText = decimal.format(writtenDaysCount);
  final halfYearStart = DateTime(today.year, today.month - 5);
  String shortMonth(DateTime date) => l10n.isZh
      ? '${date.month}月'
      : DateFormat.MMM(l10n.localeName).format(date);
  String? firstWrittenLabel;
  if (firstDay != null) {
    final formattedDate = l10n.isZh
        ? '${firstDay.year} 年 ${firstDay.month} 月'
        : DateFormat.yMMM(l10n.localeName).format(firstDay);
    firstWrittenLabel = l10n.homeWidgetStatsSince(formattedDate);
  }
  return <String, Object?>{
    'streak': streakDays,
    'longestStreak': best,
    if (streakEnd != null) 'streakEnd': homeWidgetDayKey(streakEnd),
    'writtenDays': writtenDaysText,
    'writtenDaysCount': writtenDaysCount,
    'writtenDaysCompact': _compactSmall(writtenDaysCount, l10n.localeName),
    'totalEntries': totalEntriesText,
    'totalEntriesCount': totalEntries,
    'totalEntriesCompact': _compactSmall(totalEntries, l10n.localeName),
    'totalWords': totalWordsText,
    'totalWordsCount': totalWords,
    'totalWordsCompact': _compactSmall(totalWords, l10n.localeName),
    if (firstWrittenLabel != null) 'firstWrittenLabel': firstWrittenLabel,
    'month': '${today.year}-${today.month.toString().padLeft(2, '0')}',
    'monthEntries': monthEntriesText,
    'monthEntriesCount': monthEntries,
    'monthEntriesCompact': _compactSmall(monthEntries, l10n.localeName),
    'monthWords': monthWordsText,
    'monthWordsCount': monthWords,
    'monthWordsCompact': _compactSmall(monthWords, l10n.localeName),
    'monthSummary': l10n.homeWidgetStatsMonthSummary(
      monthEntriesText,
      monthWordsText,
    ),
    'year': today.year,
    'yearEntries': yearEntriesText,
    'yearEntriesCount': yearEntries,
    'yearEntriesCompact': _compactSmall(yearEntries, l10n.localeName),
    'halfYearRange': '${shortMonth(halfYearStart)} — ${shortMonth(today)}',
    'heat': <String, Object?>{
      'start': homeWidgetDayKey(heatStart),
      'entries': entryLevels.toString(),
      'words': wordLevels.toString(),
    },
  };
}

/// 写下这些日记的日子（连续记录的输入），未到期的胶囊不算。
Set<String> homeWidgetWrittenDays(
  Iterable<DiaryCalendarMarker> markers,
  DateTime now, {
  DayBoundary boundary = DayBoundary.midnight,
}) => <String>{
  for (final marker in markers)
    if (!_sealed(marker, now))
      homeWidgetDayKey(boundary.dayOf(marker.createdAt)),
};

bool _sealed(DiaryCalendarMarker marker, DateTime now) {
  final unlockAt = marker.capsuleUnlockAt;
  return unlockAt != null && now.isBefore(unlockAt);
}

/// 本月字数：十万以内写全（带千分位），更多时用紧凑写法（“12万”“120K”），小组件的
/// 数字格放得下。
String _words(int words, String locale) => words < 100000
    ? NumberFormat.decimalPattern(locale).format(words)
    : NumberFormat.compact(locale: locale).format(words);

/// 累计字数（2×2 等大号展示位）：百万以内写全，更多时用紧凑写法。
String _totalWords(int words, String locale) => words < 1000000
    ? NumberFormat.decimalPattern(locale).format(words)
    : NumberFormat.compact(locale: locale).format(words);

/// 1×1 爆炸形勋章里的紧凑写法：4 位以内写纯数字（不带千分位），超 4 位按语言缩写
/// （中文/日文“万”、英文 K/k、俄文 тыс.）。
String _compactSmall(int value, String locale) {
  if (value < 10000) return '$value';
  final lang = locale.split('_').first;
  if (lang == 'zh' || lang == 'ja') {
    final wan = value / 10000.0;
    final formatted = wan >= 100
        ? wan.round().toString()
        : wan.toStringAsFixed(1).replaceFirst(RegExp(r'\.0$'), '');
    return '$formatted万';
  }
  return NumberFormat.compact(locale: locale).format(value);
}
