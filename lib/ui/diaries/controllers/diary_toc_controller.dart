import 'dart:async';

import 'package:appflowy_editor/appflowy_editor.dart' as af;
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../../../app/theme/expressive_motion.dart';
import '../models/diary_toc.dart';
import '../models/diary_toc_find_highlights.dart';
import '../widgets/diary_toc/diary_toc_glow.dart';
import 'diary_editor_controller.dart';
import 'diary_find_replace.dart';
import 'diary_toc_scroll_targets.dart';

/// 标题目录的状态与业务编排控制器（#406）。
///
/// 职责边界：
/// - 输入：正文控制器 [DiaryEditorController]（提取标题与编辑态 300ms 防抖刷新）、
///   底层滚动桥接 [DiaryTocScrollTarget]（预览或编辑页）、覆盖层提供的顶部遮挡查询；
/// - 输出：细粒度 [ValueNotifier]（[headings]、[activeIndex]、[progressPercent]、
///   [longEnoughForRail]、[cardOpen]），各自独立通知，滚动期间不重建正文与无关组件；
/// - 副作用：执行跳转滚动并在到达后经 [glow] 点亮目标标题微光。
class DiaryTocController {
  DiaryTocController({
    required DiaryEditorController editorController,
    required this.scrollTarget,
    required this.editing,
  }) : _editorController = editorController {
    _bindEditor(editorController);
    scrollTarget.scrollListenable.addListener(_onScrollChanged);
    refreshHeadingsNow();
  }

  final bool editing;
  DiaryEditorController _editorController;
  final DiaryTocScrollTarget scrollTarget;

  /// 落点微光句柄，交由页面级 [DiaryTocGlowHost] 挂载。
  final DiaryTocGlowController glow = DiaryTocGlowController();

  final ValueNotifier<List<DiaryTocHeading>> headings =
      ValueNotifier<List<DiaryTocHeading>>(const <DiaryTocHeading>[]);
  final ValueNotifier<int> activeIndex = ValueNotifier<int>(-1);
  final ValueNotifier<int> progressPercent = ValueNotifier<int>(0);
  final ValueNotifier<bool> longEnoughForRail = ValueNotifier<bool>(false);

  /// 浮动目录卡片是否正在打开（预览页据此隐藏回到顶部按钮并锁定浮岛不收起）。
  final ValueNotifier<bool> cardOpen = ValueNotifier<bool>(false);

  /// 正文查找结果在标题目录与全文比例条上的聚合快照（#504）。
  final ValueNotifier<DiaryTocFindSummary> findSummary =
      ValueNotifier<DiaryTocFindSummary>(DiaryTocFindSummary.empty);

  /// 覆盖层注入的顶部遮挡高度查询（相对滚动视口顶部，经 `FloatingTopBarCover`）。
  double Function()? topCoverInViewportProvider;

  /// 覆盖层挂载的开关 / 关闭钩子（供快捷键与系统返回键驱动）。
  VoidCallback? _onToggleOverlay;
  VoidCallback? _onCloseOverlay;

  final DiaryTocFindTracker _findTracker = DiaryTocFindTracker();
  DiaryFindReplace? _boundFind;
  StreamSubscription<af.EditorTransactionValue>? _docSub;
  Timer? _debounceTimer;
  int _jumpSeq = 0;
  int? _lockedActiveDuringJump;
  bool _postFrameSyncScheduled = false;
  bool _postFrameFindSyncScheduled = false;
  bool _postFrameCardOpenScheduled = false;
  bool? _queuedCardOpen;
  bool _disposed = false;

  void _bindEditor(DiaryEditorController controller) {
    _docSub?.cancel();
    _docSub = null;
    _boundFind?.removeListener(_onFindChanged);
    _editorController = controller;
    _boundFind = controller.find..addListener(_onFindChanged);
    _findTracker.reset();
    if (editing) {
      _docSub = controller.state.transactionStream.listen(_onTransaction);
    }
  }

  /// 预览页换日记或编辑页重建会话时切换到新的 [DiaryEditorController]。
  void updateEditorController(DiaryEditorController controller) {
    if (identical(_editorController, controller)) return;
    _debounceTimer?.cancel();
    _bindEditor(controller);
    _jumpSeq += 1;
    _lockedActiveDuringJump = null;
    glow.clear();
    refreshHeadingsNow();
  }

  void attachOverlayActions({
    required VoidCallback onToggle,
    required VoidCallback onClose,
  }) {
    _onToggleOverlay = onToggle;
    _onCloseOverlay = onClose;
  }

  void detachOverlayActions({bool resetCardOpen = false}) {
    _onToggleOverlay = null;
    _onCloseOverlay = null;
    if (resetCardOpen) {
      setCardOpen(false, deferNotify: true);
    }
  }

  /// 键盘快捷键 `Ctrl/⌘ + Shift + O` 触发：打开 / 聚焦或关闭目录。
  void toggleOverlay() => _onToggleOverlay?.call();

  /// 系统返回键或 `Esc` 触发：关闭已打开的目录卡片；返回是否消费了该动作。
  bool closeOverlayIfOpen() {
    if (_queuedCardOpen == false) {
      return false;
    }
    if (!cardOpen.value && _queuedCardOpen != true) {
      return false;
    }
    final onClose = _onCloseOverlay;
    if (onClose == null) {
      // 覆盖层已解绑或卸载，说明已无可见卡片：清零状态且不拦截返回键。
      setCardOpen(false);
      return false;
    }
    onClose();
    return true;
  }

  /// 由覆盖层同步卡片当前是否处于可见态（展开或收回过渡期为 true，彻底关闭为 false）。
  ///
  /// 在 `didUpdateWidget` / `dispose` 等处于 build/finalize 阶段的生命周期回调里须传
  /// `deferNotify: true`，延后至帧尾通知外部监听者（如祖先 `ValueListenableBuilder`），
  /// 避免触发 `setState() or markNeedsBuild() called during build`。
  void setCardOpen(bool open, {bool deferNotify = false}) {
    if (_disposed) return;
    if (!deferNotify) {
      _queuedCardOpen = null;
      if (cardOpen.value != open) {
        cardOpen.value = open;
      }
      return;
    }
    if (cardOpen.value == open && _queuedCardOpen == null) return;
    _queuedCardOpen = open;
    if (_postFrameCardOpenScheduled) return;
    _postFrameCardOpenScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _postFrameCardOpenScheduled = false;
      final queued = _queuedCardOpen;
      _queuedCardOpen = null;
      if (!_disposed && queued != null && cardOpen.value != queued) {
        cardOpen.value = queued;
      }
    });
  }

  /// 立即从当前文档重新提取标题，并排程一帧后刷新几何与阅读位置。
  void refreshHeadingsNow() {
    if (_disposed) return;
    final next = extractDiaryTocHeadings(_editorController.document);
    if (!_sameHeadings(headings.value, next)) {
      headings.value = next;
      scrollTarget.onHeadingsChanged(next);
      if (next.isEmpty) {
        activeIndex.value = -1;
      } else if (activeIndex.value >= next.length) {
        activeIndex.value = next.length - 1;
      }
    } else {
      scrollTarget.onHeadingsChanged(headings.value);
    }
    _syncFindSummary(deferIfBuilding: true);
    scheduleMetricsSync();
  }

  void _onFindChanged() {
    if (_disposed) return;
    _syncFindSummary(deferIfBuilding: true);
  }

  void _syncFindSummary({required bool deferIfBuilding}) {
    if (_disposed) return;
    if (deferIfBuilding &&
        SchedulerBinding.instance.schedulerPhase ==
            SchedulerPhase.persistentCallbacks) {
      if (_postFrameFindSyncScheduled) return;
      _postFrameFindSyncScheduled = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _postFrameFindSyncScheduled = false;
        if (!_disposed) {
          _syncFindSummary(deferIfBuilding: false);
        }
      });
      return;
    }
    final next = _findTracker.update(
      root: _editorController.document.root,
      headings: headings.value,
      find: _editorController.find,
    );
    if (!identical(findSummary.value, next)) {
      findSummary.value = next;
    }
  }

  /// 视口尺寸变化或折叠状态变化时标记测量失效并在帧尾刷新。
  void invalidateLayout() {
    if (_disposed) return;
    scrollTarget.invalidateMeasurement();
    scheduleMetricsSync();
  }

  void scheduleMetricsSync() {
    if (_disposed || _postFrameSyncScheduled) return;
    _postFrameSyncScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _postFrameSyncScheduled = false;
      if (!_disposed) {
        syncMetricsNow();
      }
    });
  }

  /// 立刻同步一次当前段落、进度与篇幅阈值（滚动帧直接调用，零额外分配）。
  void syncMetricsNow() {
    if (_disposed) return;
    final topCover = topCoverInViewportProvider?.call() ?? 0.0;
    final metrics = scrollTarget.computeMetrics(topCoverInViewport: topCover);
    if (metrics == null) return;

    if (longEnoughForRail.value != metrics.longEnoughForRail) {
      longEnoughForRail.value = metrics.longEnoughForRail;
    }
    if (progressPercent.value != metrics.progressPercent) {
      progressPercent.value = metrics.progressPercent;
    }
    // 跳转飞行途中锁定目标刻度，避免经过数十个中间标题时细条频繁闪动；
    // 到达或用户手动打断后立刻恢复跟随实时滚动位置。
    final nextActive = _lockedActiveDuringJump ?? metrics.activeIndex;
    if (activeIndex.value != nextActive) {
      activeIndex.value = nextActive;
    }
  }

  /// 用户触摸或滚轮介入正文滚动：立刻放弃进行中的跳转微光并解除锁定。
  void notifyUserScroll() {
    if (_disposed) return;
    scrollTarget.notifyUserInteraction();
    if (_lockedActiveDuringJump != null) {
      _lockedActiveDuringJump = null;
      _jumpSeq += 1;
    }
  }

  /// 跳转到第 [index] 个标题，平稳到达后触发落点微光。
  Future<void> jumpToIndex(
    int index, {
    required bool isDesktop,
    required bool reduced,
  }) async {
    final list = headings.value;
    if (_disposed || index < 0 || index >= list.length) return;
    final target = list[index];
    final seq = ++_jumpSeq;
    _lockedActiveDuringJump = index;
    activeIndex.value = index;

    final topCover = topCoverInViewportProvider?.call() ?? 0.0;
    final arrived = await scrollTarget.scrollToHeading(
      target,
      topCoverInViewport: topCover,
      isDesktop: isDesktop,
      reduced: reduced,
      isCancelled: () => _disposed || _jumpSeq != seq,
    );

    if (_disposed || _jumpSeq != seq) return;
    _lockedActiveDuringJump = null;
    syncMetricsNow();
    if (arrived) {
      // 落定后若受底部边界限制未能把标题顶到判定线之上，也保持目标高亮感并点亮微光。
      glow.flash(target.node, reduced: reduced);
    }
  }

  /// 直接跳转到第 [matchIndex] 处查找匹配，同步更新查找栏计数与当前高亮
  /// （不动正文选区、不弹键盘），并取消进行中的章节跳转锁。
  void jumpToFindMatch(int matchIndex) {
    if (_disposed) return;
    _jumpSeq += 1;
    _lockedActiveDuringJump = null;
    glow.clear();
    _editorController.find.jumpToMatch(matchIndex);
    scheduleMetricsSync();
  }

  /// 点击目录某节：查找开启且该节存在匹配时直达该节首处匹配并同步查找栏；
  /// 否则沿用原本跳到章节标题的行为。
  Future<void> selectHeadingOrMatch(
    int index, {
    required bool isDesktop,
    required bool reduced,
  }) async {
    if (_disposed) return;
    final summary = findSummary.value;
    if (summary.active) {
      final matchIndex = summary.firstMatchForHeading(index);
      if (matchIndex >= 0) {
        jumpToFindMatch(matchIndex);
        return;
      }
    }
    await jumpToIndex(index, isDesktop: isDesktop, reduced: reduced);
  }

  /// 点击文首（首个标题之前）命中入口：跳到第一处文首匹配。
  void selectLeadingFindMatch() {
    if (_disposed) return;
    final matchIndex = findSummary.value.leadingFirstMatchIndex;
    if (matchIndex >= 0) {
      jumpToFindMatch(matchIndex);
    }
  }

  /// 桌面快捷键 `Alt + ↑ / ↓`：跳到上一节 / 下一节标题。
  Future<void> jumpStep(
    int delta, {
    required bool isDesktop,
    required bool reduced,
  }) async {
    final list = headings.value;
    if (_disposed || list.length < 2) return;
    final current = activeIndex.value;
    final int next;
    if (delta < 0) {
      next = current <= 0 ? 0 : current - 1;
    } else {
      next = current < 0 ? 0 : (current + 1).clamp(0, list.length - 1);
    }
    await jumpToIndex(next, isDesktop: isDesktop, reduced: reduced);
  }

  void _onTransaction(af.EditorTransactionValue event) {
    if (_disposed || event.$1 != af.TransactionTime.after) return;
    // 编辑页标题改动 300ms 防抖后刷新目录（#406 §5），打字时不逐键重扫文档。
    _debounceTimer?.cancel();
    _debounceTimer = Timer(
      ExpressiveMotion.tocEditDebounce,
      refreshHeadingsNow,
    );
  }

  void _onScrollChanged() {
    if (!_disposed) {
      syncMetricsNow();
    }
  }

  bool _sameHeadings(List<DiaryTocHeading> a, List<DiaryTocHeading> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i += 1) {
      if (!identical(a[i].node, b[i].node) ||
          a[i].title != b[i].title ||
          a[i].level != b[i].level) {
        return false;
      }
    }
    return true;
  }

  void dispose() {
    _disposed = true;
    _debounceTimer?.cancel();
    _docSub?.cancel();
    _boundFind?.removeListener(_onFindChanged);
    _boundFind = null;
    scrollTarget.scrollListenable.removeListener(_onScrollChanged);
    scrollTarget.dispose();
    glow.clear();
    headings.dispose();
    activeIndex.dispose();
    progressPercent.dispose();
    longEnoughForRail.dispose();
    cardOpen.dispose();
    findSummary.dispose();
  }
}
