import 'package:drift/drift.dart' show Value;

import '../../ai/memory/ai_memory_types.dart';
import '../../../database/app_database.dart';
import 'sync_canonical_support.dart';
import 'sync_model.dart';

/// AI 记忆实体与记忆条目 ↔ 规范记录（格式版本 7，D5）。
///
/// 设计要点：
/// - 只有 `main` 一个分面，冲突走最后修改时间（`updatedAt`）优先；
/// - `ai_memory_sources` 排序后嵌入所属实体/记忆的 `main` 分面，不另设独立
///   同步实体，避免跨设备残留孤立来源行；
/// - 纯本地派生列（`useCount`、`lastUsedAt`、`version`、`mentionCount`、
///   `firstSeenAt`、`lastSeenAt`）不进规范值；本地临时状态 `suspended` 在规范值
///   里归一为 `active`（写回后由本机按自己的隐私设置重算），确保两台设备哈希
///   完全收敛、不会来回同步乒乓。
///
/// 无副作用。

List<Map<String, Object?>> _encodeSources(List<SyncRawAiMemorySource> sources) {
  final sorted = sources.toList()
    ..sort((a, b) {
      final k = a.sourceKind.compareTo(b.sourceKind);
      if (k != 0) return k;
      final id = a.sourceId.compareTo(b.sourceId);
      if (id != 0) return id;
      final q = (a.quote ?? '').compareTo(b.quote ?? '');
      if (q != 0) return q;
      return a.createdAt.compareTo(b.createdAt);
    });
  return <Map<String, Object?>>[
    for (final s in sorted)
      <String, Object?>{
        'sourceKind': s.sourceKind,
        'sourceId': s.sourceId,
        'quote': s.quote,
        'createdAt': syncMillisOfSeconds(s.createdAt),
      },
  ];
}

List<AiMemorySourcesCompanion> _decodeSources(
  String targetId,
  Object? rawSources,
) {
  if (rawSources == null) return const <AiMemorySourcesCompanion>[];
  if (rawSources is! List) {
    throw const FormatException('同步记忆的 sources 不是数组');
  }
  final result = <AiMemorySourcesCompanion>[];
  for (final item in rawSources) {
    final map = syncMapOf(item, 'sources[]');
    result.add(
      AiMemorySourcesCompanion.insert(
        memoryId: targetId,
        sourceKind: syncStringOf(map['sourceKind'], 'sourceKind'),
        sourceId: syncStringOf(map['sourceId'], 'sourceId'),
        quote: Value<String?>(syncStringOrNullOf(map['quote'], 'quote')),
        createdAt: syncDateTimeOf(map['createdAt']),
      ),
    );
  }
  return result;
}

String _canonicalStatus(String status) =>
    status == 'suspended' ? 'active' : status;

SyncRecord syncAiMemoryEntityRecord(
  SyncRawAiMemoryEntity row,
  List<SyncRawAiMemorySource> sources,
) => SyncRecord(
  SyncKey(SyncEntity.aiMemoryEntity, row.entityId),
  <String, Object?>{
    SyncFacet.main: <String, Object?>{
      'kind': row.kind,
      'name': row.name,
      'aliases': syncDecodeJsonArrayColumn(row.aliases),
      'relation': row.relation,
      'summary': row.summary,
      'status': _canonicalStatus(row.status),
      'origin': row.origin,
      'pinned': row.pinned,
      'createdAt': syncMillisOfSeconds(row.createdAt),
      'updatedAt': syncMillisOfSeconds(row.updatedAt),
      'deletedAt': syncMillisOfSecondsOrNull(row.deletedAt),
      'sources': _encodeSources(sources),
    },
  },
);

class SyncAiMemoryEntityColumns {
  const SyncAiMemoryEntityColumns({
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
    required this.sources,
  });

  factory SyncAiMemoryEntityColumns.fromRecord(SyncRecord record) {
    if (record.key.entity != SyncEntity.aiMemoryEntity) {
      throw ArgumentError.value(record.key, 'record', '不是 AI 记忆实体记录');
    }
    final v = syncMapOf(record.facets[SyncFacet.main], SyncFacet.main);
    final entityId = record.key.id;
    return SyncAiMemoryEntityColumns(
      entityId: entityId,
      kind: syncStringOf(v['kind'], 'kind'),
      name: syncStringOf(v['name'], 'name'),
      aliases: syncEncodeJsonArrayColumn(v['aliases'], 'aliases'),
      relation: syncStringOrNullOf(v['relation'], 'relation'),
      summary: syncStringOf(v['summary'], 'summary'),
      status: syncStringOf(v['status'], 'status'),
      origin: syncStringOf(v['origin'], 'origin'),
      pinned: syncBoolOf(v['pinned'], 'pinned'),
      createdAt: syncDateTimeOf(v['createdAt']),
      updatedAt: syncDateTimeOf(v['updatedAt']),
      deletedAt: syncDateTimeOrNullOf(v['deletedAt']),
      sources: _decodeSources(entityId, v['sources']),
    );
  }

  final String entityId;
  final String kind;
  final String name;
  final String aliases;
  final String? relation;
  final String summary;
  final String status;
  final String origin;
  final bool pinned;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? deletedAt;
  final List<AiMemorySourcesCompanion> sources;

  AiMemoryEntitiesCompanion toCompanion() => AiMemoryEntitiesCompanion(
    entityId: Value<String>(entityId),
    kind: Value<String>(kind),
    name: Value<String>(name),
    aliases: Value<String>(aliases),
    relation: Value<String?>(relation),
    summary: Value<String>(summary),
    status: Value<String>(status),
    origin: Value<String>(origin),
    authority: Value<int>(AiMemoryOrigin.fromWire(origin)?.authority ?? 2),
    pinned: Value<bool>(pinned),
    createdAt: Value<DateTime>(createdAt),
    updatedAt: Value<DateTime>(updatedAt),
    deletedAt: Value<DateTime?>(deletedAt),
  );
}

SyncRecord syncAiMemoryRecord(
  SyncRawAiMemory row,
  List<SyncRawAiMemorySource> sources,
) => SyncRecord(SyncKey(SyncEntity.aiMemory, row.memoryId), <String, Object?>{
  SyncFacet.main: <String, Object?>{
    'kind': row.kind,
    'entityId': row.entityId,
    'content': row.content,
    'attrs': syncDecodeJsonObjectColumn(row.attrs),
    'origin': row.origin,
    'authority': row.authority,
    'confidence': row.confidence == null ? null : syncRealOf(row.confidence!),
    'importance': row.importance,
    'status': _canonicalStatus(row.status),
    'pinned': row.pinned,
    'sensitive': row.sensitive,
    'validFrom': syncMillisOfSecondsOrNull(row.validFrom),
    'validTo': syncMillisOfSecondsOrNull(row.validTo),
    'observedAt': syncMillisOfSeconds(row.observedAt),
    'supersededBy': row.supersededBy,
    'createdAt': syncMillisOfSeconds(row.createdAt),
    'updatedAt': syncMillisOfSeconds(row.updatedAt),
    'deletedAt': syncMillisOfSecondsOrNull(row.deletedAt),
    'sources': _encodeSources(sources),
  },
});

class SyncAiMemoryColumns {
  const SyncAiMemoryColumns({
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
    required this.sources,
  });

  factory SyncAiMemoryColumns.fromRecord(SyncRecord record) {
    if (record.key.entity != SyncEntity.aiMemory) {
      throw ArgumentError.value(record.key, 'record', '不是 AI 记忆记录');
    }
    final v = syncMapOf(record.facets[SyncFacet.main], SyncFacet.main);
    final memoryId = record.key.id;
    final rawConf = v['confidence'];
    return SyncAiMemoryColumns(
      memoryId: memoryId,
      kind: syncStringOf(v['kind'], 'kind'),
      entityId: syncStringOrNullOf(v['entityId'], 'entityId'),
      content: syncStringOf(v['content'], 'content'),
      attrs: syncEncodeJsonObjectColumn(v['attrs'], 'attrs'),
      origin: syncStringOf(v['origin'], 'origin'),
      authority: syncIntOf(v['authority'], 'authority'),
      confidence: rawConf == null ? null : syncDoubleOf(rawConf, 'confidence'),
      importance: syncIntOf(v['importance'], 'importance'),
      status: syncStringOf(v['status'], 'status'),
      pinned: syncBoolOf(v['pinned'], 'pinned'),
      sensitive: syncBoolOf(v['sensitive'], 'sensitive'),
      validFrom: syncDateTimeOrNullOf(v['validFrom']),
      validTo: syncDateTimeOrNullOf(v['validTo']),
      observedAt: syncDateTimeOf(v['observedAt']),
      supersededBy: syncStringOrNullOf(v['supersededBy'], 'supersededBy'),
      createdAt: syncDateTimeOf(v['createdAt']),
      updatedAt: syncDateTimeOf(v['updatedAt']),
      deletedAt: syncDateTimeOrNullOf(v['deletedAt']),
      sources: _decodeSources(memoryId, v['sources']),
    );
  }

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
  final DateTime? validFrom;
  final DateTime? validTo;
  final DateTime observedAt;
  final String? supersededBy;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? deletedAt;
  final List<AiMemorySourcesCompanion> sources;

  AiMemoriesCompanion toCompanion() => AiMemoriesCompanion(
    memoryId: Value<String>(memoryId),
    kind: Value<String>(kind),
    entityId: Value<String?>(entityId),
    content: Value<String>(content),
    attrs: Value<String>(attrs),
    origin: Value<String>(origin),
    authority: Value<int>(authority),
    confidence: Value<double?>(confidence),
    importance: Value<int>(importance),
    status: Value<String>(status),
    pinned: Value<bool>(pinned),
    sensitive: Value<bool>(sensitive),
    validFrom: Value<DateTime?>(validFrom),
    validTo: Value<DateTime?>(validTo),
    observedAt: Value<DateTime>(observedAt),
    supersededBy: Value<String?>(supersededBy),
    createdAt: Value<DateTime>(createdAt),
    updatedAt: Value<DateTime>(updatedAt),
    deletedAt: Value<DateTime?>(deletedAt),
  );
}
