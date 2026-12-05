part of 'app_database.dart';

/// 历史版本迁移实现。
///
/// 单独拆分迁移逻辑，避免主数据库文件被一次性历史 SQL 细节淹没。
mixin _AppDatabaseMigrations
    on
        _$AppDatabase,
        _AppDatabaseDiaryQueries,
        _AppDatabaseDiaryWrites,
        _AppDatabaseAiMemoryEntityOps {
  Future<void> _migrateDiariesAddBusinessId() async {
    await customStatement('PRAGMA foreign_keys = OFF');
    await transaction(() async {
      await customStatement('ALTER TABLE diaries RENAME TO diaries_old');
      await customStatement('''
CREATE TABLE diaries (
  id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
  diary_id TEXT NOT NULL UNIQUE,
  title TEXT NOT NULL DEFAULT '',
  content TEXT NOT NULL,
  content_text TEXT NOT NULL,
  cover TEXT NULL,
  metadata TEXT NOT NULL DEFAULT '{}',
  created_at INTEGER NOT NULL,
  updated_at INTEGER NOT NULL,
  is_archived INTEGER NOT NULL DEFAULT 0,
  archived_at INTEGER NULL,
  is_pinned INTEGER NOT NULL DEFAULT 0,
  capsule_unlock_at INTEGER NULL,
  capsule_locked_at INTEGER NULL,
  is_deleted INTEGER NOT NULL DEFAULT 0,
  deleted_at INTEGER NULL
)
''');

      final rows = await customSelect('''
SELECT
  id,
  title,
  content,
  content_text,
  NULL AS cover,
  metadata,
  created_at,
  updated_at,
  0 AS is_archived,
  NULL AS archived_at,
  0 AS is_pinned,
  NULL AS capsule_unlock_at,
  NULL AS capsule_locked_at,
  is_deleted,
  deleted_at
FROM diaries_old
ORDER BY id
''').get();

      for (final row in rows) {
        await into(diaries).insert(
          DiariesCompanion(
            id: Value<int>(row.read<int>('id')),
            diaryId: Value<String>(_generateDiaryId()),
            title: Value<String>(row.read<String>('title')),
            content: Value<String>(row.read<String>('content')),
            contentText: Value<String>(row.read<String>('content_text')),
            cover: Value<String?>(row.readNullable<String>('cover')),
            metadata: Value<String>(row.read<String>('metadata')),
            createdAt: Value<DateTime>(_readDateTime(row, 'created_at')),
            updatedAt: Value<DateTime>(_readDateTime(row, 'updated_at')),
            isArchived: Value<bool>(_readBool(row, 'is_archived')),
            archivedAt: Value<DateTime?>(
              _readNullableDateTime(row, 'archived_at'),
            ),
            isPinned: Value<bool>(_readBool(row, 'is_pinned')),
            capsuleUnlockAt: Value<DateTime?>(
              _readNullableDateTime(row, 'capsule_unlock_at'),
            ),
            capsuleLockedAt: Value<DateTime?>(
              _readNullableDateTime(row, 'capsule_locked_at'),
            ),
            isDeleted: Value<bool>(_readBool(row, 'is_deleted')),
            deletedAt: Value<DateTime?>(
              _readNullableDateTime(row, 'deleted_at'),
            ),
          ),
        );
      }

      await customStatement('DROP TABLE diaries_old');
    });
    await customStatement('PRAGMA foreign_keys = ON');
  }

  Future<void> _migrateDiariesAddArchiveFields() async {
    await customStatement('''
ALTER TABLE diaries
ADD COLUMN is_archived INTEGER NOT NULL DEFAULT 0
''');
    await customStatement('''
ALTER TABLE diaries
ADD COLUMN archived_at INTEGER NULL
''');
  }

  Future<void> _migrateDiariesAddCoverField() async {
    await customStatement('''
ALTER TABLE diaries
ADD COLUMN cover TEXT NULL
''');
  }

  Future<void> _migrateDiariesAddPinnedField() async {
    await customStatement('''
ALTER TABLE diaries
ADD COLUMN is_pinned INTEGER NOT NULL DEFAULT 0
''');
  }

  Future<void> _migrateDiariesAddCapsuleFields() async {
    await customStatement('''
ALTER TABLE diaries
ADD COLUMN capsule_unlock_at INTEGER NULL
''');
    await customStatement('''
ALTER TABLE diaries
ADD COLUMN capsule_locked_at INTEGER NULL
''');
  }

  /// 为高频查询列补建索引（schemaVersion 7）。
  ///
  /// 背景：列表默认按 `updated_at` 倒序、日历/“那年今日”按 `created_at` 范围扫描、
  /// 时间胶囊过滤按 `capsule_unlock_at`、按标签反查走 `diary_tags.tag_id`。
  /// 旧库这些列无索引，数据量增大后会触发全表扫描/临时排序。
  ///
  /// 说明：
  /// - 新库由 `m.createAll()` 依据 `@TableIndex` 注解自动建索引，本迁移仅服务旧库升级；
  /// - 统一使用 `IF NOT EXISTS` 保证幂等，避免与历史可能存在的同名索引冲突；
  /// - `diary_tags.diary_id` 已由复合主键 `{diary_id, tag_id}` 的前缀覆盖，无需重复建。
  Future<void> _migrateAddPerformanceIndexes() async {
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_diaries_updated_at '
      'ON diaries (updated_at)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_diaries_created_at '
      'ON diaries (created_at)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_diaries_capsule_unlock_at '
      'ON diaries (capsule_unlock_at)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_diary_tags_tag_id '
      'ON diary_tags (tag_id)',
    );
  }

  /// v11 新增草稿箱表。
  ///
  /// 表已存在时什么也不做，绝不能先删再建：v10 的构建打开 v11 库时 drift 会把
  /// user_version 写回 10、草稿表却留在库里（同一 versionCode 的开发包互相
  /// 覆盖安装就会这样），再升级时这张表里是用户的草稿。直接 createTable 会报
  /// “already exists”，版本号写不回去，之后每次打开都失败。
  Future<void> _migrateAddDiaryDrafts(Migrator migrator) async {
    await _createTableIfMissing(migrator, diaryDrafts);
  }

  /// v12 新增日记模板表，与草稿表同理：表已存在（降级后再升级）时保留其中
  /// 用户的模板，什么也不做。
  Future<void> _migrateAddDiaryTemplates(Migrator migrator) async {
    await _createTableIfMissing(migrator, diaryTemplates);
  }

  /// v13 新增日记本表与日记-日记本关联表。
  ///
  /// 两张表都按“已存在就保留”处理（降级后再升级时里面是用户的日记本）；
  /// 关联表的索引与 [_migrateAddDiaryListIndexes] 同理先删再建：createTable
  /// 不带索引，降级留下的同名索引也可能来自定义不同的开发构建。
  Future<void> _migrateAddNotebooks(Migrator migrator) async {
    await _createTableIfMissing(migrator, notebooks);
    await _createTableIfMissing(migrator, diaryNotebooks);
    await migrator.drop(idxDiaryNotebooksNotebook);
    await migrator.createIndex(idxDiaryNotebooksNotebook);
  }

  /// v14 新增这天的心情表，与草稿表同理：表已存在（降级后再升级）时保留其中
  /// 用户记下的心情，什么也不做。
  Future<void> _migrateAddDayMoods(Migrator migrator) async {
    await _createTableIfMissing(migrator, dayMoods);
  }

  /// v16 新增日记留言表，与日记本表同理：表已存在（降级后再升级）时保留
  /// 其中用户的留言；索引先删再建，保证与生成的 schema 一致。
  Future<void> _migrateAddDiaryComments(Migrator migrator) async {
    await _createTableIfMissing(migrator, diaryComments);
    await migrator.drop(idxDiaryCommentsDiary);
    await migrator.createIndex(idxDiaryCommentsDiary);
  }

  /// v17 新增 AI 助手的对话、消息与结果表，与留言表同理：表已存在（降级
  /// 后再升级）时保留其中的记录；索引先删再建，保证与生成的 schema 一致。
  Future<void> _migrateAddAiTables(Migrator migrator) async {
    await _createTableIfMissing(migrator, aiConversations);
    await _createTableIfMissing(migrator, aiMessages);
    await _createTableIfMissing(migrator, aiResults);
    for (final index in <Index>[
      idxAiConversationsUpdated,
      idxAiMessagesConversation,
      idxAiResultsDiary,
      idxAiResultsKind,
    ]) {
      await migrator.drop(index);
      await migrator.createIndex(index);
    }
  }

  /// v19 新增待办的清单表与待办表，与 AI 表同理：表已存在（降级后再升级）
  /// 时保留其中的记录；索引先删再建，保证与生成的 schema 一致。
  Future<void> _migrateAddTodos(Migrator migrator) async {
    await _createTableIfMissing(migrator, todoLists);
    await _createTableIfMissing(migrator, todos);
    for (final index in <Index>[idxTodosCompletedDue, idxTodosList]) {
      await migrator.drop(index);
      await migrator.createIndex(index);
    }
  }

  /// v24 专注记录表。表已在时跳过（降级后再升级），索引照常重建。
  Future<void> _migrateAddTodoFocus(Migrator migrator) async {
    await _createTableIfMissing(migrator, todoFocusSessions);
    for (final index in <Index>[idxTodoFocusTodo, idxTodoFocusStarted]) {
      await migrator.drop(index);
      await migrator.createIndex(index);
    }
  }

  /// v26 打卡：待办表加 `habit` 列（列已在时跳过：从 v19 之前升级时已按最新
  /// 定义建表；降级后再升级时旧构建不会删列），打卡记录表已在时跳过，索引
  /// 先删再建。
  Future<void> _migrateAddTodoHabits(Migrator migrator) async {
    final columns = await customSelect('PRAGMA table_info(todos)').get();
    if (!columns.any((row) => row.read<String>('name') == 'habit')) {
      await migrator.addColumn(todos, todos.habit);
    }
    await _createTableIfMissing(migrator, todoCheckins);
    for (final index in <Index>[idxTodoCheckinsTodo, idxTodoCheckinsDay]) {
      await migrator.drop(index);
      await migrator.createIndex(index);
    }
  }

  /// v25 AI 记忆五张表与 FTS5 trigram 索引。表已在时跳过（降级后再升级），
  /// 索引先删再建，保证与生成 schema 一致。
  Future<void> _migrateAddAiMemory(Migrator migrator) async {
    await _createTableIfMissing(migrator, aiMemories);
    await _createTableIfMissing(migrator, aiMemorySources);
    await _createTableIfMissing(migrator, aiMemoryEntities);
    await _createTableIfMissing(migrator, aiMemoryLogs);
    await _createTableIfMissing(migrator, aiMemoryRuns);
    for (final index in <Index>[
      idxAiMemoriesStatusKind,
      idxAiMemoriesEntity,
      idxAiMemoriesUpdated,
      idxAiMemoriesDeleted,
      idxAiMemorySourcesSource,
      idxAiMemoryEntitiesStatusKind,
      idxAiMemoryEntitiesUpdated,
      idxAiMemoryEntitiesDeleted,
      idxAiMemoryLogTarget,
      idxAiMemoryLogActor,
      idxAiMemoryLogCreated,
      idxAiMemoryRunsCreated,
    ]) {
      await migrator.drop(index);
      await migrator.createIndex(index);
    }
    await ensureAiMemoryFts();
  }

  /// v15 日记本表加 `parent_id`（上级日记本的业务 id）。
  ///
  /// 列已存在时跳过：从 v13 之前升级时 [_migrateAddNotebooks] 按最新定义
  /// 建表已带上它；降级后再升级时旧构建不会删列，也会留着。不建索引：日记本
  /// 只有几十行，一律整表读取。
  Future<void> _migrateNotebooksAddParent(Migrator migrator) async {
    final columns = await customSelect('PRAGMA table_info(notebooks)').get();
    final present = columns.any(
      (row) => row.read<String>('name') == 'parent_id',
    );
    if (!present) {
      await migrator.addColumn(notebooks, notebooks.parentId);
    }
  }

  /// v18 留言表加 `images`（可空，留言图片的 JSON 路径数组）。
  ///
  /// 与 [_migrateNotebooksAddParent] 同理，列已存在时跳过：从 v16 之前升级时
  /// [_migrateAddDiaryComments] 按最新定义建表已带上它；降级后再升级时旧构建
  /// 不会删列。可空、不带默认值：旧行与降级后旧构建写入的行都是 NULL，即
  /// “没有图片”。
  Future<void> _migrateDiaryCommentsAddImages(Migrator migrator) async {
    final columns = await customSelect(
      'PRAGMA table_info(diary_comments)',
    ).get();
    final present = columns.any((row) => row.read<String>('name') == 'images');
    if (!present) {
      await migrator.addColumn(diaryComments, diaryComments.images);
    }
  }

  /// v23 留言表加 `delta`（可空，留言文字的格式，见
  /// `diary_comment_rich_text.dart`）。
  ///
  /// 与 [_migrateDiaryCommentsAddImages] 同理，列已存在时跳过（从 v16 之前
  /// 升级时按最新定义建表已带上它，降级后再升级时旧构建不会删列）；可空、
  /// 没有默认值，旧行读成“没有格式”。降级后旧构建改了文字留下的格式与文字
  /// 对不上，读取时按没有格式处理。
  Future<void> _migrateDiaryCommentsAddDelta(Migrator migrator) async {
    final columns = await customSelect(
      'PRAGMA table_info(diary_comments)',
    ).get();
    final present = columns.any((row) => row.read<String>('name') == 'delta');
    if (!present) {
      await migrator.addColumn(diaryComments, diaryComments.delta);
    }
  }

  /// v27 留言表加 `quote`（可空，引用正文片段与锚点 JSON，见
  /// `diary_comment_quote.dart`）。
  ///
  /// 与 [_migrateDiaryCommentsAddDelta] 同理，列已存在时跳过（从 v16 之前
  /// 升级时按最新定义建表已带上它，降级后再升级时旧构建不会删列）；可空、
  /// 没有默认值，旧行读成“普通留言（无引用）”。
  Future<void> _migrateDiaryCommentsAddQuote(Migrator migrator) async {
    final columns = await customSelect(
      'PRAGMA table_info(diary_comments)',
    ).get();
    final present = columns.any((row) => row.read<String>('name') == 'quote');
    if (!present) {
      await migrator.addColumn(diaryComments, diaryComments.quote);
    }
  }

  /// v20 AI 消息加 `steps`（智能体的工具步骤 JSON，默认 `[]`）。
  ///
  /// 与 [_migrateDiaryCommentsAddImages] 同理，列已存在时跳过：从 v17 之前
  /// 升级时 [_migrateAddAiTables] 按最新定义建表已带上它；降级后再升级时旧
  /// 构建不会删列。带默认值 `[]`：旧行与降级后旧构建写入的行都读成“没有
  /// 工具步骤”。
  Future<void> _migrateAiMessagesAddSteps(Migrator migrator) async {
    final columns = await customSelect('PRAGMA table_info(ai_messages)').get();
    final present = columns.any((row) => row.read<String>('name') == 'steps');
    if (!present) {
      await migrator.addColumn(aiMessages, aiMessages.steps);
    }
  }

  /// v21 AI 对话加 `options`（模型与思考强度 JSON，默认 `{}`）。
  ///
  /// 与 [_migrateAiMessagesAddSteps] 同理：列已存在时跳过（从 v17 之前升级
  /// 时按最新定义建表已带上它，降级后再升级时旧构建不会删列）；默认 `{}`
  /// 让旧行读成“全部跟随默认”。
  Future<void> _migrateAiConversationsAddOptions(Migrator migrator) async {
    final columns = await customSelect(
      'PRAGMA table_info(ai_conversations)',
    ).get();
    final present = columns.any((row) => row.read<String>('name') == 'options');
    if (!present) {
      await migrator.addColumn(aiConversations, aiConversations.options);
    }
  }

  /// v22 AI 消息加 `images`（用户附带的图片 JSON，可空）。
  ///
  /// 与 [_migrateAiMessagesAddSteps] 同理：列已存在时跳过（从 v17 之前升级
  /// 时按最新定义建表已带上它，降级后再升级时旧构建不会删列）；可空、没有
  /// 默认值，旧行读成“没有图片”。
  Future<void> _migrateAiMessagesAddImages(Migrator migrator) async {
    final columns = await customSelect('PRAGMA table_info(ai_messages)').get();
    final present = columns.any((row) => row.read<String>('name') == 'images');
    if (!present) {
      await migrator.addColumn(aiMessages, aiMessages.images);
    }
  }

  Future<void> _createTableIfMissing(
    Migrator migrator,
    TableInfo<Table, Object?> table,
  ) async {
    final existing = await customSelect(
      "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = ?",
      variables: <Variable<Object>>[Variable<String>(table.actualTableName)],
    ).get();
    if (existing.isEmpty) {
      await migrator.createTable(table);
    }
  }

  /// v10 只补建列表排序索引，不重写日记与标签；定义复用生成的 schema，
  /// 确保新库、v9 升级与 v1 重建分支使用完全相同的列顺序和过滤条件。
  ///
  /// 先删同名索引再建：v9 的构建打开 v10 库时，drift 也会调用 onUpgrade
  /// （没有分支命中）并把 user_version 写回 9，v10 的索引却留在库里；再升级
  /// 时直接 CREATE 会报 “already exists”，版本号写不回 10，之后每次打开都
  /// 失败、日记全部读不出。同一 versionCode 的开发包互相覆盖安装就会走到
  /// 这一步。不用 IF NOT EXISTS：留下的索引可能来自定义不同的早期构建，
  /// 重建才能保证与生成的 schema 一致；只是索引，重建不碰日记数据。
  Future<void> _migrateAddDiaryListIndexes(Migrator migrator) async {
    for (final index in <Index>[
      idxDiariesActiveUpdated,
      idxDiariesActiveCreated,
    ]) {
      await migrator.drop(index);
      await migrator.createIndex(index);
    }
  }

  /// Imports performed by releases before schema 8 restored image files into
  /// this installation but kept the exporting app's absolute paths in rows.
  /// Rebind only embedded media whose extracted target exists so external
  /// files and remote images retain their original behavior.
  Future<void> _migrateRebindImportedMediaPaths() async {
    final documents = await appDataRootDirectory();
    final rows = await customSelect(
      'SELECT id, content, cover FROM diaries',
    ).get();
    for (final row in rows) {
      final id = row.read<int>('id');
      final content = row.read<String>('content');
      final cover = row.readNullable<String>('cover');
      final repairedContent = await _rebindEmbeddedImagePaths(
        content,
        documents,
      );
      final repairedCover = await _rebindManagedMediaPath(
        cover,
        documents,
        const <String>['diary_covers', 'diary_images'],
      );
      if (repairedContent == content && repairedCover == cover) {
        continue;
      }

      if (repairedCover == null) {
        await customUpdate(
          'UPDATE diaries SET content = ?, cover = NULL WHERE id = ?',
          variables: <Variable>[
            Variable<String>(repairedContent),
            Variable<int>(id),
          ],
          updates: {diaries},
        );
      } else {
        await customUpdate(
          'UPDATE diaries SET content = ?, cover = ? WHERE id = ?',
          variables: <Variable>[
            Variable<String>(repairedContent),
            Variable<String>(repairedCover),
            Variable<int>(id),
          ],
          updates: {diaries},
        );
      }
    }
  }

  Future<String> _rebindEmbeddedImagePaths(
    String content,
    Directory documents,
  ) async {
    Object? value;
    try {
      value = jsonDecode(content);
    } on FormatException {
      return content;
    }
    await _rebindImageNode(value, documents);
    return jsonEncode(value);
  }

  Future<void> _rebindImageNode(Object? node, Directory documents) async {
    if (node is List) {
      for (final child in node) {
        await _rebindImageNode(child, documents);
      }
      return;
    }
    if (node is! Map) return;

    final insert = node['insert'];
    if (insert is Map && insert['image'] is String) {
      insert['image'] = await _rebindManagedMediaPath(
        insert['image'] as String,
        documents,
        const <String>['diary_images'],
      );
    }
    if (node['type'] == 'image') {
      final attributes = node['attributes'];
      if (attributes is Map && attributes['url'] is String) {
        attributes['url'] = await _rebindManagedMediaPath(
          attributes['url'] as String,
          documents,
          const <String>['diary_images'],
        );
      }
    }
    for (final child in node.values.toList(growable: false)) {
      await _rebindImageNode(child, documents);
    }
  }

  Future<String?> _rebindManagedMediaPath(
    String? source,
    Directory documents,
    List<String> managedDirectories,
  ) async {
    final path = source?.trim();
    if (path == null || path.isEmpty) return source;

    final segments = p.posix
        .split(path.replaceAll('\\', '/'))
        .where((segment) => segment.isNotEmpty && segment != '.')
        .toList(growable: false);
    for (final directory in managedDirectories) {
      final index = segments.lastIndexOf(directory);
      if (index < 0 || index + 1 >= segments.length) continue;
      final relative = p.posix.normalize(
        p.posix.joinAll(segments.skip(index + 1)),
      );
      if (relative == '..' ||
          relative.startsWith('../') ||
          p.posix.isAbsolute(relative)) {
        return source;
      }
      final candidate = p.join(documents.path, directory, relative);
      if (await File(candidate).exists()) return candidate;
    }
    return source;
  }
}
