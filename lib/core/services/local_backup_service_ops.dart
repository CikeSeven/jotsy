part of 'local_backup_service.dart';

/// [LocalBackupService] 的备份、恢复、自动调度、完整性校验、快照导出与清理
/// 操作（拆出主文件保持单文件职责清晰）。
extension LocalBackupServiceOps on LocalBackupService {
  /// 手动执行增量备份（与网盘增量格式 100% 互通，无 50 MiB 流量上限，改由
  /// 磁盘剩余空间阈值兜底）。
  Future<CloudIncrementalBackupResult> backupIncremental(
    LocalBackupTarget target, {
    CloudIncrementalChainResolver? resolveChain,
    CloudIncrementalPhaseCallback? onPhase,
    CloudBackupProgress? onProgress,
  }) => _locked(target.id, () async {
    final current = _targets.targetById(target.id) ?? target;
    await _requireHealthyFolder(current);
    final backup = await _incrementalBackup();
    try {
      return await _withRemote(
        current,
        (remote) => backup.backup(
          target: current.asIncrementalTarget(),
          remote: remote,
          resolveChain: resolveChain,
          onPhase: onPhase,
          onProgress: onProgress,
        ),
      );
    } on CloudBackupException catch (error) {
      throw LocalBackupException.fromCloud(error);
    }
  }, operation: DiagnosticOperation.localIncrementalBackup);

  /// 手动生成完整 ZIP 备份并原子写入目标文件夹；按选项自动清理超出保留份数的
  /// 旧 Jotsy 备份 ZIP（绝不触碰用户放进目录的其他文件）。
  Future<LocalFullZipBackupResult> backupFullZip(
    LocalBackupTarget target, {
    String? zipPassword,
    DateTime? now,
    void Function(LocalBackupPhase phase)? onPhase,
    CloudBackupProgress? onProgress,
    bool prune = true,
  }) => _locked(target.id, () async {
    final current = _targets.targetById(target.id) ?? target;
    onPhase?.call(LocalBackupPhase.checkingFolder);
    final health = await _requireHealthyFolder(current);
    await _requireSpaceForFullZipStaging(current, health);
    onPhase?.call(LocalBackupPhase.packing);
    final exported = await exportLocalFullZipWithFingerprint(
      database: _database,
      settingsService: _settingsService,
      zipPassword: zipPassword,
    );
    final zipFile = exported.zipFile;
    try {
      final bytes = await zipFile.length();
      final fileName = buildCloudBackupFileName(now ?? _clock());
      onPhase?.call(LocalBackupPhase.writing);
      final (entry, prunedCount) = await _withRemote(current, (remote) async {
        final uploaded = await remote.upload(
          file: zipFile,
          fileName: fileName,
          onProgress: onProgress,
        );
        var pruned = 0;
        if (prune &&
            current.options.pruneFullZips &&
            current.options.keepCount > 0) {
          onPhase?.call(LocalBackupPhase.pruning);
          pruned = await _pruneFullZipsQuietly(
            remote,
            keep: current.options.keepCount,
            protectFileName: uploaded.fileName,
          );
        }
        return (uploaded, pruned);
      });
      final prevFull = await _readFullZipState(current.id);
      await _writeFullZipState(
        current.id,
        prevFull.succeeded(
          zipName: entry.fileName,
          fingerprint: exported.fingerprint,
          passwordDigest: localFullZipPasswordDigest(zipPassword),
          at: _clock(),
        ),
      );
      return LocalFullZipBackupResult(
        entry: entry,
        bytes: bytes,
        prunedCount: prunedCount,
      );
    } on CloudBackupException catch (error) {
      throw LocalBackupException.fromCloud(error);
    } finally {
      if (await zipFile.exists()) await zipFile.delete();
    }
  }, operation: DiagnosticOperation.localFullBackup);

  /// 定时自动备份单个位置（按位置策略运行增量备份或完整 ZIP 备份）：
  /// - 未到间隔或未开启自动备份时返回 null；
  /// - 数据指纹未变化且最新备份仍在目录中时标记“无变化”并跳过写盘；
  /// - 全程静默、从不抛出，结果记入本机状态供界面展示。
  Future<CloudAutoBackupStatus?> runAutoBackup(String targetId) =>
      _locked(targetId, () async {
        final target = _targets.targetById(targetId);
        if (target == null || !target.options.autoBackup) return null;
        return switch (target.options.mode) {
          LocalBackupMode.incremental => _runAutoIncremental(target),
          LocalBackupMode.fullZip => _runAutoFullZip(target),
        };
      }, operation: DiagnosticOperation.localAutoBackup);

  Future<CloudAutoBackupStatus?> _runAutoIncremental(
    LocalBackupTarget target,
  ) async {
    final state = await localState();
    final currentState = await state.read(target.id);
    if (!isLocalAutoBackupDue(
      options: target.options,
      state: currentState,
      now: _clock(),
    )) {
      return null;
    }
    CloudAutoBackupStatus status;
    var failed = false;
    try {
      await _requireHealthyFolder(target);
      final backup = await _incrementalBackup();
      final result = await _withRemote(
        target,
        (remote) => backup.backup(
          target: target.asIncrementalTarget(),
          remote: remote,
          auto: true,
        ),
      );
      status = CloudAutoBackupStatus(
        at: _clock(),
        outcome: switch (result.outcome) {
          CloudIncrementalBackupOutcome.uploaded =>
            CloudAutoBackupOutcome.uploaded,
          CloudIncrementalBackupOutcome.needsManual =>
            CloudAutoBackupOutcome.needsManual,
          _ => CloudAutoBackupOutcome.unchanged,
        },
        bytes: result.bytes == 0 ? null : result.bytes,
      );
    } on LocalBackupException catch (error) {
      failed = true;
      status = CloudAutoBackupStatus(
        at: _clock(),
        outcome: CloudAutoBackupOutcome.failed,
        failure: _toCloudFailure(error.failure),
      );
    } on CloudBackupException catch (error) {
      failed = true;
      status = CloudAutoBackupStatus(
        at: _clock(),
        outcome: CloudAutoBackupOutcome.failed,
        failure: error.failure,
      );
    } on Object {
      failed = true;
      status = CloudAutoBackupStatus(
        at: _clock(),
        outcome: CloudAutoBackupOutcome.failed,
      );
    }
    await state.update(
      target.id,
      (current) => current.withAuto(status, failed: failed),
    );
    return status;
  }

  Future<CloudAutoBackupStatus?> _runAutoFullZip(
    LocalBackupTarget target,
  ) async {
    final currentFull = await _readFullZipState(target.id);
    if (!isLocalAutoBackupDue(
      options: target.options,
      state: currentFull.toSchedulingState(),
      now: _clock(),
    )) {
      return null;
    }
    CloudAutoBackupStatus status;
    var nextState = currentFull;
    try {
      final health = await _requireHealthyFolder(target);
      final password = target.options.effectiveFullZipPassword;
      final expectedPasswordDigest = localFullZipPasswordDigest(password);
      final passwordMatches =
          currentFull.lastPasswordDigest == expectedPasswordDigest;

      // 仅在密码策略未变更且上次已记录有效指纹与文件名时做轻量跳过检查；
      // 密码开启/变更/清除后直接失效跳过条件，确保新加密策略立即生成新恢复点。
      var unchanged = false;
      String? checkedFingerprint;
      if (passwordMatches &&
          currentFull.lastFingerprint != null &&
          currentFull.lastZipName != null) {
        final state = await localState();
        final scan = await IncrementalLocalScan.capture(
          database: _database,
          settingsService: _settingsService,
          mediaIndex: state.mediaIndex,
          dataRoot: await _dataRoot(),
          temporary: await _temporaryDirectory(),
        );
        checkedFingerprint = scan.fingerprint;
        await scan.dispose();

        if (currentFull.lastFingerprint == checkedFingerprint) {
          unchanged = await _withRemote(target, (remote) async {
            final existing = await remote.list();
            return existing.any((e) => e.fileName == currentFull.lastZipName);
          });
        }
      }

      if (unchanged) {
        final now = _clock();
        status = CloudAutoBackupStatus(
          at: now,
          outcome: CloudAutoBackupOutcome.unchanged,
        );
        nextState = currentFull.succeeded(
          zipName: currentFull.lastZipName,
          fingerprint: checkedFingerprint,
          passwordDigest: expectedPasswordDigest,
          at: now,
          auto: status,
        );
      } else {
        // 开始暂存媒体副本与临时 ZIP 前先预检该卷的峰值空间，避免同卷数据库写入受阻。
        await _requireSpaceForFullZipStaging(target, health);
        // 由实际写入 ZIP 的同一次快照同时产出数据指纹，杜绝扫描与打包间的竞态失配。
        final exported = await exportLocalFullZipWithFingerprint(
          database: _database,
          settingsService: _settingsService,
          zipPassword: password,
        );
        final zipFile = exported.zipFile;
        try {
          final bytes = await zipFile.length();
          final now = _clock();
          final fileName = buildCloudBackupFileName(now);
          final entry = await _withRemote(target, (remote) async {
            final uploaded = await remote.upload(
              file: zipFile,
              fileName: fileName,
            );
            if (target.options.pruneFullZips && target.options.keepCount > 0) {
              await _pruneFullZipsQuietly(
                remote,
                keep: target.options.keepCount,
                protectFileName: uploaded.fileName,
              );
            }
            return uploaded;
          });
          status = CloudAutoBackupStatus(
            at: now,
            outcome: CloudAutoBackupOutcome.uploaded,
            bytes: bytes,
          );
          nextState = currentFull.succeeded(
            zipName: entry.fileName,
            fingerprint: exported.fingerprint,
            passwordDigest: expectedPasswordDigest,
            at: now,
            auto: status,
          );
        } finally {
          if (await zipFile.exists()) await zipFile.delete();
        }
      }
    } on LocalBackupException catch (error) {
      status = CloudAutoBackupStatus(
        at: _clock(),
        outcome: CloudAutoBackupOutcome.failed,
        failure: _toCloudFailure(error.failure),
      );
      nextState = currentFull.withAuto(status, failed: true);
    } on CloudBackupException catch (error) {
      status = CloudAutoBackupStatus(
        at: _clock(),
        outcome: CloudAutoBackupOutcome.failed,
        failure: error.failure,
      );
      nextState = currentFull.withAuto(status, failed: true);
    } on Object {
      status = CloudAutoBackupStatus(
        at: _clock(),
        outcome: CloudAutoBackupOutcome.failed,
      );
      nextState = currentFull.withAuto(status, failed: true);
    }
    await _writeFullZipState(target.id, nextState);
    return status;
  }

  /// 将目录内的完整 ZIP 流式复制到临时文件供预检与恢复；调用方负责删除。
  Future<File> readZipToTemp(
    LocalBackupTarget target,
    CloudBackupEntry entry, {
    CloudBackupProgress? onProgress,
  }) async {
    final current = _targets.targetById(target.id) ?? target;
    final temp = await _temporaryDirectory();
    final file = File(
      p.join(
        temp.path,
        'jotsy_local_${DateTime.now().microsecondsSinceEpoch}_'
        '${p.basename(entry.fileName)}',
      ),
    );
    try {
      await _withRemote(
        current,
        (remote) =>
            remote.download(entry: entry, target: file, onProgress: onProgress),
      );
      return file;
    } on CloudBackupException catch (error) {
      throw LocalBackupException.fromCloud(error);
    }
  }

  Future<bool> isLocalBackupPasswordProtected(File zipFile) =>
      DataArchiveService.isZipPasswordProtected(zipPath: zipFile.path);

  Future<BackupArchivePreview> inspectLocalBackup({
    required File zipFile,
    String? zipPassword,
  }) => DataArchiveService.inspectZip(
    database: _database,
    zipPath: zipFile.path,
    zipPassword: zipPassword,
  );

  /// 经由 `chooseBackupImportMode` 选定模式后恢复完整 ZIP。
  Future<BackupImportResult> restoreFromLocalZip({
    required File zipFile,
    String? zipPassword,
    required BackupImportMode mode,
  }) => DataArchiveService.importFromZip(
    database: _database,
    settingsService: _settingsService,
    zipPath: zipFile.path,
    zipPassword: zipPassword,
    mode: mode,
  );

  Future<void> deleteZipBackup(
    LocalBackupTarget target,
    CloudBackupEntry entry,
  ) => _locked(target.id, () async {
    final current = _targets.targetById(target.id) ?? target;
    try {
      await _withRemote(current, (remote) => remote.delete(entry));
    } on CloudBackupException catch (error) {
      throw LocalBackupException.fromCloud(error);
    }
  });

  /// 打开一份增量快照供预检；调用方用完须 [IncrementalSnapshotOpened.dispose]。
  Future<IncrementalSnapshotOpened> openIncrementalSnapshot(
    LocalBackupTarget target,
    IncrementalSnapshotRef snapshot, {
    required String? password,
    CloudBackupProgress? onProgress,
  }) => _locked(target.id, () async {
    final current = _currentRestoreTarget(target);
    final version = _targets.destinationVersionOf(target.id);
    final restore = await _incrementalRestore();
    try {
      return await _withRemote(
        current,
        (remote) => restore.open(
          target: current.asIncrementalTarget(),
          remote: remote,
          snapshot: snapshot,
          password: password,
          onProgress: onProgress,
          destinationVersion: version,
        ),
      );
    } on CloudBackupException catch (error) {
      throw LocalBackupException.fromCloud(error);
    }
  });

  Future<BackupArchivePreview> previewIncrementalSnapshot(
    IncrementalSnapshotOpened opened,
  ) => DataArchiveService.previewPayload(
    database: _database,
    kind: BackupArchiveKind.fullBackup,
    payload: opened.payload,
  );

  /// 按选定模式恢复增量快照；若本机尚未记录增量链则自动记住，后续备份直接去重。
  Future<BackupImportResult> restoreIncremental(
    LocalBackupTarget target,
    IncrementalSnapshotOpened opened, {
    required BackupImportMode mode,
    CloudBackupProgress? onProgress,
  }) => _locked(target.id, () async {
    final current = _currentRestoreTarget(
      target,
      openedDestinationVersion: opened.destinationVersion,
    );
    final restore = await _incrementalRestore();
    try {
      final result = await _withRemote(
        current,
        (remote) => restore.restore(
          target: current.asIncrementalTarget(),
          remote: remote,
          opened: opened,
          mode: mode,
          onDownloadProgress: onProgress,
        ),
      );
      if (!current.options.hasChain) {
        await _targets.updateOptions(
          target.id,
          (options) =>
              options.withChain(opened.index.chain, opened.password ?? ''),
        );
      }
      return result;
    } on CloudBackupException catch (error) {
      throw LocalBackupException.fromCloud(error);
    }
  }, operation: DiagnosticOperation.localRestore);

  Future<void> deleteIncrementalSnapshot(
    LocalBackupTarget target,
    IncrementalSnapshotRef snapshot,
  ) => _locked(target.id, () async {
    final current = _targets.targetById(target.id) ?? target;
    final backup = await _incrementalBackup();
    try {
      await _withRemote(
        current,
        (remote) => backup.deleteSnapshot(
          target: current.asIncrementalTarget(),
          remote: remote,
          snapshot: snapshot,
        ),
      );
    } on CloudBackupException catch (error) {
      throw LocalBackupException.fromCloud(error);
    }
  });

  /// 忘记记住的增量链与密码（下次增量备份时重新选择接链或新建链）。
  Future<void> forgetIncrementalChain(
    String targetId,
  ) => _locked(targetId, () async {
    await _targets.updateOptions(targetId, (options) => options.withoutChain());
    await (await localState()).update(targetId, (state) => state.forgetChain());
  });

  /// 校验完整 ZIP 备份完整性（流式核对全部条目 HMAC/CRC + 载荷与媒体引用）。
  Future<LocalBackupVerificationResult> verifyZipBackup(
    LocalBackupTarget target,
    CloudBackupEntry entry, {
    String? password,
    void Function(LocalBackupPhase phase)? onPhase,
    CloudBackupProgress? onProgress,
  }) => _locked(target.id, () async {
    final current = _targets.targetById(target.id) ?? target;
    final scratch = await (await _temporaryDirectory()).createTemp(
      'local_verify_zip_',
    );
    try {
      return await _withRemote(
        current,
        (remote) => LocalBackupVerifier.verifyZip(
          remote: remote,
          entry: entry,
          scratch: scratch,
          password: password,
          onPhase: onPhase,
          onProgress: onProgress,
        ),
      );
    } on CloudBackupException catch (error) {
      throw LocalBackupException.fromCloud(error);
    } finally {
      if (await scratch.exists()) await scratch.delete(recursive: true);
    }
  }, operation: DiagnosticOperation.localVerify);

  /// 校验增量快照完整性（索引、载荷 SHA-256、所有引用媒体包及内部每份媒体 SHA-256）。
  Future<LocalBackupVerificationResult> verifyIncrementalSnapshot(
    LocalBackupTarget target,
    IncrementalSnapshotRef snapshot, {
    String? password,
    bool deep = true,
    void Function(LocalBackupPhase phase)? onPhase,
    CloudBackupProgress? onProgress,
  }) => _locked(target.id, () async {
    final current = _targets.targetById(target.id) ?? target;
    final state = await localState();
    final scratch = await (await _temporaryDirectory()).createTemp(
      'local_verify_inc_',
    );
    try {
      return await _withRemote(
        current,
        (remote) => LocalBackupVerifier.verifyIncremental(
          remote: remote,
          state: state,
          targetId: current.id,
          snapshot: snapshot,
          scratch: scratch,
          sleep: _sleep,
          password: password,
          deep: deep,
          onPhase: onPhase,
          onProgress: onProgress,
        ),
      );
    } on CloudBackupException catch (error) {
      throw LocalBackupException.fromCloud(error);
    } finally {
      if (await scratch.exists()) await scratch.delete(recursive: true);
    }
  }, operation: DiagnosticOperation.localVerify);

  /// 将任意历史增量快照重建为标准独立 ZIP 文件（返回临时 ZIP，调用方负责保存后删除）。
  Future<File> exportIncrementalSnapshotAsZip(
    LocalBackupTarget target,
    IncrementalSnapshotRef snapshot, {
    String? snapshotPassword,
    String? outputZipPassword,
    void Function(LocalBackupPhase phase)? onPhase,
    CloudBackupProgress? onProgress,
  }) => _locked(target.id, () async {
    final current = _targets.targetById(target.id) ?? target;
    final state = await localState();
    final root = await _dataRoot();
    final temp = await _temporaryDirectory();
    try {
      return await _withRemote(
        current,
        (remote) => LocalBackupVerifier.exportIncrementalSnapshotToZip(
          remote: remote,
          state: state,
          dataRoot: root,
          targetId: current.id,
          snapshot: snapshot,
          temporary: temp,
          sleep: _sleep,
          snapshotPassword: snapshotPassword,
          outputZipPassword: outputZipPassword,
          onPhase: onPhase,
          onProgress: onProgress,
        ),
      );
    } on CloudBackupException catch (error) {
      throw LocalBackupException.fromCloud(error);
    }
  }, operation: DiagnosticOperation.localExport);

  /// 手动清理冗余文件：过期临时 `.part`、孤儿增量快照、按保留份数剪枝旧增量包与旧 ZIP。
  Future<LocalBackupCleanResult> cleanStaleFiles(LocalBackupTarget target) =>
      _locked(target.id, () async {
        final current = _targets.targetById(target.id) ?? target;
        await _requireHealthyFolder(current);
        final (tempDeleted, tempFreed) = await _gateway.cleanStaleTempFiles(
          current,
          now: _clock(),
        );
        var deleted = tempDeleted;
        var freed = tempFreed;

        final state = await localState();
        final scratch = await (await _temporaryDirectory()).createTemp(
          'local_clean_',
        );
        try {
          await _withRemote(current, (remote) async {
            final beforeFiles = await remote.listFiles();
            final sizeByName = <String, int>{
              for (final file in beforeFiles)
                if (file.size != null) file.fileName: file.size!,
            };
            final beforeCount = beforeFiles.length;

            if (current.options.pruneFullZips &&
                current.options.keepCount > 0) {
              final zipDeletions = planLocalFullZipPrune(
                zips: cloudZipBackupsOf(beforeFiles),
                keep: current.options.keepCount,
              );
              for (final entry in zipDeletions) {
                await remote.delete(entry);
                deleted++;
                freed += sizeByName[entry.fileName] ?? 0;
              }
            }

            final io = IncrementalRemoteIO(
              remote: remote,
              state: state,
              targetId: current.id,
              scratch: scratch,
              sleep: _sleep,
            );
            await pruneIncrementalQuietly(
              state: state,
              clock: _clock,
              sleep: _sleep,
              io: io,
              keep: current.options.keepCount,
              chain: current.options.hasChain ? current.options.chain : null,
              password: current.options.incrementalZipPassword,
            );

            final afterFiles = await remote.listFiles();
            final afterNames = <String>{for (final f in afterFiles) f.fileName};
            final incDeletedCount = beforeCount - afterFiles.length;
            if (incDeletedCount > deleted - tempDeleted) {
              // 精确按消失的文件补齐释放字节数。
              var extraDeleted = 0;
              var extraFreed = 0;
              for (final file in beforeFiles) {
                if (!afterNames.contains(file.fileName)) {
                  extraDeleted++;
                  extraFreed += file.size ?? 0;
                }
              }
              deleted = tempDeleted + extraDeleted;
              freed = tempFreed + extraFreed;
            }
          });
        } on CloudBackupException catch (error) {
          throw LocalBackupException.fromCloud(error);
        } finally {
          if (await scratch.exists()) await scratch.delete(recursive: true);
        }
        return LocalBackupCleanResult(deletedFiles: deleted, freedBytes: freed);
      });

  Future<LocalBackupFolderHealth> _requireHealthyFolder(
    LocalBackupTarget target,
  ) async {
    final health = await checkHealth(target);
    if (!health.isHealthy) {
      throw LocalBackupException(
        health.failure ?? LocalBackupFailure.permissionDenied,
        target.displayPath,
      );
    }
    return health;
  }

  /// 在完整 ZIP 开始复制托管媒体到暂存目录之前预检磁盘剩余空间。
  ///
  /// 暂存阶段 `working`（媒体副本 + JSON）与输出的临时 ZIP 同时存在于临时卷，
  /// 峰值占用约为 `估算原始备份体积 × 2`；同卷写入时若余量不足，可能在上传前
  /// 就耗尽数据库所在卷的空间。提前按峰值预检并在不足时直接拒绝。
  Future<void> _requireSpaceForFullZipStaging(
    LocalBackupTarget target,
    LocalBackupFolderHealth health,
  ) async {
    final reserve = target.options.minFreeSpaceBytes;
    final estimatedBytes = await _estimateFullZipRawBytes();
    final stagingPeakBytes = estimatedBytes * 2;

    final tempDir = await _temporaryDirectory();
    final tempAvailable = await _gateway.queryPathFreeSpace(tempDir.path);
    if (!hasEnoughLocalBackupFreeSpace(
      availableBytes: tempAvailable,
      requiredBytes: stagingPeakBytes,
      minReserveBytes: reserve,
    )) {
      throw LocalBackupException(
        LocalBackupFailure.storageFull,
        'staging temp available=$tempAvailable peak=$stagingPeakBytes reserve=$reserve',
      );
    }

    // 无法查询临时卷空间时，用目标卷可用空间按暂存峰值兜底；可查询时仍须确认
    // 目标卷至少能容纳最终备份文件加上安全余量。
    final targetRequired = tempAvailable == null
        ? stagingPeakBytes
        : estimatedBytes;
    if (!hasEnoughLocalBackupFreeSpace(
      availableBytes: health.availableBytes,
      requiredBytes: targetRequired,
      minReserveBytes: reserve,
    )) {
      throw LocalBackupException(
        LocalBackupFailure.storageFull,
        'target available=${health.availableBytes} required=$targetRequired reserve=$reserve',
      );
    }
  }

  /// 估算一次完整备份的原始未压缩体积（仅 `stat` 遍历，不读取文件内容）。
  Future<int> _estimateFullZipRawBytes() async {
    final root = await _dataRoot();
    var dbBytes = 0;
    for (final name in const <String>[
      appDatabaseFileName,
      '$appDatabaseFileName-wal',
      '$appDatabaseFileName-shm',
    ]) {
      final file = File(p.join(root.path, name));
      if (await file.exists()) {
        final stat = await file.stat();
        if (stat.size > 0) dbBytes += stat.size;
      }
    }
    var mediaBytes = 0;
    for (final dirName in const <String>[
      ...backupMediaDirectories,
      ...backupSettingsMediaDirectories,
    ]) {
      final dir = Directory(p.join(root.path, dirName));
      if (!await dir.exists()) continue;
      await for (final entity in dir.list(
        recursive: true,
        followLinks: false,
      )) {
        if (entity is! File) continue;
        final stat = await entity.stat();
        if (stat.type == FileSystemEntityType.file && stat.size > 0) {
          mediaBytes += stat.size;
        }
      }
    }
    // JSON 缩进载荷通常略大于 SQLite 文件本身，数据库部分按 2x 估算留足余量。
    return dbBytes * 2 + mediaBytes;
  }

  Future<int> _pruneFullZipsQuietly(
    CloudBackupRemote remote, {
    required int keep,
    String? protectFileName,
  }) async {
    try {
      final zips = await remote.list();
      final deletions = planLocalFullZipPrune(
        zips: zips,
        keep: keep,
        protectFileName: protectFileName,
      );
      for (final entry in deletions) {
        await remote.delete(entry);
      }
      return deletions.length;
    } on Object catch (error, stack) {
      debugPrint('local full zip prune failed: $error\n$stack');
      return 0;
    }
  }

  LocalBackupTarget _currentRestoreTarget(
    LocalBackupTarget target, {
    int? openedDestinationVersion,
  }) {
    final currentVersion = _targets.destinationVersionOf(target.id);
    if (openedDestinationVersion != null &&
        currentVersion != openedDestinationVersion) {
      throw const LocalBackupException(LocalBackupFailure.folderNotFound);
    }
    final saved = _targets.targetById(target.id);
    if (saved == null) {
      if (currentVersion != target.destinationVersion) {
        throw const LocalBackupException(LocalBackupFailure.folderNotFound);
      }
      return target;
    }
    if (saved.sameDestinationAs(target)) return saved;
    throw const LocalBackupException(LocalBackupFailure.folderNotFound);
  }

  Future<CloudIncrementalBackup> _incrementalBackup() async =>
      CloudIncrementalBackup(
        database: _database,
        settingsService: _settingsService,
        state: await localState(),
        dataRoot: await _dataRoot(),
        temporary: _temporaryDirectory,
        saveOptions: (targetId, updateCloud) =>
            _targets.updateOptions(targetId, (current) {
              final updated = updateCloud(current.toCloudOptions());
              if (updated.hasChain) {
                return current.withChain(updated.chain!, updated.password!);
              }
              return current.withoutChain();
            }),
        sleep: _sleep,
        clock: _clock,
        // 本地磁盘不设 50 MiB 流量上限，改由写入前的磁盘剩余空间保护兜底；
        // 且自动备份跳过前先核对目录里最新索引、快照与全部媒体包仍在，避免
        // 目录被清空或换入空盘后误判为“无变化”。
        autoUploadLimit: null,
        verifyRemoteBeforeAutoSkip: true,
      );

  Future<CloudIncrementalRestore> _incrementalRestore() async =>
      CloudIncrementalRestore(
        database: _database,
        settingsService: _settingsService,
        state: await localState(),
        dataRoot: await _dataRoot(),
        temporary: _temporaryDirectory,
        sleep: _sleep,
      );

  static CloudBackupFailure _toCloudFailure(LocalBackupFailure failure) =>
      switch (failure) {
        LocalBackupFailure.invalidPath ||
        LocalBackupFailure.duplicateFolder => CloudBackupFailure.config,
        LocalBackupFailure.permissionDenied => CloudBackupFailure.unauthorized,
        LocalBackupFailure.folderNotFound ||
        LocalBackupFailure.fileNotFound => CloudBackupFailure.notFound,
        LocalBackupFailure.storageFull => CloudBackupFailure.storageFull,
        LocalBackupFailure.platformUnavailable =>
          CloudBackupFailure.platformUnavailable,
        _ => CloudBackupFailure.protocol,
      };
}

/// 导出完整备份 ZIP，并基于实际写入 ZIP 的**同一次暂存快照**（载荷与已复制的
/// 托管媒体）计算与 `IncrementalLocalScan` 同一口径的数据指纹；放在本地备份侧
/// 以保持 `DataArchiveService` 不耦合任何增量格式或网盘模块。
@visibleForTesting
Future<({File zipFile, String fingerprint})> exportLocalFullZipWithFingerprint({
  required AppDatabase database,
  required SettingsService settingsService,
  String? zipPassword,
}) async {
  final result = await DataArchiveService.exportToZipWithSnapshot<String>(
    database: database,
    settingsService: settingsService,
    zipPassword: zipPassword,
    inspectStaged: (payload, stagedDirectory) async {
      final payloadSha256 = incrementalPayloadSha256(payload);
      final stagedMedia = await _hashStagedLocalBackupMedia(stagedDirectory);
      return incrementalFingerprint(payloadSha256, stagedMedia);
    },
  );
  return (zipFile: result.zipFile, fingerprint: result.inspected);
}

Future<Map<String, IncrementalMediaRef>> _hashStagedLocalBackupMedia(
  Directory stagedDirectory,
) async {
  final media = <String, IncrementalMediaRef>{};
  for (final name in incrementalMediaDirectories) {
    final directory = Directory(p.join(stagedDirectory.path, name));
    if (!await directory.exists()) continue;
    await for (final entity in directory.list(
      recursive: true,
      followLinks: false,
    )) {
      if (entity is! File) continue;
      final relative = p
          .relative(entity.path, from: stagedDirectory.path)
          .replaceAll('\\', '/');
      if (!isValidIncrementalMediaKey(relative)) continue;
      final stat = await entity.stat();
      if (stat.type != FileSystemEntityType.file) continue;
      media[relative] = IncrementalMediaRef(
        await syncSha256OfFile(entity),
        stat.size,
      );
    }
  }
  return media;
}
