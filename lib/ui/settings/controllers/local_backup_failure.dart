import 'dart:io';

import '../../../core/services/cloud_backup_incremental_io.dart';
import '../../../core/services/cloud_backup_incremental_packs.dart';
import '../../../core/services/cloud_backup_models.dart';
import '../../../core/services/local_backup_models.dart';
import '../../../l10n/app_localizations.dart';

/// 本地备份操作失败的提示文案（不向用户暴露原始系统异常或内部路径细节）。
String describeLocalBackupError(AppLocalizations l10n, Object error) =>
    l10n.localBackupOperationFailed(describeLocalBackupFailure(l10n, error));

/// 失败原因本身（不带“操作失败”前缀），自动备份状态行共用。
String describeLocalBackupFailure(AppLocalizations l10n, Object error) {
  return switch (error) {
    LocalBackupException(:final failure) => describeLocalBackupFailureKind(
      l10n,
      failure,
    ),
    CloudBackupException(:final failure) => describeLocalBackupFailureKind(
      l10n,
      LocalBackupException.fromCloud(CloudBackupException(failure)).failure,
    ),
    CloudIncrementalPasswordException() => l10n.localBackupErrorWrongPassword,
    IncrementalMediaChangedException() => l10n.localBackupErrorMediaChanged,
    FormatException(:final message)
        when message.toLowerCase().contains('password') =>
      l10n.localBackupErrorWrongPassword,
    FormatException() => l10n.localBackupErrorCorrupted,
    FileSystemException() => l10n.localBackupErrorIo,
    _ => l10n.localBackupErrorUnknown,
  };
}

String describeLocalBackupFailureKind(
  AppLocalizations l10n,
  LocalBackupFailure failure,
) => switch (failure) {
  LocalBackupFailure.invalidPath => l10n.localBackupErrorInvalidPath,
  LocalBackupFailure.duplicateFolder => l10n.localBackupErrorDuplicateFolder,
  LocalBackupFailure.permissionDenied => l10n.localBackupErrorPermissionDenied,
  LocalBackupFailure.folderNotFound => l10n.localBackupErrorFolderNotFound,
  LocalBackupFailure.storageFull => l10n.localBackupErrorStorageFull,
  LocalBackupFailure.fileNotFound => l10n.localBackupErrorFileNotFound,
  LocalBackupFailure.corrupted => l10n.localBackupErrorCorrupted,
  LocalBackupFailure.wrongPassword => l10n.localBackupErrorWrongPassword,
  LocalBackupFailure.mediaChanged => l10n.localBackupErrorMediaChanged,
  LocalBackupFailure.platformUnavailable =>
    l10n.localBackupErrorPlatformUnavailable,
  LocalBackupFailure.ioError => l10n.localBackupErrorIo,
};
