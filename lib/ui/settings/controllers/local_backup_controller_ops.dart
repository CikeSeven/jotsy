part of 'local_backup_controller.dart';

/// [LocalBackupController] 的增量恢复、完整性校验、副本导出、删除与清理操作。
extension LocalBackupControllerOps on LocalBackupController {
  /// 从本地增量快照恢复：解开索引与快照 → 只读预检 → [chooseBackupImportMode] → 恢复。
  Future<void> restoreIncremental(
    LocalBackupTarget target,
    IncrementalSnapshotRef snapshot,
  ) async {
    if (host.busy) return;
    final context = host.context;
    final l10n = context.l10n;
    final service = await _service();
    if (!context.mounted) return;
    final current = service.targets.targetById(target.id) ?? target;
    final options = current.options;
    var password = options.hasChain && options.chain == snapshot.chain
        ? options.incrementalZipPassword
        : null;
    var asked = false;
    IncrementalSnapshotOpened? opened;
    try {
      while (opened == null) {
        try {
          host.setBusy(true, l10n.localBackupBusyRead);
          opened = await service.openIncrementalSnapshot(
            current,
            snapshot,
            password: password,
            onProgress: _progressLabel(l10n.localBackupBusyReadProgress),
          );
        } on CloudIncrementalPasswordException {
          host.setBusy(false);
          if (!context.mounted) return;
          if (asked) host.showSnack(l10n.localBackupErrorWrongPassword);
          final input = await showBackupPasswordDialog(
            context,
            purpose: BackupPasswordPurpose.import,
            message: l10n.localBackupRestorePasswordMessage,
          );
          if (input == null || !context.mounted) return;
          password = input.isEmpty ? null : input;
          asked = true;
        }
      }
      host.setBusy(true, l10n.backupBusyInspect);
      final preview = await service.previewIncrementalSnapshot(opened);
      host.setBusy(false);
      if (!context.mounted) return;
      final mode = await chooseBackupImportMode(context, preview);
      if (!context.mounted || mode == null) return;
      host.setBusy(true, l10n.localBackupBusyRestore);
      final readProgress = _progressLabel(l10n.localBackupBusyReadProgress);
      final result = await service.restoreIncremental(
        current,
        opened,
        mode: mode,
        onProgress: (transferred, total) {
          if (total != null && transferred >= total) {
            host.setBusy(true, l10n.localBackupBusyRestore);
          } else {
            readProgress(transferred, total);
          }
        },
      );
      if (context.mounted) {
        host.showSnack(
          describeBackupImportResult(
            l10n,
            result,
            replaceAllMessage: l10n.localBackupRestoreSuccess,
          ),
        );
      }
    } catch (error) {
      if (context.mounted) {
        host.showSnack(describeLocalBackupError(l10n, error));
      }
    } finally {
      host.setBusy(false);
      await opened?.dispose();
    }
  }

  /// 校验完整 ZIP 完整性并弹出报告对话框。
  Future<void> verifyZip(
    LocalBackupTarget target,
    CloudBackupEntry entry,
  ) async {
    if (host.busy) return;
    final context = host.context;
    final l10n = context.l10n;
    final service = await _service();
    if (!context.mounted) return;
    final current = service.targets.targetById(target.id) ?? target;
    var password = current.options.effectiveFullZipPassword;
    var asked = false;
    while (true) {
      try {
        host.setBusy(true, l10n.localBackupBusyVerify);
        final report = await service.verifyZipBackup(
          current,
          entry,
          password: password,
          onPhase: (phase) =>
              host.setBusy(true, localBackupPhaseLabel(l10n, phase)),
        );
        host.setBusy(false);
        if (context.mounted) {
          await showLocalBackupVerificationDialog(context, report);
        }
        return;
      } on CloudIncrementalPasswordException {
        host.setBusy(false);
        if (!context.mounted) return;
        if (asked) host.showSnack(l10n.localBackupErrorWrongPassword);
        final input = await showBackupPasswordDialog(
          context,
          purpose: BackupPasswordPurpose.import,
          message: l10n.localBackupVerifyPasswordMessage,
        );
        if (input == null || !context.mounted) return;
        password = input.isEmpty ? null : input;
        asked = true;
      } catch (error) {
        host.setBusy(false);
        if (context.mounted) {
          host.showSnack(describeLocalBackupError(l10n, error));
        }
        return;
      }
    }
  }

  /// 深度校验增量快照完整性并弹出报告对话框。
  Future<void> verifyIncremental(
    LocalBackupTarget target,
    IncrementalSnapshotRef snapshot,
  ) async {
    if (host.busy) return;
    final context = host.context;
    final l10n = context.l10n;
    final service = await _service();
    if (!context.mounted) return;
    final current = service.targets.targetById(target.id) ?? target;
    var password =
        current.options.hasChain && current.options.chain == snapshot.chain
        ? current.options.incrementalZipPassword
        : null;
    var asked = false;
    while (true) {
      try {
        host.setBusy(true, l10n.localBackupBusyVerify);
        final report = await service.verifyIncrementalSnapshot(
          current,
          snapshot,
          password: password,
          deep: true,
          onPhase: (phase) =>
              host.setBusy(true, localBackupPhaseLabel(l10n, phase)),
        );
        host.setBusy(false);
        if (context.mounted) {
          await showLocalBackupVerificationDialog(context, report);
        }
        return;
      } on CloudIncrementalPasswordException {
        host.setBusy(false);
        if (!context.mounted) return;
        if (asked) host.showSnack(l10n.localBackupErrorWrongPassword);
        final input = await showBackupPasswordDialog(
          context,
          purpose: BackupPasswordPurpose.import,
          message: l10n.localBackupVerifyPasswordMessage,
        );
        if (input == null || !context.mounted) return;
        password = input.isEmpty ? null : input;
        asked = true;
      } catch (error) {
        host.setBusy(false);
        if (context.mounted) {
          host.showSnack(describeLocalBackupError(l10n, error));
        }
        return;
      }
    }
  }

  /// 将目录内的完整 ZIP 另存副本到系统指定位置。
  Future<void> exportZipCopy(
    LocalBackupTarget target,
    CloudBackupEntry entry,
  ) async {
    if (host.busy) return;
    final context = host.context;
    final l10n = context.l10n;
    final service = await _service();
    if (!context.mounted) return;
    File? tempFile;
    host.setBusy(true, l10n.localBackupBusyRead);
    try {
      tempFile = await service.readZipToTemp(
        target,
        entry,
        onProgress: _progressLabel(l10n.localBackupBusyReadProgress),
      );
      host.setBusy(false);
      if (!context.mounted) return;
      final saved = await BackupFileSaveService.saveBackupFile(
        zipFile: tempFile,
        fileName: entry.fileName,
        dialogTitle: l10n.dataMgmtSaveDialogTitle,
      );
      if (!context.mounted) return;
      if (saved == null || saved.trim().isEmpty) {
        host.showSnack(l10n.localBackupExportCopyCanceled);
      } else {
        host.showSnack(l10n.localBackupExportCopySuccess);
      }
    } catch (error) {
      host.setBusy(false);
      if (context.mounted) {
        host.showSnack(describeLocalBackupError(l10n, error));
      }
    } finally {
      if (tempFile != null && await tempFile.exists()) await tempFile.delete();
    }
  }

  /// 将任意历史增量快照重建为独立便携 ZIP 并交给系统保存。
  Future<void> exportIncrementalAsZip(
    LocalBackupTarget target,
    IncrementalSnapshotRef snapshot,
  ) async {
    if (host.busy) return;
    final context = host.context;
    final l10n = context.l10n;
    final service = await _service();
    if (!context.mounted) return;
    final current = service.targets.targetById(target.id) ?? target;
    final outputPassword = await showBackupPasswordDialog(
      context,
      purpose: BackupPasswordPurpose.export,
      confirmLabel: l10n.localBackupExportZipAction,
    );
    if (outputPassword == null || !context.mounted) return;

    var snapPassword =
        current.options.hasChain && current.options.chain == snapshot.chain
        ? current.options.incrementalZipPassword
        : null;
    var asked = false;
    File? zipFile;
    try {
      while (zipFile == null) {
        try {
          host.setBusy(true, l10n.localBackupBusyRead);
          zipFile = await service.exportIncrementalSnapshotAsZip(
            current,
            snapshot,
            snapshotPassword: snapPassword,
            outputZipPassword: outputPassword,
            onPhase: (phase) =>
                host.setBusy(true, localBackupPhaseLabel(l10n, phase)),
            onProgress: _progressLabel(l10n.localBackupBusyReadProgress),
          );
        } on CloudIncrementalPasswordException {
          host.setBusy(false);
          if (!context.mounted) return;
          if (asked) host.showSnack(l10n.localBackupErrorWrongPassword);
          final input = await showBackupPasswordDialog(
            context,
            purpose: BackupPasswordPurpose.import,
            message: l10n.localBackupRestorePasswordMessage,
          );
          if (input == null || !context.mounted) return;
          snapPassword = input.isEmpty ? null : input;
          asked = true;
        }
      }
      host.setBusy(false);
      if (!context.mounted) return;
      final saved = await BackupFileSaveService.saveBackupFile(
        zipFile: zipFile,
        fileName: buildCloudBackupFileName(snapshot.time),
        dialogTitle: l10n.dataMgmtSaveDialogTitle,
      );
      if (!context.mounted) return;
      if (saved == null || saved.trim().isEmpty) {
        host.showSnack(l10n.localBackupExportCopyCanceled);
      } else {
        host.showSnack(l10n.localBackupExportCopySuccess);
      }
    } catch (error) {
      host.setBusy(false);
      if (context.mounted) {
        host.showSnack(describeLocalBackupError(l10n, error));
      }
    } finally {
      if (zipFile != null && await zipFile.exists()) await zipFile.delete();
    }
  }

  Future<bool> deleteZip(
    LocalBackupTarget target,
    CloudBackupEntry entry,
  ) async {
    if (host.busy) return false;
    final context = host.context;
    final l10n = context.l10n;
    if (!await confirmLocalBackupDeleteZip(context, entry.fileName) ||
        !context.mounted) {
      return false;
    }
    host.setBusy(true, l10n.localBackupBusyDelete);
    try {
      await (await _service()).deleteZipBackup(target, entry);
      if (context.mounted) host.showSnack(l10n.localBackupDeleteSuccess);
      return true;
    } catch (error) {
      if (context.mounted) {
        host.showSnack(describeLocalBackupError(l10n, error));
      }
      return false;
    } finally {
      host.setBusy(false);
    }
  }

  Future<bool> deleteIncremental(
    LocalBackupTarget target,
    IncrementalSnapshotRef snapshot,
  ) async {
    if (host.busy) return false;
    final context = host.context;
    final l10n = context.l10n;
    if (!await confirmLocalBackupDeleteIncremental(
          context,
          formatCloudBackupTime(snapshot.time),
        ) ||
        !context.mounted) {
      return false;
    }
    host.setBusy(true, l10n.localBackupBusyDelete);
    try {
      await (await _service()).deleteIncrementalSnapshot(target, snapshot);
      if (context.mounted) host.showSnack(l10n.localBackupDeleteSuccess);
      return true;
    } catch (error) {
      if (context.mounted) {
        host.showSnack(describeLocalBackupError(l10n, error));
      }
      return false;
    } finally {
      host.setBusy(false);
    }
  }

  Future<bool> cleanStaleFiles(LocalBackupTarget target) async {
    if (host.busy) return false;
    final context = host.context;
    final l10n = context.l10n;
    host.setBusy(true, l10n.localBackupBusyClean);
    try {
      final result = await (await _service()).cleanStaleFiles(target);
      if (context.mounted) {
        if (result.deletedFiles == 0) {
          host.showSnack(l10n.localBackupCleanNothing);
        } else {
          host.showSnack(
            l10n.localBackupCleanDone(
              result.deletedFiles,
              formatCloudBackupBytes(result.freedBytes),
            ),
          );
        }
      }
      return result.deletedFiles > 0;
    } catch (error) {
      if (context.mounted) {
        host.showSnack(describeLocalBackupError(l10n, error));
      }
      return false;
    } finally {
      host.setBusy(false);
    }
  }

  Future<CloudIncrementalChainChoice?> _resolveChain(
    BuildContext context,
    CloudIncrementalChainContext chain,
  ) async {
    final l10n = context.l10n;
    final existing = chain.existingChain;
    if (existing != null) {
      host.setBusy(true, l10n.localBackupBusyCheck);
      final encrypted = await chain.isExistingEncrypted();
      host.setBusy(false);
      if (!context.mounted) return null;
      if (!encrypted) {
        final answer = await askLocalIncrementalExistingPlain(context);
        if (answer == null || !context.mounted) return null;
        if (answer == CloudIncrementalChainAnswer.continueExisting) {
          host.setBusy(true, l10n.localBackupBusyCheck);
          return CloudIncrementalChainChoice(chain: existing, password: '');
        }
      } else {
        final answer = await _askExistingPassword(context, chain);
        if (answer == null) return null;
        if (answer.password case final password?) {
          host.setBusy(true, l10n.localBackupBusyCheck);
          return CloudIncrementalChainChoice(
            chain: existing,
            password: password,
          );
        }
      }
    }
    if (!context.mounted) return null;
    final password = await showBackupPasswordDialog(
      context,
      purpose: BackupPasswordPurpose.export,
      confirmLabel: l10n.localBackupBackupNow,
      message: l10n.localBackupNewPasswordMessage,
    );
    if (password == null || !context.mounted) return null;
    host.setBusy(true, l10n.localBackupBusyCheck);
    return CloudIncrementalChainChoice(
      chain: chain.newChainId(),
      password: password,
    );
  }

  Future<({String? password})?> _askExistingPassword(
    BuildContext context,
    CloudIncrementalChainContext chain,
  ) async {
    final l10n = context.l10n;
    while (true) {
      if (!context.mounted) return null;
      final password = await showBackupPasswordDialog(
        context,
        purpose: BackupPasswordPurpose.import,
        confirmLabel: l10n.localBackupContinueExisting,
        message: l10n.localBackupExistingEncryptedMessage,
      );
      if (password == null || !context.mounted) return null;
      host.setBusy(true, l10n.localBackupBusyCheck);
      final ok = password.isNotEmpty && await chain.verify(password);
      host.setBusy(false);
      if (ok) return (password: password);
      if (!context.mounted) return null;
      final answer = await askLocalIncrementalWrongPassword(context);
      if (answer == null) return null;
      if (answer == CloudIncrementalChainAnswer.startNew) {
        return (password: null);
      }
    }
  }
}

String _incrementalPhaseLabel(
  AppLocalizations l10n,
  CloudIncrementalPhase phase,
) => switch (phase) {
  CloudIncrementalPhase.scanning => l10n.localBackupBusyScan,
  CloudIncrementalPhase.checking => l10n.localBackupBusyCheck,
  CloudIncrementalPhase.uploading => l10n.localBackupBusyWriteProgress(0),
  CloudIncrementalPhase.pruning => l10n.localBackupBusyPrune,
};
