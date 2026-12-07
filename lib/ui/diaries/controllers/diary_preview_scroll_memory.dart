// 预览页（[DiaryPreviewView]）的滚动位置记忆状态机。
//
// 输入：预览页的滚动控制器、正文控制器、生命周期事件（首次绑定、详情刷新状态、
// 路由覆盖/返回、滚动与度量通知）以及共享的 [DiaryScrollMemoryStore]。
// 输出：静默恢复滚动位置（跳转期间同步持有浮岛顶栏隐藏锁，防止误收起顶栏）并
// 节流 / 落盘记录最新位置。
// 副作用：驱动预览页滚动视图与写入 [DiaryScrollMemoryStore]。
//
// 核心时序约定：
// 1. 恢复尚未落定时绝不向存储回写，避免内联正文首帧高度为 1px 时把旧位置覆写成顶部；
// 2. 用户开始手势拖动立即中止待完成的恢复与返回刷新等待，永不与用户抢滚动；
// 3. 从编辑页返回时挂起至本次详情刷新完成（`detailAsync.isLoading == false`，
//    不设固定超时），待新版正文绑定后再按块锚点对齐，避免高耗时查询导致按旧正文错位。

import 'dart:async';

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../../widgets/floating_top_bar/floating_top_bar_host.dart';
import '../models/diary_scroll_position.dart';
import '../providers/diary_scroll_position_provider.dart';
import '../widgets/diary_editor/diary_sliver_page.dart';
import 'diary_editor_controller.dart';
import 'diary_scroll_position_capture.dart';

const Duration _scrollCaptureThrottle = Duration(milliseconds: 200);
const int _maxPreviewRestoreAttempts = 12;

/// 预览页（[DiaryPreviewView]）的滚动记忆状态机。
class DiaryPreviewScrollMemory {
  DiaryPreviewScrollMemory({
    required this.diaryId,
    required this.scrollController,
    required this.readEditorController,
    required this.readStore,
    required this.readEnabled,
    required this.readSuppressed,
    required this.readTopBarContext,
    required this.isMounted,
    this.hasInitialFind = false,
  });

  final String diaryId;
  final ScrollController scrollController;
  final DiaryEditorController? Function() readEditorController;
  final DiaryScrollMemoryStore Function() readStore;
  final bool Function() readEnabled;
  final bool Function() readSuppressed;
  final BuildContext? Function() readTopBarContext;
  final bool Function() isMounted;
  final bool hasInitialFind;

  final Object _writer = Object();
  int _lastSeenRevision = 0;
  DiaryScrollPosition? _pendingRestore;
  // 刚从上层路由（编辑页、面板等）回到最上层，尚未在本次构建里核对详情刷新状态。
  bool _returningFromOverlay = false;
  // 本次返回已确认存在详情刷新（从编辑页返回或已观测到 detailAsync.isLoading）：
  // 一直等到刷新结束再按新版正文对齐，期间屏蔽旧文档采样回写，用户拖动则立即取消。
  bool _waitingForRefreshEnd = false;
  // 另一端（通常是编辑页）在返回期间更新过存储修订号（含滚回顶端）。
  bool _pendingReturnAlign = false;
  // 本次返回期间正文内容实际发生了变更。
  bool _sawContentChangeSinceReturn = false;
  // 正文重载后至少复核一帧布局，确保内联正文已上报新高度再结束恢复。
  bool _requireLayoutConfirm = false;
  int _restoreAttempts = 0;
  bool _restoreScheduled = false;
  bool _reanchoring = false;
  int _restoreGeneration = 0;
  bool _active = true;
  bool _hasSettledInitial = false;
  bool _routeWasCurrent = true;
  bool _disposed = false;
  Timer? _throttleTimer;
  bool _postFrameCaptureScheduled = false;

  /// 页面可见性变化（例如翻页器离屏缓存页的 `TickerMode` 启停）：
  /// 离屏邻页暂停恢复滚动位置，避免预构建超长邻页时在后台强行布局目标位置；
  /// 一旦滑入可见立即续行恢复。
  void onActiveChanged(bool active) {
    if (_disposed || active == _active) return;
    _active = active;
    if (!active) {
      if (_reanchoring) {
        _restoreGeneration += 1;
      }
      return;
    }
    if (_pendingRestore != null) {
      _scheduleRestoreAttempt();
    }
  }

  /// 正文控制器首次绑定或因外部编辑重建时调用。
  void onControllerBound({
    required bool isInitial,
    required bool contentChanged,
  }) {
    if (_disposed) return;
    if (isInitial) {
      final entry = readStore().entryOf(diaryId);
      _lastSeenRevision = entry.revision;
      if (readEnabled() && !hasInitialFind && entry.position != null) {
        _startRestore(entry.position!);
      } else {
        _hasSettledInitial = true;
      }
      return;
    }
    if (contentChanged && (_waitingForRefreshEnd || _returningFromOverlay)) {
      _sawContentChangeSinceReturn = true;
    }
  }

  /// 页面被其他路由盖住或回到最上层时调用（涵盖顶栏编辑、双击编辑与桌面 Enter）。
  void onRouteCurrentChanged(bool current) {
    if (_disposed || current == _routeWasCurrent) return;
    _routeWasCurrent = current;
    if (!current) {
      captureNow(flush: true);
      return;
    }
    if (!readEnabled() || readSuppressed()) return;
    _returningFromOverlay = true;
    _checkStoreChangedByOther();
  }

  /// 即将从预览页推入编辑页：先同步落盘当前位置，确保编辑页首帧即拿到最新锚点。
  void onBeforeOpenEditor() {
    if (_disposed) return;
    captureNow(flush: true);
  }

  /// 从编辑页返回：`openDiaryEditorFromPreview` 返回前已触发
  /// `invalidate(diaryDetailProvider)`，标记等待本次刷新完成后再对齐。
  void onReturnedFromEditor() {
    if (_disposed || !readEnabled() || readSuppressed()) return;
    _returningFromOverlay = true;
    _waitingForRefreshEnd = true;
    _checkStoreChangedByOther();
  }

  /// 预览页构建时同步本次 `diaryDetailProvider` 的刷新状态（在 `_bindController` 之后调用）。
  void onDetailBuild({required bool isLoading, required bool hasDetail}) {
    if (_disposed) return;
    if (!_waitingForRefreshEnd && !_returningFromOverlay) return;
    if (!readEnabled() || readSuppressed()) {
      _clearReturnState();
      return;
    }
    if (isLoading) {
      // 详情刷新仍在执行（无论耗时多久）：继续挂起，等新版正文到达后再对齐。
      _waitingForRefreshEnd = true;
      return;
    }

    _checkStoreChangedByOther();
    final waitedForRefresh = _waitingForRefreshEnd;
    final contentChanged = _sawContentChangeSinceReturn;
    final positionChanged = _pendingReturnAlign;
    _clearReturnState();

    if (!hasDetail ||
        (!positionChanged && !contentChanged && !waitedForRefresh)) {
      return;
    }
    final entry = readStore().entryOf(diaryId);
    _lastSeenRevision = entry.revision;
    if (!positionChanged && !contentChanged && entry.position == null) {
      // 编辑前后均在最顶端且正文未改，无需额外跳转。
      return;
    }
    _startRestore(
      entry.position ?? DiaryScrollPosition.header(offset: 0),
      requireLayoutConfirm: contentChanged || waitedForRefresh,
    );
  }

  /// 预览页滚动容器度量变化（例如内联正文首帧展开、图片解码或留言加载完成）。
  void onScrollMetricsChanged() {
    if (_disposed || _pendingRestore == null) return;
    _scheduleRestoreAttempt();
  }

  /// 接收预览页垂直滚动通知：用户手动拖动立即中止恢复；滚动停稳写入存储。
  void onScrollNotification(ScrollNotification notification) {
    if (_disposed || notification.metrics.axis != Axis.vertical) return;
    if (notification is UserScrollNotification &&
        notification.direction != ScrollDirection.idle) {
      _cancelRestore();
      _hasSettledInitial = true;
    }
    if (_pendingRestore != null ||
        _waitingForRefreshEnd ||
        _returningFromOverlay ||
        !_hasSettledInitial ||
        readSuppressed() ||
        !readEnabled()) {
      return;
    }
    if (notification is ScrollEndNotification) {
      _throttleTimer?.cancel();
      _throttleTimer = null;
      // 滚动通知在视口按新 pixels 重新布局之前发出，需在帧末布局完成后再测量块坐标。
      _schedulePostFrameCapture();
    } else if (notification is ScrollUpdateNotification) {
      _scheduleThrottledCapture();
    }
  }

  void _checkStoreChangedByOther() {
    final entry = readStore().entryOf(diaryId);
    if (entry.revision != _lastSeenRevision &&
        !identical(entry.lastWriter, _writer)) {
      _pendingReturnAlign = true;
    }
  }

  void _clearReturnState() {
    _returningFromOverlay = false;
    _waitingForRefreshEnd = false;
    _pendingReturnAlign = false;
    _sawContentChangeSinceReturn = false;
  }

  void _schedulePostFrameCapture() {
    if (_postFrameCaptureScheduled || _disposed) return;
    _postFrameCaptureScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _postFrameCaptureScheduled = false;
      if (_disposed || !isMounted()) return;
      captureNow(flush: false);
    });
  }

  /// 立刻采样并更新内存映射；[flush] 为 true 时同时刷盘。
  void captureNow({bool flush = false}) {
    if (_disposed ||
        !readEnabled() ||
        readSuppressed() ||
        _pendingRestore != null ||
        _waitingForRefreshEnd ||
        _returningFromOverlay ||
        !_hasSettledInitial) {
      return;
    }
    final editor = readEditorController();
    if (editor == null || editor.isDisposed) return;
    final captured = capturePreviewScrollPosition(
      scrollController,
      editor.document,
    );
    if (!captured.measurable) return;
    final store = readStore();
    store.record(diaryId, captured.position, writer: _writer, flush: flush);
    _lastSeenRevision = store.revisionOf(diaryId);
  }

  void _scheduleThrottledCapture() {
    if (_throttleTimer != null) return;
    _throttleTimer = Timer(_scrollCaptureThrottle, () {
      _throttleTimer = null;
      captureNow(flush: false);
    });
  }

  void _startRestore(
    DiaryScrollPosition target, {
    bool requireLayoutConfirm = false,
  }) {
    _restoreGeneration += 1;
    _pendingRestore = target;
    _requireLayoutConfirm = requireLayoutConfirm;
    _restoreAttempts = 0;
    _scheduleRestoreAttempt();
  }

  void _cancelRestore() {
    _restoreGeneration += 1;
    _pendingRestore = null;
    _requireLayoutConfirm = false;
    _clearReturnState();
  }

  void _scheduleRestoreAttempt() {
    if (_restoreScheduled ||
        _reanchoring ||
        !_active ||
        _disposed ||
        _pendingRestore == null) {
      return;
    }
    _restoreScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _restoreScheduled = false;
      if (_disposed || !isMounted()) return;
      _attemptRestore();
    });
    // 返回预览页或重试时不一定已有待绘帧，主动排一帧。
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _attemptRestore() {
    final target = _pendingRestore;
    if (target == null || !_active || _reanchoring) return;
    if (!readEnabled() || readSuppressed()) {
      _cancelRestore();
      _hasSettledInitial = true;
      return;
    }
    final editor = readEditorController();
    if (editor == null || editor.isDisposed) return;

    final bridge = diarySliverPageBridgeOf(scrollController);
    if (bridge != null &&
        bridge.isAttached &&
        scrollController.hasClients &&
        scrollController.positions.length == 1) {
      final gen = _restoreGeneration;
      bool isCancelled() => _disposed || !_active || _restoreGeneration != gen;
      if (target.isAtTop || target.kind == DiaryScrollAnchorKind.header) {
        if (bridge.isAnchored ||
            (bridge.minMountedBlock ?? 0) >
                DiarySliverPageBridge.reanchorThresholdBlocks) {
          _runBridgeRestore(() => bridge.revealTop(duration: Duration.zero));
          return;
        }
      } else if (target.kind == DiaryScrollAnchorKind.block) {
        if (bridge.shouldReanchorFor(target.blockIndex)) {
          _runBridgeRestore(
            () => bridge.reanchorTo(
              target.blockIndex,
              leadingOffset: -target.offset,
              isCancelled: isCancelled,
            ),
          );
          return;
        }
      } else if (target.kind == DiaryScrollAnchorKind.footer) {
        if (bridge.totalBlocks >
                DiarySliverPageBridge.reanchorThresholdBlocks &&
            (bridge.maxMountedBlock ?? -1) <
                bridge.totalBlocks -
                    DiarySliverPageBridge.reanchorThresholdBlocks) {
          _runBridgeRestore(
            () => bridge.revealFooter(isCancelled: isCancelled),
          );
          return;
        }
      }
    }

    final resolved = resolvePreviewScrollPixels(
      scrollController,
      editor.document,
      target,
    );
    final pixels = resolved.targetPixels;
    if (pixels == null ||
        (resolved.waitingForInlineLayout &&
            _restoreAttempts < _maxPreviewRestoreAttempts - 1)) {
      _retryOrSettle();
      return;
    }

    var jumped = false;
    if (scrollController.hasClients && scrollController.positions.length == 1) {
      final pos = scrollController.position;
      if ((pos.pixels - pixels).abs() > 1.0) {
        _jumpKeepingTopBar(pos, pixels);
        jumped = true;
      }
    }

    if (resolved.waitingForInlineLayout ||
        resolved.needsRefinement ||
        jumped ||
        _requireLayoutConfirm) {
      // 刚完成一次跳转、目标块仍需虚拟列表挂载校正，或新版正文刚刚绑定：
      // 下一帧复核最终高度是否收敛。
      _requireLayoutConfirm = false;
      _retryOrSettle();
      return;
    }

    _pendingRestore = null;
    _hasSettledInitial = true;
  }

  void _retryOrSettle() {
    _restoreAttempts += 1;
    if (_restoreAttempts >= _maxPreviewRestoreAttempts) {
      _pendingRestore = null;
      _requireLayoutConfirm = false;
      _hasSettledInitial = true;
      return;
    }
    _scheduleRestoreAttempt();
  }

  /// 持有浮岛顶栏隐藏锁执行 O(1) 中心重锚，跳过中间数千块排版；结束后若仍
  /// 需像素级微调或新目标到达，立即排下一帧复核收敛。
  void _runBridgeRestore(Future<void> Function() action) {
    _reanchoring = true;
    final topBarContext = readTopBarContext();
    final release = topBarContext == null
        ? null
        : FloatingTopBarCover.acquireHideLockOf(topBarContext);
    unawaited(
      action().whenComplete(() {
        release?.call();
        _reanchoring = false;
        if (_disposed || !isMounted()) return;
        if (_pendingRestore != null && _active) {
          _scheduleRestoreAttempt();
        }
      }),
    );
  }

  /// 同步持有浮岛顶栏隐藏锁执行 jumpTo，避免恢复滚动触发顶栏误收起（含翻页器
  /// 预构建的相邻页）。
  void _jumpKeepingTopBar(ScrollPosition pos, double targetPixels) {
    final topBarContext = readTopBarContext();
    final release = topBarContext == null
        ? null
        : FloatingTopBarCover.acquireHideLockOf(topBarContext);
    try {
      pos.jumpTo(targetPixels);
    } finally {
      release?.call();
    }
  }

  void dispose() {
    if (_disposed) return;
    captureNow(flush: true);
    _disposed = true;
    _restoreGeneration += 1;
    _throttleTimer?.cancel();
    _pendingRestore = null;
    _clearReturnState();
  }
}
