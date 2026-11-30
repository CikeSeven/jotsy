// AI 记忆管理页与回顾页的业务流程编排：手动整理、从回顾整理、JSON/Markdown
// 导出、外部 AI 导入、新增实体、清空全部与软删除撤销。

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../../core/database/app_database.dart';
import '../../../core/services/ai/ai_provider_config.dart';
import '../../../core/services/ai/memory/ai_memory_types.dart';
import '../../../core/services/app_service.dart';
import '../../../l10n/app_localizations.dart';
import '../../home/widgets/home_hint_visibility_scope.dart';
import '../../widgets/app_modal/app_modal_bottom_sheet.dart';
import '../../widgets/keyboard_visibility.dart';
import '../../widgets/text_selection_menu/app_text_context_menu.dart';
import '../models/ai_memory.dart';
import '../pages/settings/ai_memory_entity_page.dart';
import '../pages/settings/ai_memory_pending_page.dart';
import '../pages/settings/ai_memory_report_page.dart';
import '../providers/ai_memory_providers.dart';
import '../providers/ai_providers.dart';
import '../sections/settings/ai_memory_editor_sheet.dart';
import '../viewmodels/ai_chat_export.dart';
import '../viewmodels/ai_labels.dart';
import '../viewmodels/ai_memory_labels.dart';
import '../widgets/ai_dialogs.dart';
import '../widgets/ai_tap_outside_unfocus.dart';
import 'ai_chat_export_flow.dart';
import 'ai_memory_consolidation_flow.dart';
import 'ai_privacy_gate.dart';

/// 从记忆管理页触发手动整理：检查增量工作量 → 隐私确认 → 后台整理 → 打开报告页。
Future<void> runManualAiMemoryConsolidation(
  BuildContext context,
  WidgetRef ref, {
  DateTime? rangeStart,
  DateTime? rangeEnd,
  DiaryListScope? diaryScope,
  bool updateWatermark = true,
}) async {
  final l10n = context.l10n;
  final prefs = ref.read(aiPreferencesProvider);
  final service = await ref.read(aiServiceProvider.future);
  if (!context.mounted) return;
  final model = service.resolve(AiTaskKind.memory);
  if (model == null) {
    _hint(context, l10n.aiErrorNotConfigured);
    return;
  }
  final db = ref.read(appDatabaseProvider);
  final workload = await inspectAiMemoryPendingWorkload(
    database: db,
    prefs: prefs,
    rangeStart: rangeStart,
    rangeEnd: rangeEnd,
    scope: diaryScope ?? DiaryListScope.all,
    ignoreWatermark: !updateWatermark,
  );
  if (!context.mounted) return;
  if (workload.isEmpty) {
    _hint(context, l10n.aiMemoryConsolidateEmpty);
    return;
  }
  final ok = await confirmAiSend(
    context,
    ref,
    model: model,
    summary: AiSendSummary(
      words: workload.totalWords,
      entries: workload.diaries.length,
    ),
  );
  if (!ok || !context.mounted) return;
  // 若二次裁决所用的对话模型与抽取模型位于不同主机，同样先请用户确认；
  // 用户未批准第二主机时，二次裁决改用已确认的抽取模型，绝不静默发往未确认主机。
  final chatModel = service.resolve(AiTaskKind.chat);
  AiResolvedModel confirmedReconcileModel = model;
  if (chatModel != null) {
    if (chatModel.provider.host == model.provider.host) {
      confirmedReconcileModel = chatModel;
    } else {
      final okChat = await confirmAiSend(
        context,
        ref,
        model: chatModel,
        summary: AiSendSummary(
          words: workload.totalWords,
          entries: workload.diaries.length,
        ),
      );
      if (!context.mounted) return;
      if (okChat) {
        confirmedReconcileModel = chatModel;
      }
    }
  }
  final locale = Localizations.localeOf(context);
  final outcome = await ref
      .read(aiMemoryConsolidationProvider.notifier)
      .run(
        locale: locale,
        workload: workload,
        updateWatermark: updateWatermark,
        reconcileModel: confirmedReconcileModel,
      );
  if (!context.mounted || outcome == null) return;
  if (outcome.error != null) {
    _hint(context, aiErrorMessage(l10n, outcome.error!));
    return;
  }
  await Navigator.of(context).push<void>(
    MaterialPageRoute<void>(
      builder: (_) =>
          AiMemoryReportPage(runId: outcome.runId, stats: outcome.stats),
    ),
  );
}

/// 导出 AI 记忆为 JSON（`jotsy-ai-memory` v1）或 Markdown。
Future<void> exportAiMemories(
  BuildContext context,
  WidgetRef ref, {
  required bool asMarkdown,
}) async {
  final l10n = context.l10n;
  final db = ref.read(appDatabaseProvider);
  final memories = await db.getAllAiMemories();
  final entities = await db.getAllAiMemoryEntities();
  final targetIds = <String>[
    for (final m in memories) m.memoryId,
    for (final e in entities) e.entityId,
  ];
  final sourcesMap = await db.getAiMemorySourcesMap(targetIds);
  final diaryIds = <String>{
    for (final list in sourcesMap.values)
      for (final s in list)
        if (s.sourceKind == AiMemorySourceKind.diary.wire) s.sourceId,
  };
  final diaryMeta = <String, AiMemoryExportDiaryMeta>{};
  for (final dId in diaryIds) {
    final row = await db.getAiDiary(dId);
    if (row != null) {
      diaryMeta[dId] = AiMemoryExportDiaryMeta(
        diaryId: row.diaryId,
        title: row.title,
        createdAt: row.createdAt,
      );
    }
  }
  if (!context.mounted) return;
  final now = DateTime.now();
  final stamp = formatAiMemoryDate(now);
  if (asMarkdown) {
    final md = buildAiMemoryExportMarkdown(
      memories: memories,
      entities: entities,
      title: l10n.aiMemoryTitle,
      entitiesHeading: l10n.aiMemoryGroupEntities,
      kindLabel: (k) => aiMemoryKindLabel(l10n, k),
      originLabel: (o) => aiMemoryOriginLabel(l10n, o),
    );
    await saveAiChatExport(
      context,
      text: md,
      fileName: 'jotsy-ai-memories-$stamp.md',
      format: AiChatExportFormat.markdown,
    );
  } else {
    final jsonText = buildAiMemoryExportJson(
      memories: memories,
      entities: entities,
      sourcesByTarget: sourcesMap,
      diaryMeta: diaryMeta,
      exportedAt: now,
    );
    await saveAiChatExport(
      context,
      text: jsonText,
      fileName: 'jotsy-ai-memories-$stamp.json',
      format: AiChatExportFormat.json,
    );
  }
}

/// 从其他 AI 粘贴导入记忆并打开待确认页。
Future<void> runImportExternalAiMemoriesFlow(
  BuildContext context,
  WidgetRef ref,
) async {
  final count = await showAiMemoryImportSheet(context, ref);
  if (!context.mounted || count == null) return;
  _hint(context, context.l10n.aiMemoryImportDone(count));
  if (count > 0) {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(builder: (_) => const AiMemoryPendingPage()),
    );
  }
}

/// 清空全部 AI 记忆（二次确认）。
Future<void> clearAllAiMemoriesFlow(BuildContext context, WidgetRef ref) async {
  final l10n = context.l10n;
  final ok = await confirmAiAction(
    context,
    title: l10n.aiMemoryClearAllConfirmTitle,
    content: l10n.aiMemoryClearAllConfirmBody,
    action: l10n.commonDelete,
    destructive: true,
  );
  if (!ok || !context.mounted) return;
  await ref.read(appDatabaseProvider).clearAllAiMemories();
  if (!context.mounted) return;
  _hint(context, l10n.aiMemoryCleared);
}

/// 软删除单条记忆并附带撤销提示条（`persist: false`）。
Future<void> softDeleteAiMemoryWithUndo(
  BuildContext context,
  WidgetRef ref,
  AiMemoryRow row,
) async {
  final l10n = context.l10n;
  final db = ref.read(appDatabaseProvider);
  final prevStatus = row.status;
  await db.updateAiMemory(
    row.memoryId,
    status: AiMemoryStatus.deleted.wire,
    logOp: AiMemoryLogOp.delete.wire,
    actorKind: AiMemoryActorKind.user.wire,
  );
  if (!context.mounted) return;
  await HomeHintVisibilityScope.showTrackedSnackBar(
    context: context,
    snackBar: SnackBar(
      persist: false,
      content: Text(l10n.aiMemoryDeletedNotice),
      action: SnackBarAction(
        label: l10n.commonUndo,
        onPressed: () => unawaited(
          db.updateAiMemory(
            row.memoryId,
            status: prevStatus,
            deletedAt: null,
            logOp: AiMemoryLogOp.restore.wire,
            actorKind: AiMemoryActorKind.user.wire,
          ),
        ),
      ),
    ),
  );
}

/// 立即彻底清除一条最近删除中的记忆（二次确认）。
Future<void> purgeAiMemoryWithConfirm(
  BuildContext context,
  WidgetRef ref,
  AiMemoryRow row,
) async {
  final l10n = context.l10n;
  final ok = await confirmAiAction(
    context,
    title: l10n.aiMemoryPurgeConfirmTitle,
    content: l10n.aiMemoryPurgeConfirmBody,
    action: l10n.aiMemoryPurgeNow,
    destructive: true,
  );
  if (!ok || !context.mounted) return;
  await ref.read(appDatabaseProvider).purgeAiMemoryNow(row.memoryId);
}

/// 新增人物/地点/宠物/组织实体并进入详情页。
Future<void> showAddAiMemoryEntitySheet(
  BuildContext context,
  WidgetRef ref,
) async {
  final nameCtrl = TextEditingController();
  final relationCtrl = TextEditingController();
  var kind = AiMemoryEntityKind.person;
  final created = await showAppModalBottomSheet<String>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    showDragHandle: true,
    constraints: const BoxConstraints(maxWidth: 520),
    builder: (BuildContext sheetContext) => AiTapOutsideUnfocus(
      child: KeyboardInsetPadding(
        child: StatefulBuilder(
          builder: (BuildContext ctx, StateSetter setLocal) {
            final l10n = ctx.l10n;
            final colors = Theme.of(ctx).colorScheme;
            return SafeArea(
              top: false,
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Text(
                      l10n.aiMemoryEntityAdd,
                      style: Theme.of(ctx).textTheme.titleLarge?.copyWith(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: <Widget>[
                        for (final k in AiMemoryEntityKind.values)
                          ChoiceChip(
                            avatar: FaIcon(
                              aiMemoryEntityKindIcon(k.wire),
                              size: 13,
                            ),
                            label: Text(aiMemoryEntityKindLabel(l10n, k.wire)),
                            selected: kind == k,
                            onSelected: (_) => setLocal(() => kind = k),
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: nameCtrl,
                      autofocus: true,
                      decoration: InputDecoration(
                        labelText: l10n.aiMemoryEntityNameLabel,
                      ),
                      contextMenuBuilder: appTextContextMenuBuilder,
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: relationCtrl,
                      decoration: InputDecoration(
                        labelText: l10n.aiMemoryEntityRelationLabel,
                      ),
                      contextMenuBuilder: appTextContextMenuBuilder,
                    ),
                    const SizedBox(height: 14),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: <Widget>[
                        TextButton(
                          style: TextButton.styleFrom(
                            foregroundColor: colors.onSurfaceVariant,
                          ),
                          onPressed: () => Navigator.of(ctx).pop(),
                          child: Text(l10n.commonCancel),
                        ),
                        const SizedBox(width: 8),
                        FilledButton(
                          onPressed: () async {
                            final name = nameCtrl.text.trim();
                            if (name.isEmpty) return;
                            final id = await ref
                                .read(appDatabaseProvider)
                                .createAiMemoryEntity(
                                  kind: kind.wire,
                                  name: name,
                                  relation: relationCtrl.text.trim().isEmpty
                                      ? null
                                      : relationCtrl.text.trim(),
                                  origin: AiMemoryOrigin.userWritten.wire,
                                  actorKind: AiMemoryActorKind.user.wire,
                                );
                            if (ctx.mounted) Navigator.of(ctx).pop(id);
                          },
                          child: Text(l10n.commonSave),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    ),
  );
  nameCtrl.dispose();
  relationCtrl.dispose();
  if (created == null || !context.mounted) return;
  await Navigator.of(context).push<void>(
    MaterialPageRoute<void>(
      builder: (_) => AiMemoryEntityPage(entityId: created),
    ),
  );
}

void _hint(BuildContext context, String message) {
  unawaited(
    HomeHintVisibilityScope.showTrackedSnackBar(
      context: context,
      snackBar: SnackBar(content: Text(message)),
    ),
  );
}
