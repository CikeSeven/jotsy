import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../../app/theme/expressive_motion.dart';
import '../../../core/database/app_database.dart';
import '../../../core/services/day_start_settings.dart';
import '../widgets/todo_complete_motion.dart';
import 'todo_actions.dart';
import 'todo_completion_undo.dart';

typedef _Pending = ({
  Timer timer,
  AppDatabase database,
  DateTime at,
  DayBoundary boundary,
});

/// 列表里勾选完成的“先收起、再写库”队列（待办页持有）。
///
/// 时序（见 `TodoCompleteMotion`）：行内勾选动效播完 → [start] 把这一行记进
/// [leaving]（列表据此经 `ListItemPresence` 收起）→ 收起结束后经
/// [toggleTodoDone] 写库并弹可撤销提示（经 [undo] 与接连完成的合并） → 页面拿到新数据时 [prune] 把已经写进去的去掉：这一行已
/// 不在未完成里，或（重复待办推到下一次）`updated_at` 变了。不在写完的那
/// 一刻去掉：drift 的推送晚一帧到，旧数据里这一行还在，会先展开回来再消失。
/// 减少动画时收起时长为 0，直接写库。
///
/// 页面卸载（切走 Tab 不会卸载，关掉功能或退出首页会）时 [dispose] 把还在
/// 计时的直接写库（不再弹提示），勾掉的待办不会因为离开而没完成。
class TodoCompletionQueue {
  TodoCompletionQueue({
    required this.onChanged,
    required this.undo,
    this.clock = DateTime.now,
  });

  /// [leaving] 变化时通知页面重建。
  final VoidCallback onChanged;

  /// 接连完成的几条合并成一条撤销提示。
  final TodoCompletionUndo undo;

  /// 取勾选时刻（测试可注入，模拟跨过跨日分界的勾选）。
  final DateTime Function() clock;

  /// 收起中的行 → 开始时的快照（截止日、metadata 与 `updated_at`）。
  /// SQLite / Drift 时间精度为秒，同一秒内连续完成重复待办时 `updated_at`
  /// 可能相同，所以同时比对 `dueDate` 与 `metadata`（`repeatDone` 会递增）。
  final Map<String, ({String? dueDate, String metadata, DateTime updatedAt})>
  _leaving =
      <String, ({String? dueDate, String metadata, DateTime updatedAt})>{};

  /// 已经写库、等新数据到达再去掉的行。
  final Set<String> _written = <String>{};

  /// 还在计时的行；跨日分界在勾选时取好，页面卸载后补写时不再读 provider。
  final Map<String, _Pending> _pending = <String, _Pending>{};

  /// 正在收起（含已写库、新数据还没到）的行。
  Iterable<String> get leaving => _leaving.keys;

  bool isLeaving(String todoId) => _leaving.containsKey(todoId);

  void start(BuildContext context, AppDatabase database, TodoRow row) {
    final id = row.todoId;
    if (_leaving.containsKey(id)) return;
    final collapse = ExpressiveMotion.duration(
      context,
      TodoCompleteMotion.collapse,
    );
    _leaving[id] = (
      dueDate: row.dueDate,
      metadata: row.metadata,
      updatedAt: row.updatedAt,
    );
    onChanged();
    // 完成时刻与跨日分界都取勾选这一刻的：收起动画结束（或应用暂停后计时器
    // 延后触发、页面卸载补写）时可能已经跨过分界，按那时算会跳过一天。
    final at = clock();
    final boundary = todoDayBoundaryOf(context);
    _pending[id] = (
      timer: Timer(collapse, () async {
        _pending.remove(id);
        void written() {
          if (_written.add(id)) onChanged();
        }

        try {
          if (context.mounted) {
            await toggleTodoDone(
              context,
              database,
              row,
              onWritten: written,
              undo: undo,
              now: at,
              boundary: boundary,
            );
          } else {
            await database.completeTodo(id, now: at, boundary: boundary);
          }
        } finally {
          written();
        }
      }),
      database: database,
      at: at,
      boundary: boundary,
    );
  }

  /// 按最新的未完成列表 [open] 去掉已经写进去的行（页面每次构建前调用，
  /// 不通知重建）。
  void prune(List<TodoRow> open) {
    if (_written.isEmpty) return;
    final byId = <String, TodoRow>{for (final row in open) row.todoId: row};
    _written.removeWhere((String id) {
      final current = byId[id];
      final before = _leaving[id];
      final settled =
          current == null ||
          before == null ||
          current.dueDate != before.dueDate ||
          current.metadata != before.metadata ||
          current.updatedAt != before.updatedAt;
      if (settled) _leaving.remove(id);
      return settled;
    });
  }

  void dispose() {
    for (final MapEntry(key: id, value: pending) in _pending.entries) {
      pending.timer.cancel();
      unawaited(
        pending.database.completeTodo(
          id,
          now: pending.at,
          boundary: pending.boundary,
        ),
      );
    }
    _pending.clear();
    _leaving.clear();
    _written.clear();
  }
}
