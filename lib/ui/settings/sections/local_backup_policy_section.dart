import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../../app/theme/app_spacing.dart';
import '../../../core/services/cloud_backup_incremental_state.dart';
import '../../../core/services/local_backup_models.dart';
import '../../../core/services/local_backup_service.dart';
import '../../../l10n/app_localizations.dart';
import '../../widgets/expressive_button_group.dart';
import '../widgets/local_backup_labels.dart';
import '../widgets/local_backup_state_builder.dart';
import '../widgets/settings_card_group.dart';
import '../widgets/settings_option_tiles.dart';
import '../widgets/settings_reveal.dart';

/// 单个本地备份文件夹页的“备份策略与定时”分组：
/// - 默认备份格式（增量备份 / 完整 ZIP）；
/// - 保留份数（10 / 30 / 100 / 全部）；
/// - 定时自动备份开关 + [SettingsReveal] 展开频率（变动时 / 每天 / 每周 / 每月）
///   与上次自动备份结果；
/// - 加密密码管理行（按当前模式展示增量链密码或完整 ZIP 自动密码状态）。
class LocalBackupPolicySection extends StatelessWidget {
  const LocalBackupPolicySection({
    super.key,
    required this.service,
    required this.targetId,
    required this.onUpdateOptions,
    required this.onConfigureZipPassword,
    required this.onForgetIncrementalChain,
  });

  final LocalBackupService service;
  final String targetId;
  final void Function(
    LocalBackupTarget target,
    LocalBackupOptions Function(LocalBackupOptions options) update,
  )
  onUpdateOptions;
  final ValueChanged<LocalBackupTarget> onConfigureZipPassword;
  final ValueChanged<LocalBackupTarget> onForgetIncrementalChain;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<List<LocalBackupTarget>>(
      valueListenable: service.targets.targetsNotifier,
      builder: (context, _, _) => LocalBackupTargetStateBuilder(
        service: service,
        targetId: targetId,
        builder: _buildContent,
      ),
    );
  }

  Widget _buildContent(
    BuildContext context,
    LocalBackupTargetStatusSnapshot snapshot,
  ) {
    final target = service.targets.targetById(targetId);
    if (target == null) return const SizedBox.shrink();
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final options = target.options;
    final canAutoBackup = snapshot.canAutoBackup(options);
    final autoOn = options.autoBackup && canAutoBackup;
    final lastAuto = snapshot.latestAutoStatus(options);
    final statusText = localAutoBackupStatusText(l10n, lastAuto);
    final failed =
        lastAuto?.outcome == CloudAutoBackupOutcome.failed ||
        lastAuto?.outcome == CloudAutoBackupOutcome.needsManual;

    void update(LocalBackupOptions Function(LocalBackupOptions) change) =>
        onUpdateOptions(target, change);

    final (
      encryptionIcon,
      encryptionSubtitle,
      onTapEncryption,
    ) = switch (options.mode) {
      LocalBackupMode.incremental => (
        options.isIncrementalEncrypted
            ? FontAwesomeIcons.lock
            : FontAwesomeIcons.lockOpen,
        !options.hasChain
            ? l10n.localBackupEncryptionIncrementalUnset
            : (options.isIncrementalEncrypted
                  ? l10n.localBackupEncryptionIncrementalOn
                  : l10n.localBackupEncryptionIncrementalOff),
        options.hasChain ? () => onForgetIncrementalChain(target) : null,
      ),
      LocalBackupMode.fullZip => (
        options.isFullZipEncrypted
            ? FontAwesomeIcons.lock
            : FontAwesomeIcons.lockOpen,
        options.isFullZipEncrypted
            ? l10n.localBackupEncryptionFullZipOn
            : l10n.localBackupEncryptionFullZipOff,
        () => onConfigureZipPassword(target),
      ),
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(l10n.localBackupPolicyTitle, style: theme.textTheme.titleMedium),
        const SizedBox(height: AppSpacing.s),
        Text(
          l10n.localBackupPolicyHint,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: AppSpacing.m),
        SettingsCardGroup(
          padding: EdgeInsets.zero,
          children: <Widget>[
            SettingsChoiceTile(
              title: l10n.localBackupModeTitle,
              subtitle: l10n.localBackupModeSubtitle,
              child: ExpressiveButtonGroup<LocalBackupMode>(
                minSegmentWidth: 96,
                segments: <ButtonSegment<LocalBackupMode>>[
                  ButtonSegment<LocalBackupMode>(
                    value: LocalBackupMode.incremental,
                    label: Text(l10n.localBackupModeIncremental),
                  ),
                  ButtonSegment<LocalBackupMode>(
                    value: LocalBackupMode.fullZip,
                    label: Text(l10n.localBackupModeFullZip),
                  ),
                ],
                selected: <LocalBackupMode>{options.mode},
                onSelectionChanged: (selection) => update(
                  (current) => current.copyWith(mode: selection.single),
                ),
              ),
            ),
            SettingsChoiceTile(
              title: l10n.localBackupKeepTitle,
              subtitle: l10n.localBackupKeepSubtitle,
              child: ExpressiveButtonGroup<int>(
                minSegmentWidth: 64,
                segments: <ButtonSegment<int>>[
                  for (final value in LocalBackupOptions.keepChoices)
                    ButtonSegment<int>(
                      value: value,
                      label: Text(
                        value == 0
                            ? l10n.localBackupKeepAll
                            : l10n.localBackupKeepCount(value),
                      ),
                    ),
                ],
                selected: <int>{options.keepCount},
                onSelectionChanged: (selection) => update(
                  (current) => current.copyWith(keepCount: selection.single),
                ),
              ),
            ),
            Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                SettingsSwitchTile(
                  title: l10n.localBackupAutoTitle,
                  subtitle: canAutoBackup
                      ? l10n.localBackupAutoSubtitle
                      : l10n.localBackupAutoNeedsChain,
                  value: autoOn,
                  onChanged: canAutoBackup
                      ? (value) => update(
                          (current) => current.copyWith(autoBackup: value),
                        )
                      : null,
                ),
                SettingsReveal(
                  visible: autoOn,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      settingsNestedDivider,
                      SettingsChoiceTile(
                        nested: true,
                        title: l10n.localBackupIntervalTitle,
                        child: ExpressiveButtonGroup<LocalAutoBackupInterval>(
                          minSegmentWidth: 64,
                          segments: <ButtonSegment<LocalAutoBackupInterval>>[
                            for (final interval
                                in LocalAutoBackupInterval.values)
                              ButtonSegment<LocalAutoBackupInterval>(
                                value: interval,
                                label: Text(
                                  localBackupIntervalLabel(l10n, interval),
                                ),
                              ),
                          ],
                          selected: <LocalAutoBackupInterval>{
                            options.autoInterval,
                          },
                          onSelectionChanged: (selection) => update(
                            (current) => current.copyWith(
                              autoInterval: selection.single,
                            ),
                          ),
                        ),
                      ),
                      if (statusText != null)
                        Padding(
                          padding: const EdgeInsetsDirectional.fromSTEB(
                            SettingsSwitchTile.nestedIndent,
                            0,
                            16,
                            16,
                          ),
                          child: Text(
                            statusText,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: failed
                                  ? theme.colorScheme.error
                                  : theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
            ListTile(
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 4,
              ),
              leading: FaIcon(encryptionIcon, size: 16),
              title: Text(l10n.localBackupEncryptionTitle),
              subtitle: Text(encryptionSubtitle),
              trailing: onTapEncryption == null
                  ? null
                  : const FaIcon(FontAwesomeIcons.angleRight, size: 14),
              onTap: onTapEncryption,
            ),
          ],
        ),
      ],
    );
  }
}
