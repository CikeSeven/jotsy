import 'package:flutter/foundation.dart';

import '../../../utils/date_picker_range.dart';

/// 探索页的统计范围（页面顶部的范围条，及周期回顾的周期）。持久化存的是
/// 枚举名；[custom] 仅用于顶部统计范围，须配合 [ExploreDateRange] 使用。
enum ExplorePeriod { week, month, year, all, custom }

/// 统计范围条里的固定预设（不含手动选择的 [ExplorePeriod.custom]）。
const List<ExplorePeriod> explorePresetPeriods = <ExplorePeriod>[
  ExplorePeriod.week,
  ExplorePeriod.month,
  ExplorePeriod.year,
  ExplorePeriod.all,
];

/// 一段本地日期：[start] 当天零点起（含），[end] 零点止（不含）。
///
/// 日界一律用日期构造（`DateTime(y, m, d + n)`），不加 24 小时，夏令时切换日
/// 仍按本地日期分界。
@immutable
class ExploreDateRange {
  const ExploreDateRange(this.start, this.end);

  /// 由闭区间起止日期（含首尾）构造；[firstDay] 晚于 [lastDay] 时自动交换。
  factory ExploreDateRange.inclusive(DateTime firstDay, DateTime lastDay) {
    final a = DateTime(firstDay.year, firstDay.month, firstDay.day);
    final b = DateTime(lastDay.year, lastDay.month, lastDay.day);
    final lo = a.isAfter(b) ? b : a;
    final hi = a.isAfter(b) ? a : b;
    return ExploreDateRange(lo, DateTime(hi.year, hi.month, hi.day + 1));
  }

  static final RegExp _isoDatePattern = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$');

  /// 解析持久化的闭区间 `YYYY-MM-DD` 起止日期；任一端格式错误、不存在（如
  /// 2 月 30 日）或超出应用日期范围时返回 null。起止倒置时自动交换。
  static ExploreDateRange? tryParseInclusive(Object? startRaw, Object? endRaw) {
    final start = _parseIsoDate(startRaw);
    final end = _parseIsoDate(endRaw);
    if (start == null || end == null) return null;
    return ExploreDateRange.inclusive(start, end);
  }

  /// 格式化本地日期为 `YYYY-MM-DD`，用于跨时区稳定的持久化。
  static String formatIsoDate(DateTime date) {
    final y = date.year.toString().padLeft(4, '0');
    final m = date.month.toString().padLeft(2, '0');
    final d = date.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  static DateTime? _parseIsoDate(Object? raw) {
    if (raw is! String) return null;
    final match = _isoDatePattern.firstMatch(raw);
    if (match == null) return null;
    final year = int.parse(match.group(1)!);
    final month = int.parse(match.group(2)!);
    final day = int.parse(match.group(3)!);
    final date = DateTime(year, month, day);
    // DateTime 会把 2 月 30 日之类自动进位，须核对原年月日。
    if (date.year != year || date.month != month || date.day != day) {
      return null;
    }
    if (date.isBefore(DatePickerRange.firstDate) ||
        date.isAfter(DatePickerRange.lastDate)) {
      return null;
    }
    return date;
  }

  final DateTime start;
  final DateTime end;

  /// 闭区间最后一天（含）；与 [start] 相等时表示单天范围。
  DateTime get lastDay => DateTime(end.year, end.month, end.day - 1);

  /// 区间包含的天数（按 UTC 日历日相减，跨夏令时不差一天）。
  int get dayCount => DateTime.utc(
    end.year,
    end.month,
    end.day,
  ).difference(DateTime.utc(start.year, start.month, start.day)).inDays;

  /// [local] 为本地时间。
  bool contains(DateTime local) =>
      !local.isBefore(start) && local.isBefore(end);

  @override
  bool operator ==(Object other) =>
      other is ExploreDateRange && other.start == start && other.end == end;

  @override
  int get hashCode => Object.hash(start, end);

  @override
  String toString() => 'ExploreDateRange($start, $end)';
}

/// [period] 在 [now]（本地）所在的那一段；[ExplorePeriod.all] 为 null（不限），
/// [ExplorePeriod.custom] 返回 [customRange]。
/// [firstWeekday] 为每周第一天（`DateTime.monday` … `DateTime.sunday`），与
/// 日历的每周起始日一致。
ExploreDateRange? explorePeriodRange(
  ExplorePeriod period,
  DateTime now, {
  required int firstWeekday,
  ExploreDateRange? customRange,
}) {
  final today = DateTime(now.year, now.month, now.day);
  return switch (period) {
    ExplorePeriod.week => () {
      final offset = (today.weekday - firstWeekday + 7) % 7;
      final start = DateTime(today.year, today.month, today.day - offset);
      return ExploreDateRange(
        start,
        DateTime(start.year, start.month, start.day + 7),
      );
    }(),
    ExplorePeriod.month => ExploreDateRange(
      DateTime(today.year, today.month),
      DateTime(today.year, today.month + 1),
    ),
    ExplorePeriod.year => ExploreDateRange(
      DateTime(today.year),
      DateTime(today.year + 1),
    ),
    ExplorePeriod.all => null,
    ExplorePeriod.custom => customRange,
  };
}

/// [range]（[period] 的一段）的上一段：上一周、上个月、去年或等长上一段。
ExploreDateRange explorePreviousRange(
  ExplorePeriod period,
  ExploreDateRange range,
) {
  final start = range.start;
  return switch (period) {
    ExplorePeriod.week => ExploreDateRange(
      DateTime(start.year, start.month, start.day - 7),
      start,
    ),
    ExplorePeriod.month => ExploreDateRange(
      DateTime(start.year, start.month - 1),
      start,
    ),
    ExplorePeriod.custom => ExploreDateRange(
      DateTime(start.year, start.month, start.day - range.dayCount),
      start,
    ),
    ExplorePeriod.year ||
    ExplorePeriod.all => ExploreDateRange(DateTime(start.year - 1), start),
  };
}
