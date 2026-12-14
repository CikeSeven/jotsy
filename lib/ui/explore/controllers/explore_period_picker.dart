import 'package:flutter/material.dart';

import '../../../core/services/day_start_settings.dart';
import '../../../utils/date_picker_range.dart';
import '../../widgets/app_modal/app_dialog.dart';
import '../models/explore_period.dart';
import '../widgets/explore_date_range_dialog.dart';

/// 探索页手动选择统计日期范围（探索页顶部范围条、自定义页预览与“范围”
/// 标签页共用）。
///
/// 职责边界：
/// - 输入：当前统计范围、已有自定义区间、一周首日、可选测试时钟与跨日分界；
/// - 输出：用户确认后的 [ExploreDateRange]；取消返回 null（调用方保留原范围）。
/// - 副作用：经 [showAppDialog] 弹出支持日历与自动分割输入的双模式对话框，不直接写设置。
Future<ExploreDateRange?> pickExploreDateRange(
  BuildContext context, {
  required ExplorePeriod period,
  required ExploreDateRange? customRange,
  required int firstWeekday,
  DateTime? now,
  DayBoundary boundary = DayBoundary.midnight,
}) async {
  final today = boundary.dayOf(now ?? DateTime.now());
  final firstDate = DatePickerRange.firstDate;
  var lastDate = DateTime(today.year + 1, 12, 31);
  if (lastDate.isAfter(DatePickerRange.lastDate)) {
    lastDate = DatePickerRange.lastDate;
  }

  final initial = exploreInitialDateRange(
    period: period,
    customRange: customRange,
    today: today,
    firstWeekday: firstWeekday,
  );
  // 已有自定义范围若晚于默认的近上限（如备份恢复的未来日期），放宽上限到该
  // 范围末尾（仍不超过 DatePickerRange.lastDate），避免选择器越界。
  if (initial.end.isAfter(lastDate)) {
    lastDate = initial.end.isAfter(DatePickerRange.lastDate)
        ? DatePickerRange.lastDate
        : initial.end;
  }

  final clampedStart = _clampDate(initial.start, firstDate, lastDate);
  final clampedEnd = _clampDate(initial.end, clampedStart, lastDate);
  final currentDate = _clampDate(today, firstDate, lastDate);

  return showAppDialog<ExploreDateRange>(
    context: context,
    builder: (_) => ExploreDateRangeDialog(
      initialRange: DateTimeRange(start: clampedStart, end: clampedEnd),
      firstDate: firstDate,
      lastDate: lastDate,
      currentDate: currentDate,
      firstWeekday: firstWeekday,
    ),
  );
}

/// 计算日期范围选择器打开时的默认预选区间（闭区间，含首尾）。
///
/// - 已处于自定义范围时沿用当前区间，便于微调；
/// - 处于周 / 月 / 年预设时预选该周期从起始日到 [today]（不超周期末）；
/// - 处于“全部”时预选本月 1 日到 [today]（与导出页、AI 回顾一致）。
DateTimeRange exploreInitialDateRange({
  required ExplorePeriod period,
  required ExploreDateRange? customRange,
  required DateTime today,
  required int firstWeekday,
}) {
  final day = DateTime(today.year, today.month, today.day);
  if (period == ExplorePeriod.custom && customRange != null) {
    return DateTimeRange(start: customRange.start, end: customRange.lastDay);
  }
  final preset = explorePeriodRange(period, day, firstWeekday: firstWeekday);
  if (preset != null) {
    final last = preset.lastDay;
    final end = last.isAfter(day) && !preset.start.isAfter(day) ? day : last;
    return DateTimeRange(start: preset.start, end: end);
  }
  return DateTimeRange(start: DateTime(day.year, day.month), end: day);
}

DateTime _clampDate(DateTime value, DateTime min, DateTime max) {
  if (value.isBefore(min)) return min;
  if (value.isAfter(max)) return max;
  return value;
}
