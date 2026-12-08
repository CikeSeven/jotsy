// 日记的写工具：新建、改信息、加减标签、置顶、归档、移入回收站（改正文见
// `ai_tools_diary_edit.dart`）。
//
// 都复用现有的写库路径：新建与“返回时直接发表”同一条
// `publishNewDiaryDirectly`（组元数据、未来的日期回落到现在、功能关闭时去掉
// 日记本）；只改信息用 `patchDiaryFields`（不碰归档与删除标记）；批量的
// 置顶 / 归档 / 删除用 batch writes。每个都带撤销数据；撤销前按内容指纹核对
// 这篇之后有没有被改过。新建的正文与改正文同一套写法（正文 Markdown，
// `ai_diary_markdown_edit.dart`）：模型读到的写法原样写得回来。

import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../../../core/database/diary_blocks/diary_blocks_codec.dart';
import '../../../core/services/ai/agent/ai_tool_schema.dart';
import '../../../core/services/app_service.dart';
import '../../../l10n/app_localizations.dart';
import '../../../utils/text_truncate.dart';
import '../../diaries/controllers/publish_new_diary_directly.dart';
import '../../diaries/models/new_diary_draft.dart';
import '../../diaries/models/publish_metadata_composer.dart';
import '../../notebooks/viewmodels/notebook_view.dart';
import '../models/ai_tool_subject.dart';
import '../viewmodels/ai_citations.dart';
import 'ai_diary_markdown_edit.dart';
import 'ai_tool.dart';
import 'ai_tool_writes.dart';
import 'ai_tools_notebook_chapters.dart';
import 'ai_tools_organize_writes.dart';

String _firstLine(String text, [int max = 40]) {
  final line = text.trim().split('\n').first.trim();
  return truncateCodeUnitsWithEllipsis(line, max);
}

/// 心情只能取用户自己的心情选项。
Future<String?> _checkedMood(AiToolContext context, Object? raw) async {
  if (raw is! String || raw.trim().isEmpty) return null;
  final settings = await context.container.read(settingsServiceProvider.future);
  final options = settings.moodOptions;
  if (!options.contains(raw.trim())) {
    throw AiToolFailure(
      'Mood must be one of the user\'s mood options: ${options.join(' ')}',
    );
  }
  return raw.trim();
}

class CreateDiaryTool extends AiTool {
  const CreateDiaryTool();

  @override
  String get name => 'create_diary';

  @override
  AiToolGroup get group => AiToolGroup.diaries;

  @override
  AiToolEffect get effect => AiToolEffect.write;

  @override
  String get description =>
      'Write a new diary entry. `body` uses the same Markdown as read_diaries '
      'shows (one line per paragraph or block; an empty line is an empty '
      'paragraph; see edit_diary). Without `date` it is dated now; a date '
      'alone keeps the current time of day; future dates fall back to now. '
      'Tags that do not exist are created. `mood` must be one of the mood '
      'options from get_app_context. `energy` is 1–5. `capsule_unlock_at` '
      '(future date YYYY-MM-DD, when time capsules are enabled) seals the entry '
      'until that date. Only manual, non-private notebooks can be chosen '
      '(with an optional `chapter_id`, by id or unique title). To add photos '
      'the user sent in this chat, put ![](P1) on its own line where a photo '
      'belongs, or list references (P1…) in `images` to add them after the '
      'body.';

  @override
  AiObjectSchema get schema => const AiObjectSchema(
    properties: <String, AiSchema>{
      'title': AiStringSchema(maxLength: 200, allowEmpty: true),
      'body': AiStringSchema(
        description: 'Markdown body; may be empty when `images` is given.',
        allowEmpty: true,
      ),
      'images': AiArraySchema(
        items: AiStringSchema(),
        maxItems: 20,
        description: 'Photo references like P1 from this chat.',
      ),
      'date': AiDateSchema(),
      'time': AiTimeSchema(),
      'tags': AiArraySchema(items: AiStringSchema(maxLength: 40), maxItems: 20),
      'mood': AiStringSchema(),
      'energy': AiIntegerSchema(
        minimum: 1,
        maximum: 5,
        description: 'Energy level from 1 (low) to 5 (high).',
      ),
      'weather': AiStringSchema(maxLength: 40),
      'location': AiStringSchema(maxLength: 100),
      'capsule_unlock_at': AiDateSchema(
        description:
            'Future date YYYY-MM-DD to seal the entry as a time capsule.',
      ),
      'notebook_id': AiStringSchema(),
      'chapter_id': AiStringSchema(
        description:
            'Optional chapter (id or unique title) inside `notebook_id`.',
      ),
    },
    required: <String>['body'],
  );

  @override
  String label(AppLocalizations l10n, Map<String, Object?> args) {
    final title = args['title'];
    return title is String && title.trim().isNotEmpty
        ? l10n.aiToolCreateDiaryNamed(_firstLine(title))
        : l10n.aiToolCreateDiary;
  }

  @override
  Future<AiToolPreview?> preview(
    AiToolContext context,
    Map<String, Object?> args,
  ) async => AiToolPreview(
    title: label(context.l10n, args),
    lines: [
      _firstLine(args['body']! as String, 80),
      if (args['images'] case final List images when images.isNotEmpty)
        context.l10n.aiToolWithImages(images.length),
      if (args['date'] case final DateTime date) aiToolDate(date),
      if (args['capsule_unlock_at'] case final DateTime unlockAt)
        aiToolDate(unlockAt),
      if (args['tags'] case final List tags when tags.isNotEmpty)
        tags.map((tag) => '#$tag').join(' '),
    ],
  );

  @override
  Future<AiToolOutcome> run(
    AiToolContext context,
    Map<String, Object?> args,
  ) async {
    final database = context.database;
    final features = context.env.features;
    // 正文先转好（与 edit_diary 同一套写法；`images` 接在正文后面）：图片
    // 编号有一个不对就整次不写（下面任何写入之前）。引用编号 [Dn] 离开对话
    // 没有意义，与另存为日记一样去掉。
    final images = (args['images'] as List?)?.cast<String>() ?? const [];
    final markdown = [
      aiStripCitations(args['body']! as String).trimRight(),
      for (final ref in images) '![]($ref)',
    ].where((part) => part.isNotEmpty).join('\n');
    const empty = AiToolFailure('`body` is empty and no `images` were given.');
    if (markdown.trim().isEmpty) throw empty;
    final Map<String, Object?> document;
    try {
      document = aiEditDiaryMarkdown(
        diaryBlocksFromPlainText(''),
        l10n: context.kit.l10n,
        chatImages: context.chatImages,
        body: markdown,
      ).document;
    } on AiToolFailure catch (failure) {
      // 只有空行：与空正文同一种说法。
      if (failure.message.startsWith('Nothing changed')) throw empty;
      rethrow;
    }
    if (!diaryBlocksHaveVisibleContent(document)) throw empty;
    final mood = await _checkedMood(context, args['mood']);
    final energy = args['energy'] as int?;
    final capsuleUnlockAt = args['capsule_unlock_at'] as DateTime?;
    if (capsuleUnlockAt != null) {
      if (!features.timeCapsules) {
        throw const AiToolFailure('Time capsules are turned off.');
      }
      if (!capsuleUnlockAt.isAfter(context.now)) {
        throw const AiToolFailure(
          '`capsule_unlock_at` must be a future date (after today).',
        );
      }
    }
    final notebookId = args['notebook_id'] as String?;
    final chapterRef = args['chapter_id'] as String?;
    if (chapterRef != null && notebookId == null) {
      throw const AiToolFailure('`chapter_id` requires `notebook_id`.');
    }
    NotebookView? notebook;
    NotebookChapter? chapter;
    if (notebookId != null) {
      notebook = await aiOpenManualNotebook(context, notebookId);
      if (chapterRef != null) {
        chapter = aiResolveNotebookChapter(
          notebook.payload.chapters,
          chapterRef,
        );
      }
    }
    final tagNames = (args['tags'] as List?)?.cast<String>() ?? const [];
    final tags = await database.ensureTagsByName([
      for (final name in tagNames) (name: name, color: aiDefaultTagColor),
    ]);
    final date = args['date'] as DateTime?;
    final minute = args['time'] as int?;
    final DateTime? requested = date == null
        ? null
        : minute == null
        ? date
        : DateTime(date.year, date.month, date.day, minute ~/ 60, minute % 60);
    final id = await publishNewDiaryDirectly(
      database: database,
      draft: NewDiaryDraft(
        title: (args['title'] as String?)?.trim() ?? '',
        contentDocJson: encodeDiaryBlocks(document),
        contentText: diaryBlocksPlainText(document),
        createdAtOverride: requested,
        selectedTagIds: tags.ids.values.toSet(),
        notebookIds: [?notebookId],
        notebookChapterIds: chapter == null
            ? const <String, String>{}
            : <String, String>{notebookId!: chapter.id},
        moodEmoji: mood,
        energyLevel: energy?.toDouble(),
        weather: (args['weather'] as String?)?.trim(),
        location: (args['location'] as String?)?.trim(),
        capsuleUnlockAt: capsuleUnlockAt,
        capsulePrecision: capsuleUnlockAt == null ? null : 'date',
      ),
      timeCapsulesEnabled: features.timeCapsules,
      notebooksEnabled: features.notebooks,
      dayBoundary: context.diaryBoundary,
    );
    final created = (await database.getDiaryWithTagsByDiaryId(id))!.diary;
    if (tags.created.isNotEmpty) aiRefreshTags(context.container);
    final ref = context.citations.refFor(
      id,
      title: created.title,
      date: created.createdAt,
    );
    return AiToolOutcome(
      data: <String, Object?>{
        'ok': true,
        'id': id,
        'ref': ref,
        'date': aiToolDateTime(created.createdAt),
        'chapter_id': ?chapter?.id,
        if (capsuleUnlockAt != null)
          'capsule_unlock_at': aiToolDate(capsuleUnlockAt),
        if (requested != null && requested.isAfter(context.now))
          'note': 'The date was in the future, so it is dated now.',
      },
      summary: context.l10n.aiToolDiaryCreated(aiDiaryName(created)),
      subjects: [
        if (notebook != null)
          AiToolSubject.notebook(notebook.id, notebook.name, input: true),
        aiDiarySubject(created),
      ],
      undo: <String, Object?>{
        'id': id,
        'fingerprint': aiDiaryFingerprint(created),
        'createdTags': tags.created.toList(),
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
    final id = data['id']! as String;
    await aiCheckUnchanged(database, id, data['fingerprint'], force: force);
    // 先摘掉顺带新建的标签：进了回收站的日记仍挂着它们，否则删不掉。
    final createdTags = aiUndoInts(data['createdTags']).toSet();
    if (createdTags.isNotEmpty) {
      await database.applyDiaryTagBatch([id], remove: createdTags);
    }
    await database.softDeleteDiary(id);
    await database.deleteTagsIfUnused(createdTags);
    aiRefreshDiaries(container, [id]);
    aiRefreshTags(container);
  }
}

class UpdateDiaryTool extends AiTool {
  const UpdateDiaryTool();

  @override
  String get name => 'update_diary';

  @override
  AiToolGroup get group => AiToolGroup.diaries;

  @override
  AiToolEffect get effect => AiToolEffect.write;

  @override
  String get description =>
      "Change an entry's title, date, time, mood, energy (1–5; 0 clears), "
      'weather or location (by id). Pass only what changes; an empty string '
      'clears mood, weather or location. The body is not touched (use '
      'edit_diary for it).';

  @override
  Set<String> get diaryIdArgs => const <String>{'id'};

  @override
  AiObjectSchema get schema => const AiObjectSchema(
    properties: <String, AiSchema>{
      'id': AiStringSchema(),
      'title': AiStringSchema(maxLength: 200, allowEmpty: true),
      'date': AiDateSchema(),
      'time': AiTimeSchema(),
      'mood': AiStringSchema(allowEmpty: true),
      'energy': AiIntegerSchema(
        minimum: 0,
        maximum: 5,
        description: 'Energy level 1–5; 0 clears it.',
      ),
      'weather': AiStringSchema(maxLength: 40, allowEmpty: true),
      'location': AiStringSchema(maxLength: 100, allowEmpty: true),
    },
    required: <String>['id'],
  );

  @override
  String label(AppLocalizations l10n, Map<String, Object?> args) =>
      l10n.aiToolUpdateDiary;

  @override
  Future<AiToolOutcome> run(
    AiToolContext context,
    Map<String, Object?> args,
  ) async {
    final found = await aiWritableDiary(context, args['id']! as String);
    final diary = found.diary;
    String? clean(Object? raw) =>
        raw is String && raw.trim().isNotEmpty ? raw.trim() : null;
    String? metadataJson;
    if (args.containsKey('mood') ||
        args.containsKey('energy') ||
        args.containsKey('weather') ||
        args.containsKey('location')) {
      final mood = args.containsKey('mood')
          ? await _checkedMood(context, args['mood'])
          : null;
      var meta = PublishMetadataComposer.parse(
        diary.metadata,
      ).copyWith(tagIds: {for (final tag in found.tags) tag.id});
      if (args.containsKey('mood')) meta = meta.copyWith(moodEmoji: mood);
      if (args.containsKey('energy')) {
        final energy = args['energy']! as int;
        meta = meta.copyWith(
          energyLevel: energy == 0 ? null : energy.toDouble(),
        );
      }
      if (args.containsKey('weather')) {
        meta = meta.copyWith(
          weather: clean(args['weather']),
          weatherIconCode: null,
        );
      }
      if (args.containsKey('location')) {
        meta = meta.copyWith(location: clean(args['location']));
      }
      final previous = jsonDecode(diary.metadata);
      metadataJson = PublishMetadataComposer.composeDraft(
        draft: meta,
        contentText: diary.contentText,
        generatedAt: context.now,
        preserve: previous is Map ? previous.cast<String, Object?>() : null,
      );
    }
    DateTime? createdAt;
    final date = args['date'] as DateTime?;
    final minute = args['time'] as int?;
    if (date != null || minute != null) {
      final day = date ?? diary.createdAt;
      createdAt = DateTime(
        day.year,
        day.month,
        day.day,
        minute == null ? diary.createdAt.hour : minute ~/ 60,
        minute == null ? diary.createdAt.minute : minute % 60,
      );
      if (createdAt.isAfter(context.now)) {
        throw const AiToolFailure('An entry cannot be dated in the future.');
      }
    }
    final title = args['title'] as String?;
    if (title == null && metadataJson == null && createdAt == null) {
      throw const AiToolFailure('Nothing to change.');
    }
    await context.database.patchDiaryFields(
      diaryId: diary.diaryId,
      title: title,
      metadataJson: metadataJson,
      createdAt: createdAt,
    );
    aiRefreshDiaries(context.container, [diary.diaryId]);
    return AiToolOutcome(
      data: const <String, Object?>{'ok': true},
      summary: context.l10n.aiToolDiaryChanged(aiDiaryName(diary)),
      subjects: [aiDiarySubject(diary)],
      undo: <String, Object?>{
        'id': diary.diaryId,
        if (title != null) 'title': diary.title,
        if (metadataJson != null) 'metadata': diary.metadata,
        if (createdAt != null)
          'createdAt': diary.createdAt.millisecondsSinceEpoch,
        'fingerprint': await aiDiaryFingerprintOf(
          context.database,
          diary.diaryId,
        ),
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
    final id = data['id']! as String;
    await aiCheckUnchanged(database, id, data['fingerprint'], force: force);
    final createdAt = data['createdAt'];
    await database.patchDiaryFields(
      diaryId: id,
      title: data['title'] as String?,
      metadataJson: data['metadata'] as String?,
      createdAt: createdAt is int
          ? DateTime.fromMillisecondsSinceEpoch(createdAt)
          : null,
    );
    aiRefreshDiaries(container, [id]);
  }
}

class TagDiariesTool extends AiTool {
  const TagDiariesTool();

  @override
  String get name => 'tag_diaries';

  @override
  AiToolGroup get group => AiToolGroup.diaries;

  @override
  AiToolEffect get effect => AiToolEffect.write;

  @override
  String get description =>
      'Add and/or remove tags on entries (by id). Tags to add that do not '
      'exist are created; tags to remove must exist.';

  @override
  Set<String> get diaryIdArgs => const <String>{'ids'};

  @override
  AiObjectSchema get schema => const AiObjectSchema(
    properties: <String, AiSchema>{
      'ids': AiArraySchema(items: AiStringSchema(), maxItems: 50),
      'add': AiArraySchema(items: AiStringSchema(maxLength: 40), maxItems: 20),
      'remove': AiArraySchema(items: AiStringSchema(), maxItems: 20),
    },
    required: <String>['ids'],
  );

  @override
  String label(AppLocalizations l10n, Map<String, Object?> args) {
    final ids = args['ids'];
    return l10n.aiToolTagDiaries(ids is List ? ids.length : 1);
  }

  @override
  Future<AiToolOutcome> run(
    AiToolContext context,
    Map<String, Object?> args,
  ) async {
    final database = context.database;
    final diaries = await aiWritableDiaries(
      context,
      (args['ids']! as List).cast<String>(),
    );
    final addNames = (args['add'] as List?)?.cast<String>() ?? const [];
    final removeNames = (args['remove'] as List?)?.cast<String>() ?? const [];
    if (addNames.isEmpty && removeNames.isEmpty) {
      throw const AiToolFailure('Give tags to add or remove.');
    }
    final excluded = <String>{
      for (final name in context.prefs.privacy.excludedTagNames)
        name.trim().toLowerCase(),
    };
    for (final name in [...addNames, ...removeNames]) {
      if (excluded.contains(name.trim().toLowerCase())) {
        throw AiToolFailure('Tag "$name" is excluded from AI.');
      }
    }
    final all = await database.watchAllTags().first;
    final remove = <int>{};
    for (final name in removeNames) {
      final wanted = name.trim().toLowerCase();
      final match = all.where((tag) => tag.name.toLowerCase() == wanted);
      if (match.isEmpty) throw AiToolFailure('No tag named "$name".');
      remove.add(match.first.id);
    }
    final added = await database.ensureTagsByName([
      for (final name in addNames) (name: name, color: aiDefaultTagColor),
    ]);
    final ids = [for (final found in diaries) found.diary.diaryId];
    final batch = await database.applyDiaryTagBatch(
      ids,
      add: added.ids.values.toSet(),
      remove: remove,
    );
    aiRefreshDiaries(context.container, ids);
    aiRefreshTags(context.container);
    return AiToolOutcome(
      data: <String, Object?>{'ok': true, 'entries': ids.length},
      summary: context.l10n.aiToolEntriesChanged(ids.length),
      subjects: [
        for (final name in addNames)
          AiToolSubject.tag(name.trim(), input: true),
        for (final name in removeNames)
          AiToolSubject.tag(name.trim(), input: true),
        for (final found in diaries) aiDiarySubject(found.diary),
      ],
      undo: <String, Object?>{
        'batch': batch.toJson(),
        'createdTags': added.created.toList(),
        'ids': ids,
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
    await database.restoreDiaryTagBatch(
      DiaryTagBatchUndo.fromJson(
        (data['batch']! as Map).cast<String, Object?>(),
      ),
    );
    await database.deleteTagsIfUnused(aiUndoInts(data['createdTags']).toSet());
    aiRefreshDiaries(container, aiUndoStrings(data['ids']));
    aiRefreshTags(container);
  }
}

/// 置顶 / 归档共用：按每篇原来的状态撤销。
abstract class _FlagDiariesTool extends AiTool {
  const _FlagDiariesTool();

  String get flag;

  bool current(Diary diary);

  Future<void> write(AppDatabase database, List<String> ids, bool value);

  @override
  AiToolGroup get group => AiToolGroup.diaries;

  @override
  AiToolEffect get effect => AiToolEffect.write;

  @override
  Set<String> get diaryIdArgs => const <String>{'ids'};

  @override
  AiObjectSchema get schema => AiObjectSchema(
    properties: <String, AiSchema>{
      'ids': const AiArraySchema(items: AiStringSchema(), maxItems: 50),
      flag: const AiBooleanSchema(),
    },
    required: <String>['ids', flag],
  );

  @override
  Future<AiToolOutcome> run(
    AiToolContext context,
    Map<String, Object?> args,
  ) async {
    final diaries = await aiWritableDiaries(
      context,
      (args['ids']! as List).cast<String>(),
    );
    final value = args[flag]! as bool;
    final ids = [for (final found in diaries) found.diary.diaryId];
    final before = <String, bool>{
      for (final found in diaries) found.diary.diaryId: current(found.diary),
    };
    await write(context.database, ids, value);
    aiRefreshDiaries(context.container, ids);
    return AiToolOutcome(
      data: <String, Object?>{'ok': true, 'entries': ids.length},
      summary: context.l10n.aiToolEntriesChanged(ids.length),
      subjects: [for (final found in diaries) aiDiarySubject(found.diary)],
      undo: <String, Object?>{'before': before},
    );
  }

  @override
  Future<void> undo(
    ProviderContainer container,
    Map<String, Object?> data, {
    bool force = false,
  }) async {
    final database = container.read(appDatabaseProvider);
    final before = (data['before']! as Map).cast<String, Object?>();
    for (final value in const [true, false]) {
      final ids = [
        for (final entry in before.entries)
          if (entry.value == value) entry.key,
      ];
      if (ids.isNotEmpty) await write(database, ids, value);
    }
    aiRefreshDiaries(container, before.keys);
  }
}

class PinDiariesTool extends _FlagDiariesTool {
  const PinDiariesTool();

  @override
  String get name => 'pin_diaries';

  @override
  String get flag => 'pinned';

  @override
  String get description =>
      'Pin entries to the top of the list, or unpin them (by id).';

  @override
  bool current(Diary diary) => diary.isPinned;

  @override
  Future<void> write(AppDatabase database, List<String> ids, bool value) =>
      database.setDiariesPinned(ids, pinned: value);

  @override
  String label(AppLocalizations l10n, Map<String, Object?> args) =>
      args['pinned'] == false ? l10n.aiToolUnpinDiaries : l10n.aiToolPinDiaries;
}

class ArchiveDiariesTool extends _FlagDiariesTool {
  const ArchiveDiariesTool();

  @override
  String get name => 'archive_diaries';

  @override
  String get flag => 'archived';

  @override
  String get description =>
      'Archive entries (hidden from the main list, still searchable) or '
      'bring them back from the archive (by id).';

  @override
  bool current(Diary diary) => diary.isArchived;

  @override
  Future<void> write(AppDatabase database, List<String> ids, bool value) =>
      database.setDiariesArchived(ids, archived: value);

  @override
  String label(AppLocalizations l10n, Map<String, Object?> args) =>
      args['archived'] == false
      ? l10n.aiToolUnarchiveDiaries
      : l10n.aiToolArchiveDiaries;
}

class TrashDiariesTool extends AiTool {
  const TrashDiariesTool();

  @override
  String get name => 'trash_diaries';

  @override
  AiToolGroup get group => AiToolGroup.diaries;

  @override
  AiToolEffect get effect => AiToolEffect.destructive;

  @override
  String get description =>
      'Move entries to the recycle bin (by id). The user confirms first; '
      'they can be restored from the recycle bin.';

  @override
  Set<String> get diaryIdArgs => const <String>{'ids'};

  @override
  AiObjectSchema get schema => const AiObjectSchema(
    properties: <String, AiSchema>{
      'ids': AiArraySchema(items: AiStringSchema(), maxItems: 50),
    },
    required: <String>['ids'],
  );

  @override
  String label(AppLocalizations l10n, Map<String, Object?> args) {
    final ids = args['ids'];
    return l10n.aiToolTrashDiaries(ids is List ? ids.length : 1);
  }

  @override
  Future<AiToolPreview?> preview(
    AiToolContext context,
    Map<String, Object?> args,
  ) async {
    final diaries = await aiWritableDiaries(
      context,
      (args['ids']! as List).cast<String>(),
    );
    return AiToolPreview(
      title: label(context.l10n, args),
      lines: [
        for (final found in diaries.take(8))
          '${aiToolDate(found.diary.createdAt)}  ${aiDiaryName(found.diary)}',
        if (diaries.length > 8) '…',
      ],
    );
  }

  @override
  Future<AiToolOutcome> run(
    AiToolContext context,
    Map<String, Object?> args,
  ) async {
    final diaries = await aiWritableDiaries(
      context,
      (args['ids']! as List).cast<String>(),
    );
    final ids = [for (final found in diaries) found.diary.diaryId];
    await context.database.softDeleteDiaries(ids);
    aiRefreshDiaries(context.container, ids);
    return AiToolOutcome(
      data: <String, Object?>{'ok': true, 'entries': ids.length},
      summary: context.l10n.aiToolEntriesTrashed(ids.length),
      subjects: [for (final found in diaries) aiDiarySubject(found.diary)],
      undo: <String, Object?>{'ids': ids},
    );
  }

  @override
  Future<void> undo(
    ProviderContainer container,
    Map<String, Object?> data, {
    bool force = false,
  }) async {
    final ids = aiUndoStrings(data['ids']);
    await container.read(appDatabaseProvider).restoreDiaries(ids);
    aiRefreshDiaries(container, ids);
  }
}
