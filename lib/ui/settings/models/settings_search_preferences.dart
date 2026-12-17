import 'dart:convert';

import 'package:flutter/foundation.dart';

/// 设置搜索页的本机偏好：最近搜索记录，存在设置键
/// `app.settings.settings_search`（单个 JSON 对象，不随备份导出、不参与同步）。
///
/// 格式：`{"recent":["应用锁","玻璃"]}`。逐字段容错：坏 JSON 或不是对象时
/// 回落默认值；`recent` 只取非空字符串、按小写去重并截到 [maxRecent] 条。
@immutable
class SettingsSearchPreferences {
  SettingsSearchPreferences({List<String> recent = const <String>[]})
    : recent = List<String>.unmodifiable(_normalizeRecent(recent));

  /// 最多记住的最近搜索条数。
  static const int maxRecent = 8;

  /// 单条最近搜索的最大长度（按码点截断）。
  static const int maxEntryLength = 64;

  static final SettingsSearchPreferences defaults = SettingsSearchPreferences();

  /// 最近的排在最前。
  final List<String> recent;

  /// 记下一次搜索：已有的（不分大小写）移到最前，超出 [maxRecent] 的丢掉。
  SettingsSearchPreferences remember(String keyword) {
    final normalized = keyword.trim();
    if (normalized.isEmpty) return this;
    final lower = normalized.toLowerCase();
    return SettingsSearchPreferences(
      recent: <String>[
        normalized,
        for (final entry in recent)
          if (entry.toLowerCase() != lower) entry,
      ],
    );
  }

  SettingsSearchPreferences forget(String keyword) => SettingsSearchPreferences(
    recent: <String>[
      for (final entry in recent)
        if (entry != keyword) entry,
    ],
  );

  SettingsSearchPreferences clearRecent() => defaults;

  static SettingsSearchPreferences decode(String? raw) {
    if (raw == null || raw.trim().isEmpty) return defaults;
    final Object? node;
    try {
      node = jsonDecode(raw);
    } on FormatException {
      return defaults;
    }
    if (node is! Map) return defaults;
    final rawRecent = node['recent'];
    return SettingsSearchPreferences(
      recent: <String>[
        if (rawRecent is List)
          for (final entry in rawRecent)
            if (entry is String) entry,
      ],
    );
  }

  String encode() => jsonEncode(<String, Object?>{'recent': recent});

  static List<String> _normalizeRecent(List<String> source) {
    final seen = <String>{};
    final result = <String>[];
    for (final raw in source) {
      var entry = raw.trim();
      if (entry.isEmpty) continue;
      if (entry.runes.length > maxEntryLength) {
        entry = String.fromCharCodes(entry.runes.take(maxEntryLength)).trim();
      }
      if (entry.isEmpty || !seen.add(entry.toLowerCase())) continue;
      result.add(entry);
      if (result.length == maxRecent) break;
    }
    return result;
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SettingsSearchPreferences && listEquals(other.recent, recent);

  @override
  int get hashCode => Object.hashAll(recent);
}
