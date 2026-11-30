// AI 记忆实体详情页（人物 / 地点 / 宠物 / 组织，§10.4）。
//
// 展示与编辑实体名称、别名、关系、滚动摘要、置顶；支持合并到另一个实体、
// 两项选择的删除确认（仅删条目保留关联记忆 / 连同关联记忆一并移入最近删除）；
// 下方列出本地统计的出现篇数与首末次日期、关联记忆列表、提到过它的日记列表
// （经 `openDiaryLinkTarget` 统一入口打开）。

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/database/diary_blocks/diary_link_target.dart';
import '../../../../core/services/ai/memory/ai_memory_types.dart';
import '../../../../core/services/app_service.dart';
import '../../../../core/services/editing_session_registry.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../diaries/controllers/diary_link_open_flow.dart';
import '../../../settings/widgets/settings_card_group.dart';
import '../../../widgets/app_modal/app_modal_bottom_sheet.dart';
import '../../../widgets/expressive_menu/expressive_menu_button.dart';
import '../../../widgets/expressive_menu/expressive_menu_item.dart';
import '../../../widgets/text_selection_menu/app_text_context_menu.dart';
import '../../providers/ai_memory_providers.dart';
import '../../providers/ai_providers.dart';
import '../../sections/settings/ai_memory_card.dart';
import '../../sections/settings/ai_memory_editor_sheet.dart';
import '../../viewmodels/ai_memory_labels.dart';
import '../../widgets/ai_page_scaffold.dart';
import 'ai_memory_report_page.dart';

class AiMemoryEntityPage extends ConsumerStatefulWidget {
  const AiMemoryEntityPage({super.key, required this.entityId});

  final String entityId;

  @override
  ConsumerState<AiMemoryEntityPage> createState() => _AiMemoryEntityPageState();
}

class _AiMemoryEntityPageState extends ConsumerState<AiMemoryEntityPage> {
  final TextEditingController _name = TextEditingController();
  final TextEditingController _aliases = TextEditingController();
  final TextEditingController _relation = TextEditingController();
  final TextEditingController _summary = TextEditingController();
  String _kind = AiMemoryEntityKind.person.wire;
  bool _pinned = false;
  bool _initialized = false;
  EditingLease? _lease;
  List<AiContextDiary> _mentionedDiaries = const <AiContextDiary>[];

  @override
  void initState() {
    super.initState();
    _lease = EditingSessionRegistry.instance.beginEditing('ai-memory-entity');
    unawaited(_loadDiaries());
  }

  @override
  void dispose() {
    _lease?.end();
    _name.dispose();
    _aliases.dispose();
    _relation.dispose();
    _summary.dispose();
    super.dispose();
  }

  void _syncFromRow(AiMemoryEntityRow row) {
    if (_initialized) return;
    _initialized = true;
    _name.text = row.name;
    _aliases.text = decodeAiMemoryAliases(row.aliases).join(', ');
    _relation.text = row.relation ?? '';
    _summary.text = row.summary;
    _kind = row.kind;
    _pinned = row.pinned;
  }

  Future<void> _loadDiaries() async {
    final db = ref.read(appDatabaseProvider);
    final entity = await db.getAiMemoryEntity(widget.entityId);
    if (entity == null || !mounted) return;
    final prefs = ref.read(aiPreferencesProvider);
    final diaries = await db.findDiariesMentioningEntity(
      entity,
      excludedNotebookIds: prefs.privacy.excludedNotebookIds,
      excludedTagNames: prefs.privacy.excludedTagNames,
    );
    if (mounted) setState(() => _mentionedDiaries = diaries);
  }

  Future<bool> _commit() async {
    final name = _name.text.trim();
    if (!_initialized || name.isEmpty) return true;
    final aliases = _aliases.text
        .split(RegExp(r'[,，、\n]'))
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList(growable: false);
    await ref
        .read(appDatabaseProvider)
        .updateAiMemoryEntity(
          widget.entityId,
          kind: _kind,
          name: name,
          aliases: aliases,
          relation: _relation.text.trim().isEmpty
              ? null
              : _relation.text.trim(),
          summary: _summary.text.trim(),
          pinned: _pinned,
          actorKind: AiMemoryActorKind.user.wire,
        );
    return true;
  }

  Future<void> _merge(AiMemoryEntityRow current) async {
    final all =
        ref.read(aiMemoryEntitiesProvider).value ?? const <AiMemoryEntityRow>[];
    final others = all
        .where(
          (e) =>
              e.entityId != current.entityId &&
              e.status != AiMemoryStatus.deleted.wire,
        )
        .toList(growable: false);
    if (others.isEmpty) return;
    final targetId = await showAppModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      constraints: const BoxConstraints(maxWidth: 520),
      builder: (BuildContext sheetContext) => SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                child: Text(
                  sheetContext.l10n.aiMemoryEntityMergeTitle,
                  style: Theme.of(sheetContext).textTheme.titleLarge?.copyWith(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              for (final other in others)
                ListTile(
                  leading: FaIcon(
                    aiMemoryEntityKindIcon(other.kind),
                    size: 16,
                    color: Theme.of(sheetContext).colorScheme.primary,
                  ),
                  title: Text(other.name),
                  subtitle: other.relation == null
                      ? null
                      : Text(other.relation!),
                  onTap: () => Navigator.of(sheetContext).pop(other.entityId),
                ),
            ],
          ),
        ),
      ),
    );
    if (targetId == null || !mounted) return;
    await ref
        .read(appDatabaseProvider)
        .mergeAiMemoryEntities(
          keepEntityId: targetId,
          mergeEntityId: current.entityId,
          actorKind: AiMemoryActorKind.user.wire,
        );
    if (!mounted) return;
    _initialized = false;
    Navigator.of(context).pop();
  }

  Future<void> _delete(AiMemoryEntityRow current) async {
    final l10n = context.l10n;
    final choice = await showAppModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      constraints: const BoxConstraints(maxWidth: 520),
      builder: (BuildContext sheetContext) {
        final colors = Theme.of(sheetContext).colorScheme;
        return SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                  child: Text(
                    l10n.aiMemoryEntityDeleteTitle(current.name),
                    style: Theme.of(sheetContext).textTheme.titleLarge
                        ?.copyWith(fontSize: 20, fontWeight: FontWeight.w700),
                  ),
                ),
                ListTile(
                  leading: FaIcon(
                    FontAwesomeIcons.linkSlash,
                    size: 16,
                    color: colors.primary,
                  ),
                  title: Text(l10n.aiMemoryEntityDeleteKeepMemories),
                  onTap: () => Navigator.of(sheetContext).pop(false),
                ),
                ListTile(
                  leading: FaIcon(
                    FontAwesomeIcons.trashCan,
                    size: 16,
                    color: colors.error,
                  ),
                  title: Text(
                    l10n.aiMemoryEntityDeleteWithMemories,
                    style: TextStyle(color: colors.error),
                  ),
                  onTap: () => Navigator.of(sheetContext).pop(true),
                ),
              ],
            ),
          ),
        );
      },
    );
    if (choice == null || !mounted) return;
    await ref
        .read(appDatabaseProvider)
        .deleteAiMemoryEntity(
          current.entityId,
          deleteMemories: choice,
          actorKind: AiMemoryActorKind.user.wire,
        );
    if (!mounted) return;
    _initialized = false;
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final entity = ref.watch(aiMemoryEntityProvider(widget.entityId)).value;
    final memories =
        ref.watch(aiMemoriesForEntityProvider(widget.entityId)).value ??
        const <AiMemoryRow>[];
    if (entity != null) _syncFromRow(entity);

    return AiPageScaffold(
      title: entity?.name ?? l10n.aiMemoryGroupEntities,
      onWillPopGuard: _commit,
      actions: <Widget>[
        if (entity != null)
          ExpressiveMenuButton(
            tooltip: l10n.commonEdit,
            icon: const FaIcon(FontAwesomeIcons.ellipsisVertical, size: 16),
            items: <Widget>[
              ExpressiveMenuItem(
                leadingIcon: const FaIcon(FontAwesomeIcons.codeMerge),
                onPressed: () => unawaited(_merge(entity)),
                child: Text(l10n.aiMemoryEntityMerge),
              ),
              ExpressiveMenuItem(
                leadingIcon: const FaIcon(FontAwesomeIcons.clockRotateLeft),
                onPressed: () => Navigator.of(context).push<void>(
                  MaterialPageRoute<void>(
                    builder: (_) => AiMemoryLogsPage(targetId: entity.entityId),
                  ),
                ),
                child: Text(l10n.aiMemoryHistoryTitle),
              ),
              ExpressiveMenuItem(
                leadingIcon: const FaIcon(FontAwesomeIcons.trashCan),
                destructive: true,
                onPressed: () => unawaited(_delete(entity)),
                child: Text(l10n.commonDelete),
              ),
            ],
          ),
      ],
      floatingActionButton: entity == null
          ? null
          : FloatingActionButton.extended(
              onPressed: () => unawaited(
                showAiMemoryEditorSheet(
                  context,
                  ref,
                  initialEntityId: entity.entityId,
                ),
              ),
              icon: const FaIcon(FontAwesomeIcons.plus, size: 16),
              label: Text(l10n.aiMemoryAddTitle),
            ),
      children: <Widget>[
        if (entity != null) ...<Widget>[
          SettingsCardGroup(
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: <Widget>[
                        for (final kind in AiMemoryEntityKind.values)
                          ChoiceChip(
                            label: Text(
                              aiMemoryEntityKindLabel(l10n, kind.wire),
                            ),
                            selected: _kind == kind.wire,
                            onSelected: (_) =>
                                setState(() => _kind = kind.wire),
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _name,
                      decoration: InputDecoration(
                        labelText: l10n.aiMemoryEntityNameLabel,
                      ),
                      contextMenuBuilder: appTextContextMenuBuilder,
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _aliases,
                      decoration: InputDecoration(
                        labelText: l10n.aiMemoryEntityAliasesLabel,
                      ),
                      contextMenuBuilder: appTextContextMenuBuilder,
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _relation,
                      decoration: InputDecoration(
                        labelText: l10n.aiMemoryEntityRelationLabel,
                      ),
                      contextMenuBuilder: appTextContextMenuBuilder,
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _summary,
                      minLines: 2,
                      maxLines: 6,
                      decoration: InputDecoration(
                        labelText: l10n.aiMemoryEntitySummaryLabel,
                        alignLabelWithHint: true,
                      ),
                      contextMenuBuilder: appTextContextMenuBuilder,
                    ),
                    const SizedBox(height: 8),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(l10n.aiMemoryPin),
                      value: _pinned,
                      onChanged: (bool v) => setState(() => _pinned = v),
                    ),
                    if (entity.mentionCount > 0)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          [
                            l10n.aiMemoryEntityMentions(entity.mentionCount),
                            if (entity.firstSeenAt != null &&
                                entity.lastSeenAt != null)
                              '${formatAiMemoryDate(entity.firstSeenAt!)} ~ '
                                  '${formatAiMemoryDate(entity.lastSeenAt!)}',
                          ].join(' · '),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          if (memories.isNotEmpty) ...<Widget>[
            const SizedBox(height: 16),
            SettingsCardGroup(
              title: l10n.aiMemoryEntityRelatedMemories,
              children: <Widget>[
                for (final row in memories)
                  AiMemoryCard(
                    memory: row,
                    onEdit: () => unawaited(
                      showAiMemoryEditorSheet(context, ref, existing: row),
                    ),
                    onTogglePin: () => unawaited(
                      ref
                          .read(appDatabaseProvider)
                          .updateAiMemory(
                            row.memoryId,
                            pinned: !row.pinned,
                            actorKind: AiMemoryActorKind.user.wire,
                          ),
                    ),
                    onDelete: () => unawaited(
                      ref
                          .read(appDatabaseProvider)
                          .updateAiMemory(
                            row.memoryId,
                            status: AiMemoryStatus.deleted.wire,
                            logOp: AiMemoryLogOp.delete.wire,
                            actorKind: AiMemoryActorKind.user.wire,
                          ),
                    ),
                  ),
              ],
            ),
          ],
          if (_mentionedDiaries.isNotEmpty) ...<Widget>[
            const SizedBox(height: 16),
            SettingsCardGroup(
              title: l10n.aiMemoryEntityMentionedDiaries,
              children: <Widget>[
                for (final diary in _mentionedDiaries)
                  ListTile(
                    leading: FaIcon(
                      FontAwesomeIcons.bookOpen,
                      size: 14,
                      color: colors.primary,
                    ),
                    title: Text(
                      diary.title.trim().isNotEmpty
                          ? diary.title.trim()
                          : formatAiMemoryDate(diary.createdAt),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(formatAiMemoryDate(diary.createdAt)),
                    trailing: FaIcon(
                      FontAwesomeIcons.angleRight,
                      size: 14,
                      color: colors.onSurfaceVariant,
                    ),
                    onTap: () => unawaited(
                      openDiaryLinkTarget(
                        context,
                        ref,
                        DiaryLinkTarget.diary(diary.diaryId),
                      ),
                    ),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 64),
        ],
      ],
    );
  }
}
