import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:appflowy_editor/appflowy_editor.dart' as af;
import 'diary_editor_controller.dart';
import 'diary_editor_clipboard.dart';
import 'package:node_diary/core/database/diary_blocks/diary_blocks_schema.dart'
    show kDiaryImageLongFullKey, kDiaryImageThumbnailKey;
import 'package:node_diary/core/services/app_memory_manager.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/diaries/models/diary_image_embed_data.dart';
import 'package:node_diary/ui/widgets/image_viewer_export_controller.dart';

/// 正文图片菜单（`showDiaryImageOptions`）的动作：收集看图列表、调整大小、
/// 小图显示、删除、复制、保存。
///
/// 输入：正文控制器与图片 embed 在文档中的位置（点按时取 `node.documentOffset`，
/// 不依赖光标停在图片上）。副作用：改写正文（大小、小图、删除）、写系统剪贴板、
/// 把原图存进相册。界面（菜单、滑条、提示）由调用方负责。
abstract final class DiaryImageEmbedActions {
  /// 收集当前编辑器可供看图页左右切换的全部图片来源：显式封面（若有）在前，
  /// 其后按文档顺序排列活文档里的全部正文图片（不去重，由看图入口统一去空、
  /// 去重并定位）。
  static List<String> viewerImageSources(DiaryEditorController controller) {
    final cover = controller.imageViewerCoverSource?.call()?.trim();
    return <String>[
      if (cover != null && cover.isNotEmpty) cover,
      ...diaryDocumentImageSources(controller.document),
    ];
  }

  /// 确认缩放后一次写入宽高（只作显示上限）。仅调宽度时 [height] 为 null，
  /// 原样保留原有高度设置；保持原选区，避免面板关闭时重新请求键盘；拖动期间的
  /// 预览只在图片块内改变约束。
  static void resize(
    DiaryEditorController controller, {
    required af.Node node,
    required String? style,
    required double width,
    double? height,
  }) {
    if (node.parent == null || controller.readOnly) return;
    controller.apply(
      controller.state.transaction
        ..updateNode(node, {
          'style': diaryImageStyleWithSize(style, width: width, height: height),
        })
        ..afterSelection = controller.selection,
      updateSelection: false,
    );
  }

  /// 切换小图显示：打开写 `true`，关闭删键（稀疏写入，没开过小图的图片数据
  /// 不多一个键）；缩放菜单写入的宽高不动，关闭后图片回到原来的大小。一次
  /// 事务、一步撤销，与缩放同样保持原选区，不因菜单关闭重新请求键盘。
  static void setThumbnail(
    DiaryEditorController controller, {
    required af.Node node,
    required bool enabled,
  }) {
    if (node.parent == null || controller.readOnly) return;
    controller.apply(
      controller.state.transaction
        ..updateNode(node, {kDiaryImageThumbnailKey: enabled ? true : null})
        ..afterSelection = controller.selection,
      updateSelection: false,
    );
  }

  /// 切换单张长图在正文里的完整展示 / 折叠显示：
  /// - 与小图互斥，调用时会同时清掉 [kDiaryImageThumbnailKey]，一次事务一步撤销；
  /// - 稀疏写入：目标状态与页面默认 [defaultFoldLongImages] 一致时删键，否则写
  ///   `true`（完整展示）或 `false`（强制折叠）；
  /// - 缩放菜单写入的宽高保留，保持原选区，不因菜单关闭重新请求键盘。
  static void setLongImageFull(
    DiaryEditorController controller, {
    required af.Node node,
    required bool enabled,
    bool defaultFoldLongImages = true,
  }) {
    if (node.parent == null || controller.readOnly) return;
    final matchesDefault = !enabled == defaultFoldLongImages;
    controller.apply(
      controller.state.transaction
        ..updateNode(node, {
          kDiaryImageThumbnailKey: null,
          kDiaryImageLongFullKey: matchesDefault ? null : enabled,
        })
        ..afterSelection = controller.selection,
      updateSelection: false,
    );
  }

  /// 从正文移除图片。文件不在这里删：撤销或放弃修改后原日记还要用它，未被
  /// 引用的文件由 DiaryMediaCleanupService 过了宽限期再回收。
  static void remove(
    DiaryEditorController controller, {
    required af.Node node,
  }) {
    if (node.parent == null || controller.readOnly) return;
    final transaction = controller.state.transaction;
    final af.Position position;
    if (node.parent == controller.document.root &&
        controller.document.root.children.length == 1) {
      transaction.insertNode(node.path, af.paragraphNode());
      position = af.Position(path: node.path);
    } else if (node.next != null) {
      position = af.Position(path: node.path);
    } else {
      final previous = node.previous ?? node.parent!;
      position = af.Position(
        path: previous.path,
        offset: previous.delta?.length ?? 0,
      );
    }
    transaction
      ..deleteNode(node)
      ..afterSelection = af.Selection.collapsed(position);
    controller.apply(transaction);
  }

  /// 复制图片：编辑器内粘贴时按来源与样式原样插回（`copiedImageUrl`），
  /// 系统剪贴板同时放一份原图分辨率的 PNG 供其他应用粘贴（docs/rules/media.md）。
  ///
  /// 编码完成后立即释放 `ImageInfo`、逐出全局 `ImageCache` 并通知原生回收临时堆页，
  /// 既保留原图清晰度，又避免高像素原图纹理长期滞留缓存；读不出来时只保留编辑器内复制。
  static Future<void> copy(
    DiaryEditorController controller, {
    required String source,
    required Map<String, dynamic> data,
  }) async {
    final provider = resolveDiaryImageProvider(source);
    try {
      final bytes = await _pngBytes(provider);
      if (bytes != null) {
        await DiaryEditorClipboard.writeImage(bytes, data);
      }
    } finally {
      unawaited(provider.evict());
      unawaited(AppMemoryManager.instance.requestNativeTrimAfterHeavyWork());
    }
  }

  /// 把原图存进相册，返回给用户的提示（忙碌中被忽略时为 null）。与看图页的
  /// “保存到相册”同一条链路，原文件直接写入，不重新编码。
  static Future<String?> saveToGallery(
    String source,
    AppLocalizations l10n,
  ) async {
    final export = ImageViewerExportController();
    try {
      return await export.saveToGallery(source, l10n);
    } finally {
      export.dispose();
    }
  }

  static Future<Uint8List?> _pngBytes(ImageProvider provider) {
    final completer = Completer<Uint8List?>();
    final stream = provider.resolve(ImageConfiguration.empty);
    late final ImageStreamListener listener;
    listener = ImageStreamListener(
      (ImageInfo info, bool _) {
        stream.removeListener(listener);
        final image = info.image;
        image
            .toByteData(format: ui.ImageByteFormat.png)
            .then(
              (data) => completer.complete(data?.buffer.asUint8List()),
              onError: (Object _) => completer.complete(null),
            )
            .whenComplete(info.dispose);
      },
      onError: (Object _, StackTrace? _) {
        stream.removeListener(listener);
        completer.complete(null);
      },
    );
    stream.addListener(listener);
    return completer.future;
  }
}
