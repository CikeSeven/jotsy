import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart'
    show BooleanExpressionOperators, InsertMode, Value;
import 'package:path/path.dart' as p;

import '../database/app_database.dart';
import 'backup_constants.dart';
import 'backup_import_models.dart';
import 'backup_media_paths.dart';
import 'backup_notebook_merge.dart';
import 'backup_payload.dart';
import 'backup_todo_merge.dart';

/// 合并导入：把已解压、已校验的备份或日记包并入本机数据，不删除本机任何
/// 日记、标签或媒体文件。
///
/// - 日记按 diaryId 匹配：本机没有的新增并重新分配本地 id（文件里的本地 id
///   来自另一安装，可能与本机冲突）；本机已有的按导入方式保留本机版本，或把
///   整行连同标签绑定替换为文件中的版本；
/// - 标签按名称匹配：同名复用本机标签且颜色保持本机，缺少的新增；只补进实际
///   写入的日记用到的标签，跳过的日记不会把本机已改名或删除的标签带回来；
/// - 纪念日按 anniversaryId 匹配：本机没有的新增，本机已有的按导入方式保留
///   或替换；关联的日记存业务 id，日记换了本地 id 也不影响；
/// - 这天的心情按日期匹配：本机没有的新增，本机已有的按导入方式保留或替换；
/// - 待办清单与待办按业务 id 匹配（[BackupTodoMerge]），同纪念日的口径；
/// - 日记留言按 commentId 匹配：本机没有的新增（包括本机保留了自己版本的
///   日记——留言只会越合越全），本机已有的按导入方式保留或替换；所属日记
///   存业务 id，日记换了本地 id 也不影响；
/// - 日记模板按 templateId 匹配：两种合并方式都只新增本机没有的模板，接在
///   “我的模板”最后，**从不覆盖**本机已有的模板——模板是写作习惯的配置，
///   本机那份往往是刻意改过的；只有覆盖全部恢复才整表换掉；
/// - 日记本按 notebookId 匹配（[BackupNotebookMerge]）：本机没有的新增，接在
///   书架最后；本机已有的，合并保留本机定义，合并并覆盖替换名称、类型、
///   可见性、载荷、置顶与合上状态（书架顺序保留本机的）。成员关系只随实际
///   写入的日记走：新增的日记带上文件里的成员关系；被替换的日记在文件带来
///   的日记本里与文件一致，本机独有日记本里的成员关系保留；跳过的日记不动。
///   章节只认目标日记本现有的章节，否则归到“未分章”；写进本机原有日记本的
///   排到末尾，写进新增日记本的保留文件中的位置；智能日记本从不写关联行；
/// - 媒体：只搬运实际写入的日记、日记本与留言引用到的文件（留言图片随留言
///   走：本机保留了自己版本的留言不搬），统一放进各托管目录下的新批次
///   子目录（`<托管目录>/import_…/<原相对路径>`），不覆盖、不移动本机已有
///   文件；
/// - 不修改应用设置与新建日记草稿。
///
/// 搬运文件与写表在同一个数据库事务里完成。任一步失败时事务回滚，再删除本次
/// 新建的批次目录，本机数据保持导入前的样子。被替换日记原先引用的媒体留给
/// DiaryMediaCleanupService 按引用回收（新文件的修改时间在宽限期内，回收不会
/// 抢在事务提交前删掉它们）。
class BackupMerge {
  BackupMerge({required this.documents, required this.staging});

  final Directory documents;

  /// 已解压的导入暂存区，与 [documents] 同一文件系统，搬运只需 rename。
  final Directory staging;

  /// 合并写入；需要随事务内最新本机状态（例如重查目标上锁日记本的当前可见性）
  /// 决定最终载荷时，可传入 [resolvePayloadInTransaction]，它会在同一数据库事务
  /// 写表与搬运媒体之前执行。
  ///
  /// [stripNonLockedMembershipsForDiaryIds] 指定本次写入（新增或覆盖）后只允许
  /// 留在生效上锁日记本中的日记业务 ID：若本机先前已把其中某篇收进隐藏本或
  /// 普通本，同一事务内会在写完日记本成员关系后清掉那些会绕过身份验证的旧
  /// 成员行；合并跳过未写入的日记不受影响。
  Future<BackupImportResult> apply({
    required AppDatabase database,
    required BackupPayload payload,
    required BackupImportMode mode,
    Future<BackupPayload> Function(AppDatabase db)? resolvePayloadInTransaction,
    Set<String> stripNonLockedMembershipsForDiaryIds = const <String>{},
    BackupImportProgressCallback? onProgress,
  }) async {
    assert(mode != BackupImportMode.replaceAll);
    final batch = await _newBatchName();
    try {
      return await database.transaction(() async {
        final effectivePayload = resolvePayloadInTransaction == null
            ? payload
            : await resolvePayloadInTransaction(database);
        return _write(
          database,
          effectivePayload,
          mode,
          batch,
          stripNonLockedMembershipsForDiaryIds:
              stripNonLockedMembershipsForDiaryIds,
          onProgress: onProgress,
        );
      });
    } catch (error, stack) {
      await _removeBatch(batch);
      Error.throwWithStackTrace(error, stack);
    }
  }

  Future<BackupImportResult> _write(
    AppDatabase db,
    BackupPayload payload,
    BackupImportMode mode,
    String batch, {
    Set<String> stripNonLockedMembershipsForDiaryIds = const <String>{},
    BackupImportProgressCallback? onProgress,
  }) async {
    onProgress?.call(
      const BackupImportProgress(stage: BackupImportStage.importing),
    );
    // 只取两列建立 diaryId → 本地 id 的映射，避免把全部正文读进内存；也不用
    // IN 查询，全量备份上千篇日记时不会碰到 SQLite 的变量个数上限。
    final localIds = <String, int>{
      for (final row in await (db.selectOnly(
        db.diaries,
      )..addColumns([db.diaries.id, db.diaries.diaryId])).get())
        row.read(db.diaries.diaryId)!: row.read(db.diaries.id)!,
    };

    final paths = BackupMediaPaths(
      documentsDirectory: documents,
      stagingDirectory: staging,
      targetSubdirectory: batch,
    );
    final inserts = <Diary>[];
    final replacements = <Diary>[];
    var skipped = 0;
    for (final diary in payload.diaries) {
      final exists = localIds.containsKey(diary.diaryId);
      if (exists && mode != BackupImportMode.mergeOverwrite) {
        skipped++;
        continue;
      }
      final rebound = diary.copyWith(
        content: await paths.rewriteContent(diary.content),
        cover: Value(
          await paths.rewritePath(
            diary.cover,
            directoryNames: const ['diary_covers', 'diary_images'],
          ),
        ),
      );
      (exists ? replacements : inserts).add(rebound);
    }
    // 日记本封面同样要在搬运文件前改写路径，才会登记进 boundFiles。
    final notebooks = await BackupNotebookMerge.prepare(
      db: db,
      payload: payload,
      mode: mode,
      paths: paths,
    );
    // 留言图片也一样；只改写本次真正写入的留言，跳过的不搬它的文件。
    final comments = await _prepareDiaryComments(
      db,
      payload.diaryComments,
      mode,
      paths,
    );
    // AI 消息的附图同样在搬文件前改写；只改写本次真正写入的对话里的消息。
    final aiImages = await _prepareAiMessageImages(db, payload, mode, paths);

    for (final entry in paths.boundFiles.entries) {
      final target = File(entry.value);
      await target.parent.create(recursive: true);
      await File(entry.key).rename(target.path);
    }

    // 文件里的本地 id → 本机 id；关联表按它改写两端。
    final writeProgress = ImportProgressThrottler(
      stage: BackupImportStage.importing,
      total: inserts.length + replacements.length,
      onProgress: onProgress,
      countStep: 10,
    );
    var writtenCount = 0;
    final diaryIds = <int, int>{};
    for (final diary in inserts) {
      diaryIds[diary.id] = await db
          .into(db.diaries)
          .insert(_withoutLocalId(diary));
      writtenCount++;
      writeProgress.update(writtenCount);
    }
    for (final diary in replacements) {
      final localId = localIds[diary.diaryId]!;
      await (db.update(
        db.diaries,
      )..where((row) => row.id.equals(localId))).write(_withoutLocalId(diary));
      // 旧连接可能没开外键级联，替换标签前显式清掉本机原有绑定。
      await (db.delete(
        db.diaryTags,
      )..where((row) => row.diaryId.equals(localId))).go();
      diaryIds[diary.id] = localId;
      writtenCount++;
      writeProgress.update(writtenCount);
    }
    writeProgress.complete();

    final relations = payload.diaryTags
        .where((row) => diaryIds.containsKey(row.diaryId))
        .toList(growable: false);
    final tagIds = await _mergeTags(
      db,
      payload.tags,
      relations.map((row) => row.tagId).toSet(),
    );
    await db.batch((writes) {
      writes.insertAll(
        db.diaryTags,
        relations.map(
          (row) => DiaryTagsCompanion.insert(
            diaryId: diaryIds[row.diaryId]!,
            tagId: tagIds[row.tagId]!,
          ),
        ),
      );
    });

    final addedNotebooks = await notebooks.write(
      db,
      diaryIds: diaryIds,
      replacedDiaryIds: {for (final diary in replacements) diary.id},
    );
    if (stripNonLockedMembershipsForDiaryIds.isNotEmpty &&
        diaryIds.isNotEmpty) {
      await _stripNonLockedMemberships(
        db,
        writtenLocalDiaryIds: <int>{
          for (final diary in [...inserts, ...replacements])
            if (stripNonLockedMembershipsForDiaryIds.contains(diary.diaryId))
              ?diaryIds[diary.id],
        },
      );
    }

    final anniversaries = await _mergeAnniversaries(
      db,
      payload.anniversaries,
      mode,
    );
    final addedTemplates = await _mergeTemplates(db, payload.diaryTemplates);
    final dayMoods = await _mergeDayMoods(db, payload.dayMoods, mode);
    final commentCounts = await _writeDiaryComments(db, comments);
    await _mergeAiRecords(db, payload, mode, aiImages);
    await _mergeAiMemories(db, payload, mode);
    final todos = await BackupTodoMerge.write(
      db,
      lists: payload.todoLists,
      todos: payload.todos,
      mode: mode,
    );
    await BackupTodoMerge.writeFocusSessions(db, payload.todoFocusSessions);
    await BackupTodoMerge.writeCheckins(db, payload.todoCheckins);

    return BackupImportResult(
      mode: mode,
      addedDiaries: inserts.length,
      replacedDiaries: replacements.length,
      skippedDiaries: skipped,
      addedAnniversaries: anniversaries.added,
      replacedAnniversaries: anniversaries.replaced,
      skippedAnniversaries: anniversaries.skipped,
      addedTemplates: addedTemplates,
      addedNotebooks: addedNotebooks,
      addedDayMoods: dayMoods.added,
      replacedDayMoods: dayMoods.replaced,
      addedComments: commentCounts.added,
      replacedComments: commentCounts.replaced,
      addedTodos: todos.added,
      replacedTodos: todos.replaced,
    );
  }

  /// 清理本次写入的上锁日记在所有非生效上锁日记本（如隐藏本、普通本）中的旧
  /// 成员关系：隐藏本无需身份验证即可打开且会列出其私密成员，必须在同一事务内
  /// 移出，防止覆盖后的上锁正文绕过身份验证暴露。
  Future<void> _stripNonLockedMemberships(
    AppDatabase db, {
    required Set<int> writtenLocalDiaryIds,
  }) async {
    if (writtenLocalDiaryIds.isEmpty) return;
    final currentNotebooks = await db.getNotebooks();
    final hierarchy = NotebookHierarchy(currentNotebooks);
    final lockedLocalNotebookIds = <int>{
      for (final notebook in currentNotebooks)
        if (notebook.acceptsManualEntries &&
            hierarchy.effectiveVisibilityOf(notebook.notebookId) ==
                NotebookVisibility.locked)
          notebook.id,
    };
    // 整表读取关联行并在内存筛选，避免大量上锁日记时 IN 参数触碰 SQLite 变量上限。
    final staleLinks = <({int diaryId, int notebookId})>[
      for (final row in await db.select(db.diaryNotebooks).get())
        if (writtenLocalDiaryIds.contains(row.diaryId) &&
            !lockedLocalNotebookIds.contains(row.notebookId))
          (diaryId: row.diaryId, notebookId: row.notebookId),
    ];
    for (final link in staleLinks) {
      await (db.delete(db.diaryNotebooks)..where(
            (row) =>
                row.diaryId.equals(link.diaryId) &
                row.notebookId.equals(link.notebookId),
          ))
          .go();
    }
  }

  /// 日记留言并入本机的第一步：按 commentId 匹配，挑出要写的行并改写其中
  /// 的图片路径（登记进 [paths] 的 boundFiles，随后与日记媒体一起搬运）。
  /// 本机没有的新增（去掉文件里的本地 id）；本机已有的，合并保留本机的
  /// （不写、不搬它的图片），合并并覆盖整行换成文件里的（保留本机 id）。
  ///
  /// 载荷里的留言都属于载荷里的日记（见 `BackupPayload._withRestorableRelations`），
  /// 而载荷里的每篇日记合并后在本机都有——新增、替换或保留本机版本——所以
  /// 每条留言都有地方显示，不必再按日记过滤。
  Future<_CommentMergePlan> _prepareDiaryComments(
    AppDatabase db,
    List<DiaryCommentRow> incoming,
    BackupImportMode mode,
    BackupMediaPaths paths,
  ) async {
    if (incoming.isEmpty) return const _CommentMergePlan.empty();
    final table = db.diaryComments;
    final localIds = <String, int>{
      for (final row in await (db.selectOnly(
        table,
      )..addColumns([table.id, table.commentId])).get())
        row.read(table.commentId)!: row.read(table.id)!,
    };
    final inserts = <DiaryCommentsCompanion>[];
    final replacements = <int, DiaryCommentsCompanion>{};
    for (final row in incoming) {
      final localId = localIds[row.commentId];
      if (localId != null && mode != BackupImportMode.mergeOverwrite) {
        continue;
      }
      final companion = row
          .toCompanion(false)
          .copyWith(
            id: const Value.absent(),
            images: Value(
              await BackupPayload.rebindCommentImages(row.images, paths),
            ),
          );
      if (localId == null) {
        inserts.add(companion);
      } else {
        replacements[localId] = companion;
      }
    }
    return _CommentMergePlan(inserts: inserts, replacements: replacements);
  }

  /// 日记留言并入本机的第二步：按 [_prepareDiaryComments] 挑好的行写库。
  Future<({int added, int replaced})> _writeDiaryComments(
    AppDatabase db,
    _CommentMergePlan plan,
  ) async {
    final table = db.diaryComments;
    for (final companion in plan.inserts) {
      await db.into(table).insert(companion);
    }
    for (final entry in plan.replacements.entries) {
      await (db.update(
        table,
      )..where((t) => t.id.equals(entry.key))).write(entry.value);
    }
    return (added: plan.inserts.length, replaced: plan.replacements.length);
  }

  /// AI 消息附图的路径改写（必须在搬运文件之前：[BackupMediaPaths.rewritePath]
  /// 登记要搬的文件）。只处理 [_mergeAiRecords] 真正会写入的对话（本机没有，
  /// 或合并并覆盖）里带图片的消息；跳过的对话不搬它的文件。返回消息业务 id
  /// → 改写后的图片列。
  Future<Map<String, String?>> _prepareAiMessageImages(
    AppDatabase db,
    BackupPayload payload,
    BackupImportMode mode,
    BackupMediaPaths paths,
  ) async {
    if (!payload.aiMessages.any((message) => message.images != null)) {
      return const <String, String?>{};
    }
    final table = db.aiConversations;
    final local = <String>{
      for (final row in await (db.selectOnly(
        table,
      )..addColumns([table.conversationId])).get())
        row.read(table.conversationId)!,
    };
    final overwrite = mode == BackupImportMode.mergeOverwrite;
    final written = <String>{
      for (final row in payload.aiConversations)
        if (overwrite || !local.contains(row.conversationId))
          row.conversationId,
    };
    return <String, String?>{
      for (final message in payload.aiMessages)
        if (message.images != null && written.contains(message.conversationId))
          message.messageId: await BackupPayload.rebindAiMessageImages(
            message.images,
            paths,
          ),
    };
  }

  /// AI 记录并入本机，与留言同一口径：
  /// - 对话按 conversationId 匹配：本机没有的连同它的消息新增；本机已有的，
  ///   合并保留本机（文件里这次对话的消息一并跳过，不把两份对话混在一起），
  ///   合并并覆盖整行换成文件里的、消息整份换成文件里的；
  /// - 回应与回顾按 resultId 匹配，规则同留言。
  /// 文件里的本地 id 一律去掉，由本机重新分配。
  Future<void> _mergeAiRecords(
    AppDatabase db,
    BackupPayload payload,
    BackupImportMode mode,
    Map<String, String?> reboundImages,
  ) async {
    final overwrite = mode == BackupImportMode.mergeOverwrite;
    if (payload.aiConversations.isNotEmpty) {
      final table = db.aiConversations;
      final localIds = <String, int>{
        for (final row in await (db.selectOnly(
          table,
        )..addColumns([table.id, table.conversationId])).get())
          row.read(table.conversationId)!: row.read(table.id)!,
      };
      final messagesByConversation = <String, List<AiMessageRow>>{};
      for (final message in payload.aiMessages) {
        (messagesByConversation[message.conversationId] ??= <AiMessageRow>[])
            .add(message);
      }
      for (final row in payload.aiConversations) {
        final localId = localIds[row.conversationId];
        if (localId != null && !overwrite) continue;
        final companion = row
            .toCompanion(false)
            .copyWith(id: const Value.absent());
        if (localId == null) {
          await db.into(table).insert(companion);
        } else {
          await (db.update(
            table,
          )..where((t) => t.id.equals(localId))).write(companion);
          await (db.delete(
            db.aiMessages,
          )..where((t) => t.conversationId.equals(row.conversationId))).go();
        }
        for (final message
            in messagesByConversation[row.conversationId] ??
                const <AiMessageRow>[]) {
          // 业务 id 撞上本机别的对话里的消息（不该发生）时跳过这一条。
          await db
              .into(db.aiMessages)
              .insert(
                message
                    .toCompanion(false)
                    .copyWith(
                      id: const Value.absent(),
                      images: Value(
                        reboundImages.containsKey(message.messageId)
                            ? reboundImages[message.messageId]
                            : message.images,
                      ),
                    ),
                mode: InsertMode.insertOrIgnore,
              );
        }
      }
    }
    if (payload.aiResults.isNotEmpty) {
      final table = db.aiResults;
      final localIds = <String, int>{
        for (final row in await (db.selectOnly(
          table,
        )..addColumns([table.id, table.resultId])).get())
          row.read(table.resultId)!: row.read(table.id)!,
      };
      for (final row in payload.aiResults) {
        final companion = row
            .toCompanion(false)
            .copyWith(id: const Value.absent());
        final localId = localIds[row.resultId];
        if (localId == null) {
          await db.into(table).insert(companion);
        } else if (overwrite) {
          await (db.update(
            table,
          )..where((t) => t.id.equals(localId))).write(companion);
        }
      }
    }
  }

  /// AI 记忆并入本机：
  /// - 实体按 `entityId`、记忆按 `memoryId`、日志按 `logId`、运行按 `runId` 匹配；
  /// - 本机没有的新增（剥离文件里的本地 id）；本机已有的，合并保留本机，
  ///   合并并覆盖整行替换并重建其来源行；
  /// - 指向本机不存在日记的 `diary` 来源丢弃，结束后复核可见性与 FTS 索引。
  Future<void> _mergeAiMemories(
    AppDatabase db,
    BackupPayload payload,
    BackupImportMode mode,
  ) async {
    final hasAny =
        payload.aiMemoryEntities.isNotEmpty ||
        payload.aiMemories.isNotEmpty ||
        payload.aiMemoryLogs.isNotEmpty ||
        payload.aiMemoryRuns.isNotEmpty;
    if (!hasAny) {
      if (payload.diaries.isNotEmpty || payload.notebooks.isNotEmpty) {
        await db.revalidateAiMemorySources();
      }
      return;
    }
    final overwrite = mode == BackupImportMode.mergeOverwrite;
    final writtenTargetIds = <String>{};
    final replacedTargetIds = <String>{};

    if (payload.aiMemoryEntities.isNotEmpty) {
      final table = db.aiMemoryEntities;
      final localIds = <String, int>{
        for (final row in await (db.selectOnly(
          table,
        )..addColumns([table.id, table.entityId])).get())
          row.read(table.entityId)!: row.read(table.id)!,
      };
      for (final row in payload.aiMemoryEntities) {
        final localId = localIds[row.entityId];
        if (localId != null && !overwrite) continue;
        final companion = row
            .toCompanion(false)
            .copyWith(id: const Value.absent());
        if (localId == null) {
          await db.into(table).insert(companion);
        } else {
          await (db.update(
            table,
          )..where((t) => t.id.equals(localId))).write(companion);
          replacedTargetIds.add(row.entityId);
        }
        writtenTargetIds.add(row.entityId);
      }
    }

    if (payload.aiMemories.isNotEmpty) {
      final table = db.aiMemories;
      final localIds = <String, int>{
        for (final row in await (db.selectOnly(
          table,
        )..addColumns([table.id, table.memoryId])).get())
          row.read(table.memoryId)!: row.read(table.id)!,
      };
      final allLocalEntities = <String>{
        for (final row in await (db.selectOnly(
          db.aiMemoryEntities,
        )..addColumns([db.aiMemoryEntities.entityId])).get())
          row.read(db.aiMemoryEntities.entityId)!,
      };
      for (final row in payload.aiMemories) {
        final localId = localIds[row.memoryId];
        if (localId != null && !overwrite) continue;
        final safeEntityId =
            row.entityId != null && allLocalEntities.contains(row.entityId)
            ? row.entityId
            : null;
        final companion = row
            .toCompanion(false)
            .copyWith(id: const Value.absent(), entityId: Value(safeEntityId));
        if (localId == null) {
          await db.into(table).insert(companion);
        } else {
          await (db.update(
            table,
          )..where((t) => t.id.equals(localId))).write(companion);
          replacedTargetIds.add(row.memoryId);
        }
        writtenTargetIds.add(row.memoryId);
      }
    }

    if (replacedTargetIds.isNotEmpty) {
      await (db.delete(
        db.aiMemorySources,
      )..where((s) => s.memoryId.isIn(replacedTargetIds))).go();
    }
    if (writtenTargetIds.isNotEmpty && payload.aiMemorySources.isNotEmpty) {
      final localMsgIds = <String>{
        for (final row in await (db.selectOnly(
          db.aiMessages,
        )..addColumns([db.aiMessages.messageId])).get())
          row.read(db.aiMessages.messageId)!,
      };
      // 保留 diary 来源行到末尾 `revalidateAiMemorySources(cleanupMissingDiaries: true)`，
      // 以便先识别仅依赖缺失日记的推断记忆并将其软删，再清理悬空来源行。
      for (final src in payload.aiMemorySources) {
        if (!writtenTargetIds.contains(src.memoryId)) continue;
        if (src.sourceKind == 'message' &&
            !localMsgIds.contains(src.sourceId)) {
          continue;
        }
        await db
            .into(db.aiMemorySources)
            .insert(src.toCompanion(false), mode: InsertMode.insertOrIgnore);
      }
    }

    if (payload.aiMemoryLogs.isNotEmpty) {
      final table = db.aiMemoryLogs;
      final localIds = <String, int>{
        for (final row in await (db.selectOnly(
          table,
        )..addColumns([table.id, table.logId])).get())
          row.read(table.logId)!: row.read(table.id)!,
      };
      for (final row in payload.aiMemoryLogs) {
        final localId = localIds[row.logId];
        final companion = row
            .toCompanion(false)
            .copyWith(id: const Value.absent());
        if (localId == null) {
          await db.into(table).insert(companion);
        } else if (overwrite) {
          await (db.update(
            table,
          )..where((t) => t.id.equals(localId))).write(companion);
        }
      }
    }

    if (payload.aiMemoryRuns.isNotEmpty) {
      final table = db.aiMemoryRuns;
      final localRows = <String, ({int id, String stats})>{
        for (final row in await (db.selectOnly(
          table,
        )..addColumns([table.id, table.runId, table.stats])).get())
          row.read(table.runId)!: (
            id: row.read(table.id)!,
            stats: row.read(table.stats) ?? '{}',
          ),
      };
      for (final row in payload.aiMemoryRuns) {
        final local = localRows[row.runId];
        // 整理水位与复合游标只反映产生该报告的设备扫描进度：合并导入保留报告
        // 以便查阅，但绝不把远端设备的游标写进本机水位，防止跳过本机独有的较早
        // 日记与对话。
        if (local == null) {
          final companion = row
              .toCompanion(false)
              .copyWith(
                id: const Value.absent(),
                diaryWatermarkFrom: const Value(null),
                diaryWatermarkTo: const Value(null),
                messageWatermarkTo: const Value(null),
                stats: Value(_stripAiMemoryRunCursors(row.stats)),
              );
          await db.into(table).insert(companion);
        } else if (overwrite) {
          final mergedStats = _mergeRunStatsKeepingLocalCursors(
            incomingStats: row.stats,
            localStats: local.stats,
          );
          final companion = row
              .toCompanion(false)
              .copyWith(
                id: const Value.absent(),
                diaryWatermarkFrom: const Value.absent(),
                diaryWatermarkTo: const Value.absent(),
                messageWatermarkTo: const Value.absent(),
                stats: Value(mergedStats),
              );
          await (db.update(
            table,
          )..where((t) => t.id.equals(local.id))).write(companion);
        }
      }
    }

    await db.revalidateAiMemorySources(cleanupMissingDiaries: true);
    await db.rebuildAiMemoryFts();
  }

  /// 这天的心情并入本机：按日期匹配，本机没有的那天新增；本机那天已有心情
  /// 时，合并保留本机的，合并并覆盖换成文件里的。
  Future<({int added, int replaced})> _mergeDayMoods(
    AppDatabase db,
    List<DayMoodRow> incoming,
    BackupImportMode mode,
  ) async {
    if (incoming.isEmpty) return (added: 0, replaced: 0);
    final table = db.dayMoods;
    final localDays = {
      for (final row in await (db.selectOnly(
        table,
      )..addColumns([table.day])).get())
        row.read(table.day)!,
    };
    final writes = <DayMoodRow>[];
    var replaced = 0;
    for (final row in incoming) {
      if (!localDays.contains(row.day)) {
        writes.add(row);
      } else if (mode == BackupImportMode.mergeOverwrite) {
        writes.add(row);
        replaced++;
      }
    }
    await db.batch((batch) {
      batch.insertAllOnConflictUpdate(
        table,
        writes.map((row) => row.toCompanion(false)).toList(),
      );
    });
    return (added: writes.length - replaced, replaced: replaced);
  }

  /// 本机没有的模板按文件中的顺序接在本机最后，返回新增个数；本机已有的
  /// 同一模板保持不动（与导入方式无关）。
  Future<int> _mergeTemplates(
    AppDatabase db,
    List<DiaryTemplateRow> incoming,
  ) async {
    if (incoming.isEmpty) return 0;
    final local = await db.getDiaryTemplates();
    final localIds = local.map((row) => row.templateId).toSet();
    var nextOrder = local.isEmpty
        ? 0
        : local.map((row) => row.sortOrder).reduce((a, b) => a > b ? a : b) + 1;
    final added =
        incoming.where((row) => !localIds.contains(row.templateId)).toList()
          ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    for (final row in added) {
      await db
          .into(db.diaryTemplates)
          .insert(
            row
                .toCompanion(false)
                .copyWith(
                  id: const Value.absent(),
                  sortOrder: Value(nextOrder++),
                ),
          );
    }
    return added.length;
  }

  /// 纪念日并入本机：本机已有的按 [mode] 跳过或整行替换（保留本机 id），
  /// 新的去掉文件里的本地 id 后插入。
  Future<({int added, int replaced, int skipped})> _mergeAnniversaries(
    AppDatabase db,
    List<Anniversary> incoming,
    BackupImportMode mode,
  ) async {
    if (incoming.isEmpty) return (added: 0, replaced: 0, skipped: 0);
    final table = db.anniversaries;
    final localIds = <String, int>{
      for (final row in await (db.selectOnly(
        table,
      )..addColumns([table.id, table.anniversaryId])).get())
        row.read(table.anniversaryId)!: row.read(table.id)!,
    };
    var added = 0;
    var replaced = 0;
    var skipped = 0;
    for (final row in incoming) {
      final companion = row
          .toCompanion(false)
          .copyWith(id: const Value.absent());
      final localId = localIds[row.anniversaryId];
      if (localId == null) {
        await db.into(table).insert(companion);
        added++;
      } else if (mode == BackupImportMode.mergeOverwrite) {
        await (db.update(
          table,
        )..where((t) => t.id.equals(localId))).write(companion);
        replaced++;
      } else {
        skipped++;
      }
    }
    return (added: added, replaced: replaced, skipped: skipped);
  }

  /// 返回文件标签 id → 本机标签 id，只处理 [usedTagIds] 中的标签。
  Future<Map<int, int>> _mergeTags(
    AppDatabase db,
    List<Tag> incoming,
    Set<int> usedTagIds,
  ) async {
    if (usedTagIds.isEmpty) return const <int, int>{};
    final localByName = <String, int>{
      for (final tag in await db.select(db.tags).get()) tag.name: tag.id,
    };
    final result = <int, int>{};
    for (final tag in incoming) {
      if (!usedTagIds.contains(tag.id)) continue;
      result[tag.id] =
          localByName[tag.name] ??
          await db
              .into(db.tags)
              .insert(TagsCompanion.insert(name: tag.name, color: tag.color));
    }
    return result;
  }

  static DiariesCompanion _withoutLocalId(Diary diary) =>
      diary.toCompanion(false).copyWith(id: const Value.absent());

  /// 各托管目录下都未被占用的批次名；批次目录在搬运第一个文件时才创建。
  Future<String> _newBatchName() async {
    var stamp = DateTime.now().microsecondsSinceEpoch;
    while (true) {
      final name = 'import_$stamp';
      var taken = false;
      for (final directory in backupMediaDirectories) {
        final type = await FileSystemEntity.type(
          p.join(documents.path, directory, name),
          followLinks: false,
        );
        if (type != FileSystemEntityType.notFound) {
          taken = true;
          break;
        }
      }
      if (!taken) return name;
      stamp++;
    }
  }

  /// 删除本次导入新建的批次目录。数据库已回滚，这些文件不被任何日记引用；
  /// 个别目录删除失败只会暂时多占空间，媒体回收过了宽限期会兜底，不能因此
  /// 掩盖导入失败的原始异常。
  Future<void> _removeBatch(String batch) async {
    for (final directory in backupMediaDirectories) {
      try {
        final target = Directory(p.join(documents.path, directory, batch));
        if (await target.exists()) await target.delete(recursive: true);
      } on FileSystemException {
        // 见上。
      }
    }
  }
}

/// 合并导入里要写的留言：新增的行与按本机 id 替换的行（图片路径已改写）。
class _CommentMergePlan {
  const _CommentMergePlan({required this.inserts, required this.replacements});

  const _CommentMergePlan.empty()
    : inserts = const <DiaryCommentsCompanion>[],
      replacements = const <int, DiaryCommentsCompanion>{};

  final List<DiaryCommentsCompanion> inserts;
  final Map<int, DiaryCommentsCompanion> replacements;
}

String _stripAiMemoryRunCursors(String statsJson) {
  if (statsJson.trim().isEmpty || statsJson == '{}') return statsJson;
  try {
    final decoded = jsonDecode(statsJson);
    if (decoded is! Map) return statsJson;
    final map = decoded.cast<String, Object?>();
    final removedDiary = map.remove('diaryCursorId') != null;
    final removedMsg = map.remove('messageCursorId') != null;
    return (removedDiary || removedMsg) ? jsonEncode(map) : statsJson;
  } on FormatException {
    return statsJson;
  }
}

String _mergeRunStatsKeepingLocalCursors({
  required String incomingStats,
  required String localStats,
}) {
  try {
    final incomingDecoded = jsonDecode(incomingStats);
    if (incomingDecoded is! Map) return incomingStats;
    final merged = incomingDecoded.cast<String, Object?>()
      ..remove('diaryCursorId')
      ..remove('messageCursorId');
    final localDecoded = jsonDecode(localStats);
    if (localDecoded is Map) {
      if (localDecoded['diaryCursorId'] is String) {
        merged['diaryCursorId'] = localDecoded['diaryCursorId'];
      }
      if (localDecoded['messageCursorId'] is int) {
        merged['messageCursorId'] = localDecoded['messageCursorId'];
      }
    }
    return jsonEncode(merged);
  } on FormatException {
    return _stripAiMemoryRunCursors(incomingStats);
  }
}
