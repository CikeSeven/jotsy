// 预览页（[DiaryPreviewView]）的滚动位置记忆状态机。
//
// 输入：预览页的滚动控制器、正文控制器、生命周期事件（首次绑定、正文重载、
// 路由覆盖/返回、滚动与度量通知）以及共享的 [DiaryScrollMemoryStore]。
// 输出：静默恢复滚动位置（跳转期间同步持有浮岛顶栏隐藏锁，防止误收起顶栏）并
// 节流 / 落盘记录最新位置。
// 副作用：驱动预览页滚动视图与写入 [DiaryScrollMemoryStore]。
//
// 核心时序约定：
// 1. 恢复尚未落定时绝不向存储回写，避免内联正文首帧高度为 1px 时把旧位置覆写成顶部；
// 2. 用户开始手势拖动立即中止待完成的恢复，永不与用户抢滚动；
// 3. 从编辑页返回时经修订号（revision + writer）识别编辑页的变化（含滚回顶端），
//    并在短暂重载窗口内若正文更新再补对齐一次。

import 'dart:async';

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../../widgets/floating_top_bar/floating_top_bar_host.dart';
import '../models/diary_scroll_position.dart';
import '../providers/diary_scroll_position_provider.dart';
import 'diary_editor_controller.dart';
import 'diary_scroll_position_capture.dart';

const Duration _scrollCaptureThrottle = Duration(milliseconds: 200);
const Duration _returnReloadWindow = Duration(milliseconds: 600);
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
  bool _awaitingReturnReload = false;
  int _restoreAttempts = 0;
  bool _restoreScheduled = false;
  bool _hasSettledInitial = false;
  bool _routeWasCurrent = true;
  bool _disposed = false;
  Timer? _throttleTimer;
  Timer? _reloadWindowTimer;
  bool _postFrameCaptureScheduled = false;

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
    if (contentChanged && _awaitingReturnReload) {
      _awaitingReturnReload = false;
      _reloadWindowTimer?.cancel();
      _reloadWindowTimer = null;
      if (readEnabled()) {
        final entry = readStore().entryOf(diaryId);
        _lastSeenRevision = entry.revision;
        _startRestore(entry.position ?? DiaryScrollPosition.header(offset: 0));
      }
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
    syncFromStoreOnReturn();
  }

  /// 即将从预览页推入编辑页：先同步落盘当前位置，确保编辑页首帧即拿到最新锚点。
  void onBeforeOpenEditor() {
    if (_disposed) return;
    captureNow(flush: true);
  }

  /// 从编辑页返回：与 [onRouteCurrentChanged] 幂等，若编辑页改过位置则同步对齐。
  void onReturnedFromEditor() {
    if (_disposed) return;
    syncFromStoreOnReturn();
  }

  /// 检查路由返回期间另一端（通常是编辑页）是否更新过这篇的滚动位置。
  void syncFromStoreOnReturn() {
    if (_disposed || !readEnabled() || readSuppressed()) return;
    // 编辑页改过正文时，diaryDetailProvider 的库重载可能在返回后的下一帧才到达
    // （即便编辑页没有移动视口所在块，正文增删也会改变布局高度）；因此在短暂窗口内
    // 始终留意正文重载，以便在新文档排版后按最新锚点补对齐一次。
    _awaitingReturnReload = true;
    _reloadWindowTimer?.cancel();
    _reloadWindowTimer = Timer(_returnReloadWindow, () {
      _awaitingReturnReload = false;
    });
    final entry = readStore().entryOf(diaryId);
    if (entry.revision == _lastSeenRevision ||
        identical(entry.lastWriter, _writer)) {
      return;
    }
    _lastSeenRevision = entry.revision;
    _startRestore(entry.position ?? DiaryScrollPosition.header(offset: 0));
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

  void _startRestore(DiaryScrollPosition target) {
    _pendingRestore = target;
    _restoreAttempts = 0;
    _scheduleRestoreAttempt();
  }

  void _cancelRestore() {
    _pendingRestore = null;
    _awaitingReturnReload = false;
    _reloadWindowTimer?.cancel();
    _reloadWindowTimer = null;
  }

  void _scheduleRestoreAttempt() {
    if (_restoreScheduled || _disposed || _pendingRestore == null) return;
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
    if (target == null) return;
    if (!readEnabled() || readSuppressed()) {
      _cancelRestore();
      _hasSettledInitial = true;
      return;
    }
    final editor = readEditorController();
    if (editor == null || editor.isDisposed) return;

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

    if (resolved.waitingForInlineLayout || jumped) {
      // 刚完成一次跳转或内联正文仍在展开时，下一帧复核最终高度是否收敛。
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
      _hasSettledInitial = true;
      return;
    }
    _scheduleRestoreAttempt();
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
    _throttleTimer?.cancel();
    _reloadWindowTimer?.cancel();
    _pendingRestore = null;
  }
}
