import 'dart:convert';
import 'dart:math';

import 'package:meta/meta.dart';
import 'package:path/path.dart' as p;

import 'cloud_backup_incremental_prune.dart';
import 'cloud_backup_models.dart';
import 'cloud_backup_options.dart';
import 'cloud_backup_target.dart';

/// 本地备份的通用模型：存储方式、备份策略、定时周期、目标位置、失败分类、
/// 目录健康状态、列表与校验结果。
///
/// 职责边界：
/// - 只描述本地备份配置与结果数据结构，不做文件 IO、不读写偏好；
/// - 选项与凭据（链密码、自动 ZIP 密码）同存于本机偏好
///   `app.local_backup.targets`，绝不随备份导出、也不参与局域网同步；
/// - 逐字段容错、稀疏写入：无法识别的值回退默认，保证跨版本向前/向后兼容。

/// 本地文件夹的底层访问方式。
enum LocalBackupStorageKind {
  /// 桌面端（Linux / Windows / macOS）直接读写文件系统目录路径。
  directoryPath('directory_path'),

  /// Android 存储访问框架（SAF）持久化目录树 URI（`content://...`）。
  androidSafTree('android_saf_tree'),

  /// iOS / macOS 安全作用域书签（Base64 编码）。
  appleBookmark('apple_bookmark');

  const LocalBackupStorageKind(this.id);

  final String id;

  static LocalBackupStorageKind? fromId(Object? id) {
    for (final kind in values) {
      if (kind.id == id) return kind;
    }
    return null;
  }
}

/// 本地备份的默认策略模式（同时决定定时自动备份与主按钮的备份格式）。
enum LocalBackupMode {
  /// 去重增量备份：媒体按 sha256 分包只存一次，与网盘增量格式 100% 互通。
  incremental('incremental'),

  /// 完整 ZIP 快照：每次生成独立便携的 `.zip` 归档，可直接用任意设备导入。
  fullZip('full_zip');

  const LocalBackupMode(this.id);

  final String id;

  static LocalBackupMode fromId(Object? id) {
    for (final mode in values) {
      if (mode.id == id) return mode;
    }
    return incremental;
  }
}

/// 本地自动备份的调度周期。
enum LocalAutoBackupInterval {
  /// 数据发生改动后尽快备份（最小冷却 15 分钟，避免高频切后台重复写入）。
  onChange('on_change', Duration(minutes: 15)),
  daily('daily', Duration(days: 1)),
  weekly('weekly', Duration(days: 7)),
  monthly('monthly', Duration(days: 30));

  const LocalAutoBackupInterval(this.id, this.duration);

  final String id;
  final Duration duration;

  static LocalAutoBackupInterval fromId(Object? id) {
    for (final value in values) {
      if (value.id == id) return value;
    }
    return daily;
  }
}

/// 单个本地备份位置的策略、自动备份与加密密码选项。
@immutable
class LocalBackupOptions {
  const LocalBackupOptions({
    this.mode = LocalBackupMode.incremental,
    this.keepCount = defaultKeepCount,
    this.autoBackup = false,
    this.autoInterval = LocalAutoBackupInterval.daily,
    this.pruneFullZips = true,
    this.chain,
    this.chainPassword,
    this.fullZipPassword,
    this.minFreeSpaceBytes = defaultMinFreeSpaceBytes,
  });

  static const int defaultKeepCount = 30;

  /// 保留份数可选值；0 表示全部保留。
  static const List<int> keepChoices = <int>[10, 30, 100, 0];

  /// 写入前要求目标磁盘至少保留的安全余量（100 MiB），防止自动备份写满存储。
  static const int defaultMinFreeSpaceBytes = 100 * 1024 * 1024;

  final LocalBackupMode mode;

  /// 自动清理时保留最近几份备份；0 表示全部保留。
  final int keepCount;
  final bool autoBackup;
  final LocalAutoBackupInterval autoInterval;

  /// 是否自动清理超出 [keepCount] 的旧完整 ZIP（仅清理 Jotsy 命名规范的备份
  /// ZIP，绝不碰目录中其他用户文件）。
  final bool pruneFullZips;

  /// 本机写入的增量链 ID（8 位小写十六进制）；尚未初始化增量链时为 null。
  final String? chain;

  /// 增量链密码；空串表示该链不加密，null 表示尚未初始化链。
  final String? chainPassword;

  /// 完整 ZIP 自动/快捷备份记住的加密密码；null 或空串表示不加密。
  final String? fullZipPassword;

  /// 磁盘剩余空间保护阈值（字节）。
  final int minFreeSpaceBytes;

  bool get hasChain => chain != null && chainPassword != null;

  bool get isIncrementalEncrypted =>
      hasChain && chainPassword != null && chainPassword!.isNotEmpty;

  bool get isFullZipEncrypted =>
      fullZipPassword != null && fullZipPassword!.isNotEmpty;

  String? get incrementalZipPassword {
    final value = chainPassword;
    return value == null || value.isEmpty ? null : value;
  }

  String? get effectiveFullZipPassword {
    final value = fullZipPassword;
    return value == null || value.isEmpty ? null : value;
  }

  /// 适配增量备份核心引擎使用的 [CloudBackupOptions]。
  CloudBackupOptions toCloudOptions() => CloudBackupOptions(
    keepSnapshots: keepCount,
    autoBackup: autoBackup && mode == LocalBackupMode.incremental,
    autoInterval: autoInterval == LocalAutoBackupInterval.weekly
        ? CloudAutoBackupInterval.weekly
        : CloudAutoBackupInterval.daily,
    chain: chain,
    password: chainPassword,
  );

  LocalBackupOptions copyWith({
    LocalBackupMode? mode,
    int? keepCount,
    bool? autoBackup,
    LocalAutoBackupInterval? autoInterval,
    bool? pruneFullZips,
    int? minFreeSpaceBytes,
  }) => LocalBackupOptions(
    mode: mode ?? this.mode,
    keepCount: keepCount ?? this.keepCount,
    autoBackup: autoBackup ?? this.autoBackup,
    autoInterval: autoInterval ?? this.autoInterval,
    pruneFullZips: pruneFullZips ?? this.pruneFullZips,
    chain: chain,
    chainPassword: chainPassword,
    fullZipPassword: fullZipPassword,
    minFreeSpaceBytes: minFreeSpaceBytes ?? this.minFreeSpaceBytes,
  );

  LocalBackupOptions withChain(String chain, String password) =>
      LocalBackupOptions(
        mode: mode,
        keepCount: keepCount,
        autoBackup: autoBackup,
        autoInterval: autoInterval,
        pruneFullZips: pruneFullZips,
        chain: chain,
        chainPassword: password,
        fullZipPassword: fullZipPassword,
        minFreeSpaceBytes: minFreeSpaceBytes,
      );

  LocalBackupOptions withoutChain() => LocalBackupOptions(
    mode: mode,
    keepCount: keepCount,
    autoBackup: autoBackup,
    autoInterval: autoInterval,
    pruneFullZips: pruneFullZips,
    fullZipPassword: fullZipPassword,
    minFreeSpaceBytes: minFreeSpaceBytes,
  );

  /// 设置或清除完整 ZIP 自动备份密码（空串 / null 均清除）。
  LocalBackupOptions withFullZipPassword(String? password) {
    final normalized = password?.trim();
    return LocalBackupOptions(
      mode: mode,
      keepCount: keepCount,
      autoBackup: autoBackup,
      autoInterval: autoInterval,
      pruneFullZips: pruneFullZips,
      chain: chain,
      chainPassword: chainPassword,
      fullZipPassword: normalized == null || normalized.isEmpty
          ? null
          : normalized,
      minFreeSpaceBytes: minFreeSpaceBytes,
    );
  }

  static LocalBackupOptions fromJson(Object? raw) {
    if (raw is! Map) return const LocalBackupOptions();
    final keep = raw['keep'];
    final chain = raw['chain'];
    final chainPassword = raw['chainPassword'];
    final validChain = chain is String && isValidCloudChainId(chain);
    final rawZipPwd = raw['fullZipPassword'];
    final zipPwd = rawZipPwd is String && rawZipPwd.isNotEmpty
        ? rawZipPwd
        : null;
    final rawMinFree = raw['minFreeSpaceBytes'];
    final minFree = rawMinFree is int && rawMinFree >= 0
        ? rawMinFree
        : defaultMinFreeSpaceBytes;
    return LocalBackupOptions(
      mode: LocalBackupMode.fromId(raw['mode']),
      keepCount: keep is int && keepChoices.contains(keep)
          ? keep
          : defaultKeepCount,
      autoBackup: raw['auto'] == true,
      autoInterval: LocalAutoBackupInterval.fromId(raw['interval']),
      pruneFullZips: raw['pruneFullZips'] is bool
          ? raw['pruneFullZips'] as bool
          : true,
      chain: validChain && chainPassword is String ? chain : null,
      chainPassword: validChain && chainPassword is String
          ? chainPassword
          : null,
      fullZipPassword: zipPwd,
      minFreeSpaceBytes: minFree,
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
    if (mode != LocalBackupMode.incremental) 'mode': mode.id,
    if (keepCount != defaultKeepCount) 'keep': keepCount,
    if (autoBackup) 'auto': true,
    if (autoInterval != LocalAutoBackupInterval.daily)
      'interval': autoInterval.id,
    if (!pruneFullZips) 'pruneFullZips': false,
    if (hasChain) 'chain': chain,
    if (hasChain) 'chainPassword': chainPassword,
    if (isFullZipEncrypted) 'fullZipPassword': fullZipPassword,
    if (minFreeSpaceBytes != defaultMinFreeSpaceBytes)
      'minFreeSpaceBytes': minFreeSpaceBytes,
  };
}

/// 一个已配置的本地备份文件夹位置。
@immutable
class LocalBackupTarget {
  const LocalBackupTarget({
    required this.id,
    required this.name,
    required this.storageKind,
    required this.location,
    required this.displayPath,
    this.canonicalPath,
    this.createdAt,
    this.options = const LocalBackupOptions(),
    this.destinationVersion = 0,
  });

  factory LocalBackupTarget.create({
    required String name,
    required LocalBackupStorageKind storageKind,
    required String location,
    required String displayPath,
    String? canonicalPath,
    LocalBackupOptions options = const LocalBackupOptions(),
    DateTime? now,
  }) {
    final random = Random.secure();
    final suffix = List<String>.generate(
      8,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    return LocalBackupTarget(
      id: 'local_$suffix',
      name: name,
      storageKind: storageKind,
      location: location,
      displayPath: displayPath,
      canonicalPath: canonicalPath,
      createdAt: now ?? DateTime.now(),
      options: options,
    );
  }

  static LocalBackupTarget? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'];
    final name = raw['name'];
    final kind = LocalBackupStorageKind.fromId(raw['storageKind']);
    final location = raw['location'];
    final displayPath = raw['displayPath'];
    final canonicalPathRaw = raw['canonicalPath'];
    if (id is! String ||
        id.isEmpty ||
        kind == null ||
        location is! String ||
        location.isEmpty) {
      return null;
    }
    final resolvedDisplay =
        displayPath is String && displayPath.trim().isNotEmpty
        ? displayPath.trim()
        : location;
    final resolvedName = name is String && name.trim().isNotEmpty
        ? name.trim()
        : resolvedDisplay;
    final canonicalPath =
        canonicalPathRaw is String && canonicalPathRaw.trim().isNotEmpty
        ? p.normalize(canonicalPathRaw.trim())
        : null;
    return LocalBackupTarget(
      id: id,
      name: resolvedName,
      storageKind: kind,
      location: location,
      displayPath: resolvedDisplay,
      canonicalPath: canonicalPath,
      createdAt: raw['createdAt'] is String
          ? DateTime.tryParse(raw['createdAt'] as String)
          : null,
      options: LocalBackupOptions.fromJson(raw['options']),
    );
  }

  final String id;
  final String name;
  final LocalBackupStorageKind storageKind;

  /// 底层位置标识：桌面为规范化绝对路径，Android 为 SAF 树 URI，Apple 为书签 Base64。
  final String location;

  /// 展示给用户的可读路径。
  final String displayPath;

  /// 解析符号链接后的规范物理路径（桌面路径与 Apple 安全作用域书签均用于去重与
  /// 识别同目录重新授权；Android SAF 目录树为 null）。
  final String? canonicalPath;
  final DateTime? createdAt;
  final LocalBackupOptions options;

  /// 当前进程内的目的地版本（不落盘）：仅更换目录或移除位置时递增。
  final int destinationVersion;

  bool sameDestinationAs(LocalBackupTarget other) => sameLocalBackupDestination(
    storageKindA: storageKind,
    locationA: location,
    canonicalPathA: canonicalPath,
    storageKindB: other.storageKind,
    locationB: other.location,
    canonicalPathB: other.canonicalPath,
  );

  /// 适配增量备份编排引擎所需的 [CloudBackupTarget] 视图（仅传 id 与 options）。
  CloudBackupTarget asIncrementalTarget() => CloudBackupTarget(
    id: id,
    kind: CloudBackupKind.webDav,
    config: const <String, Object?>{},
    options: options.toCloudOptions(),
    destinationVersion: destinationVersion,
  );

  LocalBackupTarget copyWith({
    String? name,
    LocalBackupStorageKind? storageKind,
    String? location,
    String? displayPath,
    String? canonicalPath,
    bool clearCanonicalPath = false,
    LocalBackupOptions? options,
    int? destinationVersion,
  }) => LocalBackupTarget(
    id: id,
    name: name ?? this.name,
    storageKind: storageKind ?? this.storageKind,
    location: location ?? this.location,
    displayPath: displayPath ?? this.displayPath,
    canonicalPath: clearCanonicalPath
        ? null
        : (canonicalPath ?? this.canonicalPath),
    createdAt: createdAt,
    options: options ?? this.options,
    destinationVersion: destinationVersion ?? this.destinationVersion,
  );

  Map<String, Object?> toJson() {
    final encodedOptions = options.toJson();
    return <String, Object?>{
      'id': id,
      'name': name,
      'storageKind': storageKind.id,
      'location': location,
      'displayPath': displayPath,
      if (canonicalPath != null && canonicalPath!.isNotEmpty)
        'canonicalPath': canonicalPath,
      if (createdAt != null) 'createdAt': createdAt!.toUtc().toIso8601String(),
      if (encodedOptions.isNotEmpty) 'options': encodedOptions,
    };
  }

  static String encodeList(List<LocalBackupTarget> targets) =>
      jsonEncode(targets.map((target) => target.toJson()).toList());

  static List<LocalBackupTarget> decodeList(String? raw) {
    if (raw == null || raw.trim().isEmpty) return const <LocalBackupTarget>[];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const <LocalBackupTarget>[];
      return decoded
          .map(tryParse)
          .whereType<LocalBackupTarget>()
          .toList(growable: false);
    } on FormatException {
      return const <LocalBackupTarget>[];
    }
  }
}

/// 判断两个本地备份位置是否指向同一底层目录。
///
/// - 相同存储类型且 `location` 一致直接视为相同；
/// - 若两方均有规范物理路径（含 `directoryPath` 自动回退到规范化 `location`，
///   以及 Apple 安全作用域书签附带的 `canonicalPath`），经 `p.equals` 比较一致
///   即视为同一目录，避免两次选中同一目录生成不同书签或符号链接造成重复配置。
bool sameLocalBackupDestination({
  required LocalBackupStorageKind storageKindA,
  required String locationA,
  String? canonicalPathA,
  required LocalBackupStorageKind storageKindB,
  required String locationB,
  String? canonicalPathB,
}) {
  if (storageKindA == storageKindB && locationA == locationB) return true;
  final pathA =
      canonicalPathA ??
      (storageKindA == LocalBackupStorageKind.directoryPath ? locationA : null);
  final pathB =
      canonicalPathB ??
      (storageKindB == LocalBackupStorageKind.directoryPath ? locationB : null);
  if (pathA != null &&
      pathA.trim().isNotEmpty &&
      pathB != null &&
      pathB.trim().isNotEmpty) {
    return p.equals(p.normalize(pathA.trim()), p.normalize(pathB.trim()));
  }
  return false;
}

/// 用户经系统目录选择器选中的本地文件夹信息。
@immutable
class PickedLocalBackupFolder {
  const PickedLocalBackupFolder({
    required this.storageKind,
    required this.location,
    required this.displayPath,
    required this.name,
    this.canonicalPath,
  });

  final LocalBackupStorageKind storageKind;
  final String location;
  final String displayPath;
  final String name;
  final String? canonicalPath;
}

/// 本地备份失败分类（界面据此展示可操作的中文/多语言说明）。
enum LocalBackupFailure {
  /// 路径不合法（为空、相对路径、磁盘根目录、位于应用数据目录或程序目录内）。
  invalidPath,

  /// 该文件夹已被其他备份配置占用（防止两套不同保留策略相互冲突）。
  duplicateFolder,

  /// 权限不足或 SAF 持久化授权已失效。
  permissionDenied,

  /// 目录不存在、存储卡已卸载或外接磁盘已拔出。
  folderNotFound,

  /// 存储空间不足（低于安全余量或写入返回 ENOSPC）。
  storageFull,

  /// 指定的备份文件或媒体包缺失。
  fileNotFound,

  /// 备份文件损坏、载荷无效或哈希校验失败。
  corrupted,

  /// 密码错误。
  wrongPassword,

  /// 备份或恢复期间本机媒体文件被修改。
  mediaChanged,

  /// 当前平台通道不可用。
  platformUnavailable,

  /// 其他本地文件读写错误。
  ioError,
}

class LocalBackupException implements Exception {
  const LocalBackupException(this.failure, [this.detail]);

  final LocalBackupFailure failure;
  final String? detail;

  /// 将底层 [CloudBackupFailure] 映射为本地语义错误分类。
  factory LocalBackupException.fromCloud(CloudBackupException error) {
    final mapped = switch (error.failure) {
      CloudBackupFailure.config => LocalBackupFailure.invalidPath,
      CloudBackupFailure.unauthorized ||
      CloudBackupFailure.sessionExpired ||
      CloudBackupFailure.authorizationDenied ||
      CloudBackupFailure.authorizationExpired =>
        LocalBackupFailure.permissionDenied,
      CloudBackupFailure.notFound => LocalBackupFailure.fileNotFound,
      CloudBackupFailure.storageFull ||
      CloudBackupFailure.fileTooLarge => LocalBackupFailure.storageFull,
      CloudBackupFailure.platformUnavailable ||
      CloudBackupFailure.appKeyMissing =>
        LocalBackupFailure.platformUnavailable,
      CloudBackupFailure.network ||
      CloudBackupFailure.rateLimited ||
      CloudBackupFailure.protocol => LocalBackupFailure.ioError,
    };
    return LocalBackupException(mapped, error.detail);
  }

  @override
  String toString() => detail == null
      ? 'LocalBackupException(${failure.name})'
      : 'LocalBackupException(${failure.name}): $detail';
}

/// 本地备份文件夹的健康检查结果。
@immutable
class LocalBackupFolderHealth {
  const LocalBackupFolderHealth({
    required this.accessible,
    required this.writable,
    this.failure,
    this.availableBytes,
    this.displayPath,
    this.canonicalPath,
    this.refreshedLocation,
  });

  final bool accessible;
  final bool writable;
  final LocalBackupFailure? failure;
  final int? availableBytes;
  final String? displayPath;

  /// 解析符号链接后的真实路径（如 macOS/iOS 书签解析出的路径或桌面真实路径）。
  final String? canonicalPath;

  /// 原生安全作用域书签过期后自动生成的新书签（非空时由服务原地写回持久化）。
  final String? refreshedLocation;

  bool get isHealthy => accessible && writable && failure == null;
}

/// 本地备份文件夹的扫描清单。
@immutable
class LocalBackupListing {
  const LocalBackupListing({
    required this.zips,
    required this.incremental,
    required this.totalBytes,
    this.orphanTempCount = 0,
    this.availableBytes,
  });

  final List<CloudBackupEntry> zips;
  final IncrementalRemoteListing incremental;

  /// 该目录中 Jotsy 备份文件（完整 ZIP + 增量快照/索引/媒体包）合计占用的字节数。
  final int totalBytes;

  /// 残留临时文件（`.jotsy_tmp_*.part`）与无索引孤儿快照的数量。
  final int orphanTempCount;

  /// 目标所在磁盘的可用剩余空间（字节）；无法查询时为 null。
  final int? availableBytes;

  int get backupCount => zips.length + incremental.snapshots.length;
  bool get isEmpty => backupCount == 0;
}

/// 单份备份的完整性校验报告。
@immutable
class LocalBackupVerificationResult {
  const LocalBackupVerificationResult({
    required this.passed,
    required this.isIncremental,
    required this.fileName,
    required this.encrypted,
    required this.totalBytes,
    this.createdAt,
    this.diaryCount = 0,
    this.tagCount = 0,
    this.notebookCount = 0,
    this.todoCount = 0,
    this.anniversaryCount = 0,
    this.templateCount = 0,
    this.mediaCount = 0,
    this.verifiedMediaCount = 0,
    this.missingMediaCount = 0,
    this.corruptedMediaCount = 0,
    this.missingPackNames = const <String>[],
    this.errorMessage,
  });

  final bool passed;
  final bool isIncremental;
  final String fileName;
  final DateTime? createdAt;
  final bool encrypted;
  final int totalBytes;
  final int diaryCount;
  final int tagCount;
  final int notebookCount;
  final int todoCount;
  final int anniversaryCount;
  final int templateCount;
  final int mediaCount;
  final int verifiedMediaCount;
  final int missingMediaCount;
  final int corruptedMediaCount;
  final List<String> missingPackNames;
  final String? errorMessage;
}

/// 手动清理冗余文件的结果。
@immutable
class LocalBackupCleanResult {
  const LocalBackupCleanResult({
    required this.deletedFiles,
    required this.freedBytes,
  });

  final int deletedFiles;
  final int freedBytes;
}

/// 完整 ZIP 备份的结果。
@immutable
class LocalFullZipBackupResult {
  const LocalFullZipBackupResult({
    required this.entry,
    required this.bytes,
    required this.prunedCount,
    this.unchanged = false,
  });

  final CloudBackupEntry? entry;
  final int bytes;
  final int prunedCount;
  final bool unchanged;
}

/// 忙碌遮罩展示的细粒度阶段。
enum LocalBackupPhase {
  checkingFolder,
  scanning,
  packing,
  writing,
  pruning,
  verifying,
  reading,
  restoring,
}
