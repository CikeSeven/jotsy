/// 局域网同步读取的原始行（`AppDatabase.readSyncRows` 的结果）。
///
/// 为什么不用 Drift 生成的数据类：
/// - 这些行要整批送进 `Isolate.run` 做规范化与哈希，只放纯 Dart 字段
///   （字符串、整数、布尔、null），不带 Drift 的类型与连接；
/// - 时间保留库里的原始整数（Unix 秒），布尔保留读出时的 0/1 含义：原始列
///   指纹（哈希缓存的键）要按“库里实际存的值”计算，不经 [DateTime] 的本地
///   时区换算；
/// - 日记行不带 `content_text`：它由正文推出、不参与哈希（规格 §2.2），一万篇
///   日记少搬一份纯文本。
///
/// 纯 Dart、无导入：数据库层与同步层都能直接引用。
library;

/// `diaries` 表的一行（不含 `content_text`）。时间为 Unix 秒。
class SyncRawDiary {
  const SyncRawDiary({
    required this.localId,
    required this.diaryId,
    required this.title,
    required this.content,
    required this.cover,
    required this.metadata,
    required this.createdAt,
    required this.updatedAt,
    required this.isArchived,
    required this.archivedAt,
    required this.isPinned,
    required this.capsuleUnlockAt,
    required this.capsuleLockedAt,
    required this.isDeleted,
    required this.deletedAt,
  });

  final int localId;
  final String diaryId;
  final String title;
  final String content;
  final String? cover;
  final String metadata;
  final int createdAt;
  final int updatedAt;
  final bool isArchived;
  final int? archivedAt;
  final bool isPinned;
  final int? capsuleUnlockAt;
  final int? capsuleLockedAt;
  final bool isDeleted;
  final int? deletedAt;
}

/// `tags` 表的一行。
class SyncRawTag {
  const SyncRawTag({
    required this.localId,
    required this.name,
    required this.color,
  });

  final int localId;
  final String name;
  final int color;
}

/// `diary_tags` 表的一行（两端都是本地 id）。
class SyncRawDiaryTag {
  const SyncRawDiaryTag({required this.diaryLocalId, required this.tagLocalId});

  final int diaryLocalId;
  final int tagLocalId;
}

/// `notebooks` 表的一行。时间为 Unix 秒。
class SyncRawNotebook {
  const SyncRawNotebook({
    required this.localId,
    required this.notebookId,
    required this.name,
    required this.kind,
    required this.visibility,
    required this.payload,
    required this.sortOrder,
    required this.isPinned,
    required this.isClosed,
    required this.createdAt,
    required this.updatedAt,
    required this.parentId,
  });

  final int localId;
  final String notebookId;
  final String name;
  final String kind;
  final String visibility;
  final String payload;
  final int sortOrder;
  final bool isPinned;
  final bool isClosed;
  final int createdAt;
  final int updatedAt;
  final String? parentId;
}

/// `diary_notebooks` 表的一行（两端都是本地 id）。`addedAt` 为 Unix 秒。
class SyncRawMembership {
  const SyncRawMembership({
    required this.diaryLocalId,
    required this.notebookLocalId,
    required this.chapterId,
    required this.position,
    required this.addedAt,
  });

  final int diaryLocalId;
  final int notebookLocalId;
  final String? chapterId;
  final int position;
  final int addedAt;
}

/// `diary_comments` 表的一行。`diaryId` 是日记业务 id；时间为 Unix 秒；
/// [images] 为图片列原值（JSON 路径数组，没有图片为 null）。
class SyncRawComment {
  const SyncRawComment({
    required this.localId,
    required this.commentId,
    required this.diaryId,
    required this.content,
    required this.mood,
    required this.createdAt,
    required this.editedAt,
    this.images,
    this.delta,
    this.quote,
  });

  final int localId;
  final String commentId;
  final String diaryId;
  final String content;
  final String? mood;
  final int createdAt;
  final int? editedAt;
  final String? images;

  /// 文字格式列原文（`diary_comment_rich_text.dart`）。
  final String? delta;

  /// 正文引用与锚点列原文（`diary_comment_quote.dart`）。
  final String? quote;
}

/// `diary_templates` 表的一行。时间为 Unix 秒。
class SyncRawTemplate {
  const SyncRawTemplate({
    required this.localId,
    required this.templateId,
    required this.name,
    required this.payload,
    required this.sortOrder,
    required this.createdAt,
    required this.updatedAt,
  });

  final int localId;
  final String templateId;
  final String name;
  final String payload;
  final int sortOrder;
  final int createdAt;
  final int updatedAt;
}

/// `anniversaries` 表的一行。时间为 Unix 秒。
class SyncRawAnniversary {
  const SyncRawAnniversary({
    required this.localId,
    required this.anniversaryId,
    required this.title,
    required this.baseDate,
    required this.recurrence,
    required this.lunarYear,
    required this.lunarMonth,
    required this.lunarDay,
    required this.linkedDiaryId,
    required this.note,
    required this.isPinned,
    required this.metadata,
    required this.createdAt,
    required this.updatedAt,
  });

  final int localId;
  final String anniversaryId;
  final String title;
  final String baseDate;
  final String recurrence;
  final int? lunarYear;
  final int? lunarMonth;
  final int? lunarDay;
  final String? linkedDiaryId;
  final String note;
  final bool isPinned;
  final String metadata;
  final int createdAt;
  final int updatedAt;
}

/// `day_moods` 表的一行。`updatedAt` 为 Unix 秒。
class SyncRawDayMood {
  const SyncRawDayMood({
    required this.day,
    required this.mood,
    required this.updatedAt,
  });

  final String day;
  final String mood;
  final int updatedAt;
}

/// `todo_lists` 表的一行。时间为 Unix 秒；[sortOrder] 是 REAL 列（读出时
/// 一律转成浮点数，见 `readSyncRows`）。
class SyncRawTodoList {
  const SyncRawTodoList({
    required this.localId,
    required this.listId,
    required this.name,
    required this.colorKey,
    required this.iconKey,
    required this.sortOrder,
    required this.metadata,
    required this.createdAt,
    required this.updatedAt,
  });

  final int localId;
  final String listId;
  final String name;
  final String colorKey;
  final String iconKey;
  final double sortOrder;
  final String metadata;
  final int createdAt;
  final int updatedAt;
}

/// `todos` 表的一行。时间为 Unix 秒；JSON 列（[reminders]、[repeat]、
/// [steps]、[metadata]）保留库里的原文，规范化时再解析。
class SyncRawTodo {
  const SyncRawTodo({
    required this.localId,
    required this.todoId,
    required this.listId,
    required this.title,
    required this.note,
    required this.priority,
    required this.dueDate,
    required this.dueMinute,
    required this.reminders,
    required this.repeat,
    required this.steps,
    required this.completedAt,
    required this.snoozedUntil,
    required this.linkedDiaryId,
    required this.sortOrder,
    required this.metadata,
    required this.createdAt,
    required this.updatedAt,
    this.habit,
  });

  final int localId;
  final String todoId;
  final String? listId;
  final String title;
  final String note;
  final int priority;
  final String? dueDate;
  final int? dueMinute;
  final String reminders;
  final String? repeat;
  final String steps;
  final int? completedAt;
  final int? snoozedUntil;
  final String? linkedDiaryId;
  final double sortOrder;
  final String metadata;
  final int createdAt;
  final int updatedAt;

  /// 打卡配置原文；null 为普通待办。
  final String? habit;
}

/// `todo_checkins` 表的一行。时间为 Unix 秒。
class SyncRawTodoCheckin {
  const SyncRawTodoCheckin({
    required this.localId,
    required this.checkinId,
    required this.todoId,
    required this.day,
    required this.value,
    required this.kind,
    required this.metadata,
    required this.createdAt,
  });

  final int localId;
  final String checkinId;
  final String todoId;
  final String day;
  final double value;
  final String kind;
  final String metadata;
  final int createdAt;
}

/// `todo_focus_sessions` 表的一行。时间为 Unix 秒。
class SyncRawTodoFocus {
  const SyncRawTodoFocus({
    required this.localId,
    required this.sessionId,
    required this.todoId,
    required this.startedAt,
    required this.endedAt,
    required this.plannedSeconds,
    required this.focusedSeconds,
    required this.outcome,
    required this.metadata,
  });

  final int localId;
  final String sessionId;
  final String? todoId;
  final int startedAt;
  final int endedAt;
  final int plannedSeconds;
  final int focusedSeconds;
  final String outcome;
  final String metadata;
}

/// `ai_memory_entities` 表的一行（不含纯本地派生统计）。时间为 Unix 秒。
class SyncRawAiMemoryEntity {
  const SyncRawAiMemoryEntity({
    required this.localId,
    required this.entityId,
    required this.kind,
    required this.name,
    required this.aliases,
    required this.relation,
    required this.summary,
    required this.status,
    required this.origin,
    required this.pinned,
    required this.createdAt,
    required this.updatedAt,
    required this.deletedAt,
  });

  final int localId;
  final String entityId;
  final String kind;
  final String name;
  final String aliases;
  final String? relation;
  final String summary;
  final String status;
  final String origin;
  final bool pinned;
  final int createdAt;
  final int updatedAt;
  final int? deletedAt;
}

/// `ai_memories` 表的一行（不含纯本地派生计数）。时间为 Unix 秒。
class SyncRawAiMemory {
  const SyncRawAiMemory({
    required this.localId,
    required this.memoryId,
    required this.kind,
    required this.entityId,
    required this.content,
    required this.attrs,
    required this.origin,
    required this.authority,
    required this.confidence,
    required this.importance,
    required this.status,
    required this.pinned,
    required this.sensitive,
    required this.validFrom,
    required this.validTo,
    required this.observedAt,
    required this.supersededBy,
    required this.createdAt,
    required this.updatedAt,
    required this.deletedAt,
  });

  final int localId;
  final String memoryId;
  final String kind;
  final String? entityId;
  final String content;
  final String attrs;
  final String origin;
  final int authority;
  final double? confidence;
  final int importance;
  final String status;
  final bool pinned;
  final bool sensitive;
  final int? validFrom;
  final int? validTo;
  final int observedAt;
  final String? supersededBy;
  final int createdAt;
  final int updatedAt;
  final int? deletedAt;
}

/// `ai_memory_sources` 表的一行。时间为 Unix 秒。
class SyncRawAiMemorySource {
  const SyncRawAiMemorySource({
    required this.memoryId,
    required this.sourceKind,
    required this.sourceId,
    required this.quote,
    required this.createdAt,
  });

  final String memoryId;
  final String sourceKind;
  final String sourceId;
  final String? quote;
  final int createdAt;
}

/// `ai_results` 表中 `kind = 'recap'` 的一行（AI 回顾）。时间为 Unix 秒。
class SyncRawAiRecap {
  const SyncRawAiRecap({
    required this.localId,
    required this.resultId,
    required this.periodStart,
    required this.periodEnd,
    required this.scope,
    required this.title,
    required this.content,
    required this.personaId,
    required this.meta,
    required this.createdAt,
  });

  final int localId;
  final String resultId;
  final int? periodStart;
  final int? periodEnd;
  final String scope;
  final String title;
  final String content;
  final String? personaId;
  final String meta;
  final int createdAt;
}

/// `ai_results` 表中 `kind = 'reply'` 且有 `diary_id` 的一行（AI 读后回应）。
/// 时间为 Unix 秒。
class SyncRawAiReply {
  const SyncRawAiReply({
    required this.localId,
    required this.resultId,
    required this.diaryId,
    required this.content,
    required this.personaId,
    required this.meta,
    required this.createdAt,
  });

  final int localId;
  final String resultId;
  final String diaryId;
  final String content;
  final String? personaId;
  final String meta;
  final int createdAt;
}

/// `diary_drafts` 表的一行（草稿箱）。时间为 Unix 秒。
class SyncRawDiaryDraft {
  const SyncRawDiaryDraft({
    required this.localId,
    required this.draftId,
    required this.title,
    required this.contentText,
    required this.payload,
    required this.createdAt,
    required this.updatedAt,
  });

  final int localId;
  final String draftId;
  final String title;
  final String contentText;
  final String payload;
  final int createdAt;
  final int updatedAt;
}

/// 同一个事务里读出的全部原始行（一致的快照）。
class SyncRawSnapshot {
  const SyncRawSnapshot({
    required this.diaries,
    required this.tags,
    required this.diaryTags,
    required this.notebooks,
    required this.memberships,
    required this.comments,
    required this.templates,
    required this.anniversaries,
    required this.dayMoods,
    required this.todoLists,
    required this.todos,
    this.todoFocusSessions = const <SyncRawTodoFocus>[],
    this.todoCheckins = const <SyncRawTodoCheckin>[],
    this.aiMemoryEntities = const <SyncRawAiMemoryEntity>[],
    this.aiMemories = const <SyncRawAiMemory>[],
    this.aiMemorySources = const <SyncRawAiMemorySource>[],
    this.aiRecaps = const <SyncRawAiRecap>[],
    this.aiReplies = const <SyncRawAiReply>[],
    this.diaryDrafts = const <SyncRawDiaryDraft>[],
  });

  final List<SyncRawDiary> diaries;
  final List<SyncRawTag> tags;
  final List<SyncRawDiaryTag> diaryTags;
  final List<SyncRawNotebook> notebooks;
  final List<SyncRawMembership> memberships;
  final List<SyncRawComment> comments;
  final List<SyncRawTemplate> templates;
  final List<SyncRawAnniversary> anniversaries;
  final List<SyncRawDayMood> dayMoods;
  final List<SyncRawTodoList> todoLists;
  final List<SyncRawTodo> todos;
  final List<SyncRawTodoFocus> todoFocusSessions;
  final List<SyncRawTodoCheckin> todoCheckins;
  final List<SyncRawAiMemoryEntity> aiMemoryEntities;
  final List<SyncRawAiMemory> aiMemories;
  final List<SyncRawAiMemorySource> aiMemorySources;
  final List<SyncRawAiRecap> aiRecaps;
  final List<SyncRawAiReply> aiReplies;
  final List<SyncRawDiaryDraft> diaryDrafts;
}
