// 待办清单分区的写工具：新增 / 重命名 / 排序分区、删除分区（可选连同待办删除）。

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../../../core/services/ai/agent/ai_tool_schema.dart';
import '../../../core/services/app_service.dart';
import '../../../l10n/app_localizations.dart';
import '../models/ai_tool_subject.dart';
import 'ai_tool.dart';
import 'ai_tool_todo_parts.dart';

Future<TodoListRow> _requireNamedList(AppDatabase database, String name) async {
  final listId = await aiTodoListId(database, name);
  if (listId == null) {
    throw const AiToolFailure(
      'The inbox has no sections; specify a named to-do list.',
    );
  }
  final row = await database.getTodoList(listId);
  if (row == null) throw AiToolFailure('No to-do list named "$name".');
  return row;
}

class EditTodoSectionsTool extends AiTool {
  const EditTodoSectionsTool();

  @override
  String get name => 'edit_todo_sections';

  @override
  AiToolGroup get group => AiToolGroup.calendar;

  @override
  AiToolEffect get effect => AiToolEffect.write;

  @override
  String get description =>
      'Add, rename or reorder sections inside a named to-do list. `add`: list '
      'of new section names; `rename`: [{section (id or name), name}]; '
      '`order`: full list of section ids or names in desired order. Deleting '
      'sections uses delete_todo_section.';

  @override
  AiObjectSchema get schema => const AiObjectSchema(
    properties: <String, AiSchema>{
      'list': AiStringSchema(description: 'Name of the to-do list.'),
      'add': AiArraySchema(
        items: AiStringSchema(maxLength: TodoSections.maxNameLength),
        maxItems: TodoSections.maxPerList,
      ),
      'rename': AiArraySchema(
        maxItems: TodoSections.maxPerList,
        items: AiObjectSchema(
          properties: <String, AiSchema>{
            'section': AiStringSchema(
              description: 'Current section id or name.',
            ),
            'name': AiStringSchema(maxLength: TodoSections.maxNameLength),
          },
          required: <String>['section', 'name'],
        ),
      ),
      'order': AiArraySchema(
        items: AiStringSchema(),
        maxItems: TodoSections.maxPerList,
        description: 'Section ids or names in the desired order.',
      ),
    },
    required: <String>['list'],
  );

  @override
  bool isAvailable(AiToolEnv env) => env.features.todos;

  @override
  String label(AppLocalizations l10n, Map<String, Object?> args) =>
      l10n.aiToolEditTodoSections('${args['list'] ?? ''}');

  @override
  Future<AiToolOutcome> run(
    AiToolContext context,
    Map<String, Object?> args,
  ) async {
    final database = context.database;
    final listRow = await _requireNamedList(database, args['list']! as String);
    final original = TodoSections.ofList(listRow.metadata);
    final toAdd = <String>[
      for (final raw in (args['add'] as List?)?.cast<String>() ?? const [])
        if (TodoSections.normalizeName(raw) case final String name) name,
    ];
    final toRename = (args['rename'] as List?) ?? const [];
    final orderArg = (args['order'] as List?)?.cast<String>();
    if (toAdd.isEmpty && toRename.isEmpty && orderArg == null) {
      throw const AiToolFailure(
        'Give at least one of `add`, `rename` or `order`.',
      );
    }
    if (original.length + toAdd.length > TodoSections.maxPerList) {
      throw const AiToolFailure(
        'A list can have at most ${TodoSections.maxPerList} sections.',
      );
    }

    // 1. 先校验全部 rename（在写库前检查，出错不留半截改动）。
    final renamedById = <String, String>{};
    for (final raw in toRename) {
      final map = (raw as Map).cast<String, Object?>();
      final target = aiResolveTodoSection(listRow, map['section']! as String);
      if (target == null) {
        throw const AiToolFailure('`section` in `rename` cannot be empty.');
      }
      final nextName = TodoSections.normalizeName(map['name']! as String);
      if (nextName == null) {
        throw const AiToolFailure('Section name cannot be empty.');
      }
      renamedById[target.id] = nextName;
    }

    // 2. 先校验 order（不新增的情况下在写库前即可校验完成）。
    List<TodoSection> reorder(List<TodoSection> current, List<String> refs) {
      final byId = <String, TodoSection>{for (final s in current) s.id: s};
      final out = <TodoSection>[];
      final placed = <String>{};
      for (final ref in refs) {
        final trimmed = ref.trim();
        TodoSection? found = byId[trimmed];
        if (found == null) {
          final lower = trimmed.toLowerCase();
          final matches = [
            for (final s in current)
              if (s.name.toLowerCase() == lower && !placed.contains(s.id)) s,
          ];
          if (matches.length == 1) found = matches.single;
        }
        if (found == null || !placed.add(found.id)) {
          throw AiToolFailure(
            'Unknown or duplicate section "$ref" in `order`.',
          );
        }
        out.add(found);
      }
      for (final s in current) {
        if (!placed.contains(s.id)) out.add(s);
      }
      return out;
    }

    if (orderArg != null && toAdd.isEmpty) {
      final preview = <TodoSection>[
        for (final s in original)
          renamedById.containsKey(s.id)
              ? s.copyWith(name: renamedById[s.id])
              : s,
      ];
      reorder(preview, orderArg);
    }

    // 3. 写入：新增走 addTodoSection 拿标准业务 UUID，再一次性写重命名与排序。
    for (final name in toAdd) {
      await database.addTodoSection(listRow.listId, name);
    }
    final refreshed = (await database.getTodoList(listRow.listId))!;
    var next = <TodoSection>[
      for (final s in TodoSections.ofList(refreshed.metadata))
        renamedById.containsKey(s.id) ? s.copyWith(name: renamedById[s.id]) : s,
    ];
    if (orderArg != null) {
      try {
        next = reorder(next, orderArg);
      } on AiToolFailure {
        // 补回原分区再把错误抛回模型，不留半截改动。
        await database.setTodoSections(listRow.listId, original);
        rethrow;
      }
    }
    await database.setTodoSections(listRow.listId, next);
    return AiToolOutcome(
      data: <String, Object?>{
        'ok': true,
        'sections': [
          for (final s in next) <String, Object?>{'id': s.id, 'name': s.name},
        ],
      },
      summary: context.l10n.aiToolDone,
      subjects: [AiToolSubject.todoList(listRow.listId, listRow.name)],
      undo: <String, Object?>{
        'listId': listRow.listId,
        'previous': [for (final s in original) s.toJson()],
      },
    );
  }

  @override
  Future<void> undo(
    ProviderContainer container,
    Map<String, Object?> data, {
    bool force = false,
  }) {
    final listId = data['listId']! as String;
    final previous = <TodoSection>[
      for (final raw in data['previous'] as List? ?? const [])
        if (raw is Map && raw['id'] is String && raw['name'] is String)
          TodoSection(id: raw['id']! as String, name: raw['name']! as String),
    ];
    return container
        .read(appDatabaseProvider)
        .setTodoSections(listId, previous);
  }
}

class DeleteTodoSectionTool extends AiTool {
  const DeleteTodoSectionTool();

  @override
  String get name => 'delete_todo_section';

  @override
  AiToolGroup get group => AiToolGroup.calendar;

  @override
  AiToolEffect get effect => AiToolEffect.destructive;

  @override
  String get description =>
      'Delete a section from a to-do list. By default (`delete_todos: false`), '
      'to-dos inside become unsectioned; set `delete_todos: true` to delete '
      'them too. The user confirms first.';

  @override
  AiObjectSchema get schema => const AiObjectSchema(
    properties: <String, AiSchema>{
      'list': AiStringSchema(description: 'Name of the to-do list.'),
      'section': AiStringSchema(description: 'Section id or name.'),
      'delete_todos': AiBooleanSchema(
        description:
            'True to also delete to-dos in this section (default false).',
      ),
    },
    required: <String>['list', 'section'],
  );

  @override
  bool isAvailable(AiToolEnv env) => env.features.todos;

  @override
  String label(AppLocalizations l10n, Map<String, Object?> args) =>
      l10n.aiToolDeleteTodoSection('${args['section'] ?? ''}');

  Future<(TodoListRow, TodoSection)> _resolve(
    AiToolContext context,
    Map<String, Object?> args,
  ) async {
    final listRow = await _requireNamedList(
      context.database,
      args['list']! as String,
    );
    final section = aiResolveTodoSection(listRow, args['section']! as String);
    if (section == null) {
      throw const AiToolFailure('`section` cannot be empty.');
    }
    return (listRow, section);
  }

  @override
  Future<AiToolPreview?> preview(
    AiToolContext context,
    Map<String, Object?> args,
  ) async {
    final (listRow, section) = await _resolve(context, args);
    final count = await context.database.countTodosInSection(
      listRow.listId,
      section.id,
    );
    return AiToolPreview(
      title: label(context.l10n, args),
      lines: [
        '${listRow.name} · ${section.name}',
        if (count > 0) context.l10n.aiToolTodoCount(count),
      ],
    );
  }

  @override
  Future<AiToolOutcome> run(
    AiToolContext context,
    Map<String, Object?> args,
  ) async {
    final (listRow, section) = await _resolve(context, args);
    final deleteTodos = args['delete_todos'] == true;
    final deletion = await context.database.deleteTodoSection(
      listRow.listId,
      section.id,
      withTodos: deleteTodos,
    );
    if (deletion == null) {
      throw AiToolFailure('Section "${section.name}" no longer exists.');
    }
    return AiToolOutcome(
      data: <String, Object?>{
        'ok': true,
        'affected_todos': deletion.todos.length,
        'deleted_todos': deletion.deletedTodos,
      },
      summary: context.l10n.aiToolDone,
      subjects: [AiToolSubject.todoList(listRow.listId, listRow.name)],
      undo: <String, Object?>{
        'list': deletion.list.toJson(),
        'todos': [for (final t in deletion.todos) t.toJson()],
        'deletedTodos': deletion.deletedTodos,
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
      .restoreTodoSection(
        TodoSectionDeletion(
          list: TodoListRow.fromJson(
            (data['list']! as Map).cast<String, dynamic>(),
          ),
          todos: aiTodoRows(data['todos']),
          deletedTodos: data['deletedTodos'] == true,
        ),
      );
}
