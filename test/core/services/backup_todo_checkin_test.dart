import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/services/backup_import_models.dart';
import 'package:node_diary/core/services/data_archive_service.dart';

import '../../support/backup_test_fixture.dart';

/// 打卡与打卡记录随完整备份导出与覆盖恢复；合并按业务 id 取并集；所属打卡
/// 不在的记录丢掉；坏日期的记录让整份备份被拒。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late BackupTestFixture fixture;
  late String habitId;
  late String checkinId;
  setUp(() async {
    fixture = await BackupTestFixture.create();
    await fixture.seedCurrentData();
    habitId = await fixture.database.createTodoHabit(
      TodoHabitInput(
        title: '喝水',
        habit: TodoHabit(kind: TodoHabitKind.amount, goal: 2000, unit: 'ml'),
      ),
    );
    checkinId = (await fixture.database.addTodoCheckin(
      TodoCheckinInput(todoId: habitId, day: DateTime(2026, 12, 4), value: 250),
    ))!;
  });
  tearDown(() => fixture.dispose());

  Future<List<TodoCheckinRow>> checkins() =>
      fixture.database.select(fixture.database.todoCheckins).get();

  Future<void> importWith(
    Map<String, Object?> payload,
    BackupImportMode mode,
  ) async {
    final zip = await fixture.writeZip(payload);
    await DataArchiveService.importFromZip(
      database: fixture.database,
      settingsService: fixture.settings,
      zipPath: zip.path,
      mode: mode,
    );
  }

  test('a full backup restores the habit and its check-ins', () async {
    final original = await checkins();
    final payload = await fixture.capturePayload();
    expect((payload['database'] as Map)['todoCheckins'], hasLength(1));
    await fixture.database.deleteTodoHabit(habitId);
    await importWith(payload, BackupImportMode.replaceAll);
    expect(await checkins(), original);
    final habit = (await fixture.database.getTodoHabits()).single;
    expect(TodoHabit.decode(habit.habit)!.unit, 'ml');
  });

  test('an old backup without the table clears them', () async {
    await importWith(fixture.emptyPayload(), BackupImportMode.replaceAll);
    expect(await checkins(), isEmpty);
  });

  test('merging unions check-ins and drops ones without a habit', () async {
    final payload = await fixture.capturePayload();
    final tables = payload['database'] as Map;
    final row = Map<String, Object?>.from(
      (tables['todoCheckins'] as List).single as Map,
    );
    tables['todoCheckins'] = <Object?>[
      row,
      <String, Object?>{...row, 'id': 99, 'checkinId': 'other', 'value': 500.0},
      <String, Object?>{
        ...row,
        'id': 100,
        'checkinId': 'orphan',
        'todoId': 'gone',
      },
    ];
    for (final mode in <BackupImportMode>[
      BackupImportMode.merge,
      BackupImportMode.mergeOverwrite,
    ]) {
      await importWith(payload, mode);
      final rows = await checkins();
      expect(rows.map((r) => r.checkinId).toSet(), <String>{
        checkinId,
        'other',
      });
      expect(rows.firstWhere((r) => r.checkinId == 'other').id, isNot(99));
    }
  });

  test('a check-in with a bad day rejects the backup', () async {
    final payload = await fixture.capturePayload();
    final tables = payload['database'] as Map;
    final row = Map<String, Object?>.from(
      (tables['todoCheckins'] as List).single as Map,
    );
    tables['todoCheckins'] = <Object?>[
      <String, Object?>{...row, 'day': '2026-13-40'},
    ];
    await expectLater(
      importWith(payload, BackupImportMode.replaceAll),
      throwsA(anything),
    );
    expect(await checkins(), hasLength(1), reason: '失败时本机数据不动');
  });
}
