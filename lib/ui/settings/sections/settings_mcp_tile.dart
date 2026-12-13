import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../mcp/models/mcp_server_state.dart';
import '../../mcp/pages/mcp_settings_page.dart';
import '../../mcp/providers/mcp_providers.dart';
import '../widgets/settings_nav_tile.dart';

/// 设置首页末尾分组里的“MCP 服务”入口（功能管理开启且本平台支持时出现）。
///
/// 副标题实时反映本地 HTTP 服务的运行状态（未启动 / 运行中 · 端口 N / 启动失败）。
class SettingsMcpTile extends ConsumerWidget {
  const SettingsMcpTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final controller = ref.watch(mcpServerControllerProvider);
    final config = ref.watch(mcpConfigProvider);
    return ValueListenableBuilder<McpServerState>(
      valueListenable: controller.state,
      builder: (BuildContext context, McpServerState state, Widget? child) {
        final colors = Theme.of(context).colorScheme;
        final String subtitle;
        Color? subtitleColor;
        switch (state.status) {
          case McpServerStatus.running:
            subtitle = l10n.mcpEntrySubtitleRunning(
              state.boundPort ?? config.port,
            );
            subtitleColor = colors.primary;
          case McpServerStatus.starting:
            subtitle = l10n.mcpStatusStarting;
          case McpServerStatus.error:
            subtitle = l10n.mcpEntrySubtitleError;
            subtitleColor = colors.error;
          case McpServerStatus.stopped:
            subtitle = l10n.mcpEntrySubtitleStopped;
        }
        return SettingsNavTile(
          icon: FontAwesomeIcons.plug,
          title: l10n.mcpSettingsTitle,
          subtitle: subtitle,
          subtitleColor: subtitleColor,
          onTap: () {
            Navigator.of(context).push<void>(
              MaterialPageRoute<void>(
                builder: (BuildContext context) => const McpSettingsPage(),
              ),
            );
          },
        );
      },
    );
  }
}
