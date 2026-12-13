// MCP 设置页顶部的状态与快捷连接卡片。
//
// 职责边界：
// - 展示本地 Streamable HTTP 服务的运行状态（未启动 / 启动中 / 运行中 / 启动失败）、
//   活跃会话数、已开放工具总数、主开关与服务地址（及可选局域网地址）；
// - 提供一键复制地址、打开客户端配置面板、查看全部可用工具列表以及出错重试。

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../../core/services/mcp/mcp_config.dart';
import '../../../l10n/app_localizations.dart';
import '../../app_surface/widgets/app_card_surface.dart';
import '../../app_surface/widgets/app_glass_field.dart';
import '../../home/widgets/home_hint_visibility_scope.dart';
import '../../widgets/expressive_loading_indicator.dart';
import '../models/mcp_server_state.dart';

class McpStatusCard extends StatelessWidget {
  const McpStatusCard({
    super.key,
    required this.config,
    required this.state,
    required this.onToggleEnabled,
    required this.onOpenClientConfig,
    required this.onOpenTools,
    required this.onRetry,
  });

  final McpConfig config;
  final McpServerState state;
  final ValueChanged<bool> onToggleEnabled;
  final VoidCallback onOpenClientConfig;
  final VoidCallback onOpenTools;
  final VoidCallback onRetry;

  Future<void> _copyUrl(BuildContext context, String url) async {
    await Clipboard.setData(ClipboardData(text: url));
    if (!context.mounted) return;
    await HomeHintVisibilityScope.showTrackedSnackBar(
      context: context,
      snackBar: SnackBar(content: Text(context.l10n.mcpEndpointCopied)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final tonal = AppGlassField.tonalButtonStyle(context);

    final (statusLabel, statusBg, statusFg) = switch (state.status) {
      McpServerStatus.running => (
        l10n.mcpStatusRunning,
        colors.primaryContainer,
        colors.onPrimaryContainer,
      ),
      McpServerStatus.starting => (
        l10n.mcpStatusStarting,
        colors.secondaryContainer,
        colors.onSecondaryContainer,
      ),
      McpServerStatus.stopped => (
        l10n.mcpStatusStopped,
        colors.surfaceContainerHighest,
        colors.onSurfaceVariant,
      ),
      McpServerStatus.error => (
        l10n.mcpStatusError,
        colors.errorContainer,
        colors.onErrorContainer,
      ),
    };

    final effectivePort = state.boundPort ?? config.port;
    final localUrl = config.endpointUrl(portOverride: effectivePort);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: AppCardSurface(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: <Widget>[
                Container(
                  width: 44,
                  height: 44,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: state.hasError
                        ? colors.errorContainer
                        : colors.primaryContainer,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: state.isStarting
                      ? ExpressiveLoadingIndicator(
                          size: 18,
                          semanticLabel: l10n.mcpStatusStarting,
                        )
                      : FaIcon(
                          FontAwesomeIcons.plug,
                          size: 18,
                          color: state.hasError
                              ? colors.onErrorContainer
                              : colors.onPrimaryContainer,
                        ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Flexible(
                            child: Text(
                              l10n.mcpEnableSwitch,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: statusBg,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              statusLabel,
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: statusFg,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        state.isRunning
                            ? '${l10n.mcpStatusToolsCount(state.availableToolCount)} · '
                                  '${l10n.mcpStatusSessionsCount(state.activeSessions)}'
                            : l10n.mcpEnableSwitchSubtitle,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Switch(value: config.enabled, onChanged: onToggleEnabled),
              ],
            ),
            const SizedBox(height: 14),
            _EndpointRow(
              label: l10n.mcpEndpointLabel,
              url: localUrl,
              onCopy: () => unawaited(_copyUrl(context, localUrl)),
            ),
            if (config.allowLan && state.lanAddresses.isNotEmpty) ...<Widget>[
              const SizedBox(height: 8),
              for (final ip in state.lanAddresses)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: _EndpointRow(
                    label: l10n.mcpLanEndpointsLabel,
                    url: config.endpointUrl(
                      host: ip,
                      portOverride: effectivePort,
                    ),
                    onCopy: () => unawaited(
                      _copyUrl(
                        context,
                        config.endpointUrl(
                          host: ip,
                          portOverride: effectivePort,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
            if (state.hasError && state.errorMessage != null) ...<Widget>[
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: colors.errorContainer.withValues(alpha: 0.7),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      state.errorMessage!,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onErrorContainer,
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextButton(
                      onPressed: onRetry,
                      style: TextButton.styleFrom(
                        foregroundColor: colors.onErrorContainer,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        visualDensity: VisualDensity.compact,
                      ),
                      child: Text(l10n.mcpRetryStart),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 14),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              children: <Widget>[
                FilledButton.icon(
                  onPressed: config.hasToken ? onOpenClientConfig : null,
                  icon: const FaIcon(FontAwesomeIcons.code, size: 13),
                  label: Text(l10n.mcpCopyClientConfig),
                ),
                FilledButton.tonalIcon(
                  style: tonal,
                  onPressed: onOpenTools,
                  icon: const FaIcon(
                    FontAwesomeIcons.screwdriverWrench,
                    size: 13,
                  ),
                  label: Text(l10n.mcpViewTools(state.availableToolCount)),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _EndpointRow extends StatelessWidget {
  const _EndpointRow({
    required this.label,
    required this.url,
    required this.onCopy,
  });

  final String label;
  final String url;
  final VoidCallback onCopy;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final field = AppGlassField.of(context);
    final fill =
        field?.fill ?? colors.surfaceContainerHighest.withValues(alpha: 0.55);
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 6, 8),
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(12),
        border: field?.border == null
            ? null
            : Border.fromBorderSide(field!.border!),
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  label,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  url,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontFamily: 'monospace',
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: l10n.mcpCopyEndpoint,
            onPressed: onCopy,
            visualDensity: VisualDensity.compact,
            icon: FaIcon(
              FontAwesomeIcons.copy,
              size: 14,
              color: colors.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}
