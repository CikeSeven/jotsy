// 日记链接与反向链接的只读工具：查一篇日记提到了哪些日记 / 日记本，以及哪些
// 日记提到了它。
//
// 隐私口径与 `search_diaries` / `read_diaries` 一致：
// - 目标日记经 `aiAgentReadDiary` 校验；
// - 出链与反链指向的日记一律再经 `filterAvailableAiDiaryIds` 过滤（排除私密、
//   回收站、未解封时间胶囊以及 AI 排除的日记本与标签）；
// - 出链指向的日记本排除私密与 AI 排除的本子。

import '../../../core/database/diary_blocks/diary_blocks_codec.dart';
import '../../../core/database/diary_blocks/diary_blocks_schema.dart';
import '../../../core/database/diary_blocks/diary_blocks_walk.dart';
import '../../../core/database/diary_blocks/diary_link_target.dart';
import '../../../core/services/ai/agent/ai_tool_schema.dart';
import '../../../l10n/app_localizations.dart';
import '../models/ai_tool_subject.dart';
import 'ai_tool.dart';
import 'ai_tools_images.dart';

class GetDiaryLinksTool extends AiTool {
  const GetDiaryLinksTool();

  @override
  String get name => 'get_diary_links';

  @override
  AiToolGroup get group => AiToolGroup.diaries;

  @override
  AiToolEffect get effect => AiToolEffect.read;

  @override
  String get description =>
      'Get outgoing diary/notebook links inside an entry and incoming '
      'backlinks (other entries that link to it). Excludes private, trashed, '
      'sealed and AI-excluded entries and notebooks.';

  @override
  Set<String> get diaryIdArgs => const <String>{'diary_id'};

  @override
  AiObjectSchema get schema => const AiObjectSchema(
    properties: <String, AiSchema>{
      'diary_id': AiStringSchema(description: 'Entry id or reference like D3.'),
    },
    required: <String>['diary_id'],
  );

  @override
  String label(AppLocalizations l10n, Map<String, Object?> args) =>
      l10n.aiToolGetDiaryLinks;

  @override
  Future<AiToolOutcome> run(
    AiToolContext context,
    Map<String, Object?> args,
  ) async {
    final access = await aiAgentReadDiary(
      context.container,
      prefs: context.prefs,
      id: args['diary_id']! as String,
      now: context.now,
    );
    final diary = access.diary;
    if (diary == null) {
      throw AiToolFailure(
        access.refusal ?? 'No entry with this id (or it is not accessible).',
      );
    }
    final database = context.database;
    final privacy = context.prefs.privacy;

    // 1. 解析正文里的出链（去重、保序）。
    final outgoingDiaryIds = <String>[];
    final outgoingNotebookIds = <String>[];
    final seenDiary = <String>{diary.diaryId};
    final seenNotebook = <String>{};
    void recordTarget(DiaryLinkTarget? target) {
      if (target == null) return;
      switch (target.kind) {
        case DiaryLinkKind.diary:
          if (seenDiary.add(target.id)) outgoingDiaryIds.add(target.id);
        case DiaryLinkKind.notebook:
          if (seenNotebook.add(target.id)) outgoingNotebookIds.add(target.id);
      }
    }

    final contentJson = diary.contentJson;
    if (contentJson != null && contentJson.isNotEmpty) {
      final doc = decodeStoredDiaryBlocks(contentJson);
      for (final (node, _) in walkDiaryBlocks(doc)) {
        if (node[kDiaryBlockTypeKey] == kDiaryBlockLinkCard) {
          recordTarget(diaryLinkCardTarget(diaryBlockData(node)));
          continue;
        }
        for (final op in diaryBlockDelta(node)) {
          final attrs = op['attributes'];
          if (attrs is! Map) continue;
          final href = attrs[kDiaryInlineHref];
          if (href is! String) continue;
          recordTarget(DiaryLinkTarget.tryParse(href));
        }
      }
    }

    // 2. 查反链，并对全部涉及的日记 id 统一做 AI 隐私过滤。
    final rawBacklinks = await database.getDiaryBacklinks(
      DiaryLinkTarget.diary(diary.diaryId),
    );
    final allCandidateIds = <String>{
      ...outgoingDiaryIds,
      for (final b in rawBacklinks) b.diaryId,
    };
    final allowedIds = allCandidateIds.isEmpty
        ? const <String>{}
        : await database.filterAvailableAiDiaryIds(
            allCandidateIds,
            excludedNotebookIds: privacy.excludedNotebookIds,
            excludedTagNames: privacy.excludedTagNames,
            now: context.now,
          );
    final outgoingAllowedIds = [
      for (final id in outgoingDiaryIds)
        if (allowedIds.contains(id)) id,
    ];
    final outgoingHeaders = outgoingAllowedIds.isEmpty
        ? const <String, ({String title, DateTime createdAt})>{}
        : await database.getAvailableAiDiaryHeadersByIds(
            outgoingAllowedIds,
            excludedNotebookIds: privacy.excludedNotebookIds,
            excludedTagNames: privacy.excludedTagNames,
            now: context.now,
          );

    // 3. 过滤出链的日记本（私密、排除与功能关闭时一律不暴露）。
    final outgoingNotebooks = <Map<String, Object?>>[];
    final notebookSubjects = <AiToolSubject>[];
    if (outgoingNotebookIds.isNotEmpty && context.env.features.notebooks) {
      final tree = await context.notebookTree();
      for (final nbId in outgoingNotebookIds) {
        final nb = tree[nbId];
        if (nb == null ||
            nb.isPrivate ||
            privacy.excludedNotebookIds.contains(nbId)) {
          continue;
        }
        outgoingNotebooks.add(<String, Object?>{'id': nb.id, 'name': nb.name});
        notebookSubjects.add(AiToolSubject.notebook(nb.id, nb.name));
      }
    }

    final outgoingDiaries = <Map<String, Object?>>[];
    final subjects = <AiToolSubject>[aiContextDiarySubject(diary)];
    for (final id in outgoingAllowedIds) {
      final header = outgoingHeaders[id];
      if (header == null) continue;
      final ref = context.citations.refFor(
        id,
        title: header.title,
        date: header.createdAt,
      );
      outgoingDiaries.add(<String, Object?>{
        'ref': ref,
        'id': id,
        if (privacy.sendDate) 'date': aiToolDateTime(header.createdAt),
        if (header.title.trim().isNotEmpty) 'title': header.title.trim(),
      });
      subjects.add(
        AiToolSubject.diary(
          id,
          title: header.title.trim(),
          date: header.createdAt,
        ),
      );
    }
    subjects.addAll(notebookSubjects);

    final backlinks = <Map<String, Object?>>[];
    for (final b in rawBacklinks) {
      if (!allowedIds.contains(b.diaryId)) continue;
      final ref = context.citations.refFor(
        b.diaryId,
        title: b.title,
        date: b.createdAt,
      );
      backlinks.add(<String, Object?>{
        'ref': ref,
        'id': b.diaryId,
        if (privacy.sendDate) 'date': aiToolDateTime(b.createdAt),
        if (b.title.trim().isNotEmpty) 'title': b.title.trim(),
      });
      subjects.add(
        AiToolSubject.diary(
          b.diaryId,
          title: b.title.trim(),
          date: b.createdAt,
        ),
      );
    }

    final total =
        outgoingDiaries.length + outgoingNotebooks.length + backlinks.length;
    return AiToolOutcome(
      data: <String, Object?>{
        'diary_id': diary.diaryId,
        'outgoing_diaries': outgoingDiaries,
        'outgoing_notebooks': outgoingNotebooks,
        'backlinks': backlinks,
      },
      summary: context.l10n.aiToolLinkCount(total),
      subjects: subjects,
    );
  }
}
