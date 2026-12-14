part of 'app_database.dart';

/// 新建一个打卡时的字段。
class TodoHabitInput {
  const TodoHabitInput({
    required this.title,
    required this.habit,
    this.note = '',
  });

  final String title;
  final String note;
  final TodoHabit habit;
}

/// 记一次打卡时的字段。
class TodoCheckinInput {
  const TodoCheckinInput({
    required this.todoId,
    required this.day,
    this.value = 1,
    this.kind = TodoCheckinKind.log,
    this.focusSessionId,
    this.checkinId,
    this.at,
  });

  final String todoId;

  /// 算在哪天（只取年月日）。能不能补记由调用方按
  /// [TodoHabitRules.canLogOn] 判断。
  final DateTime day;

  /// 记的量；休息时忽略（记 0）。
  final double value;
  final TodoCheckinKind kind;

  /// 由哪段专注记下（写进 `metadata`）。
  final String? focusSessionId;

  /// 调用方指定的幂等业务 id（如桌面小组件单次点击的操作号）；已存在时忽略写入。
  final String? checkinId;

  /// 记下的时刻；null 为现在。
  final DateTime? at;
}

/// 删掉一个打卡时被删的行（供撤销）。
class TodoHabitDeletion {
  const TodoHabitDeletion({required this.todo, required this.checkins});

  final TodoRow todo;
  final List<TodoCheckinRow> checkins;
}

/// 打卡的读写：打卡待办本身（`todos.habit` 非空的行）与打卡记录。
///
/// 输入：界面整理好的配置与记录；输出：drift watch 流与业务 id。打卡不出现在
/// 普通待办的查询里（见 `_AppDatabaseTodoQueries` 的 `habit IS NULL`）。
/// 删除打卡在同一事务里删掉它的全部记录（库里不开外键），撤销由调用方持有
/// [TodoHabitDeletion]、经 [restoreTodoHabit] 原样写回。记录写完不改，记错
/// 了删掉（[deleteTodoCheckin]，可经 [restoreTodoCheckins] 撤销）。
mixin _AppDatabaseTodoHabitOps on _$AppDatabase {
  /// 全部打卡（含已结束的），按拖动顺序。
  Stream<List<TodoRow>> watchTodoHabits() => _habitQuery().watch();

  Future<List<TodoRow>> getTodoHabits() => _habitQuery().get();

  SimpleSelectStatement<$TodosTable, TodoRow> _habitQuery() => select(todos)
    ..where((t) => t.habit.isNotNull())
    ..orderBy(_todoManualOrder());

  /// 新建一个打卡（排在打卡的最前），返回业务 id。
  Future<String> createTodoHabit(TodoHabitInput input) {
    final title = input.title.trim();
    if (title.isEmpty) throw const FormatException('打卡名称不能为空');
    return transaction(() async {
      final minOrder = todos.sortOrder.min();
      final top =
          (await (selectOnly(todos)
                    ..addColumns(<Expression<Object>>[minOrder])
                    ..where(todos.habit.isNotNull()))
                  .getSingle())
              .read(minOrder);
      final now = DateTime.now();
      final id = _newBusinessUuid();
      await into(todos).insert(
        TodosCompanion.insert(
          todoId: id,
          title: truncateCodeUnits(title, 500),
          note: Value(input.note.trim()),
          sortOrder: Value(TodoSortOrder.between(null, top)!),
          habit: Value(input.habit.encode()),
          createdAt: now,
          updatedAt: now,
        ),
      );
      return id;
    });
  }

  /// 改打卡配置（只写这一列）。不是打卡的行不动。
  Future<void> setTodoHabit(String todoId, TodoHabit habit) {
    return (update(
      todos,
    )..where((t) => t.todoId.equals(todoId) & t.habit.isNotNull())).write(
      TodosCompanion(
        habit: Value(habit.encode()),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  /// 结束 / 恢复一个打卡：结束后不再出现在今天，记录与统计都保留。
  Future<void> setTodoHabitEnded(String todoId, {required bool ended}) {
    final now = DateTime.now();
    return (update(
      todos,
    )..where((t) => t.todoId.equals(todoId) & t.habit.isNotNull())).write(
      TodosCompanion(
        completedAt: Value(ended ? now : null),
        updatedAt: Value(now),
      ),
    );
  }

  /// 删除一个打卡与它的全部记录，返回被删的行（供撤销）；不存在或不是打卡
  /// 时为 null。
  Future<TodoHabitDeletion?> deleteTodoHabit(String todoId) {
    return transaction(() async {
      final row =
          await (select(todos)
                ..where((t) => t.todoId.equals(todoId) & t.habit.isNotNull()))
              .getSingleOrNull();
      if (row == null) return null;
      final checkins = await (select(
        todoCheckins,
      )..where((t) => t.todoId.equals(todoId))).get();
      await _deleteTodoCheckinsOf(<String>[todoId]);
      await (delete(todos)..where((t) => t.id.equals(row.id))).go();
      return TodoHabitDeletion(todo: row, checkins: checkins);
    });
  }

  /// 撤销删除打卡：按原 id 与业务 id 写回打卡与它的记录。
  Future<void> restoreTodoHabit(TodoHabitDeletion deletion) {
    return transaction(() async {
      await into(
        todos,
      ).insertOnConflictUpdate(deletion.todo.toCompanion(false));
      await restoreTodoCheckins(deletion.checkins);
    });
  }

  /// 一段专注记下后，若它专注的是一个进行中的“计时”打卡，把专注的分钟数
  /// （四舍五入、至少 1）记成一笔，算在结束那天、时刻为结束时刻，并在
  /// `metadata` 里写明来自哪段专注。返回记录的业务 id；不是计时打卡（普通
  /// 待办、打勾 / 数值打卡、已结束或已删除的打卡）时为 null。
  ///
  /// 只在本机记下专注的那一刻调用：同步与恢复写入的专注记录不经这里，对应
  /// 的打卡记录随打卡记录本身同步过来，不会重复。
  Future<String?> addTodoFocusCheckin({
    required String todoId,
    required String sessionId,
    required int focusedSeconds,
    required DateTime endedAt,
    DateTime? day,
  }) {
    return transaction(() async {
      final row =
          await (select(todos)..where(
                (t) =>
                    t.todoId.equals(todoId) &
                    t.habit.isNotNull() &
                    t.completedAt.isNull(),
              ))
              .getSingleOrNull();
      if (row == null) return null;
      if (TodoHabit.decode(row.habit)?.kind != TodoHabitKind.duration) {
        return null;
      }
      final minutes = max(1, (focusedSeconds / 60).round());
      return addTodoCheckin(
        TodoCheckinInput(
          todoId: todoId,
          day: day ?? endedAt,
          value: minutes.toDouble(),
          focusSessionId: sessionId,
          at: endedAt,
        ),
      );
    });
  }

  /// 记一次打卡，返回业务 id；打卡不存在（已被删）时为 null。同一天已请过
  /// 休息时再请返回原来那条，不重复写。
  Future<String?> addTodoCheckin(TodoCheckinInput input) {
    return transaction(() async {
      final habit =
          await (selectOnly(todos)
                ..addColumns(<Expression<Object>>[todos.id])
                ..where(
                  todos.todoId.equals(input.todoId) & todos.habit.isNotNull(),
                ))
              .getSingleOrNull();
      if (habit == null) return null;
      final day = formatAnniversaryDate(input.day);
      final rest = input.kind == TodoCheckinKind.rest;
      if (rest) {
        final existing =
            await (select(todoCheckins)..where(
                  (t) =>
                      t.todoId.equals(input.todoId) &
                      t.day.equals(day) &
                      t.kind.equals(TodoCheckinKind.rest.name),
                ))
                .get();
        if (existing.isNotEmpty) return existing.first.checkinId;
      }
      final requestedId = input.checkinId?.trim();
      if (requestedId != null && requestedId.isNotEmpty) {
        final duplicate =
            await (selectOnly(todoCheckins)
                  ..addColumns(<Expression<Object>>[todoCheckins.id])
                  ..where(todoCheckins.checkinId.equals(requestedId)))
                .getSingleOrNull();
        if (duplicate != null) return null;
      }
      final value = input.value.isFinite
          ? input.value.clamp(0.0, TodoHabitRules.maxValue)
          : 0.0;
      final id = (requestedId != null && requestedId.isNotEmpty)
          ? requestedId
          : _newBusinessUuid();
      await into(todoCheckins).insert(
        TodoCheckinsCompanion.insert(
          checkinId: id,
          todoId: input.todoId,
          day: day,
          value: Value(rest ? 0 : TodoHabitRules.roundValue(value)),
          kind: Value(input.kind.name),
          metadata: Value(
            jsonEncode(<String, Object?>{
              if (input.focusSessionId != null)
                TodoCheckinMetadataKeys.focusSessionId: input.focusSessionId,
            }),
          ),
          createdAt: input.at ?? DateTime.now(),
        ),
      );
      return id;
    });
  }

  /// 删一条记录，返回被删的行（供撤销）；不存在时为 null。
  Future<TodoCheckinRow?> deleteTodoCheckin(String checkinId) {
    return transaction(() async {
      final row = await (select(
        todoCheckins,
      )..where((t) => t.checkinId.equals(checkinId))).getSingleOrNull();
      if (row == null) return null;
      await (delete(todoCheckins)..where((t) => t.id.equals(row.id))).go();
      return row;
    });
  }

  /// 撤销删除记录：按原 id 与业务 id 写回。
  Future<void> restoreTodoCheckins(Iterable<TodoCheckinRow> rows) {
    return transaction(() async {
      for (final row in rows) {
        await into(todoCheckins).insertOnConflictUpdate(row.toCompanion(false));
      }
    });
  }

  /// 一个打卡的全部记录，按算在哪天、再按记下的时刻。
  Stream<List<TodoCheckinRow>> watchTodoCheckins(String todoId) {
    return (select(todoCheckins)
          ..where((t) => t.todoId.equals(todoId))
          ..orderBy(_checkinOrder()))
        .watch();
  }

  /// 通知动作仅需要这一个打卡的本周记录。
  Future<List<TodoCheckinRow>> getTodoCheckinsSince(
    String todoId,
    DateTime from,
  ) =>
      (select(todoCheckins)..where(
            (t) =>
                t.todoId.equals(todoId) &
                t.day.isBiggerOrEqualValue(formatAnniversaryDate(from)),
          ))
          .get();

  /// 算在 [from]–[to]（都含当天）的记录，不分打卡（今天、日历与成就用）。
  Stream<List<TodoCheckinRow>> watchTodoCheckinsBetween(
    DateTime from,
    DateTime to,
  ) {
    final start = formatAnniversaryDate(from);
    final end = formatAnniversaryDate(to);
    return (select(todoCheckins)
          ..where(
            (t) =>
                t.day.isBiggerOrEqualValue(start) &
                t.day.isSmallerOrEqualValue(end),
          )
          ..orderBy(_checkinOrder()))
        .watch();
  }

  /// 全部记录（成就页的累计）。
  Stream<List<TodoCheckinRow>> watchAllTodoCheckins() =>
      (select(todoCheckins)..orderBy(_checkinOrder())).watch();

  List<OrderClauseGenerator<$TodoCheckinsTable>> _checkinOrder() =>
      <OrderClauseGenerator<$TodoCheckinsTable>>[
        (t) => OrderingTerm.asc(t.day),
        (t) => OrderingTerm.asc(t.createdAt),
        (t) => OrderingTerm.asc(t.id),
      ];

  /// 删掉这些待办的打卡记录（删除待办、删清单时同一事务里调用）。
  Future<void> _deleteTodoCheckinsOf(Iterable<String> todoIds) {
    final ids = todoIds.toList(growable: false);
    if (ids.isEmpty) return Future<void>.value();
    return (delete(todoCheckins)..where((t) => t.todoId.isIn(ids))).go();
  }
}

/// 打卡记录行 → 统计用的最小形态；认不出的种类（新版本的）为 null。
TodoHabitLog? todoHabitLogOf(TodoCheckinRow row) {
  final kind = TodoCheckinKind.of(row.kind);
  final day = parseAnniversaryDate(row.day);
  if (kind == null || day == null) return null;
  return TodoHabitLog(day: day, value: row.value, kind: kind);
}
