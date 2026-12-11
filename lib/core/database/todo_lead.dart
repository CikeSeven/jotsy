/// 待办的“显示时机”：一条有截止日的待办从哪天起出现在“接下来”视图里
/// （纯函数，无 IO）。
///
/// 存在待办自己的 `metadata.lead`：`"now"` 为立即显示，整数 N 为截止前 N 天
/// （0 即截止当天）起显示。不另设列、不升 schema，随行原样同步与备份。
/// 没写这个键时按默认：一次性待办立即显示，重复待办取设置里的
/// “重复待办什么时候出现”（默认截止当天），例行事项不会天天堆在列表里。
///
/// 存“截止前几天”而不是具体日期：重复待办完成后原行推到下一次，显示日随
/// 截止日一起顺延，不用改写这个键。
library;

import 'package:meta/meta.dart';

import 'todo_rules.dart';

@immutable
class TodoLead {
  const TodoLead._(this.daysBefore);

  /// 截止前 [days] 天（0 即截止当天）起显示；超出范围时夹到 0–[maxDays]。
  const TodoLead.daysBefore(int days)
    : daysBefore = days < 0
          ? 0
          : days > maxDays
          ? maxDays
          : days;

  /// 立即显示（新建后马上出现在“接下来”）。
  static const TodoLead immediate = TodoLead._(null);

  /// 截止当天才显示。
  static const TodoLead dueDay = TodoLead.daysBefore(0);

  /// 截止前最多几天（读到更大的数时不认）。
  static const int maxDays = 365;

  /// 待办 `metadata` 里的键。
  static const String metadataKey = 'lead';

  /// 面板里列出的选项（先后即显示顺序）。
  static const List<TodoLead> choices = <TodoLead>[
    immediate,
    TodoLead.daysBefore(1),
    TodoLead.daysBefore(3),
    TodoLead.daysBefore(7),
    TodoLead.daysBefore(30),
    dueDay,
  ];

  /// 截止前几天起显示；立即显示时为 null。
  final int? daysBefore;

  bool get isImmediate => daysBefore == null;

  /// 写进 `metadata` 的值。
  Object toJson() => daysBefore ?? 'now';

  /// 从 `metadata` 里的值读出；认不出时为 null（按默认处理）。
  static TodoLead? fromJson(Object? raw) {
    if (raw == 'now') return immediate;
    if (raw is int && raw >= 0 && raw <= maxDays) {
      return TodoLead.daysBefore(raw);
    }
    return null;
  }

  /// 从待办 `metadata` 的 JSON 原文读出自己设的显示时机；没设或认不出时为
  /// null。列表每行每次分组都会读，没有这个键时不解码。
  static TodoLead? ofMetadataText(String? raw) {
    if (raw == null || !raw.contains('"$metadataKey"')) return null;
    return fromJson(decodeTodoMetadata(raw)[metadataKey]);
  }

  /// 实际生效的显示时机：自己设了就用它，否则重复待办取 [repeatDefault]、
  /// 一次性待办立即显示。
  static TodoLead effective({
    required String? metadata,
    required bool repeating,
    required TodoLead repeatDefault,
  }) => ofMetadataText(metadata) ?? (repeating ? repeatDefault : immediate);

  /// 截止日 [due]（本地零点）的待办按 [lead] 从哪天起显示；立即显示时为
  /// null（一直显示）。按日历加减，避开夏令时切换日。
  static DateTime? showsFrom(DateTime due, TodoLead lead) {
    final days = lead.daysBefore;
    if (days == null) return null;
    return DateTime(due.year, due.month, due.day - days);
  }

  @override
  bool operator ==(Object other) =>
      other is TodoLead && other.daysBefore == daysBefore;

  @override
  int get hashCode => daysBefore.hashCode;

  @override
  String toString() => 'TodoLead(${daysBefore ?? 'now'})';
}
