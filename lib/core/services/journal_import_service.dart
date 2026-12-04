import 'dart:io';

import 'package:path/path.dart' as p;

import '../database/app_database.dart';
import 'audio_duration_probe.dart';
import 'backup_archive_io.dart';
import 'backup_import_models.dart';
import 'backup_merge.dart';
import 'backup_payload.dart';
import 'data_archive_service.dart';
import 'isolate_progress_runner.dart';
import 'journal_import_apple_journal.dart';
import 'journal_import_audio_probe.dart';
import 'journal_import_cloud.dart';
import 'journal_import_day_one.dart';
import 'journal_import_daylio.dart';
import 'journal_import_diaro.dart';
import 'journal_import_diarium.dart';
import 'journal_import_durian.dart';
import 'journal_import_evernote.dart';
import 'journal_import_google_keep.dart';
import 'journal_import_joplin.dart';
import 'journal_import_journey.dart';
import 'journal_import_markdown_files.dart';
import 'journal_import_media.dart';
import 'journal_import_memos.dart';
import 'journal_import_models.dart';
import 'journal_import_notebooks.dart';
import 'journal_import_payload.dart';
import 'journal_import_support.dart';
import 'journal_import_tianyue.dart';
import 'settings_service.dart';
import 'app_data_directory.dart';
import 'app_memory_manager.dart';

/// 导入其他日记应用的导出或云端笔记：解析 → 预检 → 按所选方式合并。
///
/// 流程与备份导入一致，分两步，任何一步取消都不写入本机数据：
/// 1. [prepare]：在应用文档目录下建立隔离暂存区，解压所选文件（是 ZIP
///    时），在后台 isolate 中按来源解析，把媒体放进暂存区，生成与备份相同
///    的载荷，并只读统计与本机重复的篇数，得到 [JournalImportSession.preview]；
///    [prepareCloud] 改为从云端读取笔记、下载附件，其余相同；
/// 2. [JournalImportSession.apply]：在备份服务的串行队列中经 BackupMerge
///    合并导入（事务写表、媒体搬进新批次目录、失败整体回滚）。
///
/// 来源里的日记本 / 文件夹按 `folderMode` 落成日记本（默认）、标签或两者，
/// 见 [buildJournalImportPayload]。
///
/// 暂存区与文档目录同一文件系统，媒体搬运只需 rename。会话结束（导入完成
/// 或取消）必须调用 [JournalImportSession.dispose] 删除暂存区；进程意外退出
/// 留下的暂存区在下一次 [prepare] 时清理。
class JournalImportService {
  const JournalImportService._();

  static const String _stagingPrefix = '.journal_import_';

  /// 尚未结束的会话的暂存区，清理遗留目录时跳过。
  static final Set<String> _liveStaging = <String>{};

  static Future<JournalImportSession> prepare({
    required AppDatabase database,
    required JournalImportSource source,
    required String filePath,
    List<String> moodOptions = SettingsService.defaultMoodOptions,
    List<int> tagColors = const <int>[],
    JournalImportFolderMode folderMode = JournalImportFolderMode.notebooks,
    JournalImportLockedMode lockedMode = JournalImportLockedMode.lockedNotebook,
    String lockedNotebookName = defaultJournalImportLockedNotebookName,
    AudioDurationProbe audioDurationProbe = probeAudioDuration,
    BackupImportProgressCallback? onProgress,
  }) async {
    if (!await File(filePath).exists()) {
      throw FileSystemException('导入文件不存在', filePath);
    }
    return _prepare(
      database: database,
      source: source,
      moodOptions: moodOptions,
      tagColors: tagColors,
      folderMode: folderMode,
      lockedMode: lockedMode,
      lockedNotebookName: lockedNotebookName,
      audioDurationProbe: audioDurationProbe,
      onProgress: onProgress,
      parse: (staging) async {
        String? extracted;
        if (await _isZip(filePath)) {
          final directory = Directory(p.join(staging.path, 'source'));
          onProgress?.call(
            const BackupImportProgress(stage: BackupImportStage.extracting),
          );
          await BackupArchiveIO.extract(
            filePath,
            directory,
            keepModifiedTimes: true,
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
          extracted = directory.path;
        }
        onProgress?.call(
          const BackupImportProgress(stage: BackupImportStage.parsing),
        );
        return _parseInBackground(
          source,
          JournalImportInput(filePath: filePath, extractedPath: extracted),
          staging.path,
          onProgress: onProgress,
        );
      },
    );
  }

  /// 从手机厂商或 WPS 云端读取笔记（[provider] 已带登录状态并通过核验），
  /// 附件下载进暂存区，之后与文件导入相同：只读预检，经会话合并写入。
  static Future<JournalImportSession> prepareCloud({
    required AppDatabase database,
    required JournalImportSource source,
    required CloudNoteProvider provider,
    CloudProgress? onProgress,
    List<String> moodOptions = SettingsService.defaultMoodOptions,
    List<int> tagColors = const <int>[],
    JournalImportFolderMode folderMode = JournalImportFolderMode.notebooks,
    JournalImportLockedMode lockedMode = JournalImportLockedMode.lockedNotebook,
    String lockedNotebookName = defaultJournalImportLockedNotebookName,
    AudioDurationProbe audioDurationProbe = probeAudioDuration,
  }) {
    return _prepare(
      database: database,
      source: source,
      moodOptions: moodOptions,
      tagColors: tagColors,
      folderMode: folderMode,
      lockedMode: lockedMode,
      lockedNotebookName: lockedNotebookName,
      audioDurationProbe: audioDurationProbe,
      parse: (staging) => fetchCloudJournal(
        provider,
        JournalMediaStager(staging.path),
        onProgress: onProgress,
      ),
    );
  }

  /// 建立暂存区 → [parse] 得到条目与暂存媒体 → 必要时在主 isolate 补测未知
  /// 时长音频 → 生成载荷并只读预检。任何一步失败都删除暂存区并原样抛出。
  static Future<JournalImportSession> _prepare({
    required AppDatabase database,
    required JournalImportSource source,
    required List<String> moodOptions,
    required List<int> tagColors,
    required JournalImportFolderMode folderMode,
    required JournalImportLockedMode lockedMode,
    required String lockedNotebookName,
    required AudioDurationProbe audioDurationProbe,
    required Future<JournalImportParseResult> Function(Directory staging) parse,
    BackupImportProgressCallback? onProgress,
  }) async {
    // 创建目录和登记存活状态属于同一个临界区。并发准备时，不能让另一
    // 会话在 createTemp 完成、_liveStaging 登记前把新目录误当作遗留目录删掉。
    final (documents, staging) = await DataArchiveService.runSerialized(
      () async {
        final documents = await appDataRootDirectory();
        await documents.create(recursive: true);
        await _removeStaleStaging(documents);
        final staging = await documents.createTemp(_stagingPrefix);
        _liveStaging.add(staging.path);
        return (documents, staging);
      },
    );
    try {
      final parsed = await parse(staging);
      if (parsed.entries.isEmpty) {
        throw JournalImportFormatException(
          source,
          noEntries: true,
          skippedNotes: parsed.skippedNotes,
        );
      }
      final probedEntries = parsed.pendingAudioAttachmentPaths.isEmpty
          ? parsed.entries
          : await resolvePendingJournalAudioEmbeds(
              parsed.entries,
              pendingPaths: parsed.pendingAudioAttachmentPaths,
              stagingPath: staging.path,
              probe: audioDurationProbe,
              onProgress: onProgress == null
                  ? null
                  : (done, total) => onProgress(
                      BackupImportProgress(
                        stage: BackupImportStage.probingAudio,
                        done: done,
                        total: total,
                      ),
                    ),
            );
      final entries = await _resolveLegacySourceKeys(
        database,
        source,
        probedEntries,
      );
      // 本机日记本只在这里读一次：载荷生成保持纯函数，复用本机同名 / 上次
      // 导入建的日记本所需的信息由此传入。预检到确认之间用户若又改了日记本，
      // 合并按 notebookId 处理，最坏只是多建一本或沿用旧定义，不会写坏数据。
      final existingNotebooks = await database.getNotebooks();
      // 各落地方式共用同一个时间，切换方式后重建的载荷除差异部分外完全相同。
      final now = DateTime.now();
      final folderCount = journalImportFolderCount(entries);
      final lockedDiaryIds = _collectLockedDiaryIds(source, entries);
      final lockedDiaryCount = lockedDiaryIds.length;
      final session = JournalImportSession._(
        documents,
        staging,
        (mode, locked, notebooks) => buildJournalImportPayload(
          source,
          entries,
          moodOptions: moodOptions,
          tagColors: tagColors,
          folderMode: mode,
          lockedMode: locked,
          lockedNotebookName: lockedNotebookName,
          existingNotebooks: notebooks,
          now: now,
        ),
        lockedDiaryIds,
        source: source,
        existingNotebooks: existingNotebooks,
        folderMode: folderMode,
        lockedMode: lockedMode,
        sourceFolderCount: folderCount,
        lockedDiaryCount: lockedDiaryCount,
      );
      // 预检统计（日记数、标签数、已存在的日记本数、跳过数）随文件夹与上锁
      // 选项变化，且要读库，在这里一次算好：面板切换时同步取用，不再等待。
      final folderModes = folderCount > 0
          ? JournalImportFolderMode.values
          : <JournalImportFolderMode>[folderMode];
      final lockedModes = lockedDiaryCount > 0
          ? JournalImportLockedMode.values
          : <JournalImportLockedMode>[lockedMode];
      final totalPreviewSteps = folderModes.length * lockedModes.length;
      var completedPreviewSteps = 0;
      onProgress?.call(
        BackupImportProgress(
          stage: BackupImportStage.buildingPreview,
          done: 0,
          total: totalPreviewSteps,
        ),
      );
      for (final fMode in folderModes) {
        for (final lMode in lockedModes) {
          if (onProgress != null && completedPreviewSteps > 0) {
            // 多种组合都在主 isolate 构建载荷，组合间让出事件循环避免冻结加载动画。
            await Future<void>.delayed(Duration.zero);
          }
          final skipped = <JournalSkipReason, int>{...parsed.skippedNotes};
          if (lockedDiaryCount > 0 && lMode == JournalImportLockedMode.skip) {
            skipped.update(
              JournalSkipReason.encrypted,
              (count) => count + lockedDiaryCount,
              ifAbsent: () => lockedDiaryCount,
            );
          }
          // 逐组合现建现算预检统计，不再把至多 9 份完整 BackupPayload 全部缓存在
          // 会话内存里（大型导入时可省下数倍整库内存峰值）；仅缓存当前选中的那份。
          final built = session._buildPayload(fMode, lMode);
          if (lockedDiaryCount > 0 &&
              lMode == JournalImportLockedMode.lockedNotebook &&
              session._resolvedLockedNotebookName == null) {
            session._resolvedLockedNotebookName =
                JournalImportSession._findLockedNotebookName(source, built);
          }
          session._previews[(
            fMode,
            lMode,
          )] = await DataArchiveService.previewPayload(
            database: database,
            kind: BackupArchiveKind.journalExport,
            payload: built,
            journalSource: source,
            missingMediaCount: parsed.missingMediaCount,
            skippedNotes: skipped,
            summaryOnlyCount: parsed.summaryOnlyCount,
            partialContentCount: parsed.partialContentCount,
          );
          completedPreviewSteps++;
          onProgress?.call(
            BackupImportProgress(
              stage: BackupImportStage.buildingPreview,
              done: completedPreviewSteps,
              total: totalPreviewSteps,
            ),
          );
        }
      }
      return session;
    } catch (_) {
      await _discard(staging);
      rethrow;
    }
  }

  /// 为携带历史 `legacySourceKeys` 的条目匹配本机已按旧键导入的记录：
  ///
  /// 只有当新键尚未落库、旧键对应的 `diaryId` 在本机已存在、未被同批其他条目
  /// 占用且发表时间精确到秒一致时，才复用旧键以支持“跳过已存在 / 合并并覆盖”；
  /// 独立数据库同号但不同时间的日记仍使用新的作用域键，避免跨库误匹配或覆盖。
  static Future<List<JournalImportEntry>> _resolveLegacySourceKeys(
    AppDatabase database,
    JournalImportSource source,
    List<JournalImportEntry> entries,
  ) async {
    if (!entries.any((entry) => entry.legacySourceKeys.isNotEmpty)) {
      return entries;
    }
    final localCreatedAt = <String, DateTime>{
      for (final row
          in await (database.selectOnly(database.diaries)..addColumns([
                database.diaries.diaryId,
                database.diaries.createdAt,
              ]))
              .get())
        row.read(database.diaries.diaryId)!: row.read(
          database.diaries.createdAt,
        )!,
    };
    if (localCreatedAt.isEmpty) return entries;

    final keys = JournalKeyRegistry();
    final primaryKeys = <String>[
      for (final entry in entries) keys.unique(entry.sourceKey),
    ];
    final primaryIds = <String>[
      for (final key in primaryKeys) journalImportDiaryId(source, key),
    ];
    final claimedIds = <String>{...primaryIds};
    final resolved = <JournalImportEntry>[];
    for (var i = 0; i < entries.length; i++) {
      final entry = entries[i];
      final primaryKey = primaryKeys[i];
      final primaryId = primaryIds[i];
      if (entry.legacySourceKeys.isEmpty ||
          localCreatedAt.containsKey(primaryId)) {
        resolved.add(
          primaryKey == entry.sourceKey
              ? entry
              : entry.copyWithSourceKey(primaryKey),
        );
        continue;
      }
      String? matchedLegacyKey;
      for (final legacyKey in entry.legacySourceKeys) {
        final legacyId = journalImportDiaryId(source, legacyKey);
        final existingCreatedAt = localCreatedAt[legacyId];
        if (existingCreatedAt != null &&
            !claimedIds.contains(legacyId) &&
            _sameImportCreatedSecond(existingCreatedAt, entry.createdAt)) {
          matchedLegacyKey = legacyKey;
          claimedIds.add(legacyId);
          break;
        }
      }
      if (matchedLegacyKey != null) {
        resolved.add(entry.copyWithSourceKey(matchedLegacyKey));
      } else {
        resolved.add(
          primaryKey == entry.sourceKey
              ? entry
              : entry.copyWithSourceKey(primaryKey),
        );
      }
    }
    return resolved;
  }

  static bool _sameImportCreatedSecond(DateTime a, DateTime b) =>
      a.millisecondsSinceEpoch ~/ 1000 == b.millisecondsSinceEpoch ~/ 1000;

  /// 按与 [buildJournalImportPayload] 相同的键去重顺序计算所有上锁条目的业务
  /// `diaryId`，供合并事务清理可能绕过身份验证的非上锁本旧成员关系。
  static Set<String> _collectLockedDiaryIds(
    JournalImportSource source,
    List<JournalImportEntry> entries,
  ) {
    final ids = <String>{};
    final keys = JournalKeyRegistry();
    for (final entry in entries) {
      final sourceKey = keys.unique(entry.sourceKey);
      if (entry.locked) {
        ids.add(journalImportDiaryId(source, sourceKey));
      }
    }
    return Set<String>.unmodifiable(ids);
  }

  /// 单独的函数只捕获可发送的参数，避免闭包连带捕获数据库等对象。
  static Future<JournalImportParseResult> _parseInBackground(
    JournalImportSource source,
    JournalImportInput input,
    String stagingPath, {
    BackupImportProgressCallback? onProgress,
  }) =>
      runIsolateWithProgress<
        _ParseBackgroundArgs,
        BackupImportProgress,
        JournalImportParseResult
      >(
        args: (
          source: source,
          input: input,
          stagingPath: stagingPath,
          trackProgress: onProgress != null,
        ),
        compute: _parseInIsolate,
        onProgress: onProgress,
        debugName: 'journal.parse',
      );

  static JournalImportParseResult _parseInIsolate(
    _ParseBackgroundArgs args,
    void Function(BackupImportProgress progress) report,
  ) => parseJournalExport(
    args.source,
    args.input,
    args.stagingPath,
    onProgress: args.trackProgress ? report : null,
  );

  static Future<bool> _isZip(String path) async {
    final handle = await File(path).open();
    try {
      final head = await handle.read(4);
      return head.length == 4 &&
          head[0] == 0x50 &&
          head[1] == 0x4B &&
          ((head[2] == 0x03 && head[3] == 0x04) ||
              (head[2] == 0x05 && head[3] == 0x06));
    } finally {
      await handle.close();
    }
  }

  static Future<void> _removeStaleStaging(Directory documents) async {
    try {
      await for (final entity in documents.list(followLinks: false)) {
        if (entity is Directory &&
            p.basename(entity.path).startsWith(_stagingPrefix) &&
            !_liveStaging.contains(entity.path)) {
          await entity.delete(recursive: true);
        }
      }
    } on FileSystemException {
      // 遗留目录清理失败只多占空间，不能阻断本次导入。
    }
  }

  static Future<void> _discard(Directory staging) async {
    _liveStaging.remove(staging.path);
    try {
      if (await staging.exists()) await staging.delete(recursive: true);
    } on FileSystemException {
      // 见 _removeStaleStaging：下次导入前会再清理。
    }
  }
}

/// 一次已解析、待确认的导入。[apply] 至多调用一次；无论是否导入，结束时
/// 都要调用 [dispose]。
///
/// 会话保留解析出的条目：来源日记本 / 文件夹的落地方式
/// （[JournalImportFolderMode]）可以在确认前改选，[payloadFor] 由条目重建
/// 载荷（纯计算，按方式缓存），不重新解析文件或读取云端。
class JournalImportSession {
  JournalImportSession._(
    this._documents,
    this._staging,
    this._build,
    this._lockedDiaryIds, {
    required this.source,
    required List<NotebookRow> existingNotebooks,
    required this.folderMode,
    required this.lockedMode,
    required this.sourceFolderCount,
    required this.lockedDiaryCount,
  }) : _previewNotebooks = existingNotebooks;

  final Directory _documents;
  final Directory _staging;
  final JournalImportSource source;
  final BackupPayload Function(
    JournalImportFolderMode mode,
    JournalImportLockedMode lockedMode,
    List<NotebookRow> existingNotebooks,
  )
  _build;
  final List<NotebookRow> _previewNotebooks;
  final Set<String> _lockedDiaryIds;

  /// 只缓存最近一次请求的单个 (folderMode, lockedMode) 载荷，避免同时驻留多达
  /// 9 份完整备份载荷。
  (JournalImportFolderMode, JournalImportLockedMode)? _cachedPayloadKey;
  BackupPayload? _cachedPayload;
  String? _resolvedLockedNotebookName;
  final Map<
    (JournalImportFolderMode, JournalImportLockedMode),
    BackupArchivePreview
  >
  _previews = {};

  /// 准备时指定的文件夹落地方式，[preview] 与不传方式时的 [apply] 按它进行。
  final JournalImportFolderMode folderMode;

  /// 准备时指定的上锁日记处理方式。
  final JournalImportLockedMode lockedMode;

  /// 条目里出现的来源日记本 / 文件夹个数（按规整后的名称去重）。
  final int sourceFolderCount;

  /// 来源中处于上锁 / 私密状态的日记篇数。
  final int lockedDiaryCount;
  bool _applied = false;
  bool _disposed = false;
  Future<BackupImportResult>? _application;
  Future<void>? _disposal;

  /// 是否有来源日记本 / 文件夹，没有时三种落地方式没有区别，界面不必询问。
  bool get hasSourceFolders => sourceFolderCount > 0;

  /// 是否包含上锁日记；包含时界面必须明确告知并让用户选择处理方式。
  bool get hasLockedDiaries => lockedDiaryCount > 0;

  /// 上锁日记落入上锁本时实际使用的日记本名称：若复用本机已有的上锁本
  /// （即使用户改过名或切换了界面语言），返回其真实名称而非默认名称。
  String? get resolvedLockedNotebookName {
    if (!hasLockedDiaries) return null;
    return _resolvedLockedNotebookName ??= _findLockedNotebookName(
      source,
      _buildPayload(folderMode, JournalImportLockedMode.lockedNotebook),
    );
  }

  static String? _findLockedNotebookName(
    JournalImportSource source,
    BackupPayload lockedPayload,
  ) {
    final byId = <String, NotebookRow>{
      for (final notebook in lockedPayload.notebooks)
        notebook.notebookId: notebook,
    };
    var misses = 0;
    for (var variant = 1; misses < 8; variant++) {
      final candidate =
          byId[journalImportLockedNotebookId(source, variant: variant)];
      if (candidate != null &&
          candidate.notebookVisibility == NotebookVisibility.locked) {
        return candidate.name;
      }
      misses = candidate == null ? misses + 1 : 0;
    }
    for (final notebook in lockedPayload.notebooks) {
      if (notebook.notebookVisibility == NotebookVisibility.locked) {
        return notebook.name;
      }
    }
    return null;
  }

  BackupArchivePreview get preview =>
      previewFor(folderMode, lockedMode: lockedMode);

  /// [mode] 与 [lockedMode] 下的预检结果。
  BackupArchivePreview previewFor(
    JournalImportFolderMode mode, {
    JournalImportLockedMode? lockedMode,
  }) {
    final effectiveFolder = hasSourceFolders ? mode : folderMode;
    final effectiveLocked = hasLockedDiaries
        ? (lockedMode ?? this.lockedMode)
        : this.lockedMode;
    return _previews[(effectiveFolder, effectiveLocked)] ??
        _previews[(folderMode, this.lockedMode)]!;
  }

  BackupPayload _buildPayload(
    JournalImportFolderMode mode,
    JournalImportLockedMode effectiveLocked,
  ) => _build(mode, effectiveLocked, _previewNotebooks);

  /// [mode] 与 [lockedMode] 下要写入的载荷（基于预检时的本机日记本快照）。
  BackupPayload payloadFor(
    JournalImportFolderMode mode, {
    JournalImportLockedMode? lockedMode,
  }) {
    final effectiveLocked = lockedMode ?? this.lockedMode;
    final key = (mode, effectiveLocked);
    if (_cachedPayloadKey == key && _cachedPayload != null) {
      return _cachedPayload!;
    }
    final built = _buildPayload(mode, effectiveLocked);
    _cachedPayloadKey = key;
    _cachedPayload = built;
    return built;
  }

  /// 按 [mode] 合并导入，来源文件夹按 [folderMode]、上锁日记按 [lockedMode]
  /// （缺省为准备时指定的方式）落地；其他应用的导出不支持覆盖全部数据。
  ///
  /// 选择把上锁日记放入上锁日记本时，在数据库事务内部重查本机最新日记本
  /// 列表并重建载荷：若预检后、确认前（例如局域网同步）把原目标上锁本改成了
  /// 普通或隐藏本，会自动改用新的上锁本，绝不把上锁日记落进非上锁本。
  Future<BackupImportResult> apply({
    required AppDatabase database,
    required BackupImportMode mode,
    JournalImportFolderMode? folderMode,
    JournalImportLockedMode? lockedMode,
    BackupImportProgressCallback? onProgress,
  }) {
    if (mode == BackupImportMode.replaceAll) {
      throw ArgumentError.value(mode, 'mode', '其他应用的导出只能合并导入');
    }
    if (_applied) throw StateError('导入会话已执行过');
    if (_disposed) throw StateError('导入会话已释放');
    _applied = true;
    final effectiveFolder = folderMode ?? this.folderMode;
    final effectiveLocked = lockedMode ?? this.lockedMode;
    final payload = payloadFor(effectiveFolder, lockedMode: effectiveLocked);
    final recheckLocked =
        hasLockedDiaries &&
        effectiveLocked == JournalImportLockedMode.lockedNotebook;
    return _application = DataArchiveService.runSerialized(
      () => BackupMerge(documents: _documents, staging: _staging).apply(
        database: database,
        payload: payload,
        mode: mode,
        onProgress: onProgress,
        resolvePayloadInTransaction: recheckLocked
            ? (db) async {
                final freshNotebooks = await db.getNotebooks();
                return _build(effectiveFolder, effectiveLocked, freshNotebooks);
              }
            : null,
        stripNonLockedMembershipsForDiaryIds: recheckLocked
            ? _lockedDiaryIds
            : const <String>{},
      ),
    );
  }

  Future<void> dispose() {
    _disposed = true;
    _cachedPayloadKey = null;
    _cachedPayload = null;
    return _disposal ??= _dispose();
  }

  Future<void> _dispose() async {
    // 合并可能尚在备份队列中等待，媒体必须留到事务提交或回滚之后。
    // apply 的异常仍交给原调用方，释放只保证暂存区最终被清理。
    try {
      await _application;
    } catch (_) {
      // 原调用方持有同一个 Future，不在资源释放时重复抛出。
    } finally {
      await JournalImportService._discard(_staging);
      AppMemoryManager.instance.requestNativeTrimAfterHeavyWork();
    }
  }
}

/// 按来源解析导出（在后台 isolate 中执行，使用同步 IO）。
JournalImportParseResult parseJournalExport(
  JournalImportSource source,
  JournalImportInput input,
  String stagingPath, {
  BackupImportProgressCallback? onProgress,
}) {
  final media = JournalMediaStager(stagingPath);
  return switch (source) {
    JournalImportSource.dayOne => parseDayOneExport(
      input,
      media,
      onProgress: onProgress,
    ),
    JournalImportSource.journey => parseJourneyExport(input, media),
    JournalImportSource.diarium => parseDiariumExport(input, media),
    JournalImportSource.daylio => parseDaylioExport(input, media),
    JournalImportSource.appleJournal => parseAppleJournalExport(input, media),
    JournalImportSource.diaro => parseDiaroExport(input, media),
    JournalImportSource.durianDiary => parseDurianDiaryExport(
      input,
      media,
      onProgress: onProgress,
    ),
    JournalImportSource.tianyueDiary => parseTianyueDiaryExport(
      input,
      media,
      onProgress: onProgress,
    ),
    JournalImportSource.evernote => parseEvernoteExport(input, media),
    JournalImportSource.googleKeep => parseGoogleKeepExport(input, media),
    JournalImportSource.joplin => parseJoplinExport(input, media),
    JournalImportSource.memos => parseMemosExport(input, media),
    JournalImportSource.markdown => parseMarkdownFilesExport(input, media),
    JournalImportSource.xiaomiNotes ||
    JournalImportSource.huaweiNotepad ||
    JournalImportSource.oppoNotes ||
    JournalImportSource.vivoNotes ||
    JournalImportSource.honorNotes ||
    JournalImportSource.meizuNotes ||
    JournalImportSource.wpsNotes ||
    JournalImportSource.smartisanNotes => throw ArgumentError.value(
      source,
      'source',
      '云端来源经 prepareCloud 读取，没有导出文件',
    ),
  };
}

typedef _ParseBackgroundArgs = ({
  JournalImportSource source,
  JournalImportInput input,
  String stagingPath,
  bool trackProgress,
});
