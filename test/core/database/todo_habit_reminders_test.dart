import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/todo_habits.dart';

void main() {
  test(
    'default habit omits reminders and uses the default interval window',
    () {
      final habit = TodoHabit.decode('{"kind":"amount","goal":100}')!;
      expect(habit.hasReminders, isFalse);
      expect(habit.reminders, const TodoHabitReminders.none());
      expect(habit.toJson().containsKey('reminders'), isFalse);
      expect(habit.reminders.startMinute, 540);
      expect(habit.reminders.endMinute, 1260);
      expect(habit.reminders.intervalMinutes, 120);
    },
  );

  test(
    'reminders round trip and preserve unknown top-level and nested keys',
    () {
      final habit = TodoHabit.decode('''
      {"kind":"amount","goal":100,"future":{"x":1},"reminders":{
        "times":[1260,660],"intervalEnabled":true,"intervalMinutes":90,
        "startMinute":600,"endMinute":1200,"futureWindow":[1,2]
      }}
    ''')!;
      final copy = habit.copyWith(goal: 200);
      final restored = TodoHabit.decode(copy.encode())!;
      expect(restored, copy);
      expect(restored.hashCode, copy.hashCode);
      expect(copy.reminders.fixedMinutes, [660, 1260]);
      expect(copy.reminders.intervalMinutes, 90);
      expect(copy.reminders.startMinute, 600);
      expect(copy.reminders.endMinute, 1200);
      expect(copy.intervalRemindersEnabled, isTrue);
      final edited = copy.copyWith(
        reminders: copy.reminders.copyWith(intervalEnabled: false),
      );
      final raw = jsonDecode(edited.encode()) as Map;
      expect(raw['future'], {'x': 1});
      expect(raw['reminders']['futureWindow'], [1, 2]);
      expect(raw['reminders'].containsKey('intervalEnabled'), isFalse);
      expect(edited, isNot(copy));
    },
  );

  test(
    'bad fields fall back independently and fixed times keep the first three',
    () {
      final reminders = TodoHabitReminders.fromJson({
        'times': [300, '900', 1440, 100, -1, 300, 200, 400],
        'intervalEnabled': 'true',
        'intervalMinutes': 30,
        'startMinute': -1,
        'endMinute': 1000,
      });
      expect(reminders.fixedMinutes, [100, 200, 300]);
      expect(reminders.intervalEnabled, isFalse);
      expect(reminders.intervalMinutes, 120);
      expect(reminders.startMinute, 540);
      expect(reminders.endMinute, 1000);
      final inverted = TodoHabitReminders.fromJson({
        'intervalEnabled': true,
        'startMinute': 1000,
        'endMinute': 600,
      });
      expect(inverted.toJson(), {'intervalEnabled': true});
      expect(TodoHabitReminders.fromJson([]), const TodoHabitReminders.none());
    },
  );
}
