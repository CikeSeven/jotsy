import 'package:drift/drift.dart' show Value;

import '../../../database/app_database.dart';
import 'sync_canonical_support.dart';
import 'sync_model.dart';

/// AI 回顾 ↔ 规范记录（格式版本 8，规格 §2.2 的 `aiRecap` 行）。
///
/// - 只有一个 `main` 分面，仅涵盖 `ai_results` 表中 `kind = 'recap'` 的记录
///   （读后回应 `reply` 由 `aiReply` 实体独立同步，对话不参与同步）；
/// - 回顾生成后不可编辑，正常只做新增取并集与删除墓碑传播；
/// - `scope` / `meta` 取库中原文解析后的 JSON 对象，不经业务模型重编码以免
///   丢失未来版本的新增字段，解析不成的原文保留为字符串、写回时原样写回；
/// - 时间为 UTC 毫秒（库里的秒 × 1000），写回固定 `kind = 'recap'`、
///   `diaryId = null`。
///
/// 无副作用。

SyncRecord syncAiRecapRecord(SyncRawAiRecap row) =>
    SyncRecord(SyncKey(SyncEntity.aiRecap, row.resultId), <String, Object?>{
      SyncFacet.main: <String, Object?>{
        'periodStart': syncMillisOfSecondsOrNull(row.periodStart),
        'periodEnd': syncMillisOfSecondsOrNull(row.periodEnd),
        'scope': syncDecodeJsonObjectColumn(row.scope),
        'title': row.title,
        'content': row.content,
        'personaId': row.personaId,
        'meta': syncDecodeJsonObjectColumn(row.meta),
        'createdAt': syncMillisOfSeconds(row.createdAt),
      },
    });

class SyncAiRecapColumns {
  const SyncAiRecapColumns({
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

  factory SyncAiRecapColumns.fromRecord(SyncRecord record) {
    if (record.key.entity != SyncEntity.aiRecap) {
      throw ArgumentError.value(record.key, 'record', '不是 AI 回顾记录');
    }
    final resultId = record.key.id;
    if (resultId.isEmpty) {
      throw const FormatException('同步 AI 回顾的 id 为空');
    }
    final value = syncMapOf(record.facets[SyncFacet.main], SyncFacet.main);
    return SyncAiRecapColumns(
      resultId: resultId,
      periodStart: syncDateTimeOrNullOf(value['periodStart']),
      periodEnd: syncDateTimeOrNullOf(value['periodEnd']),
      scope: syncEncodeJsonObjectColumn(value['scope'], 'scope'),
      title: syncStringOf(value['title'], 'title'),
      content: syncStringOf(value['content'], 'content'),
      personaId: syncStringOrNullOf(value['personaId'], 'personaId'),
      meta: syncEncodeJsonObjectColumn(value['meta'], 'meta'),
      createdAt: syncDateTimeOf(value['createdAt']),
    );
  }

  final String resultId;
  final DateTime? periodStart;
  final DateTime? periodEnd;
  final String scope;
  final String title;
  final String content;
  final String? personaId;
  final String meta;
  final DateTime createdAt;

  AiResultsCompanion toCompanion() => AiResultsCompanion(
    resultId: Value<String>(resultId),
    kind: const Value<String>(AiResultKind.recap),
    diaryId: const Value<String?>(null),
    periodStart: Value<DateTime?>(periodStart),
    periodEnd: Value<DateTime?>(periodEnd),
    scope: Value<String>(scope),
    title: Value<String>(title),
    content: Value<String>(content),
    personaId: Value<String?>(personaId),
    meta: Value<String>(meta),
    createdAt: Value<DateTime>(createdAt),
  );
}
