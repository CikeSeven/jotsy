// 日记留言的读写工具：列出留言（单篇或近期）、写留言（支持心情、引用原文、
// 对话附图）、编辑留言与删除留言。
//
// 隐私口径与日记工具完全一致：
// - 单篇查询经 `aiAgentReadDiary`，写 / 改 / 删经 `aiWritableDiary`；
// - 跨日记的近期留言在 `watchRecentDiaryComments`（已排除私密 / 回收站 / 未解封
//   胶囊）基础上，再经 `filterAvailableAiDiaryIds` 叠加 AI 排除的日记本与标签；
// - 心情按 `privacy.sendMood` 决定读取时是否返回；写入时必须是用户的心情选项。

import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../../../core/services/ai/agent/ai_tool_schema.dart';
import '../../../core/services/app_service.dart';
import '../../../l10n/app_localizations.dart';
import '../../../utils/text_truncate.dart';
import '../models/ai_tool_subject.dart';
import 'ai_tool.dart';
import 'ai_tool_diary_images.dart';
import 'ai_tool_writes.dart';
import 'ai_tools_images.dart';

Future<String?> _checkedCommentMood(AiToolContext context, Object? raw) async {
  if (raw is! String || raw.trim().isEmpty) return null;
  final settings = await context.container.read(settingsServiceProvider.future);
  final options = settings.moodOptions;
  final trimmed = raw.trim();
  if (!options.contains(trimmed)) {
    throw AiToolFailure(
      'Mood must be one of the user\'s mood options: ${options.join(' ')}',
    );
  }
  return trimmed;
}

DiaryCommentQuote _quoteFromBody(String bodyText, String rawQuote) {
  final quote = rawQuote.trim();
  if (quote.isEmpty) {
    throw const AiToolFailure('`quote` must not be empty.');
  }
  final index = bodyText.indexOf(quote);
  if (index < 0) {
    throw const AiToolFailure(
      'Quoted text was not found in the diary body. Read the diary first and '
      'quote an exact snippet from it.',
    );
  }
  final prefixStart = math.max(0, index - kDiaryCommentQuoteContextLength);
  final suffixEnd = math.min(
    bodyText.length,
    index + quote.length + kDiaryCommentQuoteContextLength,
  );
  return DiaryCommentQuote(
    text: quote,
    prefix: bodyText.substring(prefixStart, index),
    suffix: bodyText.substring(index + quote.length, suffixEnd),
  );
}

Map<String, Object?> _commentJson(
  DiaryCommentRow row, {
  required bool sendMood,
}) {
  final quote = decodeDiaryCommentQuote(row.quote);
  final images = row.imagePaths;
  return <String, Object?>{
    'id': row.commentId,
    'diary_id': row.diaryId,
    'text': row.content,
    if (sendMood && row.mood != null && row.mood!.isNotEmpty) 'mood': row.mood,
    if (quote != null) 'quote': quote.text,
    if (images.isNotEmpty) 'images': images.length,
    'created_at': aiToolDateTime(row.createdAt),
    if (row.editedAt case final edited?) 'edited_at': aiToolDateTime(edited),
  };
}

class ListCommentsTool extends AiTool {
  const ListCommentsTool();

  @override
  String get name => 'list_comments';

  @override
  AiToolGroup get group => AiToolGroup.diaries;

  @override
  AiToolEffect get effect => AiToolEffect.read;

  @override
  String get description =>
      'List diary comments. With `diary_id` (or reference like D3), returns '
      'that entry\'s comments oldest first; without it, returns recent '
      'comments across allowed entries newest first. Excludes private, '
      'trashed, sealed and AI-excluded entries.';

  @override
  Set<String> get diaryIdArgs => const <String>{'diary_id'};

  @override
  AiObjectSchema get schema => const AiObjectSchema(
    properties: <String, AiSchema>{
      'diary_id': AiStringSchema(
        description: 'Optional entry id or reference like D3.',
      ),
      'limit': AiIntegerSchema(minimum: 1, maximum: 100),
    },
  );

  @override
  bool isAvailable(AiToolEnv env) => env.features.comments;

  @override
  String label(AppLocalizations l10n, Map<String, Object?> args) =>
      l10n.aiToolListComments;

  @override
  Future<AiToolOutcome> run(
    AiToolContext context,
    Map<String, Object?> args,
  ) async {
    final database = context.database;
    final privacy = context.prefs.privacy;
    final limit = args['limit'] as int? ?? 30;
    final diaryId = args['diary_id'] as String?;
    if (diaryId != null) {
      final access = await aiAgentReadDiary(
        context.container,
        prefs: context.prefs,
        id: diaryId,
        now: context.now,
      );
      final diary = access.diary;
      if (diary == null) {
        throw AiToolFailure(
          access.refusal ?? 'No entry with this id (or it is not accessible).',
        );
      }
      final rows = await database.watchDiaryComments(diary.diaryId).first;
      final items = [
        for (final row in rows.take(limit))
          _commentJson(row, sendMood: privacy.sendMood),
      ];
      return AiToolOutcome(
        data: <String, Object?>{
          'diary_id': diary.diaryId,
          'total': rows.length,
          'comments': items,
        },
        summary: context.l10n.aiToolCommentCount(rows.length),
        subjects: [aiContextDiarySubject(diary)],
      );
    }
    final recent = await database.watchRecentDiaryComments(limit: 200).first;
    final allowedIds = await database.filterAvailableAiDiaryIds(
      {for (final c in recent) c.diaryId},
      excludedNotebookIds: privacy.excludedNotebookIds,
      excludedTagNames: privacy.excludedTagNames,
      now: context.now,
    );
    final visible = [
      for (final c in recent)
        if (allowedIds.contains(c.diaryId)) c,
    ];
    final page = visible.take(limit).toList();
    final seenDiaries = <String>{};
    final subjects = <AiToolSubject>[];
    final items = <Map<String, Object?>>[];
    for (final c in page) {
      final ref = context.citations.refFor(
        c.diaryId,
        title: c.diaryTitle,
        date: c.diaryCreatedAt,
      );
      items.add(<String, Object?>{
        'id': c.commentId,
        'diary_id': c.diaryId,
        'diary_ref': ref,
        if (c.diaryTitle.trim().isNotEmpty) 'diary_title': c.diaryTitle.trim(),
        'text': c.content,
        if (privacy.sendMood && c.mood != null && c.mood!.isNotEmpty)
          'mood': c.mood,
        if (c.quote case final quote?) 'quote': quote.text,
        if (c.images.isNotEmpty) 'images': c.images.length,
        'created_at': aiToolDateTime(c.createdAt),
        if (c.editedAt case final edited?) 'edited_at': aiToolDateTime(edited),
      });
      if (seenDiaries.add(c.diaryId)) {
        subjects.add(
          AiToolSubject.diary(
            c.diaryId,
            title: c.diaryTitle.trim(),
            date: c.diaryCreatedAt,
          ),
        );
      }
    }
    return AiToolOutcome(
      data: <String, Object?>{'total': visible.length, 'comments': items},
      summary: context.l10n.aiToolCommentCount(items.length),
      subjects: subjects,
    );
  }
}

class AddCommentTool extends AiTool {
  const AddCommentTool();

  @override
  String get name => 'add_comment';

  @override
  AiToolGroup get group => AiToolGroup.diaries;

  @override
  AiToolEffect get effect => AiToolEffect.write;

  @override
  String get description =>
      'Add a comment (a short note shown under the entry, written as the '
      'user) to an entry by id. Supports optional `mood` (one of the user\'s '
      'mood options), `quote` (an exact snippet from the entry body to quote-'
      'comment), and `images` (photo references like P1 from this chat, up '
      'to 4). Only when the user asks for it.';

  @override
  Set<String> get diaryIdArgs => const <String>{'id'};

  @override
  AiObjectSchema get schema => const AiObjectSchema(
    properties: <String, AiSchema>{
      'id': AiStringSchema(),
      'text': AiStringSchema(maxLength: 1000, allowEmpty: true),
      'mood': AiStringSchema(),
      'quote': AiStringSchema(
        maxLength: kDiaryCommentQuoteMaxLength,
        description: 'Exact snippet from the entry body to quote.',
      ),
      'images': AiArraySchema(
        items: AiStringSchema(),
        maxItems: kDiaryCommentMaxImages,
        description: 'Photo references like P1 from this chat.',
      ),
    },
    required: <String>['id', 'text'],
  );

  @override
  bool isAvailable(AiToolEnv env) => env.features.comments;

  @override
  String label(AppLocalizations l10n, Map<String, Object?> args) =>
      l10n.aiToolAddComment;

  @override
  Future<AiToolOutcome> run(
    AiToolContext context,
    Map<String, Object?> args,
  ) async {
    final found = await aiWritableDiary(context, args['id']! as String);
    final text = (args['text']! as String).trim();
    final mood = await _checkedCommentMood(context, args['mood']);
    final quote = args['quote'] is String
        ? _quoteFromBody(found.diary.contentText, args['quote']! as String)
        : null;
    final refs = AiChatPhotoRefs(context.chatImages);
    final imagePaths = <String>[
      for (final raw in (args['images'] as List?)?.cast<String>() ?? const [])
        if (refs.imagePath(raw) case final String path) path,
    ];
    refs.check();
    if (text.isEmpty && imagePaths.isEmpty) {
      throw const AiToolFailure(
        'Comment text is empty and no `images` were given.',
      );
    }
    final id = await context.database.addDiaryComment(
      diaryId: found.diary.diaryId,
      content: text,
      mood: mood,
      images: imagePaths,
      quote: quote,
    );
    return AiToolOutcome(
      data: <String, Object?>{'ok': true, 'id': id},
      summary: context.l10n.aiToolDone,
      subjects: [aiDiarySubject(found.diary)],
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
        .deleteDiaryComment(data['id']! as String);
  }
}

class UpdateCommentTool extends AiTool {
  const UpdateCommentTool();

  @override
  String get name => 'update_comment';

  @override
  AiToolGroup get group => AiToolGroup.diaries;

  @override
  AiToolEffect get effect => AiToolEffect.write;

  @override
  String get description =>
      'Edit an existing comment (by comment id from list_comments): change '
      '`text`, `mood` ("" clears it), or `clear_quote` (true removes the '
      'quoted snippet). Pass only fields that change.';

  @override
  AiObjectSchema get schema => const AiObjectSchema(
    properties: <String, AiSchema>{
      'id': AiStringSchema(),
      'text': AiStringSchema(maxLength: 1000, allowEmpty: true),
      'mood': AiStringSchema(allowEmpty: true),
      'clear_quote': AiBooleanSchema(),
    },
    required: <String>['id'],
  );

  @override
  bool isAvailable(AiToolEnv env) => env.features.comments;

  @override
  String label(AppLocalizations l10n, Map<String, Object?> args) =>
      l10n.aiToolUpdateComment;

  @override
  Future<AiToolOutcome> run(
    AiToolContext context,
    Map<String, Object?> args,
  ) async {
    final id = args['id']! as String;
    final row = await context.database.getDiaryComment(id);
    if (row == null) throw AiToolFailure('No comment with id $id.');
    final found = await aiWritableDiary(context, row.diaryId);
    final hasChange =
        args.containsKey('text') ||
        args.containsKey('mood') ||
        args['clear_quote'] == true;
    if (!hasChange) throw const AiToolFailure('Nothing to change.');
    final nextText = args.containsKey('text')
        ? (args['text']! as String).trim()
        : row.content;
    if (nextText.isEmpty && row.imagePaths.isEmpty) {
      throw const AiToolFailure(
        'Comment text cannot be empty when the comment has no images.',
      );
    }
    final nextMood = args.containsKey('mood')
        ? await _checkedCommentMood(context, args['mood'])
        : row.mood;
    await context.database.updateDiaryComment(
      id,
      content: nextText,
      mood: nextMood,
      clearQuote: args['clear_quote'] == true,
    );
    return AiToolOutcome(
      data: const <String, Object?>{'ok': true},
      summary: context.l10n.aiToolDone,
      subjects: [aiDiarySubject(found.diary)],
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
      .restoreDiaryComment(
        DiaryCommentRow.fromJson((data['row']! as Map).cast<String, dynamic>()),
      );
}

class DeleteCommentTool extends AiTool {
  const DeleteCommentTool();

  @override
  String get name => 'delete_comment';

  @override
  AiToolGroup get group => AiToolGroup.diaries;

  @override
  AiToolEffect get effect => AiToolEffect.destructive;

  @override
  String get description =>
      'Delete a comment (by comment id from list_comments). The user '
      'confirms first.';

  @override
  AiObjectSchema get schema => const AiObjectSchema(
    properties: <String, AiSchema>{'id': AiStringSchema()},
    required: <String>['id'],
  );

  @override
  bool isAvailable(AiToolEnv env) => env.features.comments;

  @override
  String label(AppLocalizations l10n, Map<String, Object?> args) =>
      l10n.aiToolDeleteComment;

  @override
  Future<AiToolPreview?> preview(
    AiToolContext context,
    Map<String, Object?> args,
  ) async {
    final id = args['id']! as String;
    final row = await context.database.getDiaryComment(id);
    if (row == null) throw AiToolFailure('No comment with id $id.');
    final found = await aiWritableDiary(context, row.diaryId);
    return AiToolPreview(
      title: label(context.l10n, args),
      lines: [
        aiDiaryName(found.diary),
        if (row.content.trim().isNotEmpty)
          truncateCodeUnitsWithEllipsis(row.content.trim(), 80),
      ],
    );
  }

  @override
  Future<AiToolOutcome> run(
    AiToolContext context,
    Map<String, Object?> args,
  ) async {
    final id = args['id']! as String;
    final row = await context.database.getDiaryComment(id);
    if (row == null) throw AiToolFailure('No comment with id $id.');
    final found = await aiWritableDiary(context, row.diaryId);
    final deleted = await context.database.deleteDiaryComment(id);
    if (deleted == null) throw AiToolFailure('No comment with id $id.');
    return AiToolOutcome(
      data: const <String, Object?>{'ok': true},
      summary: context.l10n.aiToolDone,
      subjects: [aiDiarySubject(found.diary)],
      undo: <String, Object?>{'row': deleted.toJson()},
    );
  }

  @override
  Future<void> undo(
    ProviderContainer container,
    Map<String, Object?> data, {
    bool force = false,
  }) => container
      .read(appDatabaseProvider)
      .restoreDiaryComment(
        DiaryCommentRow.fromJson((data['row']! as Map).cast<String, dynamic>()),
      );
}
