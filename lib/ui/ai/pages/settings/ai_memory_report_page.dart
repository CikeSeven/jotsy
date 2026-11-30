// AI 记忆整理报告页（[AiMemoryReportPage]）与修改记录页（[AiMemoryLogsPage]）。
//
// - 整理报告页：分组展示新增、更新、替代、待确认、跳过条目；支持单条撤销与整次
//   运行一键撤销（`undoAiMemoryConsolidationRun`）；同时展示“可能过时”的进行中时期
//   或状态画像（“还在进行” / “已结束”）以及本次 token 消耗与剩余日记提示。
// - 修改记录页：按时间倒序展示单条记忆或全局的修改日志。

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
import '../../models/ai_memory.dart';
import '../../providers/ai_memory_providers.dart';
import '../../sections/settings/ai_memory_editor_sheet.dart';
import '../../viewmodels/ai_memory_labels.dart';
import '../../widgets/ai_page_scaffold.dart';

class AiMemoryReportPage extends ConsumerStatefulWidget {
  const AiMemoryReportPage({
    super.key,
    required this.runId,
    required this.stats,
  });

  final String runId;
  final AiMemoryRunStats stats;

  @override
  ConsumerState<AiMemoryReportPage> createState() => _AiMemoryReportPageState();
}

class _AiMemoryReportPageState extends ConsumerState<AiMemoryReportPage> {
  bool _undone = false;
  final Set<String> _undoneMemoryIds = <String>{};
  final Set<String> _handledStaleIds = <String>{};

  Future<void> _undoAll() async {
    if (_undone) return;
    final db = ref.read(appDatabaseProvider);
    await db.undoAiMemoryConsolidationRun(widget.runId);
    if (!mounted) return;
    setState(() => _undone = true);
    await HomeHintVisibilityScope.showTrackedSnackBar(
      context: context,
      snackBar: SnackBar(content: Text(context.l10n.aiMemoryConsolidateUndone)),
    );
  }

  Future<void> _undoOne(AiMemoryRunReportItem item) async {
    if (item.memoryId.isEmpty || _undoneMemoryIds.contains(item.memoryId)) {
      return;
    }
    final db = ref.read(appDatabaseProvider);
    await db.updateAiMemory(
      item.memoryId,
      status: AiMemoryStatus.deleted.wire,
      logOp: AiMemoryLogOp.delete.wire,
      actorKind: AiMemoryActorKind.user.wire,
    );
    if (!mounted) return;
    setState(() => _undoneMemoryIds.add(item.memoryId));
  }

  Future<void> _handleStale(String memoryId, {required bool ended}) async {
    final db = ref.read(appDatabaseProvider);
    final now = DateTime.now();
    await db.updateAiMemory(
      memoryId,
      observedAt: now,
      validTo: ended ? now : null,
      actorKind: AiMemoryActorKind.user.wire,
      now: now,
    );
    if (!mounted) return;
    setState(() => _handledStaleIds.add(memoryId));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final stats = widget.stats;
    final allMemories =
        ref.watch(aiMemoriesProvider).value ?? const <AiMemoryRow>[];
    final byId = <String, AiMemoryRow>{
      for (final m in allMemories) m.memoryId: m,
    };

    List<AiMemoryRunReportItem> bucket(String name) =>
        stats.items.where((i) => i.bucket == name).toList(growable: false);

    Widget group(
      String title,
      List<AiMemoryRunReportItem> items,
      bool canUndo,
    ) {
      if (items.isEmpty) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: SettingsCardGroup(
          title: '$title (${items.length})',
          children: <Widget>[
            for (final item in items)
              ListTile(
                title: Text(item.content),
                subtitle: item.replacedContent != null
                    ? Text(
                        '${l10n.aiMemorySupersededTag}: ${item.replacedContent}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      )
                    : item.reason != null
                    ? Text(item.reason!)
                    : Text(aiMemoryKindLabel(l10n, item.kind)),
                trailing:
                    canUndo &&
                        !_undone &&
                        item.memoryId.isNotEmpty &&
                        !_undoneMemoryIds.contains(item.memoryId)
                    ? TextButton(
                        onPressed: () => unawaited(_undoOne(item)),
                        child: Text(l10n.commonUndo),
                      )
                    : null,
                onTap: item.memoryId.isEmpty
                    ? null
                    : () => unawaited(
                        showAiMemoryDetailSheet(context, ref, item.memoryId),
                      ),
              ),
          ],
        ),
      );
    }

    final staleRows = <AiMemoryRow>[
      for (final id in stats.staleMemoryIds)
        if (!_handledStaleIds.contains(id) && byId[id] != null) byId[id]!,
    ];

    return AiPageScaffold(
      title: l10n.aiMemoryConsolidateReportTitle,
      actions: <Widget>[
        if (!_undone && stats.totalChanged > 0)
          TextButton(
            onPressed: () => unawaited(_undoAll()),
            child: Text(l10n.aiMemoryConsolidateUndoAll),
          ),
      ],
      children: <Widget>[
        SettingsCardGroup(
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    l10n.aiMemoryConsolidatePendingStatus(
                      stats.diariesScanned,
                      stats.messagesScanned,
                    ),
                    style: theme.textTheme.titleSmall,
                  ),
                  if (stats.remainingDiaries > 0) ...<Widget>[
                    const SizedBox(height: 6),
                    Text(
                      l10n.aiMemoryConsolidateRemaining(stats.remainingDiaries),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                  if (stats.inputTokens + stats.outputTokens > 0) ...<Widget>[
                    const SizedBox(height: 6),
                    Text(
                      'Tokens: ${stats.inputTokens} ↑ · ${stats.outputTokens} ↓',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        if (staleRows.isNotEmpty) ...<Widget>[
          SettingsCardGroup(
            title: l10n.aiMemoryConsolidateStaleTitle,
            children: <Widget>[
              for (final row in staleRows)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(row.content, style: theme.textTheme.bodyMedium),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        children: <Widget>[
                          FilledButton.tonal(
                            style: AppGlassField.tonalButtonStyle(context),
                            onPressed: () => unawaited(
                              _handleStale(row.memoryId, ended: false),
                            ),
                            child: Text(l10n.aiMemoryConsolidateStillActive),
                          ),
                          OutlinedButton(
                            onPressed: () => unawaited(
                              _handleStale(row.memoryId, ended: true),
                            ),
                            child: Text(l10n.aiMemoryConsolidateMarkDone),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
            ],
          ),
          const SizedBox(height: 16),
        ],
        group(l10n.aiMemoryReportAdded, bucket('added'), true),
        group(l10n.aiMemoryReportUpdated, bucket('updated'), false),
        group(l10n.aiMemoryReportSuperseded, bucket('superseded'), true),
        group(l10n.aiMemoryReportPending, bucket('pending'), true),
        group(l10n.aiMemoryReportSkipped, bucket('skipped'), false),
      ],
    );
  }
}

/// 记忆修改记录页（`targetId` 为空时展示全部近期修改日志）。
class AiMemoryLogsPage extends ConsumerWidget {
  const AiMemoryLogsPage({super.key, this.targetId = ''});

  final String targetId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final logs =
        ref.watch(aiMemoryLogsProvider(targetId)).value ??
        const <AiMemoryLogRow>[];

    return AiPageScaffold(
      title: l10n.aiMemoryHistoryTitle,
      children: <Widget>[
        if (logs.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 48),
            child: Column(
              children: <Widget>[
                FaIcon(
                  FontAwesomeIcons.clockRotateLeft,
                  size: 32,
                  color: colors.onSurfaceVariant.withValues(alpha: 0.5),
                ),
                const SizedBox(height: 12),
                Text(
                  l10n.aiMemoryNoLogs,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          )
        else
          SettingsCardGroup(
            children: <Widget>[
              for (final log in logs)
                ListTile(
                  leading: FaIcon(
                    FontAwesomeIcons.clockRotateLeft,
                    size: 14,
                    color: colors.primary,
                  ),
                  title: Text(aiMemoryLogOpLabel(l10n, log.op)),
                  subtitle: Text(
                    '${l10n.formatDateTimeMinute(log.createdAt)} · ${log.actorKind}',
                  ),
                ),
            ],
          ),
      ],
    );
  }
}
