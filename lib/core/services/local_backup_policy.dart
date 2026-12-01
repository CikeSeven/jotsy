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

/// 判断本地路径是否安全可用作备份目录。
///
/// 拒绝：
/// - 空路径或相对路径；
/// - 磁盘/文件系统根目录（如 `/` 或 `C:\`）；
/// - 与当前应用数据根目录相同或位于其内部（避免备份文件被当作数据或覆盖恢复时误删）；
/// - 位于可执行文件程序目录内部（避免升级安装覆盖清空备份）。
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
    final hasInstallerUninstaller = File(
      p.join(exeNorm, 'unins000.exe'),
    ).existsSync();
    if (hasInstallerUninstaller && p.isWithin(exeNorm, normalized)) {
      return LocalBackupFailure.invalidPath;
    }
  }
  return null;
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
  final managed = sortCloudBackups(
    zips.where(
      (entry) => cloudBackupCreatedAtFromFileName(entry.fileName) != null,
    ),
  );
  if (managed.length <= keep) return const <CloudBackupEntry>[];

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
