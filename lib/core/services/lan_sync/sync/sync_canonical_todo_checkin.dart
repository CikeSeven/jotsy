import 'package:drift/drift.dart' show Value;

import '../../../database/app_database.dart';
import 'sync_canonical_support.dart';
import 'sync_model.dart';

/// 打卡记录 ↔ 规范记录（规格 §2.2 的 todoCheckin 行）。
///
/// - 只有一个 `main` 分面。记录写完不改（记错了删掉重记），两侧的同一条
///   永远相同，实际只会“一侧有、一侧没有”：新增取并集，删除经墓碑传播；
/// - `todoId` 指向打卡待办；最终不存在时规划器丢掉这条（与留言同理），给已被
///   对方删掉的打卡记了新的一条则复活那个打卡；
/// - `day` 为 `YYYY-MM-DD` 原文；`value` 为浮点数（[syncRealOf]）；时间为 UTC
///   毫秒；`metadata` 取库中原文解析后的对象。
///
/// 无副作用。

SyncRecord syncTodoCheckinRecord(SyncRawTodoCheckin row) => SyncRecord(
  SyncKey(SyncEntity.todoCheckin, row.checkinId),
  <String, Object?>{
    SyncFacet.main: <String, Object?>{
      'todoId': row.todoId,
      'day': row.day,
      'value': syncRealOf(row.value),
      'kind': row.kind,
      'metadata': syncDecodeJsonObjectColumn(row.metadata),
      'createdAt': syncMillisOfSeconds(row.createdAt),
    },
  },
);

class SyncTodoCheckinColumns {
  const SyncTodoCheckinColumns({
    required this.checkinId,
    required this.todoId,
    required this.day,
    required this.value,
    required this.kind,
    required this.metadata,
    required this.createdAt,
  });

  factory SyncTodoCheckinColumns.fromRecord(SyncRecord record) {
    if (record.key.entity != SyncEntity.todoCheckin) {
      throw ArgumentError.value(record.key, 'record', '不是打卡记录');
    }
    final value = syncMapOf(record.facets[SyncFacet.main], SyncFacet.main);
    final day = syncStringOf(value['day'], 'day');
    if (parseAnniversaryDate(day) == null) {
      throw FormatException('同步记录的打卡日期无效', day);
    }
    final amount = syncDoubleOf(value['value'], 'value');
    if (amount < 0) throw const FormatException('同步记录的打卡数值为负');
    return SyncTodoCheckinColumns(
      checkinId: record.key.id,
      todoId: syncStringOf(value['todoId'], 'todoId'),
      day: day,
      value: amount,
      kind: syncStringOf(value['kind'], 'kind'),
      metadata: syncEncodeJsonObjectColumn(value['metadata'], 'metadata'),
      createdAt: syncDateTimeOf(value['createdAt']),
    );
  }

  final String checkinId;
  final String todoId;
  final String day;
  final double value;
  final String kind;
  final String metadata;
  final DateTime createdAt;

  TodoCheckinsCompanion toCompanion() => TodoCheckinsCompanion(
    checkinId: Value<String>(checkinId),
    todoId: Value<String>(todoId),
    day: Value<String>(day),
    value: Value<double>(value),
    kind: Value<String>(kind),
    metadata: Value<String>(metadata),
    createdAt: Value<DateTime>(createdAt),
  );
}
