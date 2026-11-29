// 阅读式编辑页（[EditDiaryPage] 编辑已有日记）的滚动位置记忆状态机。
//
// 输入：编辑器的虚拟列表滚动句柄、正文控制器、生命周期事件（首次回填、外部改动
// 重载、路由覆盖/返回、退出、用户滚动与聚焦）以及共享的 [DiaryScrollMemoryStore]。
// 输出：首帧 `initialScrollIndex`、后续块内像素细调，以及向存储同步写入最新锚点。
// 副作用：驱动编辑器虚拟列表与写入 [DiaryScrollMemoryStore]。
//
// 核心时序约定：
// 1. 仅走单列表 `jumpToItem` 与主 `ScrollPosition.jumpTo`，不触发双列表 `scrollTo`；
// 2. 用户开始拖动或聚焦编辑（含预览页双击进入后拉起键盘）立即中止恢复，不与
//    `DiaryEditorViewport` 争夺视口；
// 3. 退出编辑页（pop）前同步落盘到内存存储，确保底层预览页在退场首帧即可对齐。

import 'dart:async';

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../models/diary_scroll_position.dart';
import '../providers/diary_scroll_position_provider.dart';
import '../widgets/diary_editor/diary_editor.dart';
import 'diary_editor_controller.dart';
import 'diary_scroll_position_capture.dart';

const Duration _scrollCaptureThrottle = Duration(milliseconds: 200);
const int _maxEditorRestoreAttempts = 6;

/// 阅读式编辑页（[EditDiaryPage] 编辑已有日记）的滚动记忆状态机。
class DiaryEditorScrollMemory {
  DiaryEditorScrollMemory({
    required this.diaryId,
    required this.scrollHandle,
    required this.readEditorController,
    required this.readStore,
    required this.readEnabled,
    required this.readSuppressed,
    required this.isMounted,
    this.hasInitialFind = false,
  });

  final String diaryId;
  final DiaryEditorScrollHandle scrollHandle;
  final DiaryEditorController Function() readEditorController;
  final DiaryScrollMemoryStore Function() readStore;
  final bool Function() readEnabled;
  final bool Function() readSuppressed;
  final bool Function() isMounted;
  final bool hasInitialFind;

  final Object _writer = Object();
  int _lastSeenRevision = 0;
  DiaryScrollPosition? _pendingRestore;
  DiaryScrollPosition? _reloadSnapshot;
  int _restoreAttempts = 0;
  bool _restoreScheduled = false;
  bool _hasSettledInitial = false;
  bool _disposed = false;
  Timer? _throttleTimer;
  bool _postFrameCaptureScheduled = false;

  /// 计算编辑器构建时的 `initialScrollIndex`，让首帧或重载后即对齐到记住的块。
  int initialScrollIndexFor(
    DiaryEditorController controller, {
    bool reload = false,
  }) {
    if (_disposed || !readEnabled() || (!reload && hasInitialFind)) return 0;
    final target = reload ? _reloadSnapshot : readStore().positionOf(diaryId);
    return resolveEditorInitialScrollIndex(
      controller.document,
      target,
      hasHeader: true,
    );
  }

  /// 详情首次回填或外部改动重载完成时调用。
  void onDocumentReady({required bool reload}) {
    if (_disposed) return;
    if (reload) {
      final snapshot = _reloadSnapshot;
      _reloadSnapshot = null;
      if (readEnabled() && snapshot != null) {
        _startRestore(snapshot);
      } else {
        _hasSettledInitial = true;
      }
      return;
    }
    final entry = readStore().entryOf(diaryId);
    _lastSeenRevision = entry.revision;
    if (readEnabled() && !hasInitialFind && entry.position != null) {
      _startRestore(entry.position!);
    } else {
      _hasSettledInitial = true;
    }
  }

  /// 外部改动重载正文前记录当下位置，重载完成后尽量停回原处。
  void captureBeforeReload() {
    if (_disposed || !readEnabled() || readSuppressed()) {
      _reloadSnapshot = null;
      return;
    }
    final captured = captureEditorScrollPosition(
      scrollHandle,
      readEditorController().document,
    );
    _reloadSnapshot = captured.measurable ? captured.position : null;
  }

  /// 用户拖动正文、获得焦点准备输入或编辑文档时中止待完成的恢复，不抢视口。
  void onUserInteraction() {
    if (_disposed) return;
    _pendingRestore = null;
    _hasSettledInitial = true;
  }

  /// 路由被覆盖时立即落盘；回到最上层时若别处更新了同一篇的滚动位置则同步。
  void onRouteCurrentChanged(bool current) {
    if (_disposed) return;
    if (!current) {
      captureNow(flush: true);
      return;
    }
    if (!readEnabled() || readSuppressed()) return;
    final entry = readStore().entryOf(diaryId);
    if (entry.revision == _lastSeenRevision ||
        identical(entry.lastWriter, _writer)) {
      return;
    }
    _lastSeenRevision = entry.revision;
    _startRestore(entry.position ?? DiaryScrollPosition.header(offset: 0));
  }

  /// 编辑页退出（返回）前同步写入最新滚动位置，确保底层预览页立刻对齐。
  void onBeforeExit() {
    if (_disposed) return;
    captureNow(flush: true);
  }

  /// 接收编辑页垂直滚动通知。
  void onScrollNotification(ScrollNotification notification) {
    if (_disposed || notification.metrics.axis != Axis.vertical) return;
    if (notification is UserScrollNotification &&
        notification.direction != ScrollDirection.idle) {
      onUserInteraction();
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
      // 滚动通知在虚拟列表更新可见项之前发出，需在帧末布局完成后再采样。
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
    if (editor.isDisposed) return;
    final captured = captureEditorScrollPosition(scrollHandle, editor.document);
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

  void _scheduleRestoreAttempt() {
    if (_restoreScheduled || _disposed || _pendingRestore == null) return;
    _restoreScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _restoreScheduled = false;
      if (_disposed || !isMounted()) return;
      _attemptRestore();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _attemptRestore() {
    final target = _pendingRestore;
    if (target == null) return;
    if (!readEnabled() || readSuppressed()) {
      _pendingRestore = null;
      _hasSettledInitial = true;
      return;
    }
    final editor = readEditorController();
    if (editor.isDisposed) return;
    if (!scrollHandle.isAttached) {
      _retryOrSettle();
      return;
    }

    final step = resolveEditorScrollStep(scrollHandle, editor.document, target);
    if (!step.itemMounted) {
      // 目标项尚未在虚拟列表里挂载：单列表瞬移到该项顶端，下一帧再补块内偏移。
      scrollHandle.jumpToItem(step.targetItemIndex, alignment: 0.0);
      _retryOrSettle();
      return;
    }

    final pixels = step.targetPixels;
    final pos = scrollHandle.scrollPosition;
    if (pixels == null || pos == null) {
      _retryOrSettle();
      return;
    }

    final delta = (pixels - pos.pixels).abs();
    if (delta > 1.0) {
      pos.jumpTo(pixels);
      // 块内大幅位移后下一帧再核对一次（虚拟列表可能按新高度微调边界）。
      _retryOrSettle();
      return;
    }

    _pendingRestore = null;
    _hasSettledInitial = true;
  }

  void _retryOrSettle() {
    _restoreAttempts += 1;
    if (_restoreAttempts >= _maxEditorRestoreAttempts) {
      _pendingRestore = null;
      _hasSettledInitial = true;
      return;
    }
    _scheduleRestoreAttempt();
  }

  void dispose() {
    if (_disposed) return;
    captureNow(flush: true);
    _disposed = true;
    _throttleTimer?.cancel();
    _pendingRestore = null;
  }
}
