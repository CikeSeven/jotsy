// 跨日分界（“新的一天开始时间”）的配置模型与纯函数换算。
//
// 输入：设置服务保存的 JSON 原文（`app.settings.day_start`）与任意本地或 UTC
// 时间戳；输出：逻辑日期、查询时间区间、跨日判定与时刻文本。无副作用、不依赖
// Flutter Widgets，供数据库、日历、探索、待办、提醒、AI 与小组件共用。
//
// 设计原则：
// 1. 底层数据库永远存储真实墙钟时间戳（`created_at` 等），不篡改原值；
// 2. 分界点限制在整点 00:00–06:00（0 表示自然日，即关闭；对应 24–30 小时制）；
// 3. 日记与待办（含打卡与专注）各自可独立开关，关闭时该范围退回 00:00；
// 4. 所有日期加减一律使用日历分量构造（`DateTime(y, m, d ± 1, hour)`），不加减
//    24 小时，夏令时切换日不会偏移。

import 'dart:convert';

import 'package:meta/meta.dart';

/// 跨过午夜但仍属于上一逻辑日（`00:00 <= t < startHour`）的时刻展示方式。
enum DayStartTimeDisplay {
  /// 24+ 小时扩展制（28 / 30 小时制）：如凌晨 01:30 显示为 `25:30`。
  extended24('extended_24'),

  /// 次日标注：如凌晨 01:30 显示为 `次日 01:30`（英文 `Next day 01:30` 等）。
  nextDay('next_day');

  const DayStartTimeDisplay(this.storageName);

  /// 持久化到设置 JSON 的取值；改名会让旧配置回退到默认，不要改。
  final String storageName;

  static DayStartTimeDisplay fromStorage(Object? value) {
    for (final mode in values) {
      if (mode.storageName == value) return mode;
    }
    return extended24;
  }
}

/// 跨日分界的设置（设置 → 通用 → 新的一天开始时间）。不可变。
///
/// 单个 JSON 键 `app.settings.day_start`，逐字段容错；全为默认时编码为 null
///（移除该键），随备份导出与局域网“同步设置”同步。
@immutable
class DayStartSettings {
  const DayStartSettings({
    this.hour = minHour,
    this.applyToDiaries = true,
    this.applyToTodos = true,
    this.timeDisplay = DayStartTimeDisplay.extended24,
  });

  static const int minHour = 0;
  static const int maxHour = 6;

  static const DayStartSettings defaults = DayStartSettings();

  static const String _keyHour = 'hour';
  static const String _keyDiaries = 'diaries';
  static const String _keyTodos = 'todos';
  static const String _keyTimeDisplay = 'time_display';

  /// 新的一天开始的整点小时（0–6；0 表示 00:00 自然日）。
  final int hour;

  /// 是否作用于日记（新建、列表/时间线、日历、这天的心情、探索统计、模板等）。
  final bool applyToDiaries;

  /// 是否作用于待办、打卡与专注（今天视图、打卡归日、专注统计等）。
  final bool applyToTodos;

  /// 跨日时刻的展示方式（24+ 小时制 或 次日标注）。
  final DayStartTimeDisplay timeDisplay;

  /// 合法范围内的规范化小时。
  int get normalizedHour => hour.clamp(minHour, maxHour);

  /// 是否启用了非零点的新一天开始时间。
  bool get isCustom => normalizedHour > minHour;

  /// 日记生态实际生效的分界整点（未勾选日记范围时为 0）。
  int get diaryHour => applyToDiaries ? normalizedHour : 0;

  /// 待办 / 打卡 / 专注实际生效的分界整点（未勾选待办范围时为 0）。
  int get todoHour => applyToTodos ? normalizedHour : 0;

  /// 至少有一个范围实际生效。
  bool get hasAnyActive => diaryHour > 0 || todoHour > 0;

  /// 日记生态使用的跨日边界计算器。
  DayBoundary get diaryBoundary =>
      DayBoundary(startHour: diaryHour, timeDisplay: timeDisplay);

  /// 待办 / 打卡 / 专注使用的跨日边界计算器。
  DayBoundary get todoBoundary =>
      DayBoundary(startHour: todoHour, timeDisplay: timeDisplay);

  DayStartSettings copyWith({
    int? hour,
    bool? applyToDiaries,
    bool? applyToTodos,
    DayStartTimeDisplay? timeDisplay,
  }) => DayStartSettings(
    hour: (hour ?? this.hour).clamp(minHour, maxHour),
    applyToDiaries: applyToDiaries ?? this.applyToDiaries,
    applyToTodos: applyToTodos ?? this.applyToTodos,
    timeDisplay: timeDisplay ?? this.timeDisplay,
  );

  /// 逐字段容错解码；空值、坏 JSON 或非对象回退到 [defaults]。
  static DayStartSettings decode(String? raw) {
    if (raw == null || raw.trim().isEmpty) return defaults;
    final Object? node;
    try {
      node = jsonDecode(raw);
    } on FormatException {
      return defaults;
    }
    if (node is! Map) return defaults;
    final rawHour = node[_keyHour];
    final parsedHour = switch (rawHour) {
      int value when value >= minHour && value <= maxHour => value,
      _ => defaults.hour,
    };
    final diaries = node[_keyDiaries];
    final todos = node[_keyTodos];
    return DayStartSettings(
      hour: parsedHour,
      applyToDiaries: diaries is bool ? diaries : defaults.applyToDiaries,
      applyToTodos: todos is bool ? todos : defaults.applyToTodos,
      timeDisplay: DayStartTimeDisplay.fromStorage(node[_keyTimeDisplay]),
    );
  }

  /// 编码为设置 JSON；全为默认时返回 null（删键，不写冗余配置）。
  String? encode() {
    final normalized = copyWith();
    if (normalized == defaults) return null;
    final json = <String, Object>{
      if (normalized.hour != defaults.hour) _keyHour: normalized.hour,
      if (normalized.applyToDiaries != defaults.applyToDiaries)
        _keyDiaries: normalized.applyToDiaries,
      if (normalized.applyToTodos != defaults.applyToTodos)
        _keyTodos: normalized.applyToTodos,
      if (normalized.timeDisplay != defaults.timeDisplay)
        _keyTimeDisplay: normalized.timeDisplay.storageName,
    };
    return json.isEmpty ? null : jsonEncode(json);
  }

  @override
  bool operator ==(Object other) =>
      other is DayStartSettings &&
      other.normalizedHour == normalizedHour &&
      other.applyToDiaries == applyToDiaries &&
      other.applyToTodos == applyToTodos &&
      other.timeDisplay == timeDisplay;

  @override
  int get hashCode =>
      Object.hash(normalizedHour, applyToDiaries, applyToTodos, timeDisplay);
}

/// 单个生效范围的跨日分界纯函数工具。
@immutable
class DayBoundary {
  const DayBoundary({
    this.startHour = 0,
    this.timeDisplay = DayStartTimeDisplay.extended24,
  }) : assert(startHour >= 0 && startHour <= DayStartSettings.maxHour);

  /// 自然日（00:00 分界，不偏移）。
  static const DayBoundary midnight = DayBoundary();

  /// 新一天开始的整点小时（0–6）。
  final int startHour;

  /// 跨日时刻的展示方式。
  final DayStartTimeDisplay timeDisplay;

  /// 是否启用了跨日偏移。
  bool get isShifted => startHour > 0;

  /// 是否为默认的自然日（00:00 分界）。
  bool get isDefault => !isShifted;

  /// SQLite `unixepoch` 查询时扣除的偏移秒数（供 `strftime` 等 SQL 函数使用）。
  int get offsetSeconds => startHour * 3600;

  /// [instant] 归属的逻辑日期（返回该逻辑日的本地零点 `DateTime(y, m, d)`）。
  DateTime dayOf(DateTime instant) {
    final local = instant.toLocal();
    if (startHour <= 0 || local.hour >= startHour) {
      return DateTime(local.year, local.month, local.day);
    }
    return DateTime(local.year, local.month, local.day - 1);
  }

  /// [instant] 的逻辑日期整数键（`yyyymmdd`）。
  int dayKeyOf(DateTime instant) {
    final d = dayOf(instant);
    return d.year * 10000 + d.month * 100 + d.day;
  }

  /// [a] 与 [b] 是否归属同一个逻辑日。
  bool isSameDay(DateTime a, DateTime b) => dayOf(a) == dayOf(b);

  /// [instant] 是否落在跨午夜后的延续时段（`00:00 <= t < startHour`）。
  bool isOvernight(DateTime instant) {
    if (startHour <= 0) return false;
    return instant.toLocal().hour < startHour;
  }

  /// 逻辑日内的扩展小时数：常规时段返回 `0..23`，跨日延续时段返回 `24..(24 + startHour - 1)`。
  int extendedHourOf(DateTime instant) {
    final local = instant.toLocal();
    if (startHour > 0 && local.hour < startHour) {
      return local.hour + 24;
    }
    return local.hour;
  }

  /// 逻辑日内的分钟序号（`startHour * 60 .. (24 + startHour) * 60 - 1`），用于
  /// 日历当日时间线等需要把 `01:30` 排在 `23:30` 之后的日内排序。
  int minuteOfDay(DateTime instant) {
    final local = instant.toLocal();
    return extendedHourOf(local) * 60 + local.minute;
  }

  /// 逻辑日 [day] 的开始时刻（含）：`day` 当天的 `startHour:00`。
  DateTime dayStart(DateTime day) =>
      DateTime(day.year, day.month, day.day, startHour);

  /// 逻辑日 [day] 的结束时刻（不含）：次日的 `startHour:00`。
  DateTime dayEndExclusive(DateTime day) =>
      DateTime(day.year, day.month, day.day + 1, startHour);

  /// 逻辑日 [day] 覆盖的物理时间区间 `[start, endExclusive)`。
  (DateTime, DateTime) dayRange(DateTime day) =>
      (dayStart(day), dayEndExclusive(day));

  /// 逻辑自然月 `(year, month)` 覆盖的物理时间区间 `[start, endExclusive)`。
  (DateTime, DateTime) monthRange(int year, int month) => (
    DateTime(year, month, 1, startHour),
    DateTime(year, month + 1, 1, startHour),
  );

  /// 逻辑自然年 [year] 覆盖的物理时间区间 `[start, endExclusive)`。
  (DateTime, DateTime) yearRange(int year) =>
      (DateTime(year, 1, 1, startHour), DateTime(year + 1, 1, 1, startHour));

  /// 从逻辑日 [fromDay] 到 [toDayInclusive]（两端均含）的物理时间区间 `[start, endExclusive)`。
  (DateTime, DateTime) dateSpanRange(
    DateTime fromDay,
    DateTime toDayInclusive,
  ) => (dayStart(fromDay), dayEndExclusive(toDayInclusive));

  /// [now] 之后下一次翻天（跨入下一个逻辑日）的物理时刻。
  DateTime nextRolloverAfter(DateTime now) {
    final local = now.toLocal();
    final todayCutoff = DateTime(local.year, local.month, local.day, startHour);
    if (local.isBefore(todayCutoff)) {
      return todayCutoff;
    }
    return DateTime(local.year, local.month, local.day + 1, startHour);
  }

  /// 格式化时刻文本（24 小时制 `HH:mm`）；落在跨日延续时段时按 [timeDisplay]
  /// 输出 `25:30` 或由 [formatNextDay] 包装的 `次日 01:30`。
  ///
  /// [compact] 为 true 时用于时间线极窄轨道节点等容不下前缀的位置：扩展制仍
  /// 输出 `25:30`（与 `01:30` 等宽），次日标注模式退回 `01:30`（由调用方决定
  /// 是否配微小 `+1` 标记）。
  String formatClock(
    DateTime instant, {
    required String Function(String hhmm) formatNextDay,
    bool compact = false,
  }) {
    final local = instant.toLocal();
    final mm = _twoDigits(local.minute);
    if (!isOvernight(local)) {
      return '${_twoDigits(local.hour)}:$mm';
    }
    return switch (timeDisplay) {
      DayStartTimeDisplay.extended24 => '${local.hour + 24}:$mm',
      DayStartTimeDisplay.nextDay =>
        compact
            ? '${_twoDigits(local.hour)}:$mm'
            : formatNextDay('${_twoDigits(local.hour)}:$mm'),
    };
  }

  /// 格式化逻辑日内分钟值（`0 .. (24 + startHour) * 60 - 1`）为时刻文本；
  /// 超出 24 小时的分钟值（`>= 1440`）视为跨日延续时段。
  String formatMinuteOfDay(
    int minuteOfDay, {
    required String Function(String hhmm) formatNextDay,
    bool compact = false,
  }) {
    final hour = minuteOfDay ~/ 60;
    final minute = minuteOfDay % 60;
    final mm = _twoDigits(minute);
    if (hour < 24) {
      return '${_twoDigits(hour)}:$mm';
    }
    return switch (timeDisplay) {
      DayStartTimeDisplay.extended24 => '$hour:$mm',
      DayStartTimeDisplay.nextDay =>
        compact
            ? '${_twoDigits(hour - 24)}:$mm'
            : formatNextDay('${_twoDigits(hour - 24)}:$mm'),
    };
  }

  static String _twoDigits(int value) => value.toString().padLeft(2, '0');

  @override
  bool operator ==(Object other) =>
      other is DayBoundary &&
      other.startHour == startHour &&
      other.timeDisplay == timeDisplay;

  @override
  int get hashCode => Object.hash(startHour, timeDisplay);
}
