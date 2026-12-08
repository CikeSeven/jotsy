// 打卡（习惯）的只读工具：列出全部进行中 / 已结束的打卡及实时进度与连续统计。
//
// 口径与待办页「打卡」视图与详情完全一致：经 `TodoHabitBoard.build` 现算今日 /
// 本周进度、连续天数 / 周数、30 天完成率与本月剩余休息名额。

import '../../../core/database/app_database.dart';
import '../../../core/services/ai/agent/ai_tool_schema.dart';
import '../../../l10n/app_localizations.dart';
import '../../todos/viewmodels/todo_habit_board.dart';
import '../models/ai_tool_subject.dart';
import 'ai_tool.dart';

String _habitModeWire(TodoHabitGoalMode mode) => switch (mode) {
  TodoHabitGoalMode.atLeast => 'at_least',
  TodoHabitGoalMode.atMost => 'at_most',
};

String _habitScheduleWire(TodoHabitScheduleKind kind) => switch (kind) {
  TodoHabitScheduleKind.daily => 'daily',
  TodoHabitScheduleKind.weekdays => 'weekdays',
  TodoHabitScheduleKind.timesPerWeek => 'times_per_week',
};

Map<String, Object?> aiHabitItem(TodoHabitEntry entry, DateTime today) {
  final habit = entry.habit;
  final progress = entry.progress;
  final current = progress.current;
  final rateFrom = DateTime(today.year, today.month, today.day - 29);
  final rate30d = progress.completionRate(rateFrom, today);
  final note = entry.row.note.trim();
  return <String, Object?>{
    'id': entry.id,
    'title': entry.row.title,
    'kind': habit.kind.name,
    'goal': habit.goal,
    if (habit.unit.isNotEmpty) 'unit': habit.unit,
    'mode': _habitModeWire(habit.mode),
    'period': habit.period.name,
    'schedule': _habitScheduleWire(habit.schedule.kind),
    if (habit.schedule.kind == TodoHabitScheduleKind.weekdays)
      'weekdays': habit.schedule.weekdays,
    if (habit.schedule.kind == TodoHabitScheduleKind.timesPerWeek)
      'times_per_week': habit.schedule.times,
    if (habit.presets.isNotEmpty) 'presets': habit.presets,
    if (note.isNotEmpty) 'note': note,
    'ended': entry.ended,
    'due_today': entry.dueToday,
    'settled_today': entry.settledToday,
    'current_value': current.value,
    'current_reached': current.reached,
    if (current.over) 'over_limit': true,
    if (entry.restToday) 'rest_today': true,
    'current_streak': progress.currentStreak,
    'best_streak': progress.bestStreak,
    'streak_unit': progress.streakUnit.name,
    'active_days': progress.activeDays,
    if (habit.allowsRestDays)
      'rest_days_left':
          (TodoHabitRules.maxRestDaysPerMonth - progress.restDaysInMonth(today))
              .clamp(0, TodoHabitRules.maxRestDaysPerMonth),
    if (rate30d != null) 'completion_rate_30d': (rate30d * 100).round(),
  };
}

class ListHabitsTool extends AiTool {
  const ListHabitsTool();

  @override
  String get name => 'list_habits';

  @override
  AiToolGroup get group => AiToolGroup.calendar;

  @override
  AiToolEffect get effect => AiToolEffect.read;

  @override
  String get description =>
      'List habits (check-in / amount / duration) with today\'s or this '
      'week\'s progress, current and best streaks, 30-day completion rate, '
      'and remaining monthly rest days. Habits are separate from regular '
      'to-dos.';

  @override
  AiObjectSchema get schema => const AiObjectSchema(
    properties: <String, AiSchema>{
      'include_ended': AiBooleanSchema(
        description: 'Include ended habits (default false).',
      ),
    },
  );

  @override
  bool isAvailable(AiToolEnv env) => env.features.todos;

  @override
  String label(AppLocalizations l10n, Map<String, Object?> args) =>
      l10n.aiToolListHabits;

  @override
  Future<AiToolOutcome> run(
    AiToolContext context,
    Map<String, Object?> args,
  ) async {
    final database = context.database;
    final includeEnded = args['include_ended'] == true;
    final board = TodoHabitBoard.build(
      habits: await database.getTodoHabits(),
      checkins: await database.watchAllTodoCheckins().first,
      today: context.todoToday,
      boundary: context.todoBoundary,
    );
    final entries = <TodoHabitEntry>[
      ...board.active,
      if (includeEnded) ...board.ended,
    ];
    final todayCount = board.todayCount;
    return AiToolOutcome(
      data: <String, Object?>{
        'today_done': todayCount.done,
        'today_total': todayCount.total,
        'active_count': board.active.length,
        'ended_count': board.ended.length,
        'habits': [
          for (final entry in entries) aiHabitItem(entry, context.todoToday),
        ],
      },
      summary: context.l10n.aiToolHabitCount(entries.length),
      subjects: [
        for (final entry in entries)
          AiToolSubject.habit(entry.id, entry.row.title),
      ],
    );
  }
}
