// 本地统计驱动的规律发现（纯 Dart，零正文发送，§9.3）。
//
// 职责：只基于 AI 可用日记的元数据（日期、星期、心情、标签、天气、提及实体），
// 筛出统计显著的现象候选（样本量 ≥ 20 篇、分桶样本 ≥ 5、占比偏离基线 ≥ 20%）。
// 措辞只描述客观现象，不做心理诊断、不归因、不下结论。

import 'package:meta/meta.dart';

/// 单篇日记用于规律统计的元数据（不含正文）。
@immutable
class AiMemoryDiaryStatSample {
  const AiMemoryDiaryStatSample({
    required this.diaryId,
    required this.createdAt,
    required this.wordCount,
    this.mood,
    this.weather,
    this.tags = const <String>[],
    this.entityNames = const <String>[],
  });

  final String diaryId;
  final DateTime createdAt;
  final int wordCount;
  final String? mood;
  final String? weather;
  final List<String> tags;
  final List<String> entityNames;
}

/// 一条通过本地显著性门槛的统计规律信号。
@immutable
class AiMemoryPatternSignal {
  const AiMemoryPatternSignal({
    required this.dimension,
    required this.bucket,
    required this.mood,
    required this.hitCount,
    required this.bucketTotal,
    required this.baselineRate,
    required this.bucketRate,
    required this.sampleDiaryIds,
  });

  /// 维度：`weekday` / `tag` / `weather` / `entity` / `timeOfDay`。
  final String dimension;

  /// 分桶名（如“周日”“运动”“雨天”“小林”“深夜”）。
  final String bucket;

  /// 出现显著偏高的心情符号。
  final String mood;

  final int hitCount;
  final int bucketTotal;
  final double baselineRate;
  final double bucketRate;

  /// 支持该统计现象的日记业务 id（供写入来源溯源）。
  final List<String> sampleDiaryIds;

  double get lift => bucketRate - baselineRate;

  /// 客观中性统计摘要（如“18 篇中有 12 篇，占比 67%”）。
  String statsSummary({bool english = false}) {
    final pct = (bucketRate * 100).round();
    final basePct = (baselineRate * 100).round();
    if (english) {
      return '$hitCount of $bucketTotal entries ($pct%, overall $basePct%)';
    }
    return '$bucketTotal 篇中有 $hitCount 篇（$pct%，整体约 $basePct%）';
  }

  /// 生成客观、无诊断措辞的默认现象描述（可直接使用或交给模型润色）。
  String describeNeutral({bool english = false}) {
    if (english) {
      final scope = switch (dimension) {
        'weekday' => 'entries written on $bucket',
        'tag' => 'entries tagged "$bucket"',
        'weather' => 'entries with $bucket weather',
        'entity' => 'entries mentioning $bucket',
        'timeOfDay' => 'entries written in the $bucket',
        _ => 'entries in $bucket',
      };
      return 'In $scope, mood $mood appears more often (${statsSummary(english: true)}).';
    }
    final scope = switch (dimension) {
      'weekday' => '$bucket写的日记',
      'tag' => '带有「$bucket」标签的日记',
      'weather' => '$bucket天气下的日记',
      'entity' => '提到「$bucket」的日记',
      'timeOfDay' => '$bucket时段写的日记',
      _ => '「$bucket」相关的日记',
    };
    return '日记里，$scope中出现心情「$mood」的比例更高（${statsSummary()}）。';
  }
}

/// 从日记元数据样本中检测统计显著的规律信号。
///
/// 门槛（§9.3）：
/// - 有心情标注的样本总数 ≥ [minTotalSamples]（默认 20）；
/// - 单个分桶样本数 ≥ [minBucketSamples]（默认 5）；
/// - 桶内某心情占比 ≥ 基线占比 + [minLift]（默认 0.20）且桶内占比 ≥ 0.45。
List<AiMemoryPatternSignal> detectMemoryPatternSignals(
  List<AiMemoryDiaryStatSample> samples, {
  int minTotalSamples = 20,
  int minBucketSamples = 5,
  double minLift = 0.20,
  int maxSignals = 5,
  bool englishLabels = false,
}) {
  final withMood = samples
      .where((s) => s.mood != null && s.mood!.trim().isNotEmpty)
      .toList(growable: false);
  if (withMood.length < minTotalSamples) return const <AiMemoryPatternSignal>[];

  final moodTotals = <String, int>{};
  for (final s in withMood) {
    final m = s.mood!.trim();
    moodTotals[m] = (moodTotals[m] ?? 0) + 1;
  }

  final signals = <AiMemoryPatternSignal>[];

  void evaluateDimension(
    String dimension,
    Iterable<String> Function(AiMemoryDiaryStatSample s) bucketsOf,
  ) {
    final buckets = <String, List<AiMemoryDiaryStatSample>>{};
    for (final s in withMood) {
      for (final b in bucketsOf(s).toSet()) {
        if (b.trim().isEmpty) continue;
        buckets.putIfAbsent(b.trim(), () => <AiMemoryDiaryStatSample>[]).add(s);
      }
    }
    for (final entry in buckets.entries) {
      final list = entry.value;
      if (list.length < minBucketSamples) continue;
      final counts = <String, List<String>>{};
      for (final s in list) {
        final m = s.mood!.trim();
        counts.putIfAbsent(m, () => <String>[]).add(s.diaryId);
      }
      for (final mEntry in counts.entries) {
        final hit = mEntry.value.length;
        final bucketRate = hit / list.length;
        final baselineRate = (moodTotals[mEntry.key] ?? 0) / withMood.length;
        if (bucketRate >= 0.45 && (bucketRate - baselineRate) >= minLift) {
          signals.add(
            AiMemoryPatternSignal(
              dimension: dimension,
              bucket: entry.key,
              mood: mEntry.key,
              hitCount: hit,
              bucketTotal: list.length,
              baselineRate: baselineRate,
              bucketRate: bucketRate,
              sampleDiaryIds: mEntry.value.take(12).toList(growable: false),
            ),
          );
        }
      }
    }
  }

  evaluateDimension(
    'weekday',
    (s) => <String>[_weekdayLabel(s.createdAt.weekday, english: englishLabels)],
  );
  evaluateDimension(
    'timeOfDay',
    (s) => <String>[_timeBucketLabel(s.createdAt.hour, english: englishLabels)],
  );
  evaluateDimension('tag', (s) => s.tags);
  evaluateDimension(
    'weather',
    (s) => s.weather == null ? const <String>[] : <String>[s.weather!],
  );
  evaluateDimension('entity', (s) => s.entityNames);

  signals.sort((a, b) {
    final liftCmp = b.lift.compareTo(a.lift);
    if (liftCmp != 0) return liftCmp;
    return b.bucketTotal.compareTo(a.bucketTotal);
  });
  return signals.take(maxSignals).toList(growable: false);
}

/// 校验规律描述是否包含诊断性或越界措辞（§1.3 / §9.3）。
bool containsDiagnosticWording(String text) {
  return _diagnosticWordingPattern.hasMatch(text);
}

String _weekdayLabel(int weekday, {required bool english}) {
  if (english) {
    return const <int, String>{
      DateTime.monday: 'Mondays',
      DateTime.tuesday: 'Tuesdays',
      DateTime.wednesday: 'Wednesdays',
      DateTime.thursday: 'Thursdays',
      DateTime.friday: 'Fridays',
      DateTime.saturday: 'Saturdays',
      DateTime.sunday: 'Sundays',
    }[weekday]!;
  }
  return const <int, String>{
    DateTime.monday: '周一',
    DateTime.tuesday: '周二',
    DateTime.wednesday: '周三',
    DateTime.thursday: '周四',
    DateTime.friday: '周五',
    DateTime.saturday: '周六',
    DateTime.sunday: '周日',
  }[weekday]!;
}

String _timeBucketLabel(int hour, {required bool english}) {
  if (hour >= 5 && hour < 12) return english ? 'morning' : '上午';
  if (hour >= 12 && hour < 18) return english ? 'afternoon' : '下午';
  if (hour >= 18 && hour < 23) return english ? 'evening' : '晚上';
  return english ? 'late night' : '深夜';
}

final RegExp _diagnosticWordingPattern = RegExp(
  r'(患有|确诊为|你有.*焦虑症|你有.*抑郁|属于.*人格|心理疾病|精神障碍|建议就医|临床症状|diagnosed with|you have depression|anxiety disorder|mental illness|personality disorder)',
  caseSensitive: false,
);
