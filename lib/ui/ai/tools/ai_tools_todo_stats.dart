// 待办成就、统计与专注记录的只读工具：
// - `todo_stats`：复用 `TodoAchievements.build` + `TodoMilestoneBoard.build`，
//   按 week / month / year / all 汇总完成待办、打卡、达成目标、活跃天数、连续天数、
//   专注汇总（专注计时关闭时自动隐藏）与里程碑解锁进度；
// - `list_focus_sessions`：列出指定日期范围内的专注记录及关联的待办 / 打卡标题。

import '../../../core/database/app_database.dart';
import '../../../core/services/ai/agent/ai_tool_schema.dart';
import '../../../l10n/app_localizations.dart';
import '../../todos/viewmodels/todo_achievements.dart';
import '../../todos/viewmodels/todo_habit_board.dart';
import '../../todos/viewmodels/todo_habit_calendar.dart';
import '../../todos/viewmodels/todo_milestones.dart';
import '../models/ai_tool_subject.dart';
import 'ai_tool.dart';
import 'ai_tool_todo_parts.dart';

Map<String, Object?> _totalsJson(
  TodoActivityTotals totals, {
  required bool focusOn,
}) => <String, Object?>{
  'todos_completed': totals.todos,
  'checkins': totals.checkins,
  'habit_goals_reached': totals.goals,
  'active_days': totals.activeDays,
  if (focusOn) ...<String, Object?>{
    'focus_sessions': totals.focusSessions,
    'focus_minutes': (totals.focusSeconds / 60).round(),
  },
};

class TodoStatsTool extends AiTool {
  const TodoStatsTool();

  @override
  String get name => 'todo_stats';

  @override
  AiToolGroup get group => AiToolGroup.calendar;

  @override
  AiToolEffect get effect => AiToolEffect.read;

  @override
  String get description =>
      'To-do, habit and focus statistics plus achievement milestones for a '
      'range (week, month, year or all, default month) compared against the '
      'previous matching period.';

  @override
  AiObjectSchema get schema => const AiObjectSchema(
    properties: <String, AiSchema>{
      'range': AiStringSchema(
        enumValues: <String>['week', 'month', 'year', 'all'],
      ),
    },
  );

  @override
  bool isAvailable(AiToolEnv env) => env.features.todos;

  @override
  String label(AppLocalizations l10n, Map<String, Object?> args) =>
      l10n.aiToolTodoStats;

  @override
  Future<AiToolOutcome> run(
    AiToolContext context,
    Map<String, Object?> args,
  ) async {
    final database = context.database;
    final focusOn = context.env.features.todoFocusEnabled;
    final rangeName = args['range'] as String? ?? 'month';
    final range = TodoAchievementRange.values.byName(rangeName);
    final habits = await database.getTodoHabits();
    final checkins = habits.isEmpty
        ? const <TodoCheckinRow>[]
        : await database.watchAllTodoCheckins().first;
    final todoBoundary = context.todoBoundary;
    final todoToday = context.todoToday;
    final board = TodoHabitBoard.build(
      habits: habits,
      checkins: checkins,
      today: todoToday,
      boundary: todoBoundary,
    );
    final moments = TodoHabitCalendarIndex.build(
      habits: habits,
      checkins: checkins,
      boundary: todoBoundary,
    ).allMoments;
    final completions = await database.watchTodoCompletionTimes().first;
    final focus = focusOn
        ? await database.watchAllTodoFocus().first
        : const <TodoFocusRow>[];
    final achievements = TodoAchievements.build(
      board: board,
      checkins: checkins,
      moments: moments,
      completions: completions,
      focus: focus,
      today: todoToday,
      boundary: todoBoundary,
    );
    final period = achievements.period(range);
    final milestones = TodoMilestoneBoard.build(
      achievements,
      focusEnabled: focusOn,
    );
    final peakHour = focusOn
        ? achievements.peakFocusHour(period.from, period.to)
        : null;
    return AiToolOutcome(
      data: <String, Object?>{
        'range': range.name,
        'from': aiToolDate(period.from),
        'to': aiToolDate(period.to),
        'totals': _totalsJson(period.totals, focusOn: focusOn),
        if (period.previous case final prev?)
          'previous': _totalsJson(prev, focusOn: focusOn),
        'streaks': <String, Object?>{
          'active_days': achievements.activeStreak,
          if (focusOn) 'focus_days': achievements.focusStreak,
        },
        if (peakHour != null) 'peak_focus_window_hour': peakHour,
        'all_time': <String, Object?>{
          'todos_completed': achievements.totalTodos,
          'checkins': achievements.totalCheckins,
          if (focusOn) ...<String, Object?>{
            'focus_sessions': achievements.totalFocusSessions,
            'focus_minutes': (achievements.totalFocusSeconds / 60).round(),
          },
        },
        'milestones': <String, Object?>{
          'unlocked': milestones.unlockedCount,
          'total': milestones.milestones.length,
          'items': [
            for (final m in milestones.ordered)
              <String, Object?>{
                'id': m.id.name,
                'metric': m.id.metric.name,
                'current': m.current,
                'target': m.target,
                'unlocked': m.unlocked,
                if (m.unlockedOn case final on?) 'unlocked_on': aiToolDate(on),
                if (m.habitTitle case final title?) 'habit': title,
              },
          ],
        },
      },
    );
  }
}

class ListFocusSessionsTool extends AiTool {
  const ListFocusSessionsTool();

  @override
  String get name => 'list_focus_sessions';

  @override
  AiToolGroup get group => AiToolGroup.calendar;

  @override
  AiToolEffect get effect => AiToolEffect.read;

  @override
  String get description =>
      'List recorded focus (Pomodoro) sessions, newest first, with duration, '
      'outcome and linked to-do or habit. Optional inclusive date range.';

  @override
  AiObjectSchema get schema => const AiObjectSchema(
    properties: <String, AiSchema>{
      'from': AiDateSchema(description: 'First day, YYYY-MM-DD.'),
      'to': AiDateSchema(description: 'Last day, YYYY-MM-DD.'),
      'limit': AiIntegerSchema(minimum: 1, maximum: 100),
    },
  );

  @override
  bool isAvailable(AiToolEnv env) => env.features.todoFocusEnabled;

  @override
  String label(AppLocalizations l10n, Map<String, Object?> args) =>
      l10n.aiToolListFocusSessions;

  @override
  Future<AiToolOutcome> run(
    AiToolContext context,
    Map<String, Object?> args,
  ) async {
    final from = args['from'] as DateTime?;
    final to = args['to'] as DateTime?;
    if (from != null && to != null && to.isBefore(from)) {
      throw const AiToolFailure('`to` must not be before `from`.');
    }
    final database = context.database;
    final all = await database.watchAllTodoFocus().first;
    final filtered = <TodoFocusRow>[];
    for (final row in all) {
      final start = row.startedAt.toLocal();
      final day = DateTime(start.year, start.month, start.day);
      if (from != null && day.isBefore(from)) continue;
      if (to != null && day.isAfter(to)) continue;
      filtered.add(row);
    }
    filtered.sort((a, b) => b.startedAt.compareTo(a.startedAt));
    final totalSeconds = filtered.fold<int>(
      0,
      (sum, row) => sum + row.focusedSeconds,
    );
    final limit = args['limit'] as int? ?? 30;
    final page = filtered.take(limit).toList();

    final todoCache = <String, TodoRow?>{};
    final subjects = <AiToolSubject>[];
    final seenSubjects = <String>{};
    final items = <Map<String, Object?>>[];
    for (final row in page) {
      TodoRow? linked;
      final todoId = row.todoId;
      if (todoId != null && todoId.isNotEmpty) {
        linked = todoCache.containsKey(todoId)
            ? todoCache[todoId]
            : (todoCache[todoId] = await database.getTodo(todoId));
        if (linked != null && seenSubjects.add(linked.todoId)) {
          subjects.add(
            linked.habit != null
                ? AiToolSubject.habit(linked.todoId, linked.title)
                : aiTodoSubject(linked),
          );
        }
      }
      items.add(<String, Object?>{
        'id': row.sessionId,
        'started_at': aiToolDateTime(row.startedAt.toLocal()),
        'ended_at': aiToolDateTime(row.endedAt.toLocal()),
        'planned_minutes': (row.plannedSeconds / 60).round(),
        'focused_minutes': (row.focusedSeconds / 60).round(),
        'outcome': row.outcome,
        if (linked != null) ...<String, Object?>{
          'todo_id': linked.todoId,
          'title': linked.title,
          if (linked.habit != null) 'is_habit': true,
        },
      });
    }
    return AiToolOutcome(
      data: <String, Object?>{
        'total_sessions': filtered.length,
        'total_minutes': (totalSeconds / 60).round(),
        'sessions': items,
      },
      summary: context.l10n.aiToolFocusSessionCount(filtered.length),
      subjects: subjects,
    );
  }
}
