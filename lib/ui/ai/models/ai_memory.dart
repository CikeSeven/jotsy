// AI 记忆的界面/传输模型：引用快照 [AiMemoryRef]、整理运行报告
// [AiMemoryRunStats]、JSON/Markdown 导出纯函数。

import 'dart:convert';

import 'package:meta/meta.dart';

import '../../../core/database/app_database.dart';
import '../../../core/services/ai/memory/ai_memory_types.dart';

/// 回答中引用的单条记忆（`[Mn]`），存在 `ai_messages.meta.memoryRefs`。
@immutable
class AiMemoryRef {
  const AiMemoryRef({
    required this.ref,
    required this.memoryId,
    required this.kind,
    required this.content,
    required this.origin,
    this.entityId,
  });

  /// 如 `M1`、`M2`。
  final String ref;
  final String memoryId;
  final String kind;
  final String content;
  final String origin;
  final String? entityId;

  Map<String, Object?> toJson() => <String, Object?>{
    'ref': ref,
    'memoryId': memoryId,
    'kind': kind,
    'content': content,
    'origin': origin,
    if (entityId != null) 'entityId': entityId,
  };

  static AiMemoryRef? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final ref = raw['ref'];
    final memoryId = raw['memoryId'];
    final kind = raw['kind'];
    final content = raw['content'];
    final origin = raw['origin'];
    if (ref is! String || ref.isEmpty) return null;
    if (memoryId is! String || memoryId.isEmpty) return null;
    return AiMemoryRef(
      ref: ref,
      memoryId: memoryId,
      kind: kind is String ? kind : AiMemoryKind.note.wire,
      content: content is String ? content : '',
      origin: origin is String ? origin : AiMemoryOrigin.diaryInferred.wire,
      entityId: raw['entityId'] is String ? raw['entityId'] as String : null,
    );
  }

  static List<AiMemoryRef> decodeList(Object? raw) {
    if (raw is! List) return const <AiMemoryRef>[];
    return <AiMemoryRef>[
      for (final item in raw)
        if (fromJson(item) case final ref?) ref,
    ];
  }
}

/// 整理报告中的单条变更项（供报告页逐条查看与单条撤销）。
@immutable
class AiMemoryRunReportItem {
  const AiMemoryRunReportItem({
    required this.bucket,
    required this.memoryId,
    required this.content,
    required this.kind,
    this.replacedContent,
    this.reason,
  });

  /// `added` / `updated` / `superseded` / `pending` / `skipped` / `entity`
  final String bucket;
  final String memoryId;
  final String content;
  final String kind;
  final String? replacedContent;
  final String? reason;

  Map<String, Object?> toJson() => <String, Object?>{
    'bucket': bucket,
    'memoryId': memoryId,
    'content': content,
    'kind': kind,
    if (replacedContent != null) 'replacedContent': replacedContent,
    if (reason != null) 'reason': reason,
  };

  static AiMemoryRunReportItem? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final bucket = raw['bucket'];
    final content = raw['content'];
    if (bucket is! String || content is! String) return null;
    return AiMemoryRunReportItem(
      bucket: bucket,
      memoryId: raw['memoryId'] is String ? raw['memoryId'] as String : '',
      content: content,
      kind: raw['kind'] is String ? raw['kind'] as String : 'note',
      replacedContent: raw['replacedContent'] is String
          ? raw['replacedContent'] as String
          : null,
      reason: raw['reason'] is String ? raw['reason'] as String : null,
    );
  }
}

/// 一次“整理记忆”运行的统计与报告载荷（存在 `ai_memory_runs.stats`）。
@immutable
class AiMemoryRunStats {
  const AiMemoryRunStats({
    this.diariesScanned = 0,
    this.messagesScanned = 0,
    this.added = 0,
    this.updated = 0,
    this.superseded = 0,
    this.pending = 0,
    this.skipped = 0,
    this.entitiesUpdated = 0,
    this.remainingDiaries = 0,
    this.inputTokens = 0,
    this.outputTokens = 0,
    this.cachedTokens = 0,
    this.staleMemoryIds = const <String>[],
    this.items = const <AiMemoryRunReportItem>[],
    this.archiveSuggested = false,
    this.diaryCursorId,
    this.messageCursorId,
  });

  final int diariesScanned;
  final int messagesScanned;
  final int added;
  final int updated;
  final int superseded;
  final int pending;
  final int skipped;
  final int entitiesUpdated;
  final int remainingDiaries;
  final int inputTokens;
  final int outputTokens;
  final int cachedTokens;

  /// 本次检查出的“可能过时”的进行中时期 / 状态画像 id。
  final List<String> staleMemoryIds;

  /// 报告明细项。
  final List<AiMemoryRunReportItem> items;

  /// 活跃条数接近上限时建议归档。
  final bool archiveSuggested;

  /// 本次推进日记水位时最后处理的 `diaryId`（同秒复合游标用，仅本机有效）。
  final String? diaryCursorId;

  /// 本次推进对话消息水位时最后处理的 `ai_messages.id`（同秒复合游标用，仅本机有效）。
  final int? messageCursorId;

  int get totalChanged => added + updated + superseded + pending;

  Map<String, Object?> toJson() => <String, Object?>{
    'diariesScanned': diariesScanned,
    'messagesScanned': messagesScanned,
    'added': added,
    'updated': updated,
    'superseded': superseded,
    'pending': pending,
    'skipped': skipped,
    'entitiesUpdated': entitiesUpdated,
    'remainingDiaries': remainingDiaries,
    'inputTokens': inputTokens,
    'outputTokens': outputTokens,
    'cachedTokens': cachedTokens,
    if (staleMemoryIds.isNotEmpty) 'staleMemoryIds': staleMemoryIds,
    if (items.isNotEmpty) 'items': [for (final i in items) i.toJson()],
    if (archiveSuggested) 'archiveSuggested': true,
    if (diaryCursorId != null) 'diaryCursorId': diaryCursorId,
    if (messageCursorId != null) 'messageCursorId': messageCursorId,
  };

  String encode() => jsonEncode(toJson());

  static AiMemoryRunStats decode(String? raw) {
    if (raw == null || raw.trim().isEmpty || raw == '{}') {
      return const AiMemoryRunStats();
    }
    try {
      final map = jsonDecode(raw);
      if (map is! Map) return const AiMemoryRunStats();
      int readInt(String k) => map[k] is int ? map[k] as int : 0;
      return AiMemoryRunStats(
        diariesScanned: readInt('diariesScanned'),
        messagesScanned: readInt('messagesScanned'),
        added: readInt('added'),
        updated: readInt('updated'),
        superseded: readInt('superseded'),
        pending: readInt('pending'),
        skipped: readInt('skipped'),
        entitiesUpdated: readInt('entitiesUpdated'),
        remainingDiaries: readInt('remainingDiaries'),
        inputTokens: readInt('inputTokens'),
        outputTokens: readInt('outputTokens'),
        cachedTokens: readInt('cachedTokens'),
        staleMemoryIds: <String>[
          if (map['staleMemoryIds'] is List)
            for (final id in map['staleMemoryIds'] as List)
              if (id is String && id.isNotEmpty) id,
        ],
        items: <AiMemoryRunReportItem>[
          if (map['items'] is List)
            for (final rawItem in map['items'] as List)
              if (AiMemoryRunReportItem.fromJson(rawItem) case final item?)
                item,
        ],
        archiveSuggested: map['archiveSuggested'] == true,
        diaryCursorId:
            map['diaryCursorId'] is String &&
                (map['diaryCursorId'] as String).trim().isNotEmpty
            ? (map['diaryCursorId'] as String).trim()
            : null,
        messageCursorId: map['messageCursorId'] is int
            ? map['messageCursorId'] as int
            : null,
      );
    } on FormatException {
      return const AiMemoryRunStats();
    }
  }
}

/// 导出单篇来源日记的轻量元数据（不含日记正文与本机路径）。
@immutable
class AiMemoryExportDiaryMeta {
  const AiMemoryExportDiaryMeta({
    required this.diaryId,
    required this.title,
    required this.createdAt,
  });

  final String diaryId;
  final String title;
  final DateTime createdAt;
}

/// 构造 `format: jotsy-ai-memory`（v1）JSON 导出内容（§11.5）。
String buildAiMemoryExportJson({
  required List<AiMemoryRow> memories,
  required List<AiMemoryEntityRow> entities,
  required Map<String, List<AiMemorySourceRow>> sourcesByTarget,
  required Map<String, AiMemoryExportDiaryMeta> diaryMeta,
  DateTime? exportedAt,
}) {
  List<Map<String, Object?>> serializeSources(String targetId) {
    final list = sourcesByTarget[targetId] ?? const <AiMemorySourceRow>[];
    return <Map<String, Object?>>[
      for (final s in list)
        <String, Object?>{
          'kind': s.sourceKind,
          if (s.sourceId.isNotEmpty) 'id': s.sourceId,
          if (s.sourceKind == AiMemorySourceKind.diary.wire &&
              diaryMeta[s.sourceId] != null) ...<String, Object?>{
            'diaryTitle': diaryMeta[s.sourceId]!.title,
            'diaryDate': diaryMeta[s.sourceId]!.createdAt.toIso8601String(),
          },
          if (s.quote != null && s.quote!.isNotEmpty) 'quote': s.quote,
          'createdAt': s.createdAt.toIso8601String(),
        },
    ];
  }

  final payload = <String, Object?>{
    'format': 'jotsy-ai-memory',
    'version': 1,
    'exportedAt': (exportedAt ?? DateTime.now()).toIso8601String(),
    'entities': <Map<String, Object?>>[
      for (final e in entities)
        <String, Object?>{
          'entityId': e.entityId,
          'kind': e.kind,
          'name': e.name,
          'aliases': decodeAiMemoryAliases(e.aliases),
          if (e.relation != null) 'relation': e.relation,
          if (e.summary.isNotEmpty) 'summary': e.summary,
          'status': e.status,
          'origin': e.origin,
          'pinned': e.pinned,
          if (e.firstSeenAt != null)
            'firstSeenAt': e.firstSeenAt!.toIso8601String(),
          if (e.lastSeenAt != null)
            'lastSeenAt': e.lastSeenAt!.toIso8601String(),
          'mentionCount': e.mentionCount,
          'sources': serializeSources(e.entityId),
          'createdAt': e.createdAt.toIso8601String(),
          'updatedAt': e.updatedAt.toIso8601String(),
        },
    ],
    'memories': <Map<String, Object?>>[
      for (final m in memories)
        <String, Object?>{
          'memoryId': m.memoryId,
          'kind': m.kind,
          if (m.entityId != null) 'entityId': m.entityId,
          'content': m.content,
          'origin': m.origin,
          'authority': m.authority,
          if (m.confidence != null) 'confidence': m.confidence,
          'importance': m.importance,
          'status': m.status,
          'pinned': m.pinned,
          'sensitive': m.sensitive,
          if (m.validFrom != null) 'validFrom': m.validFrom!.toIso8601String(),
          if (m.validTo != null) 'validTo': m.validTo!.toIso8601String(),
          'observedAt': m.observedAt.toIso8601String(),
          if (m.supersededBy != null) 'supersededBy': m.supersededBy,
          'sources': serializeSources(m.memoryId),
          'createdAt': m.createdAt.toIso8601String(),
          'updatedAt': m.updatedAt.toIso8601String(),
        },
    ],
  };
  return const JsonEncoder.withIndent('  ').convert(payload);
}

/// 构造人读版 Markdown 导出内容（§11.5 / P4）。
String buildAiMemoryExportMarkdown({
  required List<AiMemoryRow> memories,
  required List<AiMemoryEntityRow> entities,
  required String title,
  required String entitiesHeading,
  required String Function(String kind) kindLabel,
  required String Function(String origin) originLabel,
}) {
  final buf = StringBuffer()
    ..writeln('# $title')
    ..writeln();

  final activeEntities = entities
      .where((e) => e.status != AiMemoryStatus.deleted.wire)
      .toList(growable: false);
  if (activeEntities.isNotEmpty) {
    buf.writeln('## $entitiesHeading');
    buf.writeln();
    for (final e in activeEntities) {
      final aliases = decodeAiMemoryAliases(e.aliases);
      final aliasPart = aliases.isEmpty ? '' : ' (${aliases.join(' / ')})';
      final relPart = (e.relation?.isNotEmpty ?? false)
          ? ' · ${e.relation}'
          : '';
      final sumPart = e.summary.isNotEmpty ? '：${e.summary}' : '';
      buf.writeln('- **${e.name}**$aliasPart$relPart$sumPart');
    }
    buf.writeln();
  }

  final grouped = <String, List<AiMemoryRow>>{};
  for (final m in memories) {
    if (m.status == AiMemoryStatus.deleted.wire) continue;
    grouped.putIfAbsent(m.kind, () => <AiMemoryRow>[]).add(m);
  }
  const order = <String>[
    'preference',
    'profile',
    'period',
    'event',
    'followup',
    'pattern',
    'note',
    'person',
    'place',
    'pet',
    'org',
  ];
  for (final k in order) {
    final list = grouped[k];
    if (list == null || list.isEmpty) continue;
    buf.writeln('## ${kindLabel(k)}');
    buf.writeln();
    for (final m in list) {
      final range = _formatDateRange(m.validFrom, m.validTo);
      final meta = <String>[
        originLabel(m.origin),
        if (range != null) range,
        if (m.status != AiMemoryStatus.active.wire) m.status,
      ].join(' · ');
      buf.writeln('- ${m.content}  _($meta)_');
    }
    buf.writeln();
  }
  return buf.toString().trimRight();
}

String? _formatDateRange(DateTime? from, DateTime? to) {
  String fmt(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  if (from == null && to == null) return null;
  if (from != null && to != null) return '${fmt(from)} ~ ${fmt(to)}';
  if (from != null) return '${fmt(from)} ~';
  return '~ ${fmt(to!)}';
}
