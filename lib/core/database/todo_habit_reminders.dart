import 'dart:convert';

import 'package:meta/meta.dart';

/// 打卡提醒在 habit JSON 中的值。时刻为本地一天内的分钟数，
/// 间隔开关与参数独立保存，临时关掉后仍可恢复原来的时间窗。
@immutable
class TodoHabitReminders {
  const TodoHabitReminders.none()
    : fixedMinutes = const <int>[],
      intervalEnabled = false,
      intervalMinutes = defaultInterval,
      startMinute = defaultStart,
      endMinute = defaultEnd,
      _extra = const <String, Object?>{};

  TodoHabitReminders({
    Iterable<int> fixedMinutes = const <int>[],
    this.intervalEnabled = false,
    int intervalMinutes = defaultInterval,
    int startMinute = defaultStart,
    int endMinute = defaultEnd,
    Map<String, Object?> extra = const <String, Object?>{},
  }) : fixedMinutes = List<int>.unmodifiable(
         (fixedMinutes.where(_validMinute).toSet().toList()..sort()).take(
           maxFixedTimes,
         ),
       ),
       intervalMinutes = intervals.contains(intervalMinutes)
           ? intervalMinutes
           : defaultInterval,
       startMinute =
           startMinute < endMinute &&
               _validMinute(startMinute) &&
               _validMinute(endMinute)
           ? startMinute
           : defaultStart,
       endMinute =
           startMinute < endMinute &&
               _validMinute(startMinute) &&
               _validMinute(endMinute)
           ? endMinute
           : defaultEnd,
       _extra = Map<String, Object?>.unmodifiable(extra);

  static const int maxFixedTimes = 3;
  static const int defaultFixedTime = 21 * 60;
  static const int defaultInterval = 120;
  static const int defaultStart = 9 * 60;
  static const int defaultEnd = 21 * 60;
  static const List<int> intervals = <int>[60, 90, 120, 180, 240];

  final List<int> fixedMinutes;
  final bool intervalEnabled;
  final int intervalMinutes;
  final int startMinute;
  final int endMinute;
  final Map<String, Object?> _extra;

  static bool _validMinute(int value) => value >= 0 && value < 24 * 60;

  TodoHabitReminders copyWith({
    Iterable<int>? fixedMinutes,
    bool? intervalEnabled,
    int? intervalMinutes,
    int? startMinute,
    int? endMinute,
  }) => TodoHabitReminders(
    fixedMinutes: fixedMinutes ?? this.fixedMinutes,
    intervalEnabled: intervalEnabled ?? this.intervalEnabled,
    intervalMinutes: intervalMinutes ?? this.intervalMinutes,
    startMinute: startMinute ?? this.startMinute,
    endMinute: endMinute ?? this.endMinute,
    extra: _extra,
  );

  Map<String, Object?> toJson() => <String, Object?>{
    ..._extra,
    if (fixedMinutes.isNotEmpty) 'times': fixedMinutes,
    if (intervalEnabled) 'intervalEnabled': true,
    if (intervalMinutes != defaultInterval) 'intervalMinutes': intervalMinutes,
    if (startMinute != defaultStart) 'startMinute': startMinute,
    if (endMinute != defaultEnd) 'endMinute': endMinute,
  };

  static TodoHabitReminders fromJson(Object? raw) {
    if (raw is! Map) return const TodoHabitReminders.none();
    const known = <String>{
      'times',
      'intervalEnabled',
      'intervalMinutes',
      'startMinute',
      'endMinute',
    };
    int minute(String key, int fallback) {
      final value = raw[key];
      return value is int && _validMinute(value) ? value : fallback;
    }

    final times = raw['times'];
    return TodoHabitReminders(
      fixedMinutes: times is List ? times.whereType<int>() : const <int>[],
      intervalEnabled: raw['intervalEnabled'] == true,
      intervalMinutes: minute('intervalMinutes', defaultInterval),
      startMinute: minute('startMinute', defaultStart),
      endMinute: minute('endMinute', defaultEnd),
      extra: <String, Object?>{
        for (final entry in raw.entries)
          if (entry.key is String && !known.contains(entry.key))
            entry.key as String: entry.value,
      },
    );
  }

  @override
  bool operator ==(Object other) =>
      other is TodoHabitReminders &&
      jsonEncode(toJson()) == jsonEncode(other.toJson());

  @override
  int get hashCode => jsonEncode(toJson()).hashCode;
}
