// MCP 最近调用记录区块：展示近期外部 MCP 工具调用、涉及对象胶囊、前往与一键撤销。

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:intl/intl.dart';

import '../../../l10n/app_localizations.dart';
import '../../ai/controllers/ai_chat_links.dart';
import '../../ai/models/ai_tool_subject.dart';
import '../../ai/sections/chat/ai_subject_chips.dart';
import '../../ai/tools/ai_tool.dart';
import '../../ai/widgets/ai_page_scaffold.dart';
import '../../app_surface/widgets/app_glass_field.dart';
import '../../settings/widgets/settings_card_group.dart';
import '../controllers/mcp_undo_flow.dart';
import '../models/mcp_call_record.dart';

class McpActivitySection extends ConsumerWidget {
  const McpActivitySection({
    super.key,
    required this.history,
    required this.onClear,
  });

  final List<McpCallRecord> history;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(28, 0, 16, 6),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  l10n.mcpGroupActivity,
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: colors.primary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (history.isNotEmpty)
                TextButton(
                  onPressed: onClear,
                  style: TextButton.styleFrom(
                    foregroundColor: colors.onSurfaceVariant,
                    visualDensity: VisualDensity.compact,
                  ),
                  child: Text(l10n.mcpActivityClear),
                ),
            ],
          ),
        ),
        SettingsCardGroup(
          children: history.isEmpty
              ? <Widget>[
                  Padding(
                    padding: const EdgeInsets.all(18),
                    child: Text(
                      l10n.mcpActivityEmpty,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colors.onSurfaceVariant,
                        height: 1.5,
                      ),
                    ),
                  ),
                ]
              : <Widget>[
                  for (final record in history) _McpCallTile(record: record),
                ],
        ),
      ],
    );
  }
}

class _McpCallTile extends ConsumerWidget {
  const _McpCallTile({required this.record});

  final McpCallRecord record;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final tonal = AppGlassField.tonalButtonStyle(context);
    final compactTonalBase = FilledButton.styleFrom(
      visualDensity: VisualDensity.compact,
      padding: const EdgeInsets.symmetric(horizontal: 12),
    );
    final compactTonalStyle =
        tonal?.merge(compactTonalBase) ?? compactTonalBase;
    final isFailed = record.status == McpCallStatus.failed;
    final isUndone = record.status == McpCallStatus.undone;
    final timeText = DateFormat.Hm().format(record.calledAt);
    final metaParts = <String>[
      timeText,
      record.toolName,
      if (record.clientName != null && record.clientName!.isNotEmpty)
        record.clientName!,
    ];

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: FaIcon(
                  isFailed
                      ? FontAwesomeIcons.circleExclamation
                      : _groupIcon(record.group),
                  size: 15,
                  color: isFailed
                      ? colors.error
                      : isUndone
                      ? colors.onSurfaceVariant
                      : colors.primary,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      record.label,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                        decoration: isUndone
                            ? TextDecoration.lineThrough
                            : null,
                        color: isUndone ? colors.onSurfaceVariant : null,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      metaParts.join(' · '),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    if (record.summary != null &&
                        record.summary!.trim().isNotEmpty) ...<Widget>[
                      const SizedBox(height: 4),
                      Text(
                        record.summary!,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: isFailed
                              ? colors.error
                              : colors.onSurfaceVariant,
                        ),
                      ),
                    ] else if (isFailed &&
                        record.error != null &&
                        record.error!.trim().isNotEmpty) ...<Widget>[
                      const SizedBox(height: 4),
                      Text(
                        record.error!,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.error,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (isUndone)
                Padding(
                  padding: const EdgeInsets.only(left: 8),
                  child: AiBadge(l10n.mcpActivityUndone),
                )
              else if (record.canUndo)
                Padding(
                  padding: const EdgeInsets.only(left: 8),
                  child: FilledButton.tonal(
                    style: compactTonalStyle,
                    onPressed: () =>
                        unawaited(undoMcpCall(context, ref, record)),
                    child: Text(l10n.mcpActivityUndo),
                  ),
                )
              else if (record.navigation case final nav?)
                Padding(
                  padding: const EdgeInsets.only(left: 8),
                  child: FilledButton.tonal(
                    style: compactTonalStyle,
                    onPressed: () => unawaited(
                      openAiNavigation(context, ref, nav, conversationId: null),
                    ),
                    child: Text(l10n.mcpActivityOpenPage),
                  ),
                ),
            ],
          ),
          if (record.subjects.isNotEmpty) ...<Widget>[
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.only(left: 27),
              child: AiSubjectChips(
                subjects: record.subjects,
                onOpen: (AiToolSubject subject) => unawaited(
                  openAiSubject(context, ref, subject, conversationId: null),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  FaIconData _groupIcon(AiToolGroup group) => switch (group) {
    AiToolGroup.app => FontAwesomeIcons.circleInfo,
    AiToolGroup.diaries => FontAwesomeIcons.bookOpen,
    AiToolGroup.organize => FontAwesomeIcons.tags,
    AiToolGroup.templates => FontAwesomeIcons.layerGroup,
    AiToolGroup.calendar => FontAwesomeIcons.squareCheck,
    AiToolGroup.memory => FontAwesomeIcons.brain,
    AiToolGroup.settings => FontAwesomeIcons.sliders,
    AiToolGroup.navigation => FontAwesomeIcons.arrowUpRightFromSquare,
  };
}
