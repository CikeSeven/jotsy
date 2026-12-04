import 'package:drift/drift.dart' show Value;

import '../../../database/app_database.dart';
import 'sync_canonical_diary.dart';
import 'sync_canonical_support.dart';
import 'sync_media_refs.dart';
import 'sync_model.dart';

/// 草稿箱 ↔ 规范记录（格式版本 9，规格 docs/lan_sync.md §2.2 的 `draft` 行）。
///
/// - 分面与 `diary` 同构：
///   - `content`（进哈希缓存）：表列 `title`、`contentText`、`payload`（解析后
///     的 JSON 对象，移除本机 `selectedTagIds`，除纯文字字段 `title` /
///     `contentText` 外做托管媒体路径归一；坏载荷保留原字符串）、`createdAt`；
///   - `stamp`（进哈希缓存）：`updatedAt`（合并取较大值，正文变化而时间恰相等
///     时 +1 秒以刷新按 `draftId + updatedAt` 缓存的字数）；
///   - `tags`（每次现算，不进缓存）：由 `payload.selectedTagIds` 经本机 `tags`
///     表换算的排序去重标签名列表——标签改名或被删时 `diary_drafts` 原始列
///     不变，必须现算才能感知变化。
/// - 反向：[SyncDraftColumns.fromRecord] 还原媒体路径与列值，写库时在事务里
///   按标签名换回本机 `tags.id` 并注入 `payload.selectedTagIds`。
///
/// 无副作用。

const String _kSelectedTagIdsKey = 'selectedTagIds';
const Set<String> _kPlainTextPayloadKeys = <String>{'title', 'contentText'};

/// 由草稿行算出除 `tags` 以外的分面（哈希缓存按行指纹缓存的就是这一部分）。
Map<String, Object?> syncDraftRowFacets(SyncRawDiaryDraft row) {
  final decoded = syncDecodeJsonObjectColumn(row.payload);
  final Object? payloadValue;
  if (decoded is Map<String, Object?>) {
    payloadValue = <String, Object?>{
      for (final entry in decoded.entries)
        if (entry.key != _kSelectedTagIdsKey)
          entry.key: _kPlainTextPayloadKeys.contains(entry.key)
              ? entry.value
              : syncNormalizeMediaRefs(entry.value),
    };
  } else {
    payloadValue = decoded;
  }
  return <String, Object?>{
    SyncFacet.content: <String, Object?>{
      'title': row.title,
      'contentText': row.contentText,
      'payload': payloadValue,
      'createdAt': syncMillisOfSeconds(row.createdAt),
    },
    SyncFacet.stamp: <String, Object?>{
      'updatedAt': syncMillisOfSeconds(row.updatedAt),
    },
  };
}

/// 由草稿载荷的 `selectedTagIds` 与本机标签表算出 `tags` 分面（查不到的已删
/// 标签忽略，按列长截断、去重、UTF-16 排序）。
Map<String, Object?> syncDraftTagsFacet(
  String rawPayload,
  Map<int, SyncRawTag> tagsById,
) {
  final decoded = syncDecodeJsonObjectColumn(rawPayload);
  if (decoded is! Map<String, Object?>) {
    return syncDiaryTagsFacet(const <String>[]);
  }
  final rawTagIds = decoded[_kSelectedTagIdsKey];
  if (rawTagIds is! List) {
    return syncDiaryTagsFacet(const <String>[]);
  }
  final names = <String>[];
  for (final item in rawTagIds) {
    if (item is! num) continue;
    final tag = tagsById[item.toInt()];
    if (tag != null) names.add(tag.name);
  }
  return syncDiaryTagsFacet(names);
}

SyncRecord syncDraftRecord(SyncRawDiaryDraft row, Iterable<String> tagNames) =>
    SyncRecord(SyncKey(SyncEntity.draft, row.draftId), <String, Object?>{
      ...syncDraftRowFacets(row),
      SyncFacet.tags: syncDiaryTagsFacet(tagNames),
    });

/// 规范记录写回本机草稿表的列值。标签按名称给出，换算本机 id 并注入
/// `payload.selectedTagIds` 由写入层在事务里完成。
class SyncDraftColumns {
  const SyncDraftColumns({
    required this.draftId,
    required this.title,
    required this.contentText,
    required this.payloadObject,
    required this.rawPayload,
    required this.createdAt,
    required this.updatedAt,
    required this.tagNames,
  });

  /// 由完整的草稿规范记录还原；缺分面或字段类型不对时抛 [FormatException]。
  factory SyncDraftColumns.fromRecord(
    SyncRecord record, {
    required String dataRoot,
  }) {
    if (record.key.entity != SyncEntity.draft) {
      throw ArgumentError.value(record.key, 'record', '不是草稿记录');
    }
    final draftId = record.key.id;
    if (draftId.isEmpty) {
      throw const FormatException('同步草稿的 id 为空');
    }
    final facets = record.facets;
    final content = syncMapOf(facets[SyncFacet.content], SyncFacet.content);
    final stamp = syncMapOf(facets[SyncFacet.stamp], SyncFacet.stamp);
    final tags = syncMapOf(facets[SyncFacet.tags], SyncFacet.tags);

    final rawPayloadValue = content['payload'];
    Map<String, Object?>? payloadObject;
    String? rawPayload;
    if (rawPayloadValue is Map) {
      final map = rawPayloadValue.cast<String, Object?>();
      payloadObject = <String, Object?>{
        for (final entry in map.entries)
          if (entry.key != _kSelectedTagIdsKey)
            entry.key: _kPlainTextPayloadKeys.contains(entry.key)
                ? entry.value
                : syncRebindMediaRefs(entry.value, dataRoot),
      };
    } else if (rawPayloadValue is String) {
      rawPayload = rawPayloadValue;
    } else {
      throw FormatException('同步记录字段 payload 不是对象或字符串', rawPayloadValue);
    }

    final names = tags['names'];
    if (names is! List) throw const FormatException('tags.names 不是列表');

    return SyncDraftColumns(
      draftId: draftId,
      title: syncStringOf(content['title'], 'title'),
      contentText: syncStringOf(content['contentText'], 'contentText'),
      payloadObject: payloadObject,
      rawPayload: rawPayload,
      createdAt: syncDateTimeOf(content['createdAt']),
      updatedAt: syncDateTimeOf(stamp['updatedAt']),
      tagNames: payloadObject == null
          ? const <String>[]
          : <String>[
              for (final name in names)
                syncTruncate(
                  syncStringOf(name, 'tags'),
                  SyncColumnLimits.tagName,
                ),
            ],
    );
  }

  final String draftId;
  final String title;
  final String contentText;

  /// 解析并还原媒体路径后的载荷对象（不含 `selectedTagIds`）；坏载荷时为 null。
  final Map<String, Object?>? payloadObject;

  /// 载荷原文字符串（只在 [payloadObject] 为 null 时有值）。
  final String? rawPayload;
  final DateTime createdAt;
  final DateTime updatedAt;
  final List<String> tagNames;

  /// 注入本机排序后的标签 id，产出写库用的伴随对象。
  DiaryDraftsCompanion toCompanion(List<int> selectedTagIds) {
    final encodedPayload = payloadObject == null
        ? rawPayload!
        : syncCanonicalJson(<String, Object?>{
            ...payloadObject!,
            _kSelectedTagIdsKey: selectedTagIds,
          });
    return DiaryDraftsCompanion(
      draftId: Value<String>(draftId),
      title: Value<String>(title),
      contentText: Value<String>(contentText),
      payload: Value<String>(encodedPayload),
      createdAt: Value<DateTime>(createdAt),
      updatedAt: Value<DateTime>(updatedAt),
    );
  }
}
