import '../../../core/services/day_start_settings.dart';

/// 由打开者带来的请求值推出新日记的发表时间。
///
/// 新建日记默认在“发表那一刻”发表；日历按日新建或恢复的草稿可以带来一个
/// 请求值 [requested]：
/// - null：取 [now]；
/// - 只含日期（当天 00:00:00.000000）：按 [boundary] 让日记落在请求的逻辑日
///   内、时刻取发表时——若请求日正是逻辑今天，直接取 [now]；若当下处于跨日
///   延续时段（`00:00 <= now < startHour`）且在补写过去某天，则把物理日期
///   顺延一天再拼 [now] 的时分秒，使其逻辑日精确落回请求日而不掉入前一天；
/// - 晚于 [now]：回退到 [now]，不产生未来的发表时间。
///
/// 发布页在写库那一刻调用（进入发布页即发表），而不是由打开者提前算好：
/// 否则在编辑页停留、或从草稿箱续写之后，日记仍记着草稿当初的时间。
DateTime resolvePublishAt(
  DateTime? requested, {
  required DateTime now,
  DayBoundary boundary = DayBoundary.midnight,
}) {
  if (requested == null) {
    return now;
  }
  final local = requested.toLocal();
  final isDateOnly =
      local.hour == 0 &&
      local.minute == 0 &&
      local.second == 0 &&
      local.millisecond == 0 &&
      local.microsecond == 0;
  if (!isDateOnly) {
    return local.isAfter(now) ? now : local;
  }
  final nowLocal = now.toLocal();
  final targetDay = DateTime(local.year, local.month, local.day);
  if (targetDay == boundary.dayOf(nowLocal)) {
    return now;
  }
  final dayOffset = boundary.isOvernight(nowLocal) ? 1 : 0;
  final resolved = DateTime(
    targetDay.year,
    targetDay.month,
    targetDay.day + dayOffset,
    nowLocal.hour,
    nowLocal.minute,
    nowLocal.second,
    nowLocal.millisecond,
    nowLocal.microsecond,
  );
  return resolved.isAfter(now) ? now : resolved;
}
