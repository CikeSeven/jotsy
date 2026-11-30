part of 'app_database.dart';

/// 一条记忆连同其全部来源。
class AiMemoryWithSources {
  const AiMemoryWithSources({required this.memory, required this.sources});

  final AiMemoryRow memory;
  final List<AiMemorySourceRow> sources;
}

/// 写入来源的入参。
class AiMemorySourceInput {
  const AiMemorySourceInput({
    required this.sourceKind,
    required this.sourceId,
    this.quote,
    this.createdAt,
  });

  final String sourceKind;
  final String sourceId;
  final String? quote;
  final DateTime? createdAt;
}

/// 记忆乐观并发冲突异常（撤销或并发改写前检查 `version`）。
class AiMemoryVersionConflictException implements Exception {
  const AiMemoryVersionConflictException({
    required this.memoryId,
    required this.expectedVersion,
    required this.actualVersion,
  });

  final String memoryId;
  final int expectedVersion;
  final int actualVersion;

  @override
  String toString() =>
      'AiMemoryVersionConflictException($memoryId: expected v$expectedVersion, actual v$actualVersion)';
}

/// AI 记忆条目的读写、状态迁移、变更日志与整理运行记录。
mixin _AppDatabaseAiMemoryOps on _$AppDatabase {
  // ---------------------------------------------------------------- 查询

  Stream<List<AiMemoryRow>> watchAiMemories({
    String? status,
    List<String>? statuses,
    String? kind,
    String? entityId,
    bool includeDeleted = false,
  }) {
    final query = select(aiMemories);
    query.where((t) {
      Expression<bool> pred = const Constant<bool>(true);
      if (status != null) {
        pred = pred & t.status.equals(status);
      } else if (statuses != null && statuses.isNotEmpty) {
        pred = pred & t.status.isIn(statuses);
      } else if (!includeDeleted) {
        pred = pred & t.status.isNotValue(AiMemoryStatus.deleted.wire);
      }
      if (kind != null) {
        pred = pred & t.kind.equals(kind);
      }
      if (entityId != null) {
        pred = pred & t.entityId.equals(entityId);
      }
      return pred;
    });
    query.orderBy(<OrderClauseGenerator<$AiMemoriesTable>>[
      (t) => OrderingTerm.desc(t.pinned),
      (t) => OrderingTerm.desc(t.importance),
      (t) => OrderingTerm.desc(t.updatedAt),
      (t) => OrderingTerm.desc(t.id),
    ]);
    return query.watch();
  }

  Stream<AiMemoryRow?> watchAiMemory(String memoryId) {
    return (select(
      aiMemories,
    )..where((t) => t.memoryId.equals(memoryId))).watchSingleOrNull();
  }

  Future<AiMemoryRow?> getAiMemory(String memoryId) {
    return (select(
      aiMemories,
    )..where((t) => t.memoryId.equals(memoryId))).getSingleOrNull();
  }

  Future<List<AiMemoryRow>> getAiMemoriesByIds(
    Iterable<String> memoryIds,
  ) async {
    final ids = memoryIds.toSet().toList(growable: false);
    if (ids.isEmpty) return const <AiMemoryRow>[];
    final result = <AiMemoryRow>[];
    for (final chunk in _chunked(ids)) {
      final rows = await (select(
        aiMemories,
      )..where((t) => t.memoryId.isIn(chunk))).get();
      result.addAll(rows);
    }
    return result;
  }

  Future<List<AiMemoryRow>> getAllAiMemories({
    List<String>? statuses,
    bool includeDeleted = false,
  }) {
    final query = select(aiMemories);
    if (statuses != null && statuses.isNotEmpty) {
      query.where((t) => t.status.isIn(statuses));
    } else if (!includeDeleted) {
      query.where((t) => t.status.isNotValue(AiMemoryStatus.deleted.wire));
    }
    query.orderBy(<OrderClauseGenerator<$AiMemoriesTable>>[
      (t) => OrderingTerm.desc(t.pinned),
      (t) => OrderingTerm.desc(t.importance),
      (t) => OrderingTerm.desc(t.updatedAt),
      (t) => OrderingTerm.desc(t.id),
    ]);
    return query.get();
  }

  Stream<int> watchPendingAiMemoryCount() {
    return customSelect(
      "SELECT COUNT(*) AS n FROM ai_memories WHERE status = 'pending'",
      readsFrom: <ResultSetImplementation<HasResultSet, dynamic>>{aiMemories},
    ).watchSingle().map((r) => r.read<int>('n'));
  }

  Stream<int> watchActiveAiMemoryCount() {
    return customSelect(
      "SELECT COUNT(*) AS n FROM ai_memories WHERE status = 'active'",
      readsFrom: <ResultSetImplementation<HasResultSet, dynamic>>{aiMemories},
    ).watchSingle().map((r) => r.read<int>('n'));
  }

  Stream<List<AiMemorySourceRow>> watchAiMemorySources(String memoryId) {
    return (select(aiMemorySources)
          ..where((t) => t.memoryId.equals(memoryId))
          ..orderBy(<OrderClauseGenerator<$AiMemorySourcesTable>>[
            (t) => OrderingTerm.desc(t.createdAt),
          ]))
        .watch();
  }

  Future<List<AiMemorySourceRow>> getAiMemorySources(String memoryId) {
    return (select(aiMemorySources)
          ..where((t) => t.memoryId.equals(memoryId))
          ..orderBy(<OrderClauseGenerator<$AiMemorySourcesTable>>[
            (t) => OrderingTerm.desc(t.createdAt),
          ]))
        .get();
  }

  Future<Map<String, List<AiMemorySourceRow>>> getAiMemorySourcesMap(
    Iterable<String> memoryIds,
  ) async {
    final ids = memoryIds.toSet().toList(growable: false);
    if (ids.isEmpty) return const <String, List<AiMemorySourceRow>>{};
    final map = <String, List<AiMemorySourceRow>>{};
    for (final chunk in _chunked(ids)) {
      final rows =
          await (select(aiMemorySources)
                ..where((t) => t.memoryId.isIn(chunk))
                ..orderBy(<OrderClauseGenerator<$AiMemorySourcesTable>>[
                  (t) => OrderingTerm.desc(t.createdAt),
                ]))
              .get();
      for (final row in rows) {
        map.putIfAbsent(row.memoryId, () => <AiMemorySourceRow>[]).add(row);
      }
    }
    return map;
  }

  // ---------------------------------------------------------------- 写入

  /// 新建一条记忆并原子写入来源与变更日志，返回 `memoryId`。
  Future<String> createAiMemory({
    String? memoryId,
    required String kind,
    String? entityId,
    required String content,
    String attrsJson = '{}',
    required String origin,
    int? authority,
    double? confidence,
    int? importance,
    String status = 'active',
    DateTime? validFrom,
    DateTime? validTo,
    DateTime? observedAt,
    String? supersededBy,
    bool pinned = false,
    bool sensitive = false,
    required List<AiMemorySourceInput> sources,
    String actorKind = 'user',
    String actorId = '',
    DateTime? now,
  }) {
    final time = now ?? DateTime.now();
    final id = (memoryId != null && memoryId.trim().isNotEmpty)
        ? memoryId.trim()
        : _newBusinessUuid();
    final parsedOrigin = AiMemoryOrigin.fromWire(origin);
    final parsedKind = AiMemoryKind.fromWire(kind);
    final resolvedAuth = authority ?? parsedOrigin?.authority ?? 2;
    final resolvedImp = (importance ?? parsedKind?.defaultImportance ?? 3)
        .clamp(1, 5);
    final normalizedSources = sources.isEmpty
        ? <AiMemorySourceInput>[
            AiMemorySourceInput(
              sourceKind: AiMemorySourceKind.user.wire,
              sourceId: '',
              createdAt: time,
            ),
          ]
        : sources;

    return transaction(() async {
      await into(aiMemories).insert(
        AiMemoriesCompanion.insert(
          memoryId: id,
          kind: kind,
          entityId: Value(entityId),
          content: content.trim(),
          attrs: Value(attrsJson),
          origin: origin,
          authority: resolvedAuth,
          confidence: Value(confidence),
          importance: Value(resolvedImp),
          status: Value(status),
          validFrom: Value(validFrom),
          validTo: Value(validTo),
          observedAt: observedAt ?? time,
          supersededBy: Value(supersededBy),
          pinned: Value(pinned),
          sensitive: Value(sensitive),
          createdAt: time,
          updatedAt: time,
          deletedAt: Value(status == AiMemoryStatus.deleted.wire ? time : null),
          version: const Value(1),
        ),
      );
      for (final src in normalizedSources) {
        await into(aiMemorySources).insertOnConflictUpdate(
          AiMemorySourcesCompanion.insert(
            memoryId: id,
            sourceKind: src.sourceKind,
            sourceId: src.sourceId,
            quote: Value(_clipQuote(src.quote)),
            createdAt: src.createdAt ?? time,
          ),
        );
      }
      final created = await getAiMemory(id);
      if (created != null) {
        await _writeMemoryLog(
          targetId: id,
          targetKind: AiMemoryTargetKind.memory.wire,
          op: AiMemoryLogOp.add.wire,
          before: null,
          after: _memoryRowSnapshot(created),
          actorKind: actorKind,
          actorId: actorId,
          now: time,
        );
      }
      return id;
    });
  }

  /// 更新记忆字段（支持乐观并发 [expectedVersion] 校验）并记录变更日志。
  Future<AiMemoryRow?> updateAiMemory(
    String memoryId, {
    String? kind,
    Object? entityId = _aiMemUnset,
    String? content,
    String? attrsJson,
    String? origin,
    int? authority,
    Object? confidence = _aiMemUnset,
    int? importance,
    String? status,
    Object? validFrom = _aiMemUnset,
    Object? validTo = _aiMemUnset,
    DateTime? observedAt,
    Object? supersededBy = _aiMemUnset,
    bool? pinned,
    bool? sensitive,
    Object? deletedAt = _aiMemUnset,
    int? expectedVersion,
    String logOp = 'update',
    String actorKind = 'user',
    String actorId = '',
    List<AiMemorySourceInput> addSources = const <AiMemorySourceInput>[],
    DateTime? now,
  }) {
    final time = now ?? DateTime.now();
    return transaction(() async {
      final before = await getAiMemory(memoryId);
      if (before == null) return null;
      if (expectedVersion != null && before.version != expectedVersion) {
        throw AiMemoryVersionConflictException(
          memoryId: memoryId,
          expectedVersion: expectedVersion,
          actualVersion: before.version,
        );
      }
      final nextStatus = status ?? before.status;
      final Value<DateTime?> nextDeletedAt;
      if (!identical(deletedAt, _aiMemUnset)) {
        nextDeletedAt = Value(deletedAt as DateTime?);
      } else if (nextStatus == AiMemoryStatus.deleted.wire &&
          before.deletedAt == null) {
        nextDeletedAt = Value(time);
      } else if (nextStatus != AiMemoryStatus.deleted.wire &&
          before.deletedAt != null) {
        nextDeletedAt = const Value(null);
      } else {
        nextDeletedAt = const Value.absent();
      }

      await (update(
        aiMemories,
      )..where((t) => t.memoryId.equals(memoryId))).write(
        AiMemoriesCompanion(
          kind: kind == null ? const Value.absent() : Value(kind),
          entityId: identical(entityId, _aiMemUnset)
              ? const Value.absent()
              : Value(entityId as String?),
          content: content == null
              ? const Value.absent()
              : Value(content.trim()),
          attrs: attrsJson == null ? const Value.absent() : Value(attrsJson),
          origin: origin == null ? const Value.absent() : Value(origin),
          authority: authority == null
              ? const Value.absent()
              : Value(authority),
          confidence: identical(confidence, _aiMemUnset)
              ? const Value.absent()
              : Value(confidence as double?),
          importance: importance == null
              ? const Value.absent()
              : Value(importance.clamp(1, 5)),
          status: status == null ? const Value.absent() : Value(status),
          validFrom: identical(validFrom, _aiMemUnset)
              ? const Value.absent()
              : Value(validFrom as DateTime?),
          validTo: identical(validTo, _aiMemUnset)
              ? const Value.absent()
              : Value(validTo as DateTime?),
          observedAt: observedAt == null
              ? const Value.absent()
              : Value(observedAt),
          supersededBy: identical(supersededBy, _aiMemUnset)
              ? const Value.absent()
              : Value(supersededBy as String?),
          pinned: pinned == null ? const Value.absent() : Value(pinned),
          sensitive: sensitive == null
              ? const Value.absent()
              : Value(sensitive),
          updatedAt: Value(time),
          deletedAt: nextDeletedAt,
          version: Value(before.version + 1),
        ),
      );

      for (final src in addSources) {
        await into(aiMemorySources).insertOnConflictUpdate(
          AiMemorySourcesCompanion.insert(
            memoryId: memoryId,
            sourceKind: src.sourceKind,
            sourceId: src.sourceId,
            quote: Value(_clipQuote(src.quote)),
            createdAt: src.createdAt ?? time,
          ),
        );
      }

      final after = await getAiMemory(memoryId);
      if (after != null) {
        await _writeMemoryLog(
          targetId: memoryId,
          targetKind: AiMemoryTargetKind.memory.wire,
          op: logOp,
          before: _memoryRowSnapshot(before),
          after: _memoryRowSnapshot(after),
          actorKind: actorKind,
          actorId: actorId,
          now: time,
        );
      }
      return after;
    });
  }

  /// 事实变化取代旧条目（双时间轴）：旧条目写 `validTo` 与 `supersededBy`、
  /// 状态置 `superseded`，同一事务写入新条目并记两条日志。
  Future<String> supersedeAiMemory({
    required String oldMemoryId,
    required String kind,
    String? entityId,
    required String content,
    String attrsJson = '{}',
    required String origin,
    double? confidence,
    int? importance,
    String status = 'active',
    DateTime? validFrom,
    DateTime? validTo,
    DateTime? observedAt,
    bool pinned = false,
    bool sensitive = false,
    required List<AiMemorySourceInput> sources,
    String actorKind = 'agent',
    String actorId = '',
    DateTime? now,
  }) {
    final time = now ?? DateTime.now();
    final newId = _newBusinessUuid();
    return transaction(() async {
      final oldRow = await getAiMemory(oldMemoryId);
      await createAiMemory(
        memoryId: newId,
        kind: kind,
        entityId: entityId ?? oldRow?.entityId,
        content: content,
        attrsJson: attrsJson,
        origin: origin,
        confidence: confidence,
        importance: importance ?? oldRow?.importance,
        status: status,
        validFrom: validFrom ?? observedAt ?? time,
        validTo: validTo,
        observedAt: observedAt ?? time,
        pinned: pinned || (oldRow?.pinned ?? false),
        sensitive: sensitive,
        sources: sources,
        actorKind: actorKind,
        actorId: actorId,
        now: time,
      );
      if (oldRow != null) {
        await updateAiMemory(
          oldMemoryId,
          status: AiMemoryStatus.superseded.wire,
          validTo: validFrom ?? observedAt ?? time,
          supersededBy: newId,
          pinned: false,
          logOp: AiMemoryLogOp.supersede.wire,
          actorKind: actorKind,
          actorId: actorId,
          now: time,
        );
      }
      return newId;
    });
  }

  /// 为既有记忆补充来源并刷新 `observedAt` / 置信度（NOOP 裁决动作）。
  Future<void> reinforceAiMemorySource({
    required String memoryId,
    required List<AiMemorySourceInput> sources,
    DateTime? observedAt,
    double? confidence,
    DateTime? now,
  }) {
    final time = now ?? DateTime.now();
    return transaction(() async {
      final existing = await getAiMemory(memoryId);
      if (existing == null) return;
      for (final src in sources) {
        await into(aiMemorySources).insertOnConflictUpdate(
          AiMemorySourcesCompanion.insert(
            memoryId: memoryId,
            sourceKind: src.sourceKind,
            sourceId: src.sourceId,
            quote: Value(_clipQuote(src.quote)),
            createdAt: src.createdAt ?? time,
          ),
        );
      }
      final nextObs =
          observedAt != null && observedAt.isAfter(existing.observedAt)
          ? observedAt
          : existing.observedAt;
      await (update(
        aiMemories,
      )..where((t) => t.memoryId.equals(memoryId))).write(
        AiMemoriesCompanion(
          observedAt: Value(nextObs),
          confidence: confidence == null
              ? const Value.absent()
              : Value(confidence.clamp(0.0, 1.0)),
          updatedAt: Value(time),
        ),
      );
    });
  }

  /// 记录回答实际引用（`[Mn]` 出现在正文）：`useCount + 1`、`lastUsedAt = now`。
  /// 不刷新 `updatedAt`，避免仅仅因为回忆触发无意义的同步写冲突。
  Future<void> recordAiMemoryUsage(
    Iterable<String> memoryIds, {
    DateTime? now,
  }) async {
    final ids = memoryIds.toSet().toList(growable: false);
    if (ids.isEmpty) return;
    final time = now ?? DateTime.now();
    await transaction(() async {
      for (final id in ids) {
        await customUpdate(
          'UPDATE ai_memories SET use_count = use_count + 1, last_used_at = ? '
          'WHERE memory_id = ?',
          variables: <Variable<Object>>[
            Variable<DateTime>(time),
            Variable<String>(id),
          ],
          updates: <TableInfo<Table, Object?>>{aiMemories},
        );
      }
    });
  }

  // ---------------------------------------------------------------- 日志与撤销

  Stream<List<AiMemoryLogRow>> watchAiMemoryLogs({
    String? targetId,
    int limit = 100,
  }) {
    final query = select(aiMemoryLogs);
    if (targetId != null && targetId.isNotEmpty) {
      query.where((t) => t.targetId.equals(targetId));
    }
    query
      ..orderBy(<OrderClauseGenerator<$AiMemoryLogsTable>>[
        (t) => OrderingTerm.desc(t.createdAt),
        (t) => OrderingTerm.desc(t.id),
      ])
      ..limit(limit);
    return query.watch();
  }

  /// 收集用户曾拒绝（`op = reject`）的候选正文，作为后续整理的负样本去重。
  Future<List<String>> getRejectedAiMemoryContents({int limit = 200}) async {
    final rows =
        await (select(aiMemoryLogs)
              ..where((t) => t.op.equals(AiMemoryLogOp.reject.wire))
              ..orderBy(<OrderClauseGenerator<$AiMemoryLogsTable>>[
                (t) => OrderingTerm.desc(t.createdAt),
                (t) => OrderingTerm.desc(t.id),
              ])
              ..limit(limit))
            .get();
    final contents = <String>[];
    for (final row in rows) {
      final raw = row.before;
      if (raw == null || raw.isEmpty) continue;
      try {
        final map = jsonDecode(raw);
        if (map is Map && map['content'] is String) {
          final text = (map['content'] as String).trim();
          if (text.isNotEmpty) contents.add(text);
        }
      } on FormatException {
        continue;
      }
    }
    return contents;
  }

  /// 按 `runId` 倒序回放日志，一键撤销整次“整理记忆”所做的全部增删改。
  Future<int> undoAiMemoryConsolidationRun(String runId) {
    return transaction(() async {
      final logs =
          await (select(aiMemoryLogs)
                ..where(
                  (t) =>
                      t.actorKind.equals(AiMemoryActorKind.consolidation.wire) &
                      t.actorId.equals(runId),
                )
                ..orderBy(<OrderClauseGenerator<$AiMemoryLogsTable>>[
                  (t) => OrderingTerm.desc(t.id),
                ]))
              .get();
      var reverted = 0;
      for (final log in logs) {
        if (log.targetKind == AiMemoryTargetKind.memory.wire) {
          if (log.before == null) {
            await (delete(
              aiMemories,
            )..where((t) => t.memoryId.equals(log.targetId))).go();
            await (delete(
              aiMemorySources,
            )..where((t) => t.memoryId.equals(log.targetId))).go();
            reverted += 1;
          } else {
            final restored = _restoreMemoryFromSnapshot(log.before!);
            if (restored != null) {
              await into(aiMemories).insert(
                restored,
                onConflict: DoUpdate(
                  (_) => restored,
                  target: <Column<Object>>[aiMemories.memoryId],
                ),
              );
              reverted += 1;
            }
          }
        } else if (log.targetKind == AiMemoryTargetKind.entity.wire) {
          if (log.before == null) {
            await (delete(
              aiMemoryEntities,
            )..where((t) => t.entityId.equals(log.targetId))).go();
            await (delete(
              aiMemorySources,
            )..where((t) => t.memoryId.equals(log.targetId))).go();
            reverted += 1;
          } else {
            final restored = _restoreEntityFromSnapshot(log.before!);
            if (restored != null) {
              await into(aiMemoryEntities).insert(
                restored,
                onConflict: DoUpdate(
                  (_) => restored,
                  target: <Column<Object>>[aiMemoryEntities.entityId],
                ),
              );
              reverted += 1;
            }
          }
        }
      }
      return reverted;
    });
  }

  /// 立即物理清除一条记忆并抹掉日志中的正文（仅保留 op 与时间）。
  Future<void> purgeAiMemoryNow(String memoryId, {DateTime? now}) {
    final time = now ?? DateTime.now();
    return transaction(() async {
      await (delete(
        aiMemorySources,
      )..where((t) => t.memoryId.equals(memoryId))).go();
      await (delete(
        aiMemories,
      )..where((t) => t.memoryId.equals(memoryId))).go();
      await (update(
        aiMemoryLogs,
      )..where((t) => t.targetId.equals(memoryId))).write(
        const AiMemoryLogsCompanion(before: Value(null), after: Value(null)),
      );
      await _writeMemoryLog(
        targetId: memoryId,
        targetKind: AiMemoryTargetKind.memory.wire,
        op: AiMemoryLogOp.purge.wire,
        before: null,
        after: null,
        actorKind: AiMemoryActorKind.user.wire,
        actorId: '',
        now: time,
      );
    });
  }

  /// 清理到期（超过 30 天）的已删除记忆与实体，并按 180 天 / 5000 条裁剪日志。
  Future<int> purgeExpiredAiMemoriesAndLogs({DateTime? now}) {
    final time = now ?? DateTime.now();
    final deleteCutoff = time.subtract(
      const Duration(days: kAiMemoryRetentionDays),
    );
    final logCutoff = time.subtract(
      const Duration(days: kAiMemoryLogRetentionDays),
    );
    return transaction(() async {
      final expiredMemories =
          await (select(aiMemories)..where(
                (t) =>
                    t.status.equals(AiMemoryStatus.deleted.wire) &
                    t.deletedAt.isSmallerThanValue(deleteCutoff),
              ))
              .get();
      for (final row in expiredMemories) {
        await (delete(
          aiMemorySources,
        )..where((t) => t.memoryId.equals(row.memoryId))).go();
        await (delete(
          aiMemories,
        )..where((t) => t.memoryId.equals(row.memoryId))).go();
        await (update(
          aiMemoryLogs,
        )..where((t) => t.targetId.equals(row.memoryId))).write(
          const AiMemoryLogsCompanion(before: Value(null), after: Value(null)),
        );
      }

      final expiredEntities =
          await (select(aiMemoryEntities)..where(
                (t) =>
                    t.status.equals(AiMemoryStatus.deleted.wire) &
                    t.deletedAt.isSmallerThanValue(deleteCutoff),
              ))
              .get();
      for (final row in expiredEntities) {
        await (delete(
          aiMemorySources,
        )..where((t) => t.memoryId.equals(row.entityId))).go();
        await (delete(
          aiMemoryEntities,
        )..where((t) => t.entityId.equals(row.entityId))).go();
        await (update(
          aiMemoryLogs,
        )..where((t) => t.targetId.equals(row.entityId))).write(
          const AiMemoryLogsCompanion(before: Value(null), after: Value(null)),
        );
      }

      // 裁剪旧日志：超过 180 天或超过 5000 条，先到为准。
      await (delete(
        aiMemoryLogs,
      )..where((t) => t.createdAt.isSmallerThanValue(logCutoff))).go();
      await customStatement(
        'DELETE FROM ai_memory_log WHERE id NOT IN ('
        'SELECT id FROM ai_memory_log ORDER BY created_at DESC, id DESC LIMIT ?)',
        <Object>[kAiMemoryLogMaxRows],
      );

      return expiredMemories.length + expiredEntities.length;
    });
  }

  /// 清空全部 AI 记忆数据（五张表 + FTS 索引），调用方须先经确认对话框。
  Future<void> clearAllAiMemories() {
    return transaction(() async {
      await delete(aiMemorySources).go();
      await delete(aiMemories).go();
      await delete(aiMemoryEntities).go();
      await delete(aiMemoryLogs).go();
      await delete(aiMemoryRuns).go();
    });
  }

  // ---------------------------------------------------------------- 整理运行记录

  Future<String> createAiMemoryRun({
    String? runId,
    DateTime? diaryWatermarkFrom,
    DateTime? diaryWatermarkTo,
    DateTime? messageWatermarkTo,
    String providerName = '',
    String model = '',
    String statsJson = '{}',
    String status = 'done',
    DateTime? now,
  }) async {
    final id = (runId != null && runId.trim().isNotEmpty)
        ? runId.trim()
        : _newBusinessUuid();
    await into(aiMemoryRuns).insert(
      AiMemoryRunsCompanion.insert(
        runId: id,
        diaryWatermarkFrom: Value(diaryWatermarkFrom),
        diaryWatermarkTo: Value(diaryWatermarkTo),
        messageWatermarkTo: Value(messageWatermarkTo),
        providerName: Value(providerName),
        model: Value(model),
        stats: Value(statsJson),
        status: Value(status),
        createdAt: now ?? DateTime.now(),
      ),
    );
    return id;
  }

  Future<void> updateAiMemoryRun(
    String runId, {
    DateTime? diaryWatermarkTo,
    DateTime? messageWatermarkTo,
    String? statsJson,
    String? status,
  }) {
    return (update(aiMemoryRuns)..where((t) => t.runId.equals(runId))).write(
      AiMemoryRunsCompanion(
        diaryWatermarkTo: diaryWatermarkTo == null
            ? const Value.absent()
            : Value(diaryWatermarkTo),
        messageWatermarkTo: messageWatermarkTo == null
            ? const Value.absent()
            : Value(messageWatermarkTo),
        stats: statsJson == null ? const Value.absent() : Value(statsJson),
        status: status == null ? const Value.absent() : Value(status),
      ),
    );
  }

  Future<AiMemoryRunRow?> getLatestAiMemoryRun() {
    return (select(aiMemoryRuns)
          ..orderBy(<OrderClauseGenerator<$AiMemoryRunsTable>>[
            (t) => OrderingTerm.desc(t.createdAt),
            (t) => OrderingTerm.desc(t.id),
          ])
          ..limit(1))
        .getSingleOrNull();
  }

  Stream<List<AiMemoryRunRow>> watchAiMemoryRuns({int limit = 20}) {
    return (select(aiMemoryRuns)
          ..orderBy(<OrderClauseGenerator<$AiMemoryRunsTable>>[
            (t) => OrderingTerm.desc(t.createdAt),
            (t) => OrderingTerm.desc(t.id),
          ])
          ..limit(limit))
        .watch();
  }

  // ---------------------------------------------------------------- 内部工具

  Future<void> _writeMemoryLog({
    required String targetId,
    required String targetKind,
    required String op,
    required String? before,
    required String? after,
    required String actorKind,
    required String actorId,
    required DateTime now,
  }) {
    return into(aiMemoryLogs).insert(
      AiMemoryLogsCompanion.insert(
        logId: _newBusinessUuid(),
        targetId: targetId,
        targetKind: targetKind,
        op: op,
        before: Value(before),
        after: Value(after),
        actorKind: actorKind,
        actorId: Value(actorId),
        createdAt: now,
      ),
    );
  }

  String _memoryRowSnapshot(AiMemoryRow row) => jsonEncode(<String, Object?>{
    'memoryId': row.memoryId,
    'kind': row.kind,
    'entityId': row.entityId,
    'content': row.content,
    'attrs': row.attrs,
    'origin': row.origin,
    'authority': row.authority,
    'confidence': row.confidence,
    'importance': row.importance,
    'status': row.status,
    'validFrom': row.validFrom?.millisecondsSinceEpoch,
    'validTo': row.validTo?.millisecondsSinceEpoch,
    'observedAt': row.observedAt.millisecondsSinceEpoch,
    'supersededBy': row.supersededBy,
    'pinned': row.pinned,
    'sensitive': row.sensitive,
    'useCount': row.useCount,
    'lastUsedAt': row.lastUsedAt?.millisecondsSinceEpoch,
    'createdAt': row.createdAt.millisecondsSinceEpoch,
    'updatedAt': row.updatedAt.millisecondsSinceEpoch,
    'deletedAt': row.deletedAt?.millisecondsSinceEpoch,
    'version': row.version,
  });

  String _entityRowSnapshot(AiMemoryEntityRow row) =>
      jsonEncode(<String, Object?>{
        'entityId': row.entityId,
        'kind': row.kind,
        'name': row.name,
        'aliases': row.aliases,
        'relation': row.relation,
        'summary': row.summary,
        'firstSeenAt': row.firstSeenAt?.millisecondsSinceEpoch,
        'lastSeenAt': row.lastSeenAt?.millisecondsSinceEpoch,
        'mentionCount': row.mentionCount,
        'status': row.status,
        'origin': row.origin,
        'authority': row.authority,
        'pinned': row.pinned,
        'createdAt': row.createdAt.millisecondsSinceEpoch,
        'updatedAt': row.updatedAt.millisecondsSinceEpoch,
        'deletedAt': row.deletedAt?.millisecondsSinceEpoch,
        'version': row.version,
      });

  AiMemoriesCompanion? _restoreMemoryFromSnapshot(String raw) {
    try {
      final m = jsonDecode(raw);
      if (m is! Map) return null;
      DateTime? dt(Object? v) =>
          v is int ? DateTime.fromMillisecondsSinceEpoch(v) : null;
      return AiMemoriesCompanion(
        memoryId: Value(m['memoryId'] as String),
        kind: Value(m['kind'] as String),
        entityId: Value(m['entityId'] as String?),
        content: Value(m['content'] as String),
        attrs: Value(m['attrs'] as String? ?? '{}'),
        origin: Value(m['origin'] as String),
        authority: Value(m['authority'] as int),
        confidence: Value((m['confidence'] as num?)?.toDouble()),
        importance: Value(m['importance'] as int? ?? 3),
        status: Value(m['status'] as String? ?? 'active'),
        validFrom: Value(dt(m['validFrom'])),
        validTo: Value(dt(m['validTo'])),
        observedAt: Value(dt(m['observedAt']) ?? DateTime.now()),
        supersededBy: Value(m['supersededBy'] as String?),
        pinned: Value(m['pinned'] == true),
        sensitive: Value(m['sensitive'] == true),
        useCount: Value(m['useCount'] as int? ?? 0),
        lastUsedAt: Value(dt(m['lastUsedAt'])),
        createdAt: Value(dt(m['createdAt']) ?? DateTime.now()),
        updatedAt: Value(dt(m['updatedAt']) ?? DateTime.now()),
        deletedAt: Value(dt(m['deletedAt'])),
        version: Value((m['version'] as int? ?? 1) + 1),
      );
    } catch (_) {
      return null;
    }
  }

  AiMemoryEntitiesCompanion? _restoreEntityFromSnapshot(String raw) {
    try {
      final m = jsonDecode(raw);
      if (m is! Map) return null;
      DateTime? dt(Object? v) =>
          v is int ? DateTime.fromMillisecondsSinceEpoch(v) : null;
      return AiMemoryEntitiesCompanion(
        entityId: Value(m['entityId'] as String),
        kind: Value(m['kind'] as String),
        name: Value(m['name'] as String),
        aliases: Value(m['aliases'] as String? ?? '[]'),
        relation: Value(m['relation'] as String?),
        summary: Value(m['summary'] as String? ?? ''),
        firstSeenAt: Value(dt(m['firstSeenAt'])),
        lastSeenAt: Value(dt(m['lastSeenAt'])),
        mentionCount: Value(m['mentionCount'] as int? ?? 0),
        status: Value(m['status'] as String? ?? 'active'),
        origin: Value(m['origin'] as String),
        authority: Value(m['authority'] as int),
        pinned: Value(m['pinned'] == true),
        createdAt: Value(dt(m['createdAt']) ?? DateTime.now()),
        updatedAt: Value(dt(m['updatedAt']) ?? DateTime.now()),
        deletedAt: Value(dt(m['deletedAt'])),
        version: Value((m['version'] as int? ?? 1) + 1),
      );
    } catch (_) {
      return null;
    }
  }

  String? _clipQuote(String? raw) {
    if (raw == null) return null;
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    if (trimmed.length <= kAiMemoryMaxQuoteLength) return trimmed;
    return trimmed.substring(0, kAiMemoryMaxQuoteLength);
  }
}

const Object _aiMemUnset = Object();
