// 对话页浮岛顶栏组件（左返回岛复用 [FloatingBackIsland]，本文件提供中间标题岛与
// 右侧动作胶囊岛，统一经 [FloatingTopBarHost] 叠放于消息流之上）：
//
// - 中间浮岛（[AiChatTitleIsland]）：
//   - 空白欢迎态：30dp 圆形人设头像 + 人设名 + ▾，点按切换人设；
//   - 对话进行态：可点双行标题（第一行标题 + ▾，第二行人设 · 范围，超大字号自动
//     降级单行防溢出），点按弹出玻璃菜单（重命名、置顶 / 取消置顶、导出、删除；
//     尚未落库时提供切换人设与 AI 设置）。
//   - 始终共用同一颗 [FloatingIsland] 外壳并由内部 [AnimatedSize] 伸缩，菜单触发
//     器位于玻璃表面之内，避免把玻璃表面放进 `FadeTransition`。
// - 右侧动作胶囊（[AiChatActionsIsland]）：
//   - [FloatingActionIsland] 根据动作的 visible 状态原地展开 / 收起按钮：
//     对话态展开“新对话”；窄屏常驻“历史记录”，宽窗口常驻历史栏时空白态显示“设置”。

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../../../app/theme/expressive_motion.dart';
import '../../../../core/database/app_database.dart';
import '../../../../core/services/app_service.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../widgets/expressive_menu/expressive_menu.dart';
import '../../../widgets/floating_top_bar/floating_action_island.dart';
import '../../../widgets/floating_top_bar/floating_island.dart';
import '../../controllers/ai_chat_flows.dart';
import '../../models/ai_built_ins.dart';

/// 中间浮岛：空白欢迎态为人设切换胶囊，会话态为可点对话标题与操作菜单。
class AiChatTitleIsland extends ConsumerWidget {
  const AiChatTitleIsland({
    super.key,
    required this.title,
    required this.persona,
    required this.scopeLabel,
    required this.conversation,
    required this.blank,
    required this.onDelete,
    required this.onExport,
    required this.onSettings,
    this.onSwitchPersona,
    this.memoryOff = false,
    this.onToggleMemoryOff,
  });

  final String title;
  final AiPersonaInfo persona;
  final String scopeLabel;

  /// 当前对话；还没有发出第一句时为 null。
  final AiConversationRow? conversation;

  /// 是否处于空白欢迎态。
  final bool blank;
  final VoidCallback onDelete;
  final VoidCallback onExport;
  final VoidCallback onSettings;

  /// 切换人设回调；生成中可为 null（置灰不可切换）。
  final VoidCallback? onSwitchPersona;

  /// 本段对话是否已关闭记忆（D8）。
  final bool memoryOff;

  /// 切换本段对话是否使用记忆；记忆模块未开启或生成中时为 null。
  final VoidCallback? onToggleMemoryOff;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final row = conversation;
    final subtitleParts = <String>[
      persona.name,
      scopeLabel,
      if (memoryOff) l10n.aiChatMemoryOffBadge,
    ];
    return FloatingIsland(
      child: AnimatedSize(
        duration: ExpressiveMotion.duration(context, ExpressiveMotion.medium),
        curve: ExpressiveMotion.spatial,
        alignment: Alignment.center,
        child: blank
            ? _PersonaIslandContent(persona: persona, onTap: onSwitchPersona)
            : _ActiveTitleIslandContent(
                title: title,
                subtitle: subtitleParts.join(' · '),
                row: row,
                memoryOff: memoryOff,
                onToggleMemoryOff: onToggleMemoryOff,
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
      ),
    );
  }
}

/// 右侧动作胶囊岛：按空白 / 对话态与是否宽窗口常驻历史栏平滑展开或收起动作格。
class AiChatActionsIsland extends StatelessWidget {
  const AiChatActionsIsland({
    super.key,
    required this.docked,
    required this.blank,
    required this.onHistory,
    required this.onNewChat,
    required this.onSettings,
  });

  final bool docked;
  final bool blank;
  final VoidCallback onHistory;
  final VoidCallback onNewChat;
  final VoidCallback onSettings;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return FloatingActionIsland.buttons(
      buttons: <FloatingIslandButton>[
        FloatingIslandButton(
          id: 'newChat',
          visible: !blank,
          tooltip: l10n.aiChatNewChat,
          onPressed: onNewChat,
          icon: const FaIcon(FontAwesomeIcons.penToSquare, size: 16),
        ),
        if (!docked)
          FloatingIslandButton(
            id: 'history',
            tooltip: l10n.aiChatHistory,
            onPressed: onHistory,
            icon: const FaIcon(FontAwesomeIcons.clockRotateLeft, size: 16),
          )
        else
          FloatingIslandButton(
            id: 'settings',
            visible: blank,
            tooltip: l10n.aiChatOpenSettings,
            onPressed: onSettings,
            icon: const FaIcon(FontAwesomeIcons.gear, size: 16),
          ),
      ],
    );
  }
}

/// 欢迎态中间浮岛内的人设切换内容（30dp 头像与 48dp 胶囊端面同心）。
class _PersonaIslandContent extends StatelessWidget {
  const _PersonaIslandContent({required this.persona, required this.onTap});

  final AiPersonaInfo persona;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return InkWell(
      onTap: onTap,
      customBorder: const StadiumBorder(),
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(9, 0, 14, 0),
        child: Center(
          widthFactor: 1,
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
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  persona.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: colors.onSurface,
                  ),
                ),
              ),
              if (onTap != null) ...<Widget>[
                const SizedBox(width: 6),
                FaIcon(
                  FontAwesomeIcons.angleDown,
                  size: 11,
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

/// 进行中 / 已有消息对话的双行可点标题与玻璃动作菜单（置于浮岛内部）。
class _ActiveTitleIslandContent extends StatelessWidget {
  const _ActiveTitleIslandContent({
    required this.title,
    required this.subtitle,
    required this.row,
    required this.memoryOff,
    required this.onToggleMemoryOff,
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
  final bool memoryOff;
  final VoidCallback? onToggleMemoryOff;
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
    final scaler = MediaQuery.textScalerOf(context);
    // 48dp 胶囊在常规与中大字号下双行排布，极大字号下只留主标题防溢出。
    final twoLineHeight = scaler.scale(14.5) * 1.15 + scaler.scale(11) * 1.15;
    final showSubtitle = twoLineHeight <= 42;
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
          leadingIcon: const FaIcon(FontAwesomeIcons.fileExport),
          onPressed: onExport,
          child: Text(l10n.aiChatExport),
        ),
        if (onToggleMemoryOff != null)
          ExpressiveMenuItem(
            leadingIcon: const FaIcon(FontAwesomeIcons.brain),
            onPressed: onToggleMemoryOff,
            child: Text(memoryOff ? l10n.aiChatMemoryOn : l10n.aiChatMemoryOff),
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
      builder: (context, menu, _) => InkWell(
        onTap: menu.toggle,
        customBorder: const StadiumBorder(),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Center(
            widthFactor: 1,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: <Widget>[
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Flexible(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                          color: colors.onSurface,
                          height: 1.15,
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    FaIcon(
                      FontAwesomeIcons.angleDown,
                      size: 10,
                      color: colors.onSurfaceVariant,
                    ),
                  ],
                ),
                if (showSubtitle) ...<Widget>[
                  const SizedBox(height: 1),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontSize: 11,
                      color: colors.onSurfaceVariant,
                      height: 1.15,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
