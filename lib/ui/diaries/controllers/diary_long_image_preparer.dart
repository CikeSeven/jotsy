import 'dart:async';

import 'package:appflowy_editor/appflowy_editor.dart' as af;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../../../core/database/diary_blocks/diary_blocks_codec.dart';
import '../../../core/database/diary_blocks/diary_blocks_schema.dart';
import '../../../core/database/diary_blocks/diary_link_target.dart';
import '../../../core/database/file_embed_codec.dart';
import '../../../core/services/app_platform.dart';
import '../../../core/services/image_dimensions.dart';
import '../../../core/services/long_image_tile_service.dart';
import '../../../core/services/video_poster_cache.dart';
import '../../notebooks/providers/notebook_providers.dart';
import '../../settings/providers/app_features_provider.dart';
import '../../widgets/long_image/long_image_policy.dart';
import '../models/diary_image_embed_data.dart';
import '../models/time_capsule.dart';
import '../providers/diary_link_providers.dart';
import '../viewmodels/diary_card_view_data.dart';
import 'diary_editor_controller.dart';
import 'diary_toggle_state.dart';

/// 离屏长图导出前的文档快照、轻量媒体预热与链接卡片数据预热。
///
/// - 克隆文档并同步折叠块只读视图状态：保留用户在预览页勾选但尚未防抖落库的
///   待办变更，以及用户在只读页手动展开 / 收起的折叠块状态；同时新建独立的
///   [af.Document]，绝不触碰预览页正在使用的编辑器控制器与 `renderer`；
/// - 预解析可见图片的文件头尺寸（[ImageDimensions]）、长图分片目录
///   （[LongImageTileService]）与视频元信息（[VideoPosterCache.infoOf]），
///   只做轻量磁盘头读取、不解码整张图片像素，从而在离屏树首帧即精确锁定整篇
///   布局高度，杜绝分带渲染过程中的任何高度跳变或错位；
/// - 预热可见 `link_card` 块依赖的 Riverpod 异步查询并保活 `autoDispose`
///   订阅直至长图捕获结束，避免未滚入视口的链接卡片在截图时处于占位态或中途
///   撑高错位。

/// 从预览页当前的 [source] 克隆一份用于长图渲染的独立文档，并同步每个折叠块
/// 当前的只读展开 / 收起状态（[diaryToggleViewCollapsed]）。
af.Document cloneDiaryDocumentForLongImage(af.Document source) {
  final cloned = diaryEditorDocument(encodeDiaryBlocks(source.toJson()));
  _syncToggleViewStates(source.root, cloned.root);
  return cloned;
}

void _syncToggleViewStates(af.Node source, af.Node target) {
  if (source.type == kDiaryBlockToggleList &&
      target.type == kDiaryBlockToggleList) {
    setDiaryToggleViewCollapsed(target, diaryToggleViewCollapsed(source));
  }
  final sourceChildren = source.children;
  final targetChildren = target.children;
  final count = sourceChildren.length < targetChildren.length
      ? sourceChildren.length
      : targetChildren.length;
  for (var i = 0; i < count; i++) {
    _syncToggleViewStates(sourceChildren[i], targetChildren[i]);
  }
}

/// 预热这篇日记在长图中可见的媒体元信息（图片尺寸、长图分片与视频比例）。
///
/// 被已收起折叠块隐藏的节点不会渲染，因此跳过。单条失败会被吞掉，不阻断导出。
Future<void> prewarmDiaryLongImageMedia({
  required af.Document document,
  String? coverSource,
  VideoPosterCache? videoPosters,
}) async {
  final imageSources = <String>{};
  final videoPaths = <String>{};

  _walkVisibleNodes(document.root, (af.Node node) {
    switch (node.type) {
      case kDiaryBlockImage:
        final url = node.attributes['url'];
        if (url is String && url.isNotEmpty && !diaryImageIsThumbnail(node)) {
          imageSources.add(url);
        }
      case kDiaryBlockVideo:
        final video = DiaryFileAttachment.tryDecode(node.attributes);
        if (video != null && !diaryImageIsThumbnail(node)) {
          videoPaths.add(video.path);
        }
    }
  });

  final tasks = <Future<void>>[];
  if (coverSource != null && coverSource.isNotEmpty) {
    tasks.add(_resolveImageDimensionsSafely(coverSource));
  }
  for (final source in imageSources) {
    tasks.add(_prewarmBodyImage(source));
  }
  final posters = videoPosters ?? VideoPosterCache.shared;
  if (AppPlatform.supportsInlineVideo && posters.isSupported) {
    for (final path in videoPaths) {
      tasks.add(
        posters
            .infoOf(path)
            .then<void>((_) {}, onError: (Object _, StackTrace _) {}),
      );
    }
  }
  if (tasks.isNotEmpty) {
    await Future.wait<void>(tasks);
  }
}

/// 预热这篇日记在长图中可见的 `link_card` 块所依赖的 Riverpod 异步 provider，
/// 并返回需在离屏捕获结束前保持打开的订阅列表（防止 `autoDispose` 在离屏子树
/// 挂载前释放已加载结果）。
///
/// 调用方必须在捕获结束后关闭返回的全部 [ProviderSubscription]。单条超时或
/// 异常会被安全吸收，不阻断长图导出。
Future<List<ProviderSubscription<Object?>>> prewarmDiaryLongImageLinks({
  required ProviderContainer container,
  required af.Document document,
  Duration timeout = const Duration(seconds: 5),
}) async {
  final diaryIds = <String>{};
  final notebookIds = <String>{};

  _walkVisibleNodes(document.root, (af.Node node) {
    if (node.type != kDiaryBlockLinkCard) {
      return;
    }
    final target = diaryLinkCardTarget(node.attributes);
    if (target == null) {
      return;
    }
    switch (target.kind) {
      case DiaryLinkKind.diary:
        diaryIds.add(target.id);
      case DiaryLinkKind.notebook:
        notebookIds.add(target.id);
    }
  });

  if (diaryIds.isEmpty && notebookIds.isEmpty) {
    return const <ProviderSubscription<Object?>>[];
  }

  final subscriptions = <ProviderSubscription<Object?>>[];
  final tasks = <Future<void>>[];

  if (diaryIds.isNotEmpty) {
    var needsPrivateIds = false;
    final linkCoverSources = <String>{};
    for (final diaryId in diaryIds) {
      final provider = diaryLinkDiaryProvider(diaryId);
      subscriptions.add(container.listen(provider, (_, __) {}));
      tasks.add(
        _awaitSafely<DiaryWithTags?>(
          () => container.read(provider.future),
          timeout: timeout,
        ).then((DiaryWithTags? linked) {
          final diary = linked?.diary;
          if (diary == null) {
            needsPrivateIds = true;
            return;
          }
          final sealed = TimeCapsuleState.fromFields(
            lockedAt: diary.capsuleLockedAt,
            unlockAt: diary.capsuleUnlockAt,
            now: DateTime.now(),
          ).isLocked;
          if (!sealed) {
            final cover = DiaryCardViewData.of(diary).previewCover;
            if (cover != null && cover.isNotEmpty) {
              linkCoverSources.add(cover);
            }
          }
        }),
      );
    }
    await Future.wait<void>(tasks);
    tasks.clear();

    if (needsPrivateIds) {
      subscriptions.add(container.listen(privateDiaryIdsProvider, (_, __) {}));
      tasks.add(
        _awaitSafely<Set<String>>(
          () => container.read(privateDiaryIdsProvider.future),
          timeout: timeout,
        ),
      );
    }
    for (final cover in linkCoverSources) {
      tasks.add(_resolveImageDimensionsSafely(cover));
    }
  }

  if (notebookIds.isNotEmpty) {
    var notebooksEnabled = true;
    try {
      notebooksEnabled = container.read(appFeaturesProvider).notebooks;
    } catch (_) {}
    subscriptions.add(container.listen(notebooksProvider, (_, __) {}));
    tasks.add(
      _awaitSafely<Object?>(
        () => container.read(notebooksProvider.future),
        timeout: timeout,
      ),
    );
    if (notebooksEnabled) {
      subscriptions.add(
        container.listen(notebookEntryCountsProvider, (_, __) {}),
      );
      tasks.add(
        _awaitSafely<Object?>(
          () => container.read(notebookEntryCountsProvider.future),
          timeout: timeout,
        ),
      );
    }
    await Future.wait<void>(tasks);
    tasks.clear();

    if (notebooksEnabled) {
      final tree = _readSafely(() => container.read(notebookTreeProvider));
      if (tree != null) {
        for (final notebookId in notebookIds) {
          final notebook = tree[notebookId];
          if (notebook != null && (notebook.isSmart || notebook.hasChildren)) {
            final countProvider = computedNotebookCountProvider(notebook.id);
            subscriptions.add(container.listen(countProvider, (_, __) {}));
            tasks.add(
              _awaitSafely<Object?>(
                () => container.read(countProvider.future),
                timeout: timeout,
              ),
            );
          }
        }
      }
    }
  }

  if (tasks.isNotEmpty) {
    await Future.wait<void>(tasks);
  }
  return subscriptions;
}

void _walkVisibleNodes(af.Node node, void Function(af.Node node) visitor) {
  visitor(node);
  // 已收起的折叠块子块在长图里不会渲染，无需预热其内部媒体与链接卡片。
  if (node.type == kDiaryBlockToggleList && diaryToggleViewCollapsed(node)) {
    return;
  }
  for (final child in node.children) {
    _walkVisibleNodes(child, visitor);
  }
}

T? _readSafely<T>(T Function() reader) {
  try {
    return reader();
  } catch (_) {
    return null;
  }
}

Future<T?> _awaitSafely<T>(
  Future<T> Function() loader, {
  required Duration timeout,
}) async {
  try {
    return await loader().timeout(timeout);
  } catch (_) {
    return null;
  }
}

Future<void> _resolveImageDimensionsSafely(String source) async {
  try {
    await ImageDimensions.resolve(source);
  } catch (_) {}
}

Future<void> _prewarmBodyImage(String source) async {
  Size? size;
  try {
    size = await ImageDimensions.resolve(source);
  } catch (_) {
    return;
  }
  if (size == null || !isLongImageSize(size) || !isLocalImageSource(source)) {
    return;
  }
  // 无论长图折叠还是完整显示，都依赖 LongImageTileService 提供的分片（折叠
  // 渲染顶部分片、完整显示按带渲染相交分片）。
  try {
    await LongImageTileService.instance.tilesFor(source);
  } catch (_) {}
}
