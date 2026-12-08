import 'dart:collection';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../../../core/services/app_service.dart';
import '../../../core/services/day_start_settings.dart';
import '../../../utils/provider_retention.dart';
import '../../diaries/viewmodels/diary_card_view_data.dart';
import '../../settings/providers/day_start_settings_provider.dart';

/// 月份、年份、日期与正文首图查询只保留最近使用的实例：family 的参数随
/// 翻页/选日增长，永久保活会把每个访问过的日期及其正文留在内存。短暂保活
/// 仍能让来回切换直接命中；当前仍被监听的日期不受释放期限影响。
///
/// 某个月份的日历打点流（未删除，含归档）。
final calendarMonthMarkersProvider = StreamProvider.autoDispose
    .family<List<DiaryCalendarMarker>, DateTime>((ref, month) {
      retainQueryWhileRecentlyUsed(ref);
      final db = ref.watch(appDatabaseProvider);
      final boundary = ref.watch(diaryDayBoundaryProvider);
      final normalizedMonth = DateTime(month.year, month.month);
      return db.watchDiaryMarkersByMonth(normalizedMonth, boundary: boundary);
    });

/// 某个日期的日记列表流（按 createdAt 与跨日分界归类，未删除，含归档）。
final calendarDayDiariesProvider = StreamProvider.autoDispose
    .family<List<DiaryWithTags>, DateTime>((ref, day) {
      var retainedBytes = 0;
      final checkBudget = retainQueryWhileRecentlyUsed(
        ref,
        estimatedBytes: () => retainedBytes,
      );
      final db = ref.watch(appDatabaseProvider);
      final boundary = ref.watch(diaryDayBoundaryProvider);
      final normalizedDay = DateUtils.dateOnly(day);
      return db.watchDiariesCreatedOnDay(normalizedDay, boundary: boundary).map(
        (items) {
          retainedBytes = estimateDiaryWithTagsListBytes(items);
          checkBudget();
          return items;
        },
      );
    });

/// 某一年的日历打点流（年视图用；未删除，含归档）。
final calendarYearMarkersProvider = StreamProvider.autoDispose
    .family<List<DiaryCalendarMarker>, int>((ref, year) {
      retainQueryWhileRecentlyUsed(ref);
      final db = ref.watch(appDatabaseProvider);
      final boundary = ref.watch(diaryDayBoundaryProvider);
      return db.watchDiaryMarkersForDaySpan(
        DateTime(year, 1, 1),
        DateTime(year + 1, 1, 1),
        boundary: boundary,
      );
    });

/// 日期范围 `[start, end)` 的打点流（选一段日期做统计用，可跨月、跨年）。
///
/// 与按月/按年的打点不同，范围随每次点按变化，键很难复用；autoDispose 让
/// 退出范围选择或改选之后的旧区间不再保持数据库订阅。
final calendarRangeMarkersProvider = StreamProvider.autoDispose
    .family<List<DiaryCalendarMarker>, (DateTime, DateTime)>((ref, range) {
      final db = ref.watch(appDatabaseProvider);
      final boundary = ref.watch(diaryDayBoundaryProvider);
      return db.watchDiaryMarkersForDaySpan(
        range.$1,
        range.$2,
        boundary: boundary,
      );
    });

/// 选中日期在其他年份的同月同日写下的日记（“那年今日”），按年份倒序。
///
/// 只回看 [calendarOnThisDayYearSpan] 年，向后只到今年（之后的年份只可能有
/// 未解封的胶囊，展示层也会过滤掉）。2 月 29 日只在闰年有对应日期，平年
/// 跳过而不是顺延到 3 月 1 日。
final calendarOnThisDayProvider = StreamProvider.autoDispose
    .family<List<DiaryWithTags>, DateTime>((ref, day) {
      var retainedBytes = 0;
      final checkBudget = retainQueryWhileRecentlyUsed(
        ref,
        estimatedBytes: () => retainedBytes,
      );
      final db = ref.watch(appDatabaseProvider);
      final boundary = ref.watch(diaryDayBoundaryProvider);
      final today = ref.watch(diaryTodayProvider);
      return db
          .watchDiariesCreatedInRanges(
            calendarOnThisDayRanges(
              day,
              logicalToday: today,
              boundary: boundary,
            ),
          )
          .map((items) {
            retainedBytes = estimateDiaryWithTagsListBytes(items);
            checkBudget();
            return items;
          });
    });

/// “那年今日”回看的年数上限。
const int calendarOnThisDayYearSpan = 30;

/// 计算 [day] 在其他年份的同月同日区间（按本地日期与 [boundary] 边界）。
///
/// 传入 [logicalToday]（如 `diaryTodayProvider` 的本地零点）时直接取其年份，
/// 避免对已经换算过的逻辑日再做一次 `boundary.dayOf` 偏移；传入真实时钟 [now]
/// 时则经 [boundary] 换算后取年份上限。
List<(DateTime, DateTime)> calendarOnThisDayRanges(
  DateTime day, {
  DateTime? now,
  DateTime? logicalToday,
  DayBoundary boundary = DayBoundary.midnight,
}) {
  assert(now != null || logicalToday != null);
  final ranges = <(DateTime, DateTime)>[];
  final lastYear = (logicalToday ?? boundary.dayOf(now!)).year;
  for (
    var year = day.year - calendarOnThisDayYearSpan;
    year <= lastYear;
    year++
  ) {
    if (year == day.year) {
      continue;
    }
    final startDay = DateTime(year, day.month, day.day);
    if (startDay.month != day.month) {
      // 平年没有 2 月 29 日，DateTime 会溢出到 3 月 1 日。
      continue;
    }
    ranges.add(boundary.dayRange(startDay));
  }
  return ranges;
}

/// 某个月份里无显式封面日记的正文首图：`diaryId → 图片地址`。
///
/// 只有照片样式会 watch 它，其他样式不为解析正文付出任何代价。月份内任意
/// 日记变动都会让查询重新推送整月候选，解析结果按 `(diaryId, updatedAt)`
/// 缓存，未改动的日记不再重复 jsonDecode 正文。
final calendarMonthInlineImagesProvider = StreamProvider.autoDispose
    .family<Map<String, String>, DateTime>((ref, month) {
      retainQueryWhileRecentlyUsed(ref);
      final db = ref.watch(appDatabaseProvider);
      final boundary = ref.watch(diaryDayBoundaryProvider);
      final (start, end) = boundary.monthRange(month.year, month.month);
      return db
          .watchDiaryImageCandidatesInRange(start, end)
          .map(_resolveInlineImages);
    });

Map<String, String> _resolveInlineImages(List<DiaryImageCandidate> rows) {
  final images = <String, String>{};
  for (final row in rows) {
    final image = _InlineImageCache.resolve(row);
    if (image != null) {
      images[row.diaryId] = image;
    }
  }
  return images;
}

/// 正文首图解析结果的 LRU 缓存；`null`（正文里只有“image”字样、没有真正
/// 的图片嵌入）同样缓存，避免每次推送都重新解析。
class _InlineImageCache {
  static const int _maxEntries = 400;
  static final LinkedHashMap<String, String?> _entries =
      LinkedHashMap<String, String?>();

  static String? resolve(DiaryImageCandidate row) {
    final key = '${row.diaryId}_${row.updatedAt.microsecondsSinceEpoch}';
    if (_entries.containsKey(key)) {
      final cached = _entries.remove(key);
      _entries[key] = cached;
      return cached;
    }
    final image = DiaryCardViewData.firstImageInContent(row.content);
    _entries[key] = image;
    if (_entries.length > _maxEntries) {
      _entries.remove(_entries.keys.first);
    }
    return image;
  }

  static void clear() => _entries.clear();
}

/// 清空日历正文首图路径缓存（数据位置迁移后调用）。
void clearCalendarInlineImageCache() => _InlineImageCache.clear();
