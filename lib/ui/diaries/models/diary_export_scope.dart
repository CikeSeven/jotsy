import 'package:flutter/material.dart' show DateTimeRange;
import 'package:flutter/foundation.dart';

import '../../../core/database/app_database.dart';

enum DiaryExportRange { all, thisYear, last30Days, custom }

/// “导出日记”页的筛选条件：日期范围、标签与是否包含归档。
///
/// 日期按发表日（createdAt 的本地日期）比较，自定义范围首尾两天都包含；
/// 选了多个标签时带有任一标签即可（与日历筛选“同组任选其一”一致）。
/// 未解封的时间胶囊在查询层已经排除（`watchAllActiveDiaries`），导出控制器
/// 还会再兜底一次。
@immutable
class DiaryExportScope {
  const DiaryExportScope({
    this.range = DiaryExportRange.all,
    this.customRange,
    this.tagIds = const <int>{},
    this.includeArchived = true,
  });

  final DiaryExportRange range;

  /// 自定义范围；[range] 不是 custom 时保留，方便来回切换。
  final DateTimeRange? customRange;
  final Set<int> tagIds;
  final bool includeArchived;

  DiaryExportScope copyWith({
    DiaryExportRange? range,
    DateTimeRange? customRange,
    Set<int>? tagIds,
    bool? includeArchived,
  }) {
    return DiaryExportScope(
      range: range ?? this.range,
      customRange: customRange ?? this.customRange,
      tagIds: tagIds ?? this.tagIds,
      includeArchived: includeArchived ?? this.includeArchived,
    );
  }

  /// 当前范围的起止日期（含）；全部日记为 null。
  DateTimeRange? resolveDates(DateTime now) {
    final today = DateTime(now.year, now.month, now.day);
    return switch (range) {
      DiaryExportRange.all => null,
      DiaryExportRange.thisYear => DateTimeRange(
        start: DateTime(now.year),
        end: today,
      ),
      DiaryExportRange.last30Days => DateTimeRange(
        start: today.subtract(const Duration(days: 29)),
        end: today,
      ),
      DiaryExportRange.custom => customRange,
    };
  }

  (DateTime?, DateTime?) _dateBounds(DateTime now) {
    final dates = resolveDates(now);
    if (dates == null) {
      return (null, null);
    }
    return (
      DateTime(dates.start.year, dates.start.month, dates.start.day),
      DateTime(dates.end.year, dates.end.month, dates.end.day + 1),
    );
  }

  bool _matchesFields({
    required bool isArchived,
    required DateTime createdAt,
    required Iterable<int> entryTagIds,
    required DateTime? start,
    required DateTime? endExclusive,
  }) {
    if (!includeArchived && isArchived) {
      return false;
    }
    final created = createdAt.toLocal();
    if (start != null && created.isBefore(start)) {
      return false;
    }
    if (endExclusive != null && !created.isBefore(endExclusive)) {
      return false;
    }
    return tagIds.isEmpty || entryTagIds.any(tagIds.contains);
  }

  List<DiaryWithTags> apply(List<DiaryWithTags> diaries, DateTime now) {
    final (start, endExclusive) = _dateBounds(now);
    return diaries.where((DiaryWithTags detail) {
      final diary = detail.diary;
      return _matchesFields(
        isArchived: diary.isArchived,
        createdAt: diary.createdAt,
        entryTagIds: detail.tags.map((Tag tag) => tag.id),
        start: start,
        endExclusive: endExclusive,
      );
    }).toList();
  }

  /// 对轻量候选列表应用同样的筛选规则，避免筛选阶段载入整库富文本正文。
  List<DiaryExportCandidate> applyCandidates(
    List<DiaryExportCandidate> candidates,
    DateTime now,
  ) {
    final (start, endExclusive) = _dateBounds(now);
    return candidates
        .where(
          (DiaryExportCandidate candidate) => _matchesFields(
            isArchived: candidate.isArchived,
            createdAt: candidate.createdAt,
            entryTagIds: candidate.tagIds,
            start: start,
            endExclusive: endExclusive,
          ),
        )
        .toList();
  }
}
