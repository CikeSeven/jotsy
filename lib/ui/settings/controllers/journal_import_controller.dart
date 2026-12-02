import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/app_service.dart';
import '../../../core/services/backup_import_models.dart';
import '../../../core/services/diary_media_storage_service.dart';
import '../../../core/services/journal_import_cloud.dart';
import '../../../core/services/journal_import_cloud_http.dart';
import '../../../core/services/journal_import_cloud_platforms.dart';
import '../../../core/services/journal_import_models.dart';
import '../../../core/services/journal_import_service.dart';
import '../../../core/services/settings_service.dart';
import '../../../l10n/app_localizations.dart';
import '../../app_lock/controllers/identity_verifier.dart';
import '../../widgets/color_palette_families.dart';
import '../pages/cloud_notes_login_page.dart';
import '../providers/app_features_provider.dart';
import '../widgets/backup_import_folder_section.dart';
import '../widgets/backup_import_locked_section.dart';
import '../widgets/journal_import_source_labels.dart';
import '../widgets/journal_import_source_sheet.dart';
import 'backup_import_flow.dart';
import 'data_management_controller.dart';
import 'journal_import_cloud_failure.dart';

/// 导入其他日记应用的流程编排：
///
/// 选择来源应用 → 取得数据 → 预检（不写本机数据）→ 经
/// [chooseBackupImportMode] 选择合并或覆盖已导入过的日记（覆盖须经严重
/// 警告）→ 合并导入 → 提示新增/跳过/覆盖的篇数。取得数据有两种方式：
/// - 导出文件：选择文件，[JournalImportService.prepare] 解析；
/// - 手机厂商与 WPS 的云端笔记：打开 [CloudNotesLoginPage] 在官方网页中
///   登录，[JournalImportService.prepareCloud] 读取笔记与附件。
///
/// 每一步取消都不写入数据；不论成功、失败或取消，最后都删除导入暂存区、
/// 文件选择器留在缓存里的副本，以及云端登录状态（Cookie）。格式不符、
/// 没有日记、加密备份、登录失效等给出具体提示。
class JournalImportController {
  JournalImportController(this._host);

  final DataManagementHost _host;

  Future<void> importFromApp() async {
    if (_host.busy) return;
    final context = _host.context;
    final source = await showJournalImportSourceSheet(context);
    if (source == null || !context.mounted) return;
    final platform = cloudNotePlatforms[source];
    if (platform != null) {
      await _importFromCloud(context, source, platform);
    } else {
      await _importFromFile(context, source);
    }
  }

  void _reportProgress(
    BuildContext context,
    AppLocalizations l10n,
    BackupImportProgress progress,
  ) {
    if (!context.mounted) return;
    final view = describeBackupImportProgress(l10n, progress);
    _host.setBusy(
      true,
      text: view.label,
      progress: view.progress,
      detail: view.detail,
      progressKey: view.progressKey,
    );
  }

  Future<void> _importFromFile(
    BuildContext context,
    JournalImportSource source,
  ) async {
    final l10n = context.l10n;
    final name = journalImportSourceName(l10n, source);
    // .daylio/.diary 等扩展名在部分平台没有对应 MIME，按扩展名过滤会让
    // 文件无法选中；不限制类型，由解析器识别格式并给出提示。
    final path = await pickBackupImportFile(
      context: context,
      dialogTitle: l10n.journalImportPickDialogTitle(name),
      type: FileType.any,
      setBusy: (busy, {text = '', progressKey}) =>
          _host.setBusy(busy, text: text, progressKey: progressKey),
      showSnack: _host.showSnack,
    );
    if (path == null || !context.mounted) {
      return;
    }
    try {
      await _run(
        context,
        name,
        busyText: l10n.backupBusyInspect,
        prepare: (settings, onProgress) => JournalImportService.prepare(
          database: _host.ref.read(appDatabaseProvider),
          source: source,
          filePath: path,
          moodOptions: settings.moodOptions,
          tagColors: journalImportTagColors,
          folderMode: _folderModeForImport(),
          lockedMode: _lockedModeForImport(),
          lockedNotebookName: l10n.journalImportLockedNotebookName,
          onProgress: onProgress,
        ),
      );
    } finally {
      await DiaryMediaStorageService.discardPickerCopy(path);
    }
  }

  Future<void> _importFromCloud(
    BuildContext context,
    JournalImportSource source,
    CloudNotePlatform platform,
  ) async {
    final l10n = context.l10n;
    final name = journalImportSourceName(l10n, source);
    final login = await Navigator.of(context).push<CloudLoginResult>(
      MaterialPageRoute<CloudLoginResult>(
        builder: (BuildContext context) =>
            CloudNotesLoginPage(platform: platform, platformName: name),
      ),
    );
    if (!context.mounted) {
      await login?.close();
      return;
    }
    if (login == null) {
      _host.showSnack(l10n.dataMgmtImportCanceled);
      return;
    }
    try {
      await _run(
        context,
        name,
        busyText: l10n.cloudBusyReading(0),
        prepare: (settings, _) => JournalImportService.prepareCloud(
          database: _host.ref.read(appDatabaseProvider),
          source: source,
          provider: login.provider,
          onProgress: (done, total) {
            if (!context.mounted) return;
            final hasTotal = total != null && total > 0;
            _host.setBusy(
              true,
              text: hasTotal
                  ? l10n.cloudBusyProgress(done, total)
                  : l10n.cloudBusyReading(done),
              progress: hasTotal ? (done / total).clamp(0.0, 1.0) : null,
              detail: hasTotal ? l10n.backupProgressDiaries(done, total) : null,
              progressKey: BackupImportStage.parsing,
            );
          },
          moodOptions: settings.moodOptions,
          tagColors: journalImportTagColors,
          folderMode: _folderModeForImport(),
          lockedMode: _lockedModeForImport(),
          lockedNotebookName: l10n.journalImportLockedNotebookName,
        ),
      );
    } finally {
      await login.close();
    }
  }

  bool get _notebooksEnabled => _host.ref.read(appFeaturesProvider).notebooks;

  /// 是否允许创建与打开上锁日记本：须同时开启日记本功能，且本机支持身份验证
  /// （设了应用密码或平台具备系统验证，见 `docs/rules/app_lock.md`）。
  bool get _identityVerificationPossible =>
      _host.ref.read(identityVerificationPossibleProvider);

  bool get _canImportIntoLockedNotebook =>
      _notebooksEnabled && _identityVerificationPossible;

  BackupImportLockedUnavailableReason? get _lockedNotebookUnavailableReason {
    if (!_notebooksEnabled) {
      return BackupImportLockedUnavailableReason.notebooksDisabled;
    }
    if (!_identityVerificationPossible) {
      return BackupImportLockedUnavailableReason.authUnavailable;
    }
    return null;
  }

  /// 本次导入里来源日记本 / 文件夹的落地方式：平时为上次选的方式；日记本
  /// 功能关闭时隐藏入口，数据保留——来源文件夹名一律落成标签（不新建
  /// 日记本），也不改写记住的选择，重新开启后仍默认上次的方式。
  JournalImportFolderMode _folderModeForImport() => _notebooksEnabled
      ? _host.ref.read(journalImportFolderModeProvider)
      : JournalImportFolderMode.tags;

  /// 本次导入里上锁日记的默认处理方式：开启日记本功能且本机可验证身份时
  /// 默认放进受保护的上锁日记本；否则默认跳过，不静默暴露也不锁成打不开的本子。
  JournalImportLockedMode _lockedModeForImport() => _canImportIntoLockedNotebook
      ? JournalImportLockedMode.lockedNotebook
      : JournalImportLockedMode.skip;

  /// 预检 → 选择导入方式 → 合并导入；会话无论结果如何都会被释放。
  Future<void> _run(
    BuildContext context,
    String sourceName, {
    required String busyText,
    required Future<JournalImportSession> Function(
      SettingsService settings,
      BackupImportProgressCallback onProgress,
    )
    prepare,
  }) async {
    final l10n = context.l10n;
    final database = _host.ref.read(appDatabaseProvider);
    void onProgress(BackupImportProgress progress) =>
        _reportProgress(context, l10n, progress);
    JournalImportSession? session;
    try {
      _host.setBusy(
        true,
        text: busyText,
        progressKey: BackupImportStage.buildingPreview,
      );
      try {
        final settings = await _host.ref.read(settingsServiceProvider.future);
        session = await prepare(settings, onProgress);
      } catch (error) {
        if (context.mounted) {
          _host.showSnack(describeJournalImportError(l10n, sourceName, error));
        }
        return;
      } finally {
        _host.setBusy(false);
      }
      if (!context.mounted) return;

      // 只有解析出来源日记本 / 文件夹时才询问落地方式；切换方式只按已解析的
      // 条目重建载荷（会话里缓存），不重新解析。日记本功能关闭时不询问，
      // 会话已按标签准备（见 [_folderModeForImport]）。
      final currentSession = session;
      final folderChoice = currentSession.hasSourceFolders && _notebooksEnabled
          ? BackupImportFolderChoice(
              folderCount: currentSession.sourceFolderCount,
              previewFor: currentSession.previewFor,
              initial: currentSession.folderMode,
            )
          : null;
      final lockedChoice = currentSession.hasLockedDiaries
          ? BackupImportLockedChoice(
              lockedCount: currentSession.lockedDiaryCount,
              canUseLockedNotebook: _canImportIntoLockedNotebook,
              unavailableReason: _lockedNotebookUnavailableReason,
              lockedNotebookName:
                  currentSession.resolvedLockedNotebookName ??
                  l10n.journalImportLockedNotebookName,
              previewFor: (folderMode, lockedMode) => currentSession.previewFor(
                folderMode ?? currentSession.folderMode,
                lockedMode: lockedMode,
              ),
              initial: currentSession.lockedMode,
            )
          : null;
      final mode = await chooseBackupImportMode(
        context,
        currentSession.preview,
        folderChoice: folderChoice,
        lockedChoice: lockedChoice,
      );
      if (!context.mounted) return;
      if (mode == null) {
        _host.showSnack(l10n.dataMgmtImportCanceled);
        return;
      }
      if (folderChoice != null) {
        _host.ref
            .read(journalImportFolderModeProvider.notifier)
            .remember(folderChoice.selected);
      }

      _host.setBusy(
        true,
        text: l10n.dataMgmtBusyImport,
        progressKey: BackupImportStage.importing,
      );
      try {
        final result = await currentSession.apply(
          database: database,
          mode: mode,
          folderMode: folderChoice?.selected,
          lockedMode: lockedChoice?.selected,
          onProgress: onProgress,
        );
        if (context.mounted) {
          _host.showSnack(
            describeBackupImportResult(
              l10n,
              result,
              replaceAllMessage: l10n.dataMgmtImportSuccess,
            ),
          );
        }
      } catch (error) {
        if (context.mounted) {
          _host.showSnack(l10n.dataMgmtImportFailed('$error'));
        }
      } finally {
        _host.setBusy(false);
      }
    } finally {
      await session?.dispose();
    }
  }
}

/// 把导入预检与读取阶段的异常转换成用户可操作的提示文案。
///
/// 天悦日记的加密备份本身支持通过随包 `keystore` 解密，缺少或密钥不匹配时
/// 给出“补齐原始 `keystore` 的完整压缩包”提示，而不是引导去建未加密备份。
String describeJournalImportError(
  AppLocalizations l10n,
  String sourceName,
  Object error,
) {
  if (error is JournalImportFormatException) {
    if (error.encrypted) {
      if (error.source == JournalImportSource.tianyueDiary) {
        return l10n.journalImportTianyueKeyRequired;
      }
      return l10n.journalImportEncrypted(sourceName);
    }
    return error.noEntries
        ? [
            l10n.journalImportNoEntries,
            for (final reason in JournalSkipReason.values)
              if (error.skippedNotes[reason] case final count? when count > 0)
                journalSkipReasonText(l10n, reason, count),
          ].join('\n')
        : l10n.journalImportUnrecognized(sourceName);
  }
  if (error is CloudNoteException) {
    return describeCloudNoteFailure(l10n, error, sourceName);
  }
  return l10n.dataMgmtImportFailed('$error');
}

/// 本次运行里上一次选的来源日记本 / 文件夹落地方式，下次导入时默认选中它。
///
/// 这是每次导入的选择，不是设置：只记在内存里，重启回到默认的“日记本”，
/// 不另加设置键（AGENTS.md §6 禁止零散设置键）。
final journalImportFolderModeProvider =
    NotifierProvider<JournalImportFolderModeMemory, JournalImportFolderMode>(
      JournalImportFolderModeMemory.new,
    );

class JournalImportFolderModeMemory extends Notifier<JournalImportFolderMode> {
  @override
  JournalImportFolderMode build() => JournalImportFolderMode.notebooks;

  void remember(JournalImportFolderMode mode) => state = mode;
}

/// 导入新建标签的颜色：各色系的中间色依次轮换，与标签色板一致。
final List<int> journalImportTagColors = [
  for (final family in kColorPaletteFamilies)
    family.colors[family.colors.length ~/ 2].toARGB32(),
];
