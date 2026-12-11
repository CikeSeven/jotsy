part of 'todo_groups.dart';

// “接下来”视图的分组：按截止的紧急程度分组，还没到显示时机（[TodoLead]）
// 的收进“稍后出现”。纯函数，无 IO。

/// “接下来”里“7 天内”一组往后看几天（含当天往后第 N 天）。
const int kTodoSoonDays = 7;

/// 一行待办从哪天起出现在“接下来”（见 [TodoLead]）；没有截止日、立即显示
/// 或日期坏了时为 null（一直显示）。没自己设时重复待办取 [repeatLead]。
DateTime? todoRowShowsFrom(TodoRow row, TodoLead repeatLead) {
  final text = row.dueDate;
  final due = text == null ? null : parseAnniversaryDate(text);
  if (due == null) return null;
  final lead = TodoLead.effective(
    metadata: row.metadata,
    repeating: row.repeat != null && decodeTodoRepeat(row.repeat) != null,
    repeatDefault: repeatLead,
  );
  return TodoLead.showsFrom(due, lead);
}

/// “接下来”里未完成的各组（见 [buildTodoGroups]）：有日期的组与“手动”排序时
/// 按截止时刻排，没有日期的按 [sort]，“稍后出现”按显示日、再按截止。
List<TodoGroup> _nextGroups(
  List<TodoRow> open, {
  required TodoSortMode sort,
  required DateTime today,
  required TodoLead repeatLead,
}) {
  String dayText(int offset) => formatAnniversaryDate(
    DateTime(today.year, today.month, today.day + offset),
  );
  final todayText = dayText(0);
  final tomorrowText = dayText(1);
  final soonText = dayText(kTodoSoonDays);
  final buckets = <TodoGroupKind, List<TodoRow>>{};
  final showsFrom = <String, DateTime>{};
  for (final row in open) {
    final due = row.dueDate;
    final from = todoRowShowsFrom(row, repeatLead);
    final TodoGroupKind kind;
    if (due == null) {
      kind = TodoGroupKind.noDate;
    } else if (from != null && from.isAfter(today)) {
      showsFrom[row.todoId] = from;
      kind = TodoGroupKind.waiting;
    } else if (due.compareTo(todayText) < 0) {
      kind = TodoGroupKind.overdue;
    } else if (due == todayText) {
      kind = TodoGroupKind.today;
    } else if (due == tomorrowText) {
      kind = TodoGroupKind.tomorrow;
    } else if (due.compareTo(soonText) <= 0) {
      kind = TodoGroupKind.soon;
    } else {
      kind = TodoGroupKind.later;
    }
    buckets.putIfAbsent(kind, () => <TodoRow>[]).add(row);
  }
  final datedSort = sort == TodoSortMode.manual ? TodoSortMode.due : sort;
  TodoGroup? group(TodoGroupKind kind, TodoSortMode by) =>
      switch (buckets[kind]) {
        final rows? => TodoGroup(kind: kind, rows: sortTodoRows(rows, by)),
        null => null,
      };
  final waiting = buckets[TodoGroupKind.waiting];
  return <TodoGroup>[
    ?group(TodoGroupKind.overdue, datedSort),
    ?group(TodoGroupKind.today, datedSort),
    ?group(TodoGroupKind.tomorrow, datedSort),
    ?group(TodoGroupKind.soon, datedSort),
    ?group(TodoGroupKind.later, datedSort),
    ?group(TodoGroupKind.noDate, sort),
    if (waiting != null)
      TodoGroup(
        kind: TodoGroupKind.waiting,
        // 先按截止排（稳定），再按显示日：同一天显示的按截止先后。
        rows: _sortedBy(
          sortTodoRows(waiting, TodoSortMode.due),
          (TodoRow row) => showsFrom[row.todoId]!,
        ),
        showsFrom: showsFrom,
      ),
  ];
}

/// 按 [keyOf] 稳定排序（同键时保持 [rows] 原来的先后）。
List<TodoRow> _sortedBy(
  List<TodoRow> rows,
  DateTime Function(TodoRow row) keyOf,
) {
  final indexed = <(int, TodoRow)>[
    for (var i = 0; i < rows.length; i++) (i, rows[i]),
  ];
  indexed.sort((x, y) {
    final result = keyOf(x.$2).compareTo(keyOf(y.$2));
    return result != 0 ? result : x.$1.compareTo(y.$1);
  });
  return <TodoRow>[for (final entry in indexed) entry.$2];
}
