import 'dart:io';
import 'dart:convert';
import 'dart:math';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:meta/meta.dart';
import 'package:path/path.dart' as p;

import '../../utils/text_stats.dart';
import '../../utils/text_truncate.dart';
import 'content_codec.dart';
import 'database_diagnostics.dart';
import 'diary_blocks/diary_link_target.dart';
import 'diary_comment_images.dart';
import 'diary_comment_quote.dart';
import 'diary_comment_rich_text.dart';
import 'rich_text/inline_rich_text.dart';
import 'diary_list_scope.dart';
import 'diary_search_terms.dart';
import 'local_date_text.dart';
import 'notebook_payload.dart';
import 'sync_rows.dart';
import 'todo_focus.dart';
import 'todo_habit_stats.dart';
import 'todo_habits.dart';
import 'todo_lead.dart';
import 'todo_recurrence.dart';
import 'todo_rules.dart';
import 'todo_sections.dart';
import 'todo_tags.dart';
import '../services/ai/memory/ai_memory_fusion.dart';
import '../services/day_start_settings.dart';
import '../services/ai/memory/ai_memory_types.dart';
import '../services/app_data_directory.dart';
import '../services/app_diagnostics.dart';

export 'ai_message_images.dart';
export 'diary_comment_images.dart';
export 'diary_comment_quote.dart';
export 'diary_comment_rich_text.dart';
export 'diary_list_scope.dart';
export 'diary_search_terms.dart';
export 'local_date_text.dart';
export 'notebook_cover_style.dart';
export 'notebook_payload.dart';
export 'notebook_rules.dart';
export 'sync_rows.dart';
export 'todo_focus.dart';
export 'todo_habit_stats.dart';
export 'todo_habits.dart';
export 'todo_lead.dart';
export 'todo_recurrence.dart';
export 'todo_rules.dart';
export 'todo_sections.dart';
export 'todo_tags.dart';

part 'app_database.g.dart';
part 'app_database_schema.dart';
part 'app_database_tag_ops.dart';
part 'app_database_diary_writes.dart';
part 'app_database_diary_batch_writes.dart';
part 'app_database_diary_scope_sql.dart';
part 'app_database_diary_search_sql.dart';
part 'app_database_diary_queries.dart';
part 'app_database_diary_list_queries.dart';
part 'app_database_migrations.dart';
part 'app_database_anniversary_schema.dart';
part 'app_database_anniversary_ops.dart';
part 'app_database_draft_schema.dart';
part 'app_database_draft_ops.dart';
part 'app_database_template_schema.dart';
part 'app_database_template_ops.dart';
part 'app_database_notebook_schema.dart';
part 'app_database_notebook_ops.dart';
part 'app_database_notebook_entry_ops.dart';
part 'app_database_notebook_stats_ops.dart';
part 'app_database_explore_ops.dart';
part 'app_database_place_history_ops.dart';
part 'app_database_notebook_hierarchy.dart';
part 'app_database_notebook_tree_ops.dart';
part 'app_database_notebook_transfer_ops.dart';
part 'app_database_day_mood_schema.dart';
part 'app_database_day_mood_ops.dart';
part 'app_database_comment_schema.dart';
part 'app_database_comment_ops.dart';
part 'app_database_sync_ops.dart';
part 'app_database_sync_writes.dart';
part 'app_database_sync_order.dart';
part 'app_database_diary_link_ops.dart';
part 'app_database_ai_schema.dart';
part 'app_database_ai_ops.dart';
part 'app_database_ai_context_ops.dart';
part 'app_database_ai_memory_schema.dart';
part 'app_database_ai_memory_ops.dart';
part 'app_database_ai_memory_entity_ops.dart';
part 'app_database_ai_memory_cascade_ops.dart';
part 'app_database_media_repair_ops.dart';
part 'app_database_storage_ops.dart';
part 'app_database_todo_schema.dart';
part 'app_database_todo_queries.dart';
part 'app_database_todo_ops.dart';
part 'app_database_todo_complete_ops.dart';
part 'app_database_todo_list_ops.dart';
part 'app_database_todo_batch_ops.dart';
part 'app_database_todo_detail_ops.dart';
part 'app_database_todo_tag_ops.dart';
part 'app_database_todo_section_ops.dart';
part 'app_database_todo_focus_ops.dart';
part 'app_database_todo_habit_ops.dart';

@DriftDatabase(
  tables: <Type>[
    Diaries,
    Tags,
    DiaryTags,
    Anniversaries,
    DiaryDrafts,
    DiaryTemplates,
    Notebooks,
    DiaryNotebooks,
    DayMoods,
    DiaryComments,
    AiConversations,
    AiMessages,
    AiResults,
    AiMemories,
    AiMemorySources,
    AiMemoryEntities,
    AiMemoryLogs,
    AiMemoryRuns,
    TodoLists,
    Todos,
    TodoFocusSessions,
    TodoCheckins,
  ],
)
class AppDatabase extends _$AppDatabase
    with
        _AppDatabaseTagOps,
        _AppDatabaseDiaryScopeSql,
        _AppDatabaseDiarySearchSql,
        _AppDatabaseDiaryQueries,
        _AppDatabaseDiaryListQueries,
        _AppDatabaseAiContextOps,
        _AppDatabaseAiMemoryOps,
        _AppDatabaseAiMemoryCascadeOps,
        _AppDatabaseAiMemoryEntityOps,
        _AppDatabaseNotebookEntryOps,
        _AppDatabaseDiaryWrites,
        _AppDatabaseDiaryBatchWrites,
        _AppDatabaseAnniversaryOps,
        _AppDatabaseDraftOps,
        _AppDatabaseTemplateOps,
        _AppDatabaseNotebookTreeOps,
        _AppDatabaseNotebookOps,
        _AppDatabaseNotebookTransferOps,
        _AppDatabaseNotebookStatsOps,
        _AppDatabaseExploreOps,
        _AppDatabasePlaceHistoryOps,
        _AppDatabaseDayMoodOps,
        _AppDatabaseCommentOps,
        _AppDatabaseSyncOps,
        _AppDatabaseSyncWrites,
        _AppDatabaseSyncOrder,
        _AppDatabaseDiaryLinkOps,
        _AppDatabaseAiOps,
        _AppDatabaseStorageOps,
        _AppDatabaseMediaRepairOps,
        _AppDatabaseTodoQueries,
        _AppDatabaseTodoOps,
        _AppDatabaseTodoCompleteOps,
        _AppDatabaseTodoListOps,
        _AppDatabaseTodoBatchOps,
        _AppDatabaseTodoDetailOps,
        _AppDatabaseTodoTagOps,
        _AppDatabaseTodoSectionOps,
        _AppDatabaseTodoFocusOps,
        _AppDatabaseTodoHabitOps,
        _AppDatabaseMigrations {
  AppDatabase() : super(_openConnection().interceptWith(DatabaseDiagnostics()));

  /// 打开指定路径的 SQLite 数据库文件（桌面数据迁移与路径重绑用）。
  AppDatabase.openFile(File file)
    : super(
        LazyDatabase(
          () async => NativeDatabase.createInBackground(
            file,
            setup: _configureSqliteConnection,
          ),
        ).interceptWith(DatabaseDiagnostics()),
      );

  /// 测试专用构造：注入自定义 [QueryExecutor]（如内存库），
  /// 便于在不依赖文件系统的前提下验证迁移与查询行为。
  @visibleForTesting
  AppDatabase.forTesting(QueryExecutor executor)
    : super(executor.interceptWith(DatabaseDiagnostics()));

  Future<void>? _closing;
  bool _providerDisposeCloseDeferred = false;

  /// 将 `appDatabaseProvider.onDispose` 的自动关库权移交给数据迁移流程。
  ///
  /// 桌面端切换数据位置时，须先卸载旧 `ProviderScope` 取消全部 Riverpod 暂停流，
  /// 再等局域网同步、媒体回收、网盘自动备份与归档队列排空后才真正关库；若卸载时
  /// 立即关库，尚在队列中的备份或同步会读到已关闭连接。调用方须在 `finally` 中
  /// 兜底执行 [close]（若未接管成功则调用 [restoreProviderDisposeClose]）。
  void deferProviderDisposeClose() {
    _providerDisposeCloseDeferred = true;
  }

  /// 撤销 [deferProviderDisposeClose]（用于宿主未真正接管卸载的兜底路径）。
  void restoreProviderDisposeClose() {
    _providerDisposeCloseDeferred = false;
  }

  /// 供 `appDatabaseProvider.onDispose` 调用：未被迁移流程接管时立即关库。
  Future<void> closeFromProviderDispose() {
    if (_providerDisposeCloseDeferred) return Future<void>.value();
    return close();
  }

  /// 幂等关闭连接并复用同一次关闭 Future。
  @override
  Future<void> close() => _closing ??= super.close();

  /// 释放 SQLite 原生页缓存、lookaside 与 FTS5 工作内存回操作系统（切后台或
  /// 低内存压力时由 `AppMemoryManager` 调用）。连接正在关闭或已关闭时静默跳过。
  Future<void> shrinkMemory() async {
    if (_closing != null) return;
    try {
      await customStatement('PRAGMA shrink_memory');
    } catch (_) {
      // 关闭竞争或测试自定义 executor 不支持时忽略。
    }
  }

  /// 新的业务唯一 id（UUID v4），与日记、纪念日、草稿、模板、日记本、留言写库时生成的
  /// 同一种。
  /// 供数据库之外需要先定好 id 的场合使用（如旧备份里的单份草稿转为草稿行）。
  static String newBusinessId() => _newBusinessUuid();

  @override
  int get schemaVersion => 27;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (Migrator m) async {
      await m.createAll();
      await ensureAiMemoryFts();
    },
    beforeOpen: (OpeningDetails details) async {
      await ensureAiMemoryFts();
    },
    onUpgrade: (Migrator m, int from, int to) async {
      // v9 新增独立的纪念日表，与日记表无关联，放在最前：下面 v1 的分支
      // 重建日记表后直接 return，排在后面会被跳过。
      if (from < 9) {
        await m.createTable(anniversaries);
      }
      // v11 草稿箱表同样独立于日记表，也要排在 v1 分支之前。
      if (from < 11) {
        await _migrateAddDiaryDrafts(m);
      }
      // v12 日记模板表同样独立，排在 v1 分支之前。
      if (from < 12) {
        await _migrateAddDiaryTemplates(m);
      }
      // v13 日记本表与关联表只引用日记的本地 id、不改日记表，同样排在 v1
      // 分支之前。
      if (from < 13) {
        await _migrateAddNotebooks(m);
      }
      // v14 这天的心情表只以日期为键、与其他表都无关联，同样排在 v1 分支之前。
      if (from < 14) {
        await _migrateAddDayMoods(m);
      }
      // v15 日记本加上级列（嵌套），只动日记本表，同样排在 v1 分支之前；
      // 必须在 v13 分支之后：从 v13 之前升级时那里已按最新定义建表、自带此列。
      if (from < 15) {
        await _migrateNotebooksAddParent(m);
      }
      // v16 日记留言表只存日记的业务 id、不改日记表，同样排在 v1 分支之前。
      if (from < 16) {
        await _migrateAddDiaryComments(m);
      }
      // v17 AI 助手的三张表只存日记的业务 id、不改日记表，同样排在 v1
      // 分支之前。
      if (from < 17) {
        await _migrateAddAiTables(m);
      }
      // v18 留言加图片列，只动留言表，同样排在 v1 分支之前；必须在 v16 分支
      // 之后：从 v16 之前升级时那里已按最新定义建表、自带此列。
      if (from < 18) {
        await _migrateDiaryCommentsAddImages(m);
      }
      // v19 待办的清单表与待办表独立于日记表（只存日记的业务 id），同样排在
      // v1 分支之前。
      if (from < 19) {
        await _migrateAddTodos(m);
      }
      // v20 AI 消息加工具步骤列，只动 ai_messages，同样排在 v1 分支之前；
      // 必须在 v17 分支之后：从 v17 之前升级时那里已按最新定义建表、自带此列。
      if (from < 20) {
        await _migrateAiMessagesAddSteps(m);
      }
      // v21 AI 对话加回答选项列，只动 ai_conversations，同样排在 v1 分支
      // 之前；必须在 v17 分支之后（理由同 v20）。
      if (from < 21) {
        await _migrateAiConversationsAddOptions(m);
      }
      // v22 AI 消息加图片列，只动 ai_messages，同样排在 v1 分支之前；必须
      // 在 v17 分支之后（理由同 v20）。
      if (from < 22) {
        await _migrateAiMessagesAddImages(m);
      }
      // v23 留言加格式列，只动留言表，同样排在 v1 分支之前；必须在 v16
      // 分支之后（理由同 v18）。
      if (from < 23) {
        await _migrateDiaryCommentsAddDelta(m);
      }
      // v24 专注记录表只存待办的业务 id、与其他表都无关联，同样排在 v1
      // 分支之前。
      if (from < 24) {
        await _migrateAddTodoFocus(m);
      }
      // v25 AI 记忆系统的五张表（与 FTS5 索引）只存业务 id、不改日记表，同样
      // 排在 v1 分支之前。
      if (from < 25) {
        await _migrateAddAiMemory(m);
      }
      // v26 打卡：待办表加 `habit` 列、新增打卡记录表（只存待办的业务 id），
      // 同样排在 v1 分支之前；必须在 v19 分支之后：从 v19 之前升级时那里已按
      // 最新定义建表、自带此列。
      if (from < 26) {
        await _migrateAddTodoHabits(m);
      }
      // v27 引用评论：留言表加可空 `quote` 列，只动留言表，同样排在 v1 分支
      // 之前；必须在 v16 分支之后（从 v16 之前升级时那里已按最新定义建表、
      // 自带此列）。
      if (from < 27) {
        await _migrateDiaryCommentsAddQuote(m);
      }
      if (from < 2) {
        await _migrateDiariesAddBusinessId();
        // v1 分支已重建最新日记结构，不再逐列迁移，但仍需补齐当前索引。
        await _migrateAddPerformanceIndexes();
        await _migrateAddDiaryListIndexes(m);
        return;
      }
      if (from < 3) {
        await _migrateDiariesAddArchiveFields();
      }
      if (from < 4) {
        await _migrateDiariesAddCoverField();
      }
      if (from < 5) {
        await _migrateDiariesAddPinnedField();
      }
      if (from < 6) {
        await _migrateDiariesAddCapsuleFields();
      }
      if (from < 7) {
        await _migrateAddPerformanceIndexes();
      }
      if (from < 8) {
        await _migrateRebindImportedMediaPaths();
      }
      if (from < 10) {
        await _migrateAddDiaryListIndexes(m);
      }
    },
  );
}

/// 数据库文件名（在应用数据根目录下）；存储管理按它统计数据库占用。
const String appDatabaseFileName = 'node_diary.sqlite';

/// 打开 SQLite 连接。
///
/// 数据库存储在应用数据根目录（[appDataRootDirectory]：手机为文档目录，
/// 桌面为应用支持目录），文件名固定为 [appDatabaseFileName]。
/// 使用后台 isolate 建库，避免阻塞主线程。
LazyDatabase _openConnection() {
  return LazyDatabase(() async {
    final root = await appDataRootDirectory();
    final file = File(p.join(root.path, appDatabaseFileName));
    return NativeDatabase.createInBackground(
      file,
      setup: _configureSqliteConnection,
    );
  });
}

/// 为 SQLite 原生连接应用内存与并发 PRAGMA：
/// - `WAL` + `synchronous = FULL` + `busy_timeout = 5000`：在保证掉电/崩溃后
///   已提交日记不丢失的前提下提升读写并发，并匹配数据迁移的
///   `PRAGMA wal_checkpoint(TRUNCATE)`；
/// - `cache_size = -2000`（手机 2 MiB）/ `-4000`（桌面 4 MiB）：封顶页缓存；
/// - `temp_store = FILE`：避免大表排序/聚合/CTE 临时 B-tree 膨胀进程 RAM；
/// - `mmap_size = 0`：防止 mmap 文件映射把整库文件计入常驻 RSS。
///
/// 保持顶层函数（不捕获外层闭包），确保 Drift 后台 isolate 零额外对象传递。
void _configureSqliteConnection(dynamic rawDb) {
  final isDesktop = Platform.isLinux || Platform.isWindows || Platform.isMacOS;
  final cacheSize = isDesktop ? -4000 : -2000;
  for (final pragma in <String>[
    'PRAGMA journal_mode = WAL',
    'PRAGMA synchronous = FULL',
    'PRAGMA busy_timeout = 5000',
    'PRAGMA cache_size = $cacheSize',
    'PRAGMA temp_store = FILE',
    'PRAGMA mmap_size = 0',
  ]) {
    try {
      rawDb.execute(pragma);
    } catch (_) {
      // 个别只读或特殊环境跳过即可。
    }
  }
}
