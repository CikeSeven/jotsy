import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/ui/todos/models/todo_settings.dart';

void main() {
  test('default milestone preferences are omitted from todo settings', () {
    expect(TodoMilestoneSettings.defaults.toJson(), isEmpty);
    expect(TodoMilestoneSettings.fromJson(null).popup, isTrue);
    expect(TodoMilestoneSettings.fromJson('invalid').celebrated, isEmpty);
    expect(TodoSettings.defaults.encode(), isNull);

    const customized = TodoSettings(showCompleted: false);
    expect(jsonDecode(customized.encode()!), isNot(contains('milestones')));
    expect(
      TodoSettings.decode(customized.encode()).milestones,
      TodoMilestoneSettings.defaults,
    );
  });

  test('popup and celebrated ids round-trip with only non-default fields', () {
    const prefs = TodoMilestoneSettings(
      popup: false,
      celebrated: {'streak7', 'firstGoal'},
    );
    expect(prefs.toJson(), {
      'popup': false,
      'celebrated': ['firstGoal', 'streak7'],
    });
    final decoded = TodoMilestoneSettings.fromJson(prefs.toJson());
    expect(decoded, prefs);
    expect(decoded.hashCode, prefs.hashCode);
    expect(prefs.copyWith(popup: true).toJson(), {
      'celebrated': ['firstGoal', 'streak7'],
    });
    expect(prefs.copyWith(celebrated: {}).toJson(), {'popup': false});
  });

  test(
    'invalid fields fall back independently and invalid ids are dropped',
    () {
      final mixed = TodoMilestoneSettings.fromJson({
        'popup': 'false',
        'celebrated': [
          'firstGoal',
          7,
          null,
          '',
          'firstGoal',
          'futureMilestone',
        ],
      });
      expect(mixed.popup, isTrue);
      expect(mixed.celebrated, {'firstGoal', 'futureMilestone'});

      final invalidList = TodoMilestoneSettings.fromJson({
        'popup': false,
        'celebrated': 'firstGoal',
      });
      expect(invalidList.popup, isFalse);
      expect(invalidList.celebrated, isEmpty);
    },
  );

  test(
    'todo settings round-trip, copy and compare the milestone preferences',
    () {
      const otherPrefs = TodoSettings(showCompleted: false);
      const milestones = TodoMilestoneSettings(
        popup: false,
        celebrated: {'firstGoal'},
      );
      final settings = otherPrefs.copyWith(milestones: milestones);
      expect(
        jsonDecode(settings.encode()!),
        containsPair('milestones', {
          'popup': false,
          'celebrated': ['firstGoal'],
        }),
      );
      final decoded = TodoSettings.decode(settings.encode());
      expect(decoded, settings);
      expect(decoded.hashCode, settings.hashCode);
      expect(settings, isNot(otherPrefs));
      expect(settings.copyWith(sort: TodoSortMode.due).milestones, milestones);
      expect(
        settings.copyWith(milestones: TodoMilestoneSettings.defaults),
        otherPrefs,
      );
    },
  );
}
