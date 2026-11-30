// 设置 → AI 助手 → 记忆（[AiMemoryPage]，§10.1）。
//
// 只做装配：顶部总开关、整理记忆卡、待确认入口、搜索栏、按类别分组列表
// （偏好、关于我、人物与地点、时期与事件、待跟进、规律、其他、可折叠的敏感主题、
// 最近删除）、记忆选项入口与 ⋮ 菜单（导出 JSON / 导出 Markdown / 从其他 AI
// 导入 / 修改记录 / 清空全部）。业务操作委托给 `ai_memory_ui_actions.dart`。

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/services/ai/memory/ai_memory_types.dart';
import '../../../../core/services/app_service.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../app_surface/widgets/app_glass_field.dart';
import '../../../home/widgets/home_hint_visibility_scope.dart';
import '../../../settings/widgets/settings_card_group.dart';
import '../../../settings/widgets/settings_option_tiles.dart';
import '../../../widgets/expressive_loading_indicator.dart';
import '../../../widgets/expressive_menu/expressive_menu_button.dart';
import '../../../widgets/expressive_menu/expressive_menu_item.dart';
import '../../../widgets/text_selection_menu/app_text_context_menu.dart';
import '../../controllers/ai_memory_consolidation_flow.dart';
import '../../controllers/ai_memory_ui_actions.dart';
import '../../models/ai_memory.dart';
import '../../models/ai_preference_parts.dart';
import '../../providers/ai_memory_providers.dart';
import '../../providers/ai_providers.dart';
import '../../sections/settings/ai_memory_card.dart';
import '../../sections/settings/ai_memory_editor_sheet.dart';
import '../../viewmodels/ai_memory_labels.dart';
import '../../widgets/ai_page_scaffold.dart';
import 'ai_memory_entity_page.dart';
import 'ai_memory_options_page.dart';
import 'ai_memory_pending_page.dart';
import 'ai_memory_report_page.dart';

class AiMemoryPage extends ConsumerStatefulWidget {
  const AiMemoryPage({super.key});

  @override
  ConsumerState<AiMemoryPage> createState() => _AiMemoryPageState();
}

class _AiMemoryPageState extends ConsumerState<AiMemoryPage> {
  final TextEditingController _search = TextEditingController();
  String _query = '';
  bool _showSensitive = false;
  bool _showTrash = false;
  AiMemoryPendingWorkload? _workload;

  @override
  void initState() {
    super.initState();
    unawaited(_refreshWorkload());
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _refreshWorkload() async {
    final db = ref.read(appDatabaseProvider);
    final prefs = ref.read(aiPreferencesProvider);
    final w = await inspectAiMemoryPendingWorkload(database: db, prefs: prefs);
    if (mounted) setState(() => _workload = w);
  }

  void _push(Widget page) {
    unawaited(
      Navigator.of(
        context,
      ).push<void>(MaterialPageRoute<void>(builder: (_) => page)),
    );
  }

  bool _matchesQuery(AiMemoryRow row) {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return true;
    return row.content.toLowerCase().contains(q);
  }

  bool _matchesEntity(AiMemoryEntityRow entity) {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return true;
    if (entity.name.toLowerCase().contains(q)) return true;
    if (entity.summary.toLowerCase().contains(q)) return true;
    return decodeAiMemoryAliases(
      entity.aliases,
    ).any((a) => a.toLowerCase().contains(q));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final prefs = ref.watch(aiPreferencesProvider);
    final enabled = prefs.isModuleEnabled(AiModule.memory);
    final allMemories =
        ref.watch(aiMemoriesProvider).value ?? const <AiMemoryRow>[];
    final trashMemories =
        ref
            .watch(aiMemoriesByStatusProvider(AiMemoryStatus.deleted.wire))
            .value ??
        const <AiMemoryRow>[];
    final entities =
        ref.watch(aiMemoryEntitiesProvider).value ??
        const <AiMemoryEntityRow>[];
    final runs =
        ref.watch(aiMemoryRunsProvider).value ?? const <AiMemoryRunRow>[];
    final consolidation = ref.watch(aiMemoryConsolidationProvider);

    final pendingCount = allMemories
        .where(
          (m) =>
              m.status == AiMemoryStatus.pending.wire ||
              (m.status == AiMemoryStatus.active.wire &&
                  (decodeAiMemoryRowAttrs(m.attrs).proposedContent != null ||
                      decodeAiMemoryRowAttrs(m.attrs).proposedValidTo != null)),
        )
        .length;

    final visibleMemories = allMemories
        .where(
          (m) =>
              m.status != AiMemoryStatus.pending.wire &&
              m.status != AiMemoryStatus.deleted.wire &&
              _matchesQuery(m),
        )
        .toList(growable: false);
    final normalMemories = visibleMemories
        .where((m) => !m.sensitive)
        .toList(growable: false);
    final sensitiveMemories = visibleMemories
        .where((m) => m.sensitive)
        .toList(growable: false);
    final visibleEntities = entities
        .where(
          (e) => e.status != AiMemoryStatus.deleted.wire && _matchesEntity(e),
        )
        .toList(growable: false);

    List<AiMemoryRow> byKinds(Set<String> kinds) => normalMemories
        .where((m) => kinds.contains(m.kind))
        .toList(growable: false);

    final isEmptyAll =
        normalMemories.isEmpty &&
        sensitiveMemories.isEmpty &&
        visibleEntities.isEmpty &&
        _query.trim().isEmpty;

    Widget memoryTile(AiMemoryRow row, {bool trash = false}) => AiMemoryCard(
      memory: row,
      trashMode: trash,
      onEdit: trash
          ? null
          : () =>
                unawaited(showAiMemoryEditorSheet(context, ref, existing: row)),
      onTogglePin: trash
          ? null
          : () => unawaited(
              ref
                  .read(appDatabaseProvider)
                  .updateAiMemory(
                    row.memoryId,
                    pinned: !row.pinned,
                    actorKind: AiMemoryActorKind.user.wire,
                  ),
            ),
      onMarkEnded: trash
          ? null
          : () => unawaited(
              ref
                  .read(appDatabaseProvider)
                  .updateAiMemory(
                    row.memoryId,
                    validTo: DateTime.now(),
                    actorKind: AiMemoryActorKind.user.wire,
                  ),
            ),
      onArchive: trash
          ? null
          : () => unawaited(
              ref
                  .read(appDatabaseProvider)
                  .updateAiMemory(
                    row.memoryId,
                    status: AiMemoryStatus.archived.wire,
                    logOp: AiMemoryLogOp.archive.wire,
                    actorKind: AiMemoryActorKind.user.wire,
                  ),
            ),
      onViewHistory: () => _push(AiMemoryLogsPage(targetId: row.memoryId)),
      onDelete: trash
          ? null
          : () => unawaited(softDeleteAiMemoryWithUndo(context, ref, row)),
      onRestore: trash
          ? () async {
              await ref
                  .read(appDatabaseProvider)
                  .updateAiMemory(
                    row.memoryId,
                    status: AiMemoryStatus.active.wire,
                    deletedAt: null,
                    logOp: AiMemoryLogOp.restore.wire,
                    actorKind: AiMemoryActorKind.user.wire,
                  );
              if (context.mounted) {
                unawaited(
                  HomeHintVisibilityScope.showTrackedSnackBar(
                    context: context,
                    snackBar: SnackBar(
                      content: Text(l10n.aiMemoryRestoredNotice),
                    ),
                  ),
                );
              }
            }
          : null,
      onPurge: trash
          ? () => unawaited(purgeAiMemoryWithConfirm(context, ref, row))
          : null,
    );

    Widget groupSection(String title, List<AiMemoryRow> rows) {
      if (rows.isEmpty) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: SettingsCardGroup(
          title: '$title (${rows.length})',
          children: <Widget>[for (final r in rows) memoryTile(r)],
        ),
      );
    }

    final latestRun = runs.firstOrNull;

    return AiPageScaffold(
      title: l10n.aiMemoryTitle,
      actions: <Widget>[
        ExpressiveMenuButton(
          tooltip: l10n.aiMemoryTitle,
          icon: const FaIcon(FontAwesomeIcons.ellipsisVertical, size: 16),
          items: <Widget>[
            ExpressiveMenuItem(
              leadingIcon: const FaIcon(FontAwesomeIcons.fileCode),
              onPressed: () =>
                  unawaited(exportAiMemories(context, ref, asMarkdown: false)),
              child: Text(l10n.aiMemoryExportJson),
            ),
            ExpressiveMenuItem(
              leadingIcon: const FaIcon(FontAwesomeIcons.fileLines),
              onPressed: () =>
                  unawaited(exportAiMemories(context, ref, asMarkdown: true)),
              child: Text(l10n.aiMemoryExportMarkdown),
            ),
            ExpressiveMenuItem(
              leadingIcon: const FaIcon(FontAwesomeIcons.fileImport),
              onPressed: () =>
                  unawaited(runImportExternalAiMemoriesFlow(context, ref)),
              child: Text(l10n.aiMemoryImportTitle),
            ),
            ExpressiveMenuItem(
              leadingIcon: const FaIcon(FontAwesomeIcons.clockRotateLeft),
              onPressed: () => _push(const AiMemoryLogsPage()),
              child: Text(l10n.aiMemoryHistoryTitle),
            ),
            ExpressiveMenuItem(
              leadingIcon: const FaIcon(FontAwesomeIcons.trashCan),
              destructive: true,
              onPressed: () => unawaited(clearAllAiMemoriesFlow(context, ref)),
              child: Text(l10n.aiMemoryClearAll),
            ),
          ],
        ),
      ],
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => unawaited(showAiMemoryEditorSheet(context, ref)),
        icon: const FaIcon(FontAwesomeIcons.plus, size: 16),
        label: Text(l10n.aiMemoryAddTitle),
      ),
      children: <Widget>[
        SettingsCardGroup(
          children: <Widget>[
            SettingsSwitchTile(
              title: l10n.aiMemoryToggleTitle,
              subtitle: l10n.aiMemoryToggleSubtitle,
              value: enabled,
              onChanged: (bool value) => updateAiPreferences(
                ref,
                (p) => p.withModule(AiModule.memory, value),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        if (enabled) ...<Widget>[
          _ConsolidationCard(
            consolidation: consolidation,
            workload: _workload,
            latestRun: latestRun,
            onRun: () async {
              await runManualAiMemoryConsolidation(context, ref);
              if (mounted) unawaited(_refreshWorkload());
            },
            onStop: () =>
                ref.read(aiMemoryConsolidationProvider.notifier).stop(),
            onViewReport: latestRun == null
                ? null
                : () => _push(
                    AiMemoryReportPage(
                      runId: latestRun.runId,
                      stats: AiMemoryRunStats.decode(latestRun.stats),
                    ),
                  ),
          ),
          const SizedBox(height: 16),
        ],
        SettingsCardGroup(
          children: <Widget>[
            AiNavTile(
              icon: FontAwesomeIcons.inbox,
              title: l10n.aiMemoryPendingTitle,
              trailing: pendingCount > 0 ? AiBadge('$pendingCount') : null,
              onTap: () => _push(const AiMemoryPendingPage()),
            ),
            AiNavTile(
              icon: FontAwesomeIcons.sliders,
              title: l10n.aiMemoryOptionsTitle,
              onTap: () => _push(const AiMemoryOptionsPage()),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: TextField(
            controller: _search,
            decoration: InputDecoration(
              hintText: l10n.aiMemorySearchHint,
              prefixIcon: const Padding(
                padding: EdgeInsets.all(14),
                child: FaIcon(FontAwesomeIcons.magnifyingGlass, size: 15),
              ),
              suffixIcon: _query.isEmpty
                  ? null
                  : IconButton(
                      tooltip: l10n.commonClose,
                      onPressed: () {
                        _search.clear();
                        setState(() => _query = '');
                      },
                      icon: const FaIcon(FontAwesomeIcons.xmark, size: 14),
                    ),
            ),
            onChanged: (String value) => setState(() => _query = value),
            contextMenuBuilder: appTextContextMenuBuilder,
          ),
        ),
        if (isEmptyAll)
          SettingsCardGroup(
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 32,
                ),
                child: Column(
                  children: <Widget>[
                    FaIcon(
                      FontAwesomeIcons.brain,
                      size: 32,
                      color: colors.primary.withValues(alpha: 0.7),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      l10n.aiMemoryEmptyTitle,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      l10n.aiMemoryEmptySubtitle,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                        height: 1.5,
                      ),
                    ),
                    const SizedBox(height: 16),
                    FilledButton.tonal(
                      style: AppGlassField.tonalButtonStyle(context),
                      onPressed: () =>
                          unawaited(showAiMemoryEditorSheet(context, ref)),
                      child: Text(l10n.aiMemoryWriteFirst),
                    ),
                  ],
                ),
              ),
            ],
          )
        else ...<Widget>[
          groupSection(
            l10n.aiMemoryGroupPreference,
            byKinds(const <String>{'preference'}),
          ),
          groupSection(
            l10n.aiMemoryGroupProfile,
            byKinds(const <String>{'profile'}),
          ),
          if (visibleEntities.isNotEmpty || _query.trim().isEmpty) ...<Widget>[
            SettingsCardGroup(
              title: visibleEntities.isEmpty
                  ? l10n.aiMemoryGroupEntities
                  : '${l10n.aiMemoryGroupEntities} (${visibleEntities.length})',
              children: <Widget>[
                for (final e in visibleEntities)
                  AiNavTile(
                    icon: aiMemoryEntityKindIcon(e.kind),
                    title: e.name,
                    subtitle: [
                      if (e.relation != null && e.relation!.isNotEmpty)
                        e.relation!,
                      if (e.summary.isNotEmpty) e.summary,
                    ].join(' · '),
                    trailing: e.mentionCount > 0
                        ? AiBadge('${e.mentionCount}')
                        : null,
                    onTap: () =>
                        _push(AiMemoryEntityPage(entityId: e.entityId)),
                  ),
                ListTile(
                  leading: FaIcon(
                    FontAwesomeIcons.plus,
                    size: 14,
                    color: colors.primary,
                  ),
                  title: Text(
                    l10n.aiMemoryEntityAdd,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colors.primary,
                    ),
                  ),
                  onTap: () =>
                      unawaited(showAddAiMemoryEntitySheet(context, ref)),
                ),
              ],
            ),
            const SizedBox(height: 16),
          ],
          groupSection(
            l10n.aiMemoryGroupTimeline,
            byKinds(const <String>{'period', 'event'}),
          ),
          groupSection(
            l10n.aiMemoryGroupFollowup,
            byKinds(const <String>{'followup'}),
          ),
          groupSection(
            l10n.aiMemoryGroupPattern,
            byKinds(const <String>{'pattern'}),
          ),
          groupSection(
            l10n.aiMemoryGroupNote,
            byKinds(const <String>{'note', 'person', 'place', 'pet', 'org'}),
          ),
        ],
        if (sensitiveMemories.isNotEmpty) ...<Widget>[
          SettingsCardGroup(
            children: <Widget>[
              ListTile(
                leading: FaIcon(
                  FontAwesomeIcons.lock,
                  size: 15,
                  color: colors.primary,
                ),
                title: Text(
                  '${l10n.aiMemoryGroupSensitive} (${sensitiveMemories.length})',
                ),
                trailing: FaIcon(
                  _showSensitive
                      ? FontAwesomeIcons.angleUp
                      : FontAwesomeIcons.angleDown,
                  size: 14,
                  color: colors.onSurfaceVariant,
                ),
                onTap: () => setState(() => _showSensitive = !_showSensitive),
              ),
              if (_showSensitive)
                for (final r in sensitiveMemories) memoryTile(r),
            ],
          ),
          const SizedBox(height: 16),
        ],
        if (trashMemories.isNotEmpty) ...<Widget>[
          SettingsCardGroup(
            children: <Widget>[
              ListTile(
                leading: FaIcon(
                  FontAwesomeIcons.trashCan,
                  size: 15,
                  color: colors.onSurfaceVariant,
                ),
                title: Text(
                  '${l10n.aiMemoryGroupTrash} (${trashMemories.length})',
                ),
                trailing: FaIcon(
                  _showTrash
                      ? FontAwesomeIcons.angleUp
                      : FontAwesomeIcons.angleDown,
                  size: 14,
                  color: colors.onSurfaceVariant,
                ),
                onTap: () => setState(() => _showTrash = !_showTrash),
              ),
              if (_showTrash)
                for (final r in trashMemories) memoryTile(r, trash: true),
            ],
          ),
          const SizedBox(height: 16),
        ],
        const SizedBox(height: 64),
      ],
    );
  }
}

class _ConsolidationCard extends StatelessWidget {
  const _ConsolidationCard({
    required this.consolidation,
    required this.workload,
    required this.latestRun,
    required this.onRun,
    required this.onStop,
    this.onViewReport,
  });

  final AiMemoryConsolidationState consolidation;
  final AiMemoryPendingWorkload? workload;
  final AiMemoryRunRow? latestRun;
  final VoidCallback onRun;
  final VoidCallback onStop;
  final VoidCallback? onViewReport;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final lastAt = latestRun?.createdAt ?? workload?.lastRunAt;
    final subtitle = consolidation.running
        ? l10n.aiMemoryConsolidateRunning(
            consolidation.currentChunk,
            consolidation.totalChunks,
          )
        : [
            lastAt == null
                ? l10n.aiMemoryConsolidateNever
                : l10n.aiMemoryConsolidateLastRun(
                    l10n.formatDateTimeMinute(lastAt),
                  ),
            if (workload != null && !workload!.isEmpty)
              l10n.aiMemoryConsolidatePendingStatus(
                workload!.diaries.length,
                workload!.messages.length,
              ),
          ].join(' · ');

    return SettingsCardGroup(
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  FaIcon(
                    FontAwesomeIcons.wandMagicSparkles,
                    size: 16,
                    color: colors.primary,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          l10n.aiMemoryConsolidateTitle,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          subtitle,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.end,
                children: <Widget>[
                  if (onViewReport != null && !consolidation.running)
                    TextButton(
                      onPressed: onViewReport,
                      child: Text(l10n.aiMemoryViewReport),
                    ),
                  if (consolidation.running)
                    OutlinedButton.icon(
                      onPressed: onStop,
                      icon: const ExpressiveLoadingIndicator(size: 14),
                      label: Text(l10n.aiPanelStop),
                    )
                  else
                    FilledButton.tonal(
                      style: AppGlassField.tonalButtonStyle(context),
                      onPressed: onRun,
                      child: Text(l10n.aiMemoryConsolidateAction),
                    ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}
