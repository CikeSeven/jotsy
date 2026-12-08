import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../../core/database/app_database.dart';
import '../../../core/services/day_start_settings.dart';
import '../../../utils/text_stats.dart';

/// 探索页聚合用的一篇日记：概览里的字段先解析好，各卡片的聚合器只读这些
/// 标量，不再各自解析 metadata JSON。
///
/// 时间一律是本地时间；[day] 为当天本地零点（日期构造，不加 24 小时）。
@immutable
class ExploreEntry {
  const ExploreEntry({
    required this.source,
    required this.created,
    required this.day,
    required this.words,
    this.mood,
    this.energy,
    this.weather,
    this.weatherIconCode,
    this.location,
    this.capsuleLockedAt,
  });

  /// 解析概览：metadata 损坏时这些字段为空，不影响篇数与字数。
  factory ExploreEntry.parse(
    ExploreDiaryOverview overview, {
    DayBoundary boundary = DayBoundary.midnight,
  }) {
    final created = overview.createdAt.toLocal();
    Map<Object?, Object?>? root;
    try {
      final decoded = jsonDecode(overview.metadata);
      if (decoded is Map) root = decoded;
    } catch (_) {
      // 损坏的 metadata：只少了心情、天气等附加信息。
    }
    final context = root?['context'];
    final contextMap = context is Map ? context : null;
    final capsule = root?['capsule'];
    final lockedAt = capsule is Map
        ? DateTime.tryParse('${capsule['lockedAt']}')?.toLocal()
        : null;
    return ExploreEntry(
      source: overview,
      created: created,
      day: boundary.dayOf(created),
      words: DiaryWordCounts.of(
        diaryId: overview.diaryId,
        updatedAt: overview.updatedAt,
        text: overview.contentText,
      ),
      mood: _text(contextMap?['moodEmoji']),
      energy: switch (contextMap?['energyLevel']) {
        final num value when value.isFinite => value.toDouble(),
        final String value => double.tryParse(value),
        _ => null,
      },
      weather: _text(contextMap?['weather']),
      weatherIconCode: _text(contextMap?['weatherIconCode']),
      location: _text(contextMap?['location']),
      capsuleLockedAt: lockedAt,
    );
  }

  final ExploreDiaryOverview source;
  final DateTime created;
  final DateTime day;
  final int words;
  final String? mood;
  final double? energy;
  final String? weather;
  final String? weatherIconCode;
  final String? location;

  /// 时间胶囊的封存时间；不是胶囊时为 null。胶囊的发表时间（[created]）就是
  /// 解封时间（概览只含已解封的胶囊）。
  final DateTime? capsuleLockedAt;

  String get diaryId => source.diaryId;
  String get title => source.title;
  DateTime get updatedAt => source.updatedAt;
  List<Tag> get tags => source.tags;

  /// 显式封面（概览不带正文，正文图片不在这里）。
  String? get cover => _text(source.cover);

  /// 本地日期的整数键（yyyymmdd），按天分桶时比 DateTime 便宜。
  int get dayKey => exploreDayKey(day);

  /// 换成同一篇的新概览（标签改名等不改 updatedAt 的变化），解析结果沿用。
  ExploreEntry withSource(ExploreDiaryOverview overview) => ExploreEntry(
    source: overview,
    created: created,
    day: day,
    words: words,
    mood: mood,
    energy: energy,
    weather: weather,
    weatherIconCode: weatherIconCode,
    location: location,
    capsuleLockedAt: capsuleLockedAt,
  );

  static String? _text(Object? raw) {
    if (raw == null) return null;
    final text = '$raw'.trim();
    return text.isEmpty ? null : text;
  }
}

/// 本地日期 → yyyymmdd。
int exploreDayKey(DateTime day) => day.year * 10000 + day.month * 100 + day.day;

/// 一次概览流推送对应的全部条目（顺序同概览：更新时间新 → 旧）。
@immutable
class ExploreEntryIndex {
  ExploreEntryIndex(List<ExploreEntry> entries)
    : entries = List<ExploreEntry>.unmodifiable(entries);

  final List<ExploreEntry> entries;

  bool get isEmpty => entries.isEmpty;
}

/// 条目缓存：同一篇日记（id、更新时间、发表时间与文本指纹都没变）只解析一次。
///
/// 刻意不持有 [ExploreDiaryOverview] 原文（含完整 `contentText` 与 `metadata`）：
/// 既防止 Explore 页面常驻多份全库正文，也消除向后台 worker isolate 传缓存时
/// 把整库正文双份序列化的 2× 内存峰值。每次建索引后只保留本次仍在的日记。
class ExploreEntryCache {
  /// 按 `(startHour, overview)` 弱关联已建 [ExploreEntry]：静态字段不随缓存
  /// 跨 isolate 拷贝，且不同分界整点互不串用，概览被回收后自动释放。
  static final Map<int, Expando<ExploreEntry>> _liveByOverviewForHour =
      <int, Expando<ExploreEntry>>{};

  static Expando<ExploreEntry> _liveExpando(int startHour) =>
      _liveByOverviewForHour.putIfAbsent(
        startHour,
        () => Expando<ExploreEntry>('ExploreEntryCache.live.$startHour'),
      );

  Map<String, _ExploreEntryMemo> _entries = <String, _ExploreEntryMemo>{};
  int _cachedStartHour = -1;

  ExploreEntryIndex index(
    List<ExploreDiaryOverview> overviews, {
    DayBoundary boundary = DayBoundary.midnight,
  }) {
    if (_cachedStartHour != boundary.startHour) {
      _entries = <String, _ExploreEntryMemo>{};
      _cachedStartHour = boundary.startHour;
    }
    final liveByOverview = _liveExpando(boundary.startHour);
    final next = <String, _ExploreEntryMemo>{};
    final list = <ExploreEntry>[];
    for (final overview in overviews) {
      final metaLen = overview.metadata.length;
      final metaHash = overview.metadata.hashCode;
      final textLen = overview.contentText.length;
      final textHash = overview.contentText.hashCode;
      final cached = _entries[overview.diaryId];
      final ExploreEntry entry;
      final _ExploreEntryMemo memo;
      if (cached != null &&
          cached.updatedAt == overview.updatedAt &&
          cached.createdAt == overview.createdAt &&
          cached.metadataLength == metaLen &&
          cached.metadataHash == metaHash &&
          cached.contentTextLength == textLen &&
          cached.contentTextHash == textHash) {
        memo = cached;
        final existing = liveByOverview[overview];
        if (existing != null) {
          entry = existing;
        } else {
          entry = ExploreEntry(
            source: overview,
            created: cached.created,
            day: cached.day,
            words: cached.words,
            mood: cached.mood,
            energy: cached.energy,
            weather: cached.weather,
            weatherIconCode: cached.weatherIconCode,
            location: cached.location,
            capsuleLockedAt: cached.capsuleLockedAt,
          );
          liveByOverview[overview] = entry;
        }
      } else {
        entry = ExploreEntry.parse(overview, boundary: boundary);
        liveByOverview[overview] = entry;
        memo = _ExploreEntryMemo(
          updatedAt: overview.updatedAt,
          createdAt: overview.createdAt,
          metadataLength: metaLen,
          metadataHash: metaHash,
          contentTextLength: textLen,
          contentTextHash: textHash,
          created: entry.created,
          day: entry.day,
          words: entry.words,
          mood: entry.mood,
          energy: entry.energy,
          weather: entry.weather,
          weatherIconCode: entry.weatherIconCode,
          location: entry.location,
          capsuleLockedAt: entry.capsuleLockedAt,
        );
      }
      next[overview.diaryId] = memo;
      list.add(entry);
    }
    _entries = next;
    return ExploreEntryIndex(list);
  }
}

@immutable
class _ExploreEntryMemo {
  const _ExploreEntryMemo({
    required this.updatedAt,
    required this.createdAt,
    required this.metadataLength,
    required this.metadataHash,
    required this.contentTextLength,
    required this.contentTextHash,
    required this.created,
    required this.day,
    required this.words,
    required this.mood,
    required this.energy,
    required this.weather,
    required this.weatherIconCode,
    required this.location,
    required this.capsuleLockedAt,
  });

  final DateTime updatedAt;
  final DateTime createdAt;
  final int metadataLength;
  final int metadataHash;
  final int contentTextLength;
  final int contentTextHash;
  final DateTime created;
  final DateTime day;
  final int words;
  final String? mood;
  final double? energy;
  final String? weather;
  final String? weatherIconCode;
  final String? location;
  final DateTime? capsuleLockedAt;
}
