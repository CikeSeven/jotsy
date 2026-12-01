import '../../../core/services/cloud_backup_incremental_state.dart';
import '../../../core/services/cloud_backup_models.dart';
import '../../../core/services/local_backup_models.dart';
import '../../../l10n/app_localizations.dart';
import '../controllers/local_backup_failure.dart';
import 'cloud_backup_labels.dart';

/// 本地备份界面展示文案映射（复用字节与时间格式化，不重复造轮子）。

String localBackupModeLabel(AppLocalizations l10n, LocalBackupMode mode) =>
    switch (mode) {
      LocalBackupMode.incremental => l10n.localBackupModeIncremental,
      LocalBackupMode.fullZip => l10n.localBackupModeFullZip,
    };

String localBackupIntervalLabel(
  AppLocalizations l10n,
  LocalAutoBackupInterval interval,
) => switch (interval) {
  LocalAutoBackupInterval.onChange => l10n.localBackupIntervalOnChange,
  LocalAutoBackupInterval.daily => l10n.localBackupIntervalDaily,
  LocalAutoBackupInterval.weekly => l10n.localBackupIntervalWeekly,
  LocalAutoBackupInterval.monthly => l10n.localBackupIntervalMonthly,
};

String localBackupTargetPolicySummary(
  AppLocalizations l10n,
  LocalBackupOptions options,
) {
  final mode = localBackupModeLabel(l10n, options.mode);
  if (options.autoBackup) {
    return l10n.localBackupSummaryAuto(
      mode,
      localBackupIntervalLabel(l10n, options.autoInterval),
    );
  }
  return l10n.localBackupSummaryManual(mode);
}

String localBackupPhaseLabel(AppLocalizations l10n, LocalBackupPhase phase) =>
    switch (phase) {
      LocalBackupPhase.checkingFolder => l10n.localBackupBusyCheck,
      LocalBackupPhase.scanning => l10n.localBackupBusyScan,
      LocalBackupPhase.packing => l10n.localBackupBusyPack,
      LocalBackupPhase.writing => l10n.localBackupBusyWrite,
      LocalBackupPhase.pruning => l10n.localBackupBusyPrune,
      LocalBackupPhase.verifying => l10n.localBackupBusyVerify,
      LocalBackupPhase.reading => l10n.localBackupBusyRead,
      LocalBackupPhase.restoring => l10n.localBackupBusyRestore,
    };

/// 自动备份上一次的结果文案（用于位置详情页的状态行）。
String? localAutoBackupStatusText(
  AppLocalizations l10n,
  CloudAutoBackupStatus? status,
) {
  if (status == null) return null;
  final time = formatCloudBackupTime(status.at);
  return switch (status.outcome) {
    CloudAutoBackupOutcome.uploaded => l10n.localAutoBackupLastWritten(
      time,
      formatCloudBackupBytes(status.bytes ?? 0),
    ),
    CloudAutoBackupOutcome.unchanged => l10n.localAutoBackupLastUnchanged(time),
    CloudAutoBackupOutcome.needsManual ||
    CloudAutoBackupOutcome.failed => l10n.localAutoBackupLastFailed(
      time,
      status.failure == null
          ? l10n.localBackupErrorUnknown
          : describeLocalBackupFailure(
              l10n,
              CloudBackupException(status.failure!),
            ),
    ),
  };
}
