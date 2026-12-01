import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/app_service.dart';
import '../../../core/services/backup_file_save_service.dart';
import '../../../core/services/cloud_backup_incremental.dart';
import '../../../core/services/cloud_backup_incremental_io.dart';
import '../../../core/services/cloud_backup_incremental_prune.dart';
import '../../../core/services/cloud_backup_incremental_restore.dart';
import '../../../core/services/cloud_backup_models.dart';
import '../../../core/services/local_backup_models.dart';
import '../../../core/services/local_backup_service.dart';
import '../../../l10n/app_localizations.dart';
import '../../widgets/backup_password_dialog.dart';
import '../widgets/cloud_backup_dialogs.dart' show CloudIncrementalChainAnswer;
import '../widgets/cloud_backup_labels.dart';
import '../widgets/local_backup_dialogs.dart';
import '../widgets/local_backup_labels.dart';
import 'backup_import_flow.dart';
import 'local_backup_failure.dart';

part 'local_backup_controller_ops.dart';

/// 本地备份页面提供给控制器的上下文、忙碌遮罩与提示出口。
abstract interface class LocalBackupHost {
  BuildContext get context;
  WidgetRef get ref;
  bool get busy;
  void setBusy(bool busy, [String text = '']);
  void showSnack(String message);
}

/// 本地备份界面业务流程编排（不构建页面 UI）。
///
/// 职责边界：
/// - 文件夹添加、重命名、更换、移除、打开文件管理器与策略设置；
/// - 增量备份、完整 ZIP 备份与恢复流程（恢复前严格只读预检并经
///   [chooseBackupImportMode]）；
/// - 完整性校验、导出副本、删除与冗余清理见 `local_backup_controller_ops.dart`；
/// - 弹窗出现前先撤下忙碌遮罩，确保交互不阻塞。
class LocalBackupController {
  LocalBackupController(this.host);

  final LocalBackupHost host;

  Future<LocalBackupService> _service() =>
      host.ref.read(localBackupServiceProvider.future);

  CloudBackupProgress _progressLabel(String Function(int percent) format) {
    var lastPercent = -1;
    return (transferred, total) {
      if (total == null || total <= 0) return;
      final percent = (transferred * 100 ~/ total).clamp(0, 100);
      if (percent == lastPercent) return;
      lastPercent = percent;
      host.setBusy(true, format(percent));
    };
  }

  /// 调起系统目录选择器并新增本地备份位置；取消或失败返回 null。
  Future<LocalBackupTarget?> addFolder() async {
    if (host.busy) return null;
    final context = host.context;
    final l10n = context.l10n;
    try {
      final service = await _service();
      final picked = await service.pickAndValidateFolder(
        dialogTitle: l10n.localBackupPickFolderTitle,
      );
      if (picked == null || !context.mounted) return null;
      final existed = service.targets.targets.any(
        (item) =>
            item.storageKind == picked.storageKind &&
            item.location == picked.location,
      );
      host.setBusy(true, l10n.localBackupBusySave);
      final target = await service.addFolderTarget(picked);
      if (context.mounted) {
        host.showSnack(
          existed
              ? l10n.localBackupFolderAlreadyAdded
              : l10n.localBackupFolderAdded,
        );
      }
      return target;
    } catch (error) {
      if (context.mounted) {
        host.showSnack(describeLocalBackupError(l10n, error));
      }
      return null;
    } finally {
      host.setBusy(false);
    }
  }

  Future<LocalBackupTarget?> changeFolder(LocalBackupTarget target) async {
    if (host.busy) return null;
    final context = host.context;
    final l10n = context.l10n;
    try {
      final service = await _service();
      final updated = await service.changeFolder(
        target,
        dialogTitle: l10n.localBackupPickFolderTitle,
      );
      if (updated != null && context.mounted) {
        host.showSnack(l10n.localBackupFolderChanged);
      }
      return updated;
    } catch (error) {
      if (context.mounted) {
        host.showSnack(describeLocalBackupError(l10n, error));
      }
      return null;
    }
  }

  Future<bool> renameTarget(LocalBackupTarget target) async {
    if (host.busy) return false;
    final context = host.context;
    final l10n = context.l10n;
    final nextName = await showLocalBackupRenameDialog(
      context,
      initialName: target.name,
    );
    if (nextName == null || !context.mounted || nextName == target.name) {
      return false;
    }
    host.setBusy(true, l10n.localBackupBusySave);
    try {
      await (await _service()).renameTarget(target.id, nextName);
      if (context.mounted) host.showSnack(l10n.localBackupRenamed);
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

  Future<bool> removeTarget(LocalBackupTarget target) async {
    if (host.busy) return false;
    final context = host.context;
    final l10n = context.l10n;
    if (!await confirmLocalBackupRemoveTarget(context) || !context.mounted) {
      return false;
    }
    host.setBusy(true, l10n.localBackupBusySave);
    try {
      await (await _service()).removeTarget(target.id);
      if (context.mounted) host.showSnack(l10n.localBackupRemoved);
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

  Future<void> openInFileManager(LocalBackupTarget target) async {
    final context = host.context;
    final l10n = context.l10n;
    try {
      final ok = await (await _service()).openInFileManager(target);
      if (!ok && context.mounted) {
        host.showSnack(l10n.localBackupOpenFolderFailed);
      }
    } catch (_) {
      if (context.mounted) host.showSnack(l10n.localBackupOpenFolderFailed);
    }
  }

  Future<void> updateOptions(
    LocalBackupTarget target,
    LocalBackupOptions Function(LocalBackupOptions options) update,
  ) async {
    final context = host.context;
    try {
      await (await _service()).targets.updateOptions(target.id, update);
    } catch (error) {
      if (context.mounted) {
        host.showSnack(describeLocalBackupError(context.l10n, error));
      }
    }
  }

  Future<bool> configureFullZipPassword(LocalBackupTarget target) async {
    if (host.busy) return false;
    final context = host.context;
    final l10n = context.l10n;
    final password = await showLocalBackupZipPasswordConfigDialog(
      context,
      currentlyEncrypted: target.options.isFullZipEncrypted,
    );
    if (password == null || !context.mounted) return false;
    host.setBusy(true, l10n.localBackupBusySave);
    try {
      await (await _service()).targets.updateOptions(
        target.id,
        (current) => current.withFullZipPassword(password),
      );
      if (context.mounted) {
        host.showSnack(
          password.isEmpty
              ? l10n.localBackupZipPasswordCleared
              : l10n.localBackupZipPasswordSaved,
        );
      }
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

  Future<bool> forgetIncrementalChain(LocalBackupTarget target) async {
    if (host.busy) return false;
    final context = host.context;
    final l10n = context.l10n;
    if (!await confirmLocalBackupForgetChain(context) || !context.mounted) {
      return false;
    }
    host.setBusy(true, l10n.localBackupBusySave);
    try {
      await (await _service()).forgetIncrementalChain(target.id);
      if (context.mounted) host.showSnack(l10n.localBackupChainForgotten);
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

  /// 执行增量备份；成功写入或确认无变化返回 true。
  Future<bool> backupIncremental(LocalBackupTarget target) async {
    if (host.busy) return false;
    final context = host.context;
    final l10n = context.l10n;
    final service = await _service();
    if (!context.mounted) return false;
    var resetOnce = false;
    while (true) {
      try {
        host.setBusy(true, l10n.localBackupBusyScan);
        final result = await service.backupIncremental(
          target,
          resolveChain: (chain) => _resolveChain(context, chain),
          onPhase: (phase) =>
              host.setBusy(true, _incrementalPhaseLabel(l10n, phase)),
          onProgress: _progressLabel(l10n.localBackupBusyWriteProgress),
        );
        host.setBusy(false);
        if (!context.mounted) return true;
        switch (result.outcome) {
          case CloudIncrementalBackupOutcome.uploaded:
            host.showSnack(
              l10n.localBackupWriteSuccess(
                formatCloudBackupBytes(result.bytes),
              ),
            );
          case CloudIncrementalBackupOutcome.unchanged:
            host.showSnack(l10n.localBackupUnchanged);
          case CloudIncrementalBackupOutcome.cancelled:
          case CloudIncrementalBackupOutcome.needsManual:
            return false;
        }
        return true;
      } on CloudIncrementalPasswordException {
        host.setBusy(false);
        if (!context.mounted) return false;
        if (resetOnce) {
          host.showSnack(
            describeLocalBackupError(
              l10n,
              const CloudIncrementalPasswordException(''),
            ),
          );
          return false;
        }
        final reset = await confirmLocalBackupForgetChain(
          context,
          content: l10n.localBackupRememberedMismatchContent,
        );
        if (!reset || !context.mounted) return false;
        await service.forgetIncrementalChain(target.id);
        resetOnce = true;
      } catch (error) {
        host.setBusy(false);
        if (context.mounted) {
          host.showSnack(describeLocalBackupError(l10n, error));
        }
        return false;
      }
    }
  }

  /// 生成完整 ZIP 备份；[useConfiguredPassword] 为 true 时采用位置已保存的完整
  /// ZIP 密码，否则弹出可选密码框。
  Future<bool> backupFullZip(
    LocalBackupTarget target, {
    bool useConfiguredPassword = false,
  }) async {
    if (host.busy) return false;
    final context = host.context;
    final l10n = context.l10n;
    final service = await _service();
    if (!context.mounted) return false;
    final current = service.targets.targetById(target.id) ?? target;
    String? password;
    if (useConfiguredPassword) {
      password = current.options.effectiveFullZipPassword;
    } else {
      password = await showBackupPasswordDialog(
        context,
        purpose: BackupPasswordPurpose.export,
        confirmLabel: l10n.localBackupBackupFullZip,
      );
      if (!context.mounted || password == null) return false;
    }

    host.setBusy(true, l10n.localBackupBusyPack);
    try {
      final result = await service.backupFullZip(
        current,
        zipPassword: password,
        onPhase: (phase) =>
            host.setBusy(true, localBackupPhaseLabel(l10n, phase)),
        onProgress: _progressLabel(l10n.localBackupBusyWriteProgress),
      );
      if (context.mounted) {
        host.showSnack(
          l10n.localBackupWriteSuccess(formatCloudBackupBytes(result.bytes)),
        );
      }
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

  /// 从本地完整 ZIP 恢复：只读预检 → [chooseBackupImportMode]（含覆盖警告）→ 恢复。
  Future<void> restoreZip(
    LocalBackupTarget target,
    CloudBackupEntry entry,
  ) async {
    if (host.busy) return;
    final context = host.context;
    final l10n = context.l10n;
    final service = await _service();
    if (!context.mounted) return;
    final current = service.targets.targetById(target.id) ?? target;

    File? zipFile;
    host.setBusy(true, l10n.localBackupBusyRead);
    try {
      zipFile = await service.readZipToTemp(
        current,
        entry,
        onProgress: _progressLabel(l10n.localBackupBusyReadProgress),
      );
      host.setBusy(true, l10n.backupBusyInspect);
      String? password;
      if (await service.isLocalBackupPasswordProtected(zipFile)) {
        final remembered = current.options.effectiveFullZipPassword;
        if (remembered != null) {
          try {
            await service.inspectLocalBackup(
              zipFile: zipFile,
              zipPassword: remembered,
            );
            password = remembered;
          } on FormatException {
            password = null;
          }
        }
        if (password == null) {
          host.setBusy(false);
          if (!context.mounted) return;
          password = await showBackupPasswordDialog(
            context,
            purpose: BackupPasswordPurpose.import,
            message: l10n.localBackupRestorePasswordMessage,
          );
          if (!context.mounted || password == null) return;
          host.setBusy(true, l10n.backupBusyInspect);
        }
      }
      final preview = await service.inspectLocalBackup(
        zipFile: zipFile,
        zipPassword: password,
      );
      host.setBusy(false);
      if (!context.mounted) return;
      final mode = await chooseBackupImportMode(context, preview);
      if (!context.mounted || mode == null) return;
      host.setBusy(true, l10n.localBackupBusyRestore);
      final result = await service.restoreFromLocalZip(
        zipFile: zipFile,
        zipPassword: password,
        mode: mode,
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
      if (zipFile != null && await zipFile.exists()) await zipFile.delete();
    }
  }
}
