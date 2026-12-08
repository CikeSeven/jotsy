import 'dart:io';

import 'package:appflowy_editor/appflowy_editor.dart' as af;
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../../../core/database/file_embed_codec.dart';
import '../../../core/services/app_data_directory.dart';
import '../../../core/services/clipboard_image_encoder.dart';
import '../../../core/services/diary_media_cleanup_service.dart';
import '../../../core/services/diary_media_storage_service.dart';
import '../../../core/services/managed_media_write_gate.dart';
import '../../../core/services/storage/managed_media_dedup.dart';
import '../models/diary_imported_media.dart';
import '../models/image_insertion.dart';
import 'diary_editor_controller.dart';
import 'diary_editor_insert.dart';

/// 剪贴板图片粘贴入库辅助（由 `DiaryEditorClipboard` 委托）：
/// - 桌面端优先识别剪贴板里的本地图片文件列表，直接按原文件导入，绕开系统
///   剪贴板位图重编码导致的画质损失与体积膨胀（#522）；
/// - 应用内复制并粘回同一张托管图片时，按 `ManagedMediaDedup` 同等安全守卫
///   直接复用原托管文件，不再重新写盘；
/// - 外部位图或输入法插入的字节先经 [prepareClipboardImage] 规范化格式与扩展名，
///   再落入托管目录，编辑页关闭或插入失败时经 `deleteManagedDiaryFile` 回滚。

/// 仅当 [rawPaths] 非空且每一项都是实际存在的本地图片文件时，返回规整后的路径
/// 列表；包含目录、缺失文件或非图片文件时返回空列表，交由后续剪贴板分支处理。
List<String> clipboardImageFilePaths(List<String> rawPaths) {
  if (rawPaths.isEmpty) return const <String>[];
  final resolved = <String>[];
  for (final raw in rawPaths) {
    final path = _localFilePath(raw);
    if (path == null) return const <String>[];
    if (FileSystemEntity.typeSync(path, followLinks: true) !=
        FileSystemEntityType.file) {
      return const <String>[];
    }
    if (!diaryImportImageExtensions.contains(p.extension(path).toLowerCase())) {
      return const <String>[];
    }
    resolved.add(path);
  }
  return resolved;
}

/// 把剪贴板里的本地图片文件原样导入托管目录并一次性插入正文；中途页面销毁或
/// 失败时回滚本次刚导入的文件。
Future<void> insertClipboardImageFiles(
  DiaryEditorController controller,
  List<String> paths,
) async {
  if (paths.isEmpty || controller.readOnly) return;
  final imported = <DiaryFileAttachment>[];
  try {
    final cancelled = await ManagedMediaDedup.runBatch(() async {
      for (final path in paths) {
        if (controller.state.isDisposed) return true;
        final file = await DiaryMediaStorageService.importFile(
          kind: DiaryMediaKind.image,
          fileName: p.basename(path),
          sourcePath: path,
        );
        imported.add(file);
        if (controller.state.isDisposed) return true;
      }
      return false;
    });
    if (cancelled || controller.state.isDisposed || imported.isEmpty) return;
    insertDiaryImages(
      controller: controller,
      imagePaths: [for (final file in imported) file.path],
    );
    imported.clear();
  } finally {
    for (final file in imported) {
      await DiaryMediaStorageService.deleteManagedDiaryFile(file.path);
    }
  }
}

/// 把剪贴板或输入法传入的图片字节规范化后导入托管目录并插入正文。
///
/// [sameImage] 为 true 且 [copiedData] 指向本机托管图片目录里仍在的文件时直接
/// 复用该路径，不重新编解码落盘；其余情况先经 [prepareClipboardImage] 压缩与
/// 匹配扩展名再入库。
Future<void> insertClipboardImageBytes(
  DiaryEditorController controller,
  Uint8List bytes, {
  required bool sameImage,
  Map<String, dynamic>? copiedData,
}) async {
  if (sameImage && copiedData != null) {
    final reusedPath = await tryReuseCopiedManagedImage(copiedData['url']);
    if (controller.state.isDisposed) return;
    if (reusedPath != null) {
      insertDiaryEditorNodes(
        controller: controller,
        replaceSelection: true,
        followDefaultThumbnail: false,
        nodes: [
          af.Node(
            type: 'image',
            attributes: {...copiedData, 'url': reusedPath},
          ),
        ],
      );
      return;
    }
  }

  final prepared = await prepareClipboardImage(bytes);
  if (controller.state.isDisposed) return;
  final file = await DiaryMediaStorageService.importFile(
    kind: DiaryMediaKind.image,
    fileName: prepared.fileName,
    bytes: prepared.bytes,
  );
  if (controller.state.isDisposed) {
    await DiaryMediaStorageService.deleteManagedDiaryFile(file.path);
    return;
  }
  try {
    insertDiaryEditorNodes(
      controller: controller,
      replaceSelection: true,
      followDefaultThumbnail: !(sameImage && copiedData != null),
      nodes: [
        af.Node(
          type: 'image',
          attributes: {
            if (sameImage && copiedData != null) ...copiedData,
            'url': file.path,
          },
        ),
      ],
    );
  } catch (_) {
    await DiaryMediaStorageService.deleteManagedDiaryFile(file.path);
    rethrow;
  }
}

/// 安全复用本机托管图片目录（`diary_images/`）里已有的文件：与
/// `ManagedMediaDedup.adopt` 同一套守卫（避开写入者、刷新修改时间、等待在途
/// 回收结束、解除 `FreshManagedFiles` 独占登记），失败时返回 null 退回正常导入。
@visibleForTesting
Future<String?> tryReuseCopiedManagedImage(Object? rawUrl) async {
  if (rawUrl is! String) return null;
  final path = _localFilePath(rawUrl);
  if (path == null || !p.isAbsolute(path)) return null;
  try {
    if (ManagedMediaWriteGate.hasWriters) return null;
    return await ManagedMediaWriteGate.write(() async {
      final root = await appDataRootDirectory();
      final imagesRoot = p.normalize(
        p.join(root.path, DiaryMediaStorageService.imagesDirectoryName),
      );
      final normalized = p.normalize(path);
      if (!p.isWithin(imagesRoot, normalized)) return null;
      final file = File(normalized);
      if (!await file.exists()) return null;
      await file.setLastModified(DateTime.now());
      await DiaryMediaCleanupService.whenSweepsIdle();
      if (!await file.exists()) return null;
      FreshManagedFiles.share(normalized);
      return normalized;
    });
  } catch (error, stackTrace) {
    debugPrint('Clipboard managed image reuse skipped: $error\n$stackTrace');
    return null;
  }
}

String? _localFilePath(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return null;
  final uri = Uri.tryParse(trimmed);
  if (uri != null && uri.isScheme('file')) {
    try {
      return File.fromUri(uri).path;
    } catch (_) {
      return null;
    }
  }
  if (uri != null &&
      (uri.isScheme('http') || uri.isScheme('https') || uri.isScheme('data'))) {
    return null;
  }
  return trimmed;
}
