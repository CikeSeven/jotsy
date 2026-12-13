// 展示当前 MCP 开放的全部内置 AI 工具（按领域分组 + 只读/修改/删除/前往徽标）。

import 'package:flutter/material.dart';

import '../../../l10n/app_localizations.dart';
import '../../ai/tools/ai_tool.dart';
import '../../widgets/app_modal/app_modal_bottom_sheet.dart';

Future<void> showMcpToolsSheet(
  BuildContext context, {
  required List<AiTool> tools,
}) {
  return showAppModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    constraints: const BoxConstraints(maxWidth: 640),
    builder: (BuildContext sheetContext) => _McpToolsSheet(tools: tools),
  );
}

class _McpToolsSheet extends StatelessWidget {
  const _McpToolsSheet({required this.tools});

  final List<AiTool> tools;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final grouped = <AiToolGroup, List<AiTool>>{};
    for (final tool in tools) {
      grouped.putIfAbsent(tool.group, () => <AiTool>[]).add(tool);
    }

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.82,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 4),
            child: Text(
              l10n.mcpToolsSheetTitle(tools.length),
              style: theme.textTheme.titleLarge?.copyWith(
                fontSize: 20,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
            child: Text(
              l10n.mcpToolsSheetSubtitle,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
                height: 1.4,
              ),
            ),
          ),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
              children: <Widget>[
                for (final group in AiToolGroup.values)
                  if (grouped[group] case final list?
                      when list.isNotEmpty) ...<Widget>[
                    Padding(
                      padding: const EdgeInsets.only(top: 12, bottom: 6),
                      child: Text(
                        '${_groupTitle(l10n, group)} (${list.length})',
                        style: theme.textTheme.titleSmall?.copyWith(
                          color: colors.primary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    for (final tool in list) _ToolRow(tool: tool),
                  ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _groupTitle(AppLocalizations l10n, AiToolGroup group) =>
      switch (group) {
        AiToolGroup.app => l10n.mcpToolGroupApp,
        AiToolGroup.diaries => l10n.mcpToolGroupDiaries,
        AiToolGroup.organize => l10n.mcpToolGroupOrganize,
        AiToolGroup.templates => l10n.mcpToolGroupTemplates,
        AiToolGroup.calendar => l10n.mcpToolGroupCalendar,
        AiToolGroup.memory => l10n.mcpToolGroupMemory,
        AiToolGroup.settings => l10n.mcpToolGroupSettings,
        AiToolGroup.navigation => l10n.mcpToolGroupNavigation,
      };
}

class _ToolRow extends StatelessWidget {
  const _ToolRow({required this.tool});

  final AiTool tool;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final (badgeLabel, badgeBg, badgeFg) = switch (tool.effect) {
      AiToolEffect.read => (
        l10n.mcpToolBadgeRead,
        colors.surfaceContainerHighest,
        colors.onSurfaceVariant,
      ),
      AiToolEffect.navigate => (
        l10n.mcpToolBadgeNavigate,
        colors.secondaryContainer,
        colors.onSecondaryContainer,
      ),
      AiToolEffect.write => (
        l10n.mcpToolBadgeWrite,
        colors.primaryContainer,
        colors.onPrimaryContainer,
      ),
      AiToolEffect.destructive => (
        l10n.mcpToolBadgeDelete,
        colors.errorContainer,
        colors.onErrorContainer,
      ),
    };

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Flexible(
                      child: Text(
                        tool.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontFamily: 'monospace',
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 1.5,
                      ),
                      decoration: BoxDecoration(
                        color: badgeBg,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        badgeLabel,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: badgeFg,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  tool.label(l10n, const <String, Object?>{}),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
