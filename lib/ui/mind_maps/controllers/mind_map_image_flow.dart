import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../../app/theme/expressive_motion.dart';
import '../../../core/database/file_embed_codec.dart';
import '../../../core/database/mind_map/mind_map_document.dart';
import '../../../core/database/mind_map/mind_map_image.dart';
import '../../../core/database/mind_map/mind_map_ops.dart';
import '../../../core/services/app_platform.dart';
import '../../../core/services/diary_camera_capture_service.dart';
import '../../../core/services/diary_media_storage_service.dart';
import '../../../core/services/image_dimensions.dart';
import '../../../l10n/app_localizations.dart';
import '../../diaries/controllers/diary_media_import_controller.dart';
import '../../home/widgets/home_hint_visibility_scope.dart';
import '../../widgets/app_modal/app_modal_bottom_sheet.dart';
import '../../widgets/image_viewer_page.dart';
import 'mind_map_editing_controller.dart';

typedef MindMapImagePicker = Future<PlatformFile?> Function();
typedef MindMapImageImporter =
    Future<DiaryFileAttachment> Function(PlatformFile file);
typedef MindMapImageDimensionsResolver = Future<Size?> Function(String path);

/// 全屏查看导图节点的图片：把整张导图所有节点图片按先序组成画廊，支持左右
/// 切图、缩放、长图浏览与实况播放（统一经 [openImageViewer]）。
Future<void> openMindMapImageViewer(
  BuildContext context,
  MindMapDocument document,
  String nodeId,
) {
  final entries = mindMapImageEntries(document);
  if (entries.isEmpty) return Future<void>.value();
  final index = entries.indexWhere((entry) => entry.nodeId == nodeId);
  if (index < 0) return Future<void>.value();
  return openImageViewer(
    context,
    items: <ImageViewerItem>[
      for (final entry in entries) ImageViewerItem(source: entry.image.url),
    ],
    initialIndex: index,
  );
}

/// 节点图片管理入口（工具栏图片按钮、插入面板、大纲图片菜单共用）：
///
/// - 节点尚无图片：支持拍照的平台（Android）先弹来源面板（相册 / 拍照），
///   桌面与不支持拍照的平台直接打开系统图片选择器；
/// - 节点已有图片：弹操作面板（查看大图、替换图片、移除图片；移除与替换
///   均可一步撤销，不立即删旧文件以免撤销后找不到原图）。
Future<void> manageMindMapNodeImage(
  BuildContext context,
  MindMapEditingController controller,
  String id, {
  MindMapImagePicker? picker,
  MindMapImagePicker? capturer,
  MindMapImageImporter? importer,
  MindMapImageDimensionsResolver? resolveDimensions,
}) async {
  if (controller.readOnly) return;
  final node = controller.document.index[id];
  if (node == null) return;
  final existing = mindMapImageOf(node);
  if (existing == null) {
    if (AppPlatform.supportsCameraCapture) {
      final source = await _showSourceSheet(context);
      if (source == null || !context.mounted) return;
      await _pickAndAttach(
        context,
        controller,
        id,
        fromCamera: source == _ImageSourceChoice.camera,
        picker: picker,
        capturer: capturer,
        importer: importer,
        resolveDimensions: resolveDimensions,
      );
      return;
    }
    await _pickAndAttach(
      context,
      controller,
      id,
      fromCamera: false,
      picker: picker,
      capturer: capturer,
      importer: importer,
      resolveDimensions: resolveDimensions,
    );
    return;
  }

  final action = await _showExistingImageSheet(context);
  if (action == null || !context.mounted) return;
  switch (action) {
    case _ExistingImageAction.view:
      await openMindMapImageViewer(context, controller.document, id);
    case _ExistingImageAction.replaceGallery:
      await _pickAndAttach(
        context,
        controller,
        id,
        fromCamera: false,
        picker: picker,
        capturer: capturer,
        importer: importer,
        resolveDimensions: resolveDimensions,
      );
    case _ExistingImageAction.replaceCamera:
      await _pickAndAttach(
        context,
        controller,
        id,
        fromCamera: true,
        picker: picker,
        capturer: capturer,
        importer: importer,
        resolveDimensions: resolveDimensions,
      );
    case _ExistingImageAction.remove:
      controller.commit(
        MindMapOps.setImage(controller.document, id, null),
        select: id,
      );
  }
}

enum _ImageSourceChoice { gallery, camera }

enum _ExistingImageAction { view, replaceGallery, replaceCamera, remove }

Future<_ImageSourceChoice?> _showSourceSheet(BuildContext context) {
  final l10n = context.l10n;
  return showAppModalBottomSheet<_ImageSourceChoice>(
    context: context,
    useSafeArea: true,
    showDragHandle: true,
    sheetAnimationStyle: ExpressiveMotion.reduceMotion(context)
        ? AnimationStyle.noAnimation
        : null,
    builder: (BuildContext sheetContext) => SafeArea(
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          ListTile(
            leading: const FaIcon(FontAwesomeIcons.images, size: 18),
            title: Text(l10n.mindMapImageFromGallery),
            onTap: () =>
                Navigator.of(sheetContext).pop(_ImageSourceChoice.gallery),
          ),
          ListTile(
            leading: const FaIcon(FontAwesomeIcons.camera, size: 18),
            title: Text(l10n.mindMapImageTakePhoto),
            onTap: () =>
                Navigator.of(sheetContext).pop(_ImageSourceChoice.camera),
          ),
          const SizedBox(height: 8),
        ],
      ),
    ),
  );
}

Future<_ExistingImageAction?> _showExistingImageSheet(BuildContext context) {
  final l10n = context.l10n;
  final scheme = Theme.of(context).colorScheme;
  final camera = AppPlatform.supportsCameraCapture;
  return showAppModalBottomSheet<_ExistingImageAction>(
    context: context,
    useSafeArea: true,
    showDragHandle: true,
    sheetAnimationStyle: ExpressiveMotion.reduceMotion(context)
        ? AnimationStyle.noAnimation
        : null,
    builder: (BuildContext sheetContext) => SafeArea(
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          ListTile(
            leading: const FaIcon(FontAwesomeIcons.expand, size: 18),
            title: Text(l10n.mindMapImageView),
            onTap: () =>
                Navigator.of(sheetContext).pop(_ExistingImageAction.view),
          ),
          ListTile(
            leading: const FaIcon(FontAwesomeIcons.images, size: 18),
            title: Text(
              camera ? l10n.mindMapImageFromGallery : l10n.mindMapImageReplace,
            ),
            onTap: () => Navigator.of(
              sheetContext,
            ).pop(_ExistingImageAction.replaceGallery),
          ),
          if (camera)
            ListTile(
              leading: const FaIcon(FontAwesomeIcons.camera, size: 18),
              title: Text(l10n.mindMapImageTakePhoto),
              onTap: () => Navigator.of(
                sheetContext,
              ).pop(_ExistingImageAction.replaceCamera),
            ),
          ListTile(
            leading: FaIcon(
              FontAwesomeIcons.trashCan,
              size: 18,
              color: scheme.error,
            ),
            title: Text(
              l10n.mindMapImageRemove,
              style: TextStyle(color: scheme.error),
            ),
            onTap: () =>
                Navigator.of(sheetContext).pop(_ExistingImageAction.remove),
          ),
          const SizedBox(height: 8),
        ],
      ),
    ),
  );
}

Future<void> _pickAndAttach(
  BuildContext context,
  MindMapEditingController controller,
  String id, {
  required bool fromCamera,
  MindMapImagePicker? picker,
  MindMapImagePicker? capturer,
  MindMapImageImporter? importer,
  MindMapImageDimensionsResolver? resolveDimensions,
}) async {
  if (kIsWeb) return;
  PlatformFile? file;
  try {
    file = fromCamera
        ? await (capturer ?? _capturePhoto)()
        : await (picker ?? _pickGalleryImage)();
  } catch (error) {
    if (context.mounted) {
      HomeHintVisibilityScope.showTrackedSnackBar(
        context: context,
        snackBar: SnackBar(
          content: Text(_importErrorMessage(context.l10n, error)),
        ),
      );
    }
    return;
  }
  if (file == null) return;

  DiaryFileAttachment? stored;
  try {
    stored = await (importer ?? _importImageFile)(file);
    final size = await (resolveDimensions ?? ImageDimensions.resolve)(
      stored.path,
    );
    if (!context.mounted || !controller.document.index.contains(id)) {
      await DiaryMediaStorageService.deleteManagedDiaryFile(stored.path);
      return;
    }
    controller.commit(
      MindMapOps.setImage(
        controller.document,
        id,
        MindMapNodeImage(
          url: stored.path,
          width: size?.width,
          height: size?.height,
        ),
      ),
      select: id,
    );
  } catch (error) {
    if (stored != null) {
      await DiaryMediaStorageService.deleteManagedDiaryFile(stored.path);
    }
    if (context.mounted) {
      HomeHintVisibilityScope.showTrackedSnackBar(
        context: context,
        snackBar: SnackBar(
          content: Text(_importErrorMessage(context.l10n, error)),
        ),
      );
    }
  } finally {
    await DiaryMediaStorageService.discardPickerCopy(file.path);
  }
}

/// 复用正文媒体导入的错误分类，区分相机权限拒绝、无可用相机、文件权限拒绝等原因。
String _importErrorMessage(
  AppLocalizations l10n,
  Object error,
) => switch (DiaryMediaImportController.classifyError(error)) {
  DiaryMediaImportOutcome.cameraPermissionDenied =>
    l10n.diaryMediaCameraPermissionDenied,
  DiaryMediaImportOutcome.cameraUnavailable => l10n.diaryMediaCameraUnavailable,
  DiaryMediaImportOutcome.permissionDenied =>
    l10n.diaryMediaImportPermissionDenied,
  DiaryMediaImportOutcome.pickerUnavailable => l10n.diaryMediaPickerUnavailable,
  DiaryMediaImportOutcome.unsupported => l10n.diaryMediaImportUnsupported,
  _ => l10n.mindMapImageImportFailed,
};

Future<PlatformFile?> _pickGalleryImage() async {
  final result = await FilePicker.platform.pickFiles(
    type: FileType.image,
    allowMultiple: false,
    withData: false,
    withReadStream: true,
  );
  final files = result?.files;
  return files == null || files.isEmpty ? null : files.first;
}

Future<PlatformFile?> _capturePhoto() async {
  final files = await DiaryCameraCaptureService.capture(DiaryMediaKind.image);
  return files == null || files.isEmpty ? null : files.first;
}

Future<DiaryFileAttachment> _importImageFile(PlatformFile file) =>
    DiaryMediaStorageService.importFile(
      kind: DiaryMediaKind.image,
      fileName: file.name,
      sourcePath: file.path,
      readStream: file.readStream,
      bytes: file.bytes,
    );
