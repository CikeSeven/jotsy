import 'dart:io';

import 'package:flutter/services.dart';

import 'app_data_location.dart';
import 'app_platform.dart';
import 'cloud_backup_models.dart';
import 'local_backup_folder_gateway.dart';
import 'local_backup_models.dart';
import 'local_backup_policy.dart';

/// 原生持久化目录通道（Android SAF 树 URI、iOS / macOS 安全作用域书签）。
///
/// 通道约定（`com.jotsy.diary/local_backup_folder`）：
/// - 所有大文件读写只传本地临时文件路径，由原生层在后台线程流式复制，绝不经
///   MethodChannel 传递整包字节；
/// - 原生错误码统一归类到 [LocalBackupFailure] / [CloudBackupFailure]；
/// - 当原生返回真实文件系统路径（如 macOS / iOS 书签解析的 `resolvedPath`）时，
///   在选取与写入前同样执行 [validateResolvedLocalBackupPath] 路径安全校验。
class ChannelLocalBackupFolderGateway implements LocalBackupFolderGateway {
  ChannelLocalBackupFolderGateway({
    MethodChannel? channel,
    Directory? Function()? executableDirectory,
  }) : _channel = channel ?? defaultChannel,
       _executableDirectory =
           executableDirectory ??
           AppDataLocationStore.defaultExecutableDirectory;

  static const MethodChannel defaultChannel = MethodChannel(
    'com.jotsy.diary/local_backup_folder',
  );

  final MethodChannel _channel;
  final Directory? Function() _executableDirectory;

  @override
  Future<PickedLocalBackupFolder?> pickFolder({String? dialogTitle}) async {
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>(
        'pickDirectory',
        <String, Object?>{if (dialogTitle != null) 'dialogTitle': dialogTitle},
      );
      if (raw == null) return null;
      final location = raw['uri'] as String? ?? raw['location'] as String?;
      if (location == null || location.trim().isEmpty) return null;
      final displayPath = (raw['displayPath'] as String?)?.trim();
      final resolvedPath = (raw['resolvedPath'] as String?)?.trim();
      final name = (raw['name'] as String?)?.trim();
      final kind =
          LocalBackupStorageKind.fromId(raw['storageKind']) ??
          ((AppPlatform.isIOS || AppPlatform.isMacOS)
              ? LocalBackupStorageKind.appleBookmark
              : LocalBackupStorageKind.androidSafTree);
      final resolvedDisplay = displayPath != null && displayPath.isNotEmpty
          ? displayPath
          : location;
      return PickedLocalBackupFolder(
        storageKind: kind,
        location: location,
        displayPath: resolvedDisplay,
        canonicalPath: resolvedPath != null && resolvedPath.isNotEmpty
            ? resolvedPath
            : null,
        name: name != null && name.isNotEmpty
            ? name
            : defaultLocalBackupFolderName(resolvedDisplay, resolvedDisplay),
      );
    } on MissingPluginException catch (error) {
      throw LocalBackupException(
        LocalBackupFailure.platformUnavailable,
        error.message,
      );
    } on PlatformException catch (error) {
      throw mapLocalChannelPlatformException(error);
    }
  }

  @override
  Future<LocalBackupFolderHealth> checkHealth(
    LocalBackupTarget target, {
    required Future<Directory> Function() dataRoot,
  }) async {
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>(
        'checkDirectory',
        <String, Object?>{'uri': target.location},
      );
      if (raw == null) {
        return LocalBackupFolderHealth(
          accessible: false,
          writable: false,
          failure: LocalBackupFailure.platformUnavailable,
          displayPath: target.displayPath,
        );
      }
      final accessible = raw['accessible'] == true;
      final writable = raw['writable'] == true;
      final errorCode = raw['errorCode'] as String?;
      final available = raw['availableBytes'] is num
          ? (raw['availableBytes'] as num).toInt()
          : null;
      final displayPath = (raw['displayPath'] as String?)?.trim();
      final resolvedPath = (raw['resolvedPath'] as String?)?.trim();
      final refreshedUri = (raw['refreshedUri'] as String?)?.trim();
      final effectiveDisplay = displayPath != null && displayPath.isNotEmpty
          ? displayPath
          : target.displayPath;
      final effectiveCanonical = resolvedPath != null && resolvedPath.isNotEmpty
          ? resolvedPath
          : target.canonicalPath;

      if (accessible && resolvedPath != null && resolvedPath.isNotEmpty) {
        final root = await dataRoot();
        final invalid = validateResolvedLocalBackupPath(
          resolvedPath,
          dataRootPath: root.path,
          executableDirectory: _executableDirectory(),
        );
        if (invalid != null) {
          return LocalBackupFolderHealth(
            accessible: false,
            writable: false,
            failure: invalid,
            displayPath: effectiveDisplay,
            canonicalPath: effectiveCanonical,
          );
        }
      }

      final failure = errorCode != null
          ? mapLocalChannelErrorCode(errorCode)
          : (!accessible
                ? LocalBackupFailure.folderNotFound
                : (!writable ? LocalBackupFailure.permissionDenied : null));
      return LocalBackupFolderHealth(
        accessible: accessible,
        writable: writable,
        failure: failure,
        availableBytes: available,
        displayPath: effectiveDisplay,
        canonicalPath: effectiveCanonical,
        refreshedLocation: refreshedUri != null && refreshedUri.isNotEmpty
            ? refreshedUri
            : null,
      );
    } on MissingPluginException {
      return LocalBackupFolderHealth(
        accessible: false,
        writable: false,
        failure: LocalBackupFailure.platformUnavailable,
        displayPath: target.displayPath,
      );
    } on PlatformException catch (error) {
      final mapped = mapLocalChannelPlatformException(error);
      return LocalBackupFolderHealth(
        accessible: false,
        writable: false,
        failure: mapped.failure,
        displayPath: target.displayPath,
      );
    }
  }

  @override
  Future<(int, int)> cleanStaleTempFiles(
    LocalBackupTarget target, {
    required DateTime now,
  }) async {
    // 原生 SAF / 书签写入遇到异常时会即时删除未完成目标，通常不留 .part 文件；
    // 若仍存在超过宽限期的临时分片则一并清理。
    try {
      final raw = await _channel.invokeListMethod<dynamic>(
        'listFiles',
        <String, Object?>{'uri': target.location, 'includeTemp': true},
      );
      if (raw == null) return (0, 0);
      var deleted = 0;
      var freed = 0;
      for (final item in raw) {
        if (item is! Map) continue;
        final name = item['fileName'] as String?;
        final docUri = item['remoteId'] as String?;
        if (name == null || docUri == null) continue;
        if (!isLocalBackupTempFileName(name)) continue;
        final modMs = item['lastModifiedMs'] is num
            ? (item['lastModifiedMs'] as num).toInt()
            : null;
        if (modMs != null) {
          final modified = DateTime.fromMillisecondsSinceEpoch(modMs);
          if (now.difference(modified) < localBackupTempGrace) continue;
        }
        await _channel.invokeMethod<void>('deleteFile', <String, Object?>{
          'uri': target.location,
          'documentUri': docUri,
        });
        deleted++;
        final size = item['size'] is num ? (item['size'] as num).toInt() : 0;
        if (size > 0) freed += size;
      }
      return (deleted, freed);
    } on Object {
      return (0, 0);
    }
  }

  @override
  Future<void> releaseFolder(LocalBackupTarget target) async {
    try {
      await _channel.invokeMethod<void>('releaseDirectory', <String, Object?>{
        'uri': target.location,
      });
    } on Object {
      // 权限已被系统撤销或平台未实现时忽略。
    }
  }

  @override
  Future<bool> openInFileManager(LocalBackupTarget target) async {
    try {
      return await _channel.invokeMethod<bool>(
            'openDirectory',
            <String, Object?>{'uri': target.location},
          ) ??
          false;
    } on Object {
      return false;
    }
  }

  @override
  Future<int?> queryPathFreeSpace(String directoryPath) async {
    try {
      final raw = await _channel.invokeMethod<dynamic>(
        'getPathFreeSpace',
        <String, Object?>{'path': directoryPath},
      );
      return raw is num ? raw.toInt() : null;
    } on Object {
      return null;
    }
  }

  @override
  CloudBackupRemote openRemote(
    LocalBackupTarget target, {
    required Future<Directory> Function() dataRoot,
  }) => ChannelLocalBackupRemote(
    channel: _channel,
    treeUri: target.location,
    dataRoot: dataRoot,
    executableDirectory: _executableDirectory,
    minFreeSpaceBytes: target.options.minFreeSpaceBytes,
  );
}

/// 通过原生目录通道实现流式 [CloudBackupRemote]。
class ChannelLocalBackupRemote implements CloudBackupRemote {
  ChannelLocalBackupRemote({
    required this.channel,
    required this.treeUri,
    this.dataRoot,
    Directory? Function()? executableDirectory,
    this.minFreeSpaceBytes = LocalBackupOptions.defaultMinFreeSpaceBytes,
  }) : _executableDirectory =
           executableDirectory ??
           AppDataLocationStore.defaultExecutableDirectory;

  final MethodChannel channel;
  final String treeUri;
  final Future<Directory> Function()? dataRoot;
  final Directory? Function() _executableDirectory;
  final int minFreeSpaceBytes;

  Future<void> _ensureSafeResolvedPath(Map<String, dynamic> health) async {
    final resolvedPath = (health['resolvedPath'] as String?)?.trim();
    final rootProvider = dataRoot;
    if (resolvedPath == null || resolvedPath.isEmpty || rootProvider == null) {
      return;
    }
    final root = await rootProvider();
    final invalid = validateResolvedLocalBackupPath(
      resolvedPath,
      dataRootPath: root.path,
      executableDirectory: _executableDirectory(),
    );
    if (invalid != null) {
      throw const CloudBackupException(
        CloudBackupFailure.config,
        'invalid local backup directory',
      );
    }
  }

  @override
  Future<void> prepare() async {
    try {
      final raw = await channel.invokeMapMethod<String, dynamic>(
        'checkDirectory',
        <String, Object?>{'uri': treeUri},
      );
      if (raw == null) {
        throw const CloudBackupException(
          CloudBackupFailure.platformUnavailable,
        );
      }
      final accessible = raw['accessible'] == true;
      final writable = raw['writable'] == true;
      final errorCode = raw['errorCode'] as String?;
      if (!accessible || !writable || errorCode != null) {
        final failure = errorCode != null
            ? _toCloudFailure(mapLocalChannelErrorCode(errorCode))
            : (!accessible
                  ? CloudBackupFailure.notFound
                  : CloudBackupFailure.unauthorized);
        throw CloudBackupException(failure, errorCode ?? treeUri);
      }
      await _ensureSafeResolvedPath(raw);
    } on MissingPluginException catch (error) {
      throw CloudBackupException(
        CloudBackupFailure.platformUnavailable,
        error.message,
      );
    } on PlatformException catch (error) {
      throw _toCloudException(error);
    }
  }

  @override
  Future<List<CloudBackupEntry>> list() async =>
      cloudZipBackupsOf(await listFiles());

  @override
  Future<List<CloudBackupEntry>> listFiles() async {
    try {
      final raw = await channel.invokeListMethod<dynamic>(
        'listFiles',
        <String, Object?>{'uri': treeUri},
      );
      if (raw == null) return const <CloudBackupEntry>[];
      final entries = <CloudBackupEntry>[];
      for (final item in raw) {
        if (item is! Map) continue;
        final fileName = item['fileName'] as String?;
        final remoteId = item['remoteId'] as String?;
        if (fileName == null ||
            fileName.isEmpty ||
            remoteId == null ||
            remoteId.isEmpty) {
          continue;
        }
        if (isLocalBackupTempFileName(fileName)) continue;
        final size = item['size'] is num ? (item['size'] as num).toInt() : null;
        final modMs = item['lastModifiedMs'] is num
            ? (item['lastModifiedMs'] as num).toInt()
            : null;
        final modified = modMs != null && modMs > 0
            ? DateTime.fromMillisecondsSinceEpoch(modMs)
            : null;
        entries.add(
          CloudBackupEntry(
            fileName: fileName,
            remoteId: remoteId,
            size: size,
            createdAt:
                localBackupZipCreatedAtFromFileName(fileName) ??
                cloudBackupCreatedAtFromFileName(fileName) ??
                modified,
            updatedAt: modified,
          ),
        );
      }
      return entries;
    } on MissingPluginException catch (error) {
      throw CloudBackupException(
        CloudBackupFailure.platformUnavailable,
        error.message,
      );
    } on PlatformException catch (error) {
      throw _toCloudException(error);
    }
  }

  @override
  Future<CloudBackupEntry> upload({
    required File file,
    required String fileName,
    CloudBackupProgress? onProgress,
  }) async {
    final total = await file.length();
    onProgress?.call(0, total);
    try {
      // 写入前预检剩余空间，防止写满存储。
      final health = await channel.invokeMapMethod<String, dynamic>(
        'checkDirectory',
        <String, Object?>{'uri': treeUri},
      );
      if (health != null) {
        if (health['accessible'] != true) {
          throw CloudBackupException(
            _toCloudFailure(
              mapLocalChannelErrorCode(health['errorCode'] as String?),
            ),
            treeUri,
          );
        }
        await _ensureSafeResolvedPath(health);
        if (health['writable'] != true) {
          throw CloudBackupException(CloudBackupFailure.unauthorized, treeUri);
        }
        final available = health['availableBytes'] is num
            ? (health['availableBytes'] as num).toInt()
            : null;
        if (!hasEnoughLocalBackupFreeSpace(
          availableBytes: available,
          requiredBytes: total,
          minReserveBytes: minFreeSpaceBytes,
        )) {
          throw CloudBackupException(
            CloudBackupFailure.storageFull,
            'available=$available required=$total',
          );
        }
      }

      // Android SAF 的 FileSystemProvider 对 `application/octet-stream` 会按
      // MimeTypeMap 追加 `.bin` 后缀；非 ZIP 增量文件改用无扩展名映射的自定义
      // MIME 类型以严格保留原始文件名（.snap / .idx / .pack）。
      final mimeType = fileName.toLowerCase().endsWith('.zip')
          ? 'application/zip'
          : 'application/vnd.jotsy.backup';
      final raw = await channel
          .invokeMapMethod<String, dynamic>('writeFile', <String, Object?>{
            'uri': treeUri,
            'sourcePath': file.path,
            'fileName': fileName,
            'mimeType': mimeType,
          });
      if (raw == null) {
        throw const CloudBackupException(CloudBackupFailure.protocol);
      }
      final writtenName = raw['fileName'] as String? ?? fileName;
      final remoteId = raw['remoteId'] as String?;
      if (remoteId == null || remoteId.isEmpty) {
        throw const CloudBackupException(CloudBackupFailure.protocol);
      }
      final size = raw['size'] is num ? (raw['size'] as num).toInt() : total;
      final modMs = raw['lastModifiedMs'] is num
          ? (raw['lastModifiedMs'] as num).toInt()
          : null;
      final modified = modMs != null && modMs > 0
          ? DateTime.fromMillisecondsSinceEpoch(modMs)
          : DateTime.now();
      onProgress?.call(total, total);
      return CloudBackupEntry(
        fileName: writtenName,
        remoteId: remoteId,
        size: size,
        createdAt:
            localBackupZipCreatedAtFromFileName(writtenName) ??
            cloudBackupCreatedAtFromFileName(writtenName) ??
            modified,
        updatedAt: modified,
      );
    } on MissingPluginException catch (error) {
      throw CloudBackupException(
        CloudBackupFailure.platformUnavailable,
        error.message,
      );
    } on PlatformException catch (error) {
      throw _toCloudException(error);
    }
  }

  @override
  Future<void> download({
    required CloudBackupEntry entry,
    required File target,
    CloudBackupProgress? onProgress,
  }) async {
    await target.parent.create(recursive: true);
    onProgress?.call(0, entry.size);
    try {
      await channel.invokeMethod<void>('readFile', <String, Object?>{
        'uri': treeUri,
        'documentUri': entry.remoteId,
        'targetPath': target.path,
      });
      final length = await target.exists() ? await target.length() : 0;
      onProgress?.call(length, entry.size ?? length);
    } on MissingPluginException catch (error) {
      if (await target.exists()) await target.delete();
      throw CloudBackupException(
        CloudBackupFailure.platformUnavailable,
        error.message,
      );
    } on PlatformException catch (error) {
      if (await target.exists()) await target.delete();
      throw _toCloudException(error);
    }
  }

  @override
  Future<void> delete(CloudBackupEntry entry) async {
    try {
      await channel.invokeMethod<void>('deleteFile', <String, Object?>{
        'uri': treeUri,
        'documentUri': entry.remoteId,
      });
    } on MissingPluginException catch (error) {
      throw CloudBackupException(
        CloudBackupFailure.platformUnavailable,
        error.message,
      );
    } on PlatformException catch (error) {
      throw _toCloudException(error);
    }
  }

  @override
  void close() {}

  static CloudBackupException _toCloudException(PlatformException error) {
    final local = mapLocalChannelPlatformException(error);
    return CloudBackupException(_toCloudFailure(local.failure), error.message);
  }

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

LocalBackupFailure mapLocalChannelErrorCode(String? code) => switch (code) {
  'permission_denied' ||
  'permission_revoked' => LocalBackupFailure.permissionDenied,
  'folder_not_found' => LocalBackupFailure.folderNotFound,
  'file_not_found' || 'not_found' => LocalBackupFailure.fileNotFound,
  'storage_full' => LocalBackupFailure.storageFull,
  'invalid_path' ||
  'invalid_uri' ||
  'invalid_name' => LocalBackupFailure.invalidPath,
  'unavailable' ||
  'picker_unavailable' => LocalBackupFailure.platformUnavailable,
  _ => LocalBackupFailure.ioError,
};

LocalBackupException mapLocalChannelPlatformException(
  PlatformException error,
) => LocalBackupException(mapLocalChannelErrorCode(error.code), error.message);
