part of 'app_database.dart';

/// AI 记忆系统的本机数据表（schema v25，不建外键）：
/// - `ai_memories`：记忆条目（一句话事实、偏好、时期、事件、待跟进、规律、其他）
/// - `ai_memory_sources`：每条记忆 / 实体的来源溯源（日记、对话消息、用户手写、回顾）
/// - `ai_memory_entities`：人物、地点、宠物、组织实体及别名、统计与滚动摘要
/// - `ai_memory_log`：每次增删改的审计与撤销日志
/// - `ai_memory_runs`：整理记忆的执行记录与增量水位
///
/// 约定：
/// 1. 业务实体以业务 id（UUID v4）为唯一标识，备份合并与局域网同步均按它识别；
/// 2. 库里不开外键，彻底删除日记、修改私密 / 回收站 / 胶囊 / 排除设置、删除对话、
///    覆盖恢复与同步写库时在同一事务中显式清理或重算来源（见
///    `app_database_ai_memory_cascade_ops.dart`）；
/// 3. FTS5 trigram 虚拟表与触发器在运行期探测能力后按需创建，不支持的平台静默
///    回退到 LIKE 检索。

@DataClassName('AiMemoryRow')
@TableIndex(
  name: 'idx_ai_memories_status_kind',
  columns: <Symbol>{#status, #kind},
)
@TableIndex(name: 'idx_ai_memories_entity', columns: <Symbol>{#entityId})
@TableIndex(name: 'idx_ai_memories_updated', columns: <Symbol>{#updatedAt})
@TableIndex(name: 'idx_ai_memories_deleted', columns: <Symbol>{#deletedAt})
class AiMemories extends Table {
  IntColumn get id => integer().autoIncrement()();

  TextColumn get memoryId => text().named('memory_id').unique()();

  /// `profile` / `preference` / `person` / `place` / `pet` / `org` /
  /// `period` / `event` / `pattern` / `followup` / `note`。
  TextColumn get kind => text()();

  /// 关联实体业务 id（`ai_memory_entities.entity_id`），可空。
  TextColumn get entityId => text().named('entity_id').nullable()();

  /// 一句话内容（用户可见）。
  TextColumn get content => text()();

  /// 扩展属性 JSON（如 `due` / `granularity` / `category` / `conflictMemoryId`）。
  TextColumn get attrs => text().withDefault(const Constant('{}'))();

  /// 来源权威类型：`user_written` / `user_said` / `imported` /
  /// `chat_inferred` / `diary_inferred` / `pattern_inferred`。
  TextColumn get origin => text()();

  /// 1–5 权威等级，由 [origin] 推出，冗余存储便于排序。
  IntColumn get authority => integer()();

  /// 推断类置信度 0–1；用户写 / 说为 null（视为 1）。
  RealColumn get confidence => real().nullable()();

  /// 重要度 1–5。
  IntColumn get importance => integer().withDefault(const Constant(3))();

  /// `pending` / `active` / `suspended` / `superseded` / `archived` / `deleted`。
  TextColumn get status => text().withDefault(const Constant('active'))();

  DateTimeColumn get validFrom => dateTime().named('valid_from').nullable()();

  DateTimeColumn get validTo => dateTime().named('valid_to').nullable()();

  DateTimeColumn get observedAt => dateTime().named('observed_at')();

  TextColumn get supersededBy => text().named('superseded_by').nullable()();

  BoolColumn get pinned => boolean().withDefault(const Constant(false))();

  BoolColumn get sensitive => boolean().withDefault(const Constant(false))();

  IntColumn get useCount =>
      integer().named('use_count').withDefault(const Constant(0))();

  DateTimeColumn get lastUsedAt =>
      dateTime().named('last_used_at').nullable()();

  DateTimeColumn get createdAt => dateTime().named('created_at')();

  DateTimeColumn get updatedAt => dateTime().named('updated_at')();

  DateTimeColumn get deletedAt => dateTime().named('deleted_at').nullable()();

  /// 乐观并发版本，每次内容或状态变更自增。
  IntColumn get version => integer().withDefault(const Constant(1))();
}

@DataClassName('AiMemorySourceRow')
@TableIndex(
  name: 'idx_ai_memory_sources_source',
  columns: <Symbol>{#sourceKind, #sourceId},
)
class AiMemorySources extends Table {
  /// 所属记忆（`memory_id`）或实体（`entity_id`）的业务 id。
  TextColumn get memoryId => text().named('memory_id')();

  /// `diary` / `message` / `user` / `recap`。
  TextColumn get sourceKind => text().named('source_kind')();

  /// `diaryId` / `messageId` / `''`（用户手写） / `resultId`。
  TextColumn get sourceId => text().named('source_id')();

  /// 证据摘句（≤ 60 字），只给用户核对；来源删除时一并清除。
  TextColumn get quote => text().nullable()();

  DateTimeColumn get createdAt => dateTime().named('created_at')();

  @override
  Set<Column<Object>> get primaryKey => <Column<Object>>{
    memoryId,
    sourceKind,
    sourceId,
  };
}

@DataClassName('AiMemoryEntityRow')
@TableIndex(
  name: 'idx_ai_memory_entities_status_kind',
  columns: <Symbol>{#status, #kind},
)
@TableIndex(
  name: 'idx_ai_memory_entities_updated',
  columns: <Symbol>{#updatedAt},
)
@TableIndex(
  name: 'idx_ai_memory_entities_deleted',
  columns: <Symbol>{#deletedAt},
)
class AiMemoryEntities extends Table {
  IntColumn get id => integer().autoIncrement()();

  TextColumn get entityId => text().named('entity_id').unique()();

  /// `person` / `place` / `pet` / `org`。
  TextColumn get kind => text()();

  TextColumn get name => text()();

  /// 别名 JSON 字符串数组（如 `["妈","老妈","母亲"]`）。
  TextColumn get aliases => text().withDefault(const Constant('[]'))();

  /// 与用户的关系（如“同事”“外婆”）。
  TextColumn get relation => text().nullable()();

  /// 滚动摘要（≤ 300 字）。
  TextColumn get summary => text().withDefault(const Constant(''))();

  DateTimeColumn get firstSeenAt =>
      dateTime().named('first_seen_at').nullable()();

  DateTimeColumn get lastSeenAt =>
      dateTime().named('last_seen_at').nullable()();

  IntColumn get mentionCount =>
      integer().named('mention_count').withDefault(const Constant(0))();

  TextColumn get status => text().withDefault(const Constant('active'))();

  TextColumn get origin => text()();

  IntColumn get authority => integer()();

  BoolColumn get pinned => boolean().withDefault(const Constant(false))();

  DateTimeColumn get createdAt => dateTime().named('created_at')();

  DateTimeColumn get updatedAt => dateTime().named('updated_at')();

  DateTimeColumn get deletedAt => dateTime().named('deleted_at').nullable()();

  IntColumn get version => integer().withDefault(const Constant(1))();
}

@DataClassName('AiMemoryLogRow')
@TableIndex(
  name: 'idx_ai_memory_log_target',
  columns: <Symbol>{#targetId, #createdAt},
)
@TableIndex(
  name: 'idx_ai_memory_log_actor',
  columns: <Symbol>{#actorKind, #actorId},
)
@TableIndex(name: 'idx_ai_memory_log_created', columns: <Symbol>{#createdAt})
class AiMemoryLogs extends Table {
  @override
  String get tableName => 'ai_memory_log';

  IntColumn get id => integer().autoIncrement()();

  TextColumn get logId => text().named('log_id').unique()();

  TextColumn get targetId => text().named('target_id')();

  /// `memory` / `entity`。
  TextColumn get targetKind => text().named('target_kind')();

  /// `add` / `update` / `supersede` / `suspend` / `resume` / `confirm` /
  /// `reject` / `archive` / `delete` / `restore` / `purge`。
  TextColumn get op => text()();

  /// 变更前 JSON 快照（purge 时抹掉正文）。
  TextColumn get before => text().nullable()();

  /// 变更后 JSON 快照（purge 时抹掉正文）。
  TextColumn get after => text().nullable()();

  /// `user` / `agent` / `consolidation` / `system`。
  TextColumn get actorKind => text().named('actor_kind')();

  /// 对应 messageId / runId / 空串。
  TextColumn get actorId =>
      text().named('actor_id').withDefault(const Constant(''))();

  DateTimeColumn get createdAt => dateTime().named('created_at')();
}

@DataClassName('AiMemoryRunRow')
@TableIndex(name: 'idx_ai_memory_runs_created', columns: <Symbol>{#createdAt})
class AiMemoryRuns extends Table {
  IntColumn get id => integer().autoIncrement()();

  TextColumn get runId => text().named('run_id').unique()();

  DateTimeColumn get diaryWatermarkFrom =>
      dateTime().named('diary_watermark_from').nullable()();

  DateTimeColumn get diaryWatermarkTo =>
      dateTime().named('diary_watermark_to').nullable()();

  DateTimeColumn get messageWatermarkTo =>
      dateTime().named('message_watermark_to').nullable()();

  TextColumn get providerName =>
      text().named('provider_name').withDefault(const Constant(''))();

  TextColumn get model => text().withDefault(const Constant(''))();

  /// 统计与结果摘要 JSON。
  TextColumn get stats => text().withDefault(const Constant('{}'))();

  /// `done` / `stopped` / `error`。
  TextColumn get status => text().withDefault(const Constant('done'))();

  DateTimeColumn get createdAt => dateTime().named('created_at')();
}
