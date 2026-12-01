import 'package:flutter/material.dart';

import '../../../core/services/cloud_backup_incremental_state.dart';
import '../../../core/services/local_backup_service.dart';
import '../../../l10n/app_localizations.dart';
import 'cloud_backup_labels.dart';

/// 按本地备份位置订阅本机状态并在自动备份 / 手动备份后实时刷新。
class LocalBackupTargetStateBuilder extends StatefulWidget {
  const LocalBackupTargetStateBuilder({
    super.key,
    required this.service,
    required this.targetId,
    required this.builder,
  });

  final LocalBackupService service;
  final String targetId;
  final Widget Function(
    BuildContext context,
    LocalBackupTargetStatusSnapshot snapshot,
  )
  builder;

  @override
  State<LocalBackupTargetStateBuilder> createState() =>
      _LocalBackupTargetStateBuilderState();
}

class _LocalBackupTargetStateBuilderState
    extends State<LocalBackupTargetStateBuilder> {
  CloudBackupLocalState? _localState;
  LocalBackupTargetStatusSnapshot _snapshot =
      const LocalBackupTargetStatusSnapshot.empty();

  @override
  void initState() {
    super.initState();
    widget.service.localState().then((state) {
      if (!mounted) return;
      _localState = state;
      state.revision.addListener(_reload);
      _reload();
    });
  }

  @override
  void didUpdateWidget(covariant LocalBackupTargetStateBuilder oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.targetId != widget.targetId) {
      _reload();
    }
  }

  @override
  void dispose() {
    _localState?.revision.removeListener(_reload);
    super.dispose();
  }

  Future<void> _reload() async {
    final next = await widget.service.readTargetStatus(widget.targetId);
    if (mounted) setState(() => _snapshot = next);
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _snapshot);
}

/// 本地备份位置列表行上的自动备份状态行：开启自动备份且有执行记录时展示，
/// 失败时标红让用户在总览页一眼可见。
class LocalAutoBackupTileStatus extends StatelessWidget {
  const LocalAutoBackupTileStatus({
    super.key,
    required this.service,
    required this.targetId,
  });

  final LocalBackupService service;
  final String targetId;

  @override
  Widget build(BuildContext context) {
    return LocalBackupTargetStateBuilder(
      service: service,
      targetId: targetId,
      builder: (context, snapshot) {
        final target = service.targets.targetById(targetId);
        if (target == null || !target.options.autoBackup) {
          return const SizedBox.shrink();
        }
        final status = snapshot.latestAutoStatus(target.options);
        if (status == null) return const SizedBox.shrink();
        final l10n = context.l10n;
        final colorScheme = Theme.of(context).colorScheme;
        final (text, warn) = switch (status.outcome) {
          CloudAutoBackupOutcome.uploaded ||
          CloudAutoBackupOutcome.unchanged => (
            l10n.localAutoBackupTileOk(formatCloudBackupTime(status.at)),
            false,
          ),
          CloudAutoBackupOutcome.needsManual || CloudAutoBackupOutcome.failed =>
            (l10n.localAutoBackupTileFailed, true),
        };
        return Text(
          text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
            color: warn ? colorScheme.error : colorScheme.onSurfaceVariant,
          ),
        );
      },
    );
  }
}
