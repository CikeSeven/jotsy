// 单条 AI 记忆卡片组件：展示正文、来源、定性把握度、时间段、来源条数与 ⋮ 菜单。
//
// 仅负责展示与分发操作，具体写库与弹层交给调用方。

import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/services/ai/memory/ai_memory_types.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../widgets/expressive_menu/expressive_menu_button.dart';
import '../../../widgets/expressive_menu/expressive_menu_item.dart';
import '../../viewmodels/ai_memory_labels.dart';
import '../../widgets/ai_page_scaffold.dart';

class AiMemoryCard extends StatelessWidget {
  const AiMemoryCard({
    super.key,
    required this.memory,
    this.sourceCount = 0,
    this.trashMode = false,
    this.onTap,
    this.onEdit,
    this.onTogglePin,
    this.onMarkEnded,
    this.onArchive,
    this.onDelete,
    this.onRestore,
    this.onPurge,
    this.onViewSources,
    this.onViewHistory,
  });

  final AiMemoryRow memory;
  final int sourceCount;
  final bool trashMode;
  final VoidCallback? onTap;
  final VoidCallback? onEdit;
  final VoidCallback? onTogglePin;
  final VoidCallback? onMarkEnded;
  final VoidCallback? onArchive;
  final VoidCallback? onDelete;
  final VoidCallback? onRestore;
  final VoidCallback? onPurge;
  final VoidCallback? onViewSources;
  final VoidCallback? onViewHistory;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final timeLabel = aiMemoryTimeLabel(l10n, memory);
    final confLabel = aiMemoryConfidenceLabel(l10n, memory);
    final isSuspended = memory.status == AiMemoryStatus.suspended.wire;
    final isSuperseded = memory.status == AiMemoryStatus.superseded.wire;
    final isArchived = memory.status == AiMemoryStatus.archived.wire;
    final canMarkEnded =
        memory.kind == AiMemoryKind.period.wire &&
        memory.validTo == null &&
        memory.status == AiMemoryStatus.active.wire;

    final menuItems = <Widget>[
      if (trashMode) ...<Widget>[
        if (onRestore != null)
          ExpressiveMenuItem(
            leadingIcon: const FaIcon(FontAwesomeIcons.rotateLeft),
            onPressed: onRestore,
            child: Text(l10n.aiMemoryRestore),
          ),
        if (onPurge != null)
          ExpressiveMenuItem(
            leadingIcon: const FaIcon(FontAwesomeIcons.trashCan),
            destructive: true,
            onPressed: onPurge,
            child: Text(l10n.aiMemoryPurgeNow),
          ),
      ] else ...<Widget>[
        if (onEdit != null)
          ExpressiveMenuItem(
            leadingIcon: const FaIcon(FontAwesomeIcons.pen),
            onPressed: onEdit,
            child: Text(l10n.commonEdit),
          ),
        if (onTogglePin != null)
          ExpressiveMenuItem(
            leadingIcon: const FaIcon(FontAwesomeIcons.thumbtack),
            onPressed: onTogglePin,
            child: Text(memory.pinned ? l10n.aiMemoryUnpin : l10n.aiMemoryPin),
          ),
        if (canMarkEnded && onMarkEnded != null)
          ExpressiveMenuItem(
            leadingIcon: const FaIcon(FontAwesomeIcons.circleCheck),
            onPressed: onMarkEnded,
            child: Text(l10n.aiMemoryMarkEnded),
          ),
        if (onArchive != null && !isArchived)
          ExpressiveMenuItem(
            leadingIcon: const FaIcon(FontAwesomeIcons.boxArchive),
            onPressed: onArchive,
            child: Text(l10n.aiMemoryArchive),
          ),
        if (onViewHistory != null)
          ExpressiveMenuItem(
            leadingIcon: const FaIcon(FontAwesomeIcons.clockRotateLeft),
            onPressed: onViewHistory,
            child: Text(l10n.aiMemoryHistoryTitle),
          ),
        if (onDelete != null)
          ExpressiveMenuItem(
            leadingIcon: const FaIcon(FontAwesomeIcons.trashCan),
            destructive: true,
            onPressed: onDelete,
            child: Text(l10n.commonDelete),
          ),
      ],
    ];

    return InkWell(
      onTap: onTap ?? onEdit,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    memory.content,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      height: 1.45,
                      color: isSuspended || isSuperseded
                          ? colors.onSurfaceVariant
                          : colors.onSurface,
                      decoration: isSuperseded
                          ? TextDecoration.lineThrough
                          : null,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: <Widget>[
                      if (memory.pinned)
                        FaIcon(
                          FontAwesomeIcons.thumbtack,
                          size: 11,
                          color: colors.primary,
                        ),
                      AiBadge(aiMemoryOriginLabel(l10n, memory.origin)),
                      if (confLabel != null &&
                          memory.origin != AiMemoryOrigin.userWritten.wire &&
                          memory.origin != AiMemoryOrigin.userSaid.wire)
                        AiBadge(confLabel),
                      if (timeLabel != null) AiBadge(timeLabel),
                      if (isSuspended) AiBadge(l10n.aiMemorySuspendedHint),
                      if (isSuperseded) AiBadge(l10n.aiMemorySupersededTag),
                      if (isArchived) AiBadge(l10n.aiMemoryArchivedTag),
                      if (sourceCount > 0 && onViewSources != null)
                        InkWell(
                          borderRadius: BorderRadius.circular(999),
                          onTap: onViewSources,
                          child: AiBadge(
                            l10n.aiMemorySourcesCount(sourceCount),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            if (menuItems.isNotEmpty)
              ExpressiveMenuButton(
                tooltip: l10n.commonEdit,
                icon: FaIcon(
                  FontAwesomeIcons.ellipsisVertical,
                  size: 14,
                  color: colors.onSurfaceVariant,
                ),
                items: menuItems,
              ),
          ],
        ),
      ),
    );
  }
}
