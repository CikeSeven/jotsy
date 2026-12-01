import 'dart:io';

import 'package:path/path.dart' as p;

import 'cloud_backup_incremental_format.dart';
import 'cloud_backup_incremental_state.dart';
import 'cloud_backup_models.dart';
import 'local_backup_models.dart';

/// 本地备份的纯函数规则：路径安全校验、自动备份到期判定、完整 ZIP 保留清理
/// 规划、临时文件识别与磁盘空间门槛计算。
///
/// 职责边界：不访问文件系统、不读偏好、不取当前时钟，便于单元测试确定性覆盖。

const String localBackupTempPrefix = '.jotsy_tmp_';
const String localBackupTempSuffix = '.part';

/// 临时分片文件（写入中断遗留）超过此宽限期后允许清理。
const Duration localBackupTempGrace = Duration(hours: 1);

/// 自动备份失败后的最小重试间隔。
const Duration localAutoBackupRetryDelay = Duration(hours: 1);

/// 判断是否为本地备份原子写入产生的临时文件。
bool isLocalBackupTempFileName(String fileName) =>
    fileName.startsWith(localBackupTempPrefix) &&
    fileName.endsWith(localBackupTempSuffix);

final RegExp _managedLocalFullZipPattern = RegExp(
  r'^jotsy_backup_(\d{8})_(\d{6})(?:_([2-9]|[1-9]\d+))?\.zip$',
);

/// 从 Jotsy 标准完整备份 ZIP 文件名提取创建时间与同秒冲突序号；
/// 仅匹配首尾严格锚定的 `jotsy_backup_YYYYMMDD_HHMMSS.zip` 与
/// `jotsy_backup_YYYYMMDD_HHMMSS_<N>.zip`（`N >= 2`）且校验日期时间合法，
/// 避免把带前缀的用户文件（如 `project-jotsy_backup_20250101_000000.zip`）
/// 纳入自动轮转或清理。
(DateTime, int)? parseManagedLocalFullZipFileName(String fileName) {
  final match = _managedLocalFullZipPattern.firstMatch(fileName);
  if (match == null) return null;
  final date = match.group(1)!;
  final time = match.group(2)!;
  final suffixRaw = match.group(3);
  final suffix = suffixRaw == null ? 1 : int.tryParse(suffixRaw);
  if (suffix == null || suffix < 1) return null;
  final year = int.tryParse(date.substring(0, 4));
  final month = int.tryParse(date.substring(4, 6));
  final day = int.tryParse(date.substring(6, 8));
  final hour = int.tryParse(time.substring(0, 2));
  final minute = int.tryParse(time.substring(2, 4));
  final second = int.tryParse(time.substring(4, 6));
  if (year == null ||
      month == null ||
      day == null ||
      hour == null ||
      minute == null ||
      second == null) {
    return null;
  }
  if (month < 1 ||
      month > 12 ||
      day < 1 ||
      day > 31 ||
      hour > 23 ||
      minute > 59 ||
      second > 59) {
    return null;
  }
  final parsed = DateTime(year, month, day, hour, minute, second);
  if (parsed.year != year ||
      parsed.month != month ||
      parsed.day != day ||
      parsed.hour != hour ||
      parsed.minute != minute ||
      parsed.second != second) {
    return null;
  }
  return (parsed, suffix);
}

/// 从 Jotsy 标准完整备份文件名（含同秒 `_2` 等冲突序号）解析创建时间；不匹配返回 null。
DateTime? localBackupZipCreatedAtFromFileName(String fileName) =>
    parseManagedLocalFullZipFileName(fileName)?.$1;

/// 判断文件名是否严格匹配 Jotsy 标准完整备份命名（含同秒 `_2` 及以上防冲突序号）。
bool isManagedLocalFullZipFileName(String fileName) =>
    parseManagedLocalFullZipFileName(fileName) != null;

/// 为同秒重名的完整备份 ZIP 生成带序号的新文件名（`suffix >= 2`）。
String localBackupCollisionZipFileName(String baseFileName, int suffix) {
  if (suffix < 2 || !baseFileName.toLowerCase().endsWith('.zip')) {
    return baseFileName;
  }
  final stem = baseFileName.substring(0, baseFileName.length - 4);
  return '${stem}_$suffix.zip';
}

/// 判断是否为 Jotsy 备份文件（用于统计目录占用与过滤杂项文件）。
bool isLocalBackupManagedFileName(String fileName) =>
    isCloudBackupFileName(fileName) ||
    IncrementalFileName.parse(fileName) != null;

/// 统计目录内全部 Jotsy 备份文件（ZIP + 增量快照/索引/媒体包）合计大小。
int localBackupManagedTotalBytes(Iterable<CloudBackupEntry> files) {
  var total = 0;
  for (final file in files) {
    if (!isLocalBackupManagedFileName(file.fileName)) continue;
    final size = file.size;
    if (size != null && size > 0) total += size;
  }
  return total;
}

/// 解析路径链中的符号链接，返回规范化后的真实绝对路径。
///
/// 若完整目标尚不存在，沿祖先向上找到最深的已存在节点并解析其符号链接后再
/// 拼回剩余相对段；遇到无法解析的坏符号链接时返回 null。
String? resolveCanonicalLocalPath(String rawPath) {
  final trimmed = rawPath.trim();
  if (trimmed.isEmpty || !p.isAbsolute(trimmed)) return null;
  var current = p.normalize(trimmed);
  final pending = <String>[];
  while (true) {
    try {
      final type = FileSystemEntity.typeSync(current, followLinks: false);
      if (type != FileSystemEntityType.notFound) {
        final resolved = switch (type) {
          FileSystemEntityType.directory => Directory(
            current,
          ).resolveSymbolicLinksSync(),
          FileSystemEntityType.file => File(current).resolveSymbolicLinksSync(),
          FileSystemEntityType.link => Link(current).resolveSymbolicLinksSync(),
          _ => Directory(current).resolveSymbolicLinksSync(),
        };
        return p.normalize(p.joinAll(<String>[resolved, ...pending.reversed]));
      }
    } on FileSystemException {
      // 坏符号链接（指向不存在的目标）或无法解析时返回 null，交由校验拒绝。
      return null;
    }
    final parent = p.dirname(current);
    if (parent == current) {
      return p.normalize(p.joinAll(<String>[current, ...pending.reversed]));
    }
    pending.add(p.basename(current));
    current = parent;
  }
}

/// 若 [exeNorm] 位于 macOS `.app/Contents/MacOS` 包内，返回整个 `.app` 目录路径，
/// 防止备份落入应用包内被更新覆盖。
String? _macOsAppBundleRoot(String exeNorm) {
  final parts = p.split(exeNorm);
  if (parts.length >= 3 &&
      parts[parts.length - 1] == 'MacOS' &&
      parts[parts.length - 2] == 'Contents' &&
      parts[parts.length - 3].endsWith('.app')) {
    return p.normalize(p.joinAll(parts.sublist(0, parts.length - 2)));
  }
  return null;
}

/// 判断本地路径是否安全可用作备份目录（仅做字符串规范化判定）。
///
/// 拒绝：
/// - 空路径或相对路径；
/// - 磁盘/文件系统根目录（如 `/` 或 `C:\`）；
/// - 与当前应用数据根目录相同或位于其内部（避免备份文件被当作数据或覆盖恢复时误删）；
/// - 位于可执行文件程序目录或 macOS `.app` 应用包内部（避免升级安装覆盖清空备份）。
LocalBackupFailure? validateLocalBackupPath(
  String rawPath, {
  required String dataRootPath,
  Directory? executableDirectory,
}) {
  final trimmed = rawPath.trim();
  if (trimmed.isEmpty || !p.isAbsolute(trimmed)) {
    return LocalBackupFailure.invalidPath;
  }
  final normalized = p.normalize(trimmed);
  if (p.dirname(normalized) == normalized) {
    return LocalBackupFailure.invalidPath;
  }
  final dataRootNorm = p.normalize(dataRootPath);
  if (p.equals(normalized, dataRootNorm) ||
      p.isWithin(dataRootNorm, normalized)) {
    return LocalBackupFailure.invalidPath;
  }
  if (executableDirectory != null) {
    final exeNorm = p.normalize(executableDirectory.path);
    final bundleData = p.normalize(p.join(exeNorm, 'data'));
    if (p.equals(normalized, exeNorm) ||
        p.equals(normalized, bundleData) ||
        p.isWithin(bundleData, normalized)) {
      return LocalBackupFailure.invalidPath;
    }
    final appBundle = _macOsAppBundleRoot(exeNorm);
    if (appBundle != null &&
        (p.equals(normalized, appBundle) ||
            p.isWithin(appBundle, normalized))) {
      return LocalBackupFailure.invalidPath;
    }
    final hasInstallerUninstaller = File(
      p.join(exeNorm, 'unins000.exe'),
    ).existsSync();
    if (hasInstallerUninstaller && p.isWithin(exeNorm, normalized)) {
      return LocalBackupFailure.invalidPath;
    }
  }
  return null;
}

/// 解析符号链接后对真实目标路径、真实数据根目录与真实安装目录执行安全校验。
///
/// 防止选中指向应用数据根目录（或其媒体子目录）或安装目录的符号链接绕过路径校验。
LocalBackupFailure? validateResolvedLocalBackupPath(
  String rawPath, {
  required String dataRootPath,
  Directory? executableDirectory,
}) {
  final rawFailure = validateLocalBackupPath(
    rawPath,
    dataRootPath: dataRootPath,
    executableDirectory: executableDirectory,
  );
  if (rawFailure != null) return rawFailure;

  final canonicalTarget = resolveCanonicalLocalPath(rawPath);
  if (canonicalTarget == null) return LocalBackupFailure.invalidPath;
  final canonicalDataRoot =
      resolveCanonicalLocalPath(dataRootPath) ?? p.normalize(dataRootPath);
  final canonicalExePath = executableDirectory == null
      ? null
      : (resolveCanonicalLocalPath(executableDirectory.path) ??
            p.normalize(executableDirectory.path));
  return validateLocalBackupPath(
    canonicalTarget,
    dataRootPath: canonicalDataRoot,
    executableDirectory: canonicalExePath == null
        ? null
        : Directory(canonicalExePath),
  );
}

/// 判断目标磁盘是否有足够剩余空间完成写入并保留安全余量。
///
/// [availableBytes] 为 null（平台未提供剩余空间查询）时返回 true，由实际写入
/// 阶段的 ENOSPC 兜底。
bool hasEnoughLocalBackupFreeSpace({
  required int? availableBytes,
  required int requiredBytes,
  int minReserveBytes = LocalBackupOptions.defaultMinFreeSpaceBytes,
}) {
  if (availableBytes == null) return true;
  final needed = (requiredBytes < 0 ? 0 : requiredBytes) + minReserveBytes;
  return availableBytes >= needed;
}

/// 某个本地备份位置现在是否该执行自动备份（纯函数）：
/// - 增量模式：要求本机已初始化增量链（避免静默新建冲突链或无密码备份）；
/// - 完整 ZIP 模式：打开开关即可按周期自动运行；
/// - 失败后退避 [localAutoBackupRetryDelay]；
/// - 距上次成功（含“无变化”）已满 [LocalAutoBackupInterval.duration]。
bool isLocalAutoBackupDue({
  required LocalBackupOptions options,
  required CloudBackupTargetState state,
  required DateTime now,
}) {
  if (!options.autoBackup) return false;
  if (options.mode == LocalBackupMode.incremental &&
      !state.canAutoBackup(options.toCloudOptions())) {
    return false;
  }
  final failedAt = state.lastFailureAt;
  if (failedAt != null &&
      now.difference(failedAt) < localAutoBackupRetryDelay) {
    return false;
  }
  final last = state.lastSuccessAt;
  if (last == null) return true;
  return now.difference(last) >= options.autoInterval.duration;
}

/// 规划需要清理的旧完整备份 ZIP（纯函数）。
///
/// 安全约束：
/// - 仅纳入符合 Jotsy 标准命名（`jotsy_backup_YYYYMMDD_HHMMSS.zip`）的文件，
///   用户手动放进该目录的其他 `.zip` 文件一律不动；
/// - [keep] <= 0 时全部保留；
/// - [protectFileName] 始终保留，防止误删本次刚写入的备份。
List<CloudBackupEntry> planLocalFullZipPrune({
  required Iterable<CloudBackupEntry> zips,
  required int keep,
  String? protectFileName,
}) {
  if (keep <= 0) return const <CloudBackupEntry>[];
  final parsed = <(CloudBackupEntry, DateTime, int)>[];
  for (final entry in zips) {
    final info = parseManagedLocalFullZipFileName(entry.fileName);
    if (info != null) {
      parsed.add((entry, info.$1, info.$2));
    }
  }
  if (parsed.length <= keep) return const <CloudBackupEntry>[];
  // 新的在前；同秒生成的恢复点按冲突序号倒序（_10 > _2 > 无后缀）。
  parsed.sort((a, b) {
    final byTime = b.$2.compareTo(a.$2);
    if (byTime != 0) return byTime;
    final bySuffix = b.$3.compareTo(a.$3);
    return bySuffix != 0 ? bySuffix : b.$1.fileName.compareTo(a.$1.fileName);
  });
  final managed = <CloudBackupEntry>[for (final item in parsed) item.$1];

  final deletions = <CloudBackupEntry>[];
  var retained = 0;
  for (final entry in managed) {
    if (entry.fileName == protectFileName) {
      retained++;
      continue;
    }
    if (retained < keep) {
      retained++;
      continue;
    }
    deletions.add(entry);
  }
  return deletions;
}

/// 从文件名安全提取无扩展/可读位置名（兜底名称）。
String defaultLocalBackupFolderName(String displayPath, String fallback) {
  final trimmed = displayPath.trim();
  if (trimmed.isEmpty) return fallback;
  final normalized = trimmed.replaceAll('\\', '/');
  final segments = normalized
      .split('/')
      .map((s) => s.trim())
      .where((s) => s.isNotEmpty)
      .toList(growable: false);
  if (segments.isEmpty) return fallback;
  return segments.last;
}
