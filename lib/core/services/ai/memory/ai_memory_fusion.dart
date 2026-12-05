// 多路召回 RRF 融合、中文/英文关键词切分与文本相似度工具（纯 Dart）。
//
// 职责：
// 1. 将关键词、实体、时间等多路召回排序列表经 Reciprocal Rank Fusion（RRF）
//    融合并归一化到 [0, 1] 区间；
// 2. 提供中英文关键词抽取、规范化与字符 bigram 重合度，供本地检索、去重与
//    `remember` 用户消息证据重合校验复用。

import 'dart:math' as math;

/// Reciprocal Rank Fusion（RRF）融合多路召回结果，并归一化到 `[0, 1]`。
///
/// 每条通道的列表按相关度从高到低排列；同一通道内重复出现的 id 只计最前
/// 排名（1-based）。公式：`raw(id) = Σ 1 / (k + rank_i)`，再除以所有候选中
/// 的最高分归一化到 `[0, 1]`。
Map<String, double> fuseRrfRankings(
  List<List<String>> rankedLists, {
  int k = 60,
}) {
  final scores = <String, double>{};
  for (final channel in rankedLists) {
    if (channel.isEmpty) continue;
    final seenInChannel = <String>{};
    var rank = 0;
    for (final id in channel) {
      if (!seenInChannel.add(id)) continue;
      rank += 1;
      scores[id] = (scores[id] ?? 0.0) + 1.0 / (k + rank);
    }
  }
  if (scores.isEmpty) return const <String, double>{};
  var maxScore = 0.0;
  for (final v in scores.values) {
    if (v > maxScore) maxScore = v;
  }
  if (maxScore <= 0) return const <String, double>{};
  return <String, double>{
    for (final entry in scores.entries) entry.key: entry.value / maxScore,
  };
}

/// 抽取用于本地检索与证据核对的关键词列表（支持中英文混合）。
///
/// 策略：
/// - 英文 / 数字词（长度 ≥ 2，去停用词）；
/// - 连续汉字串去掉常见虚词后，保留整段（2–6 字）与 2-gram / 3-gram。
List<String> extractMemorySearchTerms(String query, {int maxTerms = 24}) {
  final trimmed = query.trim().toLowerCase();
  if (trimmed.isEmpty) return const <String>[];
  final terms = <String>[];
  final seen = <String>{};

  void add(String term) {
    if (terms.length >= maxTerms) return;
    if (term.isEmpty || _stopWords.contains(term)) return;
    if (seen.add(term)) terms.add(term);
  }

  for (final match in _latinWordPattern.allMatches(trimmed)) {
    final word = match.group(0)!;
    if (word.length >= 2) add(word);
  }

  for (final match in _cjkRunPattern.allMatches(trimmed)) {
    final run = match.group(0)!;
    final pieces = run
        .split(_cnParticleSplitter)
        .where((p) => p.isNotEmpty)
        .toList(growable: false);
    for (final piece in pieces) {
      if (piece.length == 1) {
        add(piece);
        continue;
      }
      if (piece.length <= 6) {
        add(piece);
      }
      if (piece.length >= 3) {
        for (var i = 0; i + 3 <= piece.length; i++) {
          add(piece.substring(i, i + 3));
        }
      }
      if (piece.length >= 2) {
        for (var i = 0; i + 2 <= piece.length; i++) {
          add(piece.substring(i, i + 2));
        }
      }
    }
  }

  return terms;
}

/// 规范化记忆文本，用于精确等价与去重比较（忽略标点、空白与大小写）。
String normalizeMemoryText(String text) {
  return text.toLowerCase().replaceAll(_stripPunctuationPattern, '').trim();
}

/// 计算两段短文本的综合相似度（`[0, 1]`），结合字符 bigram Jaccard 与包含比。
double memoryTextSimilarity(String a, String b) {
  final na = normalizeMemoryText(a);
  final nb = normalizeMemoryText(b);
  if (na.isEmpty || nb.isEmpty) return 0;
  if (na == nb) return 1;

  if (na.contains(nb) || nb.contains(na)) {
    final shorter = math.min(na.length, nb.length);
    final longer = math.max(na.length, nb.length);
    if (shorter >= 4) {
      return math.max(0.75, shorter / longer);
    }
  }

  final gramsA = _charBigrams(na);
  final gramsB = _charBigrams(nb);
  if (gramsA.isEmpty || gramsB.isEmpty) return 0;
  var intersection = 0;
  for (final g in gramsA) {
    if (gramsB.contains(g)) intersection += 1;
  }
  final union = gramsA.length + gramsB.length - intersection;
  return union == 0 ? 0 : intersection / union;
}

/// 校验 `remember` 声称 `evidence: ["user"]` 时，记忆内容与最近用户消息的重合度。
///
/// 返回 `0..1`，值越高表示该条记忆越确实来源于用户亲口说过的话，防止模型
/// 把日记或工具返回中的内容伪造为 `user_said`。
double userMessageSupportScore(
  String content,
  List<String> recentUserMessages,
) {
  if (recentUserMessages.isEmpty) return 0;
  final combined = normalizeMemoryText(recentUserMessages.join(' '));
  if (combined.isEmpty) return 0;

  final contentNorm = normalizeMemoryText(content);
  if (contentNorm.isEmpty) return 0;
  if (combined.contains(contentNorm)) return 1.0;

  final terms = extractMemorySearchTerms(content, maxTerms: 16);
  if (terms.isEmpty) {
    // 极短内容用单字符重合率兜底。
    var matched = 0;
    for (final rune in contentNorm.runes) {
      if (combined.contains(String.fromCharCode(rune))) matched += 1;
    }
    return contentNorm.runes.isEmpty ? 0 : matched / contentNorm.runes.length;
  }

  var hits = 0;
  for (final term in terms) {
    final cleanTerm = normalizeMemoryText(term);
    if (cleanTerm.isEmpty) continue;
    if (combined.contains(cleanTerm)) {
      hits += 1;
    }
  }
  return hits / terms.length;
}

Set<String> _charBigrams(String text) {
  final units = text.runes.map(String.fromCharCode).toList(growable: false);
  if (units.length <= 1) return units.toSet();
  final result = <String>{};
  for (var i = 0; i + 1 < units.length; i++) {
    result.add('${units[i]}${units[i + 1]}');
  }
  return result;
}

final RegExp _latinWordPattern = RegExp(
  r'[a-z0-9\u0400-\u04ff][a-z0-9\u0400-\u04ff_\-]*',
);
final RegExp _cjkRunPattern = RegExp(
  r'[\u4e00-\u9fff\u3040-\u30ff\uac00-\ud7af]+',
);
final RegExp _cnParticleSplitter = RegExp(
  r'[的了是在和与及着过吗呢吧啊呀哦嗯这那就都很也有被把让给对向从到用]',
);
final RegExp _stripPunctuationPattern = RegExp(
  r'[\s\p{P}\p{S}]+',
  unicode: true,
);

const Set<String> _stopWords = <String>{
  'the',
  'and',
  'for',
  'that',
  'with',
  'this',
  'from',
  'have',
  'about',
  'what',
  'when',
  'where',
  'which',
  'your',
  'user',
  '用户',
  '自己',
  '一个',
  '一些',
  '什么',
  '怎么',
  '为什么',
  '可以',
  '需要',
  '已经',
  '正在',
  '以后',
  '时候',
};
