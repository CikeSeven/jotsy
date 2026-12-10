import 'dart:convert';

import 'package:meta/meta.dart';

/// 待办提醒联动系统本地日历的本机配置模型（纯数据，无 IO）。
///
/// 存于单个本机设置键 `app.settings.todo_system_calendar`（不随备份导出、
/// 不参与局域网同步，因为各设备的系统日历 id 与授权状态独立，同步会导致
/// 多端重复写入同一云端日历）。逐字段容错解码，全为默认值时移除该键。
@immutable
class TodoSystemCalendarSettings {
  const TodoSystemCalendarSettings({
    this.enabled = false,
    this.calendarId,
    this.calendarName,
    this.horizonDays = defaultHorizonDays,
    this.includeHabits = true,
  });

  static const int defaultHorizonDays = 7;
  static const List<int> horizonChoices = <int>[3, 7, 14, 30];
  static const TodoSystemCalendarSettings defaults =
      TodoSystemCalendarSettings();

  /// 是否开启本地日历提醒联动。
  final bool enabled;

  /// 用户选定的目标系统日历 id；为 null 表示自动选择系统默认 / 主日历。
  final String? calendarId;

  /// 目标日历的缓存展示名（权限受限或日历列表未加载前用于展示）。
  final String? calendarName;

  /// 同步未来几天内有提醒的待办（默认 7 天，可选 3 / 7 / 14 / 30 天）。
  final int horizonDays;

  /// 是否将已设提醒的打卡同步到系统日历（受 [horizonDays] 与 7 天上限夹住）。
  final bool includeHabits;

  static const _keyEnabled = 'enabled';
  static const _keyCalendarId = 'calendarId';
  static const _keyCalendarName = 'calendarName';
  static const _keyHorizonDays = 'horizonDays';
  static const _keyIncludeHabits = 'includeHabits';

  static TodoSystemCalendarSettings decode(String? raw) {
    if (raw == null || raw.trim().isEmpty) return defaults;
    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      return defaults;
    }
    if (decoded is! Map) return defaults;
    final id = decoded[_keyCalendarId];
    final name = decoded[_keyCalendarName];
    final days = decoded[_keyHorizonDays];
    final normalizedId = id is String && id.trim().isNotEmpty
        ? id.trim()
        : null;
    final normalizedName =
        normalizedId != null && name is String && name.trim().isNotEmpty
        ? name.trim()
        : null;
    return TodoSystemCalendarSettings(
      enabled: decoded[_keyEnabled] == true,
      calendarId: normalizedId,
      calendarName: normalizedName,
      horizonDays: days is int && horizonChoices.contains(days)
          ? days
          : defaultHorizonDays,
      includeHabits: decoded[_keyIncludeHabits] is bool
          ? decoded[_keyIncludeHabits] as bool
          : defaults.includeHabits,
    );
  }

  /// 编码为 JSON；全部为默认值时返回 null 以便移除设置键。
  String? encode() {
    if (this == defaults) return null;
    return jsonEncode(<String, Object?>{
      if (enabled) _keyEnabled: true,
      if (calendarId != null) _keyCalendarId: calendarId,
      if (calendarName != null) _keyCalendarName: calendarName,
      if (horizonDays != defaultHorizonDays) _keyHorizonDays: horizonDays,
      if (includeHabits != defaults.includeHabits)
        _keyIncludeHabits: includeHabits,
    });
  }

  TodoSystemCalendarSettings copyWith({
    bool? enabled,
    String? calendarId,
    String? calendarName,
    bool clearCalendar = false,
    int? horizonDays,
    bool? includeHabits,
  }) {
    final nextId = clearCalendar ? null : (calendarId ?? this.calendarId);
    final nextName = clearCalendar || nextId == null
        ? null
        : (calendarName ?? this.calendarName);
    return TodoSystemCalendarSettings(
      enabled: enabled ?? this.enabled,
      calendarId: nextId,
      calendarName: nextName,
      horizonDays: horizonDays ?? this.horizonDays,
      includeHabits: includeHabits ?? this.includeHabits,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is TodoSystemCalendarSettings &&
      other.enabled == enabled &&
      other.calendarId == calendarId &&
      other.calendarName == calendarName &&
      other.horizonDays == horizonDays &&
      other.includeHabits == includeHabits;

  @override
  int get hashCode => Object.hash(
    enabled,
    calendarId,
    calendarName,
    horizonDays,
    includeHabits,
  );
}
