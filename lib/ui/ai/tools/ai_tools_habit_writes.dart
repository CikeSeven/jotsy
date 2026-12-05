// 打卡（习惯）的写工具：新建、修改 / 结束 / 恢复、记一次打卡或休息日、删除。
//
// 写库只经 `app_database_todo_habit_ops.dart`，补记 7 天限制与每月 4 次休息名额
// 与待办页详情完全同一口径（`TodoHabitRules` / `TodoHabitProgress`）。

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../../../core/services/ai/agent/ai_tool_schema.dart';
import '../../../core/services/app_service.dart';
import '../../../l10n/app_localizations.dart';
import '../models/ai_tool_subject.dart';
import 'ai_tool.dart';

const List<String> _habitKinds = <String>['check', 'amount', 'duration'];
const List<String> _habitModes = <String>['at_least', 'at_most'];
const List<String> _habitPeriods = <String>['day', 'week'];
const List<String> _habitSchedules = <String>[
  'daily',
  'weekdays',
  'times_per_week',
];

TodoHabitGoalMode _parseMode(String? raw, TodoHabitGoalMode fallback) =>
    switch (raw) {
      'at_least' => TodoHabitGoalMode.atLeast,
      'at_most' => TodoHabitGoalMode.atMost,
      _ => fallback,
    };

TodoHabitPeriod _parsePeriod(String? raw, TodoHabitPeriod fallback) =>
    switch (raw) {
      'week' => TodoHabitPeriod.week,
      'day' => TodoHabitPeriod.day,
      _ => fallback,
    };

TodoHabitSchedule _parseSchedule(
  Map<String, Object?> args, {
  required TodoHabitSchedule fallback,
}) {
  final rawKind = args['schedule'] as String?;
  final rawWeekdays = (args['weekdays'] as List?)?.cast<int>();
  final rawTimes = args['times_per_week'] as int?;
  final kind =
      rawKind ??
      (rawWeekdays != null
          ? 'weekdays'
          : rawTimes != null
          ? 'times_per_week'
          : null);
  if (kind == null) return fallback;
  switch (kind) {
    case 'daily':
      return const TodoHabitSchedule.daily();
    case 'weekdays':
      final days = rawWeekdays ?? fallback.weekdays;
      if (days.isEmpty) {
        throw const AiToolFailure(
          '`weekdays` (1 = Monday … 7 = Sunday) is required when `schedule` '
          'is "weekdays".',
        );
      }
      return TodoHabitSchedule.weekdays(days);
    case 'times_per_week':
      final times =
          rawTimes ??
          (fallback.kind == TodoHabitScheduleKind.timesPerWeek
              ? fallback.times
              : null);
      if (times == null) {
        throw const AiToolFailure(
          '`times_per_week` (1–6) is required when `schedule` is '
          '"times_per_week".',
        );
      }
      return TodoHabitSchedule.timesPerWeek(times);
    default:
      return fallback;
  }
}

Future<TodoRow> _findHabit(AppDatabase database, String id) async {
  final row = await database.getTodo(id);
  if (row == null || row.habit == null) {
    throw AiToolFailure(
      'No habit with id $id. Call list_habits to see the habits.',
    );
  }
  return row;
}

class CreateHabitTool extends AiTool {
  const CreateHabitTool();

  @override
  String get name => 'create_habit';

  @override
  AiToolGroup get group => AiToolGroup.calendar;

  @override
  AiToolEffect get effect => AiToolEffect.write;

  @override
  String get description =>
      'Create a habit (check-in / amount / duration). `kind`: "check" '
      '(default, goal = times per day), "amount" (with `unit` like ml/km/pages), '
      'or "duration" (goal in minutes; Focus sessions auto-log into duration '
      'habits). `mode`: "at_least" (default) or "at_most" (for amount/duration). '
      '`period`: "day" (default) or "week". `schedule`: "daily", "weekdays" '
      '(requires `weekdays` 1–7), or "times_per_week" (requires `times_per_week` '
      '1–6).';

  @override
  AiObjectSchema get schema => const AiObjectSchema(
    properties: <String, AiSchema>{
      'title': AiStringSchema(maxLength: 500),
      'kind': AiStringSchema(enumValues: _habitKinds),
      'goal': AiNumberSchema(minimum: 0.01, maximum: TodoHabitRules.maxValue),
      'unit': AiStringSchema(maxLength: TodoHabit.maxUnit, allowEmpty: true),
      'mode': AiStringSchema(enumValues: _habitModes),
      'period': AiStringSchema(enumValues: _habitPeriods),
      'schedule': AiStringSchema(enumValues: _habitSchedules),
      'weekdays': AiArraySchema(
        items: AiIntegerSchema(minimum: 1, maximum: 7),
        maxItems: 7,
      ),
      'times_per_week': AiIntegerSchema(minimum: 1, maximum: 6),
      'presets': AiArraySchema(
        items: AiNumberSchema(minimum: 0.01, maximum: TodoHabitRules.maxValue),
        maxItems: TodoHabit.maxPresets,
      ),
      'note': AiStringSchema(allowEmpty: true),
    },
    required: <String>['title'],
  );

  @override
  bool isAvailable(AiToolEnv env) => env.features.todos;

  @override
  String label(AppLocalizations l10n, Map<String, Object?> args) =>
      l10n.aiToolCreateHabit('${args['title'] ?? ''}');

  @override
  Future<AiToolOutcome> run(
    AiToolContext context,
    Map<String, Object?> args,
  ) async {
    final title = (args['title']! as String).trim();
    final kind = TodoHabitKind.of(args['kind'] as String? ?? 'check');
    final defaultGoal = kind == TodoHabitKind.duration ? 30.0 : 1.0;
    final goal = (args['goal'] as num?)?.toDouble() ?? defaultGoal;
    final period = _parsePeriod(args['period'] as String?, TodoHabitPeriod.day);
    final mode = _parseMode(args['mode'] as String?, TodoHabitGoalMode.atLeast);
    final schedule = _parseSchedule(
      args,
      fallback: const TodoHabitSchedule.daily(),
    );
    final presets = <double>[
      for (final p in (args['presets'] as List?) ?? const [])
        (p as num).toDouble(),
    ];
    final habit = TodoHabit(
      kind: kind,
      goal: goal,
      unit: (args['unit'] as String?)?.trim() ?? '',
      mode: mode,
      period: period,
      schedule: schedule,
      presets: presets,
    );
    final id = await context.database.createTodoHabit(
      TodoHabitInput(
        title: title,
        habit: habit,
        note: (args['note'] as String?)?.trim() ?? '',
      ),
    );
    return AiToolOutcome(
      data: <String, Object?>{'ok': true, 'id': id},
      summary: context.l10n.aiToolDone,
      subjects: [AiToolSubject.habit(id, title)],
      undo: <String, Object?>{'id': id},
    );
  }

  @override
  Future<void> undo(
    ProviderContainer container,
    Map<String, Object?> data, {
    bool force = false,
  }) async {
    await container
        .read(appDatabaseProvider)
        .deleteTodoHabit(data['id']! as String);
  }
}

class UpdateHabitTool extends AiTool {
  const UpdateHabitTool();

  @override
  String get name => 'update_habit';

  @override
  AiToolGroup get group => AiToolGroup.calendar;

  @override
  AiToolEffect get effect => AiToolEffect.write;

  @override
  String get description =>
      'Edit a habit (by id): change title, note, goal, unit, mode, period, '
      'schedule / weekdays / times_per_week, presets, or set `ended` '
      '(true ends the habit while keeping history; false resumes it).';

  @override
  AiObjectSchema get schema => const AiObjectSchema(
    properties: <String, AiSchema>{
      'id': AiStringSchema(),
      'title': AiStringSchema(maxLength: 500),
      'note': AiStringSchema(allowEmpty: true),
      'goal': AiNumberSchema(minimum: 0.01, maximum: TodoHabitRules.maxValue),
      'unit': AiStringSchema(maxLength: TodoHabit.maxUnit, allowEmpty: true),
      'mode': AiStringSchema(enumValues: _habitModes),
      'period': AiStringSchema(enumValues: _habitPeriods),
      'schedule': AiStringSchema(enumValues: _habitSchedules),
      'weekdays': AiArraySchema(
        items: AiIntegerSchema(minimum: 1, maximum: 7),
        maxItems: 7,
      ),
      'times_per_week': AiIntegerSchema(minimum: 1, maximum: 6),
      'presets': AiArraySchema(
        items: AiNumberSchema(minimum: 0.01, maximum: TodoHabitRules.maxValue),
        maxItems: TodoHabit.maxPresets,
      ),
      'ended': AiBooleanSchema(),
    },
    required: <String>['id'],
  );

  @override
  bool isAvailable(AiToolEnv env) => env.features.todos;

  @override
  String label(AppLocalizations l10n, Map<String, Object?> args) =>
      l10n.aiToolUpdateHabit;

  @override
  Future<AiToolOutcome> run(
    AiToolContext context,
    Map<String, Object?> args,
  ) async {
    final database = context.database;
    final row = await _findHabit(database, args['id']! as String);
    final current = TodoHabit.decode(row.habit)!;
    final habitChanged =
        args.containsKey('goal') ||
        args.containsKey('unit') ||
        args.containsKey('mode') ||
        args.containsKey('period') ||
        args.containsKey('schedule') ||
        args.containsKey('weekdays') ||
        args.containsKey('times_per_week') ||
        args.containsKey('presets');
    final hasChange =
        args.containsKey('title') ||
        args.containsKey('note') ||
        args.containsKey('ended') ||
        habitChanged;
    if (!hasChange) throw const AiToolFailure('Nothing to change.');

    final nextHabit = habitChanged
        ? current.copyWith(
            goal: (args['goal'] as num?)?.toDouble(),
            unit: args['unit'] as String?,
            mode: _parseMode(args['mode'] as String?, current.mode),
            period: _parsePeriod(args['period'] as String?, current.period),
            schedule: _parseSchedule(args, fallback: current.schedule),
            presets: args.containsKey('presets')
                ? <double>[
                    for (final p in (args['presets'] as List?) ?? const [])
                      (p as num).toDouble(),
                  ]
                : null,
          )
        : current;
    final nextTitle = (args['title'] as String?)?.trim() ?? row.title;
    if (args.containsKey('title')) {
      await database.setTodoTitle(row.todoId, nextTitle);
    }
    if (args.containsKey('note')) {
      await database.setTodoNote(row.todoId, args['note']! as String);
    }
    if (habitChanged) {
      await database.setTodoHabit(row.todoId, nextHabit);
    }
    if (args['ended'] case final bool ended) {
      await database.setTodoHabitEnded(row.todoId, ended: ended);
    }
    return AiToolOutcome(
      data: const <String, Object?>{'ok': true},
      summary: context.l10n.aiToolDone,
      subjects: [AiToolSubject.habit(row.todoId, nextTitle)],
      undo: <String, Object?>{'todo': row.toJson()},
    );
  }

  @override
  Future<void> undo(
    ProviderContainer container,
    Map<String, Object?> data, {
    bool force = false,
  }) => container.read(appDatabaseProvider).restoreTodos([
    TodoRow.fromJson((data['todo']! as Map).cast<String, dynamic>()),
  ]);
}

class LogHabitCheckinTool extends AiTool {
  const LogHabitCheckinTool();

  @override
  String get name => 'log_habit_checkin';

  @override
  AiToolGroup get group => AiToolGroup.calendar;

  @override
  AiToolEffect get effect => AiToolEffect.write;

  @override
  String get description =>
      'Log a habit check-in (or mark a rest day with `rest: true`) for today '
      'or up to 7 days back (`date`: YYYY-MM-DD). `value` defaults to 1 (or '
      'the first preset for amount/duration habits). Rest days only apply to '
      'daily or fixed-weekday habits (up to 4 per month).';

  @override
  AiObjectSchema get schema => const AiObjectSchema(
    properties: <String, AiSchema>{
      'habit_id': AiStringSchema(),
      'value': AiNumberSchema(minimum: 0.01, maximum: TodoHabitRules.maxValue),
      'date': AiDateSchema(
        description: 'YYYY-MM-DD (today or up to 7 days back).',
      ),
      'rest': AiBooleanSchema(
        description: 'True to take a rest day instead of logging a value.',
      ),
    },
    required: <String>['habit_id'],
  );

  @override
  bool isAvailable(AiToolEnv env) => env.features.todos;

  @override
  String label(AppLocalizations l10n, Map<String, Object?> args) =>
      l10n.aiToolLogHabitCheckin;

  @override
  Future<AiToolOutcome> run(
    AiToolContext context,
    Map<String, Object?> args,
  ) async {
    final database = context.database;
    final row = await _findHabit(database, args['habit_id']! as String);
    if (row.completedAt != null) {
      throw const AiToolFailure(
        'This habit has ended. Resume it with update_habit before logging.',
      );
    }
    final habit = TodoHabit.decode(row.habit)!;
    final day = args['date'] as DateTime? ?? context.today;
    if (!TodoHabitRules.canLogOn(day, context.today)) {
      throw const AiToolFailure(
        'Check-ins can only be logged for today or up to '
        '${TodoHabitRules.backfillDays} days back (not future dates).',
      );
    }
    final isRest = args['rest'] == true;
    if (isRest) {
      final existing = await database.watchTodoCheckins(row.todoId).first;
      final created = row.createdAt.toLocal();
      final progress = TodoHabitProgress.build(
        habit: habit,
        start: DateTime(created.year, created.month, created.day),
        logs: existing.map(todoHabitLogOf).whereType<TodoHabitLog>(),
        today: context.today,
      );
      if (!progress.canRestOn(day)) {
        throw const AiToolFailure(
          'Cannot mark a rest day here: the habit does not support rest days, '
          'that day is not scheduled or already met/rested, or the monthly '
          'limit (${TodoHabitRules.maxRestDaysPerMonth}) is reached.',
        );
      }
    }
    final double value = isRest
        ? 0.0
        : (args['value'] as num?)?.toDouble() ?? habit.quickLogValue ?? 1.0;
    final checkinId = await database.addTodoCheckin(
      TodoCheckinInput(
        todoId: row.todoId,
        day: day,
        value: value,
        kind: isRest ? TodoCheckinKind.rest : TodoCheckinKind.log,
      ),
    );
    if (checkinId == null) {
      throw const AiToolFailure('Habit no longer exists.');
    }
    return AiToolOutcome(
      data: <String, Object?>{
        'ok': true,
        'checkin_id': checkinId,
        'date': aiToolDate(day),
        if (!isRest) 'value': value,
        if (isRest) 'rest': true,
      },
      summary: context.l10n.aiToolDone,
      subjects: [AiToolSubject.habit(row.todoId, row.title)],
      undo: <String, Object?>{'checkin_id': checkinId},
    );
  }

  @override
  Future<void> undo(
    ProviderContainer container,
    Map<String, Object?> data, {
    bool force = false,
  }) async {
    await container
        .read(appDatabaseProvider)
        .deleteTodoCheckin(data['checkin_id']! as String);
  }
}

class DeleteHabitTool extends AiTool {
  const DeleteHabitTool();

  @override
  String get name => 'delete_habit';

  @override
  AiToolGroup get group => AiToolGroup.calendar;

  @override
  AiToolEffect get effect => AiToolEffect.destructive;

  @override
  String get description =>
      'Delete a habit and all its check-in history (by id). The user confirms '
      'first. To keep history while stopping a habit, use update_habit with '
      '`ended: true` instead.';

  @override
  AiObjectSchema get schema => const AiObjectSchema(
    properties: <String, AiSchema>{'id': AiStringSchema()},
    required: <String>['id'],
  );

  @override
  bool isAvailable(AiToolEnv env) => env.features.todos;

  @override
  String label(AppLocalizations l10n, Map<String, Object?> args) =>
      l10n.aiToolDeleteHabit;

  @override
  Future<AiToolPreview?> preview(
    AiToolContext context,
    Map<String, Object?> args,
  ) async {
    final row = await _findHabit(context.database, args['id']! as String);
    final checkins = await context.database.watchTodoCheckins(row.todoId).first;
    return AiToolPreview(
      title: label(context.l10n, args),
      lines: [
        row.title,
        if (checkins.isNotEmpty)
          context.l10n.aiToolHabitCheckinsCount(checkins.length),
      ],
    );
  }

  @override
  Future<AiToolOutcome> run(
    AiToolContext context,
    Map<String, Object?> args,
  ) async {
    final row = await _findHabit(context.database, args['id']! as String);
    final deletion = await context.database.deleteTodoHabit(row.todoId);
    if (deletion == null) {
      throw AiToolFailure('No habit with id ${row.todoId}.');
    }
    return AiToolOutcome(
      data: <String, Object?>{
        'ok': true,
        'checkins_deleted': deletion.checkins.length,
      },
      summary: context.l10n.aiToolDone,
      subjects: [AiToolSubject.habit(row.todoId, row.title)],
      undo: <String, Object?>{
        'todo': deletion.todo.toJson(),
        'checkins': [for (final c in deletion.checkins) c.toJson()],
      },
    );
  }

  @override
  Future<void> undo(
    ProviderContainer container,
    Map<String, Object?> data, {
    bool force = false,
  }) => container
      .read(appDatabaseProvider)
      .restoreTodoHabit(
        TodoHabitDeletion(
          todo: TodoRow.fromJson(
            (data['todo']! as Map).cast<String, dynamic>(),
          ),
          checkins: [
            for (final raw in data['checkins'] as List? ?? const [])
              TodoCheckinRow.fromJson((raw as Map).cast<String, dynamic>()),
          ],
        ),
      );
}
