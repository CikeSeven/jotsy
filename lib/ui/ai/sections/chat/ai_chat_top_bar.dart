// 对话页顶栏（重设计版）：
// - 空白欢迎态：`<` 返回 + 人设切换胶囊（30dp 头像 + 人设名 + ▾）+ 右侧历史记录
//   （宽窗口历史栏常驻时隐藏，改放 AI 设置入口）；
// - 对话进行态：`<` 返回 + 可点双行标题（第一行标题 + ▾，第二行人设 · 范围），
//   点击标题弹出玻璃菜单（重命名、置顶 / 取消置顶、切换人设、导出对话、删除）+
//   右侧新对话 + 历史记录（宽窗口常驻时隐藏）。

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../../../app/theme/app_breakpoints.dart';
import '../../../../core/database/app_database.dart';
import '../../../../core/services/app_service.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../widgets/app_top_bar.dart';
import '../../../widgets/expressive_menu/expressive_menu.dart';
import '../../controllers/ai_chat_flows.dart';
import '../../models/ai_built_ins.dart';

class AiChatTopBar extends ConsumerWidget implements PreferredSizeWidget {
  const AiChatTopBar({
    super.key,
    required this.title,
    required this.persona,
    required this.scopeLabel,
    required this.conversation,
    required this.docked,
    required this.blank,
    required this.onHistory,
    required this.onNewChat,
    required this.onDelete,
    required this.onExport,
    required this.onSettings,
    this.onSwitchPersona,
  });

  final String title;
  final AiPersonaInfo persona;
  final String scopeLabel;

  /// 当前对话；还没有发出第一句时为 null。
  final AiConversationRow? conversation;

  /// 宽窗口：历史栏常驻，不放历史按钮。
  final bool docked;

  /// 是否处于空白欢迎态。
  final bool blank;
  final VoidCallback onHistory;
  final VoidCallback onNewChat;
  final VoidCallback onDelete;
  final VoidCallback onExport;
  final VoidCallback onSettings;

  /// 切换人设回调；生成中可为 null（置灰不可切换）。
  final VoidCallback? onSwitchPersona;

  @override
  Size get preferredSize => const Size.fromHeight(64);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final row = conversation;
    return AppTopBar(
      contentMaxWidth: docked ? null : AppContentWidth.reading,
      leading: IconButton(
        tooltip: l10n.commonBack,
        onPressed: () => Navigator.of(context).maybePop(),
        icon: const FaIcon(FontAwesomeIcons.angleLeft, size: 18),
      ),
      title: blank
          ? _PersonaTitlePill(persona: persona, onTap: onSwitchPersona)
          : _ActiveTitleMenu(
              title: title,
              subtitle: '${persona.name} · $scopeLabel',
              row: row,
              onRename: row == null
                  ? null
                  : () => unawaited(renameAiConversation(context, ref, row)),
              onTogglePin: row == null
                  ? null
                  : () => unawaited(
                      ref
                          .read(appDatabaseProvider)
                          .updateAiConversation(
                            row.conversationId,
                            pinned: !row.pinned,
                          ),
                    ),
              onSwitchPersona: onSwitchPersona,
              onExport: row == null ? null : onExport,
              onDelete: row == null ? null : onDelete,
              onSettings: onSettings,
            ),
      actions: <Widget>[
        if (!blank)
          IconButton(
            tooltip: l10n.aiChatNewChat,
            onPressed: onNewChat,
            icon: const FaIcon(FontAwesomeIcons.penToSquare, size: 16),
          ),
        if (!docked)
          IconButton(
            tooltip: l10n.aiChatHistory,
            onPressed: onHistory,
            icon: const FaIcon(FontAwesomeIcons.clockRotateLeft, size: 16),
          )
        else if (blank)
          IconButton(
            tooltip: l10n.aiChatOpenSettings,
            onPressed: onSettings,
            icon: const FaIcon(FontAwesomeIcons.gear, size: 16),
          ),
      ],
    );
  }
}

/// 欢迎态顶栏的人设切换胶囊。
class _PersonaTitlePill extends StatelessWidget {
  const _PersonaTitlePill({required this.persona, required this.onTap});

  final AiPersonaInfo persona;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Material(
      color: Colors.transparent,
      shape: const StadiumBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              DecoratedBox(
                decoration: BoxDecoration(
                  color: colors.primaryContainer,
                  shape: BoxShape.circle,
                ),
                child: SizedBox.square(
                  dimension: 30,
                  child: Center(
                    child: Text(
                      persona.emoji,
                      style: const TextStyle(fontSize: 15, height: 1),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 9),
              Flexible(
                child: Text(
                  persona.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.2,
                  ),
                ),
              ),
              if (onTap != null) ...<Widget>[
                const SizedBox(width: 6),
                FaIcon(
                  FontAwesomeIcons.angleDown,
                  size: 12,
                  color: colors.onSurfaceVariant,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// 进行中 / 已有消息对话的双行可点标题与玻璃动作菜单。
class _ActiveTitleMenu extends StatelessWidget {
  const _ActiveTitleMenu({
    required this.title,
    required this.subtitle,
    required this.row,
    required this.onRename,
    required this.onTogglePin,
    required this.onSwitchPersona,
    required this.onExport,
    required this.onDelete,
    required this.onSettings,
  });

  final String title;
  final String subtitle;
  final AiConversationRow? row;
  final VoidCallback? onRename;
  final VoidCallback? onTogglePin;
  final VoidCallback? onSwitchPersona;
  final VoidCallback? onExport;
  final VoidCallback? onDelete;
  final VoidCallback onSettings;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final menuChildren = <Widget>[
      if (row != null) ...<Widget>[
        ExpressiveMenuItem(
          leadingIcon: const FaIcon(FontAwesomeIcons.pen),
          onPressed: onRename,
          child: Text(l10n.aiChatRename),
        ),
        ExpressiveMenuItem(
          leadingIcon: const FaIcon(FontAwesomeIcons.thumbtack),
          onPressed: onTogglePin,
          child: Text(row!.pinned ? l10n.aiChatUnpin : l10n.aiChatPin),
        ),
        ExpressiveMenuItem(
          leadingIcon: const FaIcon(FontAwesomeIcons.faceSmile),
          onPressed: onSwitchPersona,
          child: Text(l10n.aiChatSwitchPersona),
        ),
        ExpressiveMenuItem(
          leadingIcon: const FaIcon(FontAwesomeIcons.fileExport),
          onPressed: onExport,
          child: Text(l10n.aiChatExport),
        ),
        const ExpressiveMenuDivider(),
        ExpressiveMenuItem(
          leadingIcon: const FaIcon(FontAwesomeIcons.trashCan),
          destructive: true,
          onPressed: onDelete,
          child: Text(l10n.commonDelete),
        ),
      ] else ...<Widget>[
        ExpressiveMenuItem(
          leadingIcon: const FaIcon(FontAwesomeIcons.faceSmile),
          onPressed: onSwitchPersona,
          child: Text(l10n.aiChatSwitchPersona),
        ),
        ExpressiveMenuItem(
          leadingIcon: const FaIcon(FontAwesomeIcons.gear),
          onPressed: onSettings,
          child: Text(l10n.aiChatOpenSettings),
        ),
      ],
    ];
    return ExpressiveMenuAnchor(
      placement: ExpressiveMenuPlacement.start,
      menuChildren: menuChildren,
      builder: (context, menu, _) => Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: menu.toggle,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Flexible(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontSize: 16.5,
                          fontWeight: FontWeight.w700,
                          height: 1.2,
                        ),
                      ),
                    ),
                    const SizedBox(width: 5),
                    FaIcon(
                      FontAwesomeIcons.angleDown,
                      size: 11,
                      color: colors.onSurfaceVariant,
                    ),
                  ],
                ),
                const SizedBox(height: 1),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontSize: 12,
                    color: colors.onSurfaceVariant,
                    height: 1.2,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
