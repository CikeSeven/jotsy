// 记忆抽取、冲突裁决与外部 AI 导入输出的 JSON Lines 解析与校验（纯函数）。
//
// 职责：
// 1. 逐行解析抽取结果（附录 A.2），坏行静默丢弃；
// 2. 校验字段、长度、合法 `kind`、证据编号 `[Dn]` 必须存在于本块中、
//    时间按日记日期锚点归一，以及可选的原文摘句核对（防模型编造来源，§9.2 第 6 步）；
// 3. 解析冲突裁决输出（附录 A.3）；
// 4. 解析外部 AI 导入记忆的抽取结果（全部标记为 `imported`、`pending`）。

import 'dart:convert';

import 'package:meta/meta.dart';

import '../../../core/services/ai/memory/ai_memory_reconcile.dart';
import '../../../core/services/ai/memory/ai_memory_sensitive.dart';
import '../../../core/services/ai/memory/ai_memory_time.dart';
import '../../../core/services/ai/memory/ai_memory_types.dart';
import '../../../utils/text_stats.dart';

/// 整理抽取出的单条结构化候选。
@immutable
class AiMemoryExtractedItem {
  const AiMemoryExtractedItem({
    required this.kind,
    required this.content,
    required this.evidenceRefs,
    this.entity,
    this.aliases = const <String>[],
    this.relation,
    this.validFrom,
    this.validTo,
    this.granularity,
    this.due,
    this.quote,
    this.quoteMatchedRefs = const <String>{},
    this.category,
    this.relationHint = AiMemoryRelationHint.unknown,
    this.targetMemoryRef,
    this.confidence = 0.75,
    this.sensitive = false,
    this.injectionSuspected = false,
  });

  final AiMemoryKind kind;
  final String content;
  final List<String> evidenceRefs;
  final String? entity;
  final List<String> aliases;
  final String? relation;
  final DateTime? validFrom;
  final DateTime? validTo;
  final String? granularity;
  final String? due;
  final String? quote;

  /// 实际包含 [quote] 原文的证据编号子集（入库时只给命中的来源保存摘句，
  /// 防止删掉真正包含摘句的日记后摘句仍残留在其他来源行里）。
  final Set<String> quoteMatchedRefs;
  final String? category;
  final AiMemoryRelationHint relationHint;
  final String? targetMemoryRef;
  final double confidence;
  final bool sensitive;
  final bool injectionSuspected;
}

/// 抽取校验结果（含通过项、被过滤原因统计与响应是否无法解析）。
@immutable
class AiMemoryExtractResult {
  const AiMemoryExtractResult({
    required this.items,
    required this.droppedReasons,
    this.parseFailed = false,
  });

  final List<AiMemoryExtractedItem> items;
  final List<String> droppedReasons;

  /// 模型响应不是合法 JSONL/JSON 或存在被截断的坏行（区别于合法的空结果）。
  final bool parseFailed;
}

/// 冲突裁决输出的单个决定（附录 A.3）。
@immutable
class AiMemoryReconcileGroupDecision {
  const AiMemoryReconcileGroupDecision({
    required this.group,
    required this.relationHint,
    this.reason = '',
  });

  final int group;
  final AiMemoryRelationHint relationHint;
  final String reason;
}

/// 解析抽取阶段模型返回的 JSON Lines（附录 A.2）。
///
/// - [validEvidenceTexts]：本块允许引用的证据编号 → 原文（如 `D1 -> 正文`、`C1 -> 用户消息`）；
/// - [evidenceDates]：每个证据编号对应的日期锚点；
/// - [verifyQuote]：为 true 时，对带 `[Dn]` 证据的条目校验 `quote` 确实出现在对应正文里；
/// - [allowPreference]：整理日记时为 false（日记不能写 preference），整理外部导入时为 true。
AiMemoryExtractResult parseAiMemoryExtractOutput(
  String rawOutput, {
  required Map<String, String> validEvidenceTexts,
  required Map<String, DateTime> evidenceDates,
  required DateTime fallbackAnchor,
  required bool allowSensitiveTopics,
  bool verifyQuote = true,
  bool allowPreference = false,
  bool requireEvidence = true,
}) {
  final items = <AiMemoryExtractedItem>[];
  final dropped = <String>[];

  final extracted = _extractJsonObjectsWithStatus(rawOutput);
  if (extracted.parseFailed && extracted.objects.isEmpty) {
    return AiMemoryExtractResult(
      items: items,
      droppedReasons: dropped,
      parseFailed: true,
    );
  }
  final objects = extracted.objects;
  for (final obj in objects) {
    final kindRaw = obj['kind'];
    final kind = AiMemoryKind.fromWire(kindRaw);
    if (kind == null) {
      dropped.add('invalid_kind');
      continue;
    }
    if (kind == AiMemoryKind.preference && !allowPreference) {
      dropped.add('preference_not_allowed');
      continue;
    }
    if (kind == AiMemoryKind.pattern) {
      // 规律只能由本地统计通道产生，不允许直接从正文抽取。
      dropped.add('pattern_not_allowed_in_extract');
      continue;
    }

    final rawContent = obj['content'];
    if (rawContent is! String || rawContent.trim().isEmpty) {
      dropped.add('empty_content');
      continue;
    }

    final entityName = _optString(obj['entity']);
    final relation = _optString(obj['relation']);
    final rawAliases = <String>[
      if (obj['aliases'] is List)
        for (final a in obj['aliases'] as List)
          if (a is String && a.trim().isNotEmpty) a.trim(),
    ];
    final safety = inspectAiMemorySafety(
      rawContent,
      modelCategory: _optString(obj['category']),
      entityName: entityName,
      enforceAiGuards: true,
    );
    if (safety.isHardBlocked) {
      dropped.add('hard_blocked:${safety.hardBlock!.name}');
      continue;
    }
    if (safety.formViolation != null) {
      dropped.add('form_violation:${safety.formViolation}');
      continue;
    }
    if (safety.thirdPartySensitive) {
      dropped.add('third_party_sensitive');
      continue;
    }
    if (safety.isSensitive && !allowSensitiveTopics) {
      dropped.add('sensitive_disabled:${safety.sensitiveCategory!.wire}');
      continue;
    }

    // 对会被持久化的实体字段逐一做硬拦截与形态/注入校验，防止敏感信息经实体字段绕过正文检查。
    if (entityName != null) {
      final entSafety = inspectAiMemorySafety(
        entityName,
        enforceAiGuards: true,
      );
      if (entSafety.isHardBlocked) {
        dropped.add('entity_hard_blocked:${entSafety.hardBlock!.name}');
        continue;
      }
      if (entSafety.formViolation != null || entSafety.injectionSuspected) {
        dropped.add('entity_form_or_injection');
        continue;
      }
    }
    String? safeRelation = relation;
    if (relation != null) {
      final relSafety = inspectAiMemorySafety(
        relation,
        entityName: entityName,
        enforceAiGuards: true,
      );
      if (relSafety.isHardBlocked) {
        dropped.add('relation_hard_blocked:${relSafety.hardBlock!.name}');
        continue;
      }
      if (relSafety.formViolation != null ||
          relSafety.injectionSuspected ||
          relSafety.thirdPartySensitive) {
        safeRelation = null;
      } else {
        safeRelation = relSafety.sanitizedContent;
      }
    }
    final aliases = <String>[];
    var aliasHardBlocked = false;
    for (final alias in rawAliases) {
      final aliasSafety = inspectAiMemorySafety(alias, enforceAiGuards: true);
      if (aliasSafety.isHardBlocked) {
        dropped.add('alias_hard_blocked:${aliasSafety.hardBlock!.name}');
        aliasHardBlocked = true;
        break;
      }
      if (aliasSafety.formViolation != null || aliasSafety.injectionSuspected) {
        continue;
      }
      if (aliasSafety.sanitizedContent.isNotEmpty) {
        aliases.add(aliasSafety.sanitizedContent);
      }
    }
    if (aliasHardBlocked) continue;

    final content = safety.sanitizedContent;
    if (content.isEmpty) {
      dropped.add('empty_after_sanitize');
      continue;
    }
    if (TextStats.countWords(content) > kAiMemoryMaxContentLength) {
      dropped.add('content_too_long');
      continue;
    }

    // 校验 evidence 编号必须存在于本块中
    final rawEv = obj['evidence'];
    final evidenceRefs = <String>[];
    if (rawEv is List) {
      for (final item in rawEv) {
        if (item is! String) continue;
        final ref = item
            .trim()
            .replaceAll(RegExp(r'^\[|\]$'), '')
            .toUpperCase();
        if (validEvidenceTexts.containsKey(ref) &&
            !evidenceRefs.contains(ref)) {
          evidenceRefs.add(ref);
        }
      }
    }
    if (requireEvidence && evidenceRefs.isEmpty) {
      dropped.add('missing_valid_evidence');
      continue;
    }

    // 摘句核对（防编造来源，§9.2 第 6 步）并记录实际包含该摘句的来源编号子集。
    final quote = _optString(obj['quote']);
    final matchedQuoteRefs = quote == null
        ? const <String>{}
        : _matchingQuoteRefs(quote, evidenceRefs, validEvidenceTexts);
    if (verifyQuote &&
        evidenceRefs.isNotEmpty &&
        quote != null &&
        quote.length >= 4 &&
        matchedQuoteRefs.isEmpty) {
      dropped.add('quote_mismatch');
      continue;
    }
    // 摘句入库前同样校验敏感标识与形态/注入：命中的摘句不落盘，避免 PII 进入 ai_memory_sources.quote。
    String? safeQuote;
    if (quote != null) {
      final quoteSafety = inspectAiMemorySafety(quote, enforceAiGuards: true);
      if (!quoteSafety.isHardBlocked &&
          quoteSafety.formViolation == null &&
          !quoteSafety.injectionSuspected) {
        safeQuote = quote.length <= kAiMemoryMaxQuoteLength
            ? quote
            : quote.substring(0, kAiMemoryMaxQuoteLength);
      }
    }

    // 时间锚点取最早/主要来源日记的日期
    DateTime anchor = fallbackAnchor;
    for (final ref in evidenceRefs) {
      final d = evidenceDates[ref];
      if (d != null) {
        anchor = d;
        break;
      }
    }

    final sourceForTime = quote ?? content;
    final fromRes = reconcileMemoryDate(
      modelDate: _optString(obj['valid_from']),
      sourceText: sourceForTime,
      anchor: anchor,
      allowFuture: kind == AiMemoryKind.followup,
    );
    final toParsed = parseAiMemoryDate(
      _optString(obj['valid_to']),
      anchor: anchor,
      allowFuture: true,
    );
    final dueParsed = parseAiMemoryDate(
      _optString(obj['due']),
      anchor: anchor,
      allowFuture: true,
    );

    final (hint, targetRef) = _parseRelationToExisting(
      _optString(obj['relation_to_existing']),
    );

    var confidence = 0.78;
    if (fromRes.downgradedConfidence) confidence -= 0.2;
    if (safety.injectionSuspected) confidence -= 0.35;

    items.add(
      AiMemoryExtractedItem(
        kind: kind,
        content: content,
        evidenceRefs: evidenceRefs,
        entity: entityName,
        aliases: aliases,
        relation: safeRelation,
        validFrom: fromRes.resolved?.date,
        validTo: toParsed?.date,
        granularity: fromRes.resolved?.granularity.wire,
        due: dueParsed?.format(),
        quote: safeQuote,
        quoteMatchedRefs: safeQuote == null
            ? const <String>{}
            : matchedQuoteRefs,
        category: safety.sensitiveCategory?.wire,
        relationHint: hint,
        targetMemoryRef: targetRef,
        confidence: confidence.clamp(0.1, 1.0),
        sensitive: safety.isSensitive,
        injectionSuspected: safety.injectionSuspected,
      ),
    );
  }

  return AiMemoryExtractResult(
    items: items,
    droppedReasons: dropped,
    parseFailed: extracted.parseFailed,
  );
}

/// 解析冲突裁决阶段的 JSON Lines 输出（附录 A.3）。
Map<int, AiMemoryReconcileGroupDecision> parseAiMemoryReconcileOutput(
  String rawOutput,
) {
  final result = <int, AiMemoryReconcileGroupDecision>{};
  for (final obj in _extractJsonObjectsFromLines(rawOutput)) {
    final g = obj['group'];
    final d = obj['decision'];
    if (g is! int || d is! String) continue;
    final hint = switch (d.trim().toLowerCase()) {
      'same' => AiMemoryRelationHint.same,
      'refine' => AiMemoryRelationHint.refine,
      'supersede' => AiMemoryRelationHint.supersede,
      'keep_both' => AiMemoryRelationHint.keepBoth,
      'unsure' => AiMemoryRelationHint.unsure,
      _ => null,
    };
    if (hint == null) continue;
    result[g] = AiMemoryReconcileGroupDecision(
      group: g,
      relationHint: hint,
      reason: _optString(obj['reason']) ?? '',
    );
  }
  return result;
}

/// 核对模型给出的原文摘句是否真实出现在其声称的来源正文里（忽略空白与常见标点差异）。
bool verifyMemoryQuoteInSource(String quote, String sourceText) {
  final nq = _normalizeForQuoteMatch(quote);
  if (nq.length < 3) return true;
  return _normalizedQuoteInSource(nq, sourceText);
}

String _normalizeForQuoteMatch(String s) =>
    s.toLowerCase().replaceAll(RegExp(r'[\s\p{P}\p{S}]+', unicode: true), '');

bool _normalizedQuoteInSource(String nq, String sourceText) {
  if (nq.isEmpty) return false;
  final ns = _normalizeForQuoteMatch(sourceText);
  if (ns.contains(nq)) return true;
  // 容忍模型在长摘句首尾多删/多留 1–2 个字：取核心中段再匹配一次。
  if (nq.length >= 8) {
    final core = nq.substring(1, nq.length - 1);
    if (ns.contains(core)) return true;
  }
  return false;
}

Set<String> _matchingQuoteRefs(
  String quote,
  List<String> refs,
  Map<String, String> texts,
) {
  final nq = _normalizeForQuoteMatch(quote);
  if (nq.isEmpty) return const <String>{};
  final matched = <String>{};
  for (final ref in refs) {
    final source = texts[ref];
    if (source != null && _normalizedQuoteInSource(nq, source)) {
      matched.add(ref);
    }
  }
  return matched;
}

(AiMemoryRelationHint, String?) _parseRelationToExisting(String? raw) {
  if (raw == null || raw.isEmpty || raw.toLowerCase() == 'new') {
    return (AiMemoryRelationHint.unknown, null);
  }
  final parts = raw.split(':');
  final kind = parts.first.trim().toLowerCase();
  final target = parts.length > 1 ? parts[1].trim().toUpperCase() : null;
  final hint = switch (kind) {
    'same' => AiMemoryRelationHint.same,
    'refines' || 'refine' => AiMemoryRelationHint.refine,
    'contradicts' || 'contradict' => AiMemoryRelationHint.contradicts,
    'supersedes' || 'supersede' => AiMemoryRelationHint.supersede,
    'unsure' => AiMemoryRelationHint.unsure,
    _ => AiMemoryRelationHint.unknown,
  };
  return (hint, target);
}

const Set<String> _kLegitimateEmptyExtractTokens = <String>{
  'none',
  'null',
  '无',
  '没有',
  '无新记忆',
};

({List<Map<String, Object?>> objects, bool parseFailed})
_extractJsonObjectsWithStatus(String raw) {
  final cleaned = raw
      .replaceAll(RegExp(r'```(?:json|jsonl)?', caseSensitive: false), '')
      .replaceAll('```', '')
      .trim();
  if (cleaned.isEmpty) {
    return (objects: const <Map<String, Object?>>[], parseFailed: false);
  }
  if (_kLegitimateEmptyExtractTokens.contains(cleaned.toLowerCase())) {
    return (objects: const <Map<String, Object?>>[], parseFailed: false);
  }

  // 先尝试整体 JSON 解析（支持合法的空数组 `[]`、空对象 `{}`、包裹数组或单对象）。
  try {
    final decoded = jsonDecode(cleaned);
    if (decoded is List) {
      return (
        objects: <Map<String, Object?>>[
          for (final item in decoded)
            if (item is Map) item.cast<String, Object?>(),
        ],
        parseFailed: false,
      );
    }
    if (decoded is Map) {
      final map = decoded.cast<String, Object?>();
      if (map.isEmpty) {
        return (objects: const <Map<String, Object?>>[], parseFailed: false);
      }
      if (map.containsKey('kind') || map.containsKey('group')) {
        return (objects: <Map<String, Object?>>[map], parseFailed: false);
      }
      final wrapped = map['items'] ?? map['memories'];
      if (wrapped is List) {
        return (
          objects: <Map<String, Object?>>[
            for (final item in wrapped)
              if (item is Map) item.cast<String, Object?>(),
          ],
          parseFailed: false,
        );
      }
      return (objects: const <Map<String, Object?>>[], parseFailed: true);
    }
    return (objects: const <Map<String, Object?>>[], parseFailed: true);
  } on FormatException {
    // 多行 JSONL 走逐行解析。
  }

  final results = <Map<String, Object?>>[];
  var hadBrokenJsonLine = false;
  for (final line in cleaned.split('\n')) {
    final trimmed = line.trim();
    if (trimmed.isEmpty) continue;
    final start = trimmed.indexOf('{');
    final end = trimmed.lastIndexOf('}');
    if (start < 0 || end <= start) {
      if (trimmed.contains('{') || trimmed.contains('[')) {
        hadBrokenJsonLine = true;
      }
      continue;
    }
    try {
      final decoded = jsonDecode(trimmed.substring(start, end + 1));
      if (decoded is Map) {
        results.add(decoded.cast<String, Object?>());
      } else {
        hadBrokenJsonLine = true;
      }
    } on FormatException {
      hadBrokenJsonLine = true;
    }
  }
  return (objects: results, parseFailed: hadBrokenJsonLine || results.isEmpty);
}

List<Map<String, Object?>> _extractJsonObjectsFromLines(String raw) =>
    _extractJsonObjectsWithStatus(raw).objects;

String? _optString(Object? raw) {
  if (raw is! String) return null;
  final trimmed = raw.trim();
  return trimmed.isEmpty ? null : trimmed;
}
