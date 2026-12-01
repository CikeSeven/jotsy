import 'dart:io';

import 'app_platform.dart';
import 'cloud_backup_models.dart';
import 'local_backup_channel_folder.dart';
import 'local_backup_dart_folder.dart';
import 'local_backup_models.dart';

/// 跨平台本地备份文件夹网关：统一封装桌面直接文件系统与移动端原生持久化目录
/// （Android SAF 树 URI、iOS 安全作用域书签）。
///
/// 职责边界：
/// - 屏蔽不同平台目录授权、剩余空间查询与流式读写差异；
/// - 绝不把完整备份字节读入内存或跨 MethodChannel 传递，全部经本地文件流读写；
/// - 上层 [LocalBackupService] 与增量引擎仅通过此接口及 [CloudBackupRemote] 协作。
abstract interface class LocalBackupFolderGateway {
  /// 调起系统文件夹选择器；用户取消返回 null。
  Future<PickedLocalBackupFolder?> pickFolder({String? dialogTitle});

  /// 检查目标文件夹是否仍存在、授权是否有效、是否可写以及可用剩余空间。
  Future<LocalBackupFolderHealth> checkHealth(
    LocalBackupTarget target, {
    required Future<Directory> Function() dataRoot,
  });

  /// 清理目录中超出宽限期的原子写入残留临时文件（`.jotsy_tmp_*.part`）。
  /// 返回 `(deletedFiles, freedBytes)`。
  Future<(int, int)> cleanStaleTempFiles(
    LocalBackupTarget target, {
    required DateTime now,
  });

  /// 移除位置时释放原生持久化目录权限（如 Android SAF 树授权）；不再引用时调用。
  Future<void> releaseFolder(LocalBackupTarget target);

  /// 在系统文件管理器中打开目标文件夹；平台不支持或失败返回 false。
  Future<bool> openInFileManager(LocalBackupTarget target);

  /// 查询指定本地路径（如应用临时目录）所在卷的可用剩余空间（字节）；无法查询时为 null。
  Future<int?> queryPathFreeSpace(String directoryPath);

  /// 打开与该文件夹绑定的流式 [CloudBackupRemote] 实例；调用方用完须 [close]。
  CloudBackupRemote openRemote(
    LocalBackupTarget target, {
    required Future<Directory> Function() dataRoot,
  });
}

/// 生产默认网关：按平台与目标存储类型分派到桌面 Dart FS 实现或原生通道实现。
class DefaultLocalBackupFolderGateway implements LocalBackupFolderGateway {
  DefaultLocalBackupFolderGateway({
    DartLocalBackupFolderGateway? dartGateway,
    ChannelLocalBackupFolderGateway? channelGateway,
  }) : _dart = dartGateway ?? DartLocalBackupFolderGateway(),
       _channel = channelGateway ?? ChannelLocalBackupFolderGateway();

  final DartLocalBackupFolderGateway _dart;
  final ChannelLocalBackupFolderGateway _channel;

  LocalBackupFolderGateway _forTarget(LocalBackupTarget target) =>
      switch (target.storageKind) {
        LocalBackupStorageKind.directoryPath => _dart,
        LocalBackupStorageKind.androidSafTree ||
        LocalBackupStorageKind.appleBookmark => _channel,
      };

  @override
  Future<PickedLocalBackupFolder?> pickFolder({String? dialogTitle}) =>
      AppPlatform.usesNativeLocalBackupFolder
      ? _channel.pickFolder(dialogTitle: dialogTitle)
      : _dart.pickFolder(dialogTitle: dialogTitle);

  @override
  Future<LocalBackupFolderHealth> checkHealth(
    LocalBackupTarget target, {
    required Future<Directory> Function() dataRoot,
  }) => _forTarget(target).checkHealth(target, dataRoot: dataRoot);

  @override
  Future<(int, int)> cleanStaleTempFiles(
    LocalBackupTarget target, {
    required DateTime now,
  }) => _forTarget(target).cleanStaleTempFiles(target, now: now);

  @override
  Future<void> releaseFolder(LocalBackupTarget target) =>
      _forTarget(target).releaseFolder(target);

  @override
  Future<bool> openInFileManager(LocalBackupTarget target) =>
      _forTarget(target).openInFileManager(target);

  @override
  Future<int?> queryPathFreeSpace(String directoryPath) =>
      AppPlatform.usesNativeLocalBackupFolder
      ? _channel.queryPathFreeSpace(directoryPath)
      : _dart.queryPathFreeSpace(directoryPath);

  @override
  CloudBackupRemote openRemote(
    LocalBackupTarget target, {
    required Future<Directory> Function() dataRoot,
  }) => _forTarget(target).openRemote(target, dataRoot: dataRoot);
}
