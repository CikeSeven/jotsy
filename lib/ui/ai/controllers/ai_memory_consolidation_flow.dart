// AI 记忆整理（“做梦”）与外部 AI 记忆导入编排流程（§9 & §11.5 & D3）。
//
// 职责：
// 1. 盘点上次水位之后新增 / 修改的 AI 可用日记与开着记忆的对话消息（纯本地）；
// 2. 分块抽取（最多 16 块，走 `AiTaskKind.memory` 快速模型）→ 本地校验与摘句核对 →
//    本地实体对齐 → 冲突裁决 → 落库（ADD / NOOP / UPDATE / SUPERSEDE / PENDING）→
//    刷新本次提及实体的滚动摘要与本地出现统计 → 可选本地规律发现（`pattern`）→
//    过时检查 → 产出报告与推进水位；
// 3. 中途停止或出错时已完成的块保留，水位推进到最后一个完成的块；整次整理可经
//    `undoAiMemoryConsolidationRun(runId)` 一键回滚；
// 4. D3 后台自动整理：严格沿用 `startAutoAiReply` 口径，只在默认关闭的开关打开、
//    主机已确认且非“每次确认”、且无编辑会话阻塞时静默执行；
// 5. P4 从其他 AI 导入：快速模型拆分成结构化候选，全部以 `imported` / `pending` 入库。

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:drift/drift.dart' show Expression;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../../../core/services/ai/ai_failure.dart';
import '../../../core/services/ai/ai_models.dart';
import '../../../core/services/ai/ai_provider_config.dart';
import '../../../core/services/ai/ai_service.dart';
import '../../../core/services/ai/memory/ai_memory_fusion.dart';
import '../../../core/services/ai/memory/ai_memory_patterns.dart';
import '../../../core/services/ai/memory/ai_memory_reconcile.dart';
import '../../../core/services/ai/memory/ai_memory_sensitive.dart';
import '../../../core/services/ai/memory/ai_memory_types.dart';
import '../../../core/services/app_service.dart';
import '../../../core/services/editing_session_registry.dart';
import '../../../core/services/http_cancel_token.dart';
import '../../../utils/text_stats.dart';
import '../models/ai_memory.dart';
import '../models/ai_preference_parts.dart';
import '../models/ai_preferences.dart';
import '../providers/ai_providers.dart';
import '../viewmodels/ai_memory_extract.dart';
import '../viewmodels/ai_prompt_builder.dart';
import 'ai_memory_context_loader.dart';
import 'ai_privacy_gate.dart';

/// 单次整理最多分块数（与回顾同一上限）。
const int kAiMemoryMaxConsolidationChunks = 16;

/// 整理待处理范围的本地统计（不联网）。
@immutable
class AiMemoryPendingWorkload {
  const AiMemoryPendingWorkload({
    required this.diaries,
    required this.messages,
    required this.totalWords,
    required this.estimatedRequests,
    this.diaryCursorStamps = const <String, DateTime>{},
    this.lastRunAt,
  });

  final List<AiContextDiary> diaries;
  final List<AiMessageRow> messages;
  final int totalWords;
  final int estimatedRequests;

  /// 每篇日记用于增量水位推进的游标时间（`max(createdAt, updatedAt)`）。
  final Map<String, DateTime> diaryCursorStamps;
  final DateTime? lastRunAt;

  bool get isEmpty => diaries.isEmpty && messages.isEmpty;
}

/// 整理完成结果（供报告页展示）。
@immutable
class AiMemoryConsolidationOutcome {
  const AiMemoryConsolidationOutcome({
    required this.runId,
    required this.status,
    required this.stats,
    this.error,
  });

  final String runId;
  final String status;
  final AiMemoryRunStats stats;
  final Object? error;
}

/// 盘点待整理的增量日记与对话消息（纯本地计算）。
///
/// - 按数据类型分别读取最近一次实际推进过的水位（跳过回顾等不写水位的运行）；
/// - 日记按游标时间从旧到新排列，确保分批（上限 16 块）或中途停止时游标单调前推、
///   不跳过任何未整理的较旧日记。
Future<AiMemoryPendingWorkload> inspectAiMemoryPendingWorkload({
  required AppDatabase database,
  required AiPreferences prefs,
  DateTime? rangeStart,
  DateTime? rangeEnd,
  DiaryListScope scope = DiaryListScope.all,
  bool ignoreWatermark = false,
  DateTime? now,
}) async {
  final latestRun = ignoreWatermark
      ? null
      : await database.getLatestAiMemoryRun();
  final watermarks = ignoreWatermark
      ? null
      : await database.getLatestAiMemoryWatermarks();
  final diaryWatermark = watermarks?.diaryWatermarkTo;
  final diaryCursorId = watermarks?.diaryCursorId;
  final msgWatermark = watermarks?.messageWatermarkTo;
  final msgCursorId = watermarks?.messageCursorId;

  final diaries = <AiContextDiary>[];
  final diaryCursorStamps = <String, DateTime>{};
  if (prefs.memory.learnFromDiaries || ignoreWatermark) {
    final all = await database.getAiContextDiaries(
      start: rangeStart,
      end: rangeEnd,
      scope: scope,
      excludedNotebookIds: prefs.privacy.excludedNotebookIds,
      excludedTagNames: prefs.privacy.excludedTagNames,
      includeArchived: prefs.privacy.includeArchived,
      newestFirst: false,
      now: now,
    );
    final updatedAtById = await _diaryUpdatedAtMap(
      database,
      all.map((d) => d.diaryId),
    );
    for (final d in all) {
      final updatedAt = updatedAtById[d.diaryId];
      final cursor = updatedAt != null && updatedAt.isAfter(d.createdAt)
          ? updatedAt
          : d.createdAt;
      final afterWatermark =
          diaryWatermark == null ||
          ignoreWatermark ||
          cursor.isAfter(diaryWatermark) ||
          (diaryCursorId != null &&
              cursor.isAtSameMomentAs(diaryWatermark) &&
              d.diaryId.compareTo(diaryCursorId) > 0);
      if (afterWatermark) {
        diaries.add(d);
        diaryCursorStamps[d.diaryId] = cursor;
      }
    }
    diaries.sort((a, b) {
      final ca = diaryCursorStamps[a.diaryId] ?? a.createdAt;
      final cb = diaryCursorStamps[b.diaryId] ?? b.createdAt;
      final cmp = ca.compareTo(cb);
      return cmp != 0 ? cmp : a.diaryId.compareTo(b.diaryId);
    });
  }

  final messages = ignoreWatermark
      ? const <AiMessageRow>[]
      : await database.getAiMessagesForConsolidation(
          after: msgWatermark,
          afterId: msgCursorId,
          limit: 160,
          excludedNotebookIds: prefs.privacy.excludedNotebookIds,
          excludedTagNames: prefs.privacy.excludedTagNames,
          now: now,
        );

  var words = 0;
  for (final d in diaries) {
    words +=
        TextStats.countWords(d.title) + TextStats.countWords(d.contentText);
  }
  for (final m in messages) {
    words += TextStats.countWords(m.content);
  }
  final chunkBudget = prefs.privacy.contextBudget.clamp(4000, 32000);
  final chunks = math.min(
    kAiMemoryMaxConsolidationChunks,
    math.max(1, (words / chunkBudget).ceil()),
  );
  return AiMemoryPendingWorkload(
    diaries: diaries,
    messages: messages,
    totalWords: words,
    estimatedRequests: (diaries.isEmpty && messages.isEmpty) ? 0 : chunks,
    diaryCursorStamps: diaryCursorStamps,
    lastRunAt: latestRun?.createdAt,
  );
}

/// 执行一次完整的记忆整理流程（支持手动、从回顾整理与后台自动整理）。
///
/// [reconcileModel] 若未显式传入，仅当对话模型与抽取模型位于同一主机时复用对话
/// 模型，否则回落到已确认的抽取模型，避免在未确认的情况下把记忆正文发往另一主机。
Future<AiMemoryConsolidationOutcome> executeAiMemoryConsolidation({
  required AppDatabase database,
  required AiService service,
  required AiPreferences prefs,
  required Locale locale,
  required AiMemoryPendingWorkload workload,
  required HttpCancelToken cancelToken,
  void Function(int currentChunk, int totalChunks)? onProgress,
  bool updateWatermark = true,
  AiResolvedModel? reconcileModel,
  DateTime? now,
}) async {
  final time = now ?? DateTime.now();
  final model = service.resolve(AiTaskKind.memory);
  if (model == null) {
    throw const AiException(AiFailureKind.notConfigured);
  }
  final chatCandidate = service.resolve(AiTaskKind.chat);
  final resolvedReconcileModel =
      reconcileModel ??
      (chatCandidate != null &&
              chatCandidate.provider.host == model.provider.host
          ? chatCandidate
          : model);
  final kit = AiPromptKit.resolve(
    prefs: prefs,
    appLocale: locale,
    sample: workload.diaries.isNotEmpty
        ? workload.diaries.first.contentText
        : (workload.messages.isNotEmpty ? workload.messages.first.content : ''),
  );
  final chinese = kit.l10n.localeName == 'zh';

  final runId = await database.createAiMemoryRun(
    diaryWatermarkFrom: workload.lastRunAt,
    providerName: model.provider.name,
    model: model.model.id,
    status: 'running',
    now: time,
  );

  // 将日记与对话消息装箱成若干块（新 → 旧处理，上限 16 块）。
  final chunkBudget = prefs.privacy.contextBudget.clamp(4000, 24000);
  final chunks = _packConsolidationChunks(
    diaries: workload.diaries,
    messages: workload.messages,
    wordBudget: chunkBudget,
    maxChunks: kAiMemoryMaxConsolidationChunks,
  );
  final processedDiaries = chunks.fold<int>(0, (s, c) => s + c.diaries.length);
  final remainingDiaries = math.max(
    0,
    workload.diaries.length - processedDiaries,
  );

  var added = 0;
  var updated = 0;
  var superseded = 0;
  var pending = 0;
  var skipped = 0;
  var entitiesUpdated = 0;
  var inputTokens = 0;
  var outputTokens = 0;
  var cachedTokens = 0;
  var diariesDone = 0;
  var messagesDone = 0;
  final reportItems = <AiMemoryRunReportItem>[];
  final touchedEntityIds = <String>{};
  final entityExcerpts = <String, List<String>>{};
  final rejectedContents = await database.getRejectedAiMemoryContents();

  DateTime? latestDiaryStamp;
  String? latestDiaryId;
  DateTime? latestMsgStamp;
  int? latestMsgId;
  var finalStatus = 'done';
  Object? caughtError;

  final lease = EditingSessionRegistry.instance.beginEditing(
    'ai-memory-consolidation',
  );
  try {
    for (var i = 0; i < chunks.length; i++) {
      if (cancelToken.isCancelled) {
        finalStatus = 'stopped';
        break;
      }
      onProgress?.call(i + 1, chunks.length);
      final chunk = chunks[i];

      // 查本地相关旧记忆（最多 30 条），先按当前隐私排除项复核来源可用性，
      // 防止已转私密或被排除日记产生的 pending / active 记忆被送进抽取或裁决请求。
      final existingRows = await _loadEligibleMemoriesForConsolidationPrompt(
        database: database,
        prefs: prefs,
        now: time,
      );
      final relevantOld = existingRows.take(30).toList(growable: false);
      final oldByRef = <String, AiMemoryRow>{
        for (var j = 0; j < relevantOld.length; j++)
          'M${j + 1}': relevantOld[j],
      };

      final validTexts = <String, String>{};
      final evidenceDates = <String, DateTime>{};
      final diaryByRef = <String, AiContextDiary>{};
      final msgByRef = <String, AiMessageRow>{};

      final promptBuf = StringBuffer()..writeln(kit.l10n.aiPromptMemoryExtract);
      if (oldByRef.isNotEmpty) {
        promptBuf.writeln();
        promptBuf.writeln(chinese ? '已有记忆：' : 'Existing memories:');
        for (final entry in oldByRef.entries) {
          promptBuf.writeln(
            '[${entry.key}] (${entry.value.kind}) ${entry.value.content}',
          );
        }
      }
      if (chunk.diaries.isNotEmpty) {
        promptBuf.writeln();
        promptBuf.writeln(chinese ? '日记：' : 'Diaries:');
        for (var j = 0; j < chunk.diaries.length; j++) {
          final d = chunk.diaries[j];
          final ref = 'D${j + 1}';
          diaryByRef[ref] = d;
          validTexts[ref] = '${d.title}\n${d.contentText}';
          evidenceDates[ref] = d.createdAt;
          promptBuf.writeln(
            '[$ref] (${_ymd(d.createdAt)}) ${d.title}\n${d.contentText}\n---',
          );
        }
      }
      if (chunk.messages.isNotEmpty) {
        promptBuf.writeln();
        promptBuf.writeln(chinese ? '过往对话片段：' : 'Past chat messages:');
        for (var j = 0; j < chunk.messages.length; j++) {
          final m = chunk.messages[j];
          final ref = 'C${j + 1}';
          msgByRef[ref] = m;
          validTexts[ref] = m.content;
          evidenceDates[ref] = m.createdAt;
          promptBuf.writeln(
            '[$ref] (${_ymd(m.createdAt)}, ${m.role}) ${m.content}',
          );
        }
      }

      final request = AiRequest(
        model: '',
        system: kit.system(),
        temperature: kit.temperature(AiTaskKind.memory),
        thinking: AiThinkingLevel.off,
        messages: <AiMessage>[
          AiMessage.text(AiRole.user, promptBuf.toString()),
        ],
      );
      final completion = await service.complete(
        model,
        request,
        cancelToken: cancelToken,
      );
      if (completion.usage case final u?) {
        inputTokens += u.inputTokens;
        outputTokens += u.outputTokens;
        cachedTokens += u.cachedInputTokens;
      }

      final parsed = parseAiMemoryExtractOutput(
        completion.text,
        validEvidenceTexts: validTexts,
        evidenceDates: evidenceDates,
        fallbackAnchor: time,
        allowSensitiveTopics: prefs.memory.sensitiveTopics,
        verifyQuote: true,
        allowPreference: false,
      );
      // 响应为纯说明文字或截断坏 JSON 时视为解析失败：不落库、不推进水位并中止后续块，
      // 避免单调水位跳过本块未整理的日记与对话。
      if (parsed.parseFailed) {
        finalStatus = 'error';
        caughtError = const AiException(
          AiFailureKind.badResponse,
          detail: 'memory_extract_parse_failed',
        );
        break;
      }
      skipped += parsed.droppedReasons.length;

      // 对需要模型裁决的矛盾项批量请模型二次确认（附录 A.3）
      final conflictGroups =
          <int, ({AiMemoryExtractedItem item, AiMemoryRow oldRow})>{};
      var groupSeq = 1;
      for (final item in parsed.items) {
        if (item.relationHint == AiMemoryRelationHint.contradicts &&
            item.targetMemoryRef != null &&
            oldByRef[item.targetMemoryRef!] != null) {
          conflictGroups[groupSeq++] = (
            item: item,
            oldRow: oldByRef[item.targetMemoryRef!]!,
          );
        }
      }
      final modelDecisions = <int, AiMemoryReconcileGroupDecision>{};
      if (conflictGroups.isNotEmpty && !cancelToken.isCancelled) {
        final recBuf = StringBuffer()
          ..writeln(kit.l10n.aiPromptMemoryReconcile);
        for (final entry in conflictGroups.entries) {
          final g = entry.value;
          recBuf.writeln(
            'Group ${entry.key}:\n'
            '  Existing (${g.oldRow.origin}, ${_ymd(g.oldRow.observedAt)}): ${g.oldRow.content}\n'
            '  New (${_ymd(g.item.validFrom ?? time)}): ${g.item.content}',
          );
        }
        try {
          final recComp = await service.complete(
            resolvedReconcileModel,
            AiRequest(
              model: '',
              system: kit.system(),
              temperature: 0.1,
              thinking: AiThinkingLevel.off,
              messages: <AiMessage>[
                AiMessage.text(AiRole.user, recBuf.toString()),
              ],
            ),
            cancelToken: cancelToken,
          );
          if (recComp.usage case final u?) {
            inputTokens += u.inputTokens;
            outputTokens += u.outputTokens;
            cachedTokens += u.cachedInputTokens;
          }
          modelDecisions.addAll(parseAiMemoryReconcileOutput(recComp.text));
        } catch (_) {
          // 裁决模型失败时回落到本地保守规则（pending）。
        }
      }

      // 将本块候选逐条应用到数据库（按权威与双时间轴规则）
      final currentExisting = await database.getAllAiMemories(
        statuses: <String>[
          AiMemoryStatus.active.wire,
          AiMemoryStatus.pending.wire,
        ],
      );
      final existingRecords = <AiExistingMemoryRecord>[
        for (final r in currentExisting)
          AiExistingMemoryRecord(
            memoryId: r.memoryId,
            kind: AiMemoryKind.fromWire(r.kind) ?? AiMemoryKind.note,
            content: r.content,
            origin:
                AiMemoryOrigin.fromWire(r.origin) ??
                AiMemoryOrigin.diaryInferred,
            authority: r.authority,
            observedAt: r.observedAt,
            entityId: r.entityId,
            confidence: r.confidence,
            validFrom: r.validFrom,
            validTo: r.validTo,
            status: AiMemoryStatus.fromWire(r.status) ?? AiMemoryStatus.active,
          ),
      ];

      for (final item in parsed.items) {
        // 判定来源列表与 origin
        final hasDiaryEv = item.evidenceRefs.any(diaryByRef.containsKey);
        final origin = hasDiaryEv
            ? AiMemoryOrigin.diaryInferred
            : AiMemoryOrigin.chatInferred;
        if (!origin.canWriteKind(item.kind)) {
          skipped += 1;
          continue;
        }
        final sources = <AiMemorySourceInput>[
          for (final ref in item.evidenceRefs)
            if (diaryByRef[ref] case final d?)
              AiMemorySourceInput(
                sourceKind: AiMemorySourceKind.diary.wire,
                sourceId: d.diaryId,
                quote: item.quoteMatchedRefs.contains(ref) ? item.quote : null,
                createdAt: d.createdAt,
              )
            else if (msgByRef[ref] case final m?)
              AiMemorySourceInput(
                sourceKind: AiMemorySourceKind.message.wire,
                sourceId: m.messageId,
                quote: item.quoteMatchedRefs.contains(ref) ? item.quote : null,
                createdAt: m.createdAt,
              ),
        ];
        if (sources.isEmpty) {
          skipped += 1;
          continue;
        }

        // 实体对齐 / 创建
        String? entityId;
        if (item.entity != null && item.entity!.isNotEmpty) {
          final matched = await database.findAiMemoryEntitiesByNameOrAlias(
            item.entity!,
            activeOnly: false,
          );
          if (matched.length == 1) {
            entityId = matched.first.entityId;
            if (item.aliases.isNotEmpty) {
              final existingAliases = decodeAiMemoryAliases(
                matched.first.aliases,
              );
              final merged = <String>{...existingAliases, ...item.aliases};
              if (merged.length > existingAliases.length) {
                await database.updateAiMemoryEntity(
                  entityId,
                  aliases: merged.toList(growable: false),
                  relation: matched.first.relation ?? item.relation,
                  actorKind: AiMemoryActorKind.consolidation.wire,
                  actorId: runId,
                  now: time,
                );
              }
            }
          } else {
            // 多候选消歧不清时建 pending 实体，方便用户在记忆页合并；无候选时建新实体
            final entStatus = matched.length > 1
                ? AiMemoryStatus.pending.wire
                : origin
                      .initialStatus(
                        autoConfirmInferred: prefs.memory.autoConfirmInferred,
                      )
                      .wire;
            entityId = await database.createAiMemoryEntity(
              kind: item.kind.isEntityKind
                  ? item.kind.wire
                  : AiMemoryEntityKind.person.wire,
              name: item.entity!,
              aliases: item.aliases,
              relation: item.relation,
              summary: item.content,
              status: entStatus,
              origin: origin.wire,
              sources: sources,
              actorKind: AiMemoryActorKind.consolidation.wire,
              actorId: runId,
              now: time,
            );
            entitiesUpdated += 1;
          }
          touchedEntityIds.add(entityId);
          entityExcerpts
              .putIfAbsent(entityId, () => <String>[])
              .add(item.quote ?? item.content);
        }

        // 结合模型二次裁决结果
        var relationHint = item.relationHint;
        String? targetMemoryId = item.targetMemoryRef != null
            ? oldByRef[item.targetMemoryRef!]?.memoryId
            : null;
        for (final entry in conflictGroups.entries) {
          if (identical(entry.value.item, item)) {
            if (modelDecisions[entry.key] case final dec?) {
              relationHint = dec.relationHint;
            }
            break;
          }
        }

        final latestObs = sources
            .map((s) => s.createdAt ?? time)
            .reduce((a, b) => a.isAfter(b) ? a : b);

        final decision = reconcileMemoryCandidate(
          candidate: AiMemoryCandidateRecord(
            kind: item.kind,
            content: item.content,
            origin: origin,
            observedAt: latestObs,
            entityId: entityId,
            confidence: item.confidence,
            validFrom: item.validFrom,
            relationHint: relationHint,
            targetMemoryId: targetMemoryId,
          ),
          existing: existingRecords,
          rejectedContents: rejectedContents,
          autoConfirmInferred: prefs.memory.autoConfirmInferred,
        );

        final isPendingRefine =
            decision.action == AiMemoryReconcileAction.pending &&
            decision.targetMemoryId != null &&
            (decision.reason == 'refine_requires_confirmation' ||
                decision.reason == 'refine_insufficient_authority');
        final attrs = AiMemoryAttrs(
          due: item.due,
          granularity: item.granularity,
          category: item.category,
          conflictMemoryId: decision.action == AiMemoryReconcileAction.pending
              ? decision.targetMemoryId
              : null,
          proposedContent: isPendingRefine ? item.content : null,
          proposedSensitive: isPendingRefine && item.sensitive ? true : null,
        );

        switch (decision.action) {
          case AiMemoryReconcileAction.skipRejected:
            skipped += 1;
          case AiMemoryReconcileAction.noop:
            if (decision.targetMemoryId case final id?) {
              await database.reinforceAiMemorySource(
                memoryId: id,
                sources: sources,
                observedAt: latestObs,
                confidence: decision.updatedConfidence,
                actorKind: AiMemoryActorKind.consolidation.wire,
                actorId: runId,
                now: time,
              );
              updated += 1;
              reportItems.add(
                AiMemoryRunReportItem(
                  bucket: 'updated',
                  memoryId: id,
                  content: item.content,
                  kind: item.kind.wire,
                ),
              );
            }
          case AiMemoryReconcileAction.update:
            if (decision.targetMemoryId case final id?) {
              final old = await database.getAiMemory(id);
              final status = item.injectionSuspected
                  ? AiMemoryStatus.pending
                  : (decision.initialStatus ??
                        origin.initialStatus(
                          autoConfirmInferred: prefs.memory.autoConfirmInferred,
                        ));
              // 未开启自动确认或命中疑似指令注入时，细化改写不得直接覆盖活跃正文，
              // 先作为待确认修改提议入库，等用户批准后再更新目标条目。
              if (status == AiMemoryStatus.pending) {
                final nextSensitive =
                    item.sensitive || (old?.sensitive ?? false);
                final pendingAttrs = attrs.copyWith(
                  conflictMemoryId: id,
                  proposedContent: item.content,
                  proposedSensitive: nextSensitive ? true : null,
                );
                final newId = await database.createAiMemory(
                  kind: item.kind.wire,
                  entityId: entityId ?? old?.entityId,
                  content: item.content,
                  attrsJson: pendingAttrs.isEmpty
                      ? '{}'
                      : jsonEncode(pendingAttrs.toJson()),
                  origin: origin.wire,
                  confidence: item.confidence,
                  status: AiMemoryStatus.pending.wire,
                  validFrom: item.validFrom ?? old?.validFrom,
                  validTo: item.validTo ?? old?.validTo,
                  observedAt: latestObs,
                  sensitive: nextSensitive,
                  sources: sources,
                  actorKind: AiMemoryActorKind.consolidation.wire,
                  actorId: runId,
                  now: time,
                );
                pending += 1;
                reportItems.add(
                  AiMemoryRunReportItem(
                    bucket: 'pending',
                    memoryId: newId,
                    content: item.content,
                    replacedContent: old?.content,
                    kind: item.kind.wire,
                    reason: item.injectionSuspected
                        ? 'injection_suspected'
                        : decision.reason,
                  ),
                );
              } else {
                await database.updateAiMemory(
                  id,
                  content: item.content,
                  observedAt: latestObs,
                  sensitive: item.sensitive || (old?.sensitive ?? false),
                  addSources: sources,
                  actorKind: AiMemoryActorKind.consolidation.wire,
                  actorId: runId,
                  now: time,
                );
                updated += 1;
                reportItems.add(
                  AiMemoryRunReportItem(
                    bucket: 'updated',
                    memoryId: id,
                    content: item.content,
                    replacedContent: old?.content,
                    kind: item.kind.wire,
                  ),
                );
              }
            }
          case AiMemoryReconcileAction.supersede:
            if (decision.targetMemoryId case final oldId?) {
              final old = await database.getAiMemory(oldId);
              final status = item.injectionSuspected
                  ? AiMemoryStatus.pending
                  : (decision.initialStatus ?? AiMemoryStatus.pending);
              // 未开启自动确认（或疑似注入）时，新候选先以待确认提议入库并记录冲突目标，
              // 绝不提前把旧记忆置为 superseded；用户批准后再由待确认页原子替换旧记忆。
              if (status == AiMemoryStatus.pending) {
                final pendingAttrs = attrs.copyWith(conflictMemoryId: oldId);
                final newId = await database.createAiMemory(
                  kind: item.kind.wire,
                  entityId: entityId,
                  content: item.content,
                  attrsJson: pendingAttrs.isEmpty
                      ? '{}'
                      : jsonEncode(pendingAttrs.toJson()),
                  origin: origin.wire,
                  confidence: item.confidence,
                  status: AiMemoryStatus.pending.wire,
                  validFrom: item.validFrom ?? latestObs,
                  validTo: item.validTo,
                  observedAt: latestObs,
                  sensitive: item.sensitive,
                  sources: sources,
                  actorKind: AiMemoryActorKind.consolidation.wire,
                  actorId: runId,
                  now: time,
                );
                pending += 1;
                reportItems.add(
                  AiMemoryRunReportItem(
                    bucket: 'pending',
                    memoryId: newId,
                    content: item.content,
                    replacedContent: old?.content,
                    kind: item.kind.wire,
                    reason: decision.reason,
                  ),
                );
              } else {
                final newId = await database.supersedeAiMemory(
                  oldMemoryId: oldId,
                  kind: item.kind.wire,
                  entityId: entityId,
                  content: item.content,
                  attrsJson: attrs.isEmpty ? '{}' : jsonEncode(attrs.toJson()),
                  origin: origin.wire,
                  confidence: item.confidence,
                  status: status.wire,
                  validFrom: item.validFrom ?? latestObs,
                  validTo: item.validTo,
                  observedAt: latestObs,
                  sensitive: item.sensitive,
                  sources: sources,
                  actorKind: AiMemoryActorKind.consolidation.wire,
                  actorId: runId,
                  now: time,
                );
                superseded += 1;
                reportItems.add(
                  AiMemoryRunReportItem(
                    bucket: 'superseded',
                    memoryId: newId,
                    content: item.content,
                    replacedContent: old?.content,
                    kind: item.kind.wire,
                  ),
                );
              }
            }
          case AiMemoryReconcileAction.pending:
            final newId = await database.createAiMemory(
              kind: item.kind.wire,
              entityId: entityId,
              content: item.content,
              attrsJson: attrs.isEmpty ? '{}' : jsonEncode(attrs.toJson()),
              origin: origin.wire,
              confidence: item.confidence,
              status: AiMemoryStatus.pending.wire,
              validFrom: item.validFrom,
              validTo: item.validTo,
              observedAt: latestObs,
              sensitive: item.sensitive,
              sources: sources,
              actorKind: AiMemoryActorKind.consolidation.wire,
              actorId: runId,
              now: time,
            );
            pending += 1;
            reportItems.add(
              AiMemoryRunReportItem(
                bucket: 'pending',
                memoryId: newId,
                content: item.content,
                kind: item.kind.wire,
                reason: decision.reason,
              ),
            );
          case AiMemoryReconcileAction.disputePattern:
            if (decision.targetMemoryId case final id?) {
              await database.updateAiMemory(
                id,
                confidence: decision.updatedConfidence,
                actorKind: AiMemoryActorKind.consolidation.wire,
                actorId: runId,
                now: time,
              );
              updated += 1;
            }
          case AiMemoryReconcileAction.add:
            final status = item.injectionSuspected
                ? AiMemoryStatus.pending
                : (decision.initialStatus ?? AiMemoryStatus.pending);
            final newId = await database.createAiMemory(
              kind: item.kind.wire,
              entityId: entityId,
              content: item.content,
              attrsJson: attrs.isEmpty ? '{}' : jsonEncode(attrs.toJson()),
              origin: origin.wire,
              confidence: item.confidence,
              status: status.wire,
              validFrom: item.validFrom,
              validTo: item.validTo,
              observedAt: latestObs,
              sensitive: item.sensitive,
              sources: sources,
              actorKind: AiMemoryActorKind.consolidation.wire,
              actorId: runId,
              now: time,
            );
            if (status == AiMemoryStatus.pending) {
              pending += 1;
              reportItems.add(
                AiMemoryRunReportItem(
                  bucket: 'pending',
                  memoryId: newId,
                  content: item.content,
                  kind: item.kind.wire,
                ),
              );
            } else {
              added += 1;
              reportItems.add(
                AiMemoryRunReportItem(
                  bucket: 'added',
                  memoryId: newId,
                  content: item.content,
                  kind: item.kind.wire,
                ),
              );
            }
        }
      }

      // 逐块推进完成水位（按与复合游标一致的递增顺序，同时记录同秒末尾标识）
      diariesDone += chunk.diaries.length;
      messagesDone += chunk.messages.length;
      for (final d in chunk.diaries) {
        final stamp = workload.diaryCursorStamps[d.diaryId] ?? d.createdAt;
        if (latestDiaryStamp == null ||
            stamp.isAfter(latestDiaryStamp) ||
            (stamp.isAtSameMomentAs(latestDiaryStamp) &&
                (latestDiaryId == null ||
                    d.diaryId.compareTo(latestDiaryId) > 0))) {
          latestDiaryStamp = stamp;
          latestDiaryId = d.diaryId;
        }
      }
      for (final m in chunk.messages) {
        if (latestMsgStamp == null ||
            m.createdAt.isAfter(latestMsgStamp) ||
            (m.createdAt.isAtSameMomentAs(latestMsgStamp) &&
                (latestMsgId == null || m.id > latestMsgId))) {
          latestMsgStamp = m.createdAt;
          latestMsgId = m.id;
        }
      }
    }

    // 刷新本次新提及的实体滚动摘要（附录 A.4），写入前强制经过硬拦截与注入校验。
    if (!cancelToken.isCancelled && touchedEntityIds.isNotEmpty) {
      for (final eId in touchedEntityIds.take(6)) {
        if (cancelToken.isCancelled) break;
        final entity = await database.getAiMemoryEntity(eId);
        final excerpts = entityExcerpts[eId];
        if (entity == null || excerpts == null || excerpts.isEmpty) continue;
        try {
          final summaryPrompt = kit.l10n.aiPromptMemoryEntitySummary(
            entity.name,
            entity.relation ?? (chinese ? '重要的人或事物' : 'contact'),
          );
          final body =
              '$summaryPrompt\n\n'
              '${chinese ? '已有摘要：' : 'Existing summary: '}${entity.summary}\n\n'
              '${chinese ? '新片段：\n' : 'New excerpts:\n'}${excerpts.take(8).join('\n')}';
          final res = await service.complete(
            model,
            AiRequest(
              model: '',
              system: kit.system(),
              temperature: 0.2,
              maxOutputTokens: 240,
              thinking: AiThinkingLevel.off,
              messages: <AiMessage>[AiMessage.text(AiRole.user, body)],
            ),
            cancelToken: cancelToken,
          );
          final cleaned = res.text.trim();
          final sumSafety = inspectAiMemorySafety(
            cleaned,
            entityName: entity.name,
            enforceAiGuards: true,
          );
          final safeSummary = sumSafety.sanitizedContent;
          final summaryAllowed =
              safeSummary.isNotEmpty &&
              !sumSafety.isHardBlocked &&
              sumSafety.formViolation == null &&
              !sumSafety.thirdPartySensitive &&
              !sumSafety.injectionSuspected &&
              (!sumSafety.isSensitive || prefs.memory.sensitiveTopics);
          if (summaryAllowed) {
            await database.updateAiMemoryEntity(
              eId,
              summary: safeSummary,
              actorKind: AiMemoryActorKind.consolidation.wire,
              actorId: runId,
              now: time,
            );
            entitiesUpdated += 1;
          }
          if (res.usage case final u?) {
            inputTokens += u.inputTokens;
            outputTokens += u.outputTokens;
            cachedTokens += u.cachedInputTokens;
          }
        } catch (_) {
          // 摘要刷新失败不阻断整体整理。
        }
      }
    }

    // 刷新本地实体出现统计（零模型调用）
    await database.refreshAiMemoryEntityStats(
      excludedNotebookIds: prefs.privacy.excludedNotebookIds,
      excludedTagNames: prefs.privacy.excludedTagNames,
      now: time,
    );

    // 可选：本地统计驱动的规律发现（§9.3，默认关，零正文发送，一律 pending）
    if (!cancelToken.isCancelled && prefs.memory.patterns) {
      final statDiaries = await database.getAiContextDiaries(
        excludedNotebookIds: prefs.privacy.excludedNotebookIds,
        excludedTagNames: prefs.privacy.excludedTagNames,
        now: time,
      );
      final entities = await database.getAllAiMemoryEntities(
        status: AiMemoryStatus.active.wire,
      );
      final samples = <AiMemoryDiaryStatSample>[
        for (final d in statDiaries)
          AiMemoryDiaryStatSample(
            diaryId: d.diaryId,
            createdAt: d.createdAt,
            wordCount: TextStats.countWords(d.contentText),
            mood: d.mood,
            weather: d.weather,
            tags: d.tags,
            entityNames: <String>[
              for (final e in entities)
                if (<String>[
                  e.name,
                  ...decodeAiMemoryAliases(e.aliases),
                ].any((n) => n.isNotEmpty && d.contentText.contains(n)))
                  e.name,
            ],
          ),
      ];
      final signals = detectMemoryPatternSignals(
        samples,
        englishLabels: !chinese,
      );
      final existingPatterns = await database.getAllAiMemories(
        statuses: <String>[
          AiMemoryStatus.active.wire,
          AiMemoryStatus.pending.wire,
        ],
      );
      for (final signal in signals) {
        final text = signal.describeNeutral(english: !chinese);
        if (containsDiagnosticWording(text)) continue;
        final duplicate = existingPatterns.any(
          (m) => m.kind == AiMemoryKind.pattern.wire && m.content == text,
        );
        if (duplicate) continue;
        final wasRejected = rejectedContents.any(
          (r) => r == text || memoryTextSimilarity(r, text) >= 0.82,
        );
        if (wasRejected) continue;
        final newId = await database.createAiMemory(
          kind: AiMemoryKind.pattern.wire,
          content: text,
          attrsJson: jsonEncode(
            AiMemoryAttrs(
              patternStats: signal.statsSummary(english: !chinese),
            ).toJson(),
          ),
          origin: AiMemoryOrigin.patternInferred.wire,
          confidence: 0.65,
          status: AiMemoryStatus.pending.wire,
          observedAt: time,
          sources: <AiMemorySourceInput>[
            for (final dId in signal.sampleDiaryIds)
              AiMemorySourceInput(
                sourceKind: AiMemorySourceKind.diary.wire,
                sourceId: dId,
                createdAt: time,
              ),
          ],
          actorKind: AiMemoryActorKind.consolidation.wire,
          actorId: runId,
          now: time,
        );
        pending += 1;
        reportItems.add(
          AiMemoryRunReportItem(
            bucket: 'pending',
            memoryId: newId,
            content: text,
            kind: AiMemoryKind.pattern.wire,
          ),
        );
      }
    }
  } on AiException catch (error) {
    if (error.kind == AiFailureKind.cancelled || cancelToken.isCancelled) {
      finalStatus = 'stopped';
    } else {
      finalStatus = 'error';
      caughtError = error;
    }
  } catch (error) {
    finalStatus = 'error';
    caughtError = error;
  } finally {
    lease.end();
  }

  // 本地过时检查（§9.2 第 7 步）与活跃上限检查（§10）
  final staleCutoff = time.subtract(const Duration(days: kAiMemoryStaleDays));
  final activeAll = await database.getAllAiMemories(
    statuses: <String>[AiMemoryStatus.active.wire],
  );
  final staleIds = <String>[
    for (final m in activeAll)
      if ((m.kind == AiMemoryKind.period.wire && m.validTo == null ||
              m.kind == AiMemoryKind.profile.wire) &&
          m.observedAt.isBefore(staleCutoff))
        m.memoryId,
  ];
  final archiveSuggested = activeAll.length >= (kAiMemoryMaxActiveCount * 0.9);

  final stats = AiMemoryRunStats(
    diariesScanned: diariesDone,
    messagesScanned: messagesDone,
    added: added,
    updated: updated,
    superseded: superseded,
    pending: pending,
    skipped: skipped,
    entitiesUpdated: entitiesUpdated,
    remainingDiaries: remainingDiaries,
    inputTokens: inputTokens,
    outputTokens: outputTokens,
    cachedTokens: cachedTokens,
    staleMemoryIds: staleIds,
    items: reportItems,
    archiveSuggested: archiveSuggested,
    diaryCursorId: updateWatermark && latestDiaryStamp != null
        ? latestDiaryId
        : null,
    messageCursorId: updateWatermark && latestMsgStamp != null
        ? latestMsgId
        : null,
  );

  // 仅当某类数据至少完整处理完一块时推进对应水位；未完成则留空以保留历史水位。
  await database.updateAiMemoryRun(
    runId,
    diaryWatermarkTo: updateWatermark ? latestDiaryStamp : null,
    messageWatermarkTo: updateWatermark ? latestMsgStamp : null,
    statsJson: stats.encode(),
    status: finalStatus,
  );

  return AiMemoryConsolidationOutcome(
    runId: runId,
    status: finalStatus,
    stats: stats,
    error: caughtError,
  );
}

VoidCallback? _pendingAutoConsolidationListener;

/// 取消尚未触发的延后自动整理监听（主要用于测试复位或重新排队去重）。
@visibleForTesting
void cancelPendingAutoAiMemoryConsolidation() {
  final listener = _pendingAutoConsolidationListener;
  if (listener != null) {
    EditingSessionRegistry.instance.activeEditors.removeListener(listener);
    _pendingAutoConsolidationListener = null;
  }
}

/// 在当前编辑/发布页面释放全部编辑阻塞租约后检查并按需启动后台自动整理。
///
/// 为什么不能在发表成功当场同步调用 [maybeRunAutoAiMemoryConsolidation]：
/// 发表入口（直接返回发表或发布页）执行时，编辑页 `_editAutoSave`（及发布页
/// 自动保存）仍持有 [EditingSessionRegistry] 租约，同步检查会永远命中
/// `isEditing` 而提前返回。这里挂一次性监听等待编辑阻塞归零后再触发检查，
/// 并在同一微任务周期内补检一次，防止同步起止租约被 `ValueNotifier` 合并吞掉。
void scheduleAutoAiMemoryConsolidationAfterEditing(
  ProviderContainer container, {
  required Locale locale,
}) {
  try {
    final prefs = container.read(aiPreferencesProvider);
    if (!container.read(aiFeatureEnabledProvider) ||
        !prefs.isModuleEnabled(AiModule.memory) ||
        !prefs.memory.autoConsolidate) {
      return;
    }
  } on StateError {
    return;
  }

  cancelPendingAutoAiMemoryConsolidation();
  if (!EditingSessionRegistry.instance.isEditing) {
    unawaited(maybeRunAutoAiMemoryConsolidation(container, locale: locale));
    return;
  }

  void onEditorsChanged() {
    if (EditingSessionRegistry.instance.isEditing) return;
    cancelPendingAutoAiMemoryConsolidation();
    try {
      unawaited(maybeRunAutoAiMemoryConsolidation(container, locale: locale));
    } on StateError {
      // ProviderContainer 已销毁（如测试卸载或应用退出）时静默忽略。
    }
  }

  _pendingAutoConsolidationListener = onEditorsChanged;
  EditingSessionRegistry.instance.activeEditors.addListener(onEditorsChanged);
  // 兜底：若租约在同一个同步帧内被创建又立刻释放，activeEditors 可能从 0→0
  // 不发通知，在微任务里补检一次即可立即触发。
  scheduleMicrotask(() {
    if (identical(_pendingAutoConsolidationListener, onEditorsChanged) &&
        !EditingSessionRegistry.instance.isEditing) {
      onEditorsChanged();
    }
  });
}

/// D3：后台自动整理记忆（默认关闭；开启后仅发往已确认主机、静默不打扰）。
Future<void> maybeRunAutoAiMemoryConsolidation(
  ProviderContainer container, {
  required Locale locale,
}) async {
  final prefs = container.read(aiPreferencesProvider);
  if (!container.read(aiFeatureEnabledProvider) ||
      !prefs.isModuleEnabled(AiModule.memory) ||
      !prefs.memory.autoConsolidate) {
    return;
  }
  if (EditingSessionRegistry.instance.isEditing) return;

  final store = await container.read(aiProviderStoreProvider.future);
  final service = await container.read(aiServiceProvider.future);
  final model = service.resolve(AiTaskKind.memory);
  if (model == null) return;
  final acknowledgedHosts = store.config.acknowledgedHosts;
  final acknowledged = acknowledgedHosts.contains(model.provider.host);
  if (!acknowledged || prefs.privacy.confirm == AiConfirmMode.always) return;

  // 后台整理时，二次裁决同样只能发往已获准的主机；若对话模型在未获准主机上则复用已获准的快速模型。
  final chatModel = service.resolve(AiTaskKind.chat);
  final allowedReconcileModel =
      chatModel != null && acknowledgedHosts.contains(chatModel.provider.host)
      ? chatModel
      : model;

  final database = container.read(appDatabaseProvider);
  final workload = await inspectAiMemoryPendingWorkload(
    database: database,
    prefs: prefs,
  );
  final now = DateTime.now();
  // 距离上次整理不足 12 小时或新增内容较少时跳过，避免频繁调用。
  if (workload.lastRunAt != null &&
      now.difference(workload.lastRunAt!).inHours < 12) {
    return;
  }
  if (workload.diaries.length < 3 && workload.messages.length < 6) {
    return;
  }
  try {
    await executeAiMemoryConsolidation(
      database: database,
      service: service,
      prefs: prefs,
      locale: locale,
      workload: workload,
      cancelToken: HttpCancelToken(),
      reconcileModel: allowedReconcileModel,
      now: now,
    );
  } catch (_) {
    // 后台自动整理静默吞掉网络错误，不打扰用户。
  }
}

/// P4：从其他 AI（ChatGPT / Claude 等）导出的记忆文字解析导入，全部进入待确认。
///
/// 在进入不可取消的数据库原子提交前回调 [onCommitting]，让界面撤下“停止”
/// 按钮，避免停止后旧任务继续写入或重复提交。
Future<int?> importExternalAiMemories(
  BuildContext context,
  WidgetRef ref, {
  required String pastedText,
  HttpCancelToken? cancelToken,
  VoidCallback? onRequestStarted,
  VoidCallback? onCommitting,
}) async {
  final trimmed = pastedText.trim();
  if (trimmed.isEmpty) return 0;
  final prefs = ref.read(aiPreferencesProvider);
  final service = await ref.read(aiServiceProvider.future);
  if (!context.mounted || (cancelToken?.isCancelled ?? false)) return null;
  final model = service.resolve(AiTaskKind.memory);
  if (model == null) return null;

  final ok = await confirmAiSend(
    context,
    ref,
    model: model,
    summary: AiSendSummary(words: TextStats.countWords(trimmed)),
  );
  if (!ok || !context.mounted || (cancelToken?.isCancelled ?? false)) {
    return null;
  }

  final kit = AiPromptKit.resolve(
    prefs: prefs,
    appLocale: Localizations.localeOf(context),
    sample: trimmed,
  );
  onRequestStarted?.call();
  final AiCompletion completion;
  try {
    completion = await service.complete(
      model,
      AiRequest(
        model: '',
        system: kit.system(),
        temperature: 0.2,
        thinking: AiThinkingLevel.off,
        messages: <AiMessage>[
          AiMessage.text(
            AiRole.user,
            '${kit.l10n.aiPromptMemoryImport}\n\n---\n\n$trimmed',
          ),
        ],
      ),
      cancelToken: cancelToken,
    );
  } on AiException catch (error) {
    if (error.kind == AiFailureKind.cancelled) return null;
    rethrow;
  }
  if (cancelToken?.isCancelled ?? false) return null;
  final now = DateTime.now();
  final parsed = parseAiMemoryExtractOutput(
    completion.text,
    validEvidenceTexts: const <String, String>{},
    evidenceDates: const <String, DateTime>{},
    fallbackAnchor: now,
    allowSensitiveTopics: prefs.memory.sensitiveTopics,
    verifyQuote: false,
    allowPreference: true,
    requireEvidence: false,
  );
  final db = ref.read(appDatabaseProvider);
  if (cancelToken?.isCancelled ?? false) return null;
  // 模型响应已解析完毕，即将进入原子写库提交：通知界面撤下停止按钮，
  // 并在单个事务中完整写入；若期间取消则抛出哨兵异常整批回滚，确保
  // 取消状态与落库结果严格一致。
  onCommitting?.call();
  var createdCount = 0;
  try {
    await db.transaction(() async {
      for (final item in parsed.items) {
        if (cancelToken?.isCancelled ?? false) {
          throw const _ImportCancelledException();
        }
        final attrs = AiMemoryAttrs(
          due: item.due,
          granularity: item.granularity,
          category: item.category,
        );
        await db.createAiMemory(
          kind: item.kind.wire,
          content: item.content,
          attrsJson: attrs.isEmpty ? '{}' : jsonEncode(attrs.toJson()),
          origin: AiMemoryOrigin.imported.wire,
          status: AiMemoryStatus.pending.wire,
          validFrom: item.validFrom,
          validTo: item.validTo,
          observedAt: now,
          sensitive: item.sensitive,
          sources: <AiMemorySourceInput>[
            AiMemorySourceInput(
              sourceKind: AiMemorySourceKind.user.wire,
              sourceId: '',
              createdAt: now,
            ),
          ],
          actorKind: AiMemoryActorKind.user.wire,
          actorId: 'import_external',
          now: now,
        );
        createdCount += 1;
      }
      if (cancelToken?.isCancelled ?? false) {
        throw const _ImportCancelledException();
      }
    });
  } on _ImportCancelledException {
    return null;
  }
  return createdCount;
}

class _ImportCancelledException implements Exception {
  const _ImportCancelledException();
}

class _ConsolidationChunk {
  const _ConsolidationChunk(this.diaries, this.messages);
  final List<AiContextDiary> diaries;
  final List<AiMessageRow> messages;
}

List<_ConsolidationChunk> _packConsolidationChunks({
  required List<AiContextDiary> diaries,
  required List<AiMessageRow> messages,
  required int wordBudget,
  required int maxChunks,
}) {
  final chunks = <_ConsolidationChunk>[];
  var curDiaries = <AiContextDiary>[];
  var curMessages = <AiMessageRow>[];
  var used = 0;

  void flush() {
    if (curDiaries.isEmpty && curMessages.isEmpty) return;
    chunks.add(_ConsolidationChunk(curDiaries, curMessages));
    curDiaries = <AiContextDiary>[];
    curMessages = <AiMessageRow>[];
    used = 0;
  }

  for (final d in diaries) {
    final w =
        TextStats.countWords(d.title) + TextStats.countWords(d.contentText);
    if ((curDiaries.isNotEmpty || curMessages.isNotEmpty) &&
        used + w > wordBudget) {
      flush();
      if (chunks.length >= maxChunks) return chunks;
    }
    curDiaries.add(d);
    used += w;
  }
  for (final m in messages) {
    final w = TextStats.countWords(m.content);
    if ((curDiaries.isNotEmpty || curMessages.isNotEmpty) &&
        used + w > wordBudget) {
      flush();
      if (chunks.length >= maxChunks) return chunks;
    }
    curMessages.add(m);
    used += w;
  }
  if (chunks.length < maxChunks) flush();
  return chunks;
}

/// 过滤送入整理提示词（抽取 / 裁决）的已有记忆：同时执行敏感话题开关过滤与
/// 日记来源隐私复核，防止已禁用的敏感条目或已转私密/排除日记的 active / pending
/// 记忆被发送给模型。
Future<List<AiMemoryRow>> _loadEligibleMemoriesForConsolidationPrompt({
  required AppDatabase database,
  required AiPreferences prefs,
  required DateTime now,
}) async {
  final rows = await database.getAllAiMemories(
    statuses: <String>[AiMemoryStatus.active.wire, AiMemoryStatus.pending.wire],
  );
  if (rows.isEmpty) return const <AiMemoryRow>[];
  return filterEligibleAiMemories(
    database: database,
    prefs: prefs,
    rows: rows,
    now: now,
  );
}

Future<Map<String, DateTime>> _diaryUpdatedAtMap(
  AppDatabase database,
  Iterable<String> diaryIds,
) async {
  final ids = diaryIds.toSet().toList(growable: false);
  if (ids.isEmpty) return const <String, DateTime>{};
  final result = <String, DateTime>{};
  for (var i = 0; i < ids.length; i += 400) {
    final chunk = ids.sublist(i, math.min(i + 400, ids.length));
    final rows =
        await (database.selectOnly(database.diaries)
              ..addColumns(<Expression<Object>>[
                database.diaries.diaryId,
                database.diaries.updatedAt,
              ])
              ..where(database.diaries.diaryId.isIn(chunk)))
            .get();
    for (final r in rows) {
      final id = r.read(database.diaries.diaryId);
      final ts = r.read(database.diaries.updatedAt);
      if (id != null && ts != null) result[id] = ts;
    }
  }
  return result;
}

String _ymd(DateTime dt) =>
    '${dt.year.toString().padLeft(4, '0')}-'
    '${dt.month.toString().padLeft(2, '0')}-'
    '${dt.day.toString().padLeft(2, '0')}';
