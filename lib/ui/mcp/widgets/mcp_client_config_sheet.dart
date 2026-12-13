// 外部 MCP 客户端连接配置底部面板：展示标准 JSON 与 Claude Code CLI 命令，
// 支持自由选字与一键复制。

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../../core/services/mcp/mcp_config.dart';
import '../../../l10n/app_localizations.dart';
import '../../app_surface/widgets/app_glass_field.dart';
import '../../home/widgets/home_hint_visibility_scope.dart';
import '../../widgets/app_modal/app_modal_bottom_sheet.dart';
import '../../widgets/expressive_button_group.dart';
import '../../widgets/text_selection_menu/app_selection_area.dart';

enum _ConfigFormat { json, claudeCode }

Future<void> showMcpClientConfigSheet(
  BuildContext context, {
  required McpConfig config,
  int? boundPort,
}) {
  return showAppModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    constraints: const BoxConstraints(maxWidth: 640),
    builder: (BuildContext sheetContext) =>
        _McpClientConfigSheet(config: config, boundPort: boundPort),
  );
}

class _McpClientConfigSheet extends StatefulWidget {
  const _McpClientConfigSheet({required this.config, this.boundPort});

  final McpConfig config;
  final int? boundPort;

  @override
  State<_McpClientConfigSheet> createState() => _McpClientConfigSheetState();
}

class _McpClientConfigSheetState extends State<_McpClientConfigSheet> {
  _ConfigFormat _format = _ConfigFormat.json;

  String get _snippet => switch (_format) {
    _ConfigFormat.json => widget.config.standardClientJson(
      portOverride: widget.boundPort,
    ),
    _ConfigFormat.claudeCode => widget.config.claudeCodeCommand(
      portOverride: widget.boundPort,
    ),
  };

  Future<void> _copy(BuildContext context) async {
    await Clipboard.setData(ClipboardData(text: _snippet));
    if (!context.mounted) return;
    await HomeHintVisibilityScope.showTrackedSnackBar(
      context: context,
      snackBar: SnackBar(content: Text(context.l10n.mcpClientConfigCopied)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final field = AppGlassField.of(context);
    final fieldFill =
        field?.fill ?? colors.surfaceContainerHighest.withValues(alpha: 0.55);
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
              l10n.mcpClientConfigTitle,
              style: theme.textTheme.titleLarge?.copyWith(
                fontSize: 20,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              l10n.mcpClientConfigHint,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.onSurfaceVariant,
                height: 1.45,
              ),
            ),
            const SizedBox(height: 16),
            ExpressiveButtonGroup<_ConfigFormat>(
              minSegmentWidth: 120,
              segments: <ButtonSegment<_ConfigFormat>>[
                ButtonSegment<_ConfigFormat>(
                  value: _ConfigFormat.json,
                  label: Text(l10n.mcpClientConfigJsonTab),
                ),
                ButtonSegment<_ConfigFormat>(
                  value: _ConfigFormat.claudeCode,
                  label: Text(l10n.mcpClientConfigCliTab),
                ),
              ],
              selected: <_ConfigFormat>{_format},
              onSelectionChanged: (Set<_ConfigFormat> value) =>
                  setState(() => _format = value.single),
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: fieldFill,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: colors.outlineVariant.withValues(alpha: 0.6),
                ),
              ),
              child: AppSelectionArea(
                child: Text(
                  _snippet,
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontFamily: 'monospace',
                    height: 1.45,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: () => _copy(context),
              icon: const FaIcon(FontAwesomeIcons.copy, size: 14),
              label: Text(l10n.aiPanelCopy),
            ),
          ],
        ),
      ),
    );
  }
}
