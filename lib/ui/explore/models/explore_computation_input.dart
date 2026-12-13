import 'package:flutter/foundation.dart';

import '../../../core/database/app_database.dart';
import '../../../core/services/day_start_settings.dart';
import '../../../l10n/app_localizations.dart';
import '../controllers/explore_data_builder.dart';
import '../viewmodels/explore_entry.dart';
import 'explore_layout.dart';
import 'explore_module_data.dart';
import 'explore_module_id.dart';
import 'explore_period.dart';

/// 一次探索计算的不可变输入；只有概览流换实例才认为正文变化。
/// 不持有 BuildContext、provider 或数据库连接，可以交给 worker。
class ExploreComputationInput {
  const ExploreComputationInput({
    required this.diaries,
    required this.layout,
    required this.modules,
    required this.period,
    required this.now,
    required this.firstWeekday,
    required this.moodOptions,
    required this.l10n,
    this.customRange,
    this.orderedTagIds = const [],
    this.dayMoods,
    this.photoCounts,
    this.boundary = DayBoundary.midnight,
  });

  final List<ExploreDiaryOverview> diaries;
  final ExploreLayout layout;
  final Set<ExploreModuleId> modules;
  final ExplorePeriod period;
  final ExploreDateRange? customRange;
  final DateTime now;
  final int firstWeekday;
  final List<String> moodOptions;
  final AppLocalizations l10n;
  final List<int> orderedTagIds;
  final Map<DateTime, DayMood>? dayMoods;
  final Map<String, int>? photoCounts;
  final DayBoundary boundary;

  ExploreDateRange? get _effectiveCustomRange =>
      period == ExplorePeriod.custom ? customRange : null;

  /// 外观、卡片顺序与宽度不改变统计值，调整它们时沿用已算好的结果。
  /// 可见模块集合、统计选项或自定义日期范围变化仍重算，不能把隐藏前/旧范围的值误用回来。
  bool sameAs(ExploreComputationInput other) =>
      identical(diaries, other.diaries) &&
      setEquals(modules, other.modules) &&
      modules.every(
        (id) => layout.module(id).hasSameOptionsAs(other.layout.module(id)),
      ) &&
      period == other.period &&
      _effectiveCustomRange == other._effectiveCustomRange &&
      boundary == other.boundary &&
      boundary.dayKeyOf(now) == other.boundary.dayKeyOf(other.now) &&
      firstWeekday == other.firstWeekday &&
      listEquals(moodOptions, other.moodOptions) &&
      l10n.localeName == other.l10n.localeName &&
      listEquals(orderedTagIds, other.orderedTagIds) &&
      identical(dayMoods, other.dayMoods) &&
      identical(photoCounts, other.photoCounts);

  /// 小库和设置预览同步完成，避免 isolate 启动开销；大库或单篇长文的解析、
  /// 字数和全卡聚合一起放到后台，不能只把 JSON 解析移走。
  bool get needsWorker {
    if (diaries.length >= 256) return true;
    var units = 0;
    for (final diary in diaries) {
      units += diary.contentText.length + diary.metadata.length;
      if (units >= 64 * 1024) return true;
    }
    return false;
  }

  ExploreData build(ExploreEntryCache cache) => ExploreDataBuilder.build(
    ExploreDataRequest(
      index: cache.index(diaries, boundary: boundary),
      layout: layout,
      modules: modules,
      period: period,
      customRange: _effectiveCustomRange,
      now: now,
      firstWeekday: firstWeekday,
      moodOptions: moodOptions,
      l10n: l10n,
      orderedTagIds: orderedTagIds,
      dayMoods: dayMoods,
      photoCounts: photoCounts,
      boundary: boundary,
    ),
  );
}
