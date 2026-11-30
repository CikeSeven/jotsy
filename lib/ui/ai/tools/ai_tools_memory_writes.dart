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
import '../models/ai_tool_subject.dart';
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
    final content = safety.sanitizedContent;
    if (content.isEmpty) {
      throw const AiToolFailure('Memory content is empty after sanitization.');
    }
    if (TextStats.countWords(content) > kAiMemoryMaxContentLength) {
      throw const AiToolFailure(
        'Memory content exceeds 200 words. Shorten it to one concise sentence.',
      );
    }

    // 2. 运行时来源绑定判定（§8.2）：不信任模型自报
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

    // 核对日记来源当前仍对 AI 可用（私密/回收站/排除项一律拒绝）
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
        content,
        context.recentUserMessages,
      );
      final userTextJoined = context.recentUserMessages.join(' ');
      final explicitRemember = _explicitUserPreferenceCue.hasMatch(
        userTextJoined,
      );
      if (support >= 0.25 || explicitRemember) {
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

    if (safety.injectionSuspected && kind == AiMemoryKind.preference) {
      throw const AiToolFailure(
        'Instruction-like text cannot be saved as a preference memory.',
      );
    }
    if (!origin.canWriteKind(kind)) {
      throw AiToolFailure(
        'Origin "${origin.wire}" is not allowed to write memory kind "${kind.wire}".',
      );
    }

    // 软敏感话题开关检查（§6.4）
    if (safety.isSensitive &&
        !context.prefs.memory.sensitiveTopics &&
        origin.isInferred) {
      throw const AiToolFailure(
        'Sensitive topics are disabled in Memory settings; inferred sensitive memory was not saved.',
      );
    }

    // 3. 构造来源行
    final sources = <AiMemorySourceInput>[
      if (claimsUser && context.currentUserMessageId != null)
        AiMemorySourceInput(
          sourceKind: AiMemorySourceKind.message.wire,
          sourceId: context.currentUserMessageId!,
          quote: _quoteFromRecent(context.recentUserMessages),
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
          createdAt: context.now,
        ),
      );
    }

    // 4. 本地去重：检查是否存在等价活跃记忆
    final existing = await db.getAllAiMemories(
      statuses: <String>[
        AiMemoryStatus.active.wire,
        AiMemoryStatus.pending.wire,
      ],
    );
    for (final item in existing) {
      if (item.kind == kind.wire &&
          memoryTextSimilarity(item.content, content) >= 0.88) {
        await db.reinforceAiMemorySource(
          memoryId: item.memoryId,
          sources: sources,
          observedAt: context.now,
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
    final memoryId = data['memoryId'] as String?;
    if (memoryId == null || memoryId.isEmpty) return;
    final expectedVersion = data['version'] as int?;
    final db = container.read(appDatabaseProvider);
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

    String? nextContent;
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
      if (TextStats.countWords(safety.sanitizedContent) >
          kAiMemoryMaxContentLength) {
        throw const AiToolFailure('Updated content exceeds 200 words.');
      }
      nextContent = safety.sanitizedContent;
    }

    final effectiveValidTo =
        validToParsed?.date ?? (ended ? context.now : null);

    // P5：用户手写的记忆不能被 AI 直接改写，生成一条待确认提议。
    if (before.origin == AiMemoryOrigin.userWritten.wire) {
      final proposalAttrs = AiMemoryAttrs(
        conflictMemoryId: before.memoryId,
        proposedContent: nextContent ?? before.content,
        proposedValidTo: effectiveValidTo != null
            ? _ymd(effectiveValidTo)
            : null,
      );
      final proposalId = await db.createAiMemory(
        kind: before.kind,
        entityId: before.entityId,
        content: nextContent ?? before.content,
        attrsJson: jsonEncode(proposalAttrs.toJson()),
        origin: AiMemoryOrigin.chatInferred.wire,
        status: AiMemoryStatus.pending.wire,
        validFrom: before.validFrom,
        validTo: effectiveValidTo,
        observedAt: context.now,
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
      return AiToolOutcome(
        data: <String, Object?>{
          'status': 'pending_proposal',
          'ref': rawRef,
          'note':
              'This memory was written by the user; a pending suggestion was created for user approval.',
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
        attrsJson: before.attrs,
        origin: AiMemoryOrigin.userSaid.wire,
        validFrom: effectiveValidTo ?? context.now,
        observedAt: context.now,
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
      final afterOld = (await db.getAiMemory(before.memoryId))!;
      final afterNew = (await db.getAiMemory(newId))!;
      final newRef = context.memoryRefs.refForRow(afterNew);
      return AiToolOutcome(
        data: <String, Object?>{
          'status': 'superseded',
          'old_ref': rawRef,
          'new_ref': newRef,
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
          'oldStatus': before.status,
          'oldValidTo': before.validTo?.millisecondsSinceEpoch,
          'oldPinned': before.pinned,
        },
      );
    }

    final updated = await db.updateAiMemory(
      before.memoryId,
      content: nextContent,
      validTo: effectiveValidTo ?? before.validTo,
      observedAt: context.now,
      actorKind: AiMemoryActorKind.agent.wire,
      actorId: context.currentUserMessageId ?? '',
      now: context.now,
    );
    return AiToolOutcome(
      data: <String, Object?>{
        'status': 'updated',
        'ref': rawRef,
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
      if (id != null) await db.purgeAiMemoryNow(id);
      return;
    }
    if (mode == 'supersede') {
      final oldId = data['oldMemoryId'] as String?;
      final newId = data['newMemoryId'] as String?;
      final expected = data['oldVersionAfter'] as int?;
      if (oldId != null) {
        final current = await db.getAiMemory(oldId);
        if (current != null &&
            !force &&
            expected != null &&
            current.version != expected) {
          throw const AiUndoConflict();
        }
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
    final current = await db.getAiMemory(id);
    if (current != null &&
        !force &&
        expected != null &&
        current.version != expected) {
      throw const AiUndoConflict();
    }
    final vtMs = data['beforeValidTo'] as int?;
    await db.updateAiMemory(
      id,
      content: data['beforeContent'] as String?,
      validTo: vtMs == null ? null : DateTime.fromMillisecondsSinceEpoch(vtMs),
      status: data['beforeStatus'] as String?,
      logOp: AiMemoryLogOp.restore.wire,
      actorKind: AiMemoryActorKind.user.wire,
    );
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
    for (final row in resolved) {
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
        'memoryId': row.memoryId,
        'beforeStatus': row.status,
        'versionAfter': updated?.version ?? row.version + 1,
      });
    }

    return AiToolOutcome(
      data: <String, Object?>{'forgotten': resolved.length},
      summary: resolved.map((r) => r.content).take(2).join(' · '),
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
    for (final item in rawItems) {
      if (item is! Map) continue;
      final id = item['memoryId'] as String?;
      if (id == null) continue;
      final expected = item['versionAfter'] as int?;
      final current = await db.getAiMemory(id);
      if (current != null &&
          !force &&
          expected != null &&
          current.version != expected) {
        throw const AiUndoConflict();
      }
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

final RegExp _explicitUserPreferenceCue = RegExp(
  r'(记住|请记住|叫我|称呼我|别说教|不要说教|以后.{0,8}(?:用|别|不要|请)|remember\s+that|call\s+me|from\s+now\s+on)',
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
