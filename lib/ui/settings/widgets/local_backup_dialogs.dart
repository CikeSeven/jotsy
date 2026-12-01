import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../../app/theme/app_radii.dart';
import '../../../app/theme/app_spacing.dart';
import '../../../core/services/local_backup_models.dart';
import '../../../l10n/app_localizations.dart';
import '../../widgets/app_modal/app_dialog.dart';
import '../../widgets/expressive_icon_swap.dart';
import '../../widgets/text_selection_menu/app_text_context_menu.dart';
import 'cloud_backup_dialogs.dart' show CloudIncrementalChainAnswer;
import 'cloud_backup_labels.dart';

/// 本地备份的确认框、重命名框、完整 ZIP 密码配置框与完整性校验报告弹窗。

Future<bool> confirmLocalBackupDeleteZip(
  BuildContext context,
  String fileName,
) {
  final l10n = context.l10n;
  return _confirmDestructive(
    context,
    title: l10n.localBackupDeleteZipTitle,
    content: l10n.localBackupDeleteZipContent(fileName),
    action: l10n.localBackupDeleteAction,
  );
}

Future<bool> confirmLocalBackupDeleteIncremental(
  BuildContext context,
  String time,
) {
  final l10n = context.l10n;
  return _confirmDestructive(
    context,
    title: l10n.localBackupDeleteIncrementalTitle,
    content: l10n.localBackupDeleteIncrementalContent(time),
    action: l10n.localBackupDeleteAction,
  );
}

Future<bool> confirmLocalBackupRemoveTarget(BuildContext context) {
  final l10n = context.l10n;
  return _confirmDestructive(
    context,
    title: l10n.localBackupRemoveTitle,
    content: l10n.localBackupRemoveContent,
    action: l10n.localBackupRemoveConfirm,
  );
}

Future<bool> confirmLocalBackupForgetChain(
  BuildContext context, {
  String? content,
}) {
  final l10n = context.l10n;
  return _confirmDestructive(
    context,
    title: content == null
        ? l10n.localBackupForgetChainTitle
        : l10n.localBackupWrongPasswordTitle,
    content: content ?? l10n.localBackupForgetChainContent,
    action: l10n.localBackupForgetChainAction,
  );
}

Future<CloudIncrementalChainAnswer?> askLocalIncrementalExistingPlain(
  BuildContext context,
) {
  final l10n = context.l10n;
  return _askChain(
    context,
    title: l10n.localBackupExistingPlainTitle,
    content: l10n.localBackupExistingPlainContent,
    continueLabel: l10n.localBackupContinueExisting,
  );
}

Future<CloudIncrementalChainAnswer?> askLocalIncrementalWrongPassword(
  BuildContext context,
) {
  final l10n = context.l10n;
  return _askChain(
    context,
    title: l10n.localBackupWrongPasswordTitle,
    content: l10n.localBackupWrongPasswordContent,
    continueLabel: l10n.localBackupRetryPassword,
  );
}

/// 重命名本地备份位置；取消返回 null。
Future<String?> showLocalBackupRenameDialog(
  BuildContext context, {
  required String initialName,
}) {
  return showAppDialog<String>(
    context: context,
    builder: (BuildContext dialogContext) =>
        _LocalBackupRenameDialog(initialName: initialName),
  );
}

/// 设置、修改或清除完整 ZIP 自动备份的 AES-256 密码。
///
/// 返回 `null` 表示取消；返回 `''` 表示清除密码（不加密）；非空串为新密码。
Future<String?> showLocalBackupZipPasswordConfigDialog(
  BuildContext context, {
  required bool currentlyEncrypted,
}) {
  return showAppDialog<String>(
    context: context,
    builder: (BuildContext dialogContext) =>
        _LocalBackupZipPasswordDialog(currentlyEncrypted: currentlyEncrypted),
  );
}

/// 展示本地备份完整性校验报告弹窗。
Future<void> showLocalBackupVerificationDialog(
  BuildContext context,
  LocalBackupVerificationResult result,
) {
  return showAppDialog<void>(
    context: context,
    builder: (BuildContext dialogContext) {
      final l10n = dialogContext.l10n;
      final theme = Theme.of(dialogContext);
      final colors = theme.colorScheme;
      final accent = result.passed ? colors.primary : colors.error;
      final container = result.passed
          ? colors.primaryContainer
          : colors.errorContainer;
      final onContainer = result.passed
          ? colors.onPrimaryContainer
          : colors.onErrorContainer;
      final typeLabel = result.isIncremental
          ? l10n.localBackupModeIncremental
          : l10n.localBackupModeFullZip;
      final encLabel = result.encrypted
          ? l10n.localBackupVerifyEncrypted
          : l10n.localBackupVerifyPlain;
      return AlertDialog(
        icon: FaIcon(
          result.passed
              ? FontAwesomeIcons.shieldHalved
              : FontAwesomeIcons.triangleExclamation,
          size: 24,
          color: accent,
        ),
        title: Text(
          result.passed
              ? l10n.localBackupVerifyPassedTitle
              : l10n.localBackupVerifyFailedTitle,
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                result.fileName,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: AppSpacing.m),
              _VerifyLine(text: l10n.localBackupVerifyType(typeLabel)),
              _VerifyLine(text: l10n.localBackupVerifyEncryption(encLabel)),
              _VerifyLine(
                text: l10n.localBackupVerifySize(
                  formatCloudBackupBytes(result.totalBytes),
                ),
              ),
              if (result.errorMessage == null) ...<Widget>[
                const SizedBox(height: AppSpacing.s),
                _VerifyLine(
                  text: l10n.localBackupVerifyStats(
                    result.diaryCount,
                    result.tagCount,
                    result.notebookCount,
                    result.todoCount,
                    result.anniversaryCount,
                  ),
                ),
                _VerifyLine(
                  text: l10n.localBackupVerifyMediaOk(
                    result.verifiedMediaCount,
                    result.mediaCount,
                  ),
                ),
              ],
              if (result.missingMediaCount > 0 ||
                  result.corruptedMediaCount > 0) ...<Widget>[
                const SizedBox(height: AppSpacing.xs),
                Text(
                  l10n.localBackupVerifyMediaIssues(
                    result.missingMediaCount,
                    result.corruptedMediaCount,
                  ),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.error,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
              if (result.missingPackNames.isNotEmpty) ...<Widget>[
                const SizedBox(height: AppSpacing.xs),
                Text(
                  l10n.localBackupVerifyMissingPacks(
                    result.missingPackNames.join(', '),
                  ),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.error,
                  ),
                ),
              ],
              const SizedBox(height: AppSpacing.m),
              DecoratedBox(
                decoration: BoxDecoration(
                  color: container.withValues(alpha: 0.72),
                  borderRadius: BorderRadius.circular(AppRadii.input),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.m),
                  child: Text(
                    result.passed
                        ? l10n.localBackupVerifyPassedHint
                        : l10n.localBackupVerifyFailedHint,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: onContainer,
                      height: 1.4,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        actions: <Widget>[
          TextButton(
            style: TextButton.styleFrom(foregroundColor: colors.primary),
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(l10n.commonClose),
          ),
        ],
      );
    },
  );
}

class _VerifyLine extends StatelessWidget {
  const _VerifyLine({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.xs),
      child: Text(text, style: Theme.of(context).textTheme.bodyMedium),
    );
  }
}

class _LocalBackupRenameDialog extends StatefulWidget {
  const _LocalBackupRenameDialog({required this.initialName});

  final String initialName;

  @override
  State<_LocalBackupRenameDialog> createState() =>
      _LocalBackupRenameDialogState();
}

class _LocalBackupRenameDialogState extends State<_LocalBackupRenameDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialName,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final trimmed = _controller.text.trim();
    if (trimmed.isEmpty) return;
    Navigator.of(context).pop(trimmed);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = Theme.of(context).colorScheme;
    return AlertDialog(
      title: Text(l10n.localBackupRenameTitle),
      content: TextField(
        controller: _controller,
        autofocus: true,
        textInputAction: TextInputAction.done,
        onSubmitted: (_) => _submit(),
        decoration: InputDecoration(hintText: l10n.localBackupRenameHint),
        contextMenuBuilder: appTextContextMenuBuilder,
      ),
      actions: <Widget>[
        TextButton(
          style: TextButton.styleFrom(foregroundColor: colors.onSurfaceVariant),
          onPressed: () => Navigator.of(context).pop(null),
          child: Text(l10n.commonCancel),
        ),
        TextButton(
          style: TextButton.styleFrom(foregroundColor: colors.primary),
          onPressed: _submit,
          child: Text(l10n.commonSave),
        ),
      ],
    );
  }
}

class _LocalBackupZipPasswordDialog extends StatefulWidget {
  const _LocalBackupZipPasswordDialog({required this.currentlyEncrypted});

  final bool currentlyEncrypted;

  @override
  State<_LocalBackupZipPasswordDialog> createState() =>
      _LocalBackupZipPasswordDialogState();
}

class _LocalBackupZipPasswordDialogState
    extends State<_LocalBackupZipPasswordDialog> {
  String _password = '';
  bool _obscure = true;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return AlertDialog(
      title: Text(l10n.localBackupZipPasswordDialogTitle),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              l10n.localBackupZipPasswordDialogMessage,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: AppSpacing.m),
            TextFormField(
              obscureText: _obscure,
              onChanged: (value) => _password = value,
              decoration: InputDecoration(
                hintText: l10n.dataMgmtExportPasswordHint,
                suffixIcon: IconButton(
                  tooltip: _obscure ? l10n.passwordShow : l10n.passwordHide,
                  onPressed: () => setState(() => _obscure = !_obscure),
                  icon: ExpressiveIconSwap(
                    switchKey: _obscure,
                    child: FaIcon(
                      _obscure
                          ? FontAwesomeIcons.eyeSlash
                          : FontAwesomeIcons.eye,
                      size: 14,
                    ),
                  ),
                ),
              ),
              contextMenuBuilder: appTextContextMenuBuilder,
            ),
            const SizedBox(height: AppSpacing.m),
            Text(
              l10n.dataMgmtExportPasswordWarning,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.error,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          style: TextButton.styleFrom(foregroundColor: colors.onSurfaceVariant),
          onPressed: () => Navigator.of(context).pop(null),
          child: Text(l10n.commonCancel),
        ),
        if (widget.currentlyEncrypted)
          TextButton(
            style: TextButton.styleFrom(foregroundColor: colors.error),
            onPressed: () => Navigator.of(context).pop(''),
            child: Text(l10n.localBackupZipPasswordDialogClear),
          ),
        TextButton(
          style: TextButton.styleFrom(foregroundColor: colors.primary),
          onPressed: () => Navigator.of(context).pop(_password.trim()),
          child: Text(l10n.commonSave),
        ),
      ],
    );
  }
}

Future<CloudIncrementalChainAnswer?> _askChain(
  BuildContext context, {
  required String title,
  required String content,
  required String continueLabel,
}) {
  return showAppDialog<CloudIncrementalChainAnswer>(
    context: context,
    builder: (BuildContext dialogContext) {
      final colorScheme = Theme.of(dialogContext).colorScheme;
      return AlertDialog(
        title: Text(title),
        content: Text(content),
        actions: <Widget>[
          TextButton(
            style: TextButton.styleFrom(
              foregroundColor: colorScheme.onSurfaceVariant,
            ),
            onPressed: () => Navigator.of(
              dialogContext,
            ).pop(CloudIncrementalChainAnswer.startNew),
            child: Text(dialogContext.l10n.localBackupStartNewChain),
          ),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: colorScheme.primary),
            onPressed: () => Navigator.of(
              dialogContext,
            ).pop(CloudIncrementalChainAnswer.continueExisting),
            child: Text(continueLabel),
          ),
        ],
      );
    },
  );
}

Future<bool> _confirmDestructive(
  BuildContext context, {
  required String title,
  required String content,
  required String action,
}) async {
  final result = await showAppDialog<bool>(
    context: context,
    builder: (BuildContext dialogContext) {
      final colorScheme = Theme.of(dialogContext).colorScheme;
      return AlertDialog(
        title: Text(title),
        content: Text(content),
        actions: <Widget>[
          TextButton(
            style: TextButton.styleFrom(
              foregroundColor: colorScheme.onSurfaceVariant,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(dialogContext.l10n.commonCancel),
          ),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: colorScheme.error),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(action),
          ),
        ],
      );
    },
  );
  return result == true;
}
