import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../database/app_database.dart';
import 'app_data_directory.dart';
import 'app_diagnostics.dart';
import 'backup_diagnostics.dart';
import 'backup_constants.dart';
import 'backup_import_models.dart';
import 'cloud_backup_incremental.dart';
import 'cloud_backup_incremental_cleanup.dart';
import 'cloud_backup_incremental_format.dart';
import 'cloud_backup_incremental_io.dart';
import 'cloud_backup_incremental_packs.dart';
import 'cloud_backup_incremental_prune.dart';
import 'cloud_backup_incremental_restore.dart';
import 'cloud_backup_incremental_scan.dart';
import 'cloud_backup_incremental_state.dart';
import 'cloud_backup_models.dart';
import 'data_archive_service.dart';
import 'lan_sync/sync/sync_media_index.dart';
import 'lan_sync/sync/sync_state_files.dart';
import 'local_backup_folder_gateway.dart';
import 'local_backup_models.dart';
import 'local_backup_policy.dart';
import 'local_backup_settings_service.dart';
import 'local_backup_verify.dart';
import 'settings_service.dart';

part 'local_backup_service_ops.dart';

/// 计算完整 ZIP 密码策略的不可逆摘要（仅用于判断密码是否变化，不落盘明文密码）。
String localFullZipPasswordDigest(String? password) {
  final normalized = password?.trim();
  if (normalized == null || normalized.isEmpty) return 'plain';
  return sha256
      .convert(utf8.encode('jotsy_local_zip_pwd_v1:$normalized'))
      .toString();
}

/// 完整 ZIP 模式在本机维护的增量指纹与自动备份状态（与增量链状态分文件存放，
/// 互相切换备份模式时互不覆盖）。
@immutable
class LocalFullZipState {
  const LocalFullZipState({
    this.lastZipName,
    this.lastFingerprint,
    this.lastPasswordDigest,
    this.lastSuccessAt,
    this.lastFailureAt,
    this.lastAuto,
  });

  final String? lastZipName;
  final String? lastFingerprint;

  /// 上一次完整 ZIP 备份生效的密码策略摘要（`'plain'` 或 SHA-256 摘要）；
  /// 启用加密、修改密码或关闭加密后与当前策略不再匹配，自动备份立即失效跳过。
  final String? lastPasswordDigest;
  final DateTime? lastSuccessAt;
  final DateTime? lastFailureAt;
  final CloudAutoBackupStatus? lastAuto;

  CloudBackupTargetState toSchedulingState() => CloudBackupTargetState(
    lastIndexName: lastZipName,
    lastFingerprint: lastFingerprint,
    lastSuccessAt: lastSuccessAt,
    lastFailureAt: lastFailureAt,
    lastAuto: lastAuto,
  );

  static LocalFullZipState fromJson(Object? json) {
    if (json is! Map) return const LocalFullZipState();
    DateTime? parseTime(Object? raw) =>
        raw is String ? DateTime.tryParse(raw)?.toLocal() : null;
    return LocalFullZipState(
      lastZipName: json['lastZipName'] is String
          ? json['lastZipName'] as String
          : null,
      lastFingerprint: json['lastFingerprint'] is String
          ? json['lastFingerprint'] as String
          : null,
      lastPasswordDigest: json['lastPasswordDigest'] is String
          ? json['lastPasswordDigest'] as String
          : null,
      lastSuccessAt: parseTime(json['lastSuccessAt']),
      lastFailureAt: parseTime(json['lastFailureAt']),
      lastAuto: CloudAutoBackupStatus.fromJson(json['lastAuto']),
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
    if (lastZipName != null) 'lastZipName': lastZipName,
    if (lastFingerprint != null) 'lastFingerprint': lastFingerprint,
    if (lastPasswordDigest != null) 'lastPasswordDigest': lastPasswordDigest,
    if (lastSuccessAt != null)
      'lastSuccessAt': lastSuccessAt!.toUtc().toIso8601String(),
    if (lastFailureAt != null)
      'lastFailureAt': lastFailureAt!.toUtc().toIso8601String(),
    if (lastAuto != null) 'lastAuto': lastAuto!.toJson(),
  };

  LocalFullZipState succeeded({
    required String? zipName,
    required String? fingerprint,
    required String? passwordDigest,
    required DateTime at,
    CloudAutoBackupStatus? auto,
  }) => LocalFullZipState(
    lastZipName: zipName ?? lastZipName,
    lastFingerprint: fingerprint,
    lastPasswordDigest: passwordDigest,
    lastSuccessAt: at,
    lastFailureAt: lastFailureAt,
    lastAuto: auto ?? lastAuto,
  );

  LocalFullZipState withAuto(
    CloudAutoBackupStatus status, {
    bool failed = false,
  }) => LocalFullZipState(
    lastZipName: lastZipName,
    lastFingerprint: lastFingerprint,
    lastPasswordDigest: lastPasswordDigest,
    lastSuccessAt: lastSuccessAt,
    lastFailureAt: failed ? status.at : lastFailureAt,
    lastAuto: status,
  );
}

/// 界面用于渲染单个本地备份位置状态栏的聚合快照。
@immutable
class LocalBackupTargetStatusSnapshot {
  const LocalBackupTargetStatusSnapshot({
    required this.incrementalState,
    required this.fullZipState,
  });

  const LocalBackupTargetStatusSnapshot.empty()
    : incrementalState = const CloudBackupTargetState(),
      fullZipState = const LocalFullZipState();

  final CloudBackupTargetState incrementalState;
  final LocalFullZipState fullZipState;

  bool canAutoBackup(LocalBackupOptions options) => switch (options.mode) {
    LocalBackupMode.incremental => incrementalState.canAutoBackup(
      options.toCloudOptions(),
    ),
    LocalBackupMode.fullZip => true,
  };

  /// 按当前生效模式返回对应的自动备份结果；若另一种模式有更新的记录也优先展示最新。
  CloudAutoBackupStatus? latestAutoStatus(LocalBackupOptions options) {
    final inc = incrementalState.lastAuto;
    final zip = fullZipState.lastAuto;
    if (inc == null) return zip;
    if (zip == null) return inc;
    return inc.at.isAfter(zip.at) ? inc : zip;
  }

  DateTime? get latestSuccessAt {
    final inc = incrementalState.lastSuccessAt;
    final zip = fullZipState.lastSuccessAt;
    if (inc == null) return zip;
    if (zip == null) return inc;
    return inc.isAfter(zip) ? inc : zip;
  }
}

/// 本地备份编排服务。
///
/// 职责边界：
/// - 复用 [DataArchiveService]、[CloudIncrementalBackup] 与
///   [CloudIncrementalRestore]，不另写写库路径、不重复实现增量去重与剪枝；
/// - 通过 [LocalBackupFolderGateway] 统一屏蔽桌面文件系统与 Android SAF /
///   iOS 安全作用域书签差异，全程流式读写、不把整份备份载入内存；
/// - 同一位置的所有读写操作经 [_locked] 串行排队，桌面端迁移数据目录前调用
///   [waitForIdle] 排空；
/// - 本机状态存于 `<数据根>/local_backup_state/`，配置与密码存于独立偏好键
///   `app.local_backup.targets`，绝不随备份导出或局域网同步。
class LocalBackupService {
  LocalBackupService({
    required this._database,
    required this._settingsService,
    required this._targets,
    LocalBackupFolderGateway? gateway,
    Future<Directory> Function()? temporaryDirectory,
    Future<Directory> Function()? dataRoot,
    CloudSleep? sleep,
    DateTime Function()? clock,
  }) : _gateway = gateway ?? DefaultLocalBackupFolderGateway(),
       _temporaryDirectory = temporaryDirectory ?? getTemporaryDirectory,
       _dataRoot = dataRoot ?? appDataRootDirectory,
       _sleep = sleep ?? _noDelaySleep,
       _clock = clock ?? DateTime.now;

  static const String stateDirectoryName = 'local_backup_state';
  static const String _fullZipStateFileName = 'full_zip_state.json.gz';

  final AppDatabase _database;
  final SettingsService _settingsService;
  final LocalBackupSettingsService _targets;
  final LocalBackupFolderGateway _gateway;
  final Future<Directory> Function() _temporaryDirectory;
  final Future<Directory> Function() _dataRoot;
  final CloudSleep _sleep;
  final DateTime Function() _clock;
  final Map<String, Future<void>> _locks = <String, Future<void>>{};
  Future<CloudBackupLocalState>? _localState;

  static Future<void> _noDelaySleep(Duration _) => Future<void>.value();

  LocalBackupSettingsService get targets => _targets;

  Future<CloudBackupLocalState> localState() => _localState ??= () async {
    final root = await _dataRoot();
    return CloudBackupLocalState(
      root: Directory(p.join(root.path, stateDirectoryName)),
      dataRoot: root,
    );
  }();

  /// 调起系统目录选择器并完成路径安全校验与可写性探针。
  Future<PickedLocalBackupFolder?> pickAndValidateFolder({
    String? dialogTitle,
  }) async {
    final picked = await _gateway.pickFolder(dialogTitle: dialogTitle);
    if (picked == null) return null;
    final probeTarget = LocalBackupTarget(
      id: 'probe',
      name: picked.name,
      storageKind: picked.storageKind,
      location: picked.location,
      displayPath: picked.displayPath,
      canonicalPath: picked.canonicalPath,
    );
    final health = await _gateway.checkHealth(probeTarget, dataRoot: _dataRoot);
    if (!health.isHealthy) {
      // 若刚刚授予 SAF 权限的目录最终不可写，顺手释放权限（前提是没被现有位置引用）。
      if (_targets.countTargetsAtLocation(
            picked.storageKind,
            picked.location,
          ) ==
          0) {
        await _gateway.releaseFolder(probeTarget);
      }
      throw LocalBackupException(
        health.failure ?? LocalBackupFailure.permissionDenied,
        picked.displayPath,
      );
    }
    final refreshedDisplay = health.displayPath ?? picked.displayPath;
    final refreshedLocation = health.refreshedLocation ?? picked.location;
    final canonicalPath = health.canonicalPath ?? picked.canonicalPath;
    return PickedLocalBackupFolder(
      storageKind: picked.storageKind,
      location: refreshedLocation,
      displayPath: refreshedDisplay,
      canonicalPath: canonicalPath,
      name: picked.name.isNotEmpty
          ? picked.name
          : defaultLocalBackupFolderName(refreshedDisplay, refreshedDisplay),
    );
  }

  /// 查找已指向同一物理目录的本地备份配置（兼容符号链接与旧配置未存
  /// `canonicalPath` 的桌面路径）。
  LocalBackupTarget? findTargetAt(
    PickedLocalBackupFolder picked, {
    String? excludingId,
  }) {
    final pickedCanonical =
        picked.canonicalPath ??
        (picked.storageKind == LocalBackupStorageKind.directoryPath
            ? resolveCanonicalLocalPath(picked.location)
            : null);
    final direct = _targets.findTargetAtLocation(
      storageKind: picked.storageKind,
      location: picked.location,
      canonicalPath: pickedCanonical,
      excludingId: excludingId,
    );
    if (direct != null) return direct;
    if (pickedCanonical == null) return null;
    for (final existing in _targets.targets) {
      if (excludingId != null && existing.id == excludingId) continue;
      final existingCanonical =
          existing.canonicalPath ??
          (existing.storageKind == LocalBackupStorageKind.directoryPath
              ? resolveCanonicalLocalPath(existing.location)
              : null);
      if (existingCanonical != null &&
          p.equals(
            p.normalize(existingCanonical),
            p.normalize(pickedCanonical),
          )) {
        return existing;
      }
    }
    return null;
  }

  /// 新增一个本地备份文件夹位置（同一目录已存在时直接返回已有位置，不重复创建）。
  Future<LocalBackupTarget> addFolderTarget(
    PickedLocalBackupFolder picked, {
    String? customName,
    LocalBackupOptions options = const LocalBackupOptions(),
  }) async {
    final existing = findTargetAt(picked);
    if (existing != null) {
      // 同一物理目录重新授权时同步最新书签与路径，保留原有配置与链。
      await _targets.updateFolderMetadata(
        existing.id,
        location: existing.storageKind == picked.storageKind
            ? picked.location
            : null,
        displayPath: picked.displayPath,
        canonicalPath: picked.canonicalPath,
      );
      return _targets.targetById(existing.id) ?? existing;
    }
    final target = LocalBackupTarget.create(
      name: (customName != null && customName.trim().isNotEmpty)
          ? customName.trim()
          : picked.name,
      storageKind: picked.storageKind,
      location: picked.location,
      displayPath: picked.displayPath,
      canonicalPath: picked.canonicalPath,
      options: options,
      now: _clock(),
    );
    await saveTarget(target);
    return _targets.targetById(target.id)!;
  }

  /// 保存或替换位置配置；底层目录变化时清理旧的本机状态并按需释放旧授权。
  Future<void> saveTarget(LocalBackupTarget target) =>
      _locked(target.id, () async {
        final previous = _targets.targetById(target.id);
        final destinationChanged =
            previous != null && !previous.sameDestinationAs(target);
        if (destinationChanged) {
          await (await localState()).removeTarget(target.id);
        }
        await _targets.saveTarget(target);
        if (destinationChanged &&
            _targets.countTargetsAtLocation(
                  previous.storageKind,
                  previous.location,
                ) ==
                0) {
          await _gateway.releaseFolder(previous);
        }
      });

  Future<void> renameTarget(String targetId, String newName) =>
      _targets.renameTarget(targetId, newName);

  /// 更换已有位置的文件夹（保留 id 与非链选项；换到不同目录时重置增量链与自动
  /// 备份开关，若新目录已被其他配置占用则拒绝切换以防策略冲突）。
  Future<LocalBackupTarget?> changeFolder(
    LocalBackupTarget target, {
    String? dialogTitle,
  }) async {
    final picked = await pickAndValidateFolder(dialogTitle: dialogTitle);
    if (picked == null) return null;
    final conflict = findTargetAt(picked, excludingId: target.id);
    if (conflict != null) {
      if (_targets.countTargetsAtLocation(
            picked.storageKind,
            picked.location,
          ) ==
          0) {
        await _gateway.releaseFolder(
          LocalBackupTarget(
            id: 'conflict_probe',
            name: picked.name,
            storageKind: picked.storageKind,
            location: picked.location,
            displayPath: picked.displayPath,
            canonicalPath: picked.canonicalPath,
          ),
        );
      }
      throw LocalBackupException(
        LocalBackupFailure.duplicateFolder,
        conflict.name,
      );
    }
    final next = target.copyWith(
      storageKind: picked.storageKind,
      location: picked.location,
      displayPath: picked.displayPath,
      canonicalPath: picked.canonicalPath,
      clearCanonicalPath: picked.canonicalPath == null,
    );
    await saveTarget(next);
    return _targets.targetById(target.id);
  }

  /// 移除本地备份位置：只清理本机配置、状态并按需释放 SAF 权限，绝不删除
  /// 文件夹中的任何备份文件。
  Future<void> removeTarget(String targetId) => _locked(targetId, () async {
    final previous = _targets.targetById(targetId);
    await _targets.removeTarget(targetId);
    await (await localState()).removeTarget(targetId);
    if (previous != null &&
        _targets.countTargetsAtLocation(
              previous.storageKind,
              previous.location,
            ) ==
            0) {
      await _gateway.releaseFolder(previous);
    }
  });

  /// 检查文件夹健康状态与剩余空间，并顺带刷新最新的展示路径、规范路径与书签。
  Future<LocalBackupFolderHealth> checkHealth(LocalBackupTarget target) async {
    final current = _targets.targetById(target.id) ?? target;
    final health = await _gateway.checkHealth(current, dataRoot: _dataRoot);
    if (_targets.targetById(current.id) != null) {
      await _targets.updateFolderMetadata(
        current.id,
        location: health.refreshedLocation,
        displayPath: health.displayPath,
        canonicalPath: health.canonicalPath,
      );
    }
    return health;
  }

  Future<bool> openInFileManager(LocalBackupTarget target) {
    final current = _targets.targetById(target.id) ?? target;
    return _gateway.openInFileManager(current);
  }

  /// 列出文件夹内的完整 ZIP 与增量备份，同时计算备份占用大小与磁盘剩余空间。
  Future<LocalBackupListing> listBackups(LocalBackupTarget target) async {
    final current = _targets.targetById(target.id) ?? target;
    final health = await checkHealth(current);
    if (!health.accessible) {
      throw LocalBackupException(
        health.failure ?? LocalBackupFailure.folderNotFound,
        current.displayPath,
      );
    }
    return _withRemote(current, (remote) async {
      final files = await remote.listFiles();
      final incremental = IncrementalRemoteListing.of(files);
      return LocalBackupListing(
        zips: cloudZipBackupsOf(files),
        incremental: incremental,
        totalBytes: localBackupManagedTotalBytes(files),
        orphanTempCount: incremental.orphanSnapshots.length,
        availableBytes: health.availableBytes,
      );
    });
  }

  /// 等待所有正在进行的手动/自动本地备份任务全部排空（桌面端迁移数据目录前调用）。
  Future<void> waitForIdle() async {
    while (_locks.isNotEmpty) {
      await Future.wait<void>(_locks.values.toList(growable: false));
    }
  }

  Future<T> _locked<T>(
    String targetId,
    Future<T> Function() action, {
    DiagnosticOperation? operation,
  }) {
    final previous = _locks[targetId] ?? Future<void>.value();
    final result = previous.then((_) => traceBackup(operation, action));
    late final Future<void> tail;
    tail = result.then<void>((_) {}, onError: (Object _) {}).whenComplete(() {
      if (identical(_locks[targetId], tail)) {
        _locks.remove(targetId);
      }
    });
    _locks[targetId] = tail;
    return result;
  }

  Future<T> _withRemote<T>(
    LocalBackupTarget target,
    Future<T> Function(CloudBackupRemote remote) action,
  ) async {
    final remote = _gateway.openRemote(target, dataRoot: _dataRoot);
    try {
      return await action(remote);
    } finally {
      remote.close();
    }
  }

  Future<LocalFullZipState> _readFullZipState(String targetId) async {
    final state = await localState();
    final files = SyncStateFiles(Directory(p.join(state.root.path, targetId)));
    return LocalFullZipState.fromJson(
      await files.readJson(_fullZipStateFileName),
    );
  }

  Future<void> _writeFullZipState(
    String targetId,
    LocalFullZipState fullZipState,
  ) async {
    final state = await localState();
    final files = SyncStateFiles(Directory(p.join(state.root.path, targetId)));
    await files.writeJson(_fullZipStateFileName, fullZipState.toJson());
    state.revision.value++;
  }

  /// 读取界面展示用的目标状态快照（聚合增量与完整 ZIP 两种模式的状态）。
  Future<LocalBackupTargetStatusSnapshot> readTargetStatus(
    String targetId,
  ) async {
    final state = await localState();
    return LocalBackupTargetStatusSnapshot(
      incrementalState: await state.read(targetId),
      fullZipState: await _readFullZipState(targetId),
    );
  }
}
