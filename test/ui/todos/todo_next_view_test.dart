import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/ui/todos/models/todo_settings.dart';
import 'package:node_diary/ui/todos/models/todo_view.dart';
import 'package:node_diary/ui/todos/viewmodels/todo_groups.dart';
import 'package:node_diary/ui/todos/viewmodels/todo_list_entries.dart';
import 'package:node_diary/ui/todos/widgets/todo_tile_meta.dart';

/// “接下来”视图：按截止的紧急程度分组、显示时机（[TodoLead]）、默认折叠的
/// 组、默认视图的迁移。2026-12-10 是周四。
final DateTime _today = DateTime(2026, 12, 10);
var _nextId = 0;

final String _weekly = encodeTodoRepeat(
  TodoRepeatRule(
    frequency: TodoRepeatFrequency.weekly,
    anchor: DateTime(2026, 12, 7),
  ),
)!;

TodoRow _todo(
  String title, {
  String? due,
  String? repeat,
  String metadata = '{}',
  DateTime? completedAt,
}) {
  final id = _nextId++;
  final created = DateTime(2026, 12, 1, 0, id);
  return TodoRow(
    id: id,
    todoId: 'todo-$id',
    title: title,
    note: '',
    priority: 0,
    dueDate: due,
    repeat: repeat,
    reminders: '[]',
    steps: '[]',
    completedAt: completedAt,
    sortOrder: 0,
    metadata: metadata,
    createdAt: created,
    updatedAt: created,
  );
}

List<String> _titles(TodoGroup group) =>
    group.rows.map((TodoRow row) => row.title).toList();

List<TodoGroup> _next(
  List<TodoRow> open, {
  List<TodoRow> completed = const <TodoRow>[],
  TodoLead repeatLead = TodoLead.dueDay,
}) => buildTodoGroups(
  view: TodoView.next,
  open: open,
  completed: completed,
  listOrder: const <String>[],
  sort: TodoSortMode.priority,
  today: _today,
  showCompleted: true,
  repeatLead: repeatLead,
);

void main() {
  group('grouping', () {
    test('sorts open todos by urgency, undated last', () {
      final result = _next(
        <TodoRow>[
          _todo('later', due: '2026-12-25'),
          _todo('no date'),
          _todo('in a week', due: '2026-12-17'),
          _todo('monday', due: '2026-12-14'),
          _todo('tomorrow', due: '2026-12-11'),
          _todo('today', due: '2026-12-10'),
          _todo('overdue', due: '2026-12-01'),
        ],
        completed: <TodoRow>[
          _todo(
            'done today',
            due: '2026-12-10',
            completedAt: DateTime(2026, 12, 10, 9),
          ),
          _todo(
            'done yesterday',
            due: '2026-12-09',
            completedAt: DateTime(2026, 12, 9, 9),
          ),
        ],
      );
      expect(result.map((TodoGroup g) => g.kind), <TodoGroupKind>[
        TodoGroupKind.overdue,
        TodoGroupKind.today,
        TodoGroupKind.tomorrow,
        TodoGroupKind.soon,
        TodoGroupKind.later,
        TodoGroupKind.noDate,
        TodoGroupKind.completedToday,
      ]);
      expect(_titles(result[3]), <String>['monday', 'in a week']);
      expect(_titles(result[4]), <String>['later']);
      expect(_titles(result[6]), <String>['done today']);
    });

    test('a todo due next monday shows up right away', () {
      // 用户的原话：下周一之前要做完的事，今天就该看得见。
      final result = _next(<TodoRow>[_todo('季度报告', due: '2026-12-14')]);
      expect(result.single.kind, TodoGroupKind.soon);
    });

    test('recurring todos wait until their show date by default', () {
      final result = _next(<TodoRow>[
        _todo('weekly review', due: '2026-12-14', repeat: _weekly),
        _todo('due today', due: '2026-12-10', repeat: _weekly),
      ]);
      expect(result.map((TodoGroup g) => g.kind), <TodoGroupKind>[
        TodoGroupKind.today,
        TodoGroupKind.waiting,
      ]);
      final waiting = result.last;
      expect(_titles(waiting), <String>['weekly review']);
      expect(waiting.showsFrom.values.single, DateTime(2026, 12, 14));
    });

    test('the repeat default in settings moves recurring todos', () {
      final result = _next(<TodoRow>[
        _todo('weekly review', due: '2026-12-14', repeat: _weekly),
      ], repeatLead: TodoLead.immediate);
      expect(result.single.kind, TodoGroupKind.soon);
    });

    test('a todo with its own lead waits until that many days before', () {
      String lead(Object value) => '{"lead":$value}';
      final result = _next(<TodoRow>[
        _todo('trip', due: '2027-01-20', metadata: lead(7)),
        _todo('rent', due: '2026-12-31', metadata: lead(3)),
        _todo('call', due: '2026-12-13', metadata: lead(3)),
        _todo(
          'weekly',
          due: '2026-12-14',
          repeat: _weekly,
          metadata: '{"lead":"now"}',
        ),
      ]);
      expect(result.map((TodoGroup g) => g.kind), <TodoGroupKind>[
        TodoGroupKind.soon,
        TodoGroupKind.waiting,
      ]);
      expect(_titles(result[0]), <String>['call', 'weekly']);
      final waiting = result[1];
      expect(_titles(waiting), <String>['rent', 'trip'], reason: '按显示日排');
      expect(
        waiting.showsFrom[waiting.rows.first.todoId],
        DateTime(2026, 12, 28),
      );
      expect(
        waiting.showsFrom[waiting.rows.last.todoId],
        DateTime(2027, 1, 13),
      );
    });

    test('counts leave out what is still waiting', () {
      final counts = todoSmartViewCounts(<TodoRow>[
        _todo('soon', due: '2026-12-14'),
        _todo('no date'),
        _todo('weekly', due: '2026-12-14', repeat: _weekly),
      ], _today);
      expect(counts[TodoSmartView.next], 2);
      expect(counts[TodoSmartView.all], 3);
    });
  });

  group('folding', () {
    test('no-date and waiting groups start folded', () {
      final groups = _next(<TodoRow>[
        _todo('today', due: '2026-12-10'),
        _todo('no date'),
        _todo('weekly', due: '2026-12-14', repeat: _weekly),
      ]);
      List<String> rows(Set<String> toggled) => <String>[
        for (final entry in buildTodoListEntries(groups, collapsed: toggled))
          if (entry is TodoRowEntry) entry.row.title,
      ];
      expect(rows(const <String>{}), <String>['today']);
      final noDate = groups.firstWhere(
        (TodoGroup g) => g.kind == TodoGroupKind.noDate,
      );
      expect(rows(<String>{noDate.key}), <String>['today', 'no date']);
      expect(isTodoGroupCollapsed(noDate, const <String>{}), isTrue);
      expect(isTodoGroupCollapsed(groups.first, const <String>{}), isFalse);
      expect(
        isTodoGroupCollapsed(groups.first, <String>{groups.first.key}),
        isTrue,
      );
    });
  });

  group('lead', () {
    test('reads and writes metadata values, ignoring junk', () {
      expect(TodoLead.fromJson('now'), TodoLead.immediate);
      expect(TodoLead.fromJson(3), const TodoLead.daysBefore(3));
      expect(TodoLead.fromJson(-1), isNull);
      expect(TodoLead.fromJson(400), isNull);
      expect(TodoLead.fromJson('3'), isNull);
      expect(TodoLead.immediate.toJson(), 'now');
      expect(TodoLead.dueDay.toJson(), 0);
      expect(TodoLead.ofMetadataText('{"tags":["a"]}'), isNull);
      expect(
        TodoLead.ofMetadataText('{"lead":7}'),
        const TodoLead.daysBefore(7),
      );
    });

    test('counts back across month and year ends', () {
      expect(
        TodoLead.showsFrom(DateTime(2027, 1, 2), const TodoLead.daysBefore(3)),
        DateTime(2026, 12, 30),
      );
      expect(
        TodoLead.showsFrom(DateTime(2027, 1, 2), TodoLead.immediate),
        isNull,
      );
    });

    test('days left counts calendar days', () {
      expect(todoDaysBetween(_today, DateTime(2026, 12, 14)), 4);
      expect(todoDaysBetween(DateTime(2027, 3, 27), DateTime(2027, 3, 29)), 2);
      expect(todoDaysBetween(_today, null), isNull);
    });
  });

  group('settings', () {
    TodoSettings decode(String raw) => TodoSettings.decode(raw);

    test('up next is the default view', () {
      expect(TodoSettings.defaults.defaultView, TodoView.next);
      expect(kTodoSmartViews.first, TodoSmartView.next);
      expect(TodoView.parse('next'), TodoView.next);
    });

    test('an old implicit today moves to up next, real choices stay', () {
      // 旧版本随其他字段顺带写出的“今天”当作没选。
      expect(
        decode('{"showCompleted":false,"defaultView":"today"}').defaultView,
        TodoView.next,
      );
      expect(decode('{"defaultView":"planned"}').defaultViewKey, 'planned');
      expect(decode('{"defaultView":"list:work"}').defaultViewKey, 'list:work');
      // 新字段里的“今天”是新版本里选的，记住它，也优先于旧字段。
      expect(
        decode('{"startView":"today","defaultView":"all"}').defaultView,
        TodoView.today,
      );
      final today = TodoSettings.defaults.copyWith(defaultViewKey: 'today');
      expect(today.encode(), contains('"startView":"today"'));
      expect(today.encode(), isNot(contains('defaultView')));
      expect(decode(today.encode()!).defaultView, TodoView.today);
    });

    test('the recurring lead round-trips and is left out at its default', () {
      final custom = TodoSettings.defaults.copyWith(
        repeatLead: const TodoLead.daysBefore(1),
      );
      expect(decode(custom.encode()!).repeatLead, const TodoLead.daysBefore(1));
      expect(
        TodoSettings.defaults.copyWith(snoozeMinutes: 30).encode(),
        isNot(contains('repeatLead')),
      );
      expect(decode('{"repeatLead":"soon"}').repeatLead, TodoLead.dueDay);
    });
  });
}
