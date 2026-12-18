// 设置 → MCP 服务（只在功能管理里打开“MCP 服务”后出现，独立于内置 AI 助手）。
//
// 职责边界：
// - 只做页面装配与交互编排，所有网络监听与工具执行在 `McpServerController`；
// - 进入页面时确保本机访问令牌已生成，便于用户随时复制客户端配置；
// - 权限开关（修改 / 删除 / 看图）即时生效，数据排除项复用 `AiPrivacyPage(scopeOnly: true)`。

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../../l10n/app_localizations.dart';
import '../../ai/pages/settings/ai_privacy_page.dart';
import '../../ai/widgets/ai_dialogs.dart';
import '../../ai/widgets/ai_page_scaffold.dart';
import '../../home/widgets/home_hint_visibility_scope.dart';
import '../../settings/models/settings_spotlight_ids.dart';
import '../../settings/widgets/settings_card_group.dart';
import '../../settings/widgets/settings_option_tiles.dart';
import '../../settings/widgets/settings_spotlight.dart';
import '../models/mcp_server_state.dart';
import '../providers/mcp_providers.dart';
import '../sections/mcp_activity_section.dart';
import '../sections/mcp_status_card.dart';
import '../widgets/mcp_client_config_sheet.dart';
import '../widgets/mcp_port_dialog.dart';
import '../widgets/mcp_tools_sheet.dart';

class McpSettingsPage extends ConsumerStatefulWidget {
  const McpSettingsPage({super.key});

  @override
  ConsumerState<McpSettingsPage> createState() => _McpSettingsPageState();
}

class _McpSettingsPageState extends ConsumerState<McpSettingsPage> {
  bool _showToken = false;

  @override
  void initState() {
    super.initState();
    // 首次进入页面时确保本机令牌就绪，方便用户直接查看与复制配置。
    unawaited(ref.read(mcpServerControllerProvider).ensureToken());
  }

  Future<void> _copyToken(String token) async {
    if (token.trim().isEmpty) return;
    await Clipboard.setData(ClipboardData(text: token));
    if (!mounted) return;
    await HomeHintVisibilityScope.showTrackedSnackBar(
      context: context,
      snackBar: SnackBar(content: Text(context.l10n.mcpTokenCopied)),
    );
  }

  Future<void> _regenerateToken() async {
    final l10n = context.l10n;
    final confirmed = await confirmAiAction(
      context,
      title: l10n.mcpTokenRegenerateConfirmTitle,
      content: l10n.mcpTokenRegenerateConfirmBody,
      action: l10n.mcpTokenRegenerate,
      destructive: true,
    );
    if (!confirmed || !mounted) return;
    await ref.read(mcpServerControllerProvider).regenerateToken();
    if (!mounted) return;
    await HomeHintVisibilityScope.showTrackedSnackBar(
      context: context,
      snackBar: SnackBar(content: Text(l10n.mcpTokenRegenerated)),
    );
  }

  Future<void> _editPort(int currentPort) async {
    final nextPort = await showMcpPortDialog(context, currentPort: currentPort);
    if (nextPort == null || nextPort == currentPort || !mounted) return;
    await ref.read(mcpServerControllerProvider).setPort(nextPort);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final config = ref.watch(mcpConfigProvider);
    final controller = ref.watch(mcpServerControllerProvider);

    return ValueListenableBuilder<McpServerState>(
      valueListenable: controller.state,
      builder: (BuildContext context, McpServerState state, Widget? child) {
        return AiPageScaffold(
          title: l10n.mcpSettingsTitle,
          children: <Widget>[
            McpStatusCard(
              config: config,
              state: state,
              onToggleEnabled: (bool value) =>
                  unawaited(controller.setEnabled(value)),
              onOpenClientConfig: () => unawaited(
                showMcpClientConfigSheet(
                  context,
                  config: config,
                  boundPort: state.boundPort,
                ),
              ),
              onOpenTools: () => unawaited(
                showMcpToolsSheet(context, tools: controller.availableTools),
              ),
              onRetry: () => unawaited(controller.restart()),
            ),
            const SizedBox(height: 16),
            SettingsSpotlightTarget(
              id: SettingsSpotlightIds.mcpAccess,
              foreground: true,
              borderRadius: 24,
              child: SettingsCardGroup(
                title: l10n.mcpGroupAccess,
                children: <Widget>[
                  ListTile(
                    contentPadding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
                    titleAlignment: ListTileTitleAlignment.center,
                    leading: FaIcon(
                      FontAwesomeIcons.key,
                      size: 16,
                      color: colors.primary,
                    ),
                    title: Text(l10n.mcpTokenTitle),
                    subtitle: Text(
                      config.hasToken
                          ? (_showToken ? config.token : config.maskedToken)
                          : '…',
                      maxLines: _showToken ? 2 : 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontFamily: 'monospace',
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        IconButton(
                          tooltip: _showToken
                              ? l10n.mcpTokenHide
                              : l10n.mcpTokenShow,
                          onPressed: config.hasToken
                              ? () => setState(() => _showToken = !_showToken)
                              : null,
                          visualDensity: VisualDensity.compact,
                          icon: FaIcon(
                            _showToken
                                ? FontAwesomeIcons.eyeSlash
                                : FontAwesomeIcons.eye,
                            size: 15,
                          ),
                        ),
                        IconButton(
                          tooltip: l10n.mcpTokenCopy,
                          onPressed: config.hasToken
                              ? () => unawaited(_copyToken(config.token))
                              : null,
                          visualDensity: VisualDensity.compact,
                          icon: const FaIcon(FontAwesomeIcons.copy, size: 15),
                        ),
                        IconButton(
                          tooltip: l10n.mcpTokenRegenerate,
                          onPressed: config.hasToken
                              ? () => unawaited(_regenerateToken())
                              : null,
                          visualDensity: VisualDensity.compact,
                          icon: const FaIcon(
                            FontAwesomeIcons.arrowsRotate,
                            size: 15,
                          ),
                        ),
                      ],
                    ),
                  ),
                  AiNavTile(
                    icon: FontAwesomeIcons.networkWired,
                    title: l10n.mcpPortTitle,
                    trailing: Text(
                      '${config.port}',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colors.onSurfaceVariant,
                        fontFamily: 'monospace',
                      ),
                    ),
                    onTap: () => unawaited(_editPort(config.port)),
                  ),
                  SettingsSwitchTile(
                    title: l10n.mcpAllowLanTitle,
                    subtitle: l10n.mcpAllowLanSubtitle,
                    value: config.allowLan,
                    onChanged: (bool value) =>
                        unawaited(controller.setAllowLan(value)),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            SettingsSpotlightTarget(
              id: SettingsSpotlightIds.mcpPermissions,
              foreground: true,
              borderRadius: 24,
              child: SettingsCardGroup(
                title: l10n.mcpGroupPermissions,
                footer: l10n.mcpPermissionsFooter,
                children: <Widget>[
                  SettingsSwitchTile(
                    title: l10n.mcpAllowWritesTitle,
                    subtitle: l10n.mcpAllowWritesSubtitle,
                    value: config.allowWrites,
                    onChanged: (bool value) =>
                        unawaited(controller.setAllowWrites(value)),
                  ),
                  SettingsSwitchTile(
                    title: l10n.mcpAllowDeletesTitle,
                    subtitle: l10n.mcpAllowDeletesSubtitle,
                    value: config.allowDeletes,
                    onChanged: (bool value) =>
                        unawaited(controller.setAllowDeletes(value)),
                  ),
                  SettingsSwitchTile(
                    title: l10n.mcpAllowImagesTitle,
                    subtitle: l10n.mcpAllowImagesSubtitle,
                    value: config.allowImages,
                    onChanged: (bool value) =>
                        unawaited(controller.setAllowImages(value)),
                  ),
                  AiNavTile(
                    icon: FontAwesomeIcons.userShield,
                    title: l10n.mcpDataScopeTitle,
                    subtitle: l10n.mcpDataScopeSubtitle,
                    onTap: () => Navigator.of(context).push<void>(
                      MaterialPageRoute<void>(
                        builder: (_) => const AiPrivacyPage(scopeOnly: true),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            McpActivitySection(
              history: state.history,
              onClear: controller.clearHistory,
            ),
          ],
        );
      },
    );
  }
}
