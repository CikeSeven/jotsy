import 'dart:async';
import 'dart:math' as math;

import 'package:appflowy_editor/appflowy_editor.dart' as af;
import 'package:flutter/material.dart';

import '../../../../core/database/audio_embed_codec.dart';
import '../../../../core/database/file_embed_codec.dart';
import '../../../../core/services/app_platform.dart';
import '../../../../core/services/audio_playback_service.dart';
import '../../../../core/services/video_export_service.dart';
import '../../../../core/services/video_poster_cache.dart';
import '../../../../core/services/file_open_service.dart';
import 'package:video_player/video_player.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../widgets/image_viewer_hero.dart';
import '../../../widgets/live_photo/live_photo_playback_controller.dart';
import '../diary_attachment_tile.dart';
import '../diary_audio_player.dart';
import '../diary_embedded_image.dart' show DiaryEmbeddedImage;
import '../diary_image_options_menu.dart';
import '../diary_playback_interaction_guard.dart';
import '../diary_video_embed_menu.dart';
import '../diary_video_player.dart';
import '../diary_video_poster_card.dart';
import '../diary_video_thumbnail_block.dart';
import '../../models/diary_image_embed_data.dart';
import '../../models/diary_video_embed_data.dart';
import '../../controllers/diary_editor_controller.dart';
import '../../controllers/diary_image_embed_actions.dart';
import '../../controllers/diary_video_embed_actions.dart';
import 'diary_embed_selectable.dart';

/// 媒体保留原生块选区，播放器内部仍接管自己的点按；文字路径不参与选区。
/// 图片缩放与视频宽度的草稿只改变本块的显示约束，确认后才经菜单写入正文
/// 事务。视频与图片一样可以显示为小图（[DiaryVideoThumbnailBlock]），编辑页
/// 的视频菜单（小图、调整大小、保存、删除）由本块执行写入。
class DiaryMediaBlockBuilder extends af.BlockComponentBuilder {
  DiaryMediaBlockBuilder({
    required this.controller,
    this.onImageOpen,
    this.onImageMenu,
    this.foldLongImages = true,
    this.audioPlayer,
    this.videoPlayerFactory,
    this.videoExportService = const VideoExportService(),
    this.fileOpenService = const FileOpenService(),
    VideoPosterCache? videoPosters,
  }) : videoPosters = videoPosters ?? VideoPosterCache.shared;
  final DiaryEditorController controller;
  final void Function(String source, ImageViewerHero? hero)? onImageOpen;
  final void Function(BuildContext context, af.Node node)? onImageMenu;
  final bool foldLongImages;
  final AudioPlaybackService? audioPlayer;
  final VideoPlayerController Function(String)? videoPlayerFactory;
  final VideoExportService videoExportService;
  final FileOpenService fileOpenService;

  /// 视频小图的取帧缓存（测试注入假的）。
  final VideoPosterCache videoPosters;
  @override
  af.BlockComponentValidate get validate =>
      (_) => true;
  @override
  af.BlockComponentWidget build(af.BlockComponentContext context) =>
      _DiaryMediaBlock(
        key: context.node.key,
        node: context.node,
        controller: controller,
        onImageOpen: onImageOpen,
        onImageMenu: onImageMenu,
        foldLongImages: foldLongImages,
        audioPlayer: audioPlayer,
        videoPlayerFactory: videoPlayerFactory,
        videoExportService: videoExportService,
        fileOpenService: fileOpenService,
        videoPosters: videoPosters,
      );
}

class _DiaryMediaBlock extends af.BlockComponentStatefulWidget {
  const _DiaryMediaBlock({
    super.key,
    required super.node,
    required this.controller,
    this.onImageOpen,
    this.onImageMenu,
    required this.foldLongImages,
    this.audioPlayer,
    this.videoPlayerFactory,
    required this.videoExportService,
    required this.fileOpenService,
    required this.videoPosters,
  }) : super(configuration: const af.BlockComponentConfiguration());
  final DiaryEditorController controller;
  final void Function(String source, ImageViewerHero? hero)? onImageOpen;
  final void Function(BuildContext context, af.Node node)? onImageMenu;
  final bool foldLongImages;
  final AudioPlaybackService? audioPlayer;
  final VideoPlayerController Function(String)? videoPlayerFactory;
  final VideoExportService videoExportService;
  final FileOpenService fileOpenService;
  final VideoPosterCache videoPosters;
  @override
  State<_DiaryMediaBlock> createState() => _DiaryMediaBlockState();
}

class _DiaryMediaBlockState extends State<_DiaryMediaBlock>
    with af.SelectableMixin, DiaryEmbedSelectable {
  BoxConstraints? _imageBoundsPreview;

  /// “调整大小”拖动期间的视频宽度预览；确认或关闭面板后清掉，回到文档里
  /// 记录的宽度。
  double? _videoWidthPreview;

  // 媒体块因上方段落增删发生列表下标平移时，GlobalKey 迁移会触发本层重建；
  // 缓存内部的重媒体组件实例，只要实际展示输入未变，框架直接跳过整个图片/视频子树。
  Object? _cachedImageInputs;
  Widget? _cachedImageWidget;
  Object? _cachedVideoInputs;
  Widget? _cachedVideoWidget;

  void _previewImageBounds(BoxConstraints? bounds) {
    // 面板路由可能晚于正文卸载才返回，不能更新已经销毁的媒体块。
    if (mounted) setState(() => _imageBoundsPreview = bounds);
  }

  void _previewVideoWidth(double? width) {
    if (mounted) setState(() => _videoWidthPreview = width);
  }

  /// 编辑页的视频菜单动作；只读正文没有菜单（卡片只有导出，小图点按即播）。
  DiaryVideoEmbedMenu? _videoMenu({required bool thumbnail}) {
    final controller = widget.controller;
    if (controller.readOnly) return null;
    return DiaryVideoEmbedMenu(
      thumbnail: thumbnail,
      onToggleThumbnail: () => DiaryImageEmbedActions.setThumbnail(
        controller,
        node: node,
        enabled: !thumbnail,
      ),
      onResize: () => unawaited(_resizeVideo()),
      onDelete: () => DiaryImageEmbedActions.remove(controller, node: node),
    );
  }

  /// 滑条逐帧改本块的宽度预览，确认后一次事务写入；关闭、返回或卸载时清掉
  /// 预览。滑条上限取本块现在的宽度（即正文列宽）。
  Future<void> _resizeVideo() async {
    final controller = widget.controller;
    final box = context.findRenderObject();
    final column = box is RenderBox && box.hasSize
        ? box.size.width
        : MediaQuery.sizeOf(context).width;
    try {
      final width = await showDiaryVideoResizer(
        context,
        current: math.min(diaryVideoWidthLimit(node) ?? column, column),
        maxWidth: column,
        onPreview: _previewVideoWidth,
      );
      if (width != null && !controller.isDisposed) {
        DiaryVideoEmbedActions.resize(controller, node: node, width: width);
      }
    } finally {
      _previewVideoWidth(null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = node.attributes;
    Widget child;
    // 占位说明不响应点按：点在它上面同点在块旁的空白处（DiaryEmbedContent）。
    var ownsTaps = true;
    switch (node.type) {
      case 'image':
        final source = data['url'];
        if (source is! String || source.isEmpty) return const SizedBox.shrink();
        final effectiveFold = diaryImageFoldsLongImage(
          node,
          foldLongImages: widget.foldLongImages,
        );
        final tag = widget.onImageOpen == null
            ? null
            : ImageViewerHeroTag('diary_block', node.id);
        final thumbnail = diaryImageIsThumbnail(node);
        child = Builder(
          builder: (imageContext) => GestureDetector(
            onTap: () {
              // 编辑页的大图也能长按播放实况：点按看图或弹出图片菜单前都先
              // 收掉还在淡出的那段视频。
              unawaited(
                LivePhotoPlaybackController.stopActive(releasePlayer: true),
              );
              final open = widget.onImageOpen;
              if (open != null) {
                open(
                  source,
                  tag == null ? null : _captureImageHero(imageContext, tag),
                );
              } else {
                final menu = widget.onImageMenu;
                if (menu != null) {
                  menu(imageContext, node);
                } else {
                  unawaited(
                    showDiaryImageOptions(
                      imageContext,
                      controller: widget.controller,
                      node: node,
                      source: source,
                      readOnly: widget.controller.readOnly,
                      foldLongImages: widget.foldLongImages,
                      onResizePreview: _previewImageBounds,
                    ),
                  );
                }
              }
            },
            child: ValueListenableBuilder<Set<String>>(
              valueListenable: widget.controller.describingImageNodeIds,
              builder: (BuildContext context, Set<String> describingIds, _) {
                // 大图在只读正文与编辑页都能原位长按播放实况（#539：开着
                // “打开日记时直接编辑”时没有预览页可去）；只有实况照片挂长按，
                // 普通图片的长按照旧交给编辑器选区。小图的长按留给拖动排序
                // （DiaryThumbnailReorderLayer），不抢。
                final allowInlineLivePlayback = !thumbnail;
                final bounds =
                    _imageBoundsPreview ?? diaryImageEmbedBounds(node);
                final aiDescribing = describingIds.contains(node.id);
                final inputs = (
                  source,
                  tag,
                  effectiveFold,
                  thumbnail,
                  allowInlineLivePlayback,
                  widget.videoPlayerFactory,
                  bounds,
                  aiDescribing,
                );
                if (_cachedImageWidget != null &&
                    _cachedImageInputs == inputs) {
                  return _cachedImageWidget!;
                }
                _cachedImageInputs = inputs;
                return _cachedImageWidget = DiaryEmbeddedImage(
                  source: source,
                  heroTag: tag,
                  foldLongImages: effectiveFold,
                  thumbnail: thumbnail,
                  allowInlineLivePlayback: allowInlineLivePlayback,
                  livePhotoPlayerFactory: widget.videoPlayerFactory,
                  bounds: bounds,
                  aiDescribing: aiDescribing,
                );
              },
            ),
          ),
        );
      case 'audio':
        final audio = DiaryAudioAttachment.tryDecode(data);
        if (audio == null) return Text(context.l10n.recordingPlaybackFailed);
        final sessionKey = '${node.id}:${audio.path}';
        child = DiaryAudioPlayer(
          key: ValueKey(sessionKey),
          recording: audio,
          player: widget.audioPlayer,
          session: widget.controller.audioPlaybackSession,
          sessionKey: sessionKey,
          onRename: widget.controller.readOnly
              ? null
              : (name) {
                  final transaction = widget.controller.state.transaction
                    ..updateNode(node, {'name': name.trim()})
                    ..afterSelection = widget.controller.selection;
                  widget.controller.apply(transaction, updateSelection: false);
                },
        );
      case 'video':
        final video = DiaryFileAttachment.tryDecode(data);
        if (video == null) return Text(context.l10n.videoPlaybackFailed);
        final thumbnail = diaryImageIsThumbnail(node);
        final maxWidth = _videoWidthPreview ?? diaryVideoWidthLimit(node);
        final readOnly = widget.controller.readOnly;
        final supportsInline = AppPlatform.supportsInlineVideo;
        final inputs = (
          thumbnail,
          supportsInline,
          video.path,
          video.name,
          video.sizeBytes,
          widget.videoPosters,
          widget.videoPlayerFactory,
          widget.videoExportService,
          widget.fileOpenService,
          maxWidth,
          readOnly,
          widget.controller,
        );
        if (_cachedVideoWidget != null && _cachedVideoInputs == inputs) {
          child = _cachedVideoWidget!;
        } else {
          final menu = _videoMenu(thumbnail: thumbnail);
          _cachedVideoInputs = inputs;
          // 小图只画缓存的一帧，不创建播放器（点按才进全屏播放）。
          // video_player 没有 Linux / Windows 实现：那里换成交给系统播放器的
          // 封面卡片，也不调用播放器工厂（不创建任何原生播放器）。
          child = _cachedVideoWidget = thumbnail
              ? DiaryVideoThumbnailBlock(
                  key: ValueKey(('thumbnail', video.path)),
                  video: video,
                  posters: widget.videoPosters,
                  menu: menu,
                  playerFactory: widget.videoPlayerFactory,
                  exportService: widget.videoExportService,
                  openService: widget.fileOpenService,
                )
              : supportsInline
              ? DiaryVideoPlayer(
                  key: ValueKey(video.path),
                  video: video,
                  playerFactory: widget.videoPlayerFactory,
                  posters: widget.videoPosters,
                  exportService: widget.videoExportService,
                  maxWidth: maxWidth,
                  menu: menu,
                )
              : DiaryVideoPosterCard(
                  key: ValueKey(video.path),
                  video: video,
                  openService: widget.fileOpenService,
                  exportService: widget.videoExportService,
                  maxWidth: maxWidth,
                  menu: menu,
                );
        }
      case 'attachment':
        final file = DiaryFileAttachment.tryDecode(data);
        if (file == null) return Text(context.l10n.attachmentFileMissing);
        child = DiaryAttachmentTile(
          key: ValueKey(file.path),
          attachment: file,
          openService: widget.fileOpenService,
        );
      default:
        // 未识别的旧嵌入仍原样保存，提供一个可选中、可删除的占位。
        ownsTaps = false;
        child = Text(
          context.l10n.diaryEditorUnsupportedBlock,
          style: Theme.of(context).textTheme.bodySmall,
        );
    }
    return buildEmbedSelection(
      widget.controller.state,
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Align(
          alignment: switch (data['align']) {
            'center' => Alignment.center,
            'right' => Alignment.centerRight,
            _ => AlignmentDirectional.centerStart,
          },
          heightFactor: 1,
          child: ownsTaps
              ? DiaryEmbedContent(
                  child: node.type == 'video'
                      ? child
                      : DiaryPlaybackInteractionGuard(child: child),
                )
              : child,
        ),
      ),
    );
  }
}

ImageViewerHero? _captureImageHero(BuildContext context, Object tag) {
  var present = false;
  void visit(Element element) {
    if (element.widget case Hero hero when hero.tag == tag) present = true;
    if (!present) element.visitChildElements(visit);
  }

  context.visitChildElements(visit);
  return present ? ImageViewerHero.capture(context, tag: tag) : null;
}
