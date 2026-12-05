import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../style_library/saved_style.dart';
import 'diary_card_style.dart';
import 'diary_timeline_behavior.dart';

/// 用户保存的一套列表 / 瀑布流卡片样式（“我的样式”）。
typedef DiaryCardSavedStyle = SavedStyle<DiaryCardStyle>;

/// 用户保存的一套时间线样式（与列表 / 瀑布流的“我的样式”相互独立）。
typedef DiaryTimelineSavedStyle = SavedStyle<DiaryTimelineStyle>;

/// 卡片与时间线样式设置的整体：
/// - 列表 / 瀑布流：`current` + `saved`；
/// - 时间线（完全独立）：`timelineStyle` + `savedTimeline` + `timelineBehavior`。
///
/// 仍持久化在单个 JSON 键（`diaryCardStyleRaw`）中，备份恢复与失败回滚保持
/// 原子性；两边读写互不覆盖，与默认完全相同时编码为 null 删除该键。
@immutable
class DiaryCardStyleSettings
    implements StyleLibrary<DiaryCardStyle, DiaryCardStyleSettings> {
  const DiaryCardStyleSettings({
    this.current = DiaryCardStyle.defaults,
    this.saved = const <DiaryCardSavedStyle>[],
    this.timelineStyle = DiaryTimelineStyle.defaults,
    this.savedTimeline = const <DiaryTimelineSavedStyle>[],
    this.timelineBehavior = DiaryTimelineBehavior.defaults,
  });

  static const DiaryCardStyleSettings defaults = DiaryCardStyleSettings();

  static const int maxSaved = SavedStyles.maxItems;
  static const int maxNameLength = SavedStyles.maxNameLength;
  static const int schemaVersion = 1;

  /// 解析持久化的 JSON；null、空串或损坏时返回默认设置。各部分逐项容错，
  /// 并向后兼容旧版把 `timeline` 放在 `current.timeline` 里的存档。
  factory DiaryCardStyleSettings.decode(String? raw) {
    if (raw == null || raw.trim().isEmpty) {
      return defaults;
    }
    Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } catch (_) {
      return defaults;
    }
    if (decoded is! Map) {
      return defaults;
    }
    final rawCurrent = decoded['current'];
    final Object? rawTimelineStyle = decoded.containsKey('timelineStyle')
        ? decoded['timelineStyle']
        : (rawCurrent is Map ? rawCurrent['timeline'] : null);
    return DiaryCardStyleSettings(
      current: DiaryCardStyle.fromJson(rawCurrent),
      saved: SavedStyles.decode(decoded['saved'], DiaryCardStyle.fromJson),
      timelineStyle: DiaryTimelineStyle.fromJson(rawTimelineStyle),
      savedTimeline: SavedStyles.decode(
        decoded['savedTimeline'],
        DiaryTimelineStyle.fromJson,
      ),
      timelineBehavior: DiaryTimelineBehavior.fromJson(
        decoded['timelineBehavior'],
      ),
    );
  }

  @override
  final DiaryCardStyle current;
  @override
  final List<DiaryCardSavedStyle> saved;
  final DiaryTimelineStyle timelineStyle;
  final List<DiaryTimelineSavedStyle> savedTimeline;
  final DiaryTimelineBehavior timelineBehavior;

  bool get isDefault =>
      current.isDefault &&
      saved.isEmpty &&
      timelineStyle.isDefault &&
      savedTimeline.isEmpty &&
      timelineBehavior.isDefault;

  @override
  bool get canSaveMore => saved.length < maxSaved;

  bool get canSaveMoreTimeline => savedTimeline.length < maxSaved;

  /// 默认设置编码为 null（删除键）。
  String? encode() {
    if (isDefault) {
      return null;
    }
    final timelineStyleJson = timelineStyle.toJson();
    final timelineBehaviorJson = timelineBehavior.toJson();
    return jsonEncode(<String, Object>{
      'v': schemaVersion,
      'current': current.toJson(),
      if (saved.isNotEmpty)
        'saved': SavedStyles.encode(saved, (style) => style.toJson()),
      if (timelineStyleJson.isNotEmpty) 'timelineStyle': timelineStyleJson,
      if (savedTimeline.isNotEmpty)
        'savedTimeline': SavedStyles.encode(
          savedTimeline,
          (style) => style.toJson(),
        ),
      if (timelineBehaviorJson.isNotEmpty)
        'timelineBehavior': timelineBehaviorJson,
    });
  }

  static String normalizeName(String raw) => SavedStyles.normalizeName(raw);

  DiaryCardStyleSettings withTimelineStyle(DiaryTimelineStyle style) =>
      DiaryCardStyleSettings(
        current: current,
        saved: saved,
        timelineStyle: style,
        savedTimeline: savedTimeline,
        timelineBehavior: timelineBehavior,
      );

  DiaryCardStyleSettings withTimelineBehavior(DiaryTimelineBehavior value) =>
      DiaryCardStyleSettings(
        current: current,
        saved: saved,
        timelineStyle: timelineStyle,
        savedTimeline: savedTimeline,
        timelineBehavior: value,
      );

  DiaryCardStyleSettings addSavedTimeline(
    String name,
    DiaryTimelineStyle style, {
    DateTime? now,
  }) =>
      _withSavedTimeline(SavedStyles.add(savedTimeline, name, style, now: now));

  DiaryCardStyleSettings renameSavedTimeline(String id, String name) =>
      _withSavedTimeline(SavedStyles.rename(savedTimeline, id, name));

  DiaryCardStyleSettings removeSavedTimeline(String id) =>
      _withSavedTimeline(SavedStyles.remove(savedTimeline, id));

  DiaryCardStyleSettings restoreSavedTimeline(
    DiaryTimelineSavedStyle item,
    int index,
  ) => _withSavedTimeline(SavedStyles.restore(savedTimeline, item, index));

  @override
  DiaryCardStyleSettings withCurrent(DiaryCardStyle style) =>
      DiaryCardStyleSettings(
        current: style,
        saved: saved,
        timelineStyle: timelineStyle,
        savedTimeline: savedTimeline,
        timelineBehavior: timelineBehavior,
      );

  @override
  DiaryCardStyleSettings addSaved(
    String name,
    DiaryCardStyle style, {
    DateTime? now,
  }) => _withSaved(SavedStyles.add(saved, name, style, now: now));

  @override
  DiaryCardStyleSettings renameSaved(String id, String name) =>
      _withSaved(SavedStyles.rename(saved, id, name));

  @override
  DiaryCardStyleSettings removeSaved(String id) =>
      _withSaved(SavedStyles.remove(saved, id));

  @override
  DiaryCardStyleSettings restoreSaved(DiaryCardSavedStyle item, int index) =>
      _withSaved(SavedStyles.restore(saved, item, index));

  DiaryCardSavedStyle? savedById(String id) => SavedStyles.byId(saved, id);

  DiaryCardStyleSettings _withSaved(List<DiaryCardSavedStyle>? next) =>
      next == null
      ? this
      : DiaryCardStyleSettings(
          current: current,
          saved: next,
          timelineStyle: timelineStyle,
          savedTimeline: savedTimeline,
          timelineBehavior: timelineBehavior,
        );

  DiaryCardStyleSettings _withSavedTimeline(
    List<DiaryTimelineSavedStyle>? next,
  ) => next == null
      ? this
      : DiaryCardStyleSettings(
          current: current,
          saved: saved,
          timelineStyle: timelineStyle,
          savedTimeline: next,
          timelineBehavior: timelineBehavior,
        );

  @override
  bool operator ==(Object other) {
    return other is DiaryCardStyleSettings &&
        other.current == current &&
        listEquals(other.saved, saved) &&
        other.timelineStyle == timelineStyle &&
        listEquals(other.savedTimeline, savedTimeline) &&
        other.timelineBehavior == timelineBehavior;
  }

  @override
  int get hashCode => Object.hash(
    current,
    Object.hashAll(saved),
    timelineStyle,
    Object.hashAll(savedTimeline),
    timelineBehavior,
  );
}

/// 将 [DiaryCardStyleSettings] 投影为时间线专属的 [StyleLibrary] 视图，
/// 让时间线复用 `StyleEditorController` 与 `StyleLibraryTab`，同时读写完全不
/// 触碰列表 / 瀑布流的 `current` 与 `saved`。
@immutable
class DiaryTimelineStyleLibrary
    implements StyleLibrary<DiaryTimelineStyle, DiaryTimelineStyleLibrary> {
  const DiaryTimelineStyleLibrary(this.settings);

  final DiaryCardStyleSettings settings;

  @override
  DiaryTimelineStyle get current => settings.timelineStyle;

  @override
  List<DiaryTimelineSavedStyle> get saved => settings.savedTimeline;

  @override
  bool get canSaveMore => settings.canSaveMoreTimeline;

  DiaryTimelineBehavior get behavior => settings.timelineBehavior;

  @override
  DiaryTimelineStyleLibrary withCurrent(DiaryTimelineStyle style) =>
      DiaryTimelineStyleLibrary(settings.withTimelineStyle(style));

  DiaryTimelineStyleLibrary withBehavior(DiaryTimelineBehavior value) =>
      DiaryTimelineStyleLibrary(settings.withTimelineBehavior(value));

  @override
  DiaryTimelineStyleLibrary addSaved(
    String name,
    DiaryTimelineStyle style, {
    DateTime? now,
  }) => DiaryTimelineStyleLibrary(
    settings.addSavedTimeline(name, style, now: now),
  );

  @override
  DiaryTimelineStyleLibrary renameSaved(String id, String name) =>
      DiaryTimelineStyleLibrary(settings.renameSavedTimeline(id, name));

  @override
  DiaryTimelineStyleLibrary removeSaved(String id) =>
      DiaryTimelineStyleLibrary(settings.removeSavedTimeline(id));

  @override
  DiaryTimelineStyleLibrary restoreSaved(
    DiaryTimelineSavedStyle item,
    int index,
  ) => DiaryTimelineStyleLibrary(settings.restoreSavedTimeline(item, index));

  @override
  bool operator ==(Object other) =>
      other is DiaryTimelineStyleLibrary && other.settings == settings;

  @override
  int get hashCode => settings.hashCode;
}
