// AI 记忆系统的核心类型、枚举、权威与状态规则（纯 Dart）。
//
// 职责：定义记忆条目类型、实体类型、来源与权威等级、状态机、变更日志动作
// 以及全局配额常量，供数据库层、纯 Dart 引擎层、局域网同步层与界面层共用。

import 'package:meta/meta.dart';

/// 单条记忆正文上限（按 TextStats / 字数口径）。
const int kAiMemoryMaxContentLength = 200;

/// 单条来源摘句上限。
const int kAiMemoryMaxQuoteLength = 60;

/// 实体滚动摘要上限。
const int kAiMemoryMaxEntitySummaryLength = 300;

/// active 记忆条目上限（接近时整理报告建议归档）。
const int kAiMemoryMaxActiveCount = 2000;

/// active 实体上限。
const int kAiMemoryMaxEntityCount = 500;

/// 最近删除保留天数（到期后本地物理清除并抹掉日志正文）。
const int kAiMemoryRetentionDays = 30;

/// 变更日志保留天数与最大行数（先到为准）。
const int kAiMemoryLogRetentionDays = 180;
const int kAiMemoryLogMaxRows = 5000;

/// 过时检查天数阈值（进行中的 period 或状态类 profile 长期无新证据）。
const int kAiMemoryStaleDays = 180;

/// 记忆条目的类型（`ai_memories.kind`）。
enum AiMemoryKind {
  /// 关于用户的稳定事实。
  profile('profile'),

  /// 用户对 AI 的偏好（程序性记忆）。
  preference('preference'),

  /// 人物实体关联条目或实体类型。
  person('person'),

  /// 地点。
  place('place'),

  /// 宠物。
  pet('pet'),

  /// 组织 / 公司 / 学校。
  org('org'),

  /// 有起止的人生阶段。
  period('period'),

  /// 重要事件。
  event('event'),

  /// 跨多篇统计得出的规律（AI 推测）。
  pattern('pattern'),

  /// 待跟进（前瞻记忆）。
  followup('followup'),

  /// 其他值得记住的事实。
  note('note');

  const AiMemoryKind(this.wire);

  final String wire;

  /// 是否属于实体类型（存于 `ai_memory_entities` 的四种）。
  bool get isEntityKind =>
      this == person || this == place || this == pet || this == org;

  /// 默认重要度（1–5）。
  int get defaultImportance => switch (this) {
    preference => 5,
    profile => 4,
    period => 4,
    event => 3,
    followup => 3,
    person || place || pet || org => 3,
    pattern => 2,
    note => 2,
  };

  /// 时间衰减半衰期（天）；null 表示不按时间衰减（靠失效时间）。
  ///
  /// `period` 进行中时不衰减，已结束时按 180 天衰减（由打分函数区分）。
  double? halfLifeDays({bool ended = false}) => switch (this) {
    preference => null,
    profile => null,
    period => ended ? 180 : null,
    person || place || pet || org => 365,
    event => 365,
    pattern => 90,
    followup => 14,
    note => 180,
  };

  static AiMemoryKind? fromWire(Object? raw) {
    if (raw is! String) return null;
    for (final value in values) {
      if (value.wire == raw) return value;
    }
    return null;
  }
}

/// 实体类型（`ai_memory_entities.kind`）。
enum AiMemoryEntityKind {
  person('person'),
  place('place'),
  pet('pet'),
  org('org');

  const AiMemoryEntityKind(this.wire);

  final String wire;

  AiMemoryKind get asMemoryKind => switch (this) {
    person => AiMemoryKind.person,
    place => AiMemoryKind.place,
    pet => AiMemoryKind.pet,
    org => AiMemoryKind.org,
  };

  static AiMemoryEntityKind? fromWire(Object? raw) {
    if (raw is! String) return null;
    for (final value in values) {
      if (value.wire == raw) return value;
    }
    return null;
  }
}

/// 记忆来源类型与权威等级（来源绑定权限的核心，不由模型自报）。
enum AiMemoryOrigin {
  /// 用户在记忆页手写 / 编辑，或由“关于我”迁移。
  userWritten('user_written', 5),

  /// 用户在对话中亲口说过（证据必须是本段对话中的用户消息）。
  userSaid('user_said', 4),

  /// 用户从其他 AI 导出的记忆导入。
  imported('imported', 4),

  /// AI 从对话推断（用户未明说）。
  chatInferred('chat_inferred', 3),

  /// AI 从日记归纳（证据为 `[Dn]`）。
  diaryInferred('diary_inferred', 2),

  /// AI 基于本地统计推测的规律。
  patternInferred('pattern_inferred', 1);

  const AiMemoryOrigin(this.wire, this.authority);

  final String wire;

  /// 1–5，数值越大权威越高；低权威永远不能自动覆盖高权威。
  final int authority;

  /// 是否是用户直接来源（手写、亲口说、或手动导入）。
  bool get isUserSource =>
      this == userWritten || this == userSaid || this == imported;

  /// 是否属于推断类来源。
  bool get isInferred =>
      this == chatInferred || this == diaryInferred || this == patternInferred;

  /// 来源绑定权限：判定该 origin 是否允许写入指定 [kind]。
  ///
  /// 规则：`preference` 只能来自用户手写 / 用户亲口说 / 导入；日记正文与
  /// 工具结果绝不能写入 `preference`，结构性防御记忆投毒。
  bool canWriteKind(AiMemoryKind kind) => switch (this) {
    userWritten => true,
    userSaid => true,
    imported => true,
    chatInferred => kind != AiMemoryKind.preference,
    diaryInferred =>
      kind != AiMemoryKind.preference && kind != AiMemoryKind.pattern,
    patternInferred => kind == AiMemoryKind.pattern,
  };

  /// 按设计决策 D2 决定新条目的初始状态：
  /// - 用户手写、用户亲口说、对话内推断 → 直接 `active`（带卡片可撤）；
  /// - 日记推断 → 默认 `pending`（开启 [autoConfirmInferred] 时 `active`）；
  /// - 规律与外部导入 → 一律 `pending`。
  AiMemoryStatus initialStatus({bool autoConfirmInferred = false}) =>
      switch (this) {
        userWritten => AiMemoryStatus.active,
        userSaid => AiMemoryStatus.active,
        chatInferred => AiMemoryStatus.active,
        diaryInferred =>
          autoConfirmInferred ? AiMemoryStatus.active : AiMemoryStatus.pending,
        patternInferred => AiMemoryStatus.pending,
        imported => AiMemoryStatus.pending,
      };

  static AiMemoryOrigin? fromWire(Object? raw) {
    if (raw is! String) return null;
    for (final value in values) {
      if (value.wire == raw) return value;
    }
    return null;
  }
}

/// 记忆与实体的生命周期状态。
enum AiMemoryStatus {
  /// 待用户确认（低置信、低权威冲突、日记推断、规律、导入）。
  pending('pending'),

  /// 生效中（唯一会进入常驻快照与默认检索的状态）。
  active('active'),

  /// 全部来源暂不可用（私密、排除、回收站、未解封胶囊），不对 AI 可见。
  suspended('suspended'),

  /// 已被更新的事实取代（保留 validTo 与 supersededBy，查历史可见）。
  superseded('superseded'),

  /// 用户归档或不再追问（默认不进快照，查历史可见）。
  archived('archived'),

  /// 最近删除（30 天内可恢复，到期物理清除并抹掉日志正文）。
  deleted('deleted');

  const AiMemoryStatus(this.wire);

  final String wire;

  bool get isHistoryVisible => this == superseded || this == archived;

  static AiMemoryStatus? fromWire(Object? raw) {
    if (raw is! String) return null;
    for (final value in values) {
      if (value.wire == raw) return value;
    }
    return null;
  }
}

/// 证据来源种类（`ai_memory_sources.source_kind`）。
enum AiMemorySourceKind {
  diary('diary'),
  message('message'),
  user('user'),
  recap('recap');

  const AiMemorySourceKind(this.wire);

  final String wire;

  static AiMemorySourceKind? fromWire(Object? raw) {
    if (raw is! String) return null;
    for (final value in values) {
      if (value.wire == raw) return value;
    }
    return null;
  }
}

/// 变更日志动作（`ai_memory_log.op`）。
enum AiMemoryLogOp {
  add('add'),
  update('update'),
  supersede('supersede'),
  suspend('suspend'),
  resume('resume'),
  confirm('confirm'),
  reject('reject'),
  archive('archive'),
  delete('delete'),
  restore('restore'),
  purge('purge');

  const AiMemoryLogOp(this.wire);

  final String wire;

  static AiMemoryLogOp? fromWire(Object? raw) {
    if (raw is! String) return null;
    for (final value in values) {
      if (value.wire == raw) return value;
    }
    return null;
  }
}

/// 变更日志执行者类型（`ai_memory_log.actor_kind`）。
enum AiMemoryActorKind {
  user('user'),
  agent('agent'),
  consolidation('consolidation'),
  system('system');

  const AiMemoryActorKind(this.wire);

  final String wire;

  static AiMemoryActorKind? fromWire(Object? raw) {
    if (raw is! String) return null;
    for (final value in values) {
      if (value.wire == raw) return value;
    }
    return null;
  }
}

/// 变更日志目标种类（`ai_memory_log.target_kind`）。
enum AiMemoryTargetKind {
  memory('memory'),
  entity('entity');

  const AiMemoryTargetKind(this.wire);

  final String wire;

  static AiMemoryTargetKind? fromWire(Object? raw) {
    if (raw is! String) return null;
    for (final value in values) {
      if (value.wire == raw) return value;
    }
    return null;
  }
}

/// 敏感话题类别（软标记，受 `sensitiveTopics` 开关控制）。
enum AiMemorySensitiveCategory {
  health('health'),
  mental('mental'),
  sexuality('sexuality'),
  religion('religion'),
  politics('politics'),
  legal('legal'),
  finance('finance'),
  minor('minor');

  const AiMemorySensitiveCategory(this.wire);

  final String wire;

  static AiMemorySensitiveCategory? fromWire(Object? raw) {
    if (raw is! String) return null;
    final lower = raw.trim().toLowerCase();
    for (final value in values) {
      if (value.wire == lower) return value;
    }
    return switch (lower) {
      'medical' || 'body' || 'illness' || '健康' || '医疗' || '身体' => health,
      'psychology' || 'therapy' || '心理' => mental,
      'sex' || 'sexual' || '性' || '性取向' => sexuality,
      'faith' || '宗教' => religion,
      'political' || '政治' => politics,
      'crime' || 'lawsuit' || '犯罪' || '诉讼' => legal,
      'money' || 'debt' || 'income' || '财务' || '金融' => finance,
      'child' || 'children' || '未成年' || '未成年人' => minor,
      _ => null,
    };
  }
}

/// 记忆条目的结构化扩展属性（`ai_memories.attrs` JSON，逐字段容错）。
@immutable
class AiMemoryAttrs {
  const AiMemoryAttrs({
    this.due,
    this.granularity,
    this.category,
    this.conflictMemoryId,
    this.proposedContent,
    this.proposedValidTo,
    this.proposedSensitive,
    this.proposedForget = false,
    this.patternStats,
    this.staleFlagged = false,
  });

  static const AiMemoryAttrs empty = AiMemoryAttrs();

  /// `followup` 的到期日期（`YYYY-MM-DD`）。
  final String? due;

  /// `validFrom` 的时间粒度：`day` / `month` / `year`。
  final String? granularity;

  /// 敏感分类名称（见 [AiMemorySensitiveCategory.wire]）。
  final String? category;

  /// 冲突待确认条目指向的已有记忆 id。
  final String? conflictMemoryId;

  /// 针对已有条目由 AI 提出的修改建议（pending 提议用）。
  final String? proposedContent;

  /// 针对已有条目由 AI 提出的结束日期建议。
  final String? proposedValidTo;

  /// 针对已有条目由 AI 提出的敏感标记建议（获批时同步写入目标）。
  final bool? proposedSensitive;

  /// 针对 `user_written` 条目由 AI 提出的忘掉提议。
  final bool proposedForget;

  /// 规律条目的统计摘要文本（如“18 篇中 12 篇”）。
  final String? patternStats;

  /// 过时检查标记。
  final bool staleFlagged;

  bool get isEmpty =>
      due == null &&
      granularity == null &&
      category == null &&
      conflictMemoryId == null &&
      proposedContent == null &&
      proposedValidTo == null &&
      proposedSensitive == null &&
      !proposedForget &&
      patternStats == null &&
      !staleFlagged;

  Map<String, Object?> toJson() => <String, Object?>{
    if (due != null) 'due': due,
    if (granularity != null) 'granularity': granularity,
    if (category != null) 'category': category,
    if (conflictMemoryId != null) 'conflictMemoryId': conflictMemoryId,
    if (proposedContent != null) 'proposedContent': proposedContent,
    if (proposedValidTo != null) 'proposedValidTo': proposedValidTo,
    if (proposedSensitive != null) 'proposedSensitive': proposedSensitive,
    if (proposedForget) 'proposedForget': true,
    if (patternStats != null) 'patternStats': patternStats,
    if (staleFlagged) 'staleFlagged': true,
  };

  static AiMemoryAttrs fromJson(Object? raw) {
    if (raw is! Map) return empty;
    String? str(String key) {
      final v = raw[key];
      if (v is! String) return null;
      final t = v.trim();
      return t.isEmpty ? null : t;
    }

    return AiMemoryAttrs(
      due: str('due'),
      granularity: str('granularity'),
      category: str('category'),
      conflictMemoryId: str('conflictMemoryId'),
      proposedContent: str('proposedContent'),
      proposedValidTo: str('proposedValidTo'),
      proposedSensitive: raw['proposedSensitive'] is bool
          ? raw['proposedSensitive'] as bool
          : null,
      proposedForget: raw['proposedForget'] == true,
      patternStats: str('patternStats'),
      staleFlagged: raw['staleFlagged'] == true,
    );
  }

  AiMemoryAttrs copyWith({
    Object? due = _unset,
    Object? granularity = _unset,
    Object? category = _unset,
    Object? conflictMemoryId = _unset,
    Object? proposedContent = _unset,
    Object? proposedValidTo = _unset,
    Object? proposedSensitive = _unset,
    bool? proposedForget,
    Object? patternStats = _unset,
    bool? staleFlagged,
  }) {
    return AiMemoryAttrs(
      due: identical(due, _unset) ? this.due : due as String?,
      granularity: identical(granularity, _unset)
          ? this.granularity
          : granularity as String?,
      category: identical(category, _unset)
          ? this.category
          : category as String?,
      conflictMemoryId: identical(conflictMemoryId, _unset)
          ? this.conflictMemoryId
          : conflictMemoryId as String?,
      proposedContent: identical(proposedContent, _unset)
          ? this.proposedContent
          : proposedContent as String?,
      proposedValidTo: identical(proposedValidTo, _unset)
          ? this.proposedValidTo
          : proposedValidTo as String?,
      proposedSensitive: identical(proposedSensitive, _unset)
          ? this.proposedSensitive
          : proposedSensitive as bool?,
      proposedForget: proposedForget ?? this.proposedForget,
      patternStats: identical(patternStats, _unset)
          ? this.patternStats
          : patternStats as String?,
      staleFlagged: staleFlagged ?? this.staleFlagged,
    );
  }
}

const Object _unset = Object();
