import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:gal/gal.dart';
import 'package:meta/meta.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'app_diagnostics.dart';
import 'desktop_save_service.dart';

/// 图片导出失败的语义分类。
///
/// UI 层据此映射到对应的本地化提示，避免直接暴露底层异常字符串。
enum ImageExportErrorType {
  /// 源为空或无法识别。
  invalidSource,

  /// 相册写入权限被拒绝。
  permissionDenied,

  /// 网络图片下载失败（超时 / 网络不可用 / 非 200）。
  downloadFailed,

  /// 写入相册时发生的其他失败。
  unknown,
}

/// 图片导出领域异常。
class ImageExportException implements Exception {
  const ImageExportException({
    required this.type,
    required this.message,
    this.cause,
  });

  final ImageExportErrorType type;
  final String message;
  final Object? cause;

  @override
  String toString() => 'ImageExportException($type, $message)';
}

/// 图片保存到相册服务，并为分享链路提供网络图片下载。
///
/// 职责边界：
/// - 输入：一个媒体 `source`，可能是应用私有目录下的本地文件路径，也可能是 http(s) URL；
///   或内存中的图片字节（[saveBytesToGallery]，如打赏面板的内置收款码）；
/// - 输出：把该图片保存到系统相册（桌面没有相册，改经 [saveToFile] /
///   [saveBytesToFile] 弹出“另存为…”对话框）；网络图片经
///   [downloadRemoteImage] 落成本地文件，供分享链路（`DiaryShareController`）暂存后交给目标应用；
/// - 副作用：网络图片会先流式下载到应用临时目录（[getTemporaryDirectory]）再处理，
///   短时间重复保存/分享同一 URL 会复用仍存在的临时文件；过期缓存会被清理；
/// - 不负责：UI 提示、loading 态、权限弹窗时机（仅触发 [Gal.requestAccess]）。
///
/// 失败一律抛出 [ImageExportException]，调用方转成本地化提示，禁止静默吞错。
class ImageExportService {
  const ImageExportService({this._desktopSaver = const DesktopSaveService()});

  final DesktopSaveService _desktopSaver;

  static const Duration _downloadTimeout = Duration(seconds: 20);
  static const Duration _remoteImageCacheTtl = Duration(minutes: 15);
  static const int _maxRemoteImageBytes = 24 * 1024 * 1024;
  static const Set<String> _allowedImageMimeTypes = <String>{
    'image/jpeg',
    'image/png',
    'image/gif',
    'image/webp',
    'image/bmp',
  };

  static final Map<String, _RemoteImageCacheEntry> _remoteImageCache =
      <String, _RemoteImageCacheEntry>{};
  static final Map<String, Future<File>> _remoteImageDownloads =
      <String, Future<File>>{};

  @visibleForTesting
  static void debugClearRemoteImageCache() {
    _remoteImageCache.clear();
    _remoteImageDownloads.clear();
  }

  /// 判断 [source] 是否为网络图片（http/https）。
  static bool isRemoteSource(String source) {
    final uri = Uri.tryParse(source.trim());
    return uri != null && (uri.scheme == 'http' || uri.scheme == 'https');
  }

  /// 将 [source] 指向的图片保存到系统相册。
  ///
  /// 流程：
  /// 1. 校验源非空；
  /// 2. 确认/申请相册写入权限（被拒则抛 [ImageExportErrorType.permissionDenied]）；
  /// 3. 本地图片直接保存；网络图片先下载到临时文件再保存。
  Future<void> saveToGallery(String source) async {
    final normalized = source.trim();
    if (normalized.isEmpty) {
      throw const ImageExportException(
        type: ImageExportErrorType.invalidSource,
        message: 'empty image source',
      );
    }

    await _ensureGalleryAccess();

    try {
      if (isRemoteSource(normalized)) {
        final file = await _downloadToTempFile(normalized);
        await Gal.putImage(file.path);
      } else {
        await Gal.putImage(normalized);
      }
    } on ImageExportException {
      rethrow;
    } on GalException catch (error) {
      throw _galFailure(error, 'gal putImage');
    } catch (error) {
      throw ImageExportException(
        type: ImageExportErrorType.unknown,
        message: 'save to gallery failed',
        cause: error,
      );
    }
  }

  /// 把内存中的图片（如应用内置的收款码）保存到系统相册。
  ///
  /// 文件名为 [name]，扩展名由 gal 按内容识别；相册里已有同名图片时系统自动
  /// 加序号，不覆盖旧图。权限处理与失败分类同 [saveToGallery]。
  Future<void> saveBytesToGallery(
    Uint8List bytes, {
    required String name,
  }) async {
    if (bytes.isEmpty) {
      throw const ImageExportException(
        type: ImageExportErrorType.invalidSource,
        message: 'empty image bytes',
      );
    }

    await _ensureGalleryAccess();

    try {
      await Gal.putImageBytes(bytes, name: name);
    } on GalException catch (error) {
      throw _galFailure(error, 'gal putImageBytes');
    } catch (error) {
      throw ImageExportException(
        type: ImageExportErrorType.unknown,
        message: 'save bytes to gallery failed',
        cause: error,
      );
    }
  }

  /// 桌面端的“另存为…”：把 [source] 指向的图片按原文件写到用户选的位置，
  /// 返回写入路径；用户取消对话框返回 null。
  ///
  /// 默认文件名取原文件名（正文图片导入时保留了原名）；网络图片先下载到
  /// 临时文件，文件名取链接末段（不是图片扩展名时用下载文件名）。原图读不到
  /// 抛 [ImageExportErrorType.invalidSource]，下载失败同 [saveToGallery]。
  Future<String?> saveToFile(
    String source, {
    required String dialogTitle,
  }) async {
    final normalized = source.trim();
    if (normalized.isEmpty) {
      throw const ImageExportException(
        type: ImageExportErrorType.invalidSource,
        message: 'empty image source',
      );
    }
    try {
      final File file;
      final String fileName;
      if (isRemoteSource(normalized)) {
        file = await _downloadToTempFile(normalized);
        final urlName = p.basename(Uri.parse(normalized).path);
        fileName = _hasAllowedImageExtension(urlName)
            ? urlName
            : p.basename(file.path);
      } else {
        file = normalized.startsWith('file:')
            ? File.fromUri(Uri.parse(normalized))
            : File(normalized);
        if (!await file.exists()) {
          throw const ImageExportException(
            type: ImageExportErrorType.invalidSource,
            message: 'image file is missing',
          );
        }
        fileName = p.basename(file.path);
      }
      return await _desktopSaver.saveFile(
        file,
        fileName: fileName,
        dialogTitle: dialogTitle,
      );
    } on ImageExportException {
      rethrow;
    } catch (error) {
      throw ImageExportException(
        type: ImageExportErrorType.unknown,
        message: 'save image file failed',
        cause: error,
      );
    }
  }

  /// 桌面端把内存中的图片另存为文件，[fileName] 需带扩展名；其余同
  /// [saveToFile]。
  Future<String?> saveBytesToFile(
    Uint8List bytes, {
    required String fileName,
    required String dialogTitle,
  }) async {
    if (bytes.isEmpty) {
      throw const ImageExportException(
        type: ImageExportErrorType.invalidSource,
        message: 'empty image bytes',
      );
    }
    try {
      return await _desktopSaver.saveBytes(
        bytes,
        fileName: fileName,
        dialogTitle: dialogTitle,
      );
    } catch (error) {
      throw ImageExportException(
        type: ImageExportErrorType.unknown,
        message: 'save image bytes failed',
        cause: error,
      );
    }
  }

  /// gal 在权限相关失败时也会抛 [GalException]，做一次细分映射。
  ImageExportException _galFailure(GalException error, String operation) {
    final isAccessDenied = error.type == GalExceptionType.accessDenied;
    return ImageExportException(
      type: isAccessDenied
          ? ImageExportErrorType.permissionDenied
          : ImageExportErrorType.unknown,
      message: '$operation failed: ${error.type}',
      cause: error,
    );
  }

  /// 把网络图片下载到应用临时目录并返回本地文件（短时间内复用同一份缓存），
  /// 供需要本地文件的分享流程使用；失败抛 [ImageExportErrorType.downloadFailed]。
  Future<File> downloadRemoteImage(String url) => _downloadToTempFile(url);

  /// 确认相册写入权限；未授权时主动申请，仍被拒则抛出权限异常。
  Future<void> _ensureGalleryAccess() async {
    try {
      final hasAccess = await Gal.hasAccess(toAlbum: true);
      if (hasAccess) {
        return;
      }
      final granted = await Gal.requestAccess(toAlbum: true);
      if (!granted) {
        throw const ImageExportException(
          type: ImageExportErrorType.permissionDenied,
          message: 'gallery access denied',
        );
      }
    } on ImageExportException {
      rethrow;
    } on GalException catch (error) {
      throw ImageExportException(
        type: ImageExportErrorType.permissionDenied,
        message: 'gallery access check failed: ${error.type}',
        cause: error,
      );
    }
  }

  /// 下载网络图片到应用临时目录，返回落地文件。
  ///
  /// 失败（超时 / 网络不可用 / 非 200 / 空响应 / 超出大小 / 非图片响应）统一抛
  /// [ImageExportErrorType.downloadFailed]。
  Future<File> _downloadToTempFile(String url) async {
    await _evictExpiredRemoteImageCache();

    final cached = _remoteImageCache[url];
    if (cached != null && !cached.isExpired && await cached.file.exists()) {
      return cached.file;
    }
    _remoteImageCache.remove(url);

    final pending = _remoteImageDownloads[url];
    if (pending != null) {
      return pending;
    }

    final download = _downloadRemoteImageToTempFile(url);
    _remoteImageDownloads[url] = download;
    try {
      return await download;
    } finally {
      _remoteImageDownloads.remove(url);
    }
  }

  Future<File> _downloadRemoteImageToTempFile(String url) async {
    final client = HttpClient();
    File? file;
    IOSink? sink;
    try {
      final uri = Uri.parse(url);
      final response = await AppDiagnostics.request(
        HttpService.image,
        'GET',
        () async {
          final request = await client.getUrl(uri).timeout(_downloadTimeout);
          return request.close().timeout(_downloadTimeout);
        },
      );
      if (response.statusCode != HttpStatus.ok) {
        throw ImageExportException(
          type: ImageExportErrorType.downloadFailed,
          message: 'download failed with status ${response.statusCode}',
        );
      }

      final contentLength = response.contentLength;
      if (contentLength > _maxRemoteImageBytes) {
        throw const ImageExportException(
          type: ImageExportErrorType.downloadFailed,
          message: 'downloaded image is too large',
        );
      }

      final contentType = response.headers.contentType?.mimeType.toLowerCase();
      if (!_isAllowedRemoteImageType(contentType, uri.path)) {
        throw const ImageExportException(
          type: ImageExportErrorType.downloadFailed,
          message: 'downloaded file is not a supported image',
        );
      }

      final tempDir = await getTemporaryDirectory();
      final extension = _guessExtension(uri.path, contentType: contentType);
      final fileName =
          'jotsy_image_${DateTime.now().microsecondsSinceEpoch}$extension';
      file = File(p.join(tempDir.path, fileName));
      sink = file.openWrite();

      var totalBytes = 0;
      await for (final chunk in response.timeout(_downloadTimeout)) {
        totalBytes += chunk.length;
        if (totalBytes > _maxRemoteImageBytes) {
          throw const ImageExportException(
            type: ImageExportErrorType.downloadFailed,
            message: 'downloaded image is too large',
          );
        }
        sink.add(chunk);
      }

      if (totalBytes == 0) {
        throw const ImageExportException(
          type: ImageExportErrorType.downloadFailed,
          message: 'downloaded image is empty',
        );
      }

      await sink.flush();
      await sink.close();
      sink = null;

      _remoteImageCache[url] = _RemoteImageCacheEntry(
        file: file,
        expiresAt: DateTime.now().add(_remoteImageCacheTtl),
      );
      return file;
    } on ImageExportException {
      rethrow;
    } on TimeoutException catch (error) {
      throw ImageExportException(
        type: ImageExportErrorType.downloadFailed,
        message: 'download timeout',
        cause: error,
      );
    } on SocketException catch (error) {
      throw ImageExportException(
        type: ImageExportErrorType.downloadFailed,
        message: 'network unavailable',
        cause: error,
      );
    } on HttpException catch (error) {
      throw ImageExportException(
        type: ImageExportErrorType.downloadFailed,
        message: 'http error',
        cause: error,
      );
    } finally {
      client.close(force: true);
      if (sink != null) {
        await sink.close();
      }
      if (file != null && !_isCachedRemoteImageFile(file)) {
        await _deleteIfExists(file);
      }
    }
  }

  bool _isAllowedRemoteImageType(String? mimeType, String urlPath) {
    if (mimeType != null && mimeType.isNotEmpty) {
      return _allowedImageMimeTypes.contains(mimeType);
    }
    return _hasAllowedImageExtension(urlPath);
  }

  bool _isCachedRemoteImageFile(File file) {
    for (final entry in _remoteImageCache.values) {
      if (entry.file.path == file.path) {
        return true;
      }
    }
    return false;
  }

  Future<void> _evictExpiredRemoteImageCache() async {
    final expiredFiles = <File>[];
    _remoteImageCache.removeWhere((_, entry) {
      final expired = entry.isExpired;
      if (expired) {
        expiredFiles.add(entry.file);
      }
      return expired;
    });
    for (final file in expiredFiles) {
      await _deleteIfExists(file);
    }
  }

  Future<void> _deleteIfExists(File file) async {
    try {
      if (await file.exists()) {
        await file.delete();
      }
    } on FileSystemException {
      // 临时文件清理失败不应覆盖用户正在执行的保存/分享结果。
    }
  }

  bool _hasAllowedImageExtension(String urlPath) {
    final ext = p.extension(urlPath).toLowerCase();
    const allowed = <String>{'.jpg', '.jpeg', '.png', '.gif', '.webp', '.bmp'};
    return allowed.contains(ext);
  }

  /// 从 URL 路径或响应 MIME 推断图片后缀，识别不到时回退为 `.jpg`。
  String _guessExtension(String urlPath, {required String? contentType}) {
    switch (contentType) {
      case 'image/jpeg':
        return '.jpg';
      case 'image/png':
        return '.png';
      case 'image/gif':
        return '.gif';
      case 'image/webp':
        return '.webp';
      case 'image/bmp':
        return '.bmp';
    }

    final ext = p.extension(urlPath).toLowerCase();
    if (_hasAllowedImageExtension(urlPath)) {
      return ext;
    }
    return '.jpg';
  }
}

class _RemoteImageCacheEntry {
  const _RemoteImageCacheEntry({required this.file, required this.expiresAt});

  final File file;
  final DateTime expiresAt;

  bool get isExpired => !DateTime.now().isBefore(expiresAt);
}
