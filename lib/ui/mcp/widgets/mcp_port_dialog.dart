// 修改 MCP 监听端口的对话框。
//
// 职责边界：
// - 经 `showAppDialog` 弹出；输入框挂 `appTextContextMenuBuilder`；
// - 校验端口范围（1024–65535），左灰取消、右主色确认；返回新端口或 null。

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/services/mcp/mcp_config.dart';
import '../../../l10n/app_localizations.dart';
import '../../widgets/app_modal/app_dialog.dart';
import '../../widgets/text_selection_menu/app_text_context_menu.dart';

Future<int?> showMcpPortDialog(
  BuildContext context, {
  required int currentPort,
}) {
  return showAppDialog<int>(
    context: context,
    builder: (BuildContext dialogContext) =>
        _McpPortDialog(initialPort: currentPort),
  );
}

class _McpPortDialog extends StatefulWidget {
  const _McpPortDialog({required this.initialPort});

  final int initialPort;

  @override
  State<_McpPortDialog> createState() => _McpPortDialogState();
}

class _McpPortDialogState extends State<_McpPortDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: '${widget.initialPort}',
  );
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final l10n = context.l10n;
    final parsed = int.tryParse(_controller.text.trim());
    if (parsed == null || !McpConfig.isValidPort(parsed)) {
      setState(() => _error = l10n.mcpPortInvalid);
      return;
    }
    Navigator.of(context).pop(parsed);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = Theme.of(context).colorScheme;
    return AlertDialog(
      title: Text(l10n.mcpPortDialogTitle),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          TextField(
            controller: _controller,
            autofocus: true,
            keyboardType: TextInputType.number,
            inputFormatters: <TextInputFormatter>[
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(5),
            ],
            decoration: InputDecoration(
              hintText: '${McpConfig.defaultPort}',
              helperText: l10n.mcpPortDialogHint,
              errorText: _error,
            ),
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
            onSubmitted: (_) => _submit(),
            contextMenuBuilder: appTextContextMenuBuilder,
          ),
        ],
      ),
      actions: <Widget>[
        TextButton(
          style: TextButton.styleFrom(foregroundColor: colors.onSurfaceVariant),
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.commonCancel),
        ),
        TextButton(onPressed: _submit, child: Text(l10n.commonConfirm)),
      ],
    );
  }
}
