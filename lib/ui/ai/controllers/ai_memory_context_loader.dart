// 各 AI 功能加载记忆上下文的统一辅助函数（§7.2、§7.5、§11.1）。
//
// 隐私边界：
// - 记忆模块关闭或对应场景开关关闭时一律返回空；
// - 单篇功能作用于私密日记时，即使打开了“允许对私密日记使用 AI”，也一律
//   不读记忆、不写记忆（§11.1）；
// - 对话快照与检索在返回前按最新隐私排除设置复核日记来源可用性。

import '../../../core/database/app_database.dart';
import '../../../core/services/ai/memory/ai_memory_scoring.dart';
import '../../../core/services/ai/memory/ai_memory_types.dart';
import '../../../utils/text_stats.dart';
import '../models/ai_memory.dart';
import '../models/ai_preference_parts.dart';
import '../models/ai_preferences.dart';
import '../tools/ai_tool.dart';
import '../viewmodels/ai_memory_refs.dart';
import '../viewmodels/ai_memory_snapshot.dart';

/// 为对话加载常驻快照（智能体与检索问答共用）。
Future<AiMemorySnapshot> loadConversationMemorySnapshot({
  required AppDatabase database,
  required AiPreferences prefs,
  required bool chinese,
  required bool memoryOff,
  AiMemoryRefBook? refBook,
  AiCitationBook? citations,
  bool includeToolHint = true,
  DateTime? now,
}) async {
  if (!prefs.isModuleEnabled(AiModule.memory) ||
      !prefs.memory.useInChat ||
      memoryOff) {
    return AiMemorySnapshot.empty;
  }
  final time = now ?? DateTime.now();
  final loaded = await _loadEligiblePool(
    database: database,
    prefs: prefs,
    now: time,
  );
  if (loaded.memories.isEmpty && loaded.entities.isEmpty) {
    return AiMemorySnapshot.empty;
  }
  return buildAiMemorySnapshot(
    activeMemories: loaded.memories,
    activeEntities: loaded.entities,
    sourcesByTarget: loaded.sourcesByTarget,
    diaryMeta: loaded.diaryMeta,
    options: prefs.memory,
    chinese: chinese,
    now: time,
    refBook: refBook,
    citations: citations,
    includeToolHint: includeToolHint,
  );
}

/// 为非智能体检索问答按当前问题补充本地检索出的相关记忆（§7.5）。
Future<AiMemorySnapshot> loadRetrievalMemoryContext({
  required AppDatabase database,
  required AiPreferences prefs,
  required String question,
  required bool chinese,
  required bool memoryOff,
  required AiMemoryRefBook refBook,
  AiCitationBook? citations,
  DateTime? now,
}) async {
  if (!prefs.isModuleEnabled(AiModule.memory) ||
      !prefs.memory.useInChat ||
      memoryOff) {
    return AiMemorySnapshot.empty;
  }
  final time = now ?? DateTime.now();
  final base = await loadConversationMemorySnapshot(
    database: database,
    prefs: prefs,
    chinese: chinese,
    memoryOff: memoryOff,
    refBook: refBook,
    citations: citations,
    includeToolHint: false,
    now: time,
  );
  if (question.trim().isEmpty) return base;

  final hits = await database.searchAiMemoriesLocal(
    query: question,
    includeSensitive: prefs.memory.sensitiveTopics,
  );
  if (hits.isEmpty) return base;

  // 补充命中同样按当前隐私排除口径复核来源日记可用性（与常驻快照一致）。
  final sourcesMap = await database.getAiMemorySourcesMap(
    hits.map((h) => h.memory.memoryId),
  );
  final referencedDiaryIds = <String>{
    for (final list in sourcesMap.values)
      for (final s in list)
        if (s.sourceKind == AiMemorySourceKind.diary.wire) s.sourceId,
  };
  final availableDiaryIds = referencedDiaryIds.isEmpty
      ? const <String>{}
      : await database.filterAvailableAiDiaryIds(
          referencedDiaryIds,
          excludedNotebookIds: prefs.privacy.excludedNotebookIds,
          excludedTagNames: prefs.privacy.excludedTagNames,
          now: time,
        );

  final existingIds = base.refs.map((r) => r.memoryId).toSet();
  final extraCandidates = <AiMemoryScoreCandidate>[];
  final extraRows = <String, AiMemoryRow>{};
  for (final h in hits) {
    if (existingIds.contains(h.memory.memoryId)) continue;
    final srcs = sourcesMap[h.memory.memoryId] ?? const <AiMemorySourceRow>[];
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
    extraRows[h.memory.memoryId] = h.memory;
    extraCandidates.add(
      AiMemoryScoreCandidate(
        id: h.memory.memoryId,
        kind: AiMemoryKind.fromWire(h.memory.kind) ?? AiMemoryKind.note,
        content: h.memory.content,
        importance: h.memory.importance,
        authority: h.memory.authority,
        observedAt: h.memory.observedAt,
        lastUsedAt: h.memory.lastUsedAt,
        validTo: h.memory.validTo,
        useCount: h.memory.useCount,
        relevance: h.relevance,
      ),
    );
  }
  final picked = rankAndTruncateMemories(
    extraCandidates,
    now: time,
    wordBudget: 600,
    measureWords: (c) => TextStats.countWords(c.content) + 8,
  );
  if (picked.isEmpty) return base;

  final extraLines = <String>[];
  final extraRefs = <AiMemoryRef>[];
  for (final s in picked) {
    final row = extraRows[s.candidate.id]!;
    final mRef = refBook.refForRow(row);
    extraLines.add('[$mRef] ${row.content}');
    if (refBook.entryById(row.memoryId) case final entry?) {
      extraRefs.add(entry);
    }
  }
  if (extraLines.isEmpty) return base;

  final combinedText = base.isEmpty
      ? '<memory>\n${extraLines.join('\n')}\n</memory>'
      : base.text.replaceFirst(
          '</memory>',
          '${extraLines.join('\n')}\n</memory>',
        );
  return AiMemorySnapshot(
    text: combinedText,
    includedCount: base.includedCount + extraLines.length,
    omittedCount: base.omittedCount,
    wordCount: TextStats.countWords(combinedText),
    refs: <AiMemoryRef>[...base.refs, ...extraRefs],
  );
}

/// 读后回应按需取用记忆（私密日记一律不读记忆）。
Future<AiMemorySnapshot> loadReplyMemorySnapshot({
  required AppDatabase database,
  required AiPreferences prefs,
  required AiContextDiary diary,
  required bool chinese,
  DateTime? now,
}) async {
  if (!prefs.isModuleEnabled(AiModule.memory) || !prefs.memory.useInFeatures) {
    return AiMemorySnapshot.empty;
  }
  if (await database.isDiaryPrivate(diary.diaryId)) {
    return AiMemorySnapshot.empty;
  }
  final time = now ?? DateTime.now();
  final loaded = await _loadEligiblePool(
    database: database,
    prefs: prefs,
    now: time,
  );
  return buildReplyMemoryContext(
    diaryText: '${diary.title}\n${diary.contentText}',
    activeMemories: loaded.memories,
    activeEntities: loaded.entities,
    options: prefs.memory,
    chinese: chinese,
    now: time,
  );
}

/// 写作灵感取用记忆（到期的 followup + 进行中的 period，最多 3 条）。
Future<List<AiPromptsMemoryCue>> loadPromptsMemoryCues({
  required AppDatabase database,
  required AiPreferences prefs,
  DateTime? now,
}) async {
  if (!prefs.isModuleEnabled(AiModule.memory) || !prefs.memory.useInFeatures) {
    return const <AiPromptsMemoryCue>[];
  }
  final time = now ?? DateTime.now();
  final loaded = await _loadEligiblePool(
    database: database,
    prefs: prefs,
    now: time,
  );
  return pickPromptsMemoryCues(
    activeMemories: loaded.memories,
    options: prefs.memory,
    now: time,
  );
}

/// 回顾取用记忆（偏好 + 范围内时期/事件 + 主要人物）。
Future<AiMemorySnapshot> loadRecapMemorySnapshot({
  required AppDatabase database,
  required AiPreferences prefs,
  required DateTime rangeStart,
  required DateTime rangeEnd,
  required bool chinese,
  DateTime? now,
}) async {
  if (!prefs.isModuleEnabled(AiModule.memory) || !prefs.memory.useInFeatures) {
    return AiMemorySnapshot.empty;
  }
  final time = now ?? DateTime.now();
  final loaded = await _loadEligiblePool(
    database: database,
    prefs: prefs,
    now: time,
  );
  return buildRecapMemoryContext(
    rangeStart: rangeStart,
    rangeEnd: rangeEnd,
    activeMemories: loaded.memories,
    activeEntities: loaded.entities,
    options: prefs.memory,
    chinese: chinese,
    now: time,
  );
}

/// 写作助手取用记忆（仅偏好；私密日记含未保存私密草稿不读记忆）。
Future<AiMemorySnapshot> loadWritingMemorySnapshot({
  required AppDatabase database,
  required AiPreferences prefs,
  required String? diaryId,
  required bool chinese,
  bool isPrivate = false,
  DateTime? now,
}) async {
  if (isPrivate ||
      !prefs.isModuleEnabled(AiModule.memory) ||
      !prefs.memory.useInFeatures) {
    return AiMemorySnapshot.empty;
  }
  if (diaryId != null && await database.isDiaryPrivate(diaryId)) {
    return AiMemorySnapshot.empty;
  }
  final time = now ?? DateTime.now();
  final loaded = await _loadEligiblePool(
    database: database,
    prefs: prefs,
    now: time,
  );
  return buildWritingMemoryContext(
    activeMemories: loaded.memories,
    options: prefs.memory,
    chinese: chinese,
    now: time,
  );
}

/// 智能填写取用实体名（最小化，不发正文；私密日记含未保存私密草稿不读，且按当前隐私设置复核来源）。
Future<List<String>> loadSuggestEntityNames({
  required AppDatabase database,
  required AiPreferences prefs,
  required String? diaryId,
  bool isPrivate = false,
  DateTime? now,
}) async {
  if (isPrivate ||
      !prefs.isModuleEnabled(AiModule.memory) ||
      !prefs.memory.useInFeatures) {
    return const <String>[];
  }
  if (diaryId != null && await database.isDiaryPrivate(diaryId)) {
    return const <String>[];
  }
  final loaded = await _loadEligiblePool(
    database: database,
    prefs: prefs,
    now: now ?? DateTime.now(),
  );
  return buildSuggestEntityNames(loaded.entities);
}

Future<
  ({
    List<AiMemoryRow> memories,
    List<AiMemoryEntityRow> entities,
    Map<String, List<AiMemorySourceRow>> sourcesByTarget,
    Map<String, AiMemoryExportDiaryMeta> diaryMeta,
  })
>
_loadEligiblePool({
  required AppDatabase database,
  required AiPreferences prefs,
  required DateTime now,
}) async {
  final allMems = await database.getAllAiMemories(
    statuses: <String>[AiMemoryStatus.active.wire],
  );
  final allEnts = await database.getAllAiMemoryEntities(
    status: AiMemoryStatus.active.wire,
  );
  if (allMems.isEmpty && allEnts.isEmpty) {
    return (
      memories: const <AiMemoryRow>[],
      entities: const <AiMemoryEntityRow>[],
      sourcesByTarget: const <String, List<AiMemorySourceRow>>{},
      diaryMeta: const <String, AiMemoryExportDiaryMeta>{},
    );
  }
  final targetIds = <String>[
    for (final m in allMems) m.memoryId,
    for (final e in allEnts) e.entityId,
  ];
  final sourcesMap = await database.getAiMemorySourcesMap(targetIds);
  final referencedDiaryIds = <String>{
    for (final list in sourcesMap.values)
      for (final s in list)
        if (s.sourceKind == AiMemorySourceKind.diary.wire) s.sourceId,
  };
  final diaryMeta = <String, AiMemoryExportDiaryMeta>{};
  if (referencedDiaryIds.isNotEmpty) {
    final headers = await database.getAvailableAiDiaryHeadersByIds(
      referencedDiaryIds,
      excludedNotebookIds: prefs.privacy.excludedNotebookIds,
      excludedTagNames: prefs.privacy.excludedTagNames,
      now: now,
    );
    for (final entry in headers.entries) {
      diaryMeta[entry.key] = AiMemoryExportDiaryMeta(
        diaryId: entry.key,
        title: entry.value.title,
        createdAt: entry.value.createdAt,
      );
    }
  }

  bool isTargetAllowed(String targetId) {
    final srcs = sourcesMap[targetId] ?? const <AiMemorySourceRow>[];
    final hasDiary = srcs.any(
      (s) => s.sourceKind == AiMemorySourceKind.diary.wire,
    );
    final hasNonDiary = srcs.any(
      (s) => s.sourceKind != AiMemorySourceKind.diary.wire,
    );
    final hasAvailDiary = srcs.any(
      (s) =>
          s.sourceKind == AiMemorySourceKind.diary.wire &&
          diaryMeta.containsKey(s.sourceId),
    );
    return !hasDiary || hasNonDiary || hasAvailDiary;
  }

  return (
    memories: <AiMemoryRow>[
      for (final m in allMems)
        if (isTargetAllowed(m.memoryId)) m,
    ],
    entities: <AiMemoryEntityRow>[
      for (final e in allEnts)
        if (isTargetAllowed(e.entityId)) e,
    ],
    sourcesByTarget: sourcesMap,
    diaryMeta: diaryMeta,
  );
}

/// 判断单个目标的来源列表在给定可用日记集合下是否对 AI 可见。
bool isAiMemorySourcesAvailable(
  List<AiMemorySourceRow> sources,
  Set<String> availableDiaryIds,
) {
  final hasDiary = sources.any(
    (s) => s.sourceKind == AiMemorySourceKind.diary.wire,
  );
  final hasNonDiary = sources.any(
    (s) => s.sourceKind != AiMemorySourceKind.diary.wire,
  );
  final hasAvailDiary = sources.any(
    (s) =>
        s.sourceKind == AiMemorySourceKind.diary.wire &&
        availableDiaryIds.contains(s.sourceId),
  );
  return !hasDiary || hasNonDiary || hasAvailDiary;
}

/// 按当前敏感话题开关与日记隐私排除设置过滤一组候选记忆（供整理提示词与
/// `remember` 去重共用同一套隐私口径）。
Future<List<AiMemoryRow>> filterEligibleAiMemories({
  required AppDatabase database,
  required AiPreferences prefs,
  required List<AiMemoryRow> rows,
  DateTime? now,
}) async {
  final sensitivityAllowed = <AiMemoryRow>[
    for (final r in rows)
      if (prefs.memory.sensitiveTopics || !r.sensitive) r,
  ];
  if (sensitivityAllowed.isEmpty) return const <AiMemoryRow>[];
  final sourcesMap = await database.getAiMemorySourcesMap(
    sensitivityAllowed.map((r) => r.memoryId),
  );
  final diaryIds = <String>{
    for (final list in sourcesMap.values)
      for (final s in list)
        if (s.sourceKind == AiMemorySourceKind.diary.wire) s.sourceId,
  };
  final availableDiaryIds = diaryIds.isEmpty
      ? const <String>{}
      : await database.filterAvailableAiDiaryIds(
          diaryIds,
          excludedNotebookIds: prefs.privacy.excludedNotebookIds,
          excludedTagNames: prefs.privacy.excludedTagNames,
          now: now,
        );
  return <AiMemoryRow>[
    for (final row in sensitivityAllowed)
      if (isAiMemorySourcesAvailable(
        sourcesMap[row.memoryId] ?? const <AiMemorySourceRow>[],
        availableDiaryIds,
      ))
        row,
  ];
}

/// 复核历史快照 / 记忆工具曾引用过的一组目标 id（记忆或实体）在当前数据库状态
/// 与最新隐私设置下是否仍然可发送；返回已经失效或不再允许发送的目标 id 集合。
Future<Set<String>> findIneligibleMemoryTargetIds({
  required AppDatabase database,
  required AiPreferences prefs,
  required Iterable<String> targetIds,
  DateTime? now,
}) async {
  final ids = targetIds.toSet();
  if (ids.isEmpty) return const <String>{};
  final ineligible = <String>{};
  final stillActive = <String>[];

  for (final id in ids) {
    final mem = await database.getAiMemory(id);
    if (mem != null) {
      final allowed =
          mem.status == AiMemoryStatus.active.wire &&
          (prefs.memory.sensitiveTopics || !mem.sensitive) &&
          (mem.kind != AiMemoryKind.pattern.wire || prefs.memory.patterns);
      if (allowed) {
        stillActive.add(id);
      } else {
        ineligible.add(id);
      }
      continue;
    }
    final entity = await database.getAiMemoryEntity(id);
    if (entity != null && entity.status == AiMemoryStatus.active.wire) {
      stillActive.add(id);
    } else {
      ineligible.add(id);
    }
  }

  if (stillActive.isEmpty) return ineligible;
  final sourcesMap = await database.getAiMemorySourcesMap(stillActive);
  final diaryIds = <String>{
    for (final list in sourcesMap.values)
      for (final s in list)
        if (s.sourceKind == AiMemorySourceKind.diary.wire) s.sourceId,
  };
  final availableDiaryIds = diaryIds.isEmpty
      ? const <String>{}
      : await database.filterAvailableAiDiaryIds(
          diaryIds,
          excludedNotebookIds: prefs.privacy.excludedNotebookIds,
          excludedTagNames: prefs.privacy.excludedTagNames,
          now: now,
        );
  for (final id in stillActive) {
    final sources = sourcesMap[id] ?? const <AiMemorySourceRow>[];
    if (!isAiMemorySourcesAvailable(sources, availableDiaryIds)) {
      ineligible.add(id);
    }
  }
  return ineligible;
}
