part of 'app_database.dart';

/// 一次对话连同它的全部消息（删除对话的撤销用）。
class AiConversationSnapshot {
  const AiConversationSnapshot(this.conversation, this.messages);

  final AiConversationRow conversation;
  final List<AiMessageRow> messages;
}

/// 一段对话末尾若干条消息的窗口（超长对话按需向上分页）。
class AiMessageWindow {
  const AiMessageWindow({required this.messages, required this.hasMore});

  /// 按时间新 → 旧排列（索引 0 为最新消息，直接喂给反向消息视口）。
  final List<AiMessageRow> messages;

  /// 数据库里是否还有更早的消息尚未加载。
  final bool hasMore;
}

/// AI 记录（对话、消息、回应、回顾）的读写。
///
/// 输入：对话页、预览页回应区、回顾页与设置页的读写；输出：drift watch
/// 流与一次性读取。删除是硬删除，撤销由调用方持有被删的整行、经
/// `restore*` 原样写回（与留言同一做法）。
///
/// 对话、消息与读后回应不参与局域网同步；AI 回顾（`kind = 'recap'`）纳入
/// 同步（由 `app_database_sync_ops.dart` / `app_database_sync_writes.dart` 读写），
/// 回顾生成后不可编辑、删除经撤销提示窗口保护，无需登记编辑会话。读取回应时
/// 不过滤私密：调用方（预览页）已经拿到了这篇日记，说明它来自允许看到它的范围。
mixin _AppDatabaseAiOps on _$AppDatabase, _AppDatabaseAiMemoryCascadeOps {
  // ---------------------------------------------------------------- 对话

  /// 全部对话：置顶在前，其余按最近更新排序；[query] 非空时按标题或消息
  /// 内容匹配（LIKE，不区分大小写的 ASCII）。
  Stream<List<AiConversationRow>> watchAiConversations({String query = ''}) {
    final trimmed = query.trim();
    final select = this.select(aiConversations);
    if (trimmed.isNotEmpty) {
      final pattern = '%${_escapeAiLike(trimmed)}%';
      select.where(
        (t) =>
            t.title.like(pattern, escapeChar: r'\') |
            t.conversationId.isInQuery(
              selectOnly(aiMessages)
                ..addColumns(<Expression<Object>>[aiMessages.conversationId])
                ..where(aiMessages.content.like(pattern, escapeChar: r'\')),
            ),
      );
    }
    select.orderBy(<OrderClauseGenerator<$AiConversationsTable>>[
      (t) => OrderingTerm.desc(t.pinned),
      (t) => OrderingTerm.desc(t.updatedAt),
      (t) => OrderingTerm.desc(t.id),
    ]);
    return select.watch();
  }

  Stream<AiConversationRow?> watchAiConversation(String conversationId) {
    return (select(aiConversations)
          ..where((t) => t.conversationId.equals(conversationId)))
        .watchSingleOrNull();
  }

  Future<AiConversationRow?> getAiConversation(String conversationId) {
    return (select(
      aiConversations,
    )..where((t) => t.conversationId.equals(conversationId))).getSingleOrNull();
  }

  /// 新建一次对话，返回它的业务 id。
  Future<String> createAiConversation({
    String title = '',
    String? personaId,
    String scopeJson = '{}',
    String optionsJson = '{}',
    DateTime? now,
  }) async {
    final id = _newBusinessUuid();
    final time = now ?? DateTime.now();
    await into(aiConversations).insert(
      AiConversationsCompanion.insert(
        conversationId: id,
        title: Value(title),
        personaId: Value(personaId),
        scope: Value(scopeJson),
        options: Value(optionsJson),
        createdAt: time,
        updatedAt: time,
      ),
    );
    return id;
  }

  /// 改写对话的标题、人设、范围、回答选项或置顶。改名、置顶与换模型 /
  /// 思考强度不刷新更新时间（不让它跳到列表最前），换人设与范围算一次活动。
  Future<void> updateAiConversation(
    String conversationId, {
    String? title,
    Object? personaId = _aiUnset,
    String? scopeJson,
    String? optionsJson,
    bool? pinned,
  }) {
    final touches = scopeJson != null || !identical(personaId, _aiUnset);
    return (update(
      aiConversations,
    )..where((t) => t.conversationId.equals(conversationId))).write(
      AiConversationsCompanion(
        title: title == null ? const Value.absent() : Value(title),
        personaId: identical(personaId, _aiUnset)
            ? const Value.absent()
            : Value(personaId as String?),
        scope: scopeJson == null ? const Value.absent() : Value(scopeJson),
        options: optionsJson == null
            ? const Value.absent()
            : Value(optionsJson),
        pinned: pinned == null ? const Value.absent() : Value(pinned),
        updatedAt: touches ? Value(DateTime.now()) : const Value.absent(),
      ),
    );
  }

  /// 最近活动的那段对话的回答选项 JSON（新对话沿用上一次的模型与思考
  /// 强度）；还没有对话时为 null。
  Future<String?> latestAiConversationOptions() async {
    final row =
        await (select(aiConversations)
              ..orderBy(<OrderClauseGenerator<$AiConversationsTable>>[
                (t) => OrderingTerm.desc(t.updatedAt),
                (t) => OrderingTerm.desc(t.id),
              ])
              ..limit(1))
            .getSingleOrNull();
    return row?.options;
  }

  /// 删除对话与它的消息，返回整份快照（供撤销）；不存在时返回 null。
  Future<AiConversationSnapshot?> deleteAiConversation(String conversationId) {
    return transaction(() async {
      final row = await getAiConversation(conversationId);
      if (row == null) return null;
      final messages = await (select(
        aiMessages,
      )..where((t) => t.conversationId.equals(conversationId))).get();
      await (delete(
        aiMessages,
      )..where((t) => t.conversationId.equals(conversationId))).go();
      await (delete(aiConversations)..where((t) => t.id.equals(row.id))).go();
      await _cascadeDeleteMessagesMemories(messages.map((m) => m.messageId));
      return AiConversationSnapshot(row, messages);
    });
  }

  /// 撤销删除对话：原样写回对话与消息。
  Future<void> restoreAiConversation(AiConversationSnapshot snapshot) {
    return transaction(() async {
      await into(
        aiConversations,
      ).insertOnConflictUpdate(snapshot.conversation.toCompanion(false));
      for (final message in snapshot.messages) {
        await into(
          aiMessages,
        ).insertOnConflictUpdate(message.toCompanion(false));
      }
    });
  }

  // ---------------------------------------------------------------- 消息

  /// 某次对话的消息，按时间旧 → 新。
  Stream<List<AiMessageRow>> watchAiMessages(String conversationId) {
    return (select(aiMessages)
          ..where((t) => t.conversationId.equals(conversationId))
          ..orderBy(<OrderClauseGenerator<$AiMessagesTable>>[
            (t) => OrderingTerm.asc(t.createdAt),
            (t) => OrderingTerm.asc(t.id),
          ]))
        .watch();
  }

  /// 某次对话最近 [limit] 条消息，按时间新 → 旧返回，附带是否还有更早记录。
  ///
  /// 走 `(conversation_id, created_at)` 联合索引从尾部倒扫，即使单段对话
  /// 有数千条消息，首次打开也只需读取最近一屏窗口（`limit + 1` 行）。
  Stream<AiMessageWindow> watchAiMessagesTail(
    String conversationId, {
    required int limit,
  }) {
    final safeLimit = limit < 1 ? 1 : limit;
    return (select(aiMessages)
          ..where((t) => t.conversationId.equals(conversationId))
          ..orderBy(<OrderClauseGenerator<$AiMessagesTable>>[
            (t) => OrderingTerm.desc(t.createdAt),
            (t) => OrderingTerm.desc(t.id),
          ])
          ..limit(safeLimit + 1))
        .watch()
        .map((rows) {
          final hasMore = rows.length > safeLimit;
          return AiMessageWindow(
            messages: hasMore ? rows.sublist(0, safeLimit) : rows,
            hasMore: hasMore,
          );
        });
  }

  /// 每段对话最近一条非空消息的简短摘要（单次查询，供历史抽屉展示两行预览，
  /// 避免 N+1 查询或整表读取长正文）。
  Stream<Map<String, String>> watchAiConversationSnippets() {
    return customSelect(
      '''
SELECT conversation_id, SUBSTR(TRIM(content), 1, 140) AS snippet
FROM (
  SELECT conversation_id, content,
    ROW_NUMBER() OVER (
      PARTITION BY conversation_id
      ORDER BY created_at DESC, id DESC
    ) AS rn
  FROM ai_messages
  WHERE LENGTH(TRIM(content)) > 0
)
WHERE rn = 1
''',
      readsFrom: <ResultSetImplementation<HasResultSet, dynamic>>{aiMessages},
    ).watch().map((rows) {
      final result = <String, String>{};
      for (final row in rows) {
        final id = row.read<String>('conversation_id');
        final raw = row.read<String>('snippet');
        final compact = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
        if (compact.isNotEmpty) result[id] = compact;
      }
      return result;
    });
  }

  Future<List<AiMessageRow>> getAiMessages(String conversationId) {
    return (select(aiMessages)
          ..where((t) => t.conversationId.equals(conversationId))
          ..orderBy(<OrderClauseGenerator<$AiMessagesTable>>[
            (t) => OrderingTerm.asc(t.createdAt),
            (t) => OrderingTerm.asc(t.id),
          ]))
        .get();
  }

  /// 追加一条消息并刷新对话的更新时间，返回消息的业务 id。[imagesJson]
  /// 为用户附图（`encodeAiMessageImages` 的结果，没有图片为 null）。
  Future<String> addAiMessage({
    required String conversationId,
    required String role,
    required String content,
    String reasoning = '',
    String citationsJson = '[]',
    String metaJson = '{}',
    String status = AiMessageStatus.done,
    String stepsJson = '[]',
    String? imagesJson,
    DateTime? now,
  }) {
    final id = _newBusinessUuid();
    final time = now ?? DateTime.now();
    return transaction(() async {
      await into(aiMessages).insert(
        AiMessagesCompanion.insert(
          messageId: id,
          conversationId: conversationId,
          role: role,
          content: Value(content),
          reasoning: Value(reasoning),
          citations: Value(citationsJson),
          meta: Value(metaJson),
          status: Value(status),
          steps: Value(stepsJson),
          images: Value(imagesJson),
          createdAt: time,
        ),
      );
      await (update(aiConversations)
            ..where((t) => t.conversationId.equals(conversationId)))
          .write(AiConversationsCompanion(updatedAt: Value(time)));
      return id;
    });
  }

  /// 改写一条消息（流式生成结束时写入最终内容与状态）。
  Future<void> updateAiMessage(
    String messageId, {
    String? content,
    String? reasoning,
    String? citationsJson,
    String? metaJson,
    String? status,
    String? stepsJson,
  }) {
    return (update(
      aiMessages,
    )..where((t) => t.messageId.equals(messageId))).write(
      AiMessagesCompanion(
        content: content == null ? const Value.absent() : Value(content),
        reasoning: reasoning == null ? const Value.absent() : Value(reasoning),
        citations: citationsJson == null
            ? const Value.absent()
            : Value(citationsJson),
        meta: metaJson == null ? const Value.absent() : Value(metaJson),
        status: status == null ? const Value.absent() : Value(status),
        steps: stepsJson == null ? const Value.absent() : Value(stepsJson),
      ),
    );
  }

  /// 编辑并重发问题：在**一个事务**里删掉 [deleteMessageIds]（旧问题与它
  /// 之后的回答），再追加新问题（带着 [imagesJson] 与记着图片编号的
  /// [metaJson]），返回新问题的业务 id。
  ///
  /// 为什么要同一事务：旧问题的附图要原样交给新问题。分两步时，删掉旧问题
  /// 之后、写入新问题之前这些图片没有任何引用，此时恰好跑一轮媒体回收
  /// （文件早就写好、过了宽限期）就会把它们当孤儿删掉。
  Future<String> replaceAiQuestion({
    required String conversationId,
    required Iterable<String> deleteMessageIds,
    required String content,
    String? imagesJson,
    String metaJson = '{}',
    DateTime? now,
  }) {
    final ids = deleteMessageIds.toList(growable: false);
    return transaction(() async {
      if (ids.isNotEmpty) {
        await (delete(aiMessages)..where((t) => t.messageId.isIn(ids))).go();
        await _cascadeDeleteMessagesMemories(ids);
      }
      return addAiMessage(
        conversationId: conversationId,
        role: AiMessageRole.user,
        content: content,
        imagesJson: imagesJson,
        metaJson: metaJson,
        now: now,
      );
    });
  }

  /// 删除一组消息（重新生成、编辑重发时删掉它们之后的回答）。
  Future<void> deleteAiMessages(Iterable<String> messageIds) {
    final ids = messageIds.toList(growable: false);
    if (ids.isEmpty) return Future<void>.value();
    return transaction(() async {
      await (delete(aiMessages)..where((t) => t.messageId.isIn(ids))).go();
      await _cascadeDeleteMessagesMemories(ids);
    });
  }

  // ---------------------------------------------------------------- 结果

  /// 写一份回应或回顾，返回业务 id。
  Future<String> addAiResult({
    required String kind,
    required String content,
    String? diaryId,
    DateTime? periodStart,
    DateTime? periodEnd,
    String scopeJson = '{}',
    String title = '',
    String? personaId,
    String metaJson = '{}',
    DateTime? now,
  }) async {
    final id = _newBusinessUuid();
    await into(aiResults).insert(
      AiResultsCompanion.insert(
        resultId: id,
        kind: kind,
        content: content,
        diaryId: Value(diaryId),
        periodStart: Value(periodStart),
        periodEnd: Value(periodEnd),
        scope: Value(scopeJson),
        title: Value(title),
        personaId: Value(personaId),
        meta: Value(metaJson),
        createdAt: now ?? DateTime.now(),
      ),
    );
    return id;
  }

  /// 某篇日记的读后回应，按时间旧 → 新；同秒内按跨设备稳定的业务
  /// `resultId` 排序，避免同步后各端展示顺序不一致。
  Stream<List<AiResultRow>> watchAiRepliesForDiary(String diaryId) {
    return (select(aiResults)
          ..where(
            (t) =>
                t.kind.equals(AiResultKind.reply) & t.diaryId.equals(diaryId),
          )
          ..orderBy(<OrderClauseGenerator<$AiResultsTable>>[
            (t) => OrderingTerm.asc(t.createdAt),
            (t) => OrderingTerm.asc(t.resultId),
          ]))
        .watch();
  }

  /// 最近的回顾（新 → 旧）。
  Stream<List<AiResultRow>> watchAiRecaps({int? limit}) {
    final query = select(aiResults)
      ..where((t) => t.kind.equals(AiResultKind.recap))
      ..orderBy(<OrderClauseGenerator<$AiResultsTable>>[
        (t) => OrderingTerm.desc(t.createdAt),
        (t) => OrderingTerm.desc(t.id),
      ]);
    if (limit != null) query.limit(limit);
    return query.watch();
  }

  Stream<AiResultRow?> watchAiResult(String resultId) {
    return (select(
      aiResults,
    )..where((t) => t.resultId.equals(resultId))).watchSingleOrNull();
  }

  /// 删除并返回被删的整行（供撤销）；不存在时返回 null。
  Future<AiResultRow?> deleteAiResult(String resultId) {
    return transaction(() async {
      final row = await (select(
        aiResults,
      )..where((t) => t.resultId.equals(resultId))).getSingleOrNull();
      if (row != null) {
        await (delete(aiResults)..where((t) => t.id.equals(row.id))).go();
      }
      return row;
    });
  }

  Future<void> restoreAiResult(AiResultRow row) {
    return into(aiResults).insertOnConflictUpdate(row.toCompanion(false));
  }

  // ---------------------------------------------------------------- 整体

  /// 三张表的总条数（设置页“清除全部 AI 记录”的说明用）。
  Stream<int> watchAiRecordCount() {
    return customSelect(
      'SELECT (SELECT COUNT(*) FROM ai_conversations) + '
      '(SELECT COUNT(*) FROM ai_results) AS n',
      readsFrom: <ResultSetImplementation<HasResultSet, dynamic>>{
        aiConversations,
        aiResults,
      },
    ).watchSingle().map((row) => row.read<int>('n'));
  }

  /// 清除全部 AI 记录（不可撤销，调用方先确认）。
  Future<void> clearAllAiRecords() {
    return transaction(() async {
      await delete(aiMessages).go();
      await delete(aiConversations).go();
      await delete(aiResults).go();
      // 对话消息已清空，清理指向已删消息的记忆来源行（记忆条目本身按决策 D7 保留）。
      await (delete(aiMemorySources)..where(
            (t) =>
                t.sourceKind.equals(AiMemorySourceKind.message.wire) |
                t.sourceKind.equals(AiMemorySourceKind.recap.wire),
          ))
          .go();
    });
  }
}

const Object _aiUnset = Object();

String _escapeAiLike(String value) =>
    value.replaceAll(r'\', r'\\').replaceAll('%', r'\%').replaceAll('_', r'\_');
