part of 'app_database.dart';

/// AI 记忆来源级联清理与可用性重算（库里不开外键，同一事务手动清理，§5.2）。
///
/// 覆盖全部影响来源可用性的路径：
/// 1. 彻底删除日记：删来源行（连同摘句）；无其他来源的推断类记忆转 `deleted`；
///    `user_*` / `imported` 来源的保留；
/// 2. 软删除、恢复、私密变更、进出私密本、时间胶囊封存/解封、AI 隐私排除变更：
///    全部来源不可用时记忆置 `suspended`，恢复可用时恢复为 `active`；
/// 3. 删除 AI 对话 / 消息（按决策 D7）：删除对应 `message` 来源行，记忆本身始终保留；
/// 4. 覆盖恢复后：丢弃指向本机不存在日记的来源并按“彻底删除日记”规则级联重算。
mixin _AppDatabaseAiMemoryCascadeOps
    on _$AppDatabase, _AppDatabaseAiMemoryOps, _AppDatabaseAiContextOps {
  /// 在彻底删除日记的同一事务内调用：清理该日记对应的来源并级联推断类记忆。
  Future<void> _cascadeHardDeleteDiaryMemories(
    String diaryId, {
    DateTime? now,
  }) async {
    final time = now ?? DateTime.now();
    final affectedSources =
        await (select(aiMemorySources)..where(
              (t) =>
                  t.sourceKind.equals(AiMemorySourceKind.diary.wire) &
                  t.sourceId.equals(diaryId),
            ))
            .get();
    if (affectedSources.isEmpty) return;

    await (delete(aiMemorySources)..where(
          (t) =>
              t.sourceKind.equals(AiMemorySourceKind.diary.wire) &
              t.sourceId.equals(diaryId),
        ))
        .go();

    final targetIds = affectedSources.map((s) => s.memoryId).toSet();
    for (final targetId in targetIds) {
      final remaining = await getAiMemorySources(targetId);
      if (remaining.isNotEmpty) continue;
      final mem = await getAiMemory(targetId);
      if (mem != null &&
          mem.status != AiMemoryStatus.deleted.wire &&
          _isInferredOrigin(mem.origin)) {
        await updateAiMemory(
          mem.memoryId,
          status: AiMemoryStatus.deleted.wire,
          logOp: AiMemoryLogOp.delete.wire,
          actorKind: AiMemoryActorKind.system.wire,
          actorId: 'hard_delete_diary:$diaryId',
          now: time,
        );
      }
      final entity = await (select(
        aiMemoryEntities,
      )..where((t) => t.entityId.equals(targetId))).getSingleOrNull();
      if (entity != null &&
          entity.status != AiMemoryStatus.deleted.wire &&
          _isInferredOrigin(entity.origin)) {
        await (update(
          aiMemoryEntities,
        )..where((t) => t.entityId.equals(entity.entityId))).write(
          AiMemoryEntitiesCompanion(
            status: Value(AiMemoryStatus.deleted.wire),
            deletedAt: Value(time),
            updatedAt: Value(time),
            version: Value(entity.version + 1),
          ),
        );
      }
    }
  }

  /// 在删除对话或消息的同一事务内调用（按决策 D7：只清来源行，记忆本身始终保留）。
  Future<void> _cascadeDeleteMessagesMemories(
    Iterable<String> messageIds,
  ) async {
    final ids = messageIds.toSet().toList(growable: false);
    if (ids.isEmpty) return;
    for (final chunk in _chunked(ids)) {
      await (delete(aiMemorySources)..where(
            (t) =>
                t.sourceKind.equals(AiMemorySourceKind.message.wire) &
                t.sourceId.isIn(chunk),
          ))
          .go();
    }
  }

  /// 统一重算记忆来源的可用性（`active` ↔ `suspended`）。
  ///
  /// - [diaryIds] 为 null 时扫描全部带 `diary` 来源的记忆与实体；非空时只检查
  ///   引用了这些日记的记录；
  /// - [cleanupMissingDiaries] 为 true 时（覆盖恢复后调用），先清除指向本机
  ///   不存在日记的来源并级联删除无源推断类记忆；
  /// - 可用性判定严格与 `getAiContextDiaries` 一致：排除回收站、未解封胶囊、
  ///   私密日记、AI 隐私排除的日记本（含子孙）与排除的标签。
  Future<void> revalidateAiMemorySources({
    Iterable<String>? diaryIds,
    Set<String> excludedNotebookIds = const <String>{},
    Set<String> excludedTagNames = const <String>{},
    bool cleanupMissingDiaries = false,
    DateTime? now,
  }) async {
    final time = now ?? DateTime.now();

    // 查出需要检查的目标 memoryId / entityId 集合。
    final targetIds = <String>{};
    if (diaryIds != null) {
      final list = diaryIds.toSet().toList(growable: false);
      if (list.isEmpty) return;
      for (final chunk in _chunked(list)) {
        final rows =
            await (select(aiMemorySources)..where(
                  (t) =>
                      t.sourceKind.equals(AiMemorySourceKind.diary.wire) &
                      t.sourceId.isIn(chunk),
                ))
                .get();
        for (final r in rows) {
          targetIds.add(r.memoryId);
        }
      }
    } else {
      final rows =
          await (select(aiMemorySources)..where(
                (t) => t.sourceKind.equals(AiMemorySourceKind.diary.wire),
              ))
              .get();
      for (final r in rows) {
        targetIds.add(r.memoryId);
      }
      // 也扫描当前已处于 suspended 的记忆（防止全部来源已清空但状态残留）。
      final suspendedMems = await (select(
        aiMemories,
      )..where((t) => t.status.equals(AiMemoryStatus.suspended.wire))).get();
      for (final m in suspendedMems) {
        targetIds.add(m.memoryId);
      }
    }

    if (targetIds.isEmpty) return;

    // 只按受影响目标实际引用的日记业务 id 查询可见性，绝不加载全库日记正文。
    final sourcesByTarget = await getAiMemorySourcesMap(targetIds);
    final referencedDiaryIds = <String>{
      for (final list in sourcesByTarget.values)
        for (final s in list)
          if (s.sourceKind == AiMemorySourceKind.diary.wire) s.sourceId,
    };

    final availableIds = referencedDiaryIds.isEmpty
        ? const <String>{}
        : await filterAvailableAiDiaryIds(
            referencedDiaryIds,
            excludedNotebookIds: excludedNotebookIds,
            excludedTagNames: excludedTagNames,
            now: time,
          );

    Set<String>? existingDiaryIds;
    if (cleanupMissingDiaries) {
      existingDiaryIds = <String>{};
      if (referencedDiaryIds.isNotEmpty) {
        for (final chunk in _chunked(
          referencedDiaryIds.toList(growable: false),
        )) {
          final rows =
              await (selectOnly(diaries)
                    ..addColumns(<Expression<Object>>[diaries.diaryId])
                    ..where(diaries.diaryId.isIn(chunk)))
                  .get();
          for (final r in rows) {
            if (r.read(diaries.diaryId) case final id?) {
              existingDiaryIds.add(id);
            }
          }
        }
      }
    }

    await transaction(() async {
      for (final targetId in targetIds) {
        var sources = sourcesByTarget[targetId] ?? const <AiMemorySourceRow>[];

        if (cleanupMissingDiaries && existingDiaryIds != null) {
          final missing = <String>[
            for (final s in sources)
              if (s.sourceKind == AiMemorySourceKind.diary.wire &&
                  !existingDiaryIds.contains(s.sourceId))
                s.sourceId,
          ];
          if (missing.isNotEmpty) {
            for (final missingId in missing) {
              await (delete(aiMemorySources)..where(
                    (t) =>
                        t.memoryId.equals(targetId) &
                        t.sourceKind.equals(AiMemorySourceKind.diary.wire) &
                        t.sourceId.equals(missingId),
                  ))
                  .go();
            }
            sources = await getAiMemorySources(targetId);
            if (sources.isEmpty) {
              final mem = await getAiMemory(targetId);
              if (mem != null &&
                  mem.status != AiMemoryStatus.deleted.wire &&
                  _isInferredOrigin(mem.origin)) {
                await updateAiMemory(
                  mem.memoryId,
                  status: AiMemoryStatus.deleted.wire,
                  logOp: AiMemoryLogOp.delete.wire,
                  actorKind: AiMemoryActorKind.system.wire,
                  actorId: 'restore_missing_diary',
                  now: time,
                );
                continue;
              }
              final ent = await (select(
                aiMemoryEntities,
              )..where((t) => t.entityId.equals(targetId))).getSingleOrNull();
              if (ent != null &&
                  ent.status != AiMemoryStatus.deleted.wire &&
                  _isInferredOrigin(ent.origin)) {
                await (update(
                  aiMemoryEntities,
                )..where((t) => t.entityId.equals(ent.entityId))).write(
                  AiMemoryEntitiesCompanion(
                    status: Value(AiMemoryStatus.deleted.wire),
                    deletedAt: Value(time),
                    updatedAt: Value(time),
                    version: Value(ent.version + 1),
                  ),
                );
                continue;
              }
            }
          }
        }

        final hasDiarySource = sources.any(
          (s) => s.sourceKind == AiMemorySourceKind.diary.wire,
        );
        final hasNonDiarySource = sources.any(
          (s) => s.sourceKind != AiMemorySourceKind.diary.wire,
        );
        final hasAvailableDiary = sources.any(
          (s) =>
              s.sourceKind == AiMemorySourceKind.diary.wire &&
              availableIds.contains(s.sourceId),
        );
        final isAvailable =
            !hasDiarySource || hasNonDiarySource || hasAvailableDiary;

        final mem = await getAiMemory(targetId);
        if (mem != null) {
          if (!isAvailable && mem.status == AiMemoryStatus.active.wire) {
            await updateAiMemory(
              mem.memoryId,
              status: AiMemoryStatus.suspended.wire,
              logOp: AiMemoryLogOp.suspend.wire,
              actorKind: AiMemoryActorKind.system.wire,
              actorId: 'revalidate_sources',
              preserveUpdatedAt: true,
              now: time,
            );
          } else if (isAvailable &&
              mem.status == AiMemoryStatus.suspended.wire) {
            await updateAiMemory(
              mem.memoryId,
              status: AiMemoryStatus.active.wire,
              logOp: AiMemoryLogOp.resume.wire,
              actorKind: AiMemoryActorKind.system.wire,
              actorId: 'revalidate_sources',
              preserveUpdatedAt: true,
              now: time,
            );
          }
        }

        final entity = await (select(
          aiMemoryEntities,
        )..where((t) => t.entityId.equals(targetId))).getSingleOrNull();
        if (entity != null) {
          if (!isAvailable && entity.status == AiMemoryStatus.active.wire) {
            await (update(
              aiMemoryEntities,
            )..where((t) => t.entityId.equals(entity.entityId))).write(
              AiMemoryEntitiesCompanion(
                status: Value(AiMemoryStatus.suspended.wire),
                version: Value(entity.version + 1),
              ),
            );
          } else if (isAvailable &&
              entity.status == AiMemoryStatus.suspended.wire) {
            await (update(
              aiMemoryEntities,
            )..where((t) => t.entityId.equals(entity.entityId))).write(
              AiMemoryEntitiesCompanion(
                status: Value(AiMemoryStatus.active.wire),
                version: Value(entity.version + 1),
              ),
            );
          }
        }
      }
    });
  }

  /// 查询一组日记业务 id 中，哪些当前对 AI 可用（供 `recall_memories`、快照复核与级联重算）。
  ///
  /// 在 SQL 内限定 `diary_id IN (...)` 并只投影轻量列，不读取全库正文。
  Future<Set<String>> filterAvailableAiDiaryIds(
    Iterable<String> diaryIds, {
    Set<String> excludedNotebookIds = const <String>{},
    Set<String> excludedTagNames = const <String>{},
    DateTime? now,
  }) async {
    final headers = await getAvailableAiDiaryHeadersByIds(
      diaryIds,
      excludedNotebookIds: excludedNotebookIds,
      excludedTagNames: excludedTagNames,
      now: now,
    );
    return headers.keys.toSet();
  }
}

bool _isInferredOrigin(String origin) {
  final parsed = AiMemoryOrigin.fromWire(origin);
  return parsed != null && parsed.isInferred;
}
