import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/database/app_database.dart';
import '../../../core/services/day_start_settings.dart';
import '../../../utils/text_stats.dart';
import '../../widgets/mood_band_palette.dart';
import '../models/diary_card_style/diary_timeline_style_enums.dart';
import '../models/diary_mood_palette.dart';

/// 月份分隔卡上单日的心情色带单元。
@immutable
class TimelineMonthDayMood {
  const TimelineMonthDayMood({
    required this.day,
    required this.date,
    required this.entryCount,
    this.moodBand,
  });

  final int day;
  final DateTime date;
  final int entryCount;

  /// `MoodBandPalette` 0–4 档；当天无心情记录时为 null。
  final int? moodBand;
}

/// 时间线月份分隔卡的汇总数据（按自然月）。
@immutable
class TimelineMonthSummary {
  const TimelineMonthSummary({
    required this.year,
    required this.month,
    required this.entryCount,
    required this.wordCount,
    required this.photoCount,
    required this.days,
    this.filteredEntryCount,
  });

  final int year;
  final int month;
  final int entryCount;
  final int wordCount;
  final int photoCount;
  final List<TimelineMonthDayMood> days;

  /// 开启标签筛选时，当月命中的日记篇数；未筛选时为 null。
  final int? filteredEntryCount;
}

/// “那年今日 / 那年这周”横条中的一条历史日记。
@immutable
class TimelineOtdItem {
  const TimelineOtdItem({
    required this.diaryId,
    required this.title,
    required this.preview,
    required this.createdAt,
    required this.yearsAgo,
    this.cover,
    this.moodSlot,
  });

  final String diaryId;
  final String title;
  final String preview;
  final DateTime createdAt;
  final int yearsAgo;
  final String? cover;
  final int? moodSlot;
}

/// “跳到…”面板的完整日期统计与落点查找索引。
@immutable
class TimelineJumpIndex {
  const TimelineJumpIndex({
    required this.totalCount,
    required this.earliestDate,
    required this.latestDate,
    required this.years,
    required this.monthCounts,
    required this.dayCounts,
    required this.sortedDaysDesc,
  });

  static const TimelineJumpIndex empty = TimelineJumpIndex(
    totalCount: 0,
    earliestDate: null,
    latestDate: null,
    years: <int>[],
    monthCounts: <(int, int), int>{},
    dayCounts: <DateTime, int>{},
    sortedDaysDesc: <DateTime>[],
  );

  final int totalCount;
  final DateTime? earliestDate;
  final DateTime? latestDate;
  final List<int> years;
  final Map<(int, int), int> monthCounts;
  final Map<DateTime, int> dayCounts;
  final List<DateTime> sortedDaysDesc;

  bool get isEmpty => totalCount == 0;

  int countInMonth(int year, int month) => monthCounts[(year, month)] ?? 0;

  int countOnDay(DateTime day) => dayCounts[DateUtils.dateOnly(day)] ?? 0;

  /// 按设计稿《跳到…》的落点规则寻找目标日期：
  /// - 目标日有日记：直接落在该日（`wasEmpty = false`）；
  /// - 目标日无日记：选绝对天数差最近的有日记日，距离相同时优先更早的一天
  ///   （`wasEmpty = true`）。
  ({DateTime date, bool wasEmpty})? findNearestDate(DateTime target) {
    if (sortedDaysDesc.isEmpty) return null;
    final normalized = DateUtils.dateOnly(target);
    if (dayCounts.containsKey(normalized)) {
      return (date: normalized, wasEmpty: false);
    }
    DateTime? best;
    var bestDiff = 1 << 30;
    for (final candidate in sortedDaysDesc) {
      final diff = candidate.difference(normalized).inDays.abs();
      if (diff < bestDiff ||
          (diff == bestDiff && best != null && candidate.isBefore(best))) {
        bestDiff = diff;
        best = candidate;
      }
    }
    if (best == null) return null;
    return (date: best, wasEmpty: true);
  }

  /// 从轻量概览构建跳转索引；开启标签筛选时只计入命中的日记。
  factory TimelineJumpIndex.fromOverviews(
    List<ExploreDiaryOverview> overviews, {
    Set<int> requiredTagIds = const <int>{},
    String keyword = '',
    DayBoundary boundary = DayBoundary.midnight,
  }) {
    final filtered = filterTimelineOverviews(
      overviews,
      requiredTagIds: requiredTagIds,
      keyword: keyword,
    );
    if (filtered.isEmpty) return empty;
    final monthCounts = <(int, int), int>{};
    final dayCounts = <DateTime, int>{};
    final yearSet = <int>{};
    DateTime? earliest;
    DateTime? latest;
    for (final item in filtered) {
      final day = boundary.dayOf(item.createdAt);
      yearSet.add(day.year);
      monthCounts[(day.year, day.month)] =
          (monthCounts[(day.year, day.month)] ?? 0) + 1;
      dayCounts[day] = (dayCounts[day] ?? 0) + 1;
      if (earliest == null || day.isBefore(earliest)) earliest = day;
      if (latest == null || day.isAfter(latest)) latest = day;
    }
    final years = yearSet.toList()..sort((a, b) => b.compareTo(a));
    final sortedDays = dayCounts.keys.toList()..sort((a, b) => b.compareTo(a));
    return TimelineJumpIndex(
      totalCount: filtered.length,
      earliestDate: earliest,
      latestDate: latest,
      years: List<int>.unmodifiable(years),
      monthCounts: Map<(int, int), int>.unmodifiable(monthCounts),
      dayCounts: Map<DateTime, int>.unmodifiable(dayCounts),
      sortedDaysDesc: List<DateTime>.unmodifiable(sortedDays),
    );
  }
}

/// 按当前标签与关键词过滤概览条目，用于月份卡与跳转统计口径一致。
List<ExploreDiaryOverview> filterTimelineOverviews(
  List<ExploreDiaryOverview> overviews, {
  Set<int> requiredTagIds = const <int>{},
  String keyword = '',
}) {
  final trimmed = keyword.trim().toLowerCase();
  final terms = trimmed.isEmpty
      ? const <String>[]
      : trimmed.split(RegExp(r'\s+')).where((t) => t.isNotEmpty).toList();
  if (requiredTagIds.isEmpty && terms.isEmpty) {
    return overviews;
  }
  return <ExploreDiaryOverview>[
    for (final item in overviews)
      if (_overviewMatches(item, requiredTagIds, terms)) item,
  ];
}

bool _overviewMatches(
  ExploreDiaryOverview item,
  Set<int> requiredTagIds,
  List<String> terms,
) {
  if (requiredTagIds.isNotEmpty) {
    final tagIds = <int>{for (final t in item.tags) t.id};
    for (final req in requiredTagIds) {
      if (!tagIds.contains(req)) return false;
    }
  }
  if (terms.isNotEmpty) {
    final haystack = '${item.title}\n${item.contentText}'.toLowerCase();
    for (final term in terms) {
      if (!haystack.contains(term)) return false;
    }
  }
  return true;
}

/// 计算截至 [today] 的连续记录天数（用于今天日期锚的“连续记录 N 天”徽章）。
int computeTimelineStreak(
  List<ExploreDiaryOverview> overviews,
  DateTime today, {
  DayBoundary boundary = DayBoundary.midnight,
}) {
  if (overviews.isEmpty) return 0;
  final days = <DateTime>{
    for (final item in overviews) boundary.dayOf(item.createdAt),
  };
  final normalizedToday = DateUtils.dateOnly(today);
  var cursor = days.contains(normalizedToday)
      ? normalizedToday
      : normalizedToday.subtract(const Duration(days: 1));
  if (!days.contains(cursor)) return 0;
  var streak = 0;
  while (days.contains(cursor)) {
    streak += 1;
    cursor = cursor.subtract(const Duration(days: 1));
  }
  return streak;
}

/// 计算“那年今日 / 那年这周”横条数据。
List<TimelineOtdItem> computeTimelineOnThisDay({
  required List<ExploreDiaryOverview> overviews,
  required DateTime today,
  required TimelineOtdRange range,
  required DiaryMoodPalette moodPalette,
  DayBoundary boundary = DayBoundary.midnight,
}) {
  final localToday = DateUtils.dateOnly(today);
  final result = <TimelineOtdItem>[];
  for (final item in overviews) {
    final local = item.createdAt.toLocal();
    final logicalDay = boundary.dayOf(local);
    final yearsAgo = localToday.year - logicalDay.year;
    if (yearsAgo <= 0) continue;
    final matched = switch (range) {
      TimelineOtdRange.day =>
        logicalDay.month == localToday.month &&
            logicalDay.day == localToday.day,
      TimelineOtdRange.week => _isWithinSameWeekWindow(logicalDay, localToday),
    };
    if (!matched) continue;
    final moodEmoji = _extractMoodEmoji(item.metadata);
    final preview = item.contentText.replaceAll(RegExp(r'\s+'), ' ').trim();
    result.add(
      TimelineOtdItem(
        diaryId: item.diaryId,
        title: item.title.trim(),
        preview: preview.length > 80 ? '${preview.substring(0, 80)}…' : preview,
        createdAt: local,
        yearsAgo: yearsAgo,
        cover: item.cover?.trim().isNotEmpty == true
            ? item.cover!.trim()
            : null,
        moodSlot: moodPalette.slotOf(moodEmoji),
      ),
    );
  }
  result.sort((a, b) => b.createdAt.compareTo(a.createdAt));
  return List<TimelineOtdItem>.unmodifiable(result);
}

bool _isWithinSameWeekWindow(DateTime past, DateTime today) {
  // 检查前/当/后三年同月日，覆盖跨年窗口（如 12 月 30 日与 1 月 1 日）。
  for (final year in <int>[today.year - 1, today.year, today.year + 1]) {
    final shifted = DateTime(year, past.month, past.day);
    if (shifted.difference(today).inDays.abs() <= 3) {
      return true;
    }
  }
  return false;
}

/// 计算各自然月的统计与逐日 5 档心情条。
Map<(int, int), TimelineMonthSummary> computeTimelineMonthSummaries({
  required List<ExploreDiaryOverview> overviews,
  required Map<DateTime, DayMood> dayMoods,
  required DiaryMoodPalette moodPalette,
  Set<int> requiredTagIds = const <int>{},
  String keyword = '',
  DayBoundary boundary = DayBoundary.midnight,
}) {
  final isFiltered = requiredTagIds.isNotEmpty || keyword.trim().isNotEmpty;
  final filtered = filterTimelineOverviews(
    overviews,
    requiredTagIds: requiredTagIds,
    keyword: keyword,
  );
  final byMonth = <(int, int), List<ExploreDiaryOverview>>{};
  for (final item in filtered) {
    final day = boundary.dayOf(item.createdAt);
    (byMonth[(day.year, day.month)] ??= <ExploreDiaryOverview>[]).add(item);
  }

  final summaries = <(int, int), TimelineMonthSummary>{};
  for (final entry in byMonth.entries) {
    final (year, month) = entry.key;
    final items = entry.value;
    final daysInMonth = DateUtils.getDaysInMonth(year, month);
    final countByDay = List<int>.filled(daysInMonth + 1, 0);
    final moodSumByDay = List<int>.filled(daysInMonth + 1, 0);
    final moodCountByDay = List<int>.filled(daysInMonth + 1, 0);
    var totalWords = 0;
    var photoCount = 0;

    for (final item in items) {
      final day = boundary.dayOf(item.createdAt);
      final d = day.day.clamp(1, daysInMonth);
      countByDay[d] += 1;
      totalWords += TextStats.countWords(item.contentText);
      if (item.cover != null && item.cover!.trim().isNotEmpty) {
        photoCount += 1;
      }
      final slot = moodPalette.slotOf(_extractMoodEmoji(item.metadata));
      if (slot != null) {
        moodSumByDay[d] += slot;
        moodCountByDay[d] += 1;
      }
    }

    final days = <TimelineMonthDayMood>[
      for (var d = 1; d <= daysInMonth; d += 1)
        () {
          final date = DateTime(year, month, d);
          int? band;
          if (moodCountByDay[d] > 0) {
            final avgWeight = (moodSumByDay[d] / moodCountByDay[d]).round();
            band = MoodBandPalette.bandForWeight(avgWeight);
          } else if (!isFiltered) {
            final dm = dayMoods[date];
            if (dm != null) {
              band = _dayMoodBand(dm);
            }
          }
          return TimelineMonthDayMood(
            day: d,
            date: date,
            entryCount: countByDay[d],
            moodBand: band,
          );
        }(),
    ];

    summaries[(year, month)] = TimelineMonthSummary(
      year: year,
      month: month,
      entryCount: items.length,
      wordCount: totalWords,
      photoCount: photoCount,
      days: List<TimelineMonthDayMood>.unmodifiable(days),
      filteredEntryCount: isFiltered ? items.length : null,
    );
  }
  return summaries;
}

int _dayMoodBand(DayMood mood) {
  // DayMood 共 5 档，直接映射至 MoodBandPalette 的 0..4（低落→开心）。
  final values = DayMood.values;
  final index = values.indexOf(mood);
  if (index < 0 || values.length <= 1) return 2;
  return math.min(4, (index * 4 / (values.length - 1)).round());
}

String? _extractMoodEmoji(String metadataRaw) {
  if (!metadataRaw.contains('moodEmoji')) return null;
  try {
    final decoded = jsonDecode(metadataRaw);
    if (decoded is! Map) return null;
    final ctx = decoded['context'];
    if (ctx is! Map) return null;
    final mood = ctx['moodEmoji'];
    return mood is String && mood.trim().isNotEmpty ? mood.trim() : null;
  } catch (_) {
    return null;
  }
}
