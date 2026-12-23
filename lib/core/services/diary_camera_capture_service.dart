import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'diary_media_storage_service.dart';

/// 经 Android / iOS 原生通道调用系统相机，不写入系统相册。
///
/// - 成功只返回 `getTemporaryDirectory()/diary_camera/<批次>/` 中的一份文件
///   （iOS 是 `Library/Caches`，不是 `tmp`）。调用方经
///   [DiaryMediaStorageService.importFile] 入库，在 finally 中经
///   [DiaryMediaStorageService.discardPickerCopy] 清理暂存。
/// - 取消返回 null；原生在授权、拍摄、写盘和退场期间拒绝并发（`already_active`）。
/// - 无相机返回 `camera_unavailable`，读写失败返回 `capture_failed`。权限拒绝
///   沿用 `camera_permission_denied`，iOS 的 `details.permission` 区分
///   `camera` 和仅录像需要的 `microphone`。
class DiaryCameraCaptureService {
  const DiaryCameraCaptureService._();

  static const MethodChannel _channel = MethodChannel(
    'com.jotsy.diary/camera_capture',
  );

  static Future<List<PlatformFile>?> capture(DiaryMediaKind kind) async {
    // 不让附件或音频在 release 下误进入拍照授权流程。
    if (kind != DiaryMediaKind.image && kind != DiaryMediaKind.video) {
      throw PlatformException(code: 'invalid_kind');
    }
    final Object? files;
    try {
      files = await _channel.invokeMethod<Object?>('capture', {
        'kind': kind.name,
      });
    } on MissingPluginException {
      throw PlatformException(code: 'camera_unavailable');
    }
    if (files == null) return null;
    try {
      final root = p.join((await getTemporaryDirectory()).path, 'diary_camera');
      for (final file in files is List ? files : [files]) {
        if (file case {'path': String path}) {
          if (!await _isCameraCopy(root, path)) continue;
          if (file case {'name': String name, 'size': int size}
              when files is List &&
                  files.length == 1 &&
                  name == p.basename(path) &&
                  size > 0) {
            final stat = await FileStat.stat(path);
            if (stat.type == FileSystemEntityType.file && stat.size == size) {
              return [PlatformFile(name: name, path: path, size: size)];
            }
          }
          await DiaryMediaStorageService.discardPickerCopy(path);
        }
      }
    } on Exception {
      // 缓存目录不可用时不能确认文件归属，留给启动回收，不按通道提供的路径删除。
    }
    throw PlatformException(code: 'capture_failed');
  }

  /// 通用选择器清理器也接受其他缓存目录；相机只接管自己批次内的普通文件，
  /// 不跟随指向相册原件或其他目录的链接。
  static Future<bool> _isCameraCopy(String root, String path) async {
    final batch = p.dirname(path);
    if (path.contains('\x00') ||
        path.trim() != path ||
        p.normalize(path) != path ||
        !p.isAbsolute(path) ||
        !p.equals(p.dirname(batch), root)) {
      return false;
    }
    for (final directory in [root, batch]) {
      if (await FileSystemEntity.type(directory, followLinks: false) !=
          FileSystemEntityType.directory) {
        return false;
      }
    }
    final type = await FileSystemEntity.type(path, followLinks: false);
    return type == FileSystemEntityType.file ||
        type == FileSystemEntityType.notFound;
  }
}
