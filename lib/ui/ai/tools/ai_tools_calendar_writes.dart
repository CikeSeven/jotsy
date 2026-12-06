// 日历类的写工具：纪念日与这天的心情（待办见 `ai_tools_todo_writes.dart`，
// 打卡见 `ai_tools_habit_writes.dart`，留言见 `ai_tools_comments.dart`）。

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../../../core/services/ai/agent/ai_tool_schema.dart';
import '../../../core/services/app_service.dart';
import '../../../l10n/app_localizations.dart';
import '../../anniversaries/controllers/anniversary_edit_controller.dart';
import '../../anniversaries/models/anniversary_draft.dart';
import '../models/ai_tool_subject.dart';
import 'ai_tool.dart';

AnniversaryRecurrence _parseRecurrence(String raw) => switch (raw) {
  'yearly' => AnniversaryRecurrence.solarYearly,
  'lunar_yearly' => AnniversaryRecurrence.lunarYearly,
  _ => AnniversaryRecurrence.once,
};

Future<Anniversary> _findAnniversary(AiToolContext context, String id) async {
  final row = await context.database.watchAnniversary(id).first;
  if (row == null) throw AiToolFailure('No anniversary with id $id.');
  return row;
}

class CreateAnniversaryTool extends AiTool {
  const CreateAnniversaryTool();

  @override
  String get name => 'create_anniversary';

  @override
  AiToolGroup get group => AiToolGroup.calendar;

  @override
  AiToolEffect get effect => AiToolEffect.write;

  @override
  String get description =>
      'Add an anniversary or countdown day. `repeat`: once (count down to / '
      'up from the date), yearly, or lunar_yearly (Chinese lunar calendar; '
      'give the solar date of one occurrence and the lunar day is derived '
      'from it).';

  @override
  AiObjectSchema get schema => const AiObjectSchema(
    properties: <String, AiSchema>{
      'title': AiStringSchema(maxLength: 100),
      'date': AiDateSchema(),
      'repeat': AiStringSchema(
        enumValues: <String>['once', 'yearly', 'lunar_yearly'],
      ),
      'note': AiStringSchema(),
    },
    required: <String>['title', 'date', 'repeat'],
  );

  @override
  bool isAvailable(AiToolEnv env) => env.features.anniversariesEnabled;

  @override
  String label(AppLocalizations l10n, Map<String, Object?> args) =>
      l10n.aiToolCreateAnniversary('${args['title'] ?? ''}');

  @override
  Future<AiToolOutcome> run(
    AiToolContext context,
    Map<String, Object?> args,
  ) async {
    final result = await AnniversaryEditController(context.database).save(
      AnniversaryDraft(
        title: (args['title']! as String).trim(),
        date: args['date']! as DateTime,
        recurrence: _parseRecurrence(args['repeat']! as String),
        note: (args['note'] as String?)?.trim() ?? '',
      ),
    );
    final id = (result as AnniversaryCreated).anniversaryId;
    return AiToolOutcome(
      data: <String, Object?>{'ok': true, 'id': id},
      summary: context.l10n.aiToolDone,
      subjects: [
        AiToolSubject.anniversary(
          id,
          (args['title']! as String).trim(),
          date: args['date']! as DateTime,
        ),
      ],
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
        .deleteAnniversary(data['id']! as String);
  }
}

class UpdateAnniversaryTool extends AiTool {
  const UpdateAnniversaryTool();

  @override
  String get name => 'update_anniversary';

  @override
  AiToolGroup get group => AiToolGroup.calendar;

  @override
  AiToolEffect get effect => AiToolEffect.write;

  @override
  String get description =>
      'Edit an existing anniversary (by id): change its title, date, repeat '
      'rule (once, yearly, lunar_yearly), note ("" clears it) or pinned '
      'state. Pass only fields that change.';

  @override
  AiObjectSchema get schema => const AiObjectSchema(
    properties: <String, AiSchema>{
      'id': AiStringSchema(),
      'title': AiStringSchema(maxLength: 100),
      'date': AiDateSchema(),
      'repeat': AiStringSchema(
        enumValues: <String>['once', 'yearly', 'lunar_yearly'],
      ),
      'note': AiStringSchema(allowEmpty: true),
      'pinned': AiBooleanSchema(),
    },
    required: <String>['id'],
  );

  @override
  bool isAvailable(AiToolEnv env) => env.features.anniversariesEnabled;

  @override
  String label(AppLocalizations l10n, Map<String, Object?> args) =>
      l10n.aiToolUpdateAnniversary;

  @override
  Future<AiToolOutcome> run(
    AiToolContext context,
    Map<String, Object?> args,
  ) async {
    final row = await _findAnniversary(context, args['id']! as String);
    final hasChange =
        args.containsKey('title') ||
        args.containsKey('date') ||
        args.containsKey('repeat') ||
        args.containsKey('note') ||
        args.containsKey('pinned');
    if (!hasChange) throw const AiToolFailure('Nothing to change.');
    final baseDate = parseAnniversaryDate(row.baseDate) ?? context.today;
    final currentRecurrence = AnniversaryRecurrence.parse(row.recurrence);
    final nextTitle = (args['title'] as String?)?.trim() ?? row.title;
    final nextDate = args['date'] as DateTime? ?? baseDate;
    final nextRecurrence = args['repeat'] is String
        ? _parseRecurrence(args['repeat']! as String)
        : currentRecurrence;
    final nextNote = args.containsKey('note')
        ? (args['note']! as String).trim()
        : row.note;
    final nextPinned = args['pinned'] as bool? ?? row.isPinned;
    await AnniversaryEditController(context.database).save(
      AnniversaryDraft(
        title: nextTitle,
        date: nextDate,
        recurrence: nextRecurrence,
        note: nextNote,
        linkedDiaryId: row.linkedDiaryId,
        isPinned: nextPinned,
      ),
      editing: row,
    );
    return AiToolOutcome(
      data: const <String, Object?>{'ok': true},
      summary: context.l10n.aiToolDone,
      subjects: [
        AiToolSubject.anniversary(row.anniversaryId, nextTitle, date: nextDate),
      ],
      undo: <String, Object?>{'row': row.toJson()},
    );
  }

  @override
  Future<void> undo(
    ProviderContainer container,
    Map<String, Object?> data, {
    bool force = false,
  }) => container
      .read(appDatabaseProvider)
      .restoreAnniversary(
        Anniversary.fromJson((data['row']! as Map).cast<String, dynamic>()),
      );
}

class DeleteAnniversaryTool extends AiTool {
  const DeleteAnniversaryTool();

  @override
  String get name => 'delete_anniversary';

  @override
  AiToolGroup get group => AiToolGroup.calendar;

  @override
  AiToolEffect get effect => AiToolEffect.destructive;

  @override
  String get description =>
      'Delete an anniversary (by id). The user confirms first.';

  @override
  AiObjectSchema get schema => const AiObjectSchema(
    properties: <String, AiSchema>{'id': AiStringSchema()},
    required: <String>['id'],
  );

  @override
  bool isAvailable(AiToolEnv env) => env.features.anniversariesEnabled;

  @override
  String label(AppLocalizations l10n, Map<String, Object?> args) =>
      l10n.aiToolDeleteAnniversary;

  @override
  Future<AiToolPreview?> preview(
    AiToolContext context,
    Map<String, Object?> args,
  ) async {
    final row = await _findAnniversary(context, args['id']! as String);
    return AiToolPreview(
      title: label(context.l10n, args),
      lines: ['${row.title}  ${row.baseDate}'],
    );
  }

  @override
  Future<AiToolOutcome> run(
    AiToolContext context,
    Map<String, Object?> args,
  ) async {
    final row = await _findAnniversary(context, args['id']! as String);
    await context.database.deleteAnniversary(row.anniversaryId);
    return AiToolOutcome(
      data: const <String, Object?>{'ok': true},
      summary: context.l10n.aiToolDone,
      subjects: [
        AiToolSubject.anniversary(
          row.anniversaryId,
          row.title,
          date: parseAnniversaryDate(row.baseDate),
        ),
      ],
      undo: <String, Object?>{'row': row.toJson()},
    );
  }

  @override
  Future<void> undo(
    ProviderContainer container,
    Map<String, Object?> data, {
    bool force = false,
  }) => container
      .read(appDatabaseProvider)
      .restoreAnniversary(
        Anniversary.fromJson((data['row']! as Map).cast<String, dynamic>()),
      );
}

class SetDayMoodTool extends AiTool {
  const SetDayMoodTool();

  @override
  String get name => 'set_day_mood';

  @override
  AiToolGroup get group => AiToolGroup.calendar;

  @override
  AiToolEffect get effect => AiToolEffect.write;

  @override
  String get description =>
      "Set (or clear) the calendar's mood for a whole day: awful, bad, meh, "
      "good or great. This is separate from an entry's mood emoji.";

  @override
  AiObjectSchema get schema => const AiObjectSchema(
    properties: <String, AiSchema>{
      'date': AiDateSchema(),
      'mood': AiStringSchema(
        enumValues: <String>['awful', 'bad', 'meh', 'good', 'great', 'clear'],
      ),
    },
    required: <String>['date', 'mood'],
  );

  @override
  bool isAvailable(AiToolEnv env) => env.features.calendar;

  @override
  String label(AppLocalizations l10n, Map<String, Object?> args) =>
      l10n.aiToolSetDayMood('${args['date'] ?? ''}');

  @override
  Future<AiToolOutcome> run(
    AiToolContext context,
    Map<String, Object?> args,
  ) async {
    final database = context.database;
    final day = args['date']! as DateTime;
    final key = formatAnniversaryDate(day);
    final previous = (await database.watchDayMoods().first)
        .where((row) => row.day == key)
        .firstOrNull;
    final mood = args['mood']! as String;
    if (mood == 'clear') {
      await database.clearDayMood(day);
    } else {
      await database.setDayMood(day, DayMood.values.byName(mood));
    }
    return AiToolOutcome(
      data: const <String, Object?>{'ok': true},
      summary: context.l10n.aiToolDone,
      subjects: [AiToolSubject.day(day)],
      undo: <String, Object?>{
        'day': key,
        if (previous != null) 'previous': previous.toJson(),
      },
    );
  }

  @override
  Future<void> undo(
    ProviderContainer container,
    Map<String, Object?> data, {
    bool force = false,
  }) async {
    final database = container.read(appDatabaseProvider);
    final previous = data['previous'];
    if (previous is Map) {
      await database.restoreDayMood(
        DayMoodRow.fromJson(previous.cast<String, dynamic>()),
      );
    } else {
      await database.clearDayMood(
        parseAnniversaryDate(data['day']! as String)!,
      );
    }
  }
}
