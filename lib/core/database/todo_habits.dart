/// 打卡（每天坚持的习惯）的配置与规则（纯函数，无 IO）。
///
/// 打卡是待办的一种：`todos.habit` 列存这份配置（JSON 对象），非 NULL 即
/// 打卡；每打一次卡另存 `todo_checkins` 一行（见 `TodoCheckins`）。打卡没有
/// 截止日、不会逾期，`completed_at` 非空表示“已结束”（不再出现在今天）。
///
/// 存储格式：
/// `{"kind":"amount","goal":2000,"unit":"ml","mode":"atLeast","period":"day",
///   "schedule":{"kind":"weekdays","days":[1,3,5]},"presets":[250,500],
///   "color":"blue","icon":"glass"}`
///
/// 容错：逐字段解码，类型不对或认不出的值只让这一项回到默认；认不出的键原样
/// 保留，编码时写回（旧版本在这台设备上改了目标，也不会丢掉新版本的字段）。
library;

import 'dart:convert';

import 'package:meta/meta.dart';

import 'todo_habit_rules.dart';

export 'todo_habit_rules.dart';

/// 打卡方式。枚举名即持久化值。
enum TodoHabitKind {
  /// 打勾：每点一次记 1 次，目标是每天几次（默认 1）。
  check,

  /// 数值：每次记一个量（喝水 250 ml、跑步 3.2 km），目标是累计量。
  amount,

  /// 计时：每次记分钟数（专注计时结束时也会记一条），目标是累计分钟。
  duration;

  static TodoHabitKind of(Object? raw) {
    for (final value in values) {
      if (value.name == raw) return value;
    }
    return check;
  }
}

/// 目标方向。“至多”只对数值与计时有意义（少喝咖啡、刷手机不超过 1 小时）。
enum TodoHabitGoalMode {
  atLeast,
  atMost;

  static TodoHabitGoalMode of(Object? raw) =>
      raw == atMost.name ? atMost : atLeast;
}

/// 目标按天还是按周累计。按周时不分哪几天，一周内的记录加起来算。
enum TodoHabitPeriod {
  day,
  week;

  static TodoHabitPeriod of(Object? raw) => raw == week.name ? week : day;
}

/// 按天的目标落在哪些天。
enum TodoHabitScheduleKind {
  /// 每天。
  daily,

  /// 每周固定的几天（周一到周日的子集）。
  weekdays,

  /// 每周任意 N 天。
  timesPerWeek,
}

/// 按天的目标落在哪些天（按周累计的打卡总是 [TodoHabitSchedule.daily]）。
@immutable
class TodoHabitSchedule {
  const TodoHabitSchedule.daily()
    : kind = TodoHabitScheduleKind.daily,
      weekdays = const <int>[],
      times = 7;

  /// [days] 为 `DateTime.monday`–`DateTime.sunday`；去重排序，空或全选时为
  /// 每天。
  factory TodoHabitSchedule.weekdays(Iterable<int> days) {
    final set = <int>{
      for (final day in days)
        if (day >= DateTime.monday && day <= DateTime.sunday) day,
    };
    if (set.isEmpty || set.length == 7) return const TodoHabitSchedule.daily();
    return TodoHabitSchedule._(
      TodoHabitScheduleKind.weekdays,
      List<int>.unmodifiable(set.toList()..sort()),
      set.length,
    );
  }

  /// 每周任意 [times] 天（1–6；7 即每天）。
  factory TodoHabitSchedule.timesPerWeek(int times) {
    if (times >= 7) return const TodoHabitSchedule.daily();
    return TodoHabitSchedule._(
      TodoHabitScheduleKind.timesPerWeek,
      const <int>[],
      times < 1 ? 1 : times,
    );
  }

  const TodoHabitSchedule._(this.kind, this.weekdays, this.times);

  final TodoHabitScheduleKind kind;

  /// [TodoHabitScheduleKind.weekdays] 的那几天（升序）。
  final List<int> weekdays;

  /// 每周要达成的天数。
  final int times;

  /// [day] 是不是“要打卡的日子”：每天与每周 N 天的每一天都可以算，固定几天
  /// 的只有那几天。不是的日子照样可以记，只是不要求、不打断连续。
  bool isScheduledOn(DateTime day) =>
      kind != TodoHabitScheduleKind.weekdays || weekdays.contains(day.weekday);

  Map<String, Object?> toJson() => <String, Object?>{
    'kind': kind.name,
    if (kind == TodoHabitScheduleKind.weekdays) 'days': weekdays,
    if (kind == TodoHabitScheduleKind.timesPerWeek) 'times': times,
  };

  static TodoHabitSchedule fromJson(Object? raw) {
    if (raw is! Map) return const TodoHabitSchedule.daily();
    switch (raw['kind']) {
      case 'weekdays':
        final days = raw['days'];
        return TodoHabitSchedule.weekdays(<int>[
          if (days is List)
            for (final day in days)
              if (day is int) day,
        ]);
      case 'timesPerWeek':
        final times = raw['times'];
        return times is int
            ? TodoHabitSchedule.timesPerWeek(times)
            : const TodoHabitSchedule.daily();
      default:
        return const TodoHabitSchedule.daily();
    }
  }

  @override
  bool operator ==(Object other) =>
      other is TodoHabitSchedule &&
      other.kind == kind &&
      other.times == times &&
      _sameInts(other.weekdays, weekdays);

  @override
  int get hashCode => Object.hash(kind, times, Object.hashAll(weekdays));
}

/// 一个打卡的配置。
@immutable
class TodoHabit {
  TodoHabit({
    required this.kind,
    required double goal,
    String unit = '',
    TodoHabitGoalMode mode = TodoHabitGoalMode.atLeast,
    TodoHabitPeriod period = TodoHabitPeriod.day,
    TodoHabitSchedule schedule = const TodoHabitSchedule.daily(),
    Iterable<double> presets = const <double>[],
    this.colorKey = '',
    this.iconKey = '',
    Map<String, Object?> extra = const <String, Object?>{},
  }) : goal = TodoHabitRules.normalizeGoal(kind, goal),
       unit = kind == TodoHabitKind.amount ? _clip(unit.trim(), maxUnit) : '',
       mode = kind == TodoHabitKind.check ? TodoHabitGoalMode.atLeast : mode,
       period = period,
       schedule = period == TodoHabitPeriod.week
           ? const TodoHabitSchedule.daily()
           : schedule,
       presets = kind == TodoHabitKind.check
           ? const <double>[]
           : List<double>.unmodifiable(_normalizePresets(presets)),
       _extra = Map<String, Object?>.unmodifiable(extra);

  /// 单位至多几个字（“公里”“页”“ml”）。
  static const int maxUnit = 12;

  /// 快捷加量至多几个。
  static const int maxPresets = 4;

  final TodoHabitKind kind;

  /// 目标：打勾为每天几次，数值为累计量，计时为累计分钟。按周时是一周的量。
  final double goal;

  /// 数值打卡的单位；其余为空。
  final String unit;
  final TodoHabitGoalMode mode;
  final TodoHabitPeriod period;
  final TodoHabitSchedule schedule;

  /// 快捷加量（升序去重）；打勾没有。
  final List<double> presets;

  /// 配色与图标的键（界面层的色板 / 图标集合）；认不出时按默认显示。
  final String colorKey;
  final String iconKey;

  /// 认不出的键（新版本的字段），编码时原样写回。
  final Map<String, Object?> _extra;

  /// 是否“至少”：达到目标即算完成；“至多”是没超过就算。
  bool get atLeast => mode == TodoHabitGoalMode.atLeast;

  /// 一天的目标量（按周累计时为 null：单独一天没有目标）。
  double? get dailyGoal => period == TodoHabitPeriod.day ? goal : null;

  /// 能不能请“休息日”：只有按天、固定日子的打卡（每天 / 每周固定几天）。
  /// 每周任意 N 天与按周累计本来就允许空几天。
  bool get allowsRestDays =>
      period == TodoHabitPeriod.day &&
      schedule.kind != TodoHabitScheduleKind.timesPerWeek;

  TodoHabit copyWith({
    TodoHabitKind? kind,
    double? goal,
    String? unit,
    TodoHabitGoalMode? mode,
    TodoHabitPeriod? period,
    TodoHabitSchedule? schedule,
    Iterable<double>? presets,
    String? colorKey,
    String? iconKey,
  }) => TodoHabit(
    kind: kind ?? this.kind,
    goal: goal ?? this.goal,
    unit: unit ?? this.unit,
    mode: mode ?? this.mode,
    period: period ?? this.period,
    schedule: schedule ?? this.schedule,
    presets: presets ?? this.presets,
    colorKey: colorKey ?? this.colorKey,
    iconKey: iconKey ?? this.iconKey,
    extra: _extra,
  );

  static const Set<String> _knownKeys = <String>{
    'kind',
    'goal',
    'unit',
    'mode',
    'period',
    'schedule',
    'presets',
    'color',
    'icon',
  };

  Map<String, Object?> toJson() => <String, Object?>{
    ..._extra,
    'kind': kind.name,
    'goal': goal,
    if (unit.isNotEmpty) 'unit': unit,
    if (!atLeast) 'mode': mode.name,
    if (period != TodoHabitPeriod.day) 'period': period.name,
    'schedule': schedule.toJson(),
    if (presets.isNotEmpty) 'presets': presets,
    if (colorKey.isNotEmpty) 'color': colorKey,
    if (iconKey.isNotEmpty) 'icon': iconKey,
  };

  String encode() => jsonEncode(toJson());

  /// 解码 `habit` 列；NULL 为普通待办。原文坏掉（不是 JSON 对象）时仍按打卡
  /// 处理（打勾、每天一次）：这一行本来就是打卡，不能因为配置读不出就混进
  /// 普通待办的列表。
  static TodoHabit? decode(String? raw) {
    if (raw == null) return null;
    Object? json;
    try {
      json = jsonDecode(raw);
    } on FormatException {
      json = null;
    }
    if (json is! Map) return TodoHabit(kind: TodoHabitKind.check, goal: 1);
    final kind = TodoHabitKind.of(json['kind']);
    final goal = json['goal'];
    final presets = json['presets'];
    final unit = json['unit'];
    final color = json['color'];
    final icon = json['icon'];
    return TodoHabit(
      kind: kind,
      goal: goal is num ? goal.toDouble() : 1,
      unit: unit is String ? unit : '',
      mode: TodoHabitGoalMode.of(json['mode']),
      period: TodoHabitPeriod.of(json['period']),
      schedule: TodoHabitSchedule.fromJson(json['schedule']),
      presets: <double>[
        if (presets is List)
          for (final value in presets)
            if (value is num) value.toDouble(),
      ],
      colorKey: color is String ? color : '',
      iconKey: icon is String ? icon : '',
      extra: <String, Object?>{
        for (final entry in json.entries)
          if (entry.key is String && !_knownKeys.contains(entry.key))
            entry.key as String: entry.value,
      },
    );
  }

  @override
  bool operator ==(Object other) =>
      other is TodoHabit &&
      other.kind == kind &&
      other.goal == goal &&
      other.unit == unit &&
      other.mode == mode &&
      other.period == period &&
      other.schedule == schedule &&
      _sameDoubles(other.presets, presets) &&
      other.colorKey == colorKey &&
      other.iconKey == iconKey &&
      jsonEncode(other._extra) == jsonEncode(_extra);

  @override
  int get hashCode => Object.hash(
    kind,
    goal,
    unit,
    mode,
    period,
    schedule,
    Object.hashAll(presets),
    colorKey,
    iconKey,
  );

  static List<double> _normalizePresets(Iterable<double> raw) {
    final set = <double>{
      for (final value in raw)
        if (value.isFinite && value > 0)
          TodoHabitRules.roundValue(value.clamp(0, TodoHabitRules.maxValue)),
    };
    return (set.toList()..sort()).take(maxPresets).toList();
  }
}

String _clip(String text, int max) {
  if (text.runes.length <= max) return text;
  return String.fromCharCodes(text.runes.take(max));
}

bool _sameInts(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

bool _sameDoubles(List<double> a, List<double> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
