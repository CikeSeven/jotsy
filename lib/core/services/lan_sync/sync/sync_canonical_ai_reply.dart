import 'package:drift/drift.dart' show Value;

import '../../../database/app_database.dart';
import 'sync_canonical_support.dart';
import 'sync_model.dart';

/// AI 读后回应 ↔ 规范记录（格式版本 12，规格 §2.2 的 `aiReply` 行）。
///
/// - 只有一个 `main` 分面，仅涵盖 `ai_results` 表中 `kind = 'reply'` 且有
///   `diaryId` 的记录（与同表 `kind = 'recap'` 的回顾互相隔离）；
/// - 读后回应生成后不可编辑，正常只做新增取并集与删除墓碑传播；
/// - `meta` 取库中原文解析后的 JSON 对象，不经业务模型重编码以免丢失未来
///   版本的新增字段，解析不成的原文保留为字符串、写回时原样写回；
/// - 时间为 UTC 毫秒（库里的秒 × 1000），写回固定 `kind = 'reply'`、
///   `periodStart = null`、`periodEnd = null`、`scope = '{}'`、`title = ''`。
///
/// 无副作用。

SyncRecord syncAiReplyRecord(SyncRawAiReply row) =>
    SyncRecord(SyncKey(SyncEntity.aiReply, row.resultId), <String, Object?>{
      SyncFacet.main: <String, Object?>{
        'diaryId': row.diaryId,
        'content': row.content,
        'personaId': row.personaId,
        'meta': syncDecodeJsonObjectColumn(row.meta),
        'createdAt': syncMillisOfSeconds(row.createdAt),
      },
    });

class SyncAiReplyColumns {
  const SyncAiReplyColumns({
    required this.resultId,
    required this.diaryId,
    required this.content,
    required this.personaId,
    required this.meta,
    required this.createdAt,
  });

  factory SyncAiReplyColumns.fromRecord(SyncRecord record) {
    if (record.key.entity != SyncEntity.aiReply) {
      throw ArgumentError.value(record.key, 'record', '不是 AI 读后回应记录');
    }
    final resultId = record.key.id;
    if (resultId.isEmpty) {
      throw const FormatException('同步 AI 读后回应的 id 为空');
    }
    final value = syncMapOf(record.facets[SyncFacet.main], SyncFacet.main);
    final diaryId = syncStringOf(value['diaryId'], 'diaryId');
    if (diaryId.isEmpty) {
      throw const FormatException('同步 AI 读后回应的 diaryId 为空');
    }
    return SyncAiReplyColumns(
      resultId: resultId,
      diaryId: diaryId,
      content: syncStringOf(value['content'], 'content'),
      personaId: syncStringOrNullOf(value['personaId'], 'personaId'),
      meta: syncEncodeJsonObjectColumn(value['meta'], 'meta'),
      createdAt: syncDateTimeOf(value['createdAt']),
    );
  }

  final String resultId;
  final String diaryId;
  final String content;
  final String? personaId;
  final String meta;
  final DateTime createdAt;

  AiResultsCompanion toCompanion() => AiResultsCompanion(
    resultId: Value<String>(resultId),
    kind: const Value<String>(AiResultKind.reply),
    diaryId: Value<String?>(diaryId),
    periodStart: const Value<DateTime?>(null),
    periodEnd: const Value<DateTime?>(null),
    scope: const Value<String>('{}'),
    title: const Value<String>(''),
    content: Value<String>(content),
    personaId: Value<String?>(personaId),
    meta: Value<String>(meta),
    createdAt: Value<DateTime>(createdAt),
  );
}
