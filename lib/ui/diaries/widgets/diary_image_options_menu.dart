import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:appflowy_editor/appflowy_editor.dart' as af;
import '../../widgets/app_modal/app_dialog.dart';
import '../../widgets/app_modal/app_modal_bottom_sheet.dart';
import '../controllers/diary_editor_controller.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:node_diary/core/services/app_platform.dart';
import 'package:node_diary/core/services/image_dimensions.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/diaries/controllers/diary_image_embed_actions.dart';
import 'package:node_diary/ui/diaries/models/diary_image_embed_data.dart';
import 'package:node_diary/ui/diaries/widgets/diary_image_source.dart';
import 'package:node_diary/ui/home/widgets/home_hint_visibility_scope.dart';
import 'package:node_diary/ui/widgets/image_viewer_page.dart';
import 'package:node_diary/ui/widgets/long_image/long_image_policy.dart';

/// 点按正文图片弹出的菜单：查看、显示为小图 / 恢复正常显示（长图提供“完整显示”
/// 与“折叠显示”和“显示为小图”之间的三态切换）、调整大小、设为封面 / 取消封面、
/// 复制、保存到相册、AI 描述图片、删除。
///
/// 取代上游 `ImageOptionsMenu`：上游的“缩放”打开它自带的 PhotoView 页面，
/// 长图在那里只是一条细线，也绕开了看图页的统一入口；这里的“查看”经
/// [openImageViewer] 打开（长图按屏宽竖向滚动）。小图与长图完整展示切换均为
/// 一次事务一步撤销（[DiaryImageEmbedActions.setThumbnail] /
/// [DiaryImageEmbedActions.setLongImageFull]），小图时不提供调整大小，完整
/// 展示的长图只调宽度。设为封面仅在日记编辑页挂接了
/// [DiaryEditorController.imageCoverActions] 且图片来源为本地文件时出现；
/// 复制沿用上游的编辑器内粘贴约定，保存与看图页同一条链路，提示经
/// [HomeHintVisibilityScope.showTrackedSnackBar]。
///
/// [readOnly]（发布页预览等只读正文）时只有查看、复制、保存。图片位置在
/// 点按时从 [node] 取得，菜单期间正文不会被改动。
Future<void> showDiaryImageOptions(
  BuildContext context, {
  required DiaryEditorController controller,
  required af.Node node,
  required String source,
  required bool readOnly,
  bool foldLongImages = true,
  ValueChanged<BoxConstraints?>? onResizePreview,
}) async {
  final l10n = context.l10n;
  final style = diaryImageStyleOf(node);
  final thumbnail = diaryImageIsThumbnail(node);
  final folded = diaryImageFoldsLongImage(node, foldLongImages: foldLongImages);
  final coverActions = !readOnly && _canSetAsCover(source)
      ? controller.imageCoverActions
      : null;
  final isCover = coverActions?.isCover(source) ?? false;
  final describing = controller.describingImageNodeIds.value.contains(node.id);
  final picked = await showAppDialog<_ImageMenuResult>(
    context: context,
    builder: (BuildContext dialogContext) => _DiaryImageOptionsDialog(
      source: source,
      readOnly: readOnly,
      thumbnail: thumbnail,
      folded: folded,
      canSetCover: coverActions != null,
      isCover: isCover,
      describe: !readOnly && controller.aiImageDescriber != null,
      describing: describing,
    ),
  );
  if (picked == null || !context.mounted || controller.isDisposed) {
    return;
  }
  switch (picked.action) {
    case _ImageAction.view:
      unawaited(
        openImageViewer(
          context,
          items: <ImageViewerItem>[ImageViewerItem(source: source)],
          initialIndex: 0,
        ),
      );
    case _ImageAction.longFull:
      DiaryImageEmbedActions.setLongImageFull(
        controller,
        node: node,
        enabled: true,
        defaultFoldLongImages: foldLongImages,
      );
    case _ImageAction.longFold:
      DiaryImageEmbedActions.setLongImageFull(
        controller,
        node: node,
        enabled: false,
        defaultFoldLongImages: foldLongImages,
      );
    case _ImageAction.thumbnail:
      DiaryImageEmbedActions.setThumbnail(
        controller,
        node: node,
        enabled: !thumbnail,
      );
    case _ImageAction.resize:
      await _showResizer(
        context,
        controller,
        node: node,
        style: style,
        widthOnly: picked.isLong && !folded,
        onPreview: onResizePreview,
      );
    case _ImageAction.setCover:
      await controller.imageCoverActions?.onSetCover(source);
    case _ImageAction.clearCover:
      controller.imageCoverActions?.onClearCover();
    case _ImageAction.copy:
      await DiaryImageEmbedActions.copy(
        controller,
        source: source,
        data: node.attributes,
      );
    case _ImageAction.save:
      final hint = await DiaryImageEmbedActions.saveToGallery(source, l10n);
      if (hint != null && context.mounted) {
        HomeHintVisibilityScope.showTrackedSnackBar(
          context: context,
          snackBar: SnackBar(
            content: Text(hint),
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 2),
          ),
        );
      }
    case _ImageAction.delete:
      DiaryImageEmbedActions.remove(controller, node: node);
    case _ImageAction.stopDescribe:
      controller.stopAiImageDescriber?.call(node.id);
    case _ImageAction.describe:
      final targetId = node.id;
      final text = await controller.aiImageDescriber?.call(
        source,
        nodeId: targetId,
      );
      if (text == null || controller.isDisposed || controller.readOnly) return;
      // 描述作为图片下方的一段文字，一次事务、一步撤销；按节点 id 找回最新位置，
      // 防止等待期间用户在图片上方插入段落导致路径变化。
      af.Node? current;
      for (final item in walkDiaryEditorNodes(controller.document)) {
        if (item.id == targetId) {
          current = item;
          break;
        }
      }
      current ??= controller.document.nodeAtPath(node.path);
      if (current == null) return;
      final insertPath = current.path.next;
      final transaction = controller.state.transaction
        ..insertNode(insertPath, af.paragraphNode(text: text))
        ..afterSelection = af.Selection.collapsed(
          af.Position(path: insertPath, offset: text.length),
        );
      controller.apply(transaction);
      // insertNode 默认会深拷贝并生成新节点 id，必须在 apply 之后从文档取真实 id。
      final insertedId = controller.document.nodeAtPath(insertPath)?.id;
      final insertedRevision = controller.revision;
      if (context.mounted) {
        unawaited(
          HomeHintVisibilityScope.showTrackedSnackBar(
            context: context,
            snackBar: SnackBar(
              persist: false,
              content: Text(l10n.aiImageDescribed),
              action: SnackBarAction(
                label: l10n.commonUndo,
                onPressed: () {
                  if (controller.isDisposed || controller.readOnly) return;
                  if (controller.revision == insertedRevision) {
                    controller.undo();
                    return;
                  }
                  // 插入之后用户已继续编辑正文：绝不调用全局 undo（会误撤最新编辑），
                  // 只精准移除本次插入且尚未被改写的那一段描述，并同步平移后续选区路径。
                  if (insertedId == null) return;
                  for (final item in walkDiaryEditorNodes(
                    controller.document,
                  )) {
                    if (item.id == insertedId) {
                      if (item.parent != null &&
                          item.delta?.toPlainText() == text) {
                        final path = item.path;
                        final root = controller.document.root;
                        final needsBlank =
                            item.parent == root && root.children.length == 1;
                        final removeTx = controller.state.transaction
                          ..deleteNode(item);
                        if (needsBlank) {
                          removeTx.insertNode(path, af.paragraphNode());
                        }
                        final sel = controller.selection;
                        if (sel == null) {
                          controller.apply(removeTx, updateSelection: false);
                        } else {
                          bool touchesRemoved(af.Path p) =>
                              path.equals(p) || path.isAncestorOf(p);
                          if (touchesRemoved(sel.start.path) ||
                              touchesRemoved(sel.end.path)) {
                            if (needsBlank) {
                              removeTx.afterSelection = af.Selection.collapsed(
                                af.Position(path: path),
                              );
                            } else if (item.previous case final prev?) {
                              removeTx.afterSelection = af.Selection.collapsed(
                                af.Position(
                                  path: prev.path,
                                  offset: prev.delta?.length ?? 0,
                                ),
                              );
                            } else if (item.next case final next?) {
                              removeTx.afterSelection = af.Selection.collapsed(
                                af.Position(
                                  path: af.transformPath(path, next.path, -1),
                                ),
                              );
                            }
                          } else {
                            removeTx.afterSelection = af.Selection(
                              start: sel.start.copyWith(
                                path: af.transformPath(
                                  path,
                                  sel.start.path,
                                  -1,
                                ),
                              ),
                              end: sel.end.copyWith(
                                path: af.transformPath(path, sel.end.path, -1),
                              ),
                            );
                          }
                          controller.apply(removeTx);
                        }
                      }
                      break;
                    }
                  }
                },
              ),
            ),
          ),
        );
      }
  }
}

/// 滑条逐帧更新原位图片的显示约束，不触发正文保存或堆积撤销记录。
/// 确认后一次事务提交；取消、返回或卸载时清除预览，恢复文档里的原尺寸。
Future<void> _showResizer(
  BuildContext context,
  DiaryEditorController controller, {
  required af.Node node,
  required String? style,
  required bool widthOnly,
  required ValueChanged<BoxConstraints?>? onPreview,
}) async {
  final bounds = diaryImageEmbedBounds(node);
  final screen = MediaQuery.sizeOf(context);
  var width = bounds.maxWidth.isFinite
      ? math.min(bounds.maxWidth, screen.width)
      : screen.width;
  var height = bounds.maxHeight.isFinite
      ? math.min(bounds.maxHeight, screen.height)
      : screen.height;
  try {
    final result =
        await showAppModalBottomSheet<({double width, double? height})>(
          context: context,
          showDragHandle: true,
          builder: (context) => StatefulBuilder(
            builder: (context, setState) => SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      context.l10n.diaryImageMenuResize,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 16),
                    Text(context.l10n.diaryEditorImageWidth),
                    Slider(
                      value: width.clamp(24, screen.width),
                      min: 24,
                      max: screen.width,
                      label: '${width.round()}',
                      onChanged: (value) {
                        setState(() => width = value);
                        onPreview?.call(
                          BoxConstraints(
                            maxWidth: width,
                            maxHeight: widthOnly ? bounds.maxHeight : height,
                          ),
                        );
                      },
                    ),
                    if (!widthOnly) ...[
                      Text(context.l10n.diaryEditorImageHeight),
                      Slider(
                        value: height.clamp(24, screen.height),
                        min: 24,
                        max: screen.height,
                        label: '${height.round()}',
                        onChanged: (value) {
                          setState(() => height = value);
                          onPreview?.call(
                            BoxConstraints(maxWidth: width, maxHeight: height),
                          );
                        },
                      ),
                    ],
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton(
                        onPressed: () =>
                            Navigator.pop<({double width, double? height})>(
                              context,
                              (width: width, height: widthOnly ? null : height),
                            ),
                        child: Text(context.l10n.commonConfirm),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
    if (result != null && !controller.isDisposed) {
      DiaryImageEmbedActions.resize(
        controller,
        node: node,
        style: style,
        width: result.width,
        height: result.height,
      );
    }
  } finally {
    onPreview?.call(null);
  }
}

/// 只有本机文件路径可以经 `DiaryCoverStorageService` 入库设为封面；应用内置
/// 资源（`asset:`）、网络图片与内嵌 `data:` URI 不能拷贝为封面，菜单不显示该项。
bool _canSetAsCover(String source) {
  final trimmed = source.trim();
  if (trimmed.isEmpty ||
      trimmed.startsWith(diaryAssetImageScheme) ||
      trimmed.startsWith('data:')) {
    return false;
  }
  return isLocalImageSource(trimmed);
}

enum _ImageAction {
  view,
  longFull,
  longFold,
  thumbnail,
  resize,
  setCover,
  clearCover,
  copy,
  save,
  describe,
  stopDescribe,
  delete,
}

typedef _ImageMenuResult = ({_ImageAction action, bool isLong});

class _DiaryImageOptionsDialog extends StatefulWidget {
  const _DiaryImageOptionsDialog({
    required this.source,
    required this.readOnly,
    required this.thumbnail,
    required this.folded,
    required this.canSetCover,
    required this.isCover,
    required this.describe,
    required this.describing,
  });

  final String source;
  final bool readOnly;

  /// 图片当前是否为小图：决定切换项的文字，小图时不显示“调整大小”（小图
  /// 尺寸固定，宽高上限不生效，调了也看不出来）。
  final bool thumbnail;

  /// 长图当前（非小图时）是否处于折叠态。
  final bool folded;

  /// 是否显示“设为封面 / 取消封面”（日记编辑页且为本地图片）。
  final bool canSetCover;

  /// 这张图片是否已是当前日记封面。
  final bool isCover;

  /// 显示“AI 描述图片”（图片理解可用的编辑页）。
  final bool describe;

  /// 该张图片正在由 AI 描述中：切换为“停止描述图片”防重并可中止。
  final bool describing;

  @override
  State<_DiaryImageOptionsDialog> createState() =>
      _DiaryImageOptionsDialogState();
}

class _DiaryImageOptionsDialogState extends State<_DiaryImageOptionsDialog> {
  late bool _isLong;

  @override
  void initState() {
    super.initState();
    final cached = ImageDimensions.peek(widget.source);
    _isLong = cached != null && isLongImageSize(cached);
    // 同步先弹出菜单，若小图尚未读出过编码头则异步补查一次并在命中长图时更新。
    if (!widget.readOnly && !ImageDimensions.isResolved(widget.source)) {
      unawaited(
        ImageDimensions.resolve(widget.source).then((size) {
          final long = size != null && isLongImageSize(size);
          if (mounted && long != _isLong) {
            setState(() => _isLong = long);
          }
        }),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colorScheme = Theme.of(context).colorScheme;
    final readOnly = widget.readOnly;
    final thumbnail = widget.thumbnail;
    final folded = widget.folded;
    final isLong = _isLong;
    final describe = widget.describe;
    Widget item(
      _ImageAction action,
      FaIconData icon,
      String label, {
      Color? color,
    }) {
      return ListTile(
        leading: SizedBox(
          width: 24,
          child: Center(child: FaIcon(icon, size: 18, color: color)),
        ),
        title: Text(
          label,
          style: color == null ? null : TextStyle(color: color),
        ),
        onTap: () => Navigator.of(
          context,
        ).pop<_ImageMenuResult>((action: action, isLong: isLong)),
      );
    }

    return SimpleDialog(
      title: Text(l10n.diaryImageMenuTitle),
      children: <Widget>[
        item(
          _ImageAction.view,
          FontAwesomeIcons.expand,
          l10n.diaryImageMenuView,
        ),
        if (!readOnly && isLong) ...<Widget>[
          if (thumbnail || folded)
            item(
              _ImageAction.longFull,
              FontAwesomeIcons.arrowsUpDown,
              l10n.diaryImageMenuLongFull,
            ),
          if (thumbnail || !folded)
            item(
              _ImageAction.longFold,
              FontAwesomeIcons.downLeftAndUpRightToCenter,
              l10n.diaryImageMenuLongFold,
            ),
          if (!thumbnail)
            item(
              _ImageAction.thumbnail,
              FontAwesomeIcons.compress,
              l10n.diaryImageMenuThumbnail,
            ),
        ] else if (!readOnly)
          item(
            _ImageAction.thumbnail,
            thumbnail ? FontAwesomeIcons.image : FontAwesomeIcons.compress,
            thumbnail
                ? l10n.diaryImageMenuFullSize
                : l10n.diaryImageMenuThumbnail,
          ),
        if (!readOnly && !thumbnail)
          item(
            _ImageAction.resize,
            FontAwesomeIcons.upRightAndDownLeftFromCenter,
            l10n.diaryImageMenuResize,
          ),
        if (widget.canSetCover)
          item(
            widget.isCover ? _ImageAction.clearCover : _ImageAction.setCover,
            widget.isCover ? FontAwesomeIcons.xmark : FontAwesomeIcons.panorama,
            widget.isCover
                ? l10n.diaryImageMenuClearCover
                : l10n.diaryImageMenuSetCover,
          ),
        item(_ImageAction.copy, FontAwesomeIcons.copy, l10n.diaryImageMenuCopy),
        item(
          _ImageAction.save,
          FontAwesomeIcons.download,
          // 桌面没有相册：同一动作弹出“另存为…”对话框。
          AppPlatform.savesImagesToGallery
              ? l10n.imageViewerSaveToGallery
              : l10n.desktopSaveAs,
        ),
        if (describe)
          item(
            widget.describing
                ? _ImageAction.stopDescribe
                : _ImageAction.describe,
            widget.describing
                ? FontAwesomeIcons.stop
                : FontAwesomeIcons.wandMagicSparkles,
            widget.describing
                ? l10n.aiImageStopDescribing
                : l10n.aiImageDescribe,
          ),
        if (!readOnly)
          item(
            _ImageAction.delete,
            FontAwesomeIcons.trashCan,
            l10n.commonDelete,
            color: colorScheme.error,
          ),
      ],
    );
  }
}
