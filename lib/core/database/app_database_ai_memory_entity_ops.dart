part of 'app_database.dart';

/// 本地多路记忆检索结果。
class AiMemorySearchHit {
  const AiMemorySearchHit({required this.memory, required this.relevance});

  final AiMemoryRow memory;

  /// 经 RRF 融合后归一到 `[0, 1]` 的相关度。
  final double relevance;
}

/// 跨过往对话检索命中项（供 `search_conversations` 工具使用）。
class AiConversationSearchHit {
  const AiConversationSearchHit({
    required this.conversationId,
    required this.title,
    required this.updatedAt,
    required this.snippet,
    this.matchedMessageAt,
  });

  final String conversationId;
  final String title;
  final DateTime updatedAt;
  final String snippet;
  final DateTime? matchedMessageAt;
}

/// AI 记忆实体（人物/地点/宠物/组织）、FTS5 trigram 检索与跨对话检索操作。
mixin _AppDatabaseAiMemoryEntityOps
    on _$AppDatabase, _AppDatabaseAiMemoryOps, _AppDatabaseAiContextOps {
  bool? _aiMemoryFtsSupported;

  /// 当前 SQLite 连接是否启用了 FTS5 trigram 虚拟表。
  bool get isAiMemoryFtsEnabled => _aiMemoryFtsSupported == true;

  // ---------------------------------------------------------------- FTS5 管理

  /// 尝试创建 FTS5 trigram 虚拟表与同步触发器；不支持的平台静默降级为 LIKE。
  Future<bool> ensureAiMemoryFts() async {
    if (_aiMemoryFtsSupported != null) return _aiMemoryFtsSupported!;
    try {
      await customStatement('''
CREATE VIRTUAL TABLE IF NOT EXISTS ai_memories_fts USING fts5(
  content,
  content='ai_memories',
  content_rowid='id',
  tokenize='trigram'
)
''');
      await customStatement('''
CREATE TRIGGER IF NOT EXISTS ai_memories_fts_ai AFTER INSERT ON ai_memories BEGIN
  INSERT INTO ai_memories_fts(rowid, content) VALUES (new.id, new.content);
END
''');
      await customStatement('''
CREATE TRIGGER IF NOT EXISTS ai_memories_fts_ad AFTER DELETE ON ai_memories BEGIN
  INSERT INTO ai_memories_fts(ai_memories_fts, rowid, content)
  VALUES('delete', old.id, old.content);
END
''');
      await customStatement('''
CREATE TRIGGER IF NOT EXISTS ai_memories_fts_au AFTER UPDATE ON ai_memories BEGIN
  INSERT INTO ai_memories_fts(ai_memories_fts, rowid, content)
  VALUES('delete', old.id, old.content);
  INSERT INTO ai_memories_fts(rowid, content) VALUES (new.id, new.content);
END
''');

      await customStatement('''
CREATE VIRTUAL TABLE IF NOT EXISTS ai_memory_entities_fts USING fts5(
  name,
  aliases,
  relation,
  summary,
  content='ai_memory_entities',
  content_rowid='id',
  tokenize='trigram'
)
''');
      await customStatement('''
CREATE TRIGGER IF NOT EXISTS ai_memory_entities_fts_ai AFTER INSERT ON ai_memory_entities BEGIN
  INSERT INTO ai_memory_entities_fts(rowid, name, aliases, relation, summary)
  VALUES (new.id, new.name, new.aliases, COALESCE(new.relation, ''), new.summary);
END
''');
      await customStatement('''
CREATE TRIGGER IF NOT EXISTS ai_memory_entities_fts_ad AFTER DELETE ON ai_memory_entities BEGIN
  INSERT INTO ai_memory_entities_fts(ai_memory_entities_fts, rowid, name, aliases, relation, summary)
  VALUES('delete', old.id, old.name, old.aliases, COALESCE(old.relation, ''), old.summary);
END
''');
      await customStatement('''
CREATE TRIGGER IF NOT EXISTS ai_memory_entities_fts_au AFTER UPDATE ON ai_memory_entities BEGIN
  INSERT INTO ai_memory_entities_fts(ai_memory_entities_fts, rowid, name, aliases, relation, summary)
  VALUES('delete', old.id, old.name, old.aliases, COALESCE(old.relation, ''), old.summary);
  INSERT INTO ai_memory_entities_fts(rowid, name, aliases, relation, summary)
  VALUES (new.id, new.name, new.aliases, COALESCE(new.relation, ''), new.summary);
END
''');
      _aiMemoryFtsSupported = true;
    } catch (_) {
      _aiMemoryFtsSupported = false;
    }
    return _aiMemoryFtsSupported!;
  }

  /// 全量重建 FTS5 外部内容索引（覆盖恢复或同步后调用）。
  Future<void> rebuildAiMemoryFts() async {
    final supported = await ensureAiMemoryFts();
    if (!supported) return;
    try {
      await customStatement(
        "INSERT INTO ai_memories_fts(ai_memories_fts) VALUES('rebuild')",
      );
      await customStatement(
        "INSERT INTO ai_memory_entities_fts(ai_memory_entities_fts) VALUES('rebuild')",
      );
    } catch (_) {
      // 忽略索引重建异常，检索时会自动回落到 LIKE。
    }
  }

  // ---------------------------------------------------------------- 实体 CRUD

  Stream<List<AiMemoryEntityRow>> watchAiMemoryEntities({
    String? status,
    String? kind,
    bool includeDeleted = false,
  }) {
    final query = select(aiMemoryEntities);
    query.where((t) {
      Expression<bool> pred = const Constant<bool>(true);
      if (status != null) {
        pred = pred & t.status.equals(status);
      } else if (!includeDeleted) {
        pred = pred & t.status.isNotValue(AiMemoryStatus.deleted.wire);
      }
      if (kind != null) {
        pred = pred & t.kind.equals(kind);
      }
      return pred;
    });
    query.orderBy(<OrderClauseGenerator<$AiMemoryEntitiesTable>>[
      (t) => OrderingTerm.desc(t.pinned),
      (t) => OrderingTerm.desc(t.mentionCount),
      (t) => OrderingTerm.desc(t.lastSeenAt),
      (t) => OrderingTerm.desc(t.updatedAt),
    ]);
    return query.watch();
  }

  Stream<AiMemoryEntityRow?> watchAiMemoryEntity(String entityId) {
    return (select(
      aiMemoryEntities,
    )..where((t) => t.entityId.equals(entityId))).watchSingleOrNull();
  }

  Future<AiMemoryEntityRow?> getAiMemoryEntity(String entityId) {
    return (select(
      aiMemoryEntities,
    )..where((t) => t.entityId.equals(entityId))).getSingleOrNull();
  }

  Future<List<AiMemoryEntityRow>> getAllAiMemoryEntities({
    String? status,
    bool includeDeleted = false,
  }) {
    final query = select(aiMemoryEntities);
    if (status != null) {
      query.where((t) => t.status.equals(status));
    } else if (!includeDeleted) {
      query.where((t) => t.status.isNotValue(AiMemoryStatus.deleted.wire));
    }
    query.orderBy(<OrderClauseGenerator<$AiMemoryEntitiesTable>>[
      (t) => OrderingTerm.desc(t.pinned),
      (t) => OrderingTerm.desc(t.mentionCount),
      (t) => OrderingTerm.desc(t.lastSeenAt),
      (t) => OrderingTerm.desc(t.updatedAt),
    ]);
    return query.get();
  }

  /// 按名称或别名在本地查找候选实体（精确与包含匹配）。
  Future<List<AiMemoryEntityRow>> findAiMemoryEntitiesByNameOrAlias(
    String nameOrAlias, {
    bool activeOnly = true,
  }) async {
    final needle = nameOrAlias.trim().toLowerCase();
    if (needle.isEmpty) return const <AiMemoryEntityRow>[];
    final rows = await getAllAiMemoryEntities(
      status: activeOnly ? AiMemoryStatus.active.wire : null,
    );
    final exact = <AiMemoryEntityRow>[];
    final partial = <AiMemoryEntityRow>[];
    for (final row in rows) {
      final names = <String>[row.name, ...decodeAiMemoryAliases(row.aliases)];
      final lowerNames = names
          .map((e) => e.trim().toLowerCase())
          .where((e) => e.isNotEmpty);
      if (lowerNames.any((n) => n == needle)) {
        exact.add(row);
      } else if (lowerNames.any(
        (n) => n.contains(needle) || needle.contains(n),
      )) {
        partial.add(row);
      }
    }
    return exact.isNotEmpty ? exact : partial;
  }

  /// 新建实体并写入来源与日志。
  Future<String> createAiMemoryEntity({
    String? entityId,
    required String kind,
    required String name,
    List<String> aliases = const <String>[],
    String? relation,
    String summary = '',
    DateTime? firstSeenAt,
    DateTime? lastSeenAt,
    int mentionCount = 0,
    String status = 'active',
    required String origin,
    int? authority,
    bool pinned = false,
    List<AiMemorySourceInput> sources = const <AiMemorySourceInput>[],
    String actorKind = 'user',
    String actorId = '',
    DateTime? now,
  }) {
    final time = now ?? DateTime.now();
    final id = (entityId != null && entityId.trim().isNotEmpty)
        ? entityId.trim()
        : _newBusinessUuid();
    final resolvedAuth =
        authority ?? AiMemoryOrigin.fromWire(origin)?.authority ?? 2;
    final cleanAliases = _normalizeAliases(name, aliases);
    return transaction(() async {
      await into(aiMemoryEntities).insert(
        AiMemoryEntitiesCompanion.insert(
          entityId: id,
          kind: kind,
          name: name.trim(),
          aliases: Value(jsonEncode(cleanAliases)),
          relation: Value(
            relation?.trim().isEmpty ?? true ? null : relation!.trim(),
          ),
          summary: Value(_clipEntitySummary(summary)),
          firstSeenAt: Value(firstSeenAt),
          lastSeenAt: Value(lastSeenAt),
          mentionCount: Value(mentionCount),
          status: Value(status),
          origin: origin,
          authority: resolvedAuth,
          pinned: Value(pinned),
          createdAt: time,
          updatedAt: time,
          deletedAt: Value(status == AiMemoryStatus.deleted.wire ? time : null),
          version: const Value(1),
        ),
      );
      final normalizedSources = sources.isEmpty
          ? <AiMemorySourceInput>[
              AiMemorySourceInput(
                sourceKind: AiMemorySourceKind.user.wire,
                sourceId: '',
                createdAt: time,
              ),
            ]
          : sources;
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
      final created = await getAiMemoryEntity(id);
      if (created != null) {
        await _writeMemoryLog(
          targetId: id,
          targetKind: AiMemoryTargetKind.entity.wire,
          op: AiMemoryLogOp.add.wire,
          before: null,
          after: _entityRowSnapshot(created),
          actorKind: actorKind,
          actorId: actorId,
          now: time,
        );
      }
      return id;
    });
  }

  /// 更新实体并记录变更日志。
  Future<AiMemoryEntityRow?> updateAiMemoryEntity(
    String entityId, {
    String? kind,
    String? name,
    List<String>? aliases,
    Object? relation = _aiMemUnset,
    String? summary,
    Object? firstSeenAt = _aiMemUnset,
    Object? lastSeenAt = _aiMemUnset,
    int? mentionCount,
    String? status,
    bool? pinned,
    String logOp = 'update',
    String actorKind = 'user',
    String actorId = '',
    DateTime? now,
  }) {
    final time = now ?? DateTime.now();
    return transaction(() async {
      final before = await getAiMemoryEntity(entityId);
      if (before == null) return null;
      final nextName = name?.trim() ?? before.name;
      final nextStatus = status ?? before.status;
      final Value<DateTime?> nextDeletedAt;
      if (nextStatus == AiMemoryStatus.deleted.wire &&
          before.deletedAt == null) {
        nextDeletedAt = Value(time);
      } else if (nextStatus != AiMemoryStatus.deleted.wire &&
          before.deletedAt != null) {
        nextDeletedAt = const Value(null);
      } else {
        nextDeletedAt = const Value.absent();
      }
      await (update(
        aiMemoryEntities,
      )..where((t) => t.entityId.equals(entityId))).write(
        AiMemoryEntitiesCompanion(
          kind: kind == null ? const Value.absent() : Value(kind),
          name: name == null ? const Value.absent() : Value(nextName),
          aliases: aliases == null
              ? const Value.absent()
              : Value(jsonEncode(_normalizeAliases(nextName, aliases))),
          relation: identical(relation, _aiMemUnset)
              ? const Value.absent()
              : Value(
                  (relation as String?)?.trim().isEmpty ?? true
                      ? null
                      : relation!.trim(),
                ),
          summary: summary == null
              ? const Value.absent()
              : Value(_clipEntitySummary(summary)),
          firstSeenAt: identical(firstSeenAt, _aiMemUnset)
              ? const Value.absent()
              : Value(firstSeenAt as DateTime?),
          lastSeenAt: identical(lastSeenAt, _aiMemUnset)
              ? const Value.absent()
              : Value(lastSeenAt as DateTime?),
          mentionCount: mentionCount == null
              ? const Value.absent()
              : Value(mentionCount),
          status: status == null ? const Value.absent() : Value(status),
          pinned: pinned == null ? const Value.absent() : Value(pinned),
          updatedAt: Value(time),
          deletedAt: nextDeletedAt,
          version: Value(before.version + 1),
        ),
      );
      final after = await getAiMemoryEntity(entityId);
      if (after != null) {
        await _writeMemoryLog(
          targetId: entityId,
          targetKind: AiMemoryTargetKind.entity.wire,
          op: logOp,
          before: _entityRowSnapshot(before),
          after: _entityRowSnapshot(after),
          actorKind: actorKind,
          actorId: actorId,
          now: time,
        );
      }
      return after;
    });
  }

  /// 合并两个实体：别名并集、记忆条目改指向、来源合并、被合并实体标 deleted。
  Future<void> mergeAiMemoryEntities({
    required String keepEntityId,
    required String mergeEntityId,
    String actorKind = 'user',
    String actorId = '',
    DateTime? now,
  }) {
    if (keepEntityId == mergeEntityId) return Future<void>.value();
    final time = now ?? DateTime.now();
    return transaction(() async {
      final keep = await getAiMemoryEntity(keepEntityId);
      final merged = await getAiMemoryEntity(mergeEntityId);
      if (keep == null || merged == null) return;

      final combinedAliases = _normalizeAliases(keep.name, <String>[
        ...decodeAiMemoryAliases(keep.aliases),
        merged.name,
        ...decodeAiMemoryAliases(merged.aliases),
      ]);
      final combinedSummary = keep.summary.trim().isNotEmpty
          ? keep.summary
          : merged.summary;
      final combinedRelation = (keep.relation?.trim().isNotEmpty ?? false)
          ? keep.relation
          : merged.relation;

      await updateAiMemoryEntity(
        keepEntityId,
        aliases: combinedAliases,
        relation: combinedRelation,
        summary: combinedSummary,
        pinned: keep.pinned || merged.pinned,
        actorKind: actorKind,
        actorId: actorId,
        now: time,
      );

      // 迁移关联记忆条目
      final linkedMemories = await (select(
        aiMemories,
      )..where((t) => t.entityId.equals(mergeEntityId))).get();
      for (final mem in linkedMemories) {
        await updateAiMemory(
          mem.memoryId,
          entityId: keepEntityId,
          actorKind: actorKind,
          actorId: actorId,
          now: time,
        );
      }

      // 合并来源
      final mergedSources = await getAiMemorySources(mergeEntityId);
      for (final src in mergedSources) {
        await into(aiMemorySources).insertOnConflictUpdate(
          AiMemorySourcesCompanion.insert(
            memoryId: keepEntityId,
            sourceKind: src.sourceKind,
            sourceId: src.sourceId,
            quote: Value(src.quote),
            createdAt: src.createdAt,
          ),
        );
      }

      await updateAiMemoryEntity(
        mergeEntityId,
        status: AiMemoryStatus.deleted.wire,
        logOp: AiMemoryLogOp.delete.wire,
        actorKind: actorKind,
        actorId: actorId,
        now: time,
      );
    });
  }

  /// 删除实体（§5.2）：关联记忆按 [deleteMemories] 置空保留或一并转 deleted。
  Future<void> deleteAiMemoryEntity(
    String entityId, {
    bool deleteMemories = false,
    String actorKind = 'user',
    String actorId = '',
    DateTime? now,
  }) {
    final time = now ?? DateTime.now();
    return transaction(() async {
      final linked = await (select(
        aiMemories,
      )..where((t) => t.entityId.equals(entityId))).get();
      for (final mem in linked) {
        if (deleteMemories) {
          await updateAiMemory(
            mem.memoryId,
            status: AiMemoryStatus.deleted.wire,
            logOp: AiMemoryLogOp.delete.wire,
            actorKind: actorKind,
            actorId: actorId,
            now: time,
          );
        } else {
          await updateAiMemory(
            mem.memoryId,
            entityId: null,
            actorKind: actorKind,
            actorId: actorId,
            now: time,
          );
        }
      }
      await updateAiMemoryEntity(
        entityId,
        status: AiMemoryStatus.deleted.wire,
        logOp: AiMemoryLogOp.delete.wire,
        actorKind: actorKind,
        actorId: actorId,
        now: time,
      );
    });
  }

  /// 本地统计每个实体在 AI 可用日记中的提及次数与首末次出现时间（零模型调用）。
  ///
  /// 刻意不修改 `updatedAt`：统计是本地可重算的派生字段，不触发局域网同步写冲突。
  Future<void> refreshAiMemoryEntityStats({
    Set<String> excludedNotebookIds = const <String>{},
    Set<String> excludedTagNames = const <String>{},
    DateTime? now,
  }) async {
    final entities = await getAllAiMemoryEntities(
      status: AiMemoryStatus.active.wire,
    );
    if (entities.isEmpty) return;
    final diariesList = await getAiContextDiaries(
      excludedNotebookIds: excludedNotebookIds,
      excludedTagNames: excludedTagNames,
      now: now,
    );

    await transaction(() async {
      for (final entity in entities) {
        final terms = <String>{
          entity.name.trim(),
          ...decodeAiMemoryAliases(entity.aliases),
        }.where((t) => t.isNotEmpty).toList(growable: false);
        var count = 0;
        DateTime? firstSeen;
        DateTime? lastSeen;
        for (final d in diariesList) {
          var matched = false;
          for (final t in terms) {
            if (d.title.contains(t) || d.contentText.contains(t)) {
              matched = true;
              break;
            }
            if (t.contains('\n') &&
                '${d.title}\n${d.contentText}'.contains(t)) {
              matched = true;
              break;
            }
          }
          if (matched) {
            count += 1;
            if (firstSeen == null || d.createdAt.isBefore(firstSeen)) {
              firstSeen = d.createdAt;
            }
            if (lastSeen == null || d.createdAt.isAfter(lastSeen)) {
              lastSeen = d.createdAt;
            }
          }
        }
        if (count != entity.mentionCount ||
            firstSeen != entity.firstSeenAt ||
            lastSeen != entity.lastSeenAt) {
          await (update(
            aiMemoryEntities,
          )..where((t) => t.entityId.equals(entity.entityId))).write(
            AiMemoryEntitiesCompanion(
              mentionCount: Value(count),
              firstSeenAt: Value(firstSeen),
              lastSeenAt: Value(lastSeen),
            ),
          );
        }
      }
    });
  }

  /// 找出提及某个实体的 AI 可用日记列表（按时间倒序，供人物详情页使用）。
  Future<List<AiContextDiary>> findDiariesMentioningEntity(
    AiMemoryEntityRow entity, {
    Set<String> excludedNotebookIds = const <String>{},
    Set<String> excludedTagNames = const <String>{},
    int limit = 100,
    DateTime? now,
  }) async {
    final terms = <String>{
      entity.name.trim(),
      ...decodeAiMemoryAliases(entity.aliases),
    }.where((t) => t.isNotEmpty).toList(growable: false);
    if (terms.isEmpty) return const <AiContextDiary>[];
    return getAiContextDiaries(
      keywords: terms,
      excludedNotebookIds: excludedNotebookIds,
      excludedTagNames: excludedTagNames,
      newestFirst: true,
      limit: limit,
      now: now,
    );
  }

  // ---------------------------------------------------------------- 多路召回检索

  /// 多路本地召回（关键词 FTS5 trigram + LIKE 兜底、实体通道、时间通道）+ RRF 融合。
  Future<List<AiMemorySearchHit>> searchAiMemoriesLocal({
    String? query,
    List<String>? kinds,
    String? entityName,
    DateTime? from,
    DateTime? to,
    bool includeHistory = false,
    bool includeSensitive = false,
  }) async {
    final allowedStatuses = <String>[
      AiMemoryStatus.active.wire,
      if (includeHistory) ...<String>[
        AiMemoryStatus.superseded.wire,
        AiMemoryStatus.archived.wire,
      ],
    ];
    final allCandidates = await getAllAiMemories(statuses: allowedStatuses);
    final filtered = <String, AiMemoryRow>{};
    for (final row in allCandidates) {
      if (!includeSensitive && row.sensitive) continue;
      if (kinds != null && kinds.isNotEmpty && !kinds.contains(row.kind)) {
        continue;
      }
      filtered[row.memoryId] = row;
    }
    if (filtered.isEmpty) return const <AiMemorySearchHit>[];

    final channels = <List<String>>[];
    final trimmedQuery = query?.trim() ?? '';

    // 通道 1：关键词（FTS5 trigram + 1–2 字 LIKE 兜底）
    if (trimmedQuery.isNotEmpty) {
      final kwIds = await _keywordRecallMemoryIds(trimmedQuery, filtered);
      if (kwIds.isNotEmpty) channels.add(kwIds);
    }

    // 通道 2：实体对齐（显式 entityName 或 query 命中实体名称/别名）
    final entityIds = <String>{};
    if (entityName != null && entityName.trim().isNotEmpty) {
      final matched = await findAiMemoryEntitiesByNameOrAlias(
        entityName,
        activeOnly: !includeHistory,
      );
      entityIds.addAll(matched.map((e) => e.entityId));
    } else if (trimmedQuery.isNotEmpty) {
      final allEntities = await getAllAiMemoryEntities(
        status: includeHistory ? null : AiMemoryStatus.active.wire,
      );
      final qLower = trimmedQuery.toLowerCase();
      for (final ent in allEntities) {
        final names = <String>[ent.name, ...decodeAiMemoryAliases(ent.aliases)];
        if (names.any(
          (n) => n.trim().isNotEmpty && qLower.contains(n.trim().toLowerCase()),
        )) {
          entityIds.add(ent.entityId);
        }
      }
    }
    if (entityIds.isNotEmpty) {
      final entChannel =
          filtered.values
              .where(
                (m) => m.entityId != null && entityIds.contains(m.entityId),
              )
              .toList()
            ..sort((a, b) => b.observedAt.compareTo(a.observedAt));
      if (entChannel.isNotEmpty) {
        channels.add(entChannel.map((e) => e.memoryId).toList(growable: false));
      }
    }

    // 通道 3：时间范围重叠（validFrom..validTo 或 observedAt）
    if (from != null || to != null) {
      final timeMatches = <AiMemoryRow>[];
      for (final m in filtered.values) {
        final start = m.validFrom ?? m.observedAt;
        final end = m.validTo ?? DateTime(9999);
        final afterFrom = from == null || !end.isBefore(from);
        final beforeTo = to == null || !start.isAfter(to);
        if (afterFrom && beforeTo) {
          timeMatches.add(m);
        }
      }
      timeMatches.sort((a, b) => b.observedAt.compareTo(a.observedAt));
      if (timeMatches.isNotEmpty) {
        channels.add(
          timeMatches.map((e) => e.memoryId).toList(growable: false),
        );
      }
    }

    // 如果所有查询条件都为空，返回过滤后的全部候选（相关度按 0.5 基准，交给打分排序）。
    final hasAnyFilter =
        trimmedQuery.isNotEmpty ||
        (entityName != null && entityName.trim().isNotEmpty) ||
        from != null ||
        to != null;
    if (!hasAnyFilter) {
      return <AiMemorySearchHit>[
        for (final row in filtered.values)
          AiMemorySearchHit(memory: row, relevance: 0.5),
      ];
    }

    if (channels.isEmpty) return const <AiMemorySearchHit>[];
    final fused = fuseRrfRankings(channels);
    final hits = <AiMemorySearchHit>[
      for (final entry in fused.entries)
        if (filtered[entry.key] case final row?)
          AiMemorySearchHit(memory: row, relevance: entry.value),
    ];
    hits.sort((a, b) => b.relevance.compareTo(a.relevance));
    return hits;
  }

  Future<List<String>> _keywordRecallMemoryIds(
    String query,
    Map<String, AiMemoryRow> pool,
  ) async {
    final terms = extractMemorySearchTerms(query);
    if (terms.isEmpty) terms.add(query.trim());

    final ftsAvailable = await ensureAiMemoryFts();
    final ftsHits = <String>[];
    if (ftsAvailable) {
      final longTerms = terms.where((t) => t.runes.length >= 3).toList();
      if (longTerms.isNotEmpty) {
        final expr = longTerms
            .map((t) => '"${t.replaceAll('"', '""')}"')
            .join(' OR ');
        try {
          final rows = await customSelect(
            'SELECT m.memory_id FROM ai_memories_fts f '
            'JOIN ai_memories m ON m.id = f.rowid '
            'WHERE ai_memories_fts MATCH ? '
            'ORDER BY bm25(ai_memories_fts) LIMIT 60',
            variables: <Variable<Object>>[Variable<String>(expr)],
            readsFrom: <ResultSetImplementation<HasResultSet, dynamic>>{
              aiMemories,
            },
          ).get();
          for (final r in rows) {
            final id = r.read<String>('memory_id');
            if (pool.containsKey(id)) ftsHits.add(id);
          }
        } catch (_) {
          // FTS5 语法异常时由下面的本地匹配兜底。
        }
      }
    }

    // 1–2 字词或无 FTS 时的本地子串匹配打分兜底
    final scored = <(String, int)>[];
    for (final entry in pool.entries) {
      final lower = entry.value.content.toLowerCase();
      var hits = 0;
      if (lower.contains(query.toLowerCase())) hits += 4;
      for (final term in terms) {
        if (lower.contains(term.toLowerCase())) hits += 1;
      }
      if (hits > 0) scored.add((entry.key, hits));
    }
    scored.sort((a, b) => b.$2.compareTo(a.$2));
    final likeHits = scored.map((e) => e.$1).toList(growable: false);

    if (ftsHits.isEmpty) return likeHits;
    if (likeHits.isEmpty) return ftsHits;
    final combined = fuseRrfRankings(<List<String>>[ftsHits, likeHits]);
    final ordered = combined.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return ordered.map((e) => e.key).toList(growable: false);
  }

  // ---------------------------------------------------------------- 过往对话检索

  /// 检索过往 AI 对话原文（排除当前对话、“本段对话不使用记忆”的对话，以及绑定了
  /// 私密/回收站/封存/已排除日记的对话）。
  Future<List<AiConversationSearchHit>> searchPastAiConversations({
    String? query,
    String? excludeConversationId,
    DateTime? from,
    DateTime? to,
    bool recent = false,
    int limit = 10,
    Set<String> excludedNotebookIds = const <String>{},
    Set<String> excludedTagNames = const <String>{},
    DateTime? now,
  }) async {
    final convRows =
        await (select(aiConversations)
              ..orderBy(<OrderClauseGenerator<$AiConversationsTable>>[
                (t) => OrderingTerm.desc(t.updatedAt),
                (t) => OrderingTerm.desc(t.id),
              ]))
            .get();

    final availableBoundDiaryIds =
        await _availableBoundDiaryIdsForConversations(
          convRows,
          excludedNotebookIds: excludedNotebookIds,
          excludedTagNames: excludedTagNames,
          now: now,
        );

    final eligible = <AiConversationRow>[];
    for (final c in convRows) {
      if (excludeConversationId != null &&
          c.conversationId == excludeConversationId) {
        continue;
      }
      if (_isConversationMemoryOff(c.options)) continue;
      final boundDiaryId = _conversationBoundDiaryId(c.scope);
      if (boundDiaryId != null &&
          !availableBoundDiaryIds.contains(boundDiaryId)) {
        continue;
      }
      if (from != null && c.updatedAt.isBefore(from)) continue;
      if (to != null && c.createdAt.isAfter(to)) continue;
      eligible.add(c);
    }
    if (eligible.isEmpty) return const <AiConversationSearchHit>[];

    final trimmed = query?.trim() ?? '';
    final terms = extractMemorySearchTerms(trimmed);
    final hits = <(AiConversationSearchHit, int)>[];

    for (final conv in eligible) {
      // 只投影 content 与 createdAt 两列，跳过 reasoning、steps JSON 与 images 大字段。
      final msgQuery = selectOnly(aiMessages)
        ..addColumns(<Expression<Object>>[
          aiMessages.content,
          aiMessages.createdAt,
        ])
        ..where(aiMessages.conversationId.equals(conv.conversationId))
        ..orderBy(<OrderingTerm>[
          OrderingTerm.asc(aiMessages.createdAt),
          OrderingTerm.asc(aiMessages.id),
        ]);
      final rawMsgs = await msgQuery.get();
      if (rawMsgs.isEmpty) continue;
      final msgs = <({String content, DateTime createdAt})>[
        for (final r in rawMsgs)
          (
            content: r.read(aiMessages.content) ?? '',
            createdAt: r.read(aiMessages.createdAt)!,
          ),
      ];
      if (recent || trimmed.isEmpty) {
        final previewMsg = msgs.lastWhere(
          (m) => m.content.trim().isNotEmpty,
          orElse: () => msgs.last,
        );
        hits.add((
          AiConversationSearchHit(
            conversationId: conv.conversationId,
            title: conv.title,
            updatedAt: conv.updatedAt,
            snippet: _compactSnippet(previewMsg.content),
            matchedMessageAt: previewMsg.createdAt,
          ),
          1,
        ));
        if (hits.length >= limit) break;
        continue;
      }

      var bestScore = 0;
      ({String content, DateTime createdAt})? bestMsg;
      final qLower = trimmed.toLowerCase();
      if (conv.title.toLowerCase().contains(qLower)) {
        bestScore += 4;
      }
      for (final msg in msgs) {
        final lower = msg.content.toLowerCase();
        var s = 0;
        if (lower.contains(qLower)) s += 5;
        for (final term in terms) {
          if (lower.contains(term.toLowerCase())) s += 1;
        }
        if (s > bestScore) {
          bestScore = s;
          bestMsg = msg;
        }
      }
      if (bestScore > 0) {
        final picked = bestMsg ?? msgs.first;
        hits.add((
          AiConversationSearchHit(
            conversationId: conv.conversationId,
            title: conv.title,
            updatedAt: conv.updatedAt,
            snippet: _compactSnippet(picked.content),
            matchedMessageAt: picked.createdAt,
          ),
          bestScore,
        ));
      }
    }

    if (!recent && trimmed.isNotEmpty) {
      hits.sort((a, b) {
        final cmp = b.$2.compareTo(a.$2);
        if (cmp != 0) return cmp;
        return b.$1.updatedAt.compareTo(a.$1.updatedAt);
      });
    }
    return hits.take(limit).map((e) => e.$1).toList(growable: false);
  }

  /// 读取增量整理所需的对话消息（排除关掉记忆的对话及绑定了不可用/私密日记的
  /// 对话，只取复合游标 `(after, afterId)` 之后，避免同秒多条消息被截断漏扫）。
  Future<List<AiMessageRow>> getAiMessagesForConsolidation({
    DateTime? after,
    int? afterId,
    int limit = 200,
    Set<String> excludedNotebookIds = const <String>{},
    Set<String> excludedTagNames = const <String>{},
    DateTime? now,
  }) async {
    final convs = await select(aiConversations).get();
    final availableBoundDiaryIds =
        await _availableBoundDiaryIdsForConversations(
          convs,
          excludedNotebookIds: excludedNotebookIds,
          excludedTagNames: excludedTagNames,
          now: now,
        );
    final allowedConvIds = <String>[
      for (final c in convs)
        if (!_isConversationMemoryOff(c.options) &&
            (_conversationBoundDiaryId(c.scope) == null ||
                availableBoundDiaryIds.contains(
                  _conversationBoundDiaryId(c.scope),
                )))
          c.conversationId,
    ];
    if (allowedConvIds.isEmpty) return const <AiMessageRow>[];
    final query = select(aiMessages)
      ..where((t) {
        Expression<bool> pred = t.conversationId.isIn(allowedConvIds);
        if (after != null) {
          if (afterId != null) {
            pred =
                pred &
                (t.createdAt.isBiggerThanValue(after) |
                    (t.createdAt.equals(after) &
                        t.id.isBiggerThanValue(afterId)));
          } else {
            pred = pred & t.createdAt.isBiggerThanValue(after);
          }
        }
        return pred;
      })
      ..orderBy(<OrderClauseGenerator<$AiMessagesTable>>[
        (t) => OrderingTerm.asc(t.createdAt),
        (t) => OrderingTerm.asc(t.id),
      ])
      ..limit(limit);
    return query.get();
  }

  Future<Set<String>> _availableBoundDiaryIdsForConversations(
    List<AiConversationRow> convs, {
    required Set<String> excludedNotebookIds,
    required Set<String> excludedTagNames,
    DateTime? now,
  }) async {
    final bound = <String>{
      for (final c in convs)
        if (_conversationBoundDiaryId(c.scope) case final id?) id,
    };
    if (bound.isEmpty) return const <String>{};
    final headers = await getAvailableAiDiaryHeadersByIds(
      bound,
      excludedNotebookIds: excludedNotebookIds,
      excludedTagNames: excludedTagNames,
      now: now,
    );
    return headers.keys.toSet();
  }
}

String? _conversationBoundDiaryId(String scopeJson) {
  if (scopeJson.trim().isEmpty || scopeJson == '{}') return null;
  try {
    final decoded = jsonDecode(scopeJson);
    if (decoded is Map && decoded['diaryId'] is String) {
      final id = (decoded['diaryId'] as String).trim();
      return id.isEmpty ? null : id;
    }
  } on FormatException {
    return null;
  }
  return null;
}

/// 解码实体的别名 JSON 数组（容错）。
List<String> decodeAiMemoryAliases(String raw) {
  if (raw.trim().isEmpty || raw == '[]') return const <String>[];
  try {
    final decoded = jsonDecode(raw);
    if (decoded is! List) return const <String>[];
    return <String>[
      for (final item in decoded)
        if (item is String && item.trim().isNotEmpty) item.trim(),
    ];
  } on FormatException {
    return const <String>[];
  }
}

List<String> _normalizeAliases(String name, Iterable<String> aliases) {
  final canonical = name.trim().toLowerCase();
  final seen = <String>{if (canonical.isNotEmpty) canonical};
  final result = <String>[];
  for (final raw in aliases) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) continue;
    if (seen.add(trimmed.toLowerCase())) {
      result.add(trimmed);
    }
  }
  return result;
}

String _clipEntitySummary(String raw) {
  final trimmed = raw.trim();
  if (trimmed.length <= kAiMemoryMaxEntitySummaryLength) return trimmed;
  return trimmed.substring(0, kAiMemoryMaxEntitySummaryLength);
}

bool _isConversationMemoryOff(String optionsJson) {
  if (optionsJson.trim().isEmpty || optionsJson == '{}') return false;
  try {
    final decoded = jsonDecode(optionsJson);
    return decoded is Map && decoded['memoryOff'] == true;
  } on FormatException {
    return false;
  }
}

String _compactSnippet(String raw, {int maxChars = 180}) {
  final compact = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (compact.length <= maxChars) return compact;
  return '${compact.substring(0, maxChars)}…';
}
