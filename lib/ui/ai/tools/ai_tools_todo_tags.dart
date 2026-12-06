// 待办标签的读写工具（与日记标签互不相通）：列出、改名 / 合并、删除。

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../../../core/services/ai/agent/ai_tool_schema.dart';
import '../../../core/services/app_service.dart';
import '../../../l10n/app_localizations.dart';
import 'ai_tool.dart';
import 'ai_tool_todo_parts.dart';

class ListTodoTagsTool extends AiTool {
  const ListTodoTagsTool();

  @override
  String get name => 'list_todo_tags';

  @override
  AiToolGroup get group => AiToolGroup.calendar;

  @override
  AiToolEffect get effect => AiToolEffect.read;

  @override
  String get description =>
      'List all to-do tags with open and total to-do counts (separate from '
      'diary tags).';

  @override
  AiObjectSchema get schema =>
      const AiObjectSchema(properties: <String, AiSchema>{});

  @override
  bool isAvailable(AiToolEnv env) => env.features.todos;

  @override
  String label(AppLocalizations l10n, Map<String, Object?> args) =>
      l10n.aiToolListTodoTags;

  @override
  Future<AiToolOutcome> run(
    AiToolContext context,
    Map<String, Object?> args,
  ) async {
    final usages = await context.database.watchTodoTags().first;
    return AiToolOutcome(
      data: <String, Object?>{
        'tags': [
          for (final u in usages)
            <String, Object?>{
              'name': u.name,
              'open': u.openCount,
              'total': u.totalCount,
            },
        ],
      },
      summary: context.l10n.aiToolTagCount(usages.length),
    );
  }
}

class RenameTodoTagTool extends AiTool {
  const RenameTodoTagTool();

  @override
  String get name => 'rename_todo_tag';

  @override
  AiToolGroup get group => AiToolGroup.calendar;

  @override
  AiToolEffect get effect => AiToolEffect.write;

  @override
  String get description =>
      'Rename a to-do tag across all to-dos (if `to` already exists, merges '
      'them). Separate from diary tags.';

  @override
  AiObjectSchema get schema => const AiObjectSchema(
    properties: <String, AiSchema>{
      'from': AiStringSchema(maxLength: TodoTags.maxLength),
      'to': AiStringSchema(maxLength: TodoTags.maxLength),
    },
    required: <String>['from', 'to'],
  );

  @override
  bool isAvailable(AiToolEnv env) => env.features.todos;

  @override
  String label(AppLocalizations l10n, Map<String, Object?> args) =>
      l10n.aiToolRenameTodoTag('${args['from'] ?? ''}', '${args['to'] ?? ''}');

  @override
  Future<AiToolOutcome> run(
    AiToolContext context,
    Map<String, Object?> args,
  ) async {
    final from = TodoTags.normalize(args['from']! as String);
    final to = TodoTags.normalize(args['to']! as String);
    if (from == null || to == null) {
      throw const AiToolFailure('Tag name cannot be empty.');
    }
    final usages = await context.database.watchTodoTags().first;
    final exists = usages.any((u) => TodoTags.same(u.name, from));
    if (!exists) {
      throw AiToolFailure(
        'No to-do tag named "$from". Call list_todo_tags to see existing tags.',
      );
    }
    final before = await context.database.renameTodoTag(from, to);
    if (before.isEmpty) {
      throw const AiToolFailure('Nothing changed.');
    }
    return AiToolOutcome(
      data: <String, Object?>{'ok': true, 'todos_updated': before.length},
      summary: context.l10n.aiToolDone,
      subjects: [for (final row in before) aiTodoSubject(row)],
      undo: <String, Object?>{
        'before': [for (final row in before) row.toJson()],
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
      .restoreTodoFields(aiTodoRows(data['before']), TodoBatchField.tags);
}

class DeleteTodoTagTool extends AiTool {
  const DeleteTodoTagTool();

  @override
  String get name => 'delete_todo_tag';

  @override
  AiToolGroup get group => AiToolGroup.calendar;

  @override
  AiToolEffect get effect => AiToolEffect.destructive;

  @override
  String get description =>
      'Remove a to-do tag from all to-dos (the to-dos themselves are kept). '
      'The user confirms first. Separate from diary tags.';

  @override
  AiObjectSchema get schema => const AiObjectSchema(
    properties: <String, AiSchema>{
      'name': AiStringSchema(maxLength: TodoTags.maxLength),
    },
    required: <String>['name'],
  );

  @override
  bool isAvailable(AiToolEnv env) => env.features.todos;

  @override
  String label(AppLocalizations l10n, Map<String, Object?> args) =>
      l10n.aiToolDeleteTodoTag('${args['name'] ?? ''}');

  Future<TodoTagUsage> _find(AiToolContext context, String raw) async {
    final name = TodoTags.normalize(raw);
    if (name == null) throw const AiToolFailure('Tag name cannot be empty.');
    final usages = await context.database.watchTodoTags().first;
    final found = usages.where((u) => TodoTags.same(u.name, name)).firstOrNull;
    if (found == null) {
      throw AiToolFailure(
        'No to-do tag named "$name". Call list_todo_tags to see existing tags.',
      );
    }
    return found;
  }

  @override
  Future<AiToolPreview?> preview(
    AiToolContext context,
    Map<String, Object?> args,
  ) async {
    final usage = await _find(context, args['name']! as String);
    return AiToolPreview(
      title: label(context.l10n, args),
      lines: [context.l10n.aiToolTodoCount(usage.totalCount)],
    );
  }

  @override
  Future<AiToolOutcome> run(
    AiToolContext context,
    Map<String, Object?> args,
  ) async {
    final usage = await _find(context, args['name']! as String);
    final before = await context.database.deleteTodoTag(usage.name);
    if (before.isEmpty) {
      throw AiToolFailure('No to-do tag named "${usage.name}".');
    }
    return AiToolOutcome(
      data: <String, Object?>{'ok': true, 'todos_updated': before.length},
      summary: context.l10n.aiToolDone,
      subjects: [for (final row in before) aiTodoSubject(row)],
      undo: <String, Object?>{
        'before': [for (final row in before) row.toJson()],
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
      .restoreTodoFields(aiTodoRows(data['before']), TodoBatchField.tags);
}
