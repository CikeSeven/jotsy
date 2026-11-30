// 相对时间归一与日期校验（纯 Dart）。
//
// 职责：
// 1. 解析并校验 `YYYY-MM-DD` / `YYYY-MM` / `YYYY` 格式及粒度；
// 2. 按来源日记日期或对话发送时刻作为锚点，将“昨天”“上周三”“下个月”“去年”
//    等中英文相对时间表达归一为绝对日期与粒度；
// 3. 当模型给出的日期与本地规则明确识别出的相对时间不一致时，以本地规则
//    为准并标记需要降置信度。

import 'package:meta/meta.dart';

/// 记忆事件日期的精度粒度。
enum AiMemoryDateGranularity {
  day('day'),
  month('month'),
  year('year');

  const AiMemoryDateGranularity(this.wire);

  final String wire;

  static AiMemoryDateGranularity? fromWire(Object? raw) {
    if (raw is! String) return null;
    for (final v in values) {
      if (v.wire == raw) return v;
    }
    return null;
  }
}

/// 经过校验与归一的事件日期。
@immutable
class AiMemoryDate {
  const AiMemoryDate({required this.date, required this.granularity});

  final DateTime date;
  final AiMemoryDateGranularity granularity;

  /// 按粒度格式化为 `YYYY-MM-DD` / `YYYY-MM` / `YYYY`。
  String format() {
    final y = date.year.toString().padLeft(4, '0');
    if (granularity == AiMemoryDateGranularity.year) return y;
    final m = date.month.toString().padLeft(2, '0');
    if (granularity == AiMemoryDateGranularity.month) return '$y-$m';
    final d = date.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  @override
  bool operator ==(Object other) =>
      other is AiMemoryDate &&
      other.granularity == granularity &&
      other.date.year == date.year &&
      other.date.month == date.month &&
      other.date.day == date.day;

  @override
  int get hashCode => Object.hash(granularity, date.year, date.month, date.day);

  @override
  String toString() => 'AiMemoryDate(${format()}, ${granularity.wire})';
}

/// 模型输出日期与本地相对时间兜底比对后的结果。
@immutable
class AiMemoryTimeResolution {
  const AiMemoryTimeResolution({
    this.resolved,
    this.downgradedConfidence = false,
  });

  final AiMemoryDate? resolved;

  /// 模型给出的日期与本地相对时间规则冲突时为 true。
  final bool downgradedConfidence;
}

/// 解析并校验模型或用户给出的日期字符串（支持 `YYYY-MM-DD`、`YYYY-MM`、`YYYY`）。
///
/// 规则（§6.6）：
/// - 日期必须合法（排除如 2025-02-30）；
/// - 不早于 1900 年；
/// - 非计划类（[allowFuture] 为 false）不晚于 [anchor] + 366 天；
/// - 计划/待跟进类允许至 [anchor] + 10 年。
AiMemoryDate? parseAiMemoryDate(
  String? raw, {
  required DateTime anchor,
  bool allowFuture = false,
}) {
  if (raw == null) return null;
  final text = raw.trim();
  if (text.isEmpty) return null;

  final maxDate = DateTime(
    anchor.year + (allowFuture ? 10 : 1),
    anchor.month,
    anchor.day,
  ).add(const Duration(days: 1));
  final minDate = DateTime(1900, 1, 1);

  final dayMatch = _ymdPattern.firstMatch(text);
  if (dayMatch != null) {
    final y = int.parse(dayMatch.group(1)!);
    final m = int.parse(dayMatch.group(2)!);
    final d = int.parse(dayMatch.group(3)!);
    if (m < 1 || m > 12 || d < 1 || d > 31) return null;
    final dt = DateTime(y, m, d);
    if (dt.year != y || dt.month != m || dt.day != d) return null;
    if (dt.isBefore(minDate) || dt.isAfter(maxDate)) return null;
    return AiMemoryDate(date: dt, granularity: AiMemoryDateGranularity.day);
  }

  final monthMatch = _ymPattern.firstMatch(text);
  if (monthMatch != null) {
    final y = int.parse(monthMatch.group(1)!);
    final m = int.parse(monthMatch.group(2)!);
    if (m < 1 || m > 12) return null;
    final dt = DateTime(y, m, 1);
    if (dt.isBefore(minDate) || dt.isAfter(maxDate)) return null;
    return AiMemoryDate(date: dt, granularity: AiMemoryDateGranularity.month);
  }

  final yearMatch = _yPattern.firstMatch(text);
  if (yearMatch != null) {
    final y = int.parse(yearMatch.group(1)!);
    final dt = DateTime(y, 1, 1);
    if (dt.isBefore(minDate) || dt.isAfter(maxDate)) return null;
    return AiMemoryDate(date: dt, granularity: AiMemoryDateGranularity.year);
  }

  return null;
}

/// 从文本中按锚点日期 [anchor] 解析常见的中英文相对时间表达。
///
/// 未识别出明确相对时间表达时返回 null。
AiMemoryDate? resolveRelativeTimeFromText(String text, DateTime anchor) {
  if (text.trim().isEmpty) return null;
  final base = DateTime(anchor.year, anchor.month, anchor.day);

  // N 天前 / N 天后
  final daysAgo = _cnDaysAgoPattern.firstMatch(text);
  if (daysAgo != null) {
    final n = _parseSmallInt(daysAgo.group(1)!);
    if (n != null && n >= 1 && n <= 365) {
      return AiMemoryDate(
        date: base.subtract(Duration(days: n)),
        granularity: AiMemoryDateGranularity.day,
      );
    }
  }
  final daysLater = _cnDaysLaterPattern.firstMatch(text);
  if (daysLater != null) {
    final n = _parseSmallInt(daysLater.group(1)!);
    if (n != null && n >= 1 && n <= 365) {
      return AiMemoryDate(
        date: base.add(Duration(days: n)),
        granularity: AiMemoryDateGranularity.day,
      );
    }
  }

  // 上周X / 这周X / 下周X
  final cnWeekday = _cnRelativeWeekdayPattern.firstMatch(text);
  if (cnWeekday != null) {
    final which = cnWeekday.group(1)!;
    final dayChar = cnWeekday.group(2)!;
    final targetWeekday = _cnWeekdayMap[dayChar];
    if (targetWeekday != null) {
      final monday = base.subtract(Duration(days: base.weekday - 1));
      final weekShift = switch (which) {
        '上周' || '上星期' => -7,
        '下周' || '下星期' => 7,
        _ => 0,
      };
      return AiMemoryDate(
        date: monday.add(Duration(days: weekShift + targetWeekday - 1)),
        granularity: AiMemoryDateGranularity.day,
      );
    }
  }

  // 常见日级相对词（优先匹配更长的“前天/后天”，再匹配“昨天/明天/今天”）。
  if (text.contains('前天') ||
      RegExp(
        r'\bday before yesterday\b',
        caseSensitive: false,
      ).hasMatch(text)) {
    return AiMemoryDate(
      date: base.subtract(const Duration(days: 2)),
      granularity: AiMemoryDateGranularity.day,
    );
  }
  if (text.contains('后天') ||
      RegExp(r'\bday after tomorrow\b', caseSensitive: false).hasMatch(text)) {
    return AiMemoryDate(
      date: base.add(const Duration(days: 2)),
      granularity: AiMemoryDateGranularity.day,
    );
  }
  if (text.contains('昨天') ||
      text.contains('昨日') ||
      RegExp(r'\byesterday\b', caseSensitive: false).hasMatch(text)) {
    return AiMemoryDate(
      date: base.subtract(const Duration(days: 1)),
      granularity: AiMemoryDateGranularity.day,
    );
  }
  if (text.contains('明天') ||
      text.contains('明日') ||
      RegExp(r'\btomorrow\b', caseSensitive: false).hasMatch(text)) {
    return AiMemoryDate(
      date: base.add(const Duration(days: 1)),
      granularity: AiMemoryDateGranularity.day,
    );
  }
  if (text.contains('今天') ||
      text.contains('今日') ||
      RegExp(r'\btoday\b', caseSensitive: false).hasMatch(text)) {
    return AiMemoryDate(date: base, granularity: AiMemoryDateGranularity.day);
  }

  // 月级相对词
  if (text.contains('上个月') ||
      text.contains('上月') ||
      RegExp(r'\blast month\b', caseSensitive: false).hasMatch(text)) {
    final prev = DateTime(base.year, base.month - 1, 1);
    return AiMemoryDate(date: prev, granularity: AiMemoryDateGranularity.month);
  }
  if (text.contains('下个月') ||
      text.contains('下月') ||
      RegExp(r'\bnext month\b', caseSensitive: false).hasMatch(text)) {
    final next = DateTime(base.year, base.month + 1, 1);
    return AiMemoryDate(date: next, granularity: AiMemoryDateGranularity.month);
  }
  if (text.contains('这个月') ||
      text.contains('本月') ||
      RegExp(r'\bthis month\b', caseSensitive: false).hasMatch(text)) {
    return AiMemoryDate(
      date: DateTime(base.year, base.month, 1),
      granularity: AiMemoryDateGranularity.month,
    );
  }

  // 年级相对词
  if (text.contains('去年') ||
      RegExp(r'\blast year\b', caseSensitive: false).hasMatch(text)) {
    return AiMemoryDate(
      date: DateTime(base.year - 1, 1, 1),
      granularity: AiMemoryDateGranularity.year,
    );
  }
  if (text.contains('前年')) {
    return AiMemoryDate(
      date: DateTime(base.year - 2, 1, 1),
      granularity: AiMemoryDateGranularity.year,
    );
  }
  if (text.contains('明年') ||
      RegExp(r'\bnext year\b', caseSensitive: false).hasMatch(text)) {
    return AiMemoryDate(
      date: DateTime(base.year + 1, 1, 1),
      granularity: AiMemoryDateGranularity.year,
    );
  }
  if (text.contains('今年') ||
      RegExp(r'\bthis year\b', caseSensitive: false).hasMatch(text)) {
    return AiMemoryDate(
      date: DateTime(base.year, 1, 1),
      granularity: AiMemoryDateGranularity.year,
    );
  }

  return null;
}

/// 综合模型给出的日期与原文里的相对时间（§6.6）。
///
/// 若原文包含明确的相对时间表达且与模型输出矛盾，以本地规则为准并标记
/// [AiMemoryTimeResolution.downgradedConfidence] 为 true。
AiMemoryTimeResolution reconcileMemoryDate({
  String? modelDate,
  required String sourceText,
  required DateTime anchor,
  bool allowFuture = false,
}) {
  final parsedModel = parseAiMemoryDate(
    modelDate,
    anchor: anchor,
    allowFuture: allowFuture,
  );
  final localRelative = resolveRelativeTimeFromText(sourceText, anchor);
  if (localRelative == null) {
    return AiMemoryTimeResolution(resolved: parsedModel);
  }
  if (parsedModel == null) {
    return AiMemoryTimeResolution(resolved: localRelative);
  }
  // 同一粒度下日期完全一致，或模型在更粗粒度下与本地规则相容，不视为冲突。
  if (_datesCompatible(parsedModel, localRelative)) {
    return AiMemoryTimeResolution(resolved: parsedModel);
  }
  return AiMemoryTimeResolution(
    resolved: localRelative,
    downgradedConfidence: true,
  );
}

bool _datesCompatible(AiMemoryDate a, AiMemoryDate b) {
  if (a.date.year != b.date.year) return false;
  if (a.granularity == AiMemoryDateGranularity.year ||
      b.granularity == AiMemoryDateGranularity.year) {
    return true;
  }
  if (a.date.month != b.date.month) return false;
  if (a.granularity == AiMemoryDateGranularity.month ||
      b.granularity == AiMemoryDateGranularity.month) {
    return true;
  }
  return a.date.day == b.date.day;
}

int? _parseSmallInt(String raw) {
  final direct = int.tryParse(raw);
  if (direct != null) return direct;
  return const <String, int>{
    '一': 1,
    '二': 2,
    '两': 2,
    '三': 3,
    '四': 4,
    '五': 5,
    '六': 6,
    '七': 7,
    '八': 8,
    '九': 9,
    '十': 10,
  }[raw];
}

final RegExp _ymdPattern = RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})$');
final RegExp _ymPattern = RegExp(r'^(\d{4})-(\d{1,2})$');
final RegExp _yPattern = RegExp(r'^(\d{4})$');

final RegExp _cnDaysAgoPattern = RegExp(r'(\d{1,3}|[一二两三四五六七八九十])天前');
final RegExp _cnDaysLaterPattern = RegExp(r'(\d{1,3}|[一二两三四五六七八九十])天后');

final RegExp _cnRelativeWeekdayPattern = RegExp(
  r'(上周|上星期|这周|这星期|本周|本星期|下周|下星期)([一二三四五六日天])',
);

const Map<String, int> _cnWeekdayMap = <String, int>{
  '一': DateTime.monday,
  '二': DateTime.tuesday,
  '三': DateTime.wednesday,
  '四': DateTime.thursday,
  '五': DateTime.friday,
  '六': DateTime.saturday,
  '日': DateTime.sunday,
  '天': DateTime.sunday,
};
