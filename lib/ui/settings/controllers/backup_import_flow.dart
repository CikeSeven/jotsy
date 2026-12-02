import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../../core/services/backup_import_models.dart';
import '../../../l10n/app_localizations.dart';
import '../widgets/backup_import_folder_section.dart';
import '../widgets/backup_import_locked_section.dart';
import '../widgets/backup_import_options_sheet.dart';
import '../widgets/backup_overwrite_warning_dialog.dart';

/// 本地导入与 WebDAV 恢复共用的导入决策：先选导入方式，会改写本机数据的
/// 方式再经严重警告确认。返回最终方式；任何一步取消都返回 null，调用方据此
/// 不做任何写入。
///
/// 所有导入入口都必须经过这里，覆盖本机数据前一定有严重警告。
///
/// 其他应用的导出带有来源日记本 / 文件夹时传入 [folderChoice]，带有上锁日记时
/// 传入 [lockedChoice]；覆盖警告按最终选中组合对应的预检结果说明。
Future<BackupImportMode?> chooseBackupImportMode(
  BuildContext context,
  BackupArchivePreview preview, {
  BackupImportFolderChoice? folderChoice,
  BackupImportLockedChoice? lockedChoice,
}) async {
  final mode = await showBackupImportOptionsSheet(
    context,
    preview: preview,
    folderChoice: folderChoice,
    lockedChoice: lockedChoice,
  );
  if (mode == null || !context.mounted) return null;
  final effectivePreview = lockedChoice != null
      ? lockedChoice.previewFor(folderChoice?.selected, lockedChoice.selected)
      : (folderChoice?.preview ?? preview);
  if (mode.overwritesLocalData &&
      !await showBackupOverwriteWarningDialog(
        context,
        mode: mode,
        preview: effectivePreview,
      )) {
    return null;
  }
  return mode;
}

/// 经系统文件选择器挑选待导入文件，并在 Android / iOS 把大文件拷入应用缓存期间
/// 立即挂上忙碌遮罩、锁住页面交互。
///
/// 取消或读取失败时自动撤下遮罩并弹出对应提示后返回 null；成功拿到文件路径时
/// **保留当前忙碌态**，交由调用方无缝衔接预检，避免遮罩先隐后显而闪烁。
Future<String?> pickBackupImportFile({
  required BuildContext context,
  required String dialogTitle,
  required FileType type,
  List<String>? allowedExtensions,
  required void Function(bool busy, {String text, Object? progressKey}) setBusy,
  required void Function(String message) showSnack,
}) async {
  final l10n = context.l10n;
  var sawFileLoading = false;
  final FilePickerResult? picked;
  try {
    picked = await FilePicker.platform.pickFiles(
      dialogTitle: dialogTitle,
      type: type,
      allowedExtensions: allowedExtensions,
      // Android 上选完数 GB 大文件返回应用后，file_picker 会先在后台线程把
      // content:// 流拷进应用缓存目录；期间经 onFileLoading(picking) 立即显示
      // 忙碌遮罩并锁住返回与点击，直到拿到路径再衔接解压/解析进度。
      onFileLoading: (FilePickerStatus status) {
        if (!context.mounted) return;
        if (status == FilePickerStatus.picking) {
          sawFileLoading = true;
          setBusy(
            true,
            text: l10n.backupBusyPrepareFile,
            progressKey: BackupImportStage.preparingFile,
          );
        }
      },
    );
  } on PlatformException catch (error) {
    setBusy(false);
    if (context.mounted) {
      showSnack(
        error.code == 'unknown_path'
            ? l10n.backupImportFileReadFailed
            : l10n.dataMgmtImportFailed('${error.message ?? error}'),
      );
    }
    return null;
  } catch (error) {
    setBusy(false);
    if (context.mounted) {
      showSnack(l10n.dataMgmtImportFailed('$error'));
    }
    return null;
  }
  if (!context.mounted) {
    setBusy(false);
    return null;
  }
  final path = picked?.files.firstOrNull?.path;
  if (path == null) {
    setBusy(false);
    showSnack(
      sawFileLoading
          ? l10n.backupImportFileReadFailed
          : l10n.dataMgmtImportCanceled,
    );
    return null;
  }
  return path;
}

/// 把核心层上报的导入阶段进度转成遮罩文案、进度条比例与副文案。
({String label, String? detail, double? progress, Object progressKey})
describeBackupImportProgress(
  AppLocalizations l10n,
  BackupImportProgress progress,
) {
  final label = switch (progress.stage) {
    BackupImportStage.preparingFile => l10n.backupBusyPrepareFile,
    BackupImportStage.extracting => l10n.backupBusyExtract,
    BackupImportStage.decrypting => l10n.backupBusyDecrypt,
    BackupImportStage.parsing => l10n.backupBusyParse,
    BackupImportStage.probingAudio => l10n.backupBusyProbeAudio,
    BackupImportStage.buildingPreview => l10n.backupBusyInspect,
    BackupImportStage.importing => l10n.dataMgmtBusyImport,
  };
  final done = progress.done;
  final total = progress.total;
  final hasCount = done != null && total != null && total > 0;
  final String? detail;
  if (!hasCount) {
    detail = null;
  } else if (progress.isByteUnit) {
    detail = '${l10n.formatByteSize(done)} / ${l10n.formatByteSize(total)}';
  } else if (progress.stage == BackupImportStage.parsing ||
      progress.stage == BackupImportStage.importing) {
    detail = l10n.backupProgressDiaries(done, total);
  } else {
    detail = '$done / $total';
  }
  return (
    label: label,
    detail: detail,
    progress: progress.fraction,
    progressKey: progress.stage,
  );
}

/// 导入结果提示：合并说明新增/跳过的篇数，文件带纪念日时另起一行写纪念日
/// 的统计，新增了日记模板、日记本、写入了心情、留言或待办时各再起一行；覆盖全部沿用各入口原有的成功文案
/// [replaceAllMessage]（本地导入与 WebDAV 恢复不同）。
String describeBackupImportResult(
  AppLocalizations l10n,
  BackupImportResult result, {
  required String replaceAllMessage,
}) {
  final diaries = _describeDiaries(l10n, result, replaceAllMessage);
  if (result.mode == BackupImportMode.replaceAll) return diaries;
  return <String>[
    diaries,
    if (result.touchedAnniversaries) _describeAnniversaries(l10n, result),
    if (result.addedTemplates > 0)
      l10n.backupImportTemplateMergeResult(result.addedTemplates),
    if (result.addedNotebooks > 0)
      l10n.backupImportNotebookMergeResult(result.addedNotebooks),
    if (result.replacedDayMoods > 0)
      l10n.backupImportDayMoodOverwriteResult(
        result.addedDayMoods,
        result.replacedDayMoods,
      )
    else if (result.addedDayMoods > 0)
      l10n.backupImportDayMoodMergeResult(result.addedDayMoods),
    if (result.replacedComments > 0)
      l10n.backupImportCommentOverwriteResult(
        result.addedComments,
        result.replacedComments,
      )
    else if (result.addedComments > 0)
      l10n.backupImportCommentMergeResult(result.addedComments),
    if (result.replacedTodos > 0)
      l10n.backupImportTodoOverwriteResult(
        result.addedTodos,
        result.replacedTodos,
      )
    else if (result.addedTodos > 0)
      l10n.backupImportTodoMergeResult(result.addedTodos),
  ].join('\n');
}

String _describeAnniversaries(
  AppLocalizations l10n,
  BackupImportResult result,
) {
  return switch (result.mode) {
    BackupImportMode.mergeOverwrite =>
      l10n.backupImportAnniversaryOverwriteResult(
        result.addedAnniversaries,
        result.replacedAnniversaries,
      ),
    _ when result.skippedAnniversaries > 0 =>
      l10n.backupImportAnniversaryMergeSkippedResult(
        result.addedAnniversaries,
        result.skippedAnniversaries,
      ),
    _ => l10n.backupImportAnniversaryMergeResult(result.addedAnniversaries),
  };
}

String _describeDiaries(
  AppLocalizations l10n,
  BackupImportResult result,
  String replaceAllMessage,
) {
  return switch (result.mode) {
    BackupImportMode.replaceAll => replaceAllMessage,
    BackupImportMode.mergeOverwrite => l10n.backupImportOverwriteResult(
      result.addedDiaries,
      result.replacedDiaries,
    ),
    BackupImportMode.merge when result.skippedDiaries > 0 =>
      l10n.backupImportMergeSkippedResult(
        result.addedDiaries,
        result.skippedDiaries,
      ),
    BackupImportMode.merge => l10n.backupImportMergeResult(result.addedDiaries),
  };
}
