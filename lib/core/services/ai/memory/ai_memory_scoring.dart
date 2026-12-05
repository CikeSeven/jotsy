// 记忆检索打分、时间衰减与按字数预算截断（纯 Dart）。
//
// 公式（设计文档 §7.3）：
//   score = 0.45·rel + 0.20·rec + 0.15·imp + 0.10·auth + 0.10·use
// 其中：
//   rel  = 多路召回 RRF 融合后归一到 [0, 1] 的相关度
//   rec  = exp(−ln2 · Δt / halfLife(kind))，不衰减的 kind 取 1；
//          followup 按到期日距离计算（到期前后 14 天内最高）
//   imp  = importance / 5
//   auth = authority / 5
//   use  = min(1, ln(1 + useCount) / ln(21))

import 'dart:math' as math;

import 'package:meta/meta.dart';

import 'ai_memory_types.dart';

/// 用于打分与预算截断的轻量候选记忆描述（解耦数据库行）。
@immutable
class AiMemoryScoreCandidate {
  const AiMemoryScoreCandidate({
    required this.id,
    required this.kind,
    required this.content,
    required this.importance,
    required this.authority,
    required this.observedAt,
    this.lastUsedAt,
    this.validTo,
    this.dueDate,
    this.useCount = 0,
    this.relevance = 0,
  });

  final String id;
  final AiMemoryKind kind;
  final String content;
  final int importance;
  final int authority;
  final DateTime observedAt;
  final DateTime? lastUsedAt;
  final DateTime? validTo;
  final DateTime? dueDate;
  final int useCount;

  /// 已由 RRF 或直接查询归一到 `[0, 1]` 的相关度。
  final double relevance;
}

/// 打分后的候选结果。
@immutable
class AiScoredMemory {
  const AiScoredMemory({
    required this.candidate,
    required this.score,
    required this.recency,
  });

  final AiMemoryScoreCandidate candidate;
  final double score;
  final double recency;
}

/// 打分权重配置（默认值对应设计文档 §7.3，可通过评测集调参）。
@immutable
class AiMemoryScoreWeights {
  const AiMemoryScoreWeights({
    this.relevance = 0.45,
    this.recency = 0.20,
    this.importance = 0.15,
    this.authority = 0.10,
    this.usage = 0.10,
  });

  static const AiMemoryScoreWeights defaults = AiMemoryScoreWeights();

  final double relevance;
  final double recency;
  final double importance;
  final double authority;
  final double usage;
}

/// 计算单条记忆的时间新近度（`[0, 1]`）。
double memoryRecencyScore({
  required AiMemoryKind kind,
  required DateTime now,
  required DateTime observedAt,
  DateTime? lastUsedAt,
  DateTime? validTo,
  DateTime? dueDate,
}) {
  if (kind == AiMemoryKind.followup && dueDate != null) {
    final diffDays = (dueDate.difference(now).inHours / 24.0).abs();
    // 到期前后 14 天内保持极高相关性，之后按 14 天半衰期指数衰减。
    if (diffDays <= 14) {
      return 1.0 - (diffDays / 14.0) * 0.15;
    }
    final beyond = diffDays - 14.0;
    return 0.85 * math.exp(-math.ln2 * beyond / 14.0);
  }

  final isEnded = validTo != null && validTo.isBefore(now);
  final halfLife = kind.halfLifeDays(ended: isEnded);
  if (halfLife == null || halfLife <= 0) return 1.0;

  final latest = (lastUsedAt != null && lastUsedAt.isAfter(observedAt))
      ? lastUsedAt
      : observedAt;
  final deltaDays = math.max(0.0, now.difference(latest).inHours / 24.0);
  return math.exp(-math.ln2 * deltaDays / halfLife);
}

/// 计算回忆强化分（`[0, 1]`）：被实际引用次数越多分越高，在 20 次达到上限 1.0。
double memoryUseScore(int useCount) {
  if (useCount <= 0) return 0.0;
  final value = math.log(1 + useCount) / math.log(21);
  return value.clamp(0.0, 1.0);
}

/// 计算实体进入常驻快照的排序权重：`mentionCount × 衰减(lastSeenAt, 365天)`。
double entitySnapshotWeight({
  required int mentionCount,
  required DateTime now,
  DateTime? lastSeenAt,
  bool pinned = false,
}) {
  final base = math.max(1, mentionCount).toDouble();
  final decay = lastSeenAt == null
      ? 0.5
      : math.exp(
          -math.ln2 *
              math.max(0.0, now.difference(lastSeenAt).inHours / 24.0) /
              365.0,
        );
  return (pinned ? 1000.0 : 0.0) + base * decay;
}

/// 计算单条记忆综合得分。
double scoreMemoryCandidate(
  AiMemoryScoreCandidate item, {
  required DateTime now,
  AiMemoryScoreWeights weights = AiMemoryScoreWeights.defaults,
}) {
  final rel = item.relevance.clamp(0.0, 1.0);
  final rec = memoryRecencyScore(
    kind: item.kind,
    now: now,
    observedAt: item.observedAt,
    lastUsedAt: item.lastUsedAt,
    validTo: item.validTo,
    dueDate: item.dueDate,
  );
  final imp = (item.importance.clamp(1, 5)) / 5.0;
  final auth = (item.authority.clamp(1, 5)) / 5.0;
  final use = memoryUseScore(item.useCount);
  return weights.relevance * rel +
      weights.recency * rec +
      weights.importance * imp +
      weights.authority * auth +
      weights.usage * use;
}

/// 排序并按**字数预算**截断候选记忆列表（§7.3，不按固定条数截断）。
///
/// [measureWords] 负责衡量每条记忆渲染后的字数（调用方可传 `TextStats.countWords`）；
/// 省略时回落至纯 Dart 的粗略字符/词计数。
List<AiScoredMemory> rankAndTruncateMemories(
  List<AiMemoryScoreCandidate> candidates, {
  required DateTime now,
  required int wordBudget,
  int Function(AiMemoryScoreCandidate item)? measureWords,
  AiMemoryScoreWeights weights = AiMemoryScoreWeights.defaults,
}) {
  if (candidates.isEmpty || wordBudget <= 0) return const <AiScoredMemory>[];
  final scored = <AiScoredMemory>[
    for (final item in candidates)
      AiScoredMemory(
        candidate: item,
        score: scoreMemoryCandidate(item, now: now, weights: weights),
        recency: memoryRecencyScore(
          kind: item.kind,
          now: now,
          observedAt: item.observedAt,
          lastUsedAt: item.lastUsedAt,
          validTo: item.validTo,
          dueDate: item.dueDate,
        ),
      ),
  ];

  scored.sort((a, b) {
    final cmp = b.score.compareTo(a.score);
    if (cmp != 0) return cmp;
    final obs = b.candidate.observedAt.compareTo(a.candidate.observedAt);
    if (obs != 0) return obs;
    return a.candidate.id.compareTo(b.candidate.id);
  });

  final selected = <AiScoredMemory>[];
  var usedWords = 0;
  for (final item in scored) {
    final cost = measureWords != null
        ? measureWords(item.candidate)
        : countSimpleMemoryWords(item.candidate.content);
    if (selected.isNotEmpty && usedWords + cost > wordBudget) {
      break;
    }
    if (cost > wordBudget && selected.isEmpty) {
      // 至少允许返回最相关的一条，由渲染侧按预算截断。
      selected.add(item);
      break;
    }
    selected.add(item);
    usedWords += cost;
  }
  return selected;
}

/// 纯 Dart 字数估算（中文逐字、英文逐词，供纯 Dart 层和单测在不引 Flutter 时使用）。
int countSimpleMemoryWords(String text) {
  if (text.isEmpty) return 0;
  var count = 0;
  var inLatin = false;
  for (final rune in text.runes) {
    final isCjk =
        (rune >= 0x4E00 && rune <= 0x9FFF) ||
        (rune >= 0x3040 && rune <= 0x30FF) ||
        (rune >= 0xAC00 && rune <= 0xD7AF) ||
        (rune >= 0x3001 && rune <= 0x303F) ||
        (rune >= 0xFF01 && rune <= 0xFFEF);
    if (isCjk) {
      if (inLatin) {
        count += 1;
        inLatin = false;
      }
      count += 1;
      continue;
    }
    final isAlnum =
        (rune >= 0x30 && rune <= 0x39) ||
        (rune >= 0x41 && rune <= 0x5A) ||
        (rune >= 0x61 && rune <= 0x7A) ||
        (rune >= 0x00C0 && rune <= 0x024F) ||
        (rune >= 0x0400 && rune <= 0x052F);
    if (isAlnum) {
      inLatin = true;
    } else {
      if (inLatin) {
        count += 1;
        inLatin = false;
      }
    }
  }
  if (inLatin) count += 1;
  return count;
}
