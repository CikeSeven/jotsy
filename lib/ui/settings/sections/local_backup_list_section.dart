import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../../app/theme/app_spacing.dart';
import '../../../app/theme/expressive_motion.dart';
import '../../../core/services/cloud_backup_incremental_prune.dart';
import '../../../core/services/cloud_backup_models.dart';
import '../../../core/services/local_backup_models.dart';
import '../../../l10n/app_localizations.dart';
import '../../widgets/delayed_loading_indicator.dart';
import '../../widgets/expressive_menu/expressive_menu_button.dart';
import '../../widgets/expressive_menu/expressive_menu_item.dart';
import '../widgets/cloud_backup_labels.dart';

/// 本地备份历史列表区块：完整 ZIP 与增量快照按时间倒序混排。
///
/// 每条备份提供快捷“恢复”图标按钮与 `ExpressiveMenuButton`（恢复、校验完整性、
/// 另存副本 / 导出独立 ZIP、删除）。
class LocalBackupListSection extends StatelessWidget {
  const LocalBackupListSection({
    super.key,
    required this.listing,
    required this.loading,
    required this.onRestoreZip,
    required this.onVerifyZip,
    required this.onExportZipCopy,
    required this.onDeleteZip,
    required this.onRestoreIncremental,
    required this.onVerifyIncremental,
    required this.onExportIncrementalAsZip,
    required this.onDeleteIncremental,
    this.enabled = true,
    this.error,
  });

  final LocalBackupListing? listing;
  final bool loading;
  final bool enabled;
  final String? error;
  final ValueChanged<CloudBackupEntry> onRestoreZip;
  final ValueChanged<CloudBackupEntry> onVerifyZip;
  final ValueChanged<CloudBackupEntry> onExportZipCopy;
  final ValueChanged<CloudBackupEntry> onDeleteZip;
  final ValueChanged<IncrementalSnapshotRef> onRestoreIncremental;
  final ValueChanged<IncrementalSnapshotRef> onVerifyIncremental;
  final ValueChanged<IncrementalSnapshotRef> onExportIncrementalAsZip;
  final ValueChanged<IncrementalSnapshotRef> onDeleteIncremental;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final mutedStyle = theme.textTheme.bodyMedium?.copyWith(
      color: colors.onSurfaceVariant,
    );
    final items = _items(listing);
    final Widget body;
    if (loading && items.isEmpty) {
      body = const Padding(
        padding: EdgeInsets.symmetric(vertical: AppSpacing.l),
        child: Center(child: DelayedLoadingIndicator()),
      );
    } else if (error != null && items.isEmpty) {
      body = Text(error!, style: mutedStyle?.copyWith(color: colors.error));
    } else if (items.isEmpty) {
      body = Text(l10n.localBackupNoBackups, style: mutedStyle);
    } else {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          for (final item in items)
            switch (item) {
              _ZipBackupItem(:final entry) => _zipTile(context, entry),
              _IncrementalBackupItem(:final snapshot) => _incrementalTile(
                context,
                snapshot,
              ),
            },
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(l10n.localBackupListTitle, style: theme.textTheme.titleMedium),
        const SizedBox(height: AppSpacing.s),
        AnimatedSize(
          duration: ExpressiveMotion.durationNonZero(
            context,
            ExpressiveMotion.medium,
          ),
          curve: ExpressiveMotion.effects,
          alignment: Alignment.topCenter,
          child: body,
        ),
      ],
    );
  }

  static List<_LocalListItem> _items(LocalBackupListing? listing) {
    if (listing == null) return const <_LocalListItem>[];
    final epoch = DateTime.fromMillisecondsSinceEpoch(0);
    final items = <_LocalListItem>[
      for (final entry in listing.zips)
        _ZipBackupItem(entry, entry.createdAt ?? entry.updatedAt ?? epoch),
      for (final snapshot in listing.incremental.snapshots)
        _IncrementalBackupItem(snapshot),
    ];
    final indexed = items.indexed.toList()
      ..sort((a, b) {
        final byTime = b.$2.time.compareTo(a.$2.time);
        return byTime != 0 ? byTime : a.$1.compareTo(b.$1);
      });
    return [for (final (_, item) in indexed) item];
  }

  Widget _zipTile(BuildContext context, CloudBackupEntry entry) {
    final l10n = context.l10n;
    final time = entry.createdAt ?? entry.updatedAt;
    final subtitle = <String>[
      if (time != null) formatCloudBackupTime(time),
      if (entry.size != null) formatCloudBackupBytes(entry.size!),
    ];
    return _tile(
      context,
      icon: FontAwesomeIcons.fileZipper,
      title: entry.fileName,
      subtitle: subtitle.isEmpty ? null : subtitle.join(' · '),
      missingSnapshot: false,
      onRestore: () => onRestoreZip(entry),
      menuItems: <Widget>[
        ExpressiveMenuItem(
          leadingIcon: const FaIcon(FontAwesomeIcons.rotateLeft),
          onPressed: () => onRestoreZip(entry),
          child: Text(l10n.localBackupRestoreAction),
        ),
        ExpressiveMenuItem(
          leadingIcon: const FaIcon(FontAwesomeIcons.shieldHalved),
          onPressed: () => onVerifyZip(entry),
          child: Text(l10n.localBackupVerifyAction),
        ),
        ExpressiveMenuItem(
          leadingIcon: const FaIcon(FontAwesomeIcons.fileExport),
          onPressed: () => onExportZipCopy(entry),
          child: Text(l10n.localBackupExportCopyAction),
        ),
        ExpressiveMenuItem(
          leadingIcon: const FaIcon(FontAwesomeIcons.trashCan),
          destructive: true,
          onPressed: () => onDeleteZip(entry),
          child: Text(l10n.localBackupDeleteAction),
        ),
      ],
    );
  }

  Widget _incrementalTile(
    BuildContext context,
    IncrementalSnapshotRef snapshot,
  ) {
    final l10n = context.l10n;
    final snap = snapshot.snapshot;
    final missing = snap == null;
    final subtitle = <String>[
      formatCloudBackupTime(snapshot.time),
      if (missing)
        l10n.localBackupIncrementalMissing
      else if (snap.size != null)
        formatCloudBackupBytes(snap.size!),
    ];
    return _tile(
      context,
      icon: FontAwesomeIcons.layerGroup,
      title: l10n.localBackupIncrementalEntryTitle,
      subtitle: subtitle.join(' · '),
      missingSnapshot: missing,
      onRestore: missing ? null : () => onRestoreIncremental(snapshot),
      menuItems: <Widget>[
        ExpressiveMenuItem(
          leadingIcon: const FaIcon(FontAwesomeIcons.rotateLeft),
          onPressed: missing ? null : () => onRestoreIncremental(snapshot),
          child: Text(l10n.localBackupRestoreAction),
        ),
        ExpressiveMenuItem(
          leadingIcon: const FaIcon(FontAwesomeIcons.shieldHalved),
          onPressed: missing ? null : () => onVerifyIncremental(snapshot),
          child: Text(l10n.localBackupVerifyAction),
        ),
        ExpressiveMenuItem(
          leadingIcon: const FaIcon(FontAwesomeIcons.fileZipper),
          onPressed: missing ? null : () => onExportIncrementalAsZip(snapshot),
          child: Text(l10n.localBackupExportZipAction),
        ),
        ExpressiveMenuItem(
          leadingIcon: const FaIcon(FontAwesomeIcons.trashCan),
          destructive: true,
          onPressed: () => onDeleteIncremental(snapshot),
          child: Text(l10n.localBackupDeleteAction),
        ),
      ],
    );
  }

  Widget _tile(
    BuildContext context, {
    required FaIconData icon,
    required String title,
    required String? subtitle,
    required bool missingSnapshot,
    required VoidCallback? onRestore,
    required List<Widget> menuItems,
  }) {
    final l10n = context.l10n;
    final colors = Theme.of(context).colorScheme;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: FaIcon(
        icon,
        size: 16,
        color: missingSnapshot ? colors.error : null,
      ),
      title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: subtitle == null
          ? null
          : Text(
              subtitle,
              style: missingSnapshot ? TextStyle(color: colors.error) : null,
            ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          IconButton(
            tooltip: l10n.localBackupRestoreAction,
            onPressed: enabled ? onRestore : null,
            icon: const FaIcon(FontAwesomeIcons.rotateLeft, size: 14),
          ),
          ExpressiveMenuButton(
            tooltip: l10n.localBackupMoreActions,
            enabled: enabled,
            icon: const FaIcon(FontAwesomeIcons.ellipsisVertical, size: 15),
            items: menuItems,
          ),
        ],
      ),
    );
  }
}

sealed class _LocalListItem {
  const _LocalListItem();

  DateTime get time;
}

class _ZipBackupItem extends _LocalListItem {
  const _ZipBackupItem(this.entry, this.time);

  final CloudBackupEntry entry;

  @override
  final DateTime time;
}

class _IncrementalBackupItem extends _LocalListItem {
  const _IncrementalBackupItem(this.snapshot);

  final IncrementalSnapshotRef snapshot;

  @override
  DateTime get time => snapshot.time;
}
