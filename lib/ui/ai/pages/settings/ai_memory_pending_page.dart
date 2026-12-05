// AI 记忆“待确认”审核页：展示待审核的日记推断、规律候选与外部导入记忆，
// 以及针对用户亲手写记忆的更新/删除提议（P5）。
//
// 每条支持“记下来”（生效，冲突条目并排对比）与“不对”（移入已拒绝负样本，
// 后续整理不再重复提出），顶部支持“全部记住”。

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/services/ai/memory/ai_memory_types.dart';
import '../../../../core/services/app_service.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../app_surface/widgets/app_glass_field.dart';
import '../../../settings/widgets/settings_card_group.dart';
import '../../providers/ai_memory_providers.dart';
import '../../sections/settings/ai_memory_editor_sheet.dart';
import '../../viewmodels/ai_memory_labels.dart';
import '../../widgets/ai_dialogs.dart';
import '../../widgets/ai_page_scaffold.dart';

class AiMemoryPendingPage extends ConsumerWidget {
  const AiMemoryPendingPage({super.key});

  Future<void> _approve(WidgetRef ref, AiMemoryRow row) async {
    final db = ref.read(appDatabaseProvider);
    final attrs = decodeAiMemoryRowAttrs(row.attrs);
    final now = DateTime.now();

    // 若为对已有 user_written 记忆的提议（P5）：直接把提议应用到原记忆。
    if (row.status == AiMemoryStatus.active.wire &&
        (attrs.proposedContent != null ||
            attrs.proposedValidTo != null ||
            attrs.proposedForget)) {
      if (attrs.proposedForget) {
        await db.updateAiMemory(
          row.memoryId,
          status: AiMemoryStatus.deleted.wire,
          logOp: AiMemoryLogOp.delete.wire,
          actorKind: AiMemoryActorKind.user.wire,
          now: now,
        );
        return;
      }
      final cleanAttrs = AiMemoryAttrs(
        due: attrs.due,
        granularity: attrs.granularity,
        category: attrs.category,
        patternStats: attrs.patternStats,
      );
      await db.updateAiMemory(
        row.memoryId,
        content: attrs.proposedContent ?? row.content,
        validTo: attrs.proposedValidTo == null
            ? row.validTo
            : DateTime.tryParse(attrs.proposedValidTo!) ?? row.validTo,
        sensitive: row.sensitive || attrs.proposedSensitive == true,
        attrsJson: cleanAttrs.isEmpty ? '{}' : jsonEncode(cleanAttrs.toJson()),
        actorKind: AiMemoryActorKind.user.wire,
        now: now,
      );
      return;
    }

    // 若为指向原记忆的 pending 删除提议（forget_memory 命中 user_written）：
    if (attrs.conflictMemoryId != null && attrs.proposedForget) {
      final target = await db.getAiMemory(attrs.conflictMemoryId!);
      if (target != null && target.status != AiMemoryStatus.deleted.wire) {
        await db.updateAiMemory(
          target.memoryId,
          status: AiMemoryStatus.deleted.wire,
          logOp: AiMemoryLogOp.delete.wire,
          actorKind: AiMemoryActorKind.user.wire,
          now: now,
        );
      }
      await db.purgeAiMemoryNow(row.memoryId);
      return;
    }

    // 若为指向原记忆的 pending 修改提议（如 update_memory 命中 user_written 或
    // 整理中的待确认细化）：把提议的内容、敏感标记与来源应用到原记忆，并清掉临时提议行。
    if (attrs.conflictMemoryId != null &&
        (attrs.proposedContent != null || attrs.proposedValidTo != null)) {
      final target = await db.getAiMemory(attrs.conflictMemoryId!);
      if (target != null && target.status == AiMemoryStatus.active.wire) {
        final proposalSources = await db.getAiMemorySources(row.memoryId);
        final targetAttrs = decodeAiMemoryRowAttrs(target.attrs);
        final nextAttrs = attrs.category != null
            ? targetAttrs.copyWith(category: attrs.category)
            : targetAttrs;
        await db.updateAiMemory(
          target.memoryId,
          content: attrs.proposedContent ?? target.content,
          validTo: attrs.proposedValidTo == null
              ? target.validTo
              : DateTime.tryParse(attrs.proposedValidTo!) ?? target.validTo,
          sensitive:
              target.sensitive ||
              row.sensitive ||
              attrs.proposedSensitive == true,
          attrsJson: attrs.category != null
              ? (nextAttrs.isEmpty ? '{}' : jsonEncode(nextAttrs.toJson()))
              : null,
          addSources: <AiMemorySourceInput>[
            for (final s in proposalSources)
              AiMemorySourceInput(
                sourceKind: s.sourceKind,
                sourceId: s.sourceId,
                quote: s.quote,
                createdAt: s.createdAt,
              ),
          ],
          actorKind: AiMemoryActorKind.user.wire,
          now: now,
        );
        await db.purgeAiMemoryNow(row.memoryId);
        return;
      }
    }

    // 若为带冲突目标的待确认候选：激活新条并将旧条置为 superseded（双时间轴）。
    if (attrs.conflictMemoryId != null) {
      final conflict = await db.getAiMemory(attrs.conflictMemoryId!);
      if (conflict != null && conflict.status == AiMemoryStatus.active.wire) {
        await db.updateAiMemory(
          conflict.memoryId,
          status: AiMemoryStatus.superseded.wire,
          validTo: conflict.validTo ?? now,
          supersededBy: row.memoryId,
          pinned: false,
          logOp: AiMemoryLogOp.supersede.wire,
          actorKind: AiMemoryActorKind.user.wire,
          now: now,
        );
      }
    }

    final cleanAttrs = AiMemoryAttrs(
      due: attrs.due,
      granularity: attrs.granularity,
      category: attrs.category,
      patternStats: attrs.patternStats,
    );
    await db.updateAiMemory(
      row.memoryId,
      status: AiMemoryStatus.active.wire,
      attrsJson: cleanAttrs.isEmpty ? '{}' : jsonEncode(cleanAttrs.toJson()),
      actorKind: AiMemoryActorKind.user.wire,
      now: now,
    );
    if (row.entityId case final entityId?) {
      final entity = await db.getAiMemoryEntity(entityId);
      if (entity != null && entity.status == AiMemoryStatus.pending.wire) {
        await db.updateAiMemoryEntity(
          entityId,
          status: AiMemoryStatus.active.wire,
          actorKind: AiMemoryActorKind.user.wire,
          now: now,
        );
      }
    }
  }

  Future<void> _reject(WidgetRef ref, AiMemoryRow row) async {
    final db = ref.read(appDatabaseProvider);
    final attrs = decodeAiMemoryRowAttrs(row.attrs);
    final now = DateTime.now();

    if (row.status == AiMemoryStatus.active.wire &&
        (attrs.proposedContent != null ||
            attrs.proposedValidTo != null ||
            attrs.proposedForget)) {
      final cleanAttrs = AiMemoryAttrs(
        due: attrs.due,
        granularity: attrs.granularity,
        category: attrs.category,
        patternStats: attrs.patternStats,
      );
      await db.updateAiMemory(
        row.memoryId,
        attrsJson: cleanAttrs.isEmpty ? '{}' : jsonEncode(cleanAttrs.toJson()),
        actorKind: AiMemoryActorKind.user.wire,
        now: now,
      );
      return;
    }

    if (attrs.proposedForget && attrs.conflictMemoryId != null) {
      await db.purgeAiMemoryNow(row.memoryId);
      return;
    }

    await db.updateAiMemory(
      row.memoryId,
      status: AiMemoryStatus.deleted.wire,
      logOp: AiMemoryLogOp.reject.wire,
      actorKind: AiMemoryActorKind.user.wire,
      now: now,
    );
  }

  Future<void> _approveAll(WidgetRef ref, List<AiMemoryRow> rows) async {
    for (final row in rows) {
      // 删除提议绝不随“全部记住”批量执行，必须由用户在单条卡片上显式确认删除。
      if (decodeAiMemoryRowAttrs(row.attrs).proposedForget) continue;
      await _approve(ref, row);
    }
  }

  Future<void> _confirmAndApproveDelete(
    BuildContext context,
    WidgetRef ref,
    AiMemoryRow row,
  ) async {
    final l10n = context.l10n;
    final ok = await confirmAiAction(
      context,
      title: l10n.aiMemoryDeleteConfirmTitle,
      content: l10n.aiMemoryDeleteConfirmBody,
      action: l10n.commonDelete,
      destructive: true,
    );
    if (!ok || !context.mounted) return;
    await _approve(ref, row);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final all = ref.watch(aiMemoriesProvider).value ?? const <AiMemoryRow>[];
    final pendingRows = <AiMemoryRow>[
      for (final m in all)
        if (m.status == AiMemoryStatus.pending.wire ||
            (m.status == AiMemoryStatus.active.wire &&
                (decodeAiMemoryRowAttrs(m.attrs).proposedContent != null ||
                    decodeAiMemoryRowAttrs(m.attrs).proposedValidTo != null ||
                    decodeAiMemoryRowAttrs(m.attrs).proposedForget)))
          m,
    ];
    final activeById = <String, AiMemoryRow>{
      for (final m in all)
        if (m.status == AiMemoryStatus.active.wire) m.memoryId: m,
    };
    final activeByKind = <String, List<AiMemoryRow>>{};
    for (final m in all) {
      if (m.status == AiMemoryStatus.active.wire) {
        (activeByKind[m.kind] ??= <AiMemoryRow>[]).add(m);
      }
    }

    final savableRows = <AiMemoryRow>[
      for (final row in pendingRows)
        if (!decodeAiMemoryRowAttrs(row.attrs).proposedForget) row,
    ];

    return AiPageScaffold(
      title: l10n.aiMemoryPendingTitle,
      actions: <Widget>[
        if (savableRows.isNotEmpty)
          TextButton(
            onPressed: () => unawaited(_approveAll(ref, savableRows)),
            child: Text(l10n.aiMemoryApproveAll),
          ),
      ],
      children: <Widget>[
        if (pendingRows.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 56),
            child: Column(
              children: <Widget>[
                FaIcon(
                  FontAwesomeIcons.circleCheck,
                  size: 36,
                  color: colors.primary.withValues(alpha: 0.6),
                ),
                const SizedBox(height: 12),
                Text(
                  l10n.aiMemoryPendingEmpty,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          )
        else
          for (final row in pendingRows) ...<Widget>[
            _PendingItemCard(
              row: row,
              conflictPeer: _findConflictPeer(row, activeById, activeByKind),
              onApprove: () {
                if (decodeAiMemoryRowAttrs(row.attrs).proposedForget) {
                  unawaited(_confirmAndApproveDelete(context, ref, row));
                } else {
                  unawaited(_approve(ref, row));
                }
              },
              onReject: () => unawaited(_reject(ref, row)),
              onEdit: () => unawaited(
                showAiMemoryEditorSheet(context, ref, existing: row),
              ),
              onViewSources: () => unawaited(
                showAiMemorySourcesSheet(
                  context,
                  ref,
                  targetId: row.memoryId,
                  title: row.content,
                ),
              ),
            ),
            const SizedBox(height: 12),
          ],
      ],
    );
  }

  AiMemoryRow? _findConflictPeer(
    AiMemoryRow pending,
    Map<String, AiMemoryRow> activeById,
    Map<String, List<AiMemoryRow>> activeByKind,
  ) {
    final attrs = decodeAiMemoryRowAttrs(pending.attrs);
    if (attrs.conflictMemoryId case final cid?) {
      final exact = activeById[cid];
      if (exact != null && exact.memoryId != pending.memoryId) {
        return exact;
      }
    }
    final candidates = activeByKind[pending.kind];
    if (candidates == null || candidates.isEmpty) return null;
    if (pending.entityId != null) {
      for (final c in candidates) {
        if (c.memoryId != pending.memoryId && c.entityId == pending.entityId) {
          return c;
        }
      }
    }
    return null;
  }
}

class _PendingItemCard extends StatelessWidget {
  const _PendingItemCard({
    required this.row,
    required this.conflictPeer,
    required this.onApprove,
    required this.onReject,
    required this.onEdit,
    required this.onViewSources,
  });

  final AiMemoryRow row;
  final AiMemoryRow? conflictPeer;
  final VoidCallback onApprove;
  final VoidCallback onReject;
  final VoidCallback onEdit;
  final VoidCallback onViewSources;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final attrs = decodeAiMemoryRowAttrs(row.attrs);
    final isProposal =
        attrs.proposedForget ||
        attrs.proposedContent != null ||
        attrs.proposedValidTo != null;
    final originalContent =
        row.status == AiMemoryStatus.pending.wire && conflictPeer != null
        ? conflictPeer!.content
        : row.content;
    final timeLabel = aiMemoryTimeLabel(l10n, row);

    return SettingsCardGroup(
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              if (isProposal) ...<Widget>[
                Text(
                  l10n.aiToolMemoryProposalHint,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: colors.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  originalContent,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                    decoration: TextDecoration.lineThrough,
                  ),
                ),
                if (!attrs.proposedForget) ...<Widget>[
                  const SizedBox(height: 4),
                  Text(
                    attrs.proposedContent ??
                        '$originalContent (${attrs.proposedValidTo})',
                    style: theme.textTheme.bodyMedium?.copyWith(height: 1.45),
                  ),
                ],
              ] else
                Text(
                  row.content,
                  style: theme.textTheme.bodyMedium?.copyWith(height: 1.45),
                ),
              if (attrs.patternStats != null) ...<Widget>[
                const SizedBox(height: 6),
                Text(
                  attrs.patternStats!,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
              if (!isProposal && conflictPeer != null) ...<Widget>[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: colors.surfaceContainerHighest.withValues(
                      alpha: 0.6,
                    ),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        l10n.aiMemoryConflictHint,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: colors.onSurfaceVariant,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        conflictPeer!.content,
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: <Widget>[
                  AiBadge(aiMemoryKindLabel(l10n, row.kind)),
                  AiBadge(aiMemoryOriginLabel(l10n, row.origin)),
                  if (timeLabel != null) AiBadge(timeLabel),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.end,
                children: <Widget>[
                  TextButton(
                    onPressed: onViewSources,
                    child: Text(l10n.aiMemorySourcesTitle),
                  ),
                  if (!attrs.proposedForget)
                    TextButton(onPressed: onEdit, child: Text(l10n.commonEdit)),
                  OutlinedButton(
                    onPressed: onReject,
                    child: Text(l10n.aiMemoryRejectAction),
                  ),
                  if (attrs.proposedForget)
                    OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: colors.error,
                        side: BorderSide(
                          color: colors.error.withValues(alpha: 0.6),
                        ),
                      ),
                      onPressed: onApprove,
                      child: Text(l10n.commonDelete),
                    )
                  else
                    FilledButton.tonal(
                      style: AppGlassField.tonalButtonStyle(context),
                      onPressed: onApprove,
                      child: Text(l10n.aiMemorySaveAction),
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
