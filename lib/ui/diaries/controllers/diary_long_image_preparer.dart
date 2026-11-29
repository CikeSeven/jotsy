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
import '../../../core/services/storage/storage_usage_models.dart';
import '../../../core/services/video_poster_cache.dart';
import '../../notebooks/providers/notebook_providers.dart';
import '../../notebooks/viewmodels/notebook_tree.dart';
import '../../settings/providers/app_features_provider.dart';
import '../../widgets/long_image/long_image_policy.dart';
import '../../widgets/long_image/tiled_boundary_capture.dart';
import '../models/diary_image_embed_data.dart';
import '../providers/diary_link_providers.dart';
import '../widgets/diary_link/diary_link_card_snapshot.dart';
import 'diary_editor_controller.dart';
import 'diary_toggle_state.dart';

/// 离屏长图导出前的文档快照、轻量媒体预热与链接卡片数据预热。
///
/// - 克隆文档并同步折叠块只读视图状态：保留用户在预览页勾选但尚未防抖落库的
///   待办变更，以及用户在只读页手动展开 / 收起的折叠块状态；同时新建独立的
///   [af.Document]，绝不触碰预览页正在使用的编辑器控制器与 `renderer`；
/// - 预解析可见图片（含小图）的文件头尺寸（[ImageDimensions]）、非小图长图
///   分片目录（[LongImageTileService]）与视频元信息（[VideoPosterCache.infoOf]），
///   受整体超时与取消信号保护，并将全部已测出的尺寸与视频元信息钉进本次导出
///   的会话快照（不受全局 512 / 256 LRU 淘汰影响），从而在离屏树首帧即精确
///   锁定整篇布局高度；
/// - 预热可见 `link_card` 块依赖的 Riverpod 异步查询并冻结为不可变的
///   [DiaryLinkCardSnapshot]，预热结束后立即释放临时订阅，保证即使超时或后台
///   数据到达也绝不在分带中途改变卡片高度。

/// 本次离屏长图导出预热阶段收集的会话级媒体元信息快照。
///
/// 独立于全局 LRU 缓存（[ImageDimensions] 512、[VideoPosterCache] 256），
/// 保证单篇包含超过 512 张不同图片或大量视频的日记在预布局阶段全部同步命中
/// 精确尺寸，不因前序条目被淘汰而在分带激活时撑高内容导致末尾被截断。
@immutable
class DiaryLongImageMediaSnapshot {
  const DiaryLongImageMediaSnapshot({
    this.imageDimensions = const <String, Size?>{},
    this.videoInfos = const <String, StorageVideoInfo>{},
  });

  /// 本次预热测出的全部图片原始尺寸（含读取失败 / 无法解码的 null）。
  final Map<String, Size?> imageDimensions;

  /// 本次预热测出的全部视频元信息（宽高与时长）。
  final Map<String, StorageVideoInfo> videoInfos;
}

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

/// 预热这篇日记在长图中可见的媒体元信息（图片尺寸、长图分片与视频比例），
/// 返回钉住本次会话全部结果的 [DiaryLongImageMediaSnapshot]。
///
/// 小图仅做文件头尺寸探测（用于提前识别缺失 / 损坏 / 桌面 HEIF，使预布局锁定
/// 真实错误卡高度），不触发长图切片。被已收起折叠块隐藏的节点不会渲染，跳过。
///
/// 整个预热受 [timeout] 与 [isCancelled] 约束：
/// - 若 [isCancelled] 变为 true，立即抛出 [LongImageCaptureCancelledException]；
/// - 若某个视频元信息探测或原生切片请求卡住，到达 [timeout] 后立刻停止等待并
///   返回已经完成的元信息快照，绝不让加载遮罩无限卡死。
Future<DiaryLongImageMediaSnapshot> prewarmDiaryLongImageMedia({
  required af.Document document,
  String? coverSource,
  VideoPosterCache? videoPosters,
  Duration timeout = const Duration(seconds: 10),
  bool Function()? isCancelled,
}) async {
  if (isCancelled?.call() ?? false) {
    throw const LongImageCaptureCancelledException();
  }
  final bodyImageSources = <String>{};
  final thumbnailImageSources = <String>{};
  final videoPaths = <String>{};

  _walkVisibleNodes(document.root, (af.Node node) {
    switch (node.type) {
      case kDiaryBlockImage:
        final url = node.attributes['url'];
        if (url is String && url.isNotEmpty) {
          if (diaryImageIsThumbnail(node)) {
            thumbnailImageSources.add(url);
          } else {
            bodyImageSources.add(url);
          }
        }
      case kDiaryBlockVideo:
        final video = DiaryFileAttachment.tryDecode(node.attributes);
        if (video != null && !diaryImageIsThumbnail(node)) {
          videoPaths.add(video.path);
        }
    }
  });

  final pinnedDimensions = <String, Size?>{};
  final pinnedVideoInfos = <String, StorageVideoInfo>{};
  final tasks = <Future<void>>[];

  if (coverSource != null && coverSource.isNotEmpty) {
    tasks.add(_resolveImageDimensionsSafely(coverSource, pinnedDimensions));
  }
  for (final source in bodyImageSources) {
    tasks.add(
      _prewarmBodyImage(source, pinnedDimensions, isCancelled: isCancelled),
    );
  }
  for (final source in thumbnailImageSources) {
    if (!bodyImageSources.contains(source)) {
      tasks.add(_resolveImageDimensionsSafely(source, pinnedDimensions));
    }
  }
  final posters = videoPosters ?? VideoPosterCache.shared;
  if (AppPlatform.supportsInlineVideo && posters.isSupported) {
    for (final path in videoPaths) {
      tasks.add(
        posters.infoOf(path).then<void>((StorageVideoInfo? info) {
          if (info != null) {
            pinnedVideoInfos[path] = info;
          }
        }, onError: (Object _, StackTrace _) {}),
      );
    }
  }

  if (tasks.isNotEmpty) {
    final deadline = _CancellableDeadline(
      timeout: timeout,
      isCancelled: isCancelled,
    );
    try {
      await deadline.awaitWork(Future.wait<void>(tasks));
    } finally {
      deadline.dispose();
    }
  }

  return DiaryLongImageMediaSnapshot(
    imageDimensions: Map<String, Size?>.unmodifiable(pinnedDimensions),
    videoInfos: Map<String, StorageVideoInfo>.unmodifiable(pinnedVideoInfos),
  );
}

/// 预热这篇日记在长图中可见的 `link_card` 块所依赖的 Riverpod 异步 provider，
/// 并在返回前将当前可见结果冻结为不可变的 [DiaryLinkCardSnapshot]，同时立即
/// 关闭所有临时订阅。
///
/// 无论预热正常完成还是达到 [timeout]，整次长图导出都会只读取这份静态快照，
/// 不再监听实时数据库流；因此即使某条链接卡片在首带写出后才收到新数据，卡片
/// 高度也不会变化，杜绝后续条带拼接错位。若 [isCancelled] 触发，则立即关闭
/// 已打开订阅并抛出 [LongImageCaptureCancelledException]。
Future<DiaryLinkCardSnapshot> prewarmDiaryLongImageLinks({
  required ProviderContainer container,
  required af.Document document,
  Duration timeout = const Duration(seconds: 5),
  bool Function()? isCancelled,
}) async {
  if (isCancelled?.call() ?? false) {
    throw const LongImageCaptureCancelledException();
  }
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
    return DiaryLinkCardSnapshot.empty();
  }

  final subscriptions = <ProviderSubscription<Object?>>[];
  final deadline = _CancellableDeadline(
    timeout: timeout,
    isCancelled: isCancelled,
  );

  final frozenDiaries = <String, AsyncValue<DiaryWithTags?>>{};
  var frozenPrivateIds = const <String>{};
  var notebooksEnabled = true;
  NotebookTree? frozenTree;
  var frozenCounts = const <String, int>{};
  final frozenComputedCounts = <String, int?>{};

  try {
    if (diaryIds.isNotEmpty) {
      final diaryTasks = <Future<void>>[];
      for (final diaryId in diaryIds) {
        final provider = diaryLinkDiaryProvider(diaryId);
        subscriptions.add(container.listen(provider, (_, __) {}));
        diaryTasks.add(
          _loadIgnoringError(() => container.read(provider.future)),
        );
      }
      await deadline.awaitWork(Future.wait<void>(diaryTasks));

      var needsPrivateIds = false;
      for (final diaryId in diaryIds) {
        final state = _readSafely(
          () => container.read(diaryLinkDiaryProvider(diaryId)),
        );
        if (state != null && state.hasValue) {
          frozenDiaries[diaryId] = AsyncValue<DiaryWithTags?>.data(state.value);
          if (state.value?.diary == null) {
            needsPrivateIds = true;
          }
        } else {
          frozenDiaries[diaryId] = const AsyncValue<DiaryWithTags?>.loading();
        }
      }

      if (needsPrivateIds) {
        subscriptions.add(
          container.listen(privateDiaryIdsProvider, (_, __) {}),
        );
        if (!deadline.isTimedOut) {
          await deadline.awaitWork(
            _loadIgnoringError(
              () => container.read(privateDiaryIdsProvider.future),
            ),
          );
        }
        frozenPrivateIds = Set<String>.unmodifiable(
          _readSafely(() => container.read(privateDiaryIdsProvider).value) ??
              const <String>{},
        );
      }
    }

    if (notebookIds.isNotEmpty) {
      notebooksEnabled =
          _readSafely(() => container.read(appFeaturesProvider).notebooks) ??
          true;
      subscriptions.add(container.listen(notebooksProvider, (_, __) {}));
      final notebookTasks = <Future<void>>[
        _loadIgnoringError(() => container.read(notebooksProvider.future)),
      ];
      if (notebooksEnabled) {
        subscriptions.add(
          container.listen(notebookEntryCountsProvider, (_, __) {}),
        );
        notebookTasks.add(
          _loadIgnoringError(
            () => container.read(notebookEntryCountsProvider.future),
          ),
        );
      }
      await deadline.awaitWork(Future.wait<void>(notebookTasks));

      frozenTree = _readSafely(() => container.read(notebookTreeProvider));
      if (notebooksEnabled) {
        frozenCounts = Map<String, int>.unmodifiable(
          _readSafely(
                () => container.read(notebookEntryCountsProvider).value,
              ) ??
              const <String, int>{},
        );
        if (frozenTree != null && !deadline.isTimedOut) {
          final computedIds = <String>[];
          final countTasks = <Future<void>>[];
          for (final notebookId in notebookIds) {
            final notebook = frozenTree[notebookId];
            if (notebook != null &&
                (notebook.isSmart || notebook.hasChildren)) {
              computedIds.add(notebook.id);
              final countProvider = computedNotebookCountProvider(notebook.id);
              subscriptions.add(container.listen(countProvider, (_, __) {}));
              countTasks.add(
                _loadIgnoringError(() => container.read(countProvider.future)),
              );
            }
          }
          if (countTasks.isNotEmpty) {
            await deadline.awaitWork(Future.wait<void>(countTasks));
            for (final id in computedIds) {
              frozenComputedCounts[id] = _readSafely(
                () => container.read(computedNotebookCountProvider(id)).value,
              );
            }
          }
        }
      }
    }

    return DiaryLinkCardSnapshot(
      now: DateTime.now(),
      diaries: Map<String, AsyncValue<DiaryWithTags?>>.unmodifiable(
        frozenDiaries,
      ),
      privateDiaryIds: frozenPrivateIds,
      notebooksEnabled: notebooksEnabled,
      notebookTree: frozenTree,
      notebookEntryCounts: frozenCounts,
      computedNotebookCounts: Map<String, int?>.unmodifiable(
        frozenComputedCounts,
      ),
    );
  } finally {
    deadline.dispose();
    for (final subscription in subscriptions) {
      subscription.close();
    }
  }
}

/// 跨多阶段共享的超时与取消协调器：
/// - 单一定时器精确约束整段预热的最大等待时长（在生产时钟与测试 FakeAsync
///   下均表现一致）；
/// - 取消轮询在宿主卸载或外部取消后 ≤ 50ms 立即抛出
///   [LongImageCaptureCancelledException]，不等待挂起的底层 Future。
class _CancellableDeadline {
  _CancellableDeadline({
    required Duration timeout,
    required bool Function()? isCancelled,
  }) : _isCancelled = isCancelled {
    if (timeout <= Duration.zero) {
      _timedOut = true;
      _timeoutCompleter.complete();
    } else {
      _timeoutTimer = Timer(timeout, () {
        _timedOut = true;
        if (!_timeoutCompleter.isCompleted) {
          _timeoutCompleter.complete();
        }
      });
    }
    if (isCancelled != null) {
      if (isCancelled()) {
        _cancelled = true;
        _cancelCompleter.complete();
      } else {
        _cancelTimer = Timer.periodic(const Duration(milliseconds: 50), (_) {
          if (!_cancelled && isCancelled()) {
            _cancelled = true;
            _cancelTimer?.cancel();
            if (!_cancelCompleter.isCompleted) {
              _cancelCompleter.complete();
            }
          }
        });
      }
    }
  }

  final bool Function()? _isCancelled;
  final Completer<void> _timeoutCompleter = Completer<void>();
  final Completer<void> _cancelCompleter = Completer<void>();
  Timer? _timeoutTimer;
  Timer? _cancelTimer;
  bool _timedOut = false;
  bool _cancelled = false;

  bool get isTimedOut => _timedOut;

  void _checkCancelled() {
    if (_cancelled || (_isCancelled?.call() ?? false)) {
      _cancelled = true;
      throw const LongImageCaptureCancelledException();
    }
  }

  Future<void> awaitWork(Future<void> work) async {
    // 先为底层异步任务挂上静默收尾，防止超时/取消提前返回后出现未捕获异常。
    final safeWork = work.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    _checkCancelled();
    if (_timedOut) {
      return;
    }
    final done = Completer<void>();
    void finish() {
      if (!done.isCompleted) {
        done.complete();
      }
    }

    safeWork.whenComplete(finish);
    _timeoutCompleter.future.whenComplete(finish);
    if (_isCancelled != null) {
      _cancelCompleter.future.whenComplete(() {
        if (!done.isCompleted) {
          done.completeError(const LongImageCaptureCancelledException());
        }
      });
    }
    await done.future;
    _checkCancelled();
  }

  void dispose() {
    _timeoutTimer?.cancel();
    _cancelTimer?.cancel();
  }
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

T? _readSafely<T>(T? Function() reader) {
  try {
    return reader();
  } catch (_) {
    return null;
  }
}

Future<void> _loadIgnoringError<T>(Future<T> Function() loader) async {
  try {
    await loader();
  } catch (_) {}
}

Future<void> _resolveImageDimensionsSafely(
  String source,
  Map<String, Size?> pinnedDimensions,
) async {
  try {
    pinnedDimensions[source] = await ImageDimensions.resolve(source);
  } catch (_) {
    pinnedDimensions[source] = null;
  }
}

Future<void> _prewarmBodyImage(
  String source,
  Map<String, Size?> pinnedDimensions, {
  bool Function()? isCancelled,
}) async {
  Size? size;
  try {
    size = await ImageDimensions.resolve(source);
    pinnedDimensions[source] = size;
  } catch (_) {
    pinnedDimensions[source] = null;
    return;
  }
  if ((isCancelled?.call() ?? false) ||
      size == null ||
      !isLongImageSize(size) ||
      !isLocalImageSource(source)) {
    return;
  }
  // 无论长图折叠还是完整显示，都依赖 LongImageTileService 提供的分片（折叠
  // 渲染顶部分片、完整显示按带渲染相交分片）。
  try {
    await LongImageTileService.instance.tilesFor(source);
  } catch (_) {}
}
