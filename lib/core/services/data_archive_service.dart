import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' show countAll;
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../database/app_database.dart';
import 'app_diagnostics.dart';
import 'backup_archive_io.dart';
import 'backup_constants.dart';
import 'backup_import_models.dart';
import 'backup_media_paths.dart';
import 'backup_media_transaction.dart';
import 'backup_merge.dart';
import 'backup_payload.dart';
import 'backup_settings.dart';
import 'diary_media_references.dart';
import 'journal_import_models.dart';
import 'settings_service.dart';
import 'app_data_directory.dart';
import 'app_features_legacy.dart';

/// 数据归档编排：导出完整 ZIP 或单篇日记包；导入前只读预检，再按所选方式
/// 合并（[BackupMerge]）或先校验再覆盖恢复媒体、数据库与设置。
/// 本地与远程备份共用同一串行队列；IO、路径映射和载荷校验由独立服务负责。
class DataArchiveService {
  DataArchiveService._();

  static Future<void>? _pending;

  /// 覆盖恢复成功之后要通知的监听者：局域网同步据此删掉同步状态、把已配对
  /// 设备的下一次同步改为“以哪边为准”（docs/lan_sync.md §3）。由
  /// `LanSyncService.start` 登记、`dispose` 注销；不支持局域网同步的平台
  /// 从不登记，这里就是空的。监听者在恢复的串行队列里执行，不能再经
  /// [runSerialized] 排队（会互相等待）；抛错只记日志——恢复本身已经成功。
  static final Set<Future<void> Function()> replacedAllListeners =
      <Future<void> Function()>{};

  static Future<T> _run<T>(
    DiagnosticOperation operation,
    Future<T> Function() action, {
    BackupImportMode? mode,
  }) async {
    final prev = _pending;
    final gate = Completer<void>();
    _pending = gate.future;
    try {
      if (prev != null) {
        await prev.catchError((Object _, StackTrace _) {});
      }
      return await AppDiagnostics.run(operation, action, kind: mode);
    } finally {
      // 队列排空时重置为 null，避免跨 Zone（或测试 FakeAsync）持有已结束的旧 Future。
      if (identical(_pending, gate.future)) {
        _pending = null;
      }
      gate.complete();
    }
  }

  /// 其他导入来源（如其他日记应用的导出）写入本机数据时，与备份导入导出
  /// 共用同一串行队列，避免与恢复事务交错。
  static Future<T> runSerialized<T>(Future<T> Function() action) =>
      _run(DiagnosticOperation.importData, action);

  static Future<File> exportToZip({
    required AppDatabase database,
    required SettingsService settingsService,
    String? zipPassword,
  }) => _run(
    DiagnosticOperation.archiveExport,
    () => _export(database, settingsService, zipPassword),
  );

  /// 导出完整备份 ZIP，并在打包前的**同一份暂存快照**（同一事务载荷与已复制进
  /// 暂存目录的托管媒体）上执行 [inspectStaged]，避免调用方在导出外另起一次读取
  /// 导致快照与派生元信息（如数据指纹）之间出现竞态失配。
  static Future<({File zipFile, T inspected})> exportToZipWithSnapshot<T>({
    required AppDatabase database,
    required SettingsService settingsService,
    required Future<T> Function(
      Map<String, Object?> payload,
      Directory stagedDirectory,
    )
    inspectStaged,
    String? zipPassword,
  }) => _run(
    DiagnosticOperation.archiveExport,
    () => _exportWithSnapshot(
      database,
      settingsService,
      inspectStaged,
      zipPassword,
    ),
  );

  static Future<File> _export(
    AppDatabase database,
    SettingsService settingsService,
    String? password,
  ) async {
    final result = await _exportWithSnapshot<void>(
      database,
      settingsService,
      null,
      password,
    );
    return result.zipFile;
  }

  static Future<({File zipFile, T inspected})> _exportWithSnapshot<T>(
    AppDatabase database,
    SettingsService settingsService,
    Future<T> Function(Map<String, Object?> payload, Directory stagedDirectory)?
    inspectStaged,
    String? password,
  ) async {
    final temporary = await getTemporaryDirectory();
    final working = await temporary.createTemp('backup_export_');
    try {
      final payload = await _stageFullBackup(
        database: database,
        settingsService: settingsService,
        working: working,
      );
      final inspected = inspectStaged == null
          ? null as T
          : await inspectStaged(payload, working);
      final output = p.join(
        temporary.path,
        'node_note_backup_${DateTime.now().microsecondsSinceEpoch}.zip',
      );
      await BackupArchiveIO.encodeDirectory(
        working,
        outputZipPath: output,
        password: _password(password),
      );
      return (zipFile: File(output), inspected: inspected);
    } finally {
      await _cleanWorkingDirectory(working);
    }
  }

  static Future<Map<String, Object?>> _stageFullBackup({
    required AppDatabase database,
    required SettingsService settingsService,
    required Directory working,
  }) async {
    final payload = await BackupPayload.capture(
      database: database,
      settingsService: settingsService,
    );
    await BackupArchiveIO.writeJson(
      p.join(working.path, backupPayloadFileName),
      payload,
    );
    final documents = await appDataRootDirectory();
    // 完整备份带上全部托管目录：日记媒体与设置引用的背景图。
    for (final name in [
      ...backupMediaDirectories,
      ...backupSettingsMediaDirectories,
    ]) {
      final source = Directory(p.join(documents.path, name));
      if (await source.exists()) {
        await BackupArchiveIO.copyDirectory(
          source,
          Directory(p.join(working.path, name)),
        );
      }
    }
    return payload;
  }

  /// 导出日记包：指定日记、它们的标签与引用到的媒体，不含应用设置。
  ///
  /// 只能合并导入（见 [BackupArchiveKind.diaryPackage]），可在另一台设备或
  /// 本机重新导入。返回临时目录中的 ZIP，调用方负责保存后删除。
  static Future<File> exportDiariesToZip({
    required AppDatabase database,
    required Iterable<String> diaryIds,
    String? zipPassword,
  }) => _run(
    DiagnosticOperation.diaryExport,
    () => _exportDiaries(database, diaryIds, zipPassword),
  );

  static Future<File> _exportDiaries(
    AppDatabase database,
    Iterable<String> diaryIds,
    String? password,
  ) async {
    final temporary = await getTemporaryDirectory();
    final working = await temporary.createTemp('diary_export_');
    try {
      final captured = await BackupPayload.captureDiaries(
        database: database,
        diaryIds: diaryIds,
      );
      await BackupArchiveIO.writeJson(
        p.join(working.path, diaryPackagePayloadFileName),
        captured.json,
      );
      // 与媒体回收共用同一套引用识别：正文、封面与 metadata 里提到的托管文件
      // 都会带上，包里日记本的封面（在载荷 JSON 里）与留言图片同样带上，
      // 导入端再按与完整备份相同的规则重绑。
      final references = DiaryMediaReferences([
        for (final diary in captured.diaries) ...[
          diary.content,
          diary.cover,
          diary.metadata,
        ],
        for (final notebook in captured.notebooks) notebook.payload,
        for (final comment in captured.comments) comment.images,
      ]);
      await BackupArchiveIO.copyMediaFiles(
        await appDataRootDirectory(),
        working,
        references.keys,
      );
      final output = p.join(
        temporary.path,
        'jotsy_diary_${DateTime.now().microsecondsSinceEpoch}.zip',
      );
      await BackupArchiveIO.encodeDirectory(
        working,
        outputZipPath: output,
        password: _password(password),
      );
      return File(output);
    } finally {
      await _cleanWorkingDirectory(working);
    }
  }

  /// 导入前的只读预检：只解出载荷，识别文件类型并统计与本机重复的日记。
  ///
  /// 密码错误、文件损坏或不是备份时在这里就报错，用户不必先选导入方式。
  /// 不修改数据库、设置或媒体；正式导入时会重新校验并按当时的数据计算。
  static Future<BackupArchivePreview> inspectZip({
    required AppDatabase database,
    required String zipPath,
    String? zipPassword,
    BackupImportProgressCallback? onProgress,
  }) => _run(
    DiagnosticOperation.archiveInspect,
    () => _inspect(database, zipPath, zipPassword, onProgress),
  );

  static Future<BackupArchivePreview> _inspect(
    AppDatabase database,
    String zipPath,
    String? password,
    BackupImportProgressCallback? onProgress,
  ) async {
    if (!await File(zipPath).exists()) {
      throw const FileSystemException('备份文件不存在');
    }
    final working = await (await getTemporaryDirectory()).createTemp(
      'backup_inspect_',
    );
    try {
      onProgress?.call(
        const BackupImportProgress(stage: BackupImportStage.extracting),
      );
      await BackupArchiveIO.extract(
        zipPath,
        working,
        password: _password(password),
        only: const {backupPayloadFileName, diaryPackagePayloadFileName},
        onProgress: onProgress == null
            ? null
            : (doneBytes, totalBytes) => onProgress(
                BackupImportProgress(
                  stage: BackupImportStage.extracting,
                  done: doneBytes,
                  total: totalBytes,
                  isByteUnit: true,
                ),
              ),
      );
      onProgress?.call(
        const BackupImportProgress(stage: BackupImportStage.buildingPreview),
      );
      final (kind, payload) = await _readPayload(working);
      return await previewPayload(
        database: database,
        kind: kind,
        payload: payload,
      );
    } finally {
      await _cleanWorkingDirectory(working);
    }
  }

  /// 统计载荷与本机数据的关系（重复篇数、本机总数），生成导入预检结果。
  /// 只读查询，不修改本机数据。
  static Future<BackupArchivePreview> previewPayload({
    required AppDatabase database,
    required BackupArchiveKind kind,
    required BackupPayload payload,
    JournalImportSource? journalSource,
    int missingMediaCount = 0,
    Map<JournalSkipReason, int> skippedNotes = const {},
    int summaryOnlyCount = 0,
    int partialContentCount = 0,
  }) async {
    final diaries = database.diaries;
    final localIds = {
      for (final row in await (database.selectOnly(
        diaries,
      )..addColumns([diaries.diaryId])).get())
        row.read(diaries.diaryId)!,
    };
    final localTags = countAll();
    final anniversaries = database.anniversaries;
    final localAnniversaryIds = {
      for (final row in await (database.selectOnly(
        anniversaries,
      )..addColumns([anniversaries.anniversaryId])).get())
        row.read(anniversaries.anniversaryId)!,
    };
    final dayMoods = database.dayMoods;
    final localMoodDays = {
      for (final row in await (database.selectOnly(
        dayMoods,
      )..addColumns([dayMoods.day])).get())
        row.read(dayMoods.day)!,
    };
    final todos = database.todos;
    final localTodoIds = {
      for (final row in await (database.selectOnly(
        todos,
      )..addColumns([todos.todoId])).get())
        row.read(todos.todoId)!,
    };
    final notebooks = database.notebooks;
    final localNotebookIds = {
      for (final row in await (database.selectOnly(
        notebooks,
      )..addColumns([notebooks.notebookId])).get())
        row.read(notebooks.notebookId)!,
    };
    return BackupArchivePreview(
      kind: kind,
      diaryCount: payload.diaries.length,
      tagCount: payload.tags.length,
      existingDiaryCount: payload.diaries
          .where((diary) => localIds.contains(diary.diaryId))
          .length,
      localDiaryCount: localIds.length,
      localTagCount: (await (database.selectOnly(
        database.tags,
      )..addColumns([localTags])).getSingle()).read(localTags)!,
      soleDiaryTitle: payload.diaries.length == 1
          ? payload.diaries.single.title
          : null,
      journalSource: journalSource,
      missingMediaCount: missingMediaCount,
      skippedNotes: skippedNotes,
      summaryOnlyCount: summaryOnlyCount,
      partialContentCount: partialContentCount,
      anniversaryCount: payload.anniversaries.length,
      existingAnniversaryCount: payload.anniversaries
          .where((row) => localAnniversaryIds.contains(row.anniversaryId))
          .length,
      localAnniversaryCount: localAnniversaryIds.length,
      localTemplateCount: await database.countDiaryTemplates(),
      localNotebookCount: localNotebookIds.length,
      existingNotebookCount: payload.notebooks
          .where((row) => localNotebookIds.contains(row.notebookId))
          .length,
      existingDayMoodCount: payload.dayMoods
          .where((row) => localMoodDays.contains(row.day))
          .length,
      localDayMoodCount: localMoodDays.length,
      todoCount: payload.todos.length,
      existingTodoCount: payload.todos
          .where((row) => localTodoIds.contains(row.todoId))
          .length,
      localTodoCount: localTodoIds.length,
    );
  }

  /// 按 [mode] 导入完整备份或日记包。
  ///
  /// 所有数据先解压并校验到隔离目录：
  /// - [BackupImportMode.replaceAll]（默认，兼容原有恢复入口）：换入失败时
  ///   数据库事务、文件和设置一同回滚；日记包没有设置与完整数据，拒绝此方式；
  /// - 合并方式：见 [BackupMerge]，不删除本机任何数据。
  static Future<BackupImportResult> importFromZip({
    required AppDatabase database,
    required SettingsService settingsService,
    required String zipPath,
    String? zipPassword,
    BackupImportMode mode = BackupImportMode.replaceAll,
    BackupImportProgressCallback? onProgress,
  }) => _run(
    DiagnosticOperation.archiveRestore,
    () => _import(
      database,
      settingsService,
      zipPath,
      zipPassword,
      mode,
      onProgress,
    ),
    mode: mode,
  );

  static Future<BackupImportResult> _import(
    AppDatabase database,
    SettingsService settingsService,
    String zipPath,
    String? password,
    BackupImportMode mode,
    BackupImportProgressCallback? onProgress,
  ) async {
    if (!await File(zipPath).exists()) {
      throw const FileSystemException('备份文件不存在');
    }
    final (documents, working) = await _createStaging();
    try {
      onProgress?.call(
        const BackupImportProgress(stage: BackupImportStage.extracting),
      );
      await BackupArchiveIO.extract(
        zipPath,
        working,
        password: _password(password),
        onProgress: onProgress == null
            ? null
            : (doneBytes, totalBytes) => onProgress(
                BackupImportProgress(
                  stage: BackupImportStage.extracting,
                  done: doneBytes,
                  total: totalBytes,
                  isByteUnit: true,
                ),
              ),
      );
    } catch (_) {
      await _cleanWorkingDirectory(working);
      rethrow;
    }
    return _importStaging(
      database,
      settingsService,
      documents,
      working,
      mode,
      onProgress: onProgress,
    );
  }

  /// 从由 [fill] 备好的暂存目录导入（网盘增量备份的恢复）：[fill] 往空的
  /// 暂存目录里放 `backup_data.json` 与 `<托管目录>/<相对路径>` 的媒体，布局与
  /// 解开完整备份 ZIP 后完全一致，之后的合并 / 覆盖与 [importFromZip] 同一条
  /// 路径。整个过程（含 [fill]）在恢复的串行队列里执行，[fill] 读到的本机
  /// 媒体不会被同时进行的另一次恢复换走；暂存目录由这里创建与清理，[fill]
  /// 抛错时删除暂存并原样抛出，本机数据不受影响。
  static Future<BackupImportResult> importFromPreparedStaging({
    required AppDatabase database,
    required SettingsService settingsService,
    required BackupImportMode mode,
    required Future<void> Function(Directory staging) fill,
  }) => _run(DiagnosticOperation.archiveRestore, () async {
    final (documents, working) = await _createStaging();
    try {
      await fill(working);
    } catch (_) {
      await _cleanWorkingDirectory(working);
      rethrow;
    }
    return _importStaging(database, settingsService, documents, working, mode);
  }, mode: mode);

  static Future<(Directory, Directory)> _createStaging() async {
    final documents = await appDataRootDirectory();
    await documents.create(recursive: true);
    // 位于相同文件系统，换入/回滚大媒体仅需 rename，避免额外复制或空间不足。
    return (documents, await documents.createTemp('.backup_import_'));
  }

  /// 暂存目录已备好后的导入；暂存目录由这里接管，结束后删除（回滚失败时
  /// 保留，见下）。
  static Future<BackupImportResult> _importStaging(
    AppDatabase database,
    SettingsService settingsService,
    Directory documents,
    Directory working,
    BackupImportMode mode, {
    BackupImportProgressCallback? onProgress,
  }) async {
    var cleanup = true;
    try {
      onProgress?.call(
        const BackupImportProgress(stage: BackupImportStage.importing),
      );
      final (kind, payload) = await _readPayload(working);
      if (mode != BackupImportMode.replaceAll) {
        final merged = await BackupMerge(documents: documents, staging: working)
            .apply(
              database: database,
              payload: payload,
              mode: mode,
              onProgress: onProgress,
            );
        // 合并进来的纪念日与覆盖恢复同一口径：从没保存过功能开关时保持可见。
        await keepLegacyAnniversariesVisible(
          database: database,
          settings: settingsService,
        );
        return merged;
      }
      if (kind != BackupArchiveKind.fullBackup) {
        throw const FormatException('日记文件只能合并导入，不能覆盖全部数据');
      }
      final restored = await payload.rebindMedia(
        BackupMediaPaths(
          documentsDirectory: documents,
          stagingDirectory: working,
        ),
      );
      final media = BackupMediaTransaction(
        documents: documents,
        staging: working,
        directories: _replaceDirectories(restored.settings),
      );
      final settingsSnapshot = settingsService.captureBackupSnapshot();
      try {
        await database.transaction(() async {
          await media.install();
          await restored.writeDatabase(database);
          await BackupSettings.restore(settingsService, restored.settings);
          // 旧版备份恢复后没有功能开关时，有纪念日就保持纪念日开启；写在
          // 事务里，恢复失败时随设置快照一起回滚。
          await keepLegacyAnniversariesVisible(
            database: database,
            settings: settingsService,
          );
        });
      } catch (error, stack) {
        final rollbackErrors = <Object>[];
        try {
          await media.rollback();
        } catch (failure) {
          rollbackErrors.add(failure);
        }
        try {
          await settingsSnapshot.restore();
        } catch (failure) {
          rollbackErrors.add(failure);
        }
        if (rollbackErrors.isNotEmpty) {
          // 恢复原目录失败时必须保留暂存区的原文件，不能在 finally 中将其删除。
          cleanup = false;
          throw FileSystemException(
            '备份恢复失败，暂存数据已保留：$error；回滚失败：$rollbackErrors',
            working.path,
          );
        }
        Error.throwWithStackTrace(error, stack);
      }
      // 覆盖恢复成功后直接清理本机阅读滚动位置缓存：冷启动尚未打开任何日记时
      // diaryScrollMemoryProvider 还未创建，不能只依赖进程内监听器。
      await settingsService.setDiaryScrollPositionsRaw(null);
      for (final listener in List.of(replacedAllListeners)) {
        try {
          await listener();
        } catch (error, stack) {
          debugPrint('replaceAll listener failed: $error\n$stack');
        }
      }
      return BackupImportResult(
        mode: mode,
        addedDiaries: restored.diaries.length,
        replacedDiaries: 0,
        skippedDiaries: 0,
        addedAnniversaries: restored.anniversaries.length,
        addedTemplates: restored.diaryTemplates.length,
        addedNotebooks: restored.notebooks.length,
        addedDayMoods: restored.dayMoods.length,
        addedComments: restored.diaryComments.length,
        addedTodos: restored.todos.length,
      );
    } finally {
      if (cleanup) await _cleanWorkingDirectory(working);
    }
  }

  /// 覆盖恢复整目录换入的托管目录：日记媒体一律换入；设置引用的目录
  /// （背景图）只在备份设置里有对应键、即这项设置也会被恢复时才换入。
  /// 旧版备份没有该键时本机设置原样保留，本机的图片也必须原样保留，否则
  /// 设置会指向已被换走的文件。
  static List<String> _replaceDirectories(Map<String, dynamic>? settings) => [
    ...backupMediaDirectories,
    for (final name in backupSettingsMediaDirectories)
      if (settings != null && settings.containsKey(backupSettingsKeyOf(name)))
        name,
  ];

  /// 按载荷文件名区分完整备份与日记包；两者都有或都没有都不是有效文件。
  static Future<(BackupArchiveKind, BackupPayload)> _readPayload(
    Directory working,
  ) async {
    final full = File(p.join(working.path, backupPayloadFileName));
    final package = File(p.join(working.path, diaryPackagePayloadFileName));
    final isFull = await full.exists();
    final isPackage = await package.exists();
    if (isFull && isPackage) {
      throw const FormatException('备份文件同时包含完整备份与日记包载荷');
    }
    if (!isFull && !isPackage) {
      throw const FormatException('备份文件缺少 backup_data.json');
    }
    final kind = isFull
        ? BackupArchiveKind.fullBackup
        : BackupArchiveKind.diaryPackage;
    return (
      kind,
      BackupPayload.decode(await (isFull ? full : package).readAsString()),
    );
  }

  static Future<bool> isZipPasswordProtected({required String zipPath}) async {
    if (!await File(zipPath).exists()) {
      throw const FileSystemException('备份文件不存在');
    }
    return BackupArchiveIO.isPasswordProtected(zipPath);
  }

  static Future<void> _cleanWorkingDirectory(Directory directory) async {
    try {
      if (await directory.exists()) await directory.delete(recursive: true);
    } on FileSystemException {
      // 提交或回滚已经结束，临时目录清理失败不能改变其结果或掩盖原异常。
    }
  }

  static String? _password(String? raw) {
    final value = raw?.trim();
    return value == null || value.isEmpty ? null : value;
  }
}
