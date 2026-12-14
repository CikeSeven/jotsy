// 撤销一次 MCP 工具调用做出的改动。
//
// 职责边界：
// - 直接复用内置 AI 工具的 `AiTool.undo` 与冲突确认口径（`AiUndoConflict`），
//   撤销期间登记 `EditingSessionRegistry` 避免与正在进行的同步/写入冲突；
// - 防重入（同一条记录在撤销过程中禁止重复触发）；
// - 完成后更新控制器历史状态并经 `HomeHintVisibilityScope.showTrackedSnackBar` 提示。

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/editing_session_registry.dart';
import '../../../l10n/app_localizations.dart';
import '../../ai/tools/ai_tool.dart';
import '../../ai/tools/ai_tool_registry.dart';
import '../../ai/widgets/ai_dialogs.dart';
import '../../home/widgets/home_hint_visibility_scope.dart';
import '../models/mcp_call_record.dart';
import '../providers/mcp_providers.dart';

final Set<String> _undoingRecordIds = <String>{};

Future<void> undoMcpCall(
  BuildContext context,
  WidgetRef ref,
  McpCallRecord record,
) async {
  if (!record.canUndo || !_undoingRecordIds.add(record.id)) return;
  String? failure;
  var undone = false;
  final lease = EditingSessionRegistry.instance.beginEditing('mcp-undo');
  try {
    final l10n = context.l10n;
    final container = ProviderScope.containerOf(context, listen: false);
    final tool = aiToolByName(record.toolName);
    if (tool == null) return;

    try {
      try {
        await tool.undo(container, record.undo!, force: false);
        undone = true;
      } on AiUndoConflict {
        if (!context.mounted) return;
        final overwrite = await confirmAiAction(
          context,
          title: l10n.aiAgentUndoConflictTitle,
          content: l10n.aiAgentUndoConflictBody,
          action: l10n.aiAgentUndoConflictAction,
          destructive: true,
        );
        if (!overwrite) return;
        await tool.undo(container, record.undo!, force: true);
        undone = true;
      }
    } catch (error) {
      failure = '$error';
    }

    if (undone) {
      ref.read(mcpServerControllerProvider).markCallUndone(record.id);
    }
  } finally {
    // 写库完成后立即释放编辑租约，不要等纯提示型 SnackBar 消失才释放。
    lease.end();
    _undoingRecordIds.remove(record.id);
  }
  if (!context.mounted) return;
  final l10n = context.l10n;
  final text = failure != null
      ? l10n.aiAgentUndoFailed(failure)
      : undone
      ? l10n.aiAgentUndone(1)
      : null;
  if (text == null) return;
  unawaited(
    HomeHintVisibilityScope.showTrackedSnackBar(
      context: context,
      snackBar: SnackBar(content: Text(text)),
    ),
  );
}
