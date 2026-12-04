import 'dart:typed_data';

import 'package:appflowy_editor/appflowy_editor.dart' as af;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../../../core/services/storage/storage_usage_models.dart';
import '../../../core/services/video_poster_cache.dart';
import '../../app_surface/widgets/app_page_backdrop.dart';
import '../../notebooks/viewmodels/notebook_view.dart';
import '../../widgets/long_image/offscreen_long_image_capture.dart';
import '../../widgets/long_image/tiled_boundary_capture.dart';
import '../models/diary_preview_style/diary_preview_behavior.dart';
import '../viewmodels/diary_preview_resolved_style.dart';
import '../viewmodels/diary_preview_view_data.dart';
import '../widgets/diary_link/diary_link_card_snapshot.dart';
import '../widgets/diary_preview/diary_preview_content.dart';
import '../widgets/diary_preview/diary_preview_top_bar.dart';
import 'diary_editor_controller.dart';
import 'diary_long_image_preparer.dart';

/// 导出长图所需的一篇日记预览快照（在发起导出那一刻从预览页捕获）。
///
/// 导出过程在独立的离屏子树中渲染，使用这份快照与当前页面同样的样式、宽度、
/// 字体与文档状态（含已勾选未落库的待办与只读折叠块展开态），既保证与预览页
/// 外观一致，又不滚动、不闪烁、不修改正在阅读的页面。
class DiaryLongImageSnapshot {
  const DiaryLongImageSnapshot({
    required this.detail,
    required this.viewData,
    required this.document,
    required this.resolved,
    required this.behavior,
    required this.notebooks,
    required this.background,
    required this.logicalWidth,
  });

  final DiaryWithTags detail;
  final DiaryPreviewViewData viewData;

  /// 预览页此刻持有的文档（渲染前会克隆，不触碰预览页编辑器）。
  final af.Document document;
  final DiaryPreviewResolvedStyle resolved;
  final DiaryPreviewBehavior behavior;
  final List<NotebookView> notebooks;

  /// 导出长图的不透明底色（来自 `diaryPreviewLongImageBackground`）。
  final Color background;

  /// 与预览页一致的逻辑宽度。
  final double logicalWidth;
}

/// 将 [snapshot] 渲染为与预览页外观一致的无拼接线 PNG 长图。
///
/// 流程：
/// 1. 克隆文档并同步折叠块只读展开状态；
/// 2. 轻量预热可见图片文件头尺寸、长图分片目录与视频比例，锁定整篇高度；
/// 3. 在离屏无滚动 [DiaryPreviewContent] 中完成一次性完整布局，再按整数物理
///    像素带激活媒体、等待解码并逐带光栅化流式编码为 PNG。
Future<Uint8List> renderDiaryPreviewLongImage(
  BuildContext context, {
  required DiaryLongImageSnapshot snapshot,
  double? pixelRatio,
  int bandPixelHeight = kLongImageBandPixelHeight,
  int maxOutputHeight = kLongImageMaxOutputHeight,
  int maxOutputPixels = kLongImageMaxOutputPixels,
  Duration mediaTimeout = const Duration(seconds: 10),
  VideoPosterCache? videoPosters,
  bool Function()? isCancelled,
}) async {
  bool cancelled() => !context.mounted || (isCancelled?.call() ?? false);
  if (cancelled()) {
    throw const LongImageCaptureCancelledException();
  }
  final effectiveRatio =
      pixelRatio ??
      normalizeLongImagePixelRatio(MediaQuery.devicePixelRatioOf(context));
  final container = ProviderScope.containerOf(context, listen: false);
  final clonedDocument = cloneDiaryDocumentForLongImage(snapshot.document);
  final coverSource = DiaryPreviewContent.resolveCoverSource(
    snapshot.detail.diary,
    snapshot.viewData,
    snapshot.resolved.style.cover,
  );
  final mediaSnapshot = await prewarmDiaryLongImageMedia(
    document: clonedDocument,
    coverSource: coverSource,
    videoPosters: videoPosters,
    timeout: mediaTimeout,
    isCancelled: cancelled,
  );
  if (cancelled()) {
    throw const LongImageCaptureCancelledException();
  }
  final linkSnapshot = await prewarmDiaryLongImageLinks(
    container: container,
    document: clonedDocument,
    timeout: mediaTimeout,
    isCancelled: cancelled,
  );
  if (!context.mounted || (isCancelled?.call() ?? false)) {
    throw const LongImageCaptureCancelledException();
  }

  final effectiveVideoPosters = mediaSnapshot.videoInfos.isEmpty
      ? videoPosters
      : _PinnedVideoPosterCache(
          delegate: videoPosters ?? VideoPosterCache.shared,
          pinnedInfos: mediaSnapshot.videoInfos,
        );
  final editorController = DiaryEditorController(
    document: clonedDocument,
    selection: af.Selection.single(path: const <int>[0], startOffset: 0),
    readOnly: true,
  );
  final opaqueBackground = snapshot.background.withValues(alpha: 1);
  try {
    return await captureOffscreenLongImage(
      context: context,
      logicalWidth: snapshot.logicalWidth,
      pixelRatio: effectiveRatio,
      background: opaqueBackground,
      bandPixelHeight: bandPixelHeight,
      maxOutputHeight: maxOutputHeight,
      maxOutputPixels: maxOutputPixels,
      mediaTimeout: mediaTimeout,
      pinnedImageDimensions: mediaSnapshot.imageDimensions,
      isCancelled: isCancelled,
      builder: (BuildContext captureContext) => UncontrolledProviderScope(
        container: container,
        child: DiaryLinkCardSnapshotScope(
          snapshot: linkSnapshot,
          child: Theme(
            data: snapshot.resolved.theme,
            // 长图底面已是实体纯色，隔断外部可能存在的图片背景上下文，避免
            // 文字叠加背景图光晕或头图框拿到透明底色。
            child: AppPageBackdropScope(
              backdrop: AppPageBackdrop.plain(
                snapshot.resolved.theme.colorScheme,
              ),
              child: Material(
                color: opaqueBackground,
                child: DiaryPreviewContent(
                  detail: snapshot.detail,
                  viewData: snapshot.viewData,
                  controller: editorController,
                  resolved: snapshot.resolved,
                  behavior: snapshot.behavior,
                  capturingLongImage: true,
                  scrollable: false,
                  staticBackground: opaqueBackground,
                  videoPosters: effectiveVideoPosters,
                  notebooks: snapshot.notebooks,
                  onOpenImage: (_, _, hero) => hero?.dispose(),
                  actions: const DiaryPreviewActions(
                    onEdit: _noop,
                    onShare: _noop,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  } finally {
    editorController.dispose();
  }
}

/// 离屏长图捕获会话使用的视频封面缓存包装器：优先命中本次预热钉住的全部
/// [StorageVideoInfo]（不受底层 256 LRU 淘汰影响），其余请求委托给原缓存。
class _PinnedVideoPosterCache extends VideoPosterCache {
  _PinnedVideoPosterCache({
    required VideoPosterCache delegate,
    required this.pinnedInfos,
  }) : _delegate = delegate,
       super(compressor: delegate.compressor);

  final VideoPosterCache _delegate;
  final Map<String, StorageVideoInfo> pinnedInfos;

  @override
  bool get isSupported => _delegate.isSupported;

  @override
  StorageVideoInfo? peekInfo(String path) =>
      pinnedInfos[path] ?? _delegate.peekInfo(path);

  @override
  String? peekPoster(
    String path, {
    int maxSide = VideoPosterCache.listMaxSide,
  }) => _delegate.peekPoster(path, maxSide: maxSide);

  @override
  Future<void> invalidatePoster(
    String path, {
    int maxSide = VideoPosterCache.listMaxSide,
    String? brokenPath,
  }) => _delegate.invalidatePoster(
    path,
    maxSide: maxSide,
    brokenPath: brokenPath,
  );

  @override
  Future<StorageVideoInfo?> infoOf(String path) {
    final pinned = pinnedInfos[path];
    if (pinned != null) {
      return Future<StorageVideoInfo?>.value(pinned);
    }
    return _delegate.infoOf(path);
  }

  @override
  Future<String?> posterOf(
    String path, {
    int maxSide = VideoPosterCache.listMaxSide,
    int? bytes,
    DateTime? modifiedAt,
  }) => _delegate.posterOf(
    path,
    maxSide: maxSide,
    bytes: bytes,
    modifiedAt: modifiedAt,
  );
}

void _noop() {}
