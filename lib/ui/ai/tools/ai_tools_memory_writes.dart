// AI 记忆的写入与删除智能体工具：`remember`、`update_memory`、`forget_memory`。
//
// 安全与权威约束（§4.3、§8.1、§8.2、§11.3）：
// 1. 权限独立于 `agent.allowChanges`，由 `env.memoryWritesEnabled` 控制；
// 2. `origin` 严格由运行时依据证据判定，不信任模型自报：`preference` 只能来自
//    当前对话中用户亲口说过的话（`evidence` 含 `"user"` 且通过最近用户消息重合校验）；
//    仅含 `[Dn]` 的证据只能落为 `diary_inferred`，且 `[Dn]` 必须在本段对话出现过
//    并且当前仍对 AI 可用（私密/回收站/排除项一律拒绝）；
// 3. 写入前必经本地敏感硬拦截、形态检查与注入检测；
// 4. 对 `user_written` 记忆执行 `update_memory` / `forget_memory` 时不直接改写
//    或删除（P5），生成待用户确认的提议条目；
// 5. 全部改动一律可撤销（带乐观并发 `version` 校验，冲突抛 `AiUndoConflict`）。

import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../../../core/services/ai/agent/ai_tool_schema.dart';
import '../../../core/services/ai/memory/ai_memory_fusion.dart';
import '../../../core/services/ai/memory/ai_memory_sensitive.dart';
import '../../../core/services/ai/memory/ai_memory_time.dart';
import '../../../core/services/ai/memory/ai_memory_types.dart';
import '../../../core/services/app_service.dart';
import '../../../l10n/app_localizations.dart';
import '../../../utils/text_stats.dart';
import '../controllers/ai_memory_context_loader.dart';
import '../models/ai_tool_subject.dart';
import '../viewmodels/ai_memory_labels.dart';
import 'ai_tool.dart';

const List<String> _kRememberKinds = <String>[
  'preference',
  'profile',
  'person',
  'place',
  'pet',
  'org',
  'period',
  'event',
  'followup',
  'note',
];

class RememberTool extends AiTool {
  const RememberTool();

  @override
  String get name => 'remember';

  @override
  AiToolGroup get group => AiToolGroup.memory;

  @override
  AiToolEffect get effect => AiToolEffect.write;

  @override
  bool get usesMemoryWritePermission => true;

  @override
  String get description =>
      'Save something about the user for future conversations. Use when the user asks you to remember, or when it will clearly be useful later. Do not save details that are already easy to find in a single diary. Check recall_memories first to avoid duplicates.';

  @override
  AiObjectSchema get schema => const AiObjectSchema(
    properties: <String, AiSchema>{
      'content': AiStringSchema(
        description: 'One sentence, third person, at most 200 words.',
        maxLength: 600,
      ),
      'kind': AiStringSchema(
        enumValues: _kRememberKinds,
        description: 'Category of this memory.',
      ),
      'entity': AiStringSchema(
        description:
            'Name of the person, place, pet, or org this is about, if any.',
        maxLength: 80,
      ),
      'valid_from': AiStringSchema(
        description: 'YYYY-MM-DD or YYYY-MM when this started.',
        maxLength: 20,
      ),
      'valid_to': AiStringSchema(
        description:
            'YYYY-MM-DD or YYYY-MM when this ended. Omit if still true.',
        maxLength: 20,
      ),
      'due': AiStringSchema(
        description: 'YYYY-MM-DD, for followup only.',
        maxLength: 20,
      ),
      'evidence': AiArraySchema(
        items: AiStringSchema(maxLength: 40),
        maxItems: 10,
        description:
            '"user" if the user said it in this conversation, and/or diary refs like "D3".',
      ),
      'category': AiStringSchema(
        description:
            'Optional sensitive topic category (e.g. health, finance).',
        maxLength: 32,
      ),
    },
    required: <String>['content', 'kind', 'evidence'],
  );

  @override
  bool isAvailable(AiToolEnv env) => env.memoryWritesEnabled;

  @override
  String label(AppLocalizations l10n, Map<String, Object?> args) =>
      l10n.aiToolRemember;

  @override
  String labelWith(
    AppLocalizations l10n,
    Map<String, Object?> args,
    List<AiToolSubject> subjects,
  ) {
    final title = subjects
        .where((s) => s.kind == AiSubjectKind.memory)
        .firstOrNull
        ?.title;
    if (title != null && title.trim().isNotEmpty) {
      return l10n.aiToolRemembered(title.trim());
    }
    return l10n.aiToolRemember;
  }

  @override
  String? argLabel(AppLocalizations l10n, String key) => switch (key) {
    'entity' => l10n.aiToolArgEntity,
    'evidence' => l10n.aiToolArgEvidence,
    _ => null,
  };

  @override
  Future<AiToolOutcome> run(
    AiToolContext context,
    Map<String, Object?> args,
  ) async {
    final db = context.database;
    final rawContent = (args['content'] as String).trim();
    final kind = AiMemoryKind.fromWire(args['kind']);
    if (kind == null) {
      throw const AiToolFailure('Invalid memory kind.');
    }
    final entityName = (args['entity'] as String?)?.trim();
    final rawEvidence = (args['evidence'] as List<Object?>).cast<String>();
    if (rawEvidence.isEmpty) {
      throw const AiToolFailure(
        'Memory must include at least one evidence item ("user" or diary refs like "D3").',
      );
    }

    // 1. 敏感过滤、形态校验与提示词注入防御（§6.4 & §11.3）
    final safety = inspectAiMemorySafety(
      rawContent,
      modelCategory: args['category'] as String?,
      entityName: entityName,
      enforceAiGuards: true,
    );
    if (safety.isHardBlocked) {
      throw const AiToolFailure(
        'This information will not be saved to memory for privacy reasons (sensitive identifier/credential detected).',
      );
    }
    if (safety.formViolation != null) {
      throw AiToolFailure(
        'Memory content cannot contain URLs, code blocks, links, or tool names (${safety.formViolation}).',
      );
    }
    if (safety.thirdPartySensitive) {
      throw const AiToolFailure(
        'Sensitive evaluations about third parties cannot be saved automatically.',
      );
    }
    if (entityName != null && entityName.isNotEmpty) {
      final entitySafety = inspectAiMemorySafety(
        entityName,
        enforceAiGuards: true,
      );
      if (entitySafety.isHardBlocked ||
          entitySafety.formViolation != null ||
          entitySafety.injectionSuspected) {
        throw const AiToolFailure(
          'Entity name failed privacy or format checks and cannot be saved.',
        );
      }
    }
    final content = safety.sanitizedContent;
    if (content.isEmpty) {
      throw const AiToolFailure('Memory content is empty after sanitization.');
    }
    if (TextStats.countWords(content) > kAiMemoryMaxContentLength) {
      throw const AiToolFailure(
        'Memory content exceeds 200 words. Shorten it to one concise sentence.',
      );
    }

    // 2. 运行时来源绑定判定（§8.2）：严格按证据与用户原话重合度定权威，不信任模型自报。
    final resolved = await _resolveMemoryToolEvidence(
      context: context,
      rawEvidence: rawEvidence,
      contentForSupport: content,
      kind: kind,
      injectionSuspected: safety.injectionSuspected,
    );
    final origin = resolved.origin;
    final downgradeNote = resolved.downgradeNote;
    final sources = resolved.sources;

    // 软敏感话题开关检查（§6.4）
    if (safety.isSensitive &&
        !context.prefs.memory.sensitiveTopics &&
        origin.isInferred) {
      throw const AiToolFailure(
        'Sensitive topics are disabled in Memory settings; inferred sensitive memory was not saved.',
      );
    }

    // 4. 本地去重：先按当前敏感开关与隐私排除口径复核候选旧条目的可召回资格，
    //    绝不命中已排除日记的旧记录（避免泄露旧正文或借补源绕过日记隐私过滤）。
    final rawExisting = await db.getAllAiMemories(
      statuses: <String>[
        AiMemoryStatus.active.wire,
        AiMemoryStatus.pending.wire,
      ],
    );
    final existing = await filterEligibleAiMemories(
      database: db,
      prefs: context.prefs,
      rows: rawExisting,
      now: context.now,
    );
    for (final item in existing) {
      if (item.kind == kind.wire &&
          memoryTextSimilarity(item.content, content) >= 0.88) {
        final reinforced = await db.reinforceAiMemorySource(
          memoryId: item.memoryId,
          sources: sources,
          observedAt: context.now,
          actorKind: AiMemoryActorKind.agent.wire,
          actorId: context.currentUserMessageId ?? '',
          now: context.now,
        );
        final mRef = context.memoryRefs.refForRow(item);
        return AiToolOutcome(
          data: <String, Object?>{
            'status': 'already_remembered',
            'ref': mRef,
            'content': item.content,
          },
          summary: mRef,
          subjects: <AiToolSubject>[
            AiToolSubject.memory(item.memoryId, item.content),
          ],
          undo: reinforced == null
              ? null
              : <String, Object?>{
                  'mode': 'reinforce',
                  'memoryId': reinforced.memoryId,
                  'versionAfter': reinforced.versionAfter,
                  'beforeObservedAt':
                      reinforced.beforeObservedAt.millisecondsSinceEpoch,
                  'beforeConfidence': reinforced.beforeConfidence,
                  'beforeUpdatedAt':
                      reinforced.beforeUpdatedAt.millisecondsSinceEpoch,
                  'addedSources': reinforced.addedSources,
                  'replacedSources': reinforced.replacedSources,
                },
        );
      }
    }

    // 5. 可选实体对齐 / 新建
    String? entityId;
    var createdEntity = false;
    if (entityName != null && entityName.isNotEmpty) {
      final matched = await db.findAiMemoryEntitiesByNameOrAlias(entityName);
      if (matched.length == 1) {
        entityId = matched.first.entityId;
      } else if (matched.isEmpty) {
        final entKind = kind.isEntityKind
            ? kind.wire
            : AiMemoryEntityKind.person.wire;
        entityId = await db.createAiMemoryEntity(
          kind: entKind,
          name: entityName,
          origin: origin.wire,
          sources: sources,
          actorKind: AiMemoryActorKind.agent.wire,
          actorId: context.currentUserMessageId ?? '',
          now: context.now,
        );
        createdEntity = true;
      }
    }

    // 6. 解析时间字段
    final validFrom = parseAiMemoryDate(
      args['valid_from'] as String?,
      anchor: context.now,
      allowFuture: kind == AiMemoryKind.followup,
    );
    final validTo = parseAiMemoryDate(
      args['valid_to'] as String?,
      anchor: context.now,
      allowFuture: true,
    );
    final due = parseAiMemoryDate(
      args['due'] as String?,
      anchor: context.now,
      allowFuture: true,
    );
    final attrs = AiMemoryAttrs(
      due: kind == AiMemoryKind.followup ? due?.format() : null,
      granularity: validFrom?.granularity.wire,
      category: safety.sensitiveCategory?.wire,
    );

    // 命中疑似注入时强制降为待确认；其余按决策 D2 判定初始状态。
    final status = safety.injectionSuspected
        ? AiMemoryStatus.pending
        : origin.initialStatus(
            autoConfirmInferred: context.prefs.memory.autoConfirmInferred,
          );

    final memoryId = await db.createAiMemory(
      kind: kind.wire,
      entityId: entityId,
      content: content,
      attrsJson: attrs.isEmpty ? '{}' : jsonEncode(attrs.toJson()),
      origin: origin.wire,
      confidence: origin.isInferred ? 0.8 : null,
      status: status.wire,
      validFrom: validFrom?.date,
      validTo: validTo?.date,
      observedAt: context.now,
      sensitive: safety.isSensitive,
      sources: sources,
      actorKind: AiMemoryActorKind.agent.wire,
      actorId: context.currentUserMessageId ?? '',
      now: context.now,
    );
    final created = (await db.getAiMemory(memoryId))!;
    final mRef = context.memoryRefs.refForRow(created);

    final subjects = <AiToolSubject>[
      AiToolSubject.memory(memoryId, content),
      if (entityId != null && entityName != null && entityName.isNotEmpty)
        AiToolSubject.memoryEntity(entityId, entityName),
    ];

    return AiToolOutcome(
      data: <String, Object?>{
        'status': status.wire,
        'ref': mRef,
        'origin': origin.wire,
        if (downgradeNote != null) 'note': downgradeNote,
      },
      summary: content,
      subjects: subjects,
      undo: <String, Object?>{
        'memoryId': memoryId,
        'version': created.version,
        if (createdEntity && entityId != null) 'createdEntityId': entityId,
      },
    );
  }

  @override
  Future<void> undo(
    ProviderContainer container,
    Map<String, Object?> data, {
    bool force = false,
  }) async {
    final db = container.read(appDatabaseProvider);
    if (data['mode'] == 'reinforce') {
      final memoryId = data['memoryId'] as String?;
      final beforeObsMs = data['beforeObservedAt'] as int?;
      final beforeUpdMs = data['beforeUpdatedAt'] as int?;
      if (memoryId == null || beforeObsMs == null || beforeUpdMs == null) {
        return;
      }
      List<Map<String, Object?>> decodeSources(Object? raw) => raw is List
          ? <Map<String, Object?>>[
              for (final item in raw)
                if (item is Map) item.cast<String, Object?>(),
            ]
          : const <Map<String, Object?>>[];
      try {
        await db.undoReinforceAiMemorySource(
          memoryId: memoryId,
          beforeObservedAt: DateTime.fromMillisecondsSinceEpoch(beforeObsMs),
          beforeConfidence: (data['beforeConfidence'] as num?)?.toDouble(),
          beforeUpdatedAt: DateTime.fromMillisecondsSinceEpoch(beforeUpdMs),
          addedSources: decodeSources(data['addedSources']),
          replacedSources: decodeSources(data['replacedSources']),
          expectedVersion: data['versionAfter'] as int?,
          force: force,
        );
      } on AiMemoryVersionConflictException {
        throw const AiUndoConflict();
      }
      return;
    }

    final memoryId = data['memoryId'] as String?;
    if (memoryId == null || memoryId.isEmpty) return;
    final expectedVersion = data['version'] as int?;
    final current = await db.getAiMemory(memoryId);
    if (current != null &&
        !force &&
        expectedVersion != null &&
        current.version != expectedVersion) {
      throw const AiUndoConflict();
    }
    if (current != null) {
      await db.purgeAiMemoryNow(memoryId);
    }
    final createdEntityId = data['createdEntityId'] as String?;
    if (createdEntityId != null && createdEntityId.isNotEmpty) {
      await db.deleteAiMemoryEntity(
        createdEntityId,
        actorKind: AiMemoryActorKind.user.wire,
      );
    }
  }
}

class UpdateMemoryTool extends AiTool {
  const UpdateMemoryTool();

  @override
  String get name => 'update_memory';

  @override
  AiToolGroup get group => AiToolGroup.memory;

  @override
  AiToolEffect get effect => AiToolEffect.write;

  @override
  bool get usesMemoryWritePermission => true;

  @override
  String get description =>
      'Correct or update a memory. Use ended=true when something is no longer true; give new content to replace it.';

  @override
  AiObjectSchema get schema => const AiObjectSchema(
    properties: <String, AiSchema>{
      'memory': AiStringSchema(description: 'Ref like M3.', maxLength: 64),
      'content': AiStringSchema(
        description: 'Updated content sentence.',
        maxLength: 600,
      ),
      'valid_to': AiStringSchema(
        description:
            'YYYY-MM-DD or YYYY-MM when the memory stopped being true.',
        maxLength: 20,
      ),
      'ended': AiBooleanSchema(
        description:
            'Set true when an ongoing phase or fact is no longer true.',
      ),
      'evidence': AiArraySchema(
        items: AiStringSchema(maxLength: 40),
        maxItems: 10,
        description: '"user" and/or diary refs like "D3".',
      ),
    },
    required: <String>['memory', 'evidence'],
  );

  @override
  bool isAvailable(AiToolEnv env) => env.memoryWritesEnabled;

  @override
  String label(AppLocalizations l10n, Map<String, Object?> args) =>
      l10n.aiToolUpdateMemory;

  @override
  String? argLabel(AppLocalizations l10n, String key) => switch (key) {
    'memory' => l10n.aiToolArgMemory,
    'evidence' => l10n.aiToolArgEvidence,
    _ => null,
  };

  @override
  Future<AiToolOutcome> run(
    AiToolContext context,
    Map<String, Object?> args,
  ) async {
    final db = context.database;
    final rawRef = (args['memory'] as String).trim();
    final memoryId = context.memoryRefs.memoryIdOf(rawRef);
    if (memoryId == null) {
      throw AiToolFailure('Memory reference "$rawRef" was not found.');
    }
    final before = await db.getAiMemory(memoryId);
    if (before == null) {
      throw AiToolFailure('Memory "$rawRef" no longer exists.');
    }

    final rawContent = (args['content'] as String?)?.trim();
    final ended = args['ended'] == true;
    final validToParsed = parseAiMemoryDate(
      args['valid_to'] as String?,
      anchor: context.now,
      allowFuture: true,
    );
    if ((rawContent == null || rawContent.isEmpty) &&
        !ended &&
        validToParsed == null) {
      throw const AiToolFailure(
        'Provide at least one of content, ended=true, or valid_to.',
      );
    }

    final rawEvidence = (args['evidence'] as List<Object?>).cast<String>();
    if (rawEvidence.isEmpty) {
      throw const AiToolFailure(
        'Update must include at least one evidence item ("user" or diary refs like "D3").',
      );
    }
    final beforeKind = AiMemoryKind.fromWire(before.kind) ?? AiMemoryKind.note;

    String? nextContent;
    var injectionSuspected = false;
    var isSensitive = false;
    AiMemorySensitiveCategory? sensitiveCategory;
    if (rawContent != null && rawContent.isNotEmpty) {
      final safety = inspectAiMemorySafety(rawContent, enforceAiGuards: true);
      if (safety.isHardBlocked) {
        throw const AiToolFailure(
          'This information will not be saved to memory for privacy reasons.',
        );
      }
      if (safety.formViolation != null) {
        throw AiToolFailure('Invalid memory format (${safety.formViolation}).');
      }
      if (safety.thirdPartySensitive) {
        throw const AiToolFailure(
          'Sensitive evaluations about third parties cannot be saved automatically.',
        );
      }
      if (TextStats.countWords(safety.sanitizedContent) >
          kAiMemoryMaxContentLength) {
        throw const AiToolFailure('Updated content exceeds 200 words.');
      }
      nextContent = safety.sanitizedContent;
      injectionSuspected = safety.injectionSuspected;
      isSensitive = safety.isSensitive;
      sensitiveCategory = safety.sensitiveCategory;
    }

    // 严格按实际证据与重合度定来源和权威（§8.2），不放行伪造证据或越权改写。
    final resolvedEvidence = await _resolveMemoryToolEvidence(
      context: context,
      rawEvidence: rawEvidence,
      contentForSupport: nextContent ?? before.content,
      kind: beforeKind,
      injectionSuspected: injectionSuspected,
      // 仅标记“已结束”未改正文时，允许对最近用户消息用重合度或明确结束语核验。
      allowEndedCue: nextContent == null && ended,
    );
    final origin = resolvedEvidence.origin;
    final sources = resolvedEvidence.sources;

    if (isSensitive &&
        !context.prefs.memory.sensitiveTopics &&
        origin.isInferred) {
      throw const AiToolFailure(
        'Sensitive topics are disabled in Memory settings; inferred sensitive update was not saved.',
      );
    }

    final effectiveValidTo =
        validToParsed?.date ?? (ended ? context.now : null);
    final initialStatus = injectionSuspected
        ? AiMemoryStatus.pending
        : origin.initialStatus(
            autoConfirmInferred: context.prefs.memory.autoConfirmInferred,
          );

    final nextSensitive = nextContent != null
        ? (isSensitive || before.sensitive)
        : before.sensitive;
    final beforeAttrs = decodeAiMemoryRowAttrs(before.attrs);
    final mergedAttrs = sensitiveCategory != null
        ? beforeAttrs.copyWith(category: sensitiveCategory.wire)
        : beforeAttrs;
    final mergedAttrsJson = mergedAttrs.isEmpty
        ? '{}'
        : jsonEncode(mergedAttrs.toJson());

    // P5 / 权威约束 / 待确认规则：
    // - `user_written` 不可被 AI 直接改写；
    // - 低权威证据不可直接改写高权威记忆；
    // - 需待确认的更新（如未开自动确认的日记推断、疑似注入）不得直接改写或让旧记忆失效。
    final mustPropose =
        before.origin == AiMemoryOrigin.userWritten.wire ||
        origin.authority < before.authority ||
        initialStatus == AiMemoryStatus.pending;
    if (mustPropose) {
      final proposalAttrs = AiMemoryAttrs(
        category: sensitiveCategory?.wire,
        conflictMemoryId: before.memoryId,
        proposedContent: nextContent ?? before.content,
        proposedValidTo: effectiveValidTo != null
            ? _ymd(effectiveValidTo)
            : null,
        proposedSensitive: nextSensitive ? true : null,
      );
      final proposalId = await db.createAiMemory(
        kind: before.kind,
        entityId: before.entityId,
        content: nextContent ?? before.content,
        attrsJson: jsonEncode(proposalAttrs.toJson()),
        origin: origin.wire,
        status: AiMemoryStatus.pending.wire,
        validFrom: before.validFrom,
        validTo: effectiveValidTo,
        observedAt: context.now,
        sensitive: nextSensitive,
        sources: sources,
        actorKind: AiMemoryActorKind.agent.wire,
        actorId: context.currentUserMessageId ?? '',
        now: context.now,
      );
      final created = (await db.getAiMemory(proposalId))!;
      return AiToolOutcome(
        data: <String, Object?>{
          'status': 'pending_proposal',
          'ref': rawRef,
          'origin': origin.wire,
          'note': 'A pending update suggestion was created for user approval.',
        },
        summary: context.l10n.aiToolMemoryProposalHint,
        subjects: <AiToolSubject>[
          AiToolSubject.memory(before.memoryId, before.content, input: true),
          AiToolSubject.memory(proposalId, created.content),
        ],
        undo: <String, Object?>{
          'mode': 'proposal',
          'proposalId': proposalId,
          'version': created.version,
        },
      );
    }

    // 事实变化且给出新内容：用双时间轴取代旧条目（§4.5）；否则原地补时间/改内容。
    if (nextContent != null && nextContent != before.content && ended) {
      final newId = await db.supersedeAiMemory(
        oldMemoryId: before.memoryId,
        kind: before.kind,
        entityId: before.entityId,
        content: nextContent,
        attrsJson: mergedAttrsJson,
        origin: origin.wire,
        confidence: origin.isInferred ? 0.8 : null,
        validFrom: effectiveValidTo ?? context.now,
        observedAt: context.now,
        sensitive: nextSensitive,
        sources: sources,
        actorKind: AiMemoryActorKind.agent.wire,
        actorId: context.currentUserMessageId ?? '',
        now: context.now,
      );
      final afterOld = (await db.getAiMemory(before.memoryId))!;
      final afterNew = (await db.getAiMemory(newId))!;
      final newRef = context.memoryRefs.refForRow(afterNew);
      return AiToolOutcome(
        data: <String, Object?>{
          'status': 'superseded',
          'old_ref': rawRef,
          'new_ref': newRef,
          'origin': origin.wire,
        },
        summary: '${before.content} → $nextContent',
        subjects: <AiToolSubject>[
          AiToolSubject.memory(before.memoryId, before.content, input: true),
          AiToolSubject.memory(newId, nextContent),
        ],
        undo: <String, Object?>{
          'mode': 'supersede',
          'oldMemoryId': before.memoryId,
          'oldVersionAfter': afterOld.version,
          'newMemoryId': newId,
          'newVersionAfter': afterNew.version,
          'oldStatus': before.status,
          'oldValidTo': before.validTo?.millisecondsSinceEpoch,
          'oldPinned': before.pinned,
        },
      );
    }

    var sourceDiff = AiMemorySourceDiff.empty;
    final updated = await db.updateAiMemory(
      before.memoryId,
      content: nextContent,
      attrsJson: sensitiveCategory != null ? mergedAttrsJson : null,
      validTo: effectiveValidTo ?? before.validTo,
      observedAt: context.now,
      sensitive: nextSensitive,
      addSources: sources,
      onSourceDiff: (diff) => sourceDiff = diff,
      actorKind: AiMemoryActorKind.agent.wire,
      actorId: context.currentUserMessageId ?? '',
      now: context.now,
    );
    return AiToolOutcome(
      data: <String, Object?>{
        'status': 'updated',
        'ref': rawRef,
        'origin': origin.wire,
        'content': updated?.content ?? before.content,
      },
      summary: nextContent != null
          ? '${before.content} → $nextContent'
          : before.content,
      subjects: <AiToolSubject>[
        AiToolSubject.memory(
          before.memoryId,
          updated?.content ?? before.content,
        ),
      ],
      undo: <String, Object?>{
        'mode': 'update',
        'memoryId': before.memoryId,
        'versionAfter': updated?.version ?? before.version + 1,
        'beforeContent': before.content,
        'beforeValidTo': before.validTo?.millisecondsSinceEpoch,
        'beforeStatus': before.status,
        'beforeSensitive': before.sensitive,
        'beforeAttrs': before.attrs,
        'beforeObservedAt': before.observedAt.millisecondsSinceEpoch,
        'addedSources': sourceDiff.addedSources,
        'replacedSources': sourceDiff.replacedSources,
      },
    );
  }

  @override
  Future<void> undo(
    ProviderContainer container,
    Map<String, Object?> data, {
    bool force = false,
  }) async {
    final db = container.read(appDatabaseProvider);
    final mode = data['mode'] as String?;
    if (mode == 'proposal') {
      final id = data['proposalId'] as String?;
      final expected = data['version'] as int?;
      if (id == null) return;
      final current = await db.getAiMemory(id);
      if (current != null &&
          !force &&
          expected != null &&
          current.version != expected) {
        throw const AiUndoConflict();
      }
      if (current != null) await db.purgeAiMemoryNow(id);
      return;
    }
    if (mode == 'supersede') {
      final oldId = data['oldMemoryId'] as String?;
      final newId = data['newMemoryId'] as String?;
      final expectedOld = data['oldVersionAfter'] as int?;
      final expectedNew = data['newVersionAfter'] as int?;
      if (!force) {
        if (oldId != null && expectedOld != null) {
          final currentOld = await db.getAiMemory(oldId);
          if (currentOld != null && currentOld.version != expectedOld) {
            throw const AiUndoConflict();
          }
        }
        if (newId != null && expectedNew != null) {
          final currentNew = await db.getAiMemory(newId);
          if (currentNew != null && currentNew.version != expectedNew) {
            throw const AiUndoConflict();
          }
        }
      }
      if (oldId != null) {
        final vtMs = data['oldValidTo'] as int?;
        await db.updateAiMemory(
          oldId,
          status: data['oldStatus'] as String? ?? AiMemoryStatus.active.wire,
          validTo: vtMs == null
              ? null
              : DateTime.fromMillisecondsSinceEpoch(vtMs),
          supersededBy: null,
          pinned: data['oldPinned'] == true,
          logOp: AiMemoryLogOp.restore.wire,
          actorKind: AiMemoryActorKind.user.wire,
        );
      }
      if (newId != null) await db.purgeAiMemoryNow(newId);
      return;
    }

    final id = data['memoryId'] as String?;
    if (id == null) return;
    final expected = data['versionAfter'] as int?;
    final vtMs = data['beforeValidTo'] as int?;
    final obsMs = data['beforeObservedAt'] as int?;
    List<Map<String, Object?>> decodeSources(Object? raw) => raw is List
        ? <Map<String, Object?>>[
            for (final item in raw)
              if (item is Map) item.cast<String, Object?>(),
          ]
        : const <Map<String, Object?>>[];
    try {
      await db.undoUpdateAiMemory(
        memoryId: id,
        beforeContent: data['beforeContent'] as String?,
        beforeValidTo: vtMs == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(vtMs),
        beforeStatus: data['beforeStatus'] as String?,
        beforeSensitive: data['beforeSensitive'] is bool
            ? data['beforeSensitive'] as bool
            : null,
        beforeAttrs: data['beforeAttrs'] as String?,
        beforeObservedAt: obsMs == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(obsMs),
        addedSources: decodeSources(data['addedSources']),
        replacedSources: decodeSources(data['replacedSources']),
        expectedVersion: expected,
        force: force,
      );
    } on AiMemoryVersionConflictException {
      throw const AiUndoConflict();
    }
  }
}

class ForgetMemoryTool extends AiTool {
  const ForgetMemoryTool();

  @override
  String get name => 'forget_memory';

  @override
  AiToolGroup get group => AiToolGroup.memory;

  @override
  AiToolEffect get effect => AiToolEffect.destructive;

  @override
  bool get usesMemoryWritePermission => true;

  @override
  String get description =>
      'Forget memories the user asks you to forget. The user will be asked to confirm.';

  @override
  AiObjectSchema get schema => const AiObjectSchema(
    properties: <String, AiSchema>{
      'memories': AiArraySchema(
        items: AiStringSchema(maxLength: 64),
        maxItems: 20,
        description: 'Refs like M3.',
      ),
    },
    required: <String>['memories'],
  );

  @override
  bool isAvailable(AiToolEnv env) => env.memoryWritesEnabled;

  @override
  String label(AppLocalizations l10n, Map<String, Object?> args) =>
      l10n.aiToolForgetMemory;

  @override
  String? argLabel(AppLocalizations l10n, String key) => switch (key) {
    'memories' => l10n.aiToolArgMemory,
    _ => null,
  };

  @override
  Future<AiToolPreview?> preview(
    AiToolContext context,
    Map<String, Object?> args,
  ) async {
    final rawRefs = (args['memories'] as List<Object?>).cast<String>();
    final lines = <String>[];
    for (final raw in rawRefs) {
      final id = context.memoryRefs.memoryIdOf(raw);
      if (id == null) continue;
      final row = await context.database.getAiMemory(id);
      if (row != null) lines.add(row.content);
    }
    if (lines.isEmpty) return null;
    return AiToolPreview(
      title: context.l10n.aiToolForgetMemoryConfirm,
      lines: lines,
    );
  }

  @override
  Future<AiToolOutcome> run(
    AiToolContext context,
    Map<String, Object?> args,
  ) async {
    final db = context.database;
    final rawRefs = (args['memories'] as List<Object?>).cast<String>();
    if (rawRefs.isEmpty) {
      throw const AiToolFailure('Provide at least one memory ref to forget.');
    }

    final resolved = <AiMemoryRow>[];
    for (final raw in rawRefs) {
      final id = context.memoryRefs.memoryIdOf(raw);
      if (id == null) {
        throw AiToolFailure('Memory reference "$raw" was not found.');
      }
      final row = await db.getAiMemory(id);
      if (row == null) {
        throw AiToolFailure('Memory "$raw" does not exist.');
      }
      if (!resolved.any((r) => r.memoryId == row.memoryId)) {
        resolved.add(row);
      }
    }

    final undoItems = <Map<String, Object?>>[];
    final subjects = <AiToolSubject>[];
    var forgottenCount = 0;
    var proposedCount = 0;
    for (final row in resolved) {
      // P5：用户亲手写的记忆不能被 AI 直接删除，改为生成待确认删除提议。
      if (row.origin == AiMemoryOrigin.userWritten.wire) {
        final proposalAttrs = AiMemoryAttrs(
          conflictMemoryId: row.memoryId,
          proposedForget: true,
        );
        final proposalId = await db.createAiMemory(
          kind: row.kind,
          entityId: row.entityId,
          content: row.content,
          attrsJson: jsonEncode(proposalAttrs.toJson()),
          origin: AiMemoryOrigin.chatInferred.wire,
          status: AiMemoryStatus.pending.wire,
          validFrom: row.validFrom,
          validTo: row.validTo,
          observedAt: context.now,
          sensitive: row.sensitive,
          sources: <AiMemorySourceInput>[
            AiMemorySourceInput(
              sourceKind: AiMemorySourceKind.message.wire,
              sourceId:
                  context.currentUserMessageId ?? context.conversationId ?? '',
              createdAt: context.now,
            ),
          ],
          actorKind: AiMemoryActorKind.agent.wire,
          actorId: context.currentUserMessageId ?? '',
          now: context.now,
        );
        final created = (await db.getAiMemory(proposalId))!;
        subjects.add(
          AiToolSubject.memory(row.memoryId, row.content, input: true),
        );
        subjects.add(AiToolSubject.memory(proposalId, row.content));
        undoItems.add(<String, Object?>{
          'mode': 'proposal',
          'proposalId': proposalId,
          'version': created.version,
        });
        proposedCount += 1;
        continue;
      }

      final updated = await db.updateAiMemory(
        row.memoryId,
        status: AiMemoryStatus.deleted.wire,
        logOp: AiMemoryLogOp.delete.wire,
        actorKind: AiMemoryActorKind.agent.wire,
        actorId: context.currentUserMessageId ?? '',
        now: context.now,
      );
      subjects.add(AiToolSubject.memory(row.memoryId, row.content));
      undoItems.add(<String, Object?>{
        'mode': 'delete',
        'memoryId': row.memoryId,
        'beforeStatus': row.status,
        'versionAfter': updated?.version ?? row.version + 1,
      });
      forgottenCount += 1;
    }

    return AiToolOutcome(
      data: <String, Object?>{
        'forgotten': forgottenCount,
        if (proposedCount > 0) 'pending_proposals': proposedCount,
        if (proposedCount > 0)
          'note':
              'User-written memories were not deleted directly; pending deletion proposals were created for approval.',
      },
      summary: proposedCount > 0 && forgottenCount == 0
          ? context.l10n.aiToolMemoryProposalHint
          : resolved.map((r) => r.content).take(2).join(' · '),
      subjects: subjects,
      undo: <String, Object?>{'items': undoItems},
    );
  }

  @override
  Future<void> undo(
    ProviderContainer container,
    Map<String, Object?> data, {
    bool force = false,
  }) async {
    final db = container.read(appDatabaseProvider);
    final rawItems = data['items'];
    if (rawItems is! List) return;
    final items = <Map<String, Object?>>[
      for (final item in rawItems)
        if (item is Map) item.cast<String, Object?>(),
    ];

    // 先全部校验版本冲突，再执行写回，避免半途报错留下部分撤销状态。
    if (!force) {
      for (final item in items) {
        if (item['mode'] == 'proposal') {
          final id = item['proposalId'] as String?;
          final expected = item['version'] as int?;
          if (id != null && expected != null) {
            final current = await db.getAiMemory(id);
            if (current != null && current.version != expected) {
              throw const AiUndoConflict();
            }
          }
        } else {
          final id = item['memoryId'] as String?;
          final expected = item['versionAfter'] as int?;
          if (id != null && expected != null) {
            final current = await db.getAiMemory(id);
            if (current != null && current.version != expected) {
              throw const AiUndoConflict();
            }
          }
        }
      }
    }

    for (final item in items) {
      if (item['mode'] == 'proposal') {
        final id = item['proposalId'] as String?;
        if (id != null) await db.purgeAiMemoryNow(id);
        continue;
      }
      final id = item['memoryId'] as String?;
      if (id == null) continue;
      await db.updateAiMemory(
        id,
        status: item['beforeStatus'] as String? ?? AiMemoryStatus.active.wire,
        deletedAt: null,
        logOp: AiMemoryLogOp.restore.wire,
        actorKind: AiMemoryActorKind.user.wire,
      );
    }
  }
}

class _ResolvedToolEvidence {
  const _ResolvedToolEvidence({
    required this.origin,
    required this.sources,
    this.downgradeNote,
  });

  final AiMemoryOrigin origin;
  final List<AiMemorySourceInput> sources;
  final String? downgradeNote;
}

/// 统一校验证据引用、日记隐私可用性与用户原话重合度，产出真实来源权威。
Future<_ResolvedToolEvidence> _resolveMemoryToolEvidence({
  required AiToolContext context,
  required List<String> rawEvidence,
  required String contentForSupport,
  required AiMemoryKind kind,
  required bool injectionSuspected,
  bool allowEndedCue = false,
}) async {
  final db = context.database;
  var claimsUser = false;
  final diaryIds = <String>[];
  for (final raw in rawEvidence) {
    final token = raw.trim();
    if (token.toLowerCase() == 'user') {
      claimsUser = true;
      continue;
    }
    final diaryId = context.citations.diaryIdOf(token);
    if (diaryId == null) {
      throw AiToolFailure(
        'Unknown diary reference "$token" in evidence. Only refs seen in this conversation can be cited.',
      );
    }
    if (!diaryIds.contains(diaryId)) diaryIds.add(diaryId);
  }

  if (diaryIds.isNotEmpty) {
    final privacy = context.prefs.privacy;
    final allowed = await db.filterAvailableAiDiaryIds(
      diaryIds,
      excludedNotebookIds: privacy.excludedNotebookIds,
      excludedTagNames: privacy.excludedTagNames,
      now: context.now,
    );
    for (final dId in diaryIds) {
      if (!allowed.contains(dId)) {
        throw const AiToolFailure(
          'Private, trashed, sealed, or excluded diaries cannot be saved as memory sources.',
        );
      }
    }
  }

  AiMemoryOrigin origin;
  String? downgradeNote;
  if (claimsUser) {
    if (context.recentUserMessages.isEmpty) {
      throw const AiToolFailure(
        'No user messages found in this conversation to support evidence "user".',
      );
    }
    final support = userMessageSupportScore(
      contentForSupport,
      context.recentUserMessages,
    );
    final endedCueMatch =
        allowEndedCue &&
        _endedFactCue.hasMatch(context.recentUserMessages.join(' '));
    // 严格校验用户原话与候选内容的重合度，不把单纯“记住”请求措辞当作内容证据。
    if (support >= 0.25 || endedCueMatch) {
      origin = AiMemoryOrigin.userSaid;
    } else if (kind == AiMemoryKind.preference) {
      throw const AiToolFailure(
        'Preference memories require the user to explicitly state the preference in this conversation.',
      );
    } else {
      origin = AiMemoryOrigin.chatInferred;
      downgradeNote =
          'Downgraded origin to chat_inferred due to low direct overlap with recent user messages.';
    }
  } else if (diaryIds.isNotEmpty) {
    origin = AiMemoryOrigin.diaryInferred;
  } else {
    throw const AiToolFailure('No valid evidence provided.');
  }

  if (injectionSuspected && kind == AiMemoryKind.preference) {
    throw const AiToolFailure(
      'Instruction-like text cannot be saved as a preference memory.',
    );
  }
  if (!origin.canWriteKind(kind)) {
    throw AiToolFailure(
      'Origin "${origin.wire}" is not allowed to write memory kind "${kind.wire}".',
    );
  }

  final rawQuote = claimsUser
      ? _quoteFromRecent(context.recentUserMessages)
      : null;
  final safeQuote =
      rawQuote != null &&
          !inspectAiMemorySafety(rawQuote, enforceAiGuards: true).isHardBlocked
      ? rawQuote
      : null;

  final sources = <AiMemorySourceInput>[
    if (claimsUser && context.currentUserMessageId != null)
      AiMemorySourceInput(
        sourceKind: AiMemorySourceKind.message.wire,
        sourceId: context.currentUserMessageId!,
        quote: safeQuote,
        createdAt: context.now,
      ),
    for (final dId in diaryIds)
      AiMemorySourceInput(
        sourceKind: AiMemorySourceKind.diary.wire,
        sourceId: dId,
        createdAt: context.now,
      ),
  ];
  if (sources.isEmpty) {
    sources.add(
      AiMemorySourceInput(
        sourceKind: AiMemorySourceKind.message.wire,
        sourceId: context.conversationId ?? 'chat',
        quote: safeQuote,
        createdAt: context.now,
      ),
    );
  }

  return _ResolvedToolEvidence(
    origin: origin,
    sources: sources,
    downgradeNote: downgradeNote,
  );
}

final RegExp _endedFactCue = RegExp(
  r'(结束|离职|毕业|搬走|分手|停了|不再|已经没|finished|ended|quit|left|stopped|no\s+longer)',
  caseSensitive: false,
);

String? _quoteFromRecent(List<String> messages) {
  if (messages.isEmpty) return null;
  final text = messages.last.trim().replaceAll(RegExp(r'\s+'), ' ');
  if (text.isEmpty) return null;
  return text.length <= kAiMemoryMaxQuoteLength
      ? text
      : text.substring(0, kAiMemoryMaxQuoteLength);
}

String _ymd(DateTime dt) =>
    '${dt.year.toString().padLeft(4, '0')}-'
    '${dt.month.toString().padLeft(2, '0')}-'
    '${dt.day.toString().padLeft(2, '0')}';
