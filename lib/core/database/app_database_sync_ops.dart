part of 'app_database.dart';

/// 局域网同步的数据库读写（规格见 docs/lan_sync.md §1、§6）。
///
/// - 读：[readSyncRows] 在一个事务里读出规范化所需的全部原始行（一致的快照），
///   结果是纯 Dart 的 [SyncRawSnapshot]，可以整批送进 `Isolate.run`；
/// - 写：`app_database_sync_writes.dart`（按原值写入与关联清理）与
///   `app_database_sync_order.dart`（顺序列表重排），由 `SyncApplier` 放进
///   同一个事务。
///
/// 读取一律用原始 SQL 而不是 Drift 的 `select`：要的是库里实际存的值（时间是
/// Unix 秒、布尔是 0/1），原始列指纹按它计算；也省掉一万篇日记逐行构造
/// [DateTime] 与数据类的开销。日记不读 `content_text`（由正文推出，不参与哈希）。
mixin _AppDatabaseSyncOps on _$AppDatabase {
  /// 在一个事务里读出日记、标签、标签关联、日记本、成员关系、留言、模板、
  /// 纪念日、这天的心情、待办清单、待办、专注记录、AI 记忆与实体、AI 回顾、
  /// AI 读后回应、草稿箱的原始行。AI 对话与消息不同步，不读。
  Future<SyncRawSnapshot> readSyncRows() {
    return transaction(() async {
      final diaryRows = await customSelect(
        'SELECT id, diary_id, title, content, cover, metadata, created_at, '
        'updated_at, is_archived, archived_at, is_pinned, capsule_unlock_at, '
        'capsule_locked_at, is_deleted, deleted_at FROM diaries',
      ).get();
      final tagRows = await customSelect(
        'SELECT id, name, color FROM tags',
      ).get();
      final diaryTagRows = await customSelect(
        'SELECT diary_id, tag_id FROM diary_tags',
      ).get();
      final notebookRows = await customSelect(
        'SELECT id, notebook_id, name, kind, visibility, payload, sort_order, '
        'is_pinned, is_closed, created_at, updated_at, parent_id FROM notebooks',
      ).get();
      final membershipRows = await customSelect(
        'SELECT diary_id, notebook_id, chapter_id, position, added_at '
        'FROM diary_notebooks',
      ).get();
      final commentRows = await customSelect(
        'SELECT id, comment_id, diary_id, content, mood, created_at, edited_at, '
        'images, delta, quote FROM diary_comments',
      ).get();
      final templateRows = await customSelect(
        'SELECT id, template_id, name, payload, sort_order, created_at, '
        'updated_at FROM diary_templates',
      ).get();
      final anniversaryRows = await customSelect(
        'SELECT id, anniversary_id, title, base_date, recurrence, lunar_year, '
        'lunar_month, lunar_day, linked_diary_id, note, is_pinned, metadata, '
        'created_at, updated_at FROM anniversaries',
      ).get();
      final dayMoodRows = await customSelect(
        'SELECT day, mood, updated_at FROM day_moods',
      ).get();
      final todoListRows = await customSelect(
        'SELECT id, list_id, name, color_key, icon_key, sort_order, metadata, '
        'created_at, updated_at FROM todo_lists',
      ).get();
      final todoRows = await customSelect(
        'SELECT id, todo_id, list_id, title, note, priority, due_date, '
        'due_minute, reminders, "repeat", steps, completed_at, snoozed_until, '
        'linked_diary_id, sort_order, metadata, created_at, updated_at, habit '
        'FROM todos',
      ).get();
      final checkinRows = await customSelect(
        'SELECT id, checkin_id, todo_id, day, value, kind, metadata, '
        'created_at FROM todo_checkins',
      ).get();
      final focusRows = await customSelect(
        'SELECT id, session_id, todo_id, started_at, ended_at, '
        'planned_seconds, focused_seconds, outcome, metadata '
        'FROM todo_focus_sessions',
      ).get();
      final memoryEntityRows = await customSelect(
        'SELECT id, entity_id, kind, name, aliases, relation, summary, '
        'status, origin, pinned, created_at, updated_at, deleted_at '
        'FROM ai_memory_entities',
      ).get();
      final memoryRows = await customSelect(
        'SELECT id, memory_id, kind, entity_id, content, attrs, origin, '
        'authority, confidence, importance, status, pinned, sensitive, '
        'valid_from, valid_to, observed_at, superseded_by, created_at, '
        'updated_at, deleted_at FROM ai_memories',
      ).get();
      final memorySourceRows = await customSelect(
        'SELECT memory_id, source_kind, source_id, quote, created_at '
        'FROM ai_memory_sources',
      ).get();
      final recapRows = await customSelect(
        'SELECT id, result_id, period_start, period_end, scope, title, '
        'content, persona_id, meta, created_at FROM ai_results '
        'WHERE kind = ?',
        variables: <Variable<Object>>[Variable.withString(AiResultKind.recap)],
      ).get();
      final replyRows = await customSelect(
        'SELECT id, result_id, diary_id, content, persona_id, meta, created_at '
        'FROM ai_results '
        "WHERE kind = ? AND diary_id IS NOT NULL AND diary_id != ''",
        variables: <Variable<Object>>[Variable.withString(AiResultKind.reply)],
      ).get();
      final draftRows = await customSelect(
        'SELECT id, draft_id, title, content_text, payload, created_at, '
        'updated_at FROM diary_drafts',
      ).get();

      return SyncRawSnapshot(
        diaries: <SyncRawDiary>[
          for (final row in diaryRows)
            SyncRawDiary(
              localId: _syncInt(row.data['id']),
              diaryId: row.data['diary_id'] as String,
              title: row.data['title'] as String,
              content: row.data['content'] as String,
              cover: row.data['cover'] as String?,
              metadata: row.data['metadata'] as String,
              createdAt: _syncInt(row.data['created_at']),
              updatedAt: _syncInt(row.data['updated_at']),
              isArchived: _syncBool(row.data['is_archived']),
              archivedAt: _syncIntOrNull(row.data['archived_at']),
              isPinned: _syncBool(row.data['is_pinned']),
              capsuleUnlockAt: _syncIntOrNull(row.data['capsule_unlock_at']),
              capsuleLockedAt: _syncIntOrNull(row.data['capsule_locked_at']),
              isDeleted: _syncBool(row.data['is_deleted']),
              deletedAt: _syncIntOrNull(row.data['deleted_at']),
            ),
        ],
        tags: <SyncRawTag>[
          for (final row in tagRows)
            SyncRawTag(
              localId: _syncInt(row.data['id']),
              name: row.data['name'] as String,
              color: _syncInt(row.data['color']),
            ),
        ],
        diaryTags: <SyncRawDiaryTag>[
          for (final row in diaryTagRows)
            SyncRawDiaryTag(
              diaryLocalId: _syncInt(row.data['diary_id']),
              tagLocalId: _syncInt(row.data['tag_id']),
            ),
        ],
        notebooks: <SyncRawNotebook>[
          for (final row in notebookRows)
            SyncRawNotebook(
              localId: _syncInt(row.data['id']),
              notebookId: row.data['notebook_id'] as String,
              name: row.data['name'] as String,
              kind: row.data['kind'] as String,
              visibility: row.data['visibility'] as String,
              payload: row.data['payload'] as String,
              sortOrder: _syncInt(row.data['sort_order']),
              isPinned: _syncBool(row.data['is_pinned']),
              isClosed: _syncBool(row.data['is_closed']),
              createdAt: _syncInt(row.data['created_at']),
              updatedAt: _syncInt(row.data['updated_at']),
              parentId: row.data['parent_id'] as String?,
            ),
        ],
        memberships: <SyncRawMembership>[
          for (final row in membershipRows)
            SyncRawMembership(
              diaryLocalId: _syncInt(row.data['diary_id']),
              notebookLocalId: _syncInt(row.data['notebook_id']),
              chapterId: row.data['chapter_id'] as String?,
              position: _syncInt(row.data['position']),
              addedAt: _syncInt(row.data['added_at']),
            ),
        ],
        comments: <SyncRawComment>[
          for (final row in commentRows)
            SyncRawComment(
              localId: _syncInt(row.data['id']),
              commentId: row.data['comment_id'] as String,
              diaryId: row.data['diary_id'] as String,
              content: row.data['content'] as String,
              mood: row.data['mood'] as String?,
              createdAt: _syncInt(row.data['created_at']),
              editedAt: _syncIntOrNull(row.data['edited_at']),
              images: row.data['images'] as String?,
              delta: row.data['delta'] as String?,
              quote: row.data['quote'] as String?,
            ),
        ],
        templates: <SyncRawTemplate>[
          for (final row in templateRows)
            SyncRawTemplate(
              localId: _syncInt(row.data['id']),
              templateId: row.data['template_id'] as String,
              name: row.data['name'] as String,
              payload: row.data['payload'] as String,
              sortOrder: _syncInt(row.data['sort_order']),
              createdAt: _syncInt(row.data['created_at']),
              updatedAt: _syncInt(row.data['updated_at']),
            ),
        ],
        anniversaries: <SyncRawAnniversary>[
          for (final row in anniversaryRows)
            SyncRawAnniversary(
              localId: _syncInt(row.data['id']),
              anniversaryId: row.data['anniversary_id'] as String,
              title: row.data['title'] as String,
              baseDate: row.data['base_date'] as String,
              recurrence: row.data['recurrence'] as String,
              lunarYear: _syncIntOrNull(row.data['lunar_year']),
              lunarMonth: _syncIntOrNull(row.data['lunar_month']),
              lunarDay: _syncIntOrNull(row.data['lunar_day']),
              linkedDiaryId: row.data['linked_diary_id'] as String?,
              note: row.data['note'] as String,
              isPinned: _syncBool(row.data['is_pinned']),
              metadata: row.data['metadata'] as String,
              createdAt: _syncInt(row.data['created_at']),
              updatedAt: _syncInt(row.data['updated_at']),
            ),
        ],
        dayMoods: <SyncRawDayMood>[
          for (final row in dayMoodRows)
            SyncRawDayMood(
              day: row.data['day'] as String,
              mood: row.data['mood'] as String,
              updatedAt: _syncInt(row.data['updated_at']),
            ),
        ],
        todoLists: <SyncRawTodoList>[
          for (final row in todoListRows)
            SyncRawTodoList(
              localId: _syncInt(row.data['id']),
              listId: row.data['list_id'] as String,
              name: row.data['name'] as String,
              colorKey: row.data['color_key'] as String,
              iconKey: row.data['icon_key'] as String,
              sortOrder: _syncReal(row.data['sort_order']),
              metadata: row.data['metadata'] as String,
              createdAt: _syncInt(row.data['created_at']),
              updatedAt: _syncInt(row.data['updated_at']),
            ),
        ],
        todos: <SyncRawTodo>[
          for (final row in todoRows)
            SyncRawTodo(
              localId: _syncInt(row.data['id']),
              todoId: row.data['todo_id'] as String,
              listId: row.data['list_id'] as String?,
              title: row.data['title'] as String,
              note: row.data['note'] as String,
              priority: _syncInt(row.data['priority']),
              dueDate: row.data['due_date'] as String?,
              dueMinute: _syncIntOrNull(row.data['due_minute']),
              reminders: row.data['reminders'] as String,
              repeat: row.data['repeat'] as String?,
              steps: row.data['steps'] as String,
              completedAt: _syncIntOrNull(row.data['completed_at']),
              snoozedUntil: _syncIntOrNull(row.data['snoozed_until']),
              linkedDiaryId: row.data['linked_diary_id'] as String?,
              sortOrder: _syncReal(row.data['sort_order']),
              metadata: row.data['metadata'] as String,
              createdAt: _syncInt(row.data['created_at']),
              updatedAt: _syncInt(row.data['updated_at']),
              habit: row.data['habit'] as String?,
            ),
        ],
        todoCheckins: <SyncRawTodoCheckin>[
          for (final row in checkinRows)
            SyncRawTodoCheckin(
              localId: _syncInt(row.data['id']),
              checkinId: row.data['checkin_id'] as String,
              todoId: row.data['todo_id'] as String,
              day: row.data['day'] as String,
              value: _syncReal(row.data['value']),
              kind: row.data['kind'] as String,
              metadata: row.data['metadata'] as String,
              createdAt: _syncInt(row.data['created_at']),
            ),
        ],
        todoFocusSessions: <SyncRawTodoFocus>[
          for (final row in focusRows)
            SyncRawTodoFocus(
              localId: _syncInt(row.data['id']),
              sessionId: row.data['session_id'] as String,
              todoId: row.data['todo_id'] as String?,
              startedAt: _syncInt(row.data['started_at']),
              endedAt: _syncInt(row.data['ended_at']),
              plannedSeconds: _syncInt(row.data['planned_seconds']),
              focusedSeconds: _syncInt(row.data['focused_seconds']),
              outcome: row.data['outcome'] as String,
              metadata: row.data['metadata'] as String,
            ),
        ],
        aiMemoryEntities: <SyncRawAiMemoryEntity>[
          for (final row in memoryEntityRows)
            SyncRawAiMemoryEntity(
              localId: _syncInt(row.data['id']),
              entityId: row.data['entity_id'] as String,
              kind: row.data['kind'] as String,
              name: row.data['name'] as String,
              aliases: row.data['aliases'] as String,
              relation: row.data['relation'] as String?,
              summary: row.data['summary'] as String,
              status: row.data['status'] as String,
              origin: row.data['origin'] as String,
              pinned: _syncBool(row.data['pinned']),
              createdAt: _syncInt(row.data['created_at']),
              updatedAt: _syncInt(row.data['updated_at']),
              deletedAt: _syncIntOrNull(row.data['deleted_at']),
            ),
        ],
        aiMemories: <SyncRawAiMemory>[
          for (final row in memoryRows)
            SyncRawAiMemory(
              localId: _syncInt(row.data['id']),
              memoryId: row.data['memory_id'] as String,
              kind: row.data['kind'] as String,
              entityId: row.data['entity_id'] as String?,
              content: row.data['content'] as String,
              attrs: row.data['attrs'] as String,
              origin: row.data['origin'] as String,
              authority: _syncInt(row.data['authority']),
              confidence: row.data['confidence'] == null
                  ? null
                  : _syncReal(row.data['confidence']),
              importance: _syncInt(row.data['importance']),
              status: row.data['status'] as String,
              pinned: _syncBool(row.data['pinned']),
              sensitive: _syncBool(row.data['sensitive']),
              validFrom: _syncIntOrNull(row.data['valid_from']),
              validTo: _syncIntOrNull(row.data['valid_to']),
              observedAt: _syncInt(row.data['observed_at']),
              supersededBy: row.data['superseded_by'] as String?,
              createdAt: _syncInt(row.data['created_at']),
              updatedAt: _syncInt(row.data['updated_at']),
              deletedAt: _syncIntOrNull(row.data['deleted_at']),
            ),
        ],
        aiMemorySources: <SyncRawAiMemorySource>[
          for (final row in memorySourceRows)
            SyncRawAiMemorySource(
              memoryId: row.data['memory_id'] as String,
              sourceKind: row.data['source_kind'] as String,
              sourceId: row.data['source_id'] as String,
              quote: row.data['quote'] as String?,
              createdAt: _syncInt(row.data['created_at']),
            ),
        ],
        aiRecaps: <SyncRawAiRecap>[
          for (final row in recapRows)
            SyncRawAiRecap(
              localId: _syncInt(row.data['id']),
              resultId: row.data['result_id'] as String,
              periodStart: _syncIntOrNull(row.data['period_start']),
              periodEnd: _syncIntOrNull(row.data['period_end']),
              scope: row.data['scope'] as String,
              title: row.data['title'] as String,
              content: row.data['content'] as String,
              personaId: row.data['persona_id'] as String?,
              meta: row.data['meta'] as String,
              createdAt: _syncInt(row.data['created_at']),
            ),
        ],
        aiReplies: <SyncRawAiReply>[
          for (final row in replyRows)
            SyncRawAiReply(
              localId: _syncInt(row.data['id']),
              resultId: row.data['result_id'] as String,
              diaryId: row.data['diary_id'] as String,
              content: row.data['content'] as String,
              personaId: row.data['persona_id'] as String?,
              meta: row.data['meta'] as String,
              createdAt: _syncInt(row.data['created_at']),
            ),
        ],
        diaryDrafts: <SyncRawDiaryDraft>[
          for (final row in draftRows)
            SyncRawDiaryDraft(
              localId: _syncInt(row.data['id']),
              draftId: row.data['draft_id'] as String,
              title: row.data['title'] as String,
              contentText: row.data['content_text'] as String,
              payload: row.data['payload'] as String,
              createdAt: _syncInt(row.data['created_at']),
              updatedAt: _syncInt(row.data['updated_at']),
            ),
        ],
      );
    });
  }
}

/// SQLite 整数列读出来是 int；损坏数据里偶尔是浮点数，按截断取整。
int _syncInt(Object? value) => (value as num).toInt();

int? _syncIntOrNull(Object? value) => value == null ? null : _syncInt(value);

/// REAL 列（待办的 `sort_order`）：SQLite 对整值浮点数可能按整数存、读出
/// 时偶尔是 int（如原始 SQL 写入的整数），一律转成浮点数，规范值才不会
/// 在 `1` 与 `1.0` 之间摇摆。
double _syncReal(Object? value) => (value as num).toDouble();

/// Drift 的布尔列存 0/1。
bool _syncBool(Object? value) => value is bool ? value : _syncInt(value) != 0;
