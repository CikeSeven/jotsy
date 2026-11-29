import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/widgets.dart';
import 'package:node_diary/core/services/day_photo_library.dart';
import 'package:path/path.dart' as p;

/// 1×1 透明 PNG：缩略图占位，解码不依赖平台插件。
final Uint8List kTinyPng = Uint8List.fromList(const <int>[
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, //
  0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
  0x0D, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49,
  0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
]);

/// 与 [kTinyPng] 画面相同、字节不同的 PNG（IEND 之后追加 [tag]，解码器忽略）。
/// 代表“不同的照片”：内容逐字节相同的导入会共用一份托管文件。
Uint8List distinctTinyPng(String tag) =>
    Uint8List.fromList(<int>[...kTinyPng, ...tag.codeUnits]);

/// [DayPhotoLibrary] 的测试替身：按日期返回预设照片，记录每次调用。
class FakeDayPhotoLibrary implements DayPhotoLibrary {
  FakeDayPhotoLibrary({
    this.access = DayPhotoAccess.granted,
    this.accessAfterRequest = DayPhotoAccess.granted,
    this.isSupported = true,
    Map<DateTime, List<DayPhoto>>? photosByDay,
  }) : photosByDay = photosByDay ?? <DateTime, List<DayPhoto>>{};

  DayPhotoAccess access;
  DayPhotoAccess accessAfterRequest;
  @override
  final bool isSupported;
  final Map<DateTime, List<DayPhoto>> photosByDay;

  /// 照片 id → 原图文件；没有登记的照片 [fileOf] 返回 null（模拟已被删除）。
  final Map<String, File> files = <String, File>{};

  /// 非空时 [photosOn] 等待对应日期的 Completer，用于测试过期结果被丢弃。
  final Map<DateTime, Completer<List<DayPhoto>>> pendingQueries =
      <DateTime, Completer<List<DayPhoto>>>{};

  /// 视频 id → 播放地址；没有登记的视频 [videoSourceOf] 返回 null。
  final Map<String, String> videoSources = <String, String>{};

  /// 实况照片 id → 实况视频地址；没有登记的 [livePhotoVideoSourceOf] 返回 null。
  final Map<String, String> livePhotoVideoSources = <String, String>{};

  /// 记录调用过只读探测 [isLivePhotoOf] 的照片 id。
  final List<String> probedLivePhotoIds = <String>[];

  /// 记录调用过视频提取 [livePhotoVideoSourceOf] 的照片 id。
  final List<String> requestedLiveVideoIds = <String>[];

  Object? queryError;
  final List<DateTime> queriedDays = <DateTime>[];

  /// 每次 [photosOn] 是否带上视频（与 [queriedDays] 一一对应）。
  final List<bool> queriedWithVideos = <bool>[];
  final List<int> previewExtents = <int>[];
  int checkCount = 0;
  int requestCount = 0;
  int openSettingsCount = 0;
  int manageLimitedCount = 0;
  int releaseCount = 0;

  @override
  Future<DayPhotoAccess> checkAccess() async {
    checkCount++;
    return access;
  }

  @override
  Future<DayPhotoAccess> requestAccess() async {
    requestCount++;
    access = accessAfterRequest;
    return access;
  }

  @override
  Future<void> openSettings() async => openSettingsCount++;

  @override
  Future<void> manageLimitedSelection() async => manageLimitedCount++;

  /// 与真实相册一样：不带视频时只返回图片。
  @override
  Future<List<DayPhoto>> photosOn(
    DateTime day, {
    bool includeVideos = true,
  }) async {
    queriedDays.add(day);
    queriedWithVideos.add(includeVideos);
    final error = queryError;
    if (error != null) throw error;
    final pending = pendingQueries[day];
    final photos = pending != null
        ? await pending.future
        : photosByDay[day] ?? const <DayPhoto>[];
    return includeVideos
        ? photos
        : photos.where((photo) => !photo.isVideo).toList();
  }

  @override
  ImageProvider thumbnailOf(DayPhoto photo) => MemoryImage(kTinyPng);

  @override
  ImageProvider previewOf(DayPhoto photo, {required int maxExtent}) {
    previewExtents.add(maxExtent);
    return MemoryImage(kTinyPng);
  }

  @override
  Future<String?> videoSourceOf(DayPhoto photo) async =>
      photo.isVideo ? videoSources[photo.id] : null;

  @override
  Future<bool> isLivePhotoOf(DayPhoto photo) async {
    probedLivePhotoIds.add(photo.id);
    if (photo.isVideo) return false;
    return photo.isLivePhoto || livePhotoVideoSources.containsKey(photo.id);
  }

  @override
  Future<String?> livePhotoVideoSourceOf(DayPhoto photo) async {
    requestedLiveVideoIds.add(photo.id);
    return photo.isVideo ? null : livePhotoVideoSources[photo.id];
  }

  @override
  Future<PlatformFile?> fileOf(DayPhoto photo) async {
    final file = files[photo.id];
    if (file == null || !await file.exists()) return null;
    return PlatformFile(
      name: p.basename(file.path),
      path: file.path,
      size: await file.length(),
    );
  }

  @override
  Future<void> releaseFiles() async => releaseCount++;
}
