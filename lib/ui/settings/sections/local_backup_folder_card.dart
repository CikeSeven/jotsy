import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../../app/theme/app_radii.dart';
import '../../../app/theme/app_spacing.dart';
import '../../../core/services/app_platform.dart';
import '../../../core/services/local_backup_models.dart';
import '../../../l10n/app_localizations.dart';
import '../../app_surface/widgets/app_card_surface.dart';
import '../../app_surface/widgets/app_glass_field.dart';
import '../widgets/cloud_backup_labels.dart';

/// 单个本地备份文件夹页顶部的“目录状态与空间”卡片。
///
/// 展示可读路径、实时读写健康徽章、Jotsy 备份总占用与份数、磁盘剩余空间；
/// 权限失效或目录不可访问时在卡片内高亮警示并提供一键“重新选择文件夹”。
class LocalBackupFolderCard extends StatelessWidget {
  const LocalBackupFolderCard({
    super.key,
    required this.target,
    required this.health,
    required this.listing,
    required this.onChangeFolder,
    required this.onOpenFolder,
  });

  final LocalBackupTarget target;
  final LocalBackupFolderHealth? health;
  final LocalBackupListing? listing;
  final VoidCallback onChangeFolder;
  final VoidCallback onOpenFolder;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final currentHealth = health;
    final isHealthy = currentHealth?.isHealthy ?? true;
    final isPermissionLost =
        currentHealth != null &&
        currentHealth.failure == LocalBackupFailure.permissionDenied;

    final badgeColor = isHealthy
        ? colors.primaryContainer
        : colors.errorContainer;
    final badgeOnColor = isHealthy
        ? colors.onPrimaryContainer
        : colors.onErrorContainer;
    final badgeLabel = isHealthy
        ? l10n.localBackupStatusReady
        : (isPermissionLost
              ? l10n.localBackupStatusPermissionLost
              : l10n.localBackupStatusUnavailable);

    final availableBytes =
        listing?.availableBytes ?? currentHealth?.availableBytes;
    final metrics = <String>[
      if (listing != null)
        l10n.localBackupStorageSummary(
          formatCloudBackupBytes(listing!.totalBytes),
          listing!.backupCount,
        ),
      if (availableBytes != null)
        l10n.localBackupAvailableSpace(formatCloudBackupBytes(availableBytes)),
    ];

    return AppCardSurface(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.l),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: <Widget>[
                FaIcon(
                  isHealthy
                      ? FontAwesomeIcons.folderOpen
                      : FontAwesomeIcons.triangleExclamation,
                  size: 16,
                  color: isHealthy ? colors.primary : colors.error,
                ),
                const SizedBox(width: AppSpacing.s),
                Expanded(
                  child: Text(
                    l10n.localBackupFolderSection,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (currentHealth != null)
                  DecoratedBox(
                    decoration: ShapeDecoration(
                      color: badgeColor,
                      shape: const StadiumBorder(),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.s + 2,
                        vertical: AppSpacing.xs / 2 + 1,
                      ),
                      child: Text(
                        badgeLabel,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: badgeOnColor,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: AppSpacing.s),
            Text(
              target.displayPath,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.onSurface,
                height: 1.4,
              ),
            ),
            if (metrics.isNotEmpty) ...<Widget>[
              const SizedBox(height: AppSpacing.xs),
              Text(
                metrics.join(' · '),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
            if (!isHealthy) ...<Widget>[
              const SizedBox(height: AppSpacing.m),
              DecoratedBox(
                decoration: BoxDecoration(
                  color: colors.errorContainer.withValues(alpha: 0.72),
                  borderRadius: BorderRadius.circular(AppRadii.input),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.m),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        l10n.localBackupPermissionWarning,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onErrorContainer,
                          height: 1.4,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.s),
                      FilledButton.tonalIcon(
                        style: AppGlassField.tonalButtonStyle(context),
                        onPressed: onChangeFolder,
                        icon: const FaIcon(
                          FontAwesomeIcons.folderPlus,
                          size: 14,
                        ),
                        label: Text(l10n.localBackupReauthorizeFolder),
                      ),
                    ],
                  ),
                ),
              ),
            ] else if (AppPlatform.supportsLocalBackupFolderOpen) ...<Widget>[
              const SizedBox(height: AppSpacing.m),
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  onPressed: onOpenFolder,
                  icon: const FaIcon(
                    FontAwesomeIcons.arrowUpRightFromSquare,
                    size: 13,
                  ),
                  label: Text(l10n.localBackupOpenFolder),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
