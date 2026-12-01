import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as p;
import 'package:url_launcher/url_launcher.dart';

import 'app_data_location.dart';
import 'cloud_backup_models.dart';
import 'local_backup_folder_gateway.dart';
import 'local_backup_free_space.dart';
import 'local_backup_models.dart';
import 'local_backup_policy.dart';

export 'local_backup_free_space.dart' show defaultDesktopFreeSpaceBytes;

/// 查询某目录所在磁盘可用剩余空间（字节）；无法查询时返回 null。
typedef LocalFreeSpaceProvider = Future<int?> Function(String directoryPath);

/// 选择本地文件夹的函数签名（测试可注入）。
typedef LocalDirectoryPicker = Future<String?> Function({String? dialogTitle});

/// 打开本地文件夹的函数签名（测试可注入）。
typedef LocalFolderOpener = Future<bool> Function(String directoryPath);

/// 桌面端直接文件系统实现的本地备份目录网关。
///
/// 特性：
/// - 写盘一律流式写入 `.jotsy_tmp_<随机>.part` 并原子 `rename` 到最终文件名，
///   写到一半断电或磁盘满不会留下半成品备份；
/// - 每次检查与写入前复核路径安全（禁止落入应用数据根目录或安装目录内）；
/// - 支持查询磁盘剩余空间，写入前按安全余量预检，防止自动备份写满磁盘。
class DartLocalBackupFolderGateway implements LocalBackupFolderGateway {
  DartLocalBackupFolderGateway({
    LocalDirectoryPicker? directoryPicker,
    LocalFolderOpener? folderOpener,
    LocalFreeSpaceProvider? freeSpaceProvider,
    Directory? Function()? executableDirectory,
  }) : _directoryPicker =
           directoryPicker ??
           (({String? dialogTitle}) =>
               FilePicker.platform.getDirectoryPath(dialogTitle: dialogTitle)),
       _folderOpener = folderOpener ?? _defaultOpenFolder,
       _freeSpaceProvider = freeSpaceProvider ?? defaultDesktopFreeSpaceBytes,
       _executableDirectory =
           executableDirectory ??
           AppDataLocationStore.defaultExecutableDirectory;

  final LocalDirectoryPicker _directoryPicker;
  final LocalFolderOpener _folderOpener;
  final LocalFreeSpaceProvider _freeSpaceProvider;
  final Directory? Function() _executableDirectory;

  @override
  Future<PickedLocalBackupFolder?> pickFolder({String? dialogTitle}) async {
    final picked = await _directoryPicker(dialogTitle: dialogTitle);
    if (picked == null || picked.trim().isEmpty) return null;
    final normalized = p.normalize(picked.trim());
    final canonical = resolveCanonicalLocalPath(normalized);
    return PickedLocalBackupFolder(
      storageKind: LocalBackupStorageKind.directoryPath,
      location: normalized,
      displayPath: normalized,
      canonicalPath: canonical,
      name: defaultLocalBackupFolderName(normalized, normalized),
    );
  }

  @override
  Future<LocalBackupFolderHealth> checkHealth(
    LocalBackupTarget target, {
    required Future<Directory> Function() dataRoot,
  }) async {
    final root = await dataRoot();
    final invalid = validateResolvedLocalBackupPath(
      target.location,
      dataRootPath: root.path,
      executableDirectory: _executableDirectory(),
    );
    if (invalid != null) {
      return LocalBackupFolderHealth(
        accessible: false,
        writable: false,
        failure: invalid,
        displayPath: target.displayPath,
      );
    }
    final canonical = resolveCanonicalLocalPath(target.location);
    final dir = Directory(canonical ?? p.normalize(target.location));
    if (!await dir.exists()) {
      return LocalBackupFolderHealth(
        accessible: false,
        writable: false,
        failure: LocalBackupFailure.folderNotFound,
        displayPath: p.normalize(target.location),
      );
    }
    final writable = await _probeWritable(dir);
    final available = await _freeSpaceProvider(dir.path);
    return LocalBackupFolderHealth(
      accessible: true,
      writable: writable,
      failure: writable ? null : LocalBackupFailure.permissionDenied,
      availableBytes: available,
      displayPath: p.normalize(target.location),
      canonicalPath: canonical,
    );
  }

  @override
  Future<(int, int)> cleanStaleTempFiles(
    LocalBackupTarget target, {
    required DateTime now,
  }) async {
    final dir = Directory(p.normalize(target.location));
    if (!await dir.exists()) return (0, 0);
    var deleted = 0;
    var freed = 0;
    try {
      await for (final entity in dir.list(
        recursive: false,
        followLinks: false,
      )) {
        if (entity is! File) continue;
        final name = p.basename(entity.path);
        if (!isLocalBackupTempFileName(name)) continue;
        final stat = await entity.stat();
        if (stat.type != FileSystemEntityType.file) continue;
        if (now.difference(stat.modified) < localBackupTempGrace) continue;
        await entity.delete();
        deleted++;
        if (stat.size > 0) freed += stat.size;
      }
    } on FileSystemException {
      // 残留临时文件清理失败不阻断正常流程。
    }
    return (deleted, freed);
  }

  @override
  Future<void> releaseFolder(LocalBackupTarget target) async {
    // 桌面普通目录无需释放操作系统持久化 URI 权限。
  }

  @override
  Future<bool> openInFileManager(LocalBackupTarget target) async {
    final dir = Directory(p.normalize(target.location));
    if (!await dir.exists()) return false;
    return _folderOpener(dir.path);
  }

  @override
  Future<int?> queryPathFreeSpace(String directoryPath) =>
      _freeSpaceProvider(directoryPath);

  @override
  CloudBackupRemote openRemote(
    LocalBackupTarget target, {
    required Future<Directory> Function() dataRoot,
  }) => DartLocalBackupRemote(
    directoryPath: p.normalize(target.location),
    dataRoot: dataRoot,
    executableDirectory: _executableDirectory,
    freeSpaceProvider: _freeSpaceProvider,
    minFreeSpaceBytes: target.options.minFreeSpaceBytes,
  );

  static Future<bool> _defaultOpenFolder(String path) =>
      launchUrl(Uri.directory(path), mode: LaunchMode.externalApplication);

  static Future<bool> _probeWritable(Directory dir) async {
    final probe = File(
      p.join(
        dir.path,
        '$localBackupTempPrefix'
        'probe_${DateTime.now().microsecondsSinceEpoch}$localBackupTempSuffix',
      ),
    );
    try {
      await probe.writeAsString('ok', flush: true);
      await probe.delete();
      return true;
    } on FileSystemException {
      return false;
    }
  }
}

/// 绑定到某个桌面本地目录的流式 [CloudBackupRemote] 实现。
class DartLocalBackupRemote implements CloudBackupRemote {
  DartLocalBackupRemote({
    required this.directoryPath,
    required this.dataRoot,
    Directory? Function()? executableDirectory,
    LocalFreeSpaceProvider? freeSpaceProvider,
    this.minFreeSpaceBytes = LocalBackupOptions.defaultMinFreeSpaceBytes,
  }) : _executableDirectory =
           executableDirectory ??
           AppDataLocationStore.defaultExecutableDirectory,
       _freeSpaceProvider = freeSpaceProvider ?? defaultDesktopFreeSpaceBytes;

  final String directoryPath;
  final Future<Directory> Function() dataRoot;
  final Directory? Function() _executableDirectory;
  final LocalFreeSpaceProvider _freeSpaceProvider;
  final int minFreeSpaceBytes;
  final Random _random = Random.secure();

  Future<Directory> _validatedDirectory({required bool requireWritable}) async {
    final root = await dataRoot();
    final invalid = validateResolvedLocalBackupPath(
      directoryPath,
      dataRootPath: root.path,
      executableDirectory: _executableDirectory(),
    );
    if (invalid != null) {
      throw const CloudBackupException(
        CloudBackupFailure.config,
        'invalid local backup directory',
      );
    }
    final canonical = resolveCanonicalLocalPath(directoryPath);
    if (canonical == null) {
      throw const CloudBackupException(
        CloudBackupFailure.config,
        'invalid local backup directory',
      );
    }
    final dir = Directory(canonical);
    if (!await dir.exists()) {
      throw CloudBackupException(CloudBackupFailure.notFound, directoryPath);
    }
    if (requireWritable) {
      final ok = await DartLocalBackupFolderGateway._probeWritable(dir);
      if (!ok) {
        throw CloudBackupException(
          CloudBackupFailure.unauthorized,
          directoryPath,
        );
      }
    }
    return dir;
  }

  @override
  Future<void> prepare() async {
    await _validatedDirectory(requireWritable: true);
  }

  @override
  Future<List<CloudBackupEntry>> list() async =>
      cloudZipBackupsOf(await listFiles());

  @override
  Future<List<CloudBackupEntry>> listFiles() async {
    final dir = await _validatedDirectory(requireWritable: false);
    final entries = <CloudBackupEntry>[];
    try {
      await for (final entity in dir.list(
        recursive: false,
        followLinks: false,
      )) {
        if (entity is! File) continue;
        final name = p.basename(entity.path);
        if (isLocalBackupTempFileName(name)) continue;
        final lower = name.toLowerCase();
        if (lower == '.ds_store' ||
            lower == 'desktop.ini' ||
            lower == 'thumbs.db') {
          continue;
        }
        final stat = await entity.stat();
        if (stat.type != FileSystemEntityType.file) continue;
        entries.add(
          CloudBackupEntry(
            fileName: name,
            remoteId: entity.path,
            size: stat.size,
            createdAt:
                localBackupZipCreatedAtFromFileName(name) ??
                cloudBackupCreatedAtFromFileName(name) ??
                stat.modified,
            updatedAt: stat.modified,
          ),
        );
      }
    } on FileSystemException catch (error) {
      throw _mapFileSystemException(error);
    }
    return entries;
  }

  @override
  Future<CloudBackupEntry> upload({
    required File file,
    required String fileName,
    CloudBackupProgress? onProgress,
  }) async {
    final safeName = _requireSafeFileName(fileName);
    final dir = await _validatedDirectory(requireWritable: false);
    final total = await file.length();
    final available = await _freeSpaceProvider(dir.path);
    if (!hasEnoughLocalBackupFreeSpace(
      availableBytes: available,
      requiredBytes: total,
      minReserveBytes: minFreeSpaceBytes,
    )) {
      throw CloudBackupException(
        CloudBackupFailure.storageFull,
        'available=$available required=$total reserve=$minFreeSpaceBytes',
      );
    }

    final tempName =
        '$localBackupTempPrefix${_randomHex(8)}$localBackupTempSuffix';
    final tempFile = File(_childPath(dir, tempName));
    try {
      await _streamCopy(
        source: file,
        target: tempFile,
        total: total,
        onProgress: onProgress,
      );
      final (finalName, finalPath) = isManagedLocalFullZipFileName(safeName)
          ? await _commitNonOverwritingZip(dir, tempFile, safeName)
          : await _commitDirect(dir, tempFile, safeName);
      final stat = await File(finalPath).stat();
      return CloudBackupEntry(
        fileName: finalName,
        remoteId: finalPath,
        size: stat.size,
        createdAt:
            localBackupZipCreatedAtFromFileName(finalName) ??
            cloudBackupCreatedAtFromFileName(finalName) ??
            stat.modified,
        updatedAt: stat.modified,
      );
    } on FileSystemException catch (error) {
      await _deleteQuietly(tempFile);
      throw _mapFileSystemException(error);
    } catch (_) {
      await _deleteQuietly(tempFile);
      rethrow;
    }
  }

  Future<(String, String)> _commitDirect(
    Directory dir,
    File tempFile,
    String safeName,
  ) async {
    final finalPath = _childPath(dir, safeName);
    await tempFile.rename(finalPath);
    return (safeName, finalPath);
  }

  /// 以不覆盖既有备份的方式提交完整 ZIP：利用 `create(exclusive: true)`（内核
  /// `O_CREAT | O_EXCL` / `CREATE_NEW`）原子占坑，遇到同秒重名依次尝试
  /// `_2.zip`、`_3.zip`，同时保留两个恢复点且绝不覆盖旧备份。
  Future<(String, String)> _commitNonOverwritingZip(
    Directory dir,
    File tempFile,
    String baseName,
  ) async {
    for (var suffix = 1; suffix <= 9999; suffix++) {
      final candidateName = suffix == 1
          ? baseName
          : localBackupCollisionZipFileName(baseName, suffix);
      final candidatePath = _childPath(dir, candidateName);
      final placeholder = File(candidatePath);
      try {
        await placeholder.create(exclusive: true);
      } on FileSystemException catch (error) {
        if (_isAlreadyExistsError(error)) {
          continue;
        }
        rethrow;
      }
      try {
        await tempFile.rename(candidatePath);
        return (candidateName, candidatePath);
      } catch (_) {
        // 仅清理本次刚刚原子创建的 0 字节占位，不触碰任何既有文件。
        await _deleteQuietly(placeholder);
        rethrow;
      }
    }
    throw CloudBackupException(
      CloudBackupFailure.protocol,
      'too many backup name collisions for $baseName',
    );
  }

  static bool _isAlreadyExistsError(FileSystemException error) {
    if (error is PathExistsException) return true;
    final code = error.osError?.errorCode;
    // EEXIST (17 POSIX), ERROR_FILE_EXISTS (80 Windows), ERROR_ALREADY_EXISTS (183 Windows)
    return code == 17 || code == 80 || code == 183;
  }

  @override
  Future<void> download({
    required CloudBackupEntry entry,
    required File target,
    CloudBackupProgress? onProgress,
  }) async {
    final dir = await _validatedDirectory(requireWritable: false);
    final safeName = _requireSafeFileName(entry.fileName);
    final source = File(_childPath(dir, safeName));
    if (!await source.exists()) {
      throw CloudBackupException(CloudBackupFailure.notFound, safeName);
    }
    try {
      final total = await source.length();
      await target.parent.create(recursive: true);
      await _streamCopy(
        source: source,
        target: target,
        total: total,
        onProgress: onProgress,
      );
    } on FileSystemException catch (error) {
      await _deleteQuietly(target);
      throw _mapFileSystemException(error);
    } catch (_) {
      await _deleteQuietly(target);
      rethrow;
    }
  }

  @override
  Future<void> delete(CloudBackupEntry entry) async {
    final dir = await _validatedDirectory(requireWritable: false);
    final safeName = _requireSafeFileName(entry.fileName);
    final file = File(_childPath(dir, safeName));
    try {
      if (await file.exists()) {
        await file.delete();
      }
    } on FileSystemException catch (error) {
      throw _mapFileSystemException(error);
    }
  }

  @override
  void close() {}

  static const int _copyBufferBytes = 256 * 1024;

  /// 定长块流式复制：每块 `writeFrom` 等待底层写入完成，使读取严格受目标磁盘
  /// 写入速度背压约束（防止备份大 ZIP 到慢速 U 盘时内存堆积与进度虚高）。
  static Future<void> _streamCopy({
    required File source,
    required File target,
    required int total,
    CloudBackupProgress? onProgress,
  }) async {
    final reader = await source.open(mode: FileMode.read);
    RandomAccessFile? writer;
    var transferred = 0;
    try {
      writer = await target.open(mode: FileMode.writeOnly);
      final buffer = Uint8List(_copyBufferBytes);
      while (true) {
        final read = await reader.readInto(buffer);
        if (read <= 0) break;
        await writer.writeFrom(buffer, 0, read);
        transferred += read;
        onProgress?.call(transferred, total);
      }
      await writer.flush();
    } finally {
      await writer?.close();
      await reader.close();
    }
  }

  String _childPath(Directory dir, String safeName) {
    final targetPath = p.normalize(p.join(dir.path, safeName));
    if (!p.isWithin(p.normalize(dir.path), targetPath)) {
      throw CloudBackupException(CloudBackupFailure.config, safeName);
    }
    return targetPath;
  }

  static String _requireSafeFileName(String fileName) {
    if (fileName.isEmpty ||
        fileName == '.' ||
        fileName == '..' ||
        fileName.contains('/') ||
        fileName.contains('\\') ||
        fileName.contains('\u0000')) {
      throw CloudBackupException(CloudBackupFailure.config, fileName);
    }
    return fileName;
  }

  String _randomHex(int bytes) => List<String>.generate(
    bytes,
    (_) => _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();

  static Future<void> _deleteQuietly(File file) async {
    try {
      if (await file.exists()) await file.delete();
    } on FileSystemException {
      // 忽略清理临时文件失败。
    }
  }

  static CloudBackupException _mapFileSystemException(
    FileSystemException error,
  ) {
    final code = error.osError?.errorCode;
    final message = error.message.toLowerCase();
    // ENOSPC (28 POSIX / 112 Windows)
    if (code == 28 || code == 112 || message.contains('no space')) {
      return CloudBackupException(
        CloudBackupFailure.storageFull,
        error.message,
      );
    }
    // EACCES (13), EPERM (1), EROFS (30), ERROR_ACCESS_DENIED (5)
    if (code == 13 ||
        code == 1 ||
        code == 30 ||
        code == 5 ||
        message.contains('permission denied')) {
      return CloudBackupException(
        CloudBackupFailure.unauthorized,
        error.message,
      );
    }
    // ENOENT (2), ERROR_PATH_NOT_FOUND (3)
    if (code == 2 || code == 3) {
      return CloudBackupException(CloudBackupFailure.notFound, error.message);
    }
    return CloudBackupException(CloudBackupFailure.protocol, error.message);
  }
}
