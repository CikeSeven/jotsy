import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/app_database.dart';

/// 待办的显示时机：只读改 `metadata.lead`、回到默认时去掉这个键、值相同时
/// 不写，新建时随输入写入。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;
  setUp(() => db = AppDatabase.forTesting(NativeDatabase.memory()));
  tearDown(() => db.close());

  Future<TodoRow> rowOf(String id) async => (await db.getTodo(id))!;

  test('setting the lead keeps the other metadata keys', () async {
    final id = await db.createTodo(
      TodoInput(
        title: '交报告',
        dueDate: DateTime(2026, 12, 14),
        sourceDiaryId: 'diary-1',
        tags: const <String>['工作'],
      ),
    );
    await db.setTodoLead(id, const TodoLead.daysBefore(3));
    var metadata = decodeTodoMetadata((await rowOf(id)).metadata);
    expect(metadata['lead'], 3);
    expect(metadata['tags'], <String>['工作']);
    expect(metadata['sourceDiaryId'], 'diary-1');

    await db.setTodoLead(id, null);
    metadata = decodeTodoMetadata((await rowOf(id)).metadata);
    expect(metadata.containsKey('lead'), isFalse);
    expect(metadata['tags'], <String>['工作']);
  });

  test('an unchanged lead is not written', () async {
    final id = await db.createTodo(
      TodoInput(
        title: '交房租',
        dueDate: DateTime(2026, 12, 31),
        lead: TodoLead.immediate,
      ),
    );
    final before = await rowOf(id);
    expect(TodoLead.ofMetadataText(before.metadata), TodoLead.immediate);
    await db.setTodoLead(id, TodoLead.immediate);
    expect((await rowOf(id)).updatedAt, before.updatedAt);
  });

  test('a missing todo is left alone', () async {
    await db.setTodoLead('nope', TodoLead.dueDay);
    expect(await db.getTodo('nope'), isNull);
  });
}
