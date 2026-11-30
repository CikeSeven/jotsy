// AI 记忆的只读智能体工具：`recall_memories` 与 `search_conversations`。
//
// 两者均只在记忆模块开启、对话使用记忆开启、且本段对话未关闭记忆时提供。
// `recall_memories` 返回前按当前隐私设置再次核对来源日记可用性，按字数预算
// 截断（而非固定条数），并把所有返回条目统一登记进 `context.memoryRefs`（`[Mn]`）。

import 'dart:convert';

import 'package:intl/intl.dart';

import '../../../core/database/app_database.dart';
import '../../../core/services/ai/agent/ai_tool_schema.dart';
import '../../../core/services/ai/memory/ai_memory_scoring.dart';
import '../../../core/services/ai/memory/ai_memory_types.dart';
import '../../../l10n/app_localizations.dart';
import '../../../utils/text_stats.dart';
import '../models/ai_tool_subject.dart';
import 'ai_tool.dart';

const List<String> _kRecallKinds = <String>[
  'preference',
  'profile',
  'person',
  'place',
  'pet',
  'org',
  'period',
  'event',
  'followup',
  'pattern',
  'note',
];

class RecallMemoriesTool extends AiTool {
  const RecallMemoriesTool();

  @override
  String get name => 'recall_memories';

  @override
  AiToolGroup get group => AiToolGroup.memory;

  @override
  AiToolEffect get effect => AiToolEffect.read;

  @override
  String get description =>
      'Search what you remember about the user. Returns memories with refs like M3, their source and time.';

  @override
  AiObjectSchema get schema => const AiObjectSchema(
    properties: <String, AiSchema>{
      'query': AiStringSchema(
        description: 'Keywords or topic to search in memories.',
        maxLength: 200,
      ),
      'kinds': AiArraySchema(
        items: AiStringSchema(enumValues: _kRecallKinds),
        maxItems: 11,
        description: 'Optional filter by memory kinds.',
      ),
      'entity': AiStringSchema(
        description: 'Optional person, place, pet, or organization name.',
        maxLength: 80,
      ),
      'from': AiDateSchema(description: 'YYYY-MM-DD start of time range.'),
      'to': AiDateSchema(description: 'YYYY-MM-DD end of time range.'),
      'include_history': AiBooleanSchema(
        description:
            'Also return memories that are no longer true (superseded or archived).',
      ),
    },
  );

  @override
  bool isAvailable(AiToolEnv env) => env.memoryEnabled;

  @override
  String label(AppLocalizations l10n, Map<String, Object?> args) =>
      l10n.aiToolRecallMemories;

  @override
  String? argLabel(AppLocalizations l10n, String key) => switch (key) {
    'entity' => l10n.aiToolArgEntity,
    'include_history' => l10n.aiToolArgIncludeHistory,
    _ => null,
  };

  @override
  Future<AiToolOutcome> run(
    AiToolContext context,
    Map<String, Object?> args,
  ) async {
    final db = context.database;
    final privacy = context.prefs.privacy;
    final memoryOpts = context.prefs.memory;
    final query = args['query'] as String?;
    final kinds = (args['kinds'] as List<Object?>?)?.cast<String>();
    final entityName = args['entity'] as String?;
    final from = args['from'] as DateTime?;
    final to = args['to'] as DateTime?;
    final includeHistory = args['include_history'] == true;

    final rawHits = await db.searchAiMemoriesLocal(
      query: query,
      kinds: kinds,
      entityName: entityName,
      from: from,
      to: to,
      includeHistory: includeHistory,
      includeSensitive: memoryOpts.sensitiveTopics,
    );
    if (rawHits.isEmpty) {
      return AiToolOutcome(
        data: <String, Object?>{'count': 0, 'memories': const <Object?>[]},
      );
    }

    // 返回前按最新隐私口径复核日记来源可用性（§11.1）。
    final sourcesMap = await db.getAiMemorySourcesMap(
      rawHits.map((h) => h.memory.memoryId),
    );
    final referencedDiaryIds = <String>{
      for (final list in sourcesMap.values)
        for (final s in list)
          if (s.sourceKind == AiMemorySourceKind.diary.wire) s.sourceId,
    };
    final availableDiaryIds = await db.filterAvailableAiDiaryIds(
      referencedDiaryIds,
      excludedNotebookIds: privacy.excludedNotebookIds,
      excludedTagNames: privacy.excludedTagNames,
      now: context.now,
    );

    final validHits = <AiMemorySearchHit>[];
    for (final hit in rawHits) {
      final srcs =
          sourcesMap[hit.memory.memoryId] ?? const <AiMemorySourceRow>[];
      final hasDiary = srcs.any(
        (s) => s.sourceKind == AiMemorySourceKind.diary.wire,
      );
      final hasOther = srcs.any(
        (s) => s.sourceKind != AiMemorySourceKind.diary.wire,
      );
      final hasAvailDiary = srcs.any(
        (s) =>
            s.sourceKind == AiMemorySourceKind.diary.wire &&
            availableDiaryIds.contains(s.sourceId),
      );
      if (hasDiary && !hasOther && !hasAvailDiary) continue;
      validHits.add(hit);
    }

    if (validHits.isEmpty) {
      return AiToolOutcome(
        data: <String, Object?>{'count': 0, 'memories': const <Object?>[]},
      );
    }

    final candidates = <AiMemoryScoreCandidate>[];
    final byId = <String, AiMemoryRow>{};
    for (final hit in validHits) {
      final m = hit.memory;
      byId[m.memoryId] = m;
      final kind = AiMemoryKind.fromWire(m.kind) ?? AiMemoryKind.note;
      DateTime? due;
      if (kind == AiMemoryKind.followup) {
        due = _dueFromAttrs(m.attrs);
      }
      candidates.add(
        AiMemoryScoreCandidate(
          id: m.memoryId,
          kind: kind,
          content: m.content,
          importance: m.importance,
          authority: m.authority,
          observedAt: m.observedAt,
          lastUsedAt: m.lastUsedAt,
          validTo: m.validTo,
          dueDate: due,
          useCount: m.useCount,
          relevance: hit.relevance,
        ),
      );
    }

    // 结果按字数预算截断（默认 3000 字且不超过本轮剩余“最多发送”）。
    final budget = context.allowance.remaining.clamp(0, 3000);
    if (budget == 0) {
      throw const AiToolFailure(
        'Word budget reached for this turn. Answer using the context already retrieved.',
      );
    }
    final ranked = rankAndTruncateMemories(
      candidates,
      now: context.now,
      wordBudget: budget,
      measureWords: (c) => TextStats.countWords(c.content) + 12,
    );

    final diaryRows = availableDiaryIds.isEmpty
        ? const <String, AiContextDiary>{}
        : <String, AiContextDiary>{
            for (final d in await db.getAiContextDiaries(
              excludedNotebookIds: privacy.excludedNotebookIds,
              excludedTagNames: privacy.excludedTagNames,
              now: context.now,
            ))
              if (availableDiaryIds.contains(d.diaryId)) d.diaryId: d,
          };

    final items = <Map<String, Object?>>[];
    final subjects = <AiToolSubject>[];
    var totalWords = 0;

    for (final scored in ranked) {
      final row = byId[scored.candidate.id]!;
      final mRef = context.memoryRefs.refForRow(row);
      final srcs = sourcesMap[row.memoryId] ?? const <AiMemorySourceRow>[];
      final dRefs = <String>[];
      for (final s in srcs) {
        if (s.sourceKind != AiMemorySourceKind.diary.wire) continue;
        final diary = diaryRows[s.sourceId];
        if (diary == null) continue;
        final dRef = context.citations.refFor(
          diary.diaryId,
          title: diary.title,
          date: diary.createdAt,
        );
        if (!dRefs.contains(dRef)) dRefs.add(dRef);
      }

      totalWords += TextStats.countWords(row.content);
      subjects.add(AiToolSubject.memory(row.memoryId, row.content));
      items.add(<String, Object?>{
        'ref': mRef,
        'kind': row.kind,
        'content': row.content,
        'origin': row.origin,
        'status': row.status,
        if (row.validFrom != null) 'valid_from': _ymd(row.validFrom!),
        if (row.validTo != null) 'valid_to': _ymd(row.validTo!),
        if (_dueFromAttrs(row.attrs) case final due?) 'due': _ymd(due),
        if (dRefs.isNotEmpty) 'diaries': dRefs,
      });
    }
    context.allowance.take(totalWords);

    return AiToolOutcome(
      data: <String, Object?>{
        'count': items.length,
        'total_matched': validHits.length,
        'memories': items,
      },
      subjects: subjects.take(AiToolSubject.maxStored).toList(growable: false),
    );
  }
}

class SearchConversationsTool extends AiTool {
  const SearchConversationsTool();

  @override
  String get name => 'search_conversations';

  @override
  AiToolGroup get group => AiToolGroup.memory;

  @override
  AiToolEffect get effect => AiToolEffect.read;

  @override
  String get description =>
      "Search the user's past AI conversations (not diaries). Use when the user refers to something discussed before.";

  @override
  AiObjectSchema get schema => const AiObjectSchema(
    properties: <String, AiSchema>{
      'query': AiStringSchema(
        description: 'Keywords to look for in past conversations.',
        maxLength: 200,
      ),
      'from': AiDateSchema(description: 'YYYY-MM-DD start date.'),
      'to': AiDateSchema(description: 'YYYY-MM-DD end date.'),
      'recent': AiBooleanSchema(
        description:
            'Return the most recent conversations instead of the most relevant.',
      ),
    },
  );

  @override
  bool isAvailable(AiToolEnv env) => env.memoryEnabled;

  @override
  String label(AppLocalizations l10n, Map<String, Object?> args) =>
      l10n.aiToolSearchConversations;

  @override
  Future<AiToolOutcome> run(
    AiToolContext context,
    Map<String, Object?> args,
  ) async {
    final query = args['query'] as String?;
    final from = args['from'] as DateTime?;
    final to = args['to'] as DateTime?;
    final recent = args['recent'] == true;

    final privacy = context.prefs.privacy;
    final hits = await context.database.searchPastAiConversations(
      query: query,
      excludeConversationId: context.conversationId,
      from: from,
      to: to?.add(const Duration(days: 1)),
      recent: recent,
      limit: 8,
      excludedNotebookIds: privacy.excludedNotebookIds,
      excludedTagNames: privacy.excludedTagNames,
      now: context.now,
    );

    final fmt = DateFormat('yyyy-MM-dd');
    var words = 0;
    final items = <Map<String, Object?>>[];
    for (final hit in hits) {
      final w = TextStats.countWords(hit.snippet);
      if (items.isNotEmpty && words + w > context.allowance.remaining) break;
      words += w;
      items.add(<String, Object?>{
        'title': hit.title.trim().isEmpty ? '(untitled)' : hit.title.trim(),
        'date': fmt.format(hit.matchedMessageAt ?? hit.updatedAt),
        'snippet': hit.snippet,
      });
    }
    context.allowance.take(words);

    return AiToolOutcome(
      data: <String, Object?>{'count': items.length, 'conversations': items},
    );
  }
}

DateTime? _dueFromAttrs(String raw) {
  if (raw.isEmpty || raw == '{}') return null;
  try {
    final decoded = jsonDecode(raw);
    if (decoded is Map && decoded['due'] is String) {
      return DateTime.tryParse(decoded['due'] as String);
    }
  } on FormatException {
    return null;
  }
  return null;
}

String _ymd(DateTime dt) =>
    '${dt.year.toString().padLeft(4, '0')}-'
    '${dt.month.toString().padLeft(2, '0')}-'
    '${dt.day.toString().padLeft(2, '0')}';
