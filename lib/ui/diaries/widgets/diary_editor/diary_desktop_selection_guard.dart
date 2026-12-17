/// 上游 `AppFlowyEditor` 选区手势加固层（桌面拖选 / 连击校验 + 只读翻页让位）。
///
/// 职责边界：
/// - 输入：`editorState`、`selectionServiceKey`，以及可选的正文区域判定与只读文字命中回调；
/// - 副作用：在布局阶段原地替换上游 `SelectionServiceWidget` 内 `RawGestureDetector`
///   的识别器（不改组件树结构、不重建编辑器），并在指针按下/抬起时维护连击与词锚点状态；
/// - 移动端与桌面端分治：
///   1. 只读虚拟页在移动端摘除上游 `PanGestureRecognizer`，让原生 `PageView` 裁定翻页；
///   2. 桌面端 `SelectionGestureDetector` 下：
///      - 只读虚拟页将拖选限定为鼠标与手写笔，避免触屏翻页被抢；
///      - 起点在正文外（页头标题 / 封面 / 元信息、页尾留言 / 卡片）时不参与竞技场，
///        按下即清掉正文旧选区，防止误选正文首末段且不干扰内层 `AppSelectionArea`；
///      - 双击松手后的新一次拖动先清空上游残留的 `_wordSelectionAnchor`，修复 100px
///        范围内普通拖选被旧双击词锚点劫持、按整词乱跳；
///      - 修正 Flutter `MultiDragPointerState._startDrag` 首包把 `globalPosition`
///        写成 `initialPosition` 丢失 `pendingDelta` 的问题，使快速短划首帧即选中；
///      - 以时间 + 距离（[kDiaryDesktopDoubleTapSlop]）双校验取代上游只看时间窗的
///        连击判定，防止异地连续单击误触双击选词或三击选整段；拖选后立即重置连击；
///      - 只读态双/三击进一步校验落点是否落在可见文字块内，避免宽屏外侧大留白、
///        短行右侧大片空白或嵌入块双击误选远处词。
library;

import 'dart:async';

import 'package:appflowy_editor/appflowy_editor.dart' as af;
// 上游桌面手势检测器未对外导出，这里仅读取其公开回调字段并替换内层识别器。
// ignore: implementation_imports
import 'package:appflowy_editor/src/service/selection/selection_gesture.dart'
    show SelectionGestureDetector;
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../../../../core/services/app_platform.dart';
import '../../controllers/diary_editor_controller.dart';

/// 桌面端单击连击升级为双击 / 三击的最大允许位移（逻辑像素）。
const double kDiaryDesktopDoubleTapSlop = kTouchSlop;

/// 桌面端只读虚拟页允许拖选正文的指针设备：保留鼠标与手写笔，排除触控与触控板，
/// 让触控横滑继续交给外层原生 `PageView` 翻页。
const Set<PointerDeviceKind> kDiaryReadOnlyDesktopDragDevices =
    <PointerDeviceKind>{
      PointerDeviceKind.mouse,
      PointerDeviceKind.stylus,
      PointerDeviceKind.invertedStylus,
    };

/// 包裹在页面块外层、紧贴上游 `SelectionServiceWidget` 之下的手势加固宿主。
class DiarySelectionGestureGuard extends StatefulWidget {
  const DiarySelectionGestureGuard({
    super.key,
    required this.editorState,
    required this.selectionServiceKey,
    this.pruneMobilePan = false,
    this.restrictDesktopDragDevices = false,
    this.isOffsetInBody,
    this.isOffsetOnDoubleTapText,
    this.isOffsetOnTripleTapText,
    required this.child,
  });

  final af.EditorState editorState;
  final GlobalKey selectionServiceKey;

  /// 只读虚拟页摘除上游移动端 `PanGestureRecognizer`，交还外层原生翻页。
  final bool pruneMobilePan;

  /// 只读虚拟页把桌面 `ImmediateMultiDragGestureRecognizer` 限定为鼠标与手写笔。
  final bool restrictDesktopDragDevices;

  /// 判断全局坐标是否落在正文区内；返回 false 时不让上游选区识别器入场竞争，
  /// 并在按下时清掉正文旧选区（用于预览页隔离页头与页尾）。
  final bool Function(Offset global)? isOffsetInBody;

  /// 只读态双击落点是否命中可见文字（返回 false 时不乱选远处词，清掉旧选区）。
  final bool Function(Offset global)? isOffsetOnDoubleTapText;

  /// 只读态三击落点是否命中可见文字块（返回 false 时不乱选，清掉旧选区）。
  final bool Function(Offset global)? isOffsetOnTripleTapText;

  final Widget child;

  @override
  State<DiarySelectionGestureGuard> createState() =>
      _DiarySelectionGestureGuardState();
}

class _DiarySelectionGestureGuardState
    extends State<DiarySelectionGestureGuard> {
  static const Duration _kTripleTapTimeout = Duration(milliseconds: 500);

  /// 当前仍按下的主键指针集合（由内层 Listener 与全局路由共同维护，确保不漏抬起）。
  final Set<int> _downPointers = <int>{};
  int? _lastPrimaryDownPointer;

  /// 只读桌面端在主键按住、拖选或右键菜单首帧挂载期间临时保留折叠选区的释放
  /// 句柄，防止控制器微任务中途清空选区导致上游 `_resetPanState()` 中断拖选或
  /// `_clearContextMenu()` 立刻收起右键菜单（#567）。
  final Map<int, VoidCallback> _pointerCaretHolds = <int, VoidCallback>{};
  final Map<int, Set<VoidCallback>> _dragHoldsByPointer =
      <int, Set<VoidCallback>>{};
  final Set<VoidCallback> _activeDragHolds = <VoidCallback>{};
  final Set<VoidCallback> _pendingSecondaryHolds = <VoidCallback>{};

  /// 若上一次触发了双击选词且按压尚未抬起，记录该指针 id；抬起即转为陈旧锚点。
  int? _wordAnchorPointer;

  /// 上游 `DesktopSelectionServiceWidget` 是否残留了“上次双击松手后未清”的词锚点。
  bool _hasStaleWordAnchor = false;

  int _tapCount = 0;
  Offset? _lastTapPosition;
  Timer? _tapResetTimer;

  bool _globalRouteAttached = false;

  @override
  void initState() {
    super.initState();
    _attachGlobalRoute();
  }

  @override
  void didUpdateWidget(DiarySelectionGestureGuard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.editorState, widget.editorState)) {
      _releaseAllCaretHolds();
      _resetTapStreak();
      _downPointers.clear();
      _lastPrimaryDownPointer = null;
      _wordAnchorPointer = null;
      _hasStaleWordAnchor = false;
    }
  }

  @override
  void dispose() {
    _releaseAllCaretHolds();
    _detachGlobalRoute();
    _tapResetTimer?.cancel();
    _tapResetTimer = null;
    _downPointers.clear();
    super.dispose();
  }

  void _releaseAllCaretHolds() {
    final pointerHolds = _pointerCaretHolds.values.toList(growable: false);
    _pointerCaretHolds.clear();
    for (final release in pointerHolds) {
      release();
    }
    _dragHoldsByPointer.clear();
    final dragHolds = _activeDragHolds.toList(growable: false);
    _activeDragHolds.clear();
    for (final release in dragHolds) {
      release();
    }
    final secondaryHolds = _pendingSecondaryHolds.toList(growable: false);
    _pendingSecondaryHolds.clear();
    for (final release in secondaryHolds) {
      release();
    }
  }

  void _attachGlobalRoute() {
    if (_globalRouteAttached) return;
    _globalRouteAttached = true;
    GestureBinding.instance.pointerRouter.addGlobalRoute(_onGlobalPointerEvent);
  }

  void _detachGlobalRoute() {
    if (!_globalRouteAttached) return;
    _globalRouteAttached = false;
    GestureBinding.instance.pointerRouter.removeGlobalRoute(
      _onGlobalPointerEvent,
    );
  }

  void _onGlobalPointerEvent(PointerEvent event) {
    if (event is PointerUpEvent || event is PointerCancelEvent) {
      _markPointerReleased(event.pointer);
    }
  }

  void _onPointerDown(PointerDownEvent event) {
    final inBody = widget.isOffsetInBody;
    if (inBody != null && !inBody(event.position)) {
      _resetTapStreak();
      _wordAnchorPointer = null;
      _hasStaleWordAnchor = false;
      final state = widget.editorState;
      if (!state.isDisposed && state.selection != null) {
        state.updateSelectionWithReason(null);
      }
      return;
    }
    final isPrimary =
        event.kind != PointerDeviceKind.mouse ||
        event.buttons == kPrimaryMouseButton;
    if (isPrimary) {
      _downPointers.add(event.pointer);
      _lastPrimaryDownPointer = event.pointer;
      if (AppPlatform.isDesktop &&
          !widget.editorState.editable &&
          event.kind != PointerDeviceKind.touch) {
        _pointerCaretHolds.remove(event.pointer)?.call();
        _pointerCaretHolds[event.pointer] =
            DiaryEditorController.holdReadOnlyCaret(widget.editorState);
      }
    }
  }

  void _onPointerEnd(PointerEvent event) {
    _markPointerReleased(event.pointer);
  }

  void _markPointerReleased(int pointer) {
    _downPointers.remove(pointer);
    _pointerCaretHolds.remove(pointer)?.call();
    final dragHolds = _dragHoldsByPointer
        .remove(pointer)
        ?.toList(growable: false);
    if (dragHolds != null) {
      for (final release in dragHolds) {
        release();
      }
    }
    if (_wordAnchorPointer == pointer) {
      _wordAnchorPointer = null;
      _hasStaleWordAnchor = true;
    }
  }

  bool _allowBodyPointer(Offset global) {
    final inBody = widget.isOffsetInBody;
    return inBody == null || inBody(global);
  }

  void _resetTapStreak() {
    _tapCount = 0;
    _lastTapPosition = null;
    _tapResetTimer?.cancel();
    _tapResetTimer = null;
  }

  void _scheduleTapStreakReset(Duration timeout) {
    _tapResetTimer?.cancel();
    _tapResetTimer = Timer(timeout, () {
      _tapCount = 0;
      _lastTapPosition = null;
      _tapResetTimer = null;
    });
  }

  /// 桌面端点击连击调度：同时校验时间窗与距离容差 [kDiaryDesktopDoubleTapSlop]，
  /// 并在只读态拦截远离文字的双/三击，防止上游 `getNodeInOffset` 误选远处段落。
  void _handleDesktopTapDown(
    SelectionGestureDetector detector,
    TapDownDetails details,
  ) {
    final pos = details.globalPosition;
    final lastPos = _lastTapPosition;
    final withinSlop =
        lastPos != null &&
        (pos - lastPos).distance <= kDiaryDesktopDoubleTapSlop;

    if (_tapCount == 2 && withinSlop) {
      _resetTapStreak();
      _wordAnchorPointer = null;
      _hasStaleWordAnchor = false;
      final hitText = widget.isOffsetOnTripleTapText;
      if (hitText != null && !hitText(pos)) {
        _clearSelectionSafely();
        return;
      }
      detector.onTripleTapDown?.call(details);
      return;
    }

    if (_tapCount == 1 && withinSlop) {
      final hitText = widget.isOffsetOnDoubleTapText;
      if (hitText != null && !hitText(pos)) {
        _resetTapStreak();
        _wordAnchorPointer = null;
        _hasStaleWordAnchor = false;
        _clearSelectionSafely();
        return;
      }
      _tapCount = 2;
      _lastTapPosition = pos;
      _scheduleTapStreakReset(_kTripleTapTimeout);
      // 若双击触发时对应触点已经抬起（快速双击），立刻标记陈旧词锚点；若仍按着
      // （双击按住续拖），则保留至该触点抬起，不破坏原生的“双击按住按词扩选”。
      final pointer = _lastPrimaryDownPointer;
      if (pointer != null && _downPointers.contains(pointer)) {
        _wordAnchorPointer = pointer;
        _hasStaleWordAnchor = false;
      } else {
        _wordAnchorPointer = null;
        _hasStaleWordAnchor = true;
      }
      detector.onDoubleTapDown?.call(details);
      return;
    }

    // 首次点击、超时或异地点击均按普通单击处理。
    _tapCount = 1;
    _lastTapPosition = pos;
    _scheduleTapStreakReset(kDoubleTapTimeout);
    _wordAnchorPointer = null;
    _hasStaleWordAnchor = false;
    detector.onTapDown?.call(details);
  }

  /// 桌面端右键按下：只读正文右键未选中文字时，上游先写入折叠选区再插入
  /// `OverlayEntry`（菜单在下帧才挂载）。这里在首帧挂载完成前先兜住折叠选区，
  /// 避免微任务提前把选区清成 null 导致 `_clearContextMenu()` 立刻销毁菜单；
  /// 菜单挂载后由 `_DiaryEditorContextMenuState` 接力持有至关闭（#567）。
  void _handleDesktopSecondaryTapDown(
    SelectionGestureDetector detector,
    TapDownDetails details,
  ) {
    VoidCallback? releasePending;
    if (AppPlatform.isDesktop && !widget.editorState.editable) {
      releasePending = DiaryEditorController.holdReadOnlyCaret(
        widget.editorState,
      );
      _pendingSecondaryHolds.add(releasePending);
    }
    try {
      detector.onSecondaryTapDown?.call(details);
    } finally {
      if (releasePending != null) {
        final release = releasePending;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (_pendingSecondaryHolds.remove(release)) {
            release();
          }
        });
      }
    }
  }

  /// 桌面拖选起手前清理陈旧的双击词锚点与点击连击，再返回修正首包坐标的 Drag。
  Drag? _handleDesktopDragStart(
    SelectionGestureDetector detector,
    _GuardedDesktopMultiDragRecognizer recognizer,
    Offset initialPosition,
  ) {
    _resetTapStreak();
    if (_hasStaleWordAnchor) {
      _hasStaleWordAnchor = false;
      _wordAnchorPointer = null;
      _clearUpstreamSelectionService();
    }
    final releaseDragHold =
        AppPlatform.isDesktop && !widget.editorState.editable
        ? DiaryEditorController.holdReadOnlyCaret(widget.editorState)
        : null;
    final pointer = recognizer.startingPointer ?? _lastPrimaryDownPointer;
    late final VoidCallback finishDrag;
    var finished = false;
    finishDrag = () {
      if (finished) return;
      finished = true;
      _wordAnchorPointer = null;
      _hasStaleWordAnchor = false;
      recognizer.untrackDragRelease(finishDrag);
      if (pointer != null) {
        final holds = _dragHoldsByPointer[pointer];
        holds?.remove(finishDrag);
        if (holds != null && holds.isEmpty) {
          _dragHoldsByPointer.remove(pointer);
        }
      }
      _activeDragHolds.remove(finishDrag);
      releaseDragHold?.call();
    };
    if (releaseDragHold != null) {
      _activeDragHolds.add(finishDrag);
      recognizer.trackDragRelease(finishDrag);
      if (pointer != null) {
        _dragHoldsByPointer
            .putIfAbsent(pointer, () => <VoidCallback>{})
            .add(finishDrag);
      }
    }

    try {
      return _DesktopSelectionDrag(
        initialPosition: initialPosition,
        onStart: detector.onPanStart,
        onUpdate: detector.onPanUpdate,
        onEnd: (DragEndDetails details) {
          try {
            detector.onPanEnd?.call(details);
          } finally {
            finishDrag();
          }
        },
        onCancel: finishDrag,
      );
    } catch (_) {
      finishDrag();
      rethrow;
    }
  }

  void _clearSelectionSafely() {
    final state = widget.editorState;
    if (!state.isDisposed && state.selection != null) {
      state.updateSelectionWithReason(null);
    }
  }

  void _clearUpstreamSelectionService() {
    final state = widget.editorState;
    if (state.isDisposed) return;
    final serviceState = state.service.selectionServiceKey.currentState;
    if (serviceState is af.AppFlowySelectionService) {
      (serviceState as af.AppFlowySelectionService).clearSelection();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: _onPointerDown,
      onPointerUp: _onPointerEnd,
      onPointerCancel: _onPointerEnd,
      child: _SelectionGesturePatchHost(
        selectionServiceKey: widget.selectionServiceKey,
        pruneMobilePan: widget.pruneMobilePan,
        restrictDesktopDragDevices: widget.restrictDesktopDragDevices,
        allowBodyPointer: _allowBodyPointer,
        onDesktopTapDown: _handleDesktopTapDown,
        onDesktopSecondaryTapDown: _handleDesktopSecondaryTapDown,
        onDesktopDragStart: _handleDesktopDragStart,
        child: widget.child,
      ),
    );
  }
}

/// 修正 Flutter `MultiDragPointerState._startDrag` 首包坐标的桌面拖选代理：
/// `_startDrag` 会紧接着 `onStart(initialPosition)` 发出 `globalPosition: initialPosition`
/// 且携带 `delta: pendingDelta` 的首包更新，导致快速短划只触发一帧移动时漏选。
/// 这里在首包将 `globalPosition` 补齐为 `initialPosition + delta`。
class _DesktopSelectionDrag extends Drag {
  _DesktopSelectionDrag({
    required this.initialPosition,
    this.onStart,
    this.onUpdate,
    this.onEnd,
    this.onCancel,
  }) {
    onStart?.call(DragStartDetails(globalPosition: initialPosition));
  }

  final Offset initialPosition;
  final GestureDragStartCallback? onStart;
  final GestureDragUpdateCallback? onUpdate;
  final GestureDragEndCallback? onEnd;
  final VoidCallback? onCancel;
  bool _isFirstUpdate = true;

  @override
  void update(DragUpdateDetails details) {
    var effective = details;
    if (_isFirstUpdate) {
      _isFirstUpdate = false;
      if (details.delta != Offset.zero &&
          (details.globalPosition - initialPosition).distanceSquared < 0.001) {
        effective = DragUpdateDetails(
          sourceTimeStamp: details.sourceTimeStamp,
          delta: details.delta,
          primaryDelta: details.primaryDelta,
          globalPosition: details.globalPosition + details.delta,
          localPosition: details.localPosition + details.delta,
        );
      }
    }
    onUpdate?.call(effective);
  }

  @override
  void end(DragEndDetails details) {
    onEnd?.call(details);
  }

  @override
  void cancel() {
    onCancel?.call();
  }
}

class _GuardedDesktopMultiDragRecognizer
    extends ImmediateMultiDragGestureRecognizer {
  _GuardedDesktopMultiDragRecognizer({super.supportedDevices});

  bool Function(Offset global)? allowPointerAt;
  int? _startingPointer;
  final Set<VoidCallback> _activeDragReleases = <VoidCallback>{};

  int? get startingPointer => _startingPointer;

  void trackDragRelease(VoidCallback release) {
    _activeDragReleases.add(release);
  }

  void untrackDragRelease(VoidCallback release) {
    _activeDragReleases.remove(release);
  }

  @override
  bool isPointerAllowed(PointerDownEvent event) {
    final allow = allowPointerAt;
    if (allow != null && !allow(event.position)) {
      return false;
    }
    return super.isPointerAllowed(event);
  }

  @override
  void acceptGesture(int pointer) {
    final previous = _startingPointer;
    _startingPointer = pointer;
    try {
      super.acceptGesture(pointer);
    } finally {
      _startingPointer = previous;
    }
  }

  @override
  void dispose() {
    // 识别器被替换销毁时 MultiDragGestureRecognizer.dispose() 直接丢弃指针状态，
    // 不会触发 Drag.end/cancel；在此兜底释放全部活跃拖选保留句柄，避免泄漏（#567）。
    final pending = _activeDragReleases.toList(growable: false);
    _activeDragReleases.clear();
    for (final release in pending) {
      release();
    }
    super.dispose();
  }
}

class _GuardedDesktopTapRecognizer extends TapGestureRecognizer {
  bool Function(Offset global)? allowPointerAt;

  @override
  bool isPointerAllowed(PointerDownEvent event) {
    final allow = allowPointerAt;
    if (allow != null && !allow(event.position)) {
      return false;
    }
    return super.isPointerAllowed(event);
  }
}

typedef _DesktopTapHandler =
    void Function(SelectionGestureDetector detector, TapDownDetails details);
typedef _DesktopDragStartHandler =
    Drag? Function(
      SelectionGestureDetector detector,
      _GuardedDesktopMultiDragRecognizer recognizer,
      Offset initialPosition,
    );

class _SelectionGesturePatchHost extends SingleChildRenderObjectWidget {
  const _SelectionGesturePatchHost({
    required this.selectionServiceKey,
    required this.pruneMobilePan,
    required this.restrictDesktopDragDevices,
    required this.allowBodyPointer,
    required this.onDesktopTapDown,
    required this.onDesktopSecondaryTapDown,
    required this.onDesktopDragStart,
    required super.child,
  });

  final GlobalKey selectionServiceKey;
  final bool pruneMobilePan;
  final bool restrictDesktopDragDevices;
  final bool Function(Offset global) allowBodyPointer;
  final _DesktopTapHandler onDesktopTapDown;
  final _DesktopTapHandler onDesktopSecondaryTapDown;
  final _DesktopDragStartHandler onDesktopDragStart;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _SelectionGesturePatchRender(
        element: context as Element,
        selectionServiceKey: selectionServiceKey,
        pruneMobilePan: pruneMobilePan,
        restrictDesktopDragDevices: restrictDesktopDragDevices,
        allowBodyPointer: allowBodyPointer,
        onDesktopTapDown: onDesktopTapDown,
        onDesktopSecondaryTapDown: onDesktopSecondaryTapDown,
        onDesktopDragStart: onDesktopDragStart,
      );

  @override
  void updateRenderObject(
    BuildContext context,
    covariant _SelectionGesturePatchRender renderObject,
  ) {
    final configChanged =
        renderObject.selectionServiceKey != selectionServiceKey ||
        renderObject.pruneMobilePan != pruneMobilePan ||
        renderObject.restrictDesktopDragDevices != restrictDesktopDragDevices;
    renderObject
      ..element = context as Element
      ..selectionServiceKey = selectionServiceKey
      ..pruneMobilePan = pruneMobilePan
      ..restrictDesktopDragDevices = restrictDesktopDragDevices
      ..allowBodyPointer = allowBodyPointer
      ..onDesktopTapDown = onDesktopTapDown
      ..onDesktopSecondaryTapDown = onDesktopSecondaryTapDown
      ..onDesktopDragStart = onDesktopDragStart;
    if (configChanged || renderObject.needsReapply) {
      renderObject.markNeedsLayout();
    }
  }
}

class _SelectionGesturePatchRender extends RenderProxyBox {
  _SelectionGesturePatchRender({
    required this.element,
    required this.selectionServiceKey,
    required this.pruneMobilePan,
    required this.restrictDesktopDragDevices,
    required this.allowBodyPointer,
    required this.onDesktopTapDown,
    required this.onDesktopSecondaryTapDown,
    required this.onDesktopDragStart,
  });

  Element element;
  GlobalKey selectionServiceKey;
  bool pruneMobilePan;
  bool restrictDesktopDragDevices;
  bool Function(Offset global) allowBodyPointer;
  _DesktopTapHandler onDesktopTapDown;
  _DesktopTapHandler onDesktopSecondaryTapDown;
  _DesktopDragStartHandler onDesktopDragStart;

  RawGestureDetectorState? _lastDetector;
  SelectionGestureDetector? _lastDesktopWidget;
  Map<Type, GestureRecognizerFactory>? _lastSourceGestures;
  bool? _lastPruneMobilePan;
  bool? _lastRestrictDesktopDragDevices;

  bool get needsReapply {
    final detector = _lastDetector;
    if (detector == null || !detector.mounted) return true;
    return !identical(detector.widget.gestures, _lastSourceGestures);
  }

  @override
  void performLayout() {
    _patchUpstreamSelectionGestures();
    super.performLayout();
  }

  void _patchUpstreamSelectionGestures() {
    if (!element.mounted) return;
    RawGestureDetectorState? detector;
    SelectionGestureDetector? desktopWidget;
    var reachedSelectionService = false;
    element.visitAncestorElements((Element ancestor) {
      if (ancestor.widget.key == selectionServiceKey) {
        reachedSelectionService = true;
        return false;
      }
      if (ancestor.widget is af.AppFlowyEditor) {
        return false;
      }
      // 持续更新以取最靠近 selectionServiceKey 的 RawGestureDetector，避免被内层
      // 辅助识别器（如编辑态键盘或块层）提前截胡。
      if (ancestor is StatefulElement &&
          ancestor.state is RawGestureDetectorState) {
        detector = ancestor.state as RawGestureDetectorState;
      } else if (ancestor.widget is SelectionGestureDetector) {
        desktopWidget = ancestor.widget as SelectionGestureDetector;
      }
      return true;
    });
    if (!reachedSelectionService || detector == null) return;
    final target = detector!;
    final source = target.widget.gestures;
    if (identical(target, _lastDetector) &&
        identical(desktopWidget, _lastDesktopWidget) &&
        identical(source, _lastSourceGestures) &&
        _lastPruneMobilePan == pruneMobilePan &&
        _lastRestrictDesktopDragDevices == restrictDesktopDragDevices) {
      return;
    }

    final desktop = desktopWidget;
    final filtered = <Type, GestureRecognizerFactory>{};
    var changed = false;

    source.forEach((Type type, GestureRecognizerFactory factory) {
      if (pruneMobilePan && type == PanGestureRecognizer) {
        changed = true;
        return;
      }
      if (desktop != null && type == ImmediateMultiDragGestureRecognizer) {
        changed = true;
        final devices = restrictDesktopDragDevices
            ? kDiaryReadOnlyDesktopDragDevices
            : null;
        filtered[_GuardedDesktopMultiDragRecognizer] =
            GestureRecognizerFactoryWithHandlers<
              _GuardedDesktopMultiDragRecognizer
            >(
              () =>
                  _GuardedDesktopMultiDragRecognizer(supportedDevices: devices),
              (_GuardedDesktopMultiDragRecognizer instance) {
                instance.supportedDevices = devices;
                instance.allowPointerAt = (Offset pos) => allowBodyPointer(pos);
                instance.onStart = (Offset initial) =>
                    onDesktopDragStart(desktop, instance, initial);
              },
            );
        return;
      }
      if (desktop != null && type == TapGestureRecognizer) {
        changed = true;
        filtered[_GuardedDesktopTapRecognizer] =
            GestureRecognizerFactoryWithHandlers<_GuardedDesktopTapRecognizer>(
              _GuardedDesktopTapRecognizer.new,
              (_GuardedDesktopTapRecognizer instance) {
                instance.allowPointerAt = (Offset pos) => allowBodyPointer(pos);
                instance.onTapDown = (TapDownDetails details) =>
                    onDesktopTapDown(desktop, details);
                instance.onSecondaryTapDown = (TapDownDetails details) =>
                    onDesktopSecondaryTapDown(desktop, details);
              },
            );
        return;
      }
      if (desktop == null &&
          restrictDesktopDragDevices &&
          type == ImmediateMultiDragGestureRecognizer &&
          factory
              is GestureRecognizerFactory<
                ImmediateMultiDragGestureRecognizer
              >) {
        changed = true;
        filtered[type] =
            GestureRecognizerFactoryWithHandlers<
              ImmediateMultiDragGestureRecognizer
            >(
              () => ImmediateMultiDragGestureRecognizer(
                supportedDevices: kDiaryReadOnlyDesktopDragDevices,
              ),
              (ImmediateMultiDragGestureRecognizer instance) {
                factory.initializer(instance);
                instance.supportedDevices = kDiaryReadOnlyDesktopDragDevices;
              },
            );
        return;
      }
      filtered[type] = factory;
    });

    _lastDetector = target;
    _lastDesktopWidget = desktop;
    _lastSourceGestures = source;
    _lastPruneMobilePan = pruneMobilePan;
    _lastRestrictDesktopDragDevices = restrictDesktopDragDevices;
    if (changed) {
      target.replaceGestureRecognizers(filtered);
    }
  }
}
