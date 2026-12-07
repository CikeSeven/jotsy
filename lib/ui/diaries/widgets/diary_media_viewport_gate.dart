import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../../widgets/long_image/long_image_capture_scope.dart';

/// 单个滚动视口内的重媒体门控协调器。
///
/// 为什么：以往每张图片、每格小图、每段视频各自向 `WidgetsBinding` 与
/// `ScrollPosition` 注册监听，几十上百个媒体块会在滚动与窗口缩放时产生
/// O(M) 监听扇出与重复的 post-frame 调度。由 [DiaryMediaViewportScope] 统一
/// 持有一份协调器：
/// - 整个滚动视口只挂 1 个 `WidgetsBindingObserver`、1 个 `ScrollPosition` 监听、
///   1 个 `isScrollingNotifier` 监听与 1 个合并后的帧尾回调；
/// - 滚动步长超过 48dp、视口尺寸变化、布局通知或滚动停稳时一次性批量巡检已挂载的门控；
/// - 极速甩动期间暂缓激活新滑入的媒体（但仍立即释放滚出视口的媒体），速度放缓或
///   停稳瞬间即刻激活，避免高速甩过百图时把解码队列与 GPU 纹理塞爆。
class _DiaryMediaViewportCoordinator with WidgetsBindingObserver {
  _DiaryMediaViewportCoordinator({this.layoutChanges}) {
    WidgetsBinding.instance.addObserver(this);
    layoutChanges?.addListener(_schedulePass);
  }

  static const double _scrollStepThreshold = 48.0;

  Listenable? layoutChanges;
  final Set<_DiaryMediaViewportGateState> _gates =
      <_DiaryMediaViewportGateState>{};

  ScrollableState? _scrollable;
  ScrollPosition? _position;
  ValueListenable<bool>? _scrolling;

  bool _passScheduled = false;
  bool _disposed = false;
  double _lastCheckedPixels = double.nan;
  double _lastCheckedViewport = double.nan;
  double _prevScrollPixels = double.nan;
  double _lastFrameDelta = 0.0;

  void updateLayoutChanges(Listenable? next) {
    if (identical(layoutChanges, next)) return;
    layoutChanges?.removeListener(_schedulePass);
    layoutChanges = next;
    layoutChanges?.addListener(_schedulePass);
  }

  void register(
    _DiaryMediaViewportGateState gate,
    ScrollableState? scrollable,
  ) {
    _gates.add(gate);
    if (scrollable != null && !identical(scrollable, _scrollable)) {
      _attachScrollable(scrollable);
    }
    _schedulePass();
  }

  void unregister(_DiaryMediaViewportGateState gate) {
    _gates.remove(gate);
    if (_gates.isEmpty) {
      _detachScrollable();
    }
  }

  void requestCheck() => _schedulePass();

  void _attachScrollable(ScrollableState scrollable) {
    _detachScrollable();
    _scrollable = scrollable;
    _position = scrollable.position;
    _position?.addListener(_onScroll);
    _scrolling = _position?.isScrollingNotifier;
    _scrolling?.addListener(_onScrollingChanged);
    _lastCheckedPixels = double.nan;
    _lastCheckedViewport = double.nan;
    _prevScrollPixels = double.nan;
    _lastFrameDelta = 0.0;
  }

  void _detachScrollable() {
    _position?.removeListener(_onScroll);
    _scrolling?.removeListener(_onScrollingChanged);
    _scrollable = null;
    _position = null;
    _scrolling = null;
  }

  @override
  void didChangeMetrics() {
    if (_gates.isNotEmpty) {
      _schedulePass();
    }
  }

  void _onScroll() {
    final position = _position;
    if (position == null || !position.hasPixels) return;
    final pixels = position.pixels;
    if (!_prevScrollPixels.isNaN) {
      _lastFrameDelta = (pixels - _prevScrollPixels).abs();
    }
    _prevScrollPixels = pixels;
    final viewport = position.hasViewportDimension
        ? position.viewportDimension
        : double.nan;
    final viewportChanged =
        !viewport.isNaN &&
        (_lastCheckedViewport.isNaN ||
            (viewport - _lastCheckedViewport).abs() >= 1.0);
    if (viewportChanged ||
        _lastCheckedPixels.isNaN ||
        (pixels - _lastCheckedPixels).abs() >= _scrollStepThreshold) {
      _schedulePass();
    }
  }

  void _onScrollingChanged() {
    if (_scrolling?.value == false) {
      _lastFrameDelta = 0.0;
      _schedulePass();
    }
  }

  void _schedulePass() {
    if (_passScheduled || _disposed || _gates.isEmpty) return;
    _passScheduled = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _passScheduled = false;
      if (_disposed || _gates.isEmpty) return;
      _runPass();
    });
  }

  void _runPass() {
    final scrollable = _scrollable;
    if (scrollable != null && !scrollable.mounted) {
      _detachScrollable();
    }
    final liveScrollable = _scrollable;
    final viewportObj = liveScrollable?.context.findRenderObject();
    final viewportBox =
        viewportObj is RenderBox &&
            viewportObj.attached &&
            viewportObj.hasSize &&
            viewportObj.size.height > 0
        ? viewportObj
        : null;
    if (viewportBox != null) {
      _lastCheckedPixels = _position?.hasPixels == true ? _position!.pixels : 0;
      _lastCheckedViewport = _position?.hasViewportDimension == true
          ? _position!.viewportDimension
          : viewportBox.size.height;
    }

    // 极速甩动期间暂缓新媒体激活（仍立即卸载远离视口的媒体），待减速或停稳再解码。
    final vh = viewportBox?.size.height ?? 0;
    final isFastFling =
        _scrolling?.value == true && vh > 0 && _lastFrameDelta > vh * 0.6;
    _lastFrameDelta = 0.0;

    // 复制快照避免某个 gate 回调中增删集合触发并发修改。
    final snapshot = List<_DiaryMediaViewportGateState>.of(
      _gates,
      growable: false,
    );
    for (final gate in snapshot) {
      if (!gate.mounted) continue;
      gate._checkWithViewport(viewportBox, deferActivation: isFastFling);
    }
  }

  void dispose() {
    _disposed = true;
    WidgetsBinding.instance.removeObserver(this);
    layoutChanges?.removeListener(_schedulePass);
    _detachScrollable();
    _gates.clear();
  }
}

class _DiaryMediaViewportInherited extends InheritedWidget {
  const _DiaryMediaViewportInherited({
    required this.coordinator,
    required super.child,
  });

  final _DiaryMediaViewportCoordinator coordinator;

  @override
  bool updateShouldNotify(_DiaryMediaViewportInherited oldWidget) =>
      !identical(oldWidget.coordinator, coordinator);
}

/// 向上游虚拟列表或内联正文提供统一的重媒体视口门控协调器，并可选透传
/// [layoutChanges]（仅在上方块高度确定导致位移时发出）。
class DiaryMediaViewportScope extends StatefulWidget {
  const DiaryMediaViewportScope({
    super.key,
    this.layoutChanges,
    required this.child,
  });

  final Listenable? layoutChanges;
  final Widget child;

  static Listenable? maybeOf(BuildContext context) =>
      _maybeCoordinatorOf(context)?.layoutChanges;

  static _DiaryMediaViewportCoordinator? _maybeCoordinatorOf(
    BuildContext context,
  ) => context
      .dependOnInheritedWidgetOfExactType<_DiaryMediaViewportInherited>()
      ?.coordinator;

  @override
  State<DiaryMediaViewportScope> createState() =>
      _DiaryMediaViewportScopeState();
}

class _DiaryMediaViewportScopeState extends State<DiaryMediaViewportScope> {
  late final _DiaryMediaViewportCoordinator _coordinator =
      _DiaryMediaViewportCoordinator(layoutChanges: widget.layoutChanges);

  @override
  void didUpdateWidget(DiaryMediaViewportScope oldWidget) {
    super.didUpdateWidget(oldWidget);
    _coordinator.updateLayoutChanges(widget.layoutChanges);
  }

  @override
  void dispose() {
    _coordinator.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _DiaryMediaViewportInherited(
    coordinator: _coordinator,
    child: widget.child,
  );
}

/// 按与最近真实竖向视口的距离与路由可见性（[TickerMode]）门控重媒体
/// （图片解码、长图分片、视频封面与原生播放器）。
///
/// 为什么：
/// - 预览页与发布页的内联正文（`DiaryInlinePageBuilder`）或虚拟列表缓存区可能
///   存在几十张图与多段视频，不经门控会同时解码、占满 `ImageCache` 与硬件解码器；
/// - 翻页器的缓存邻页与被压在路由栈下层的页面 `TickerMode` 已关闭，不该保留
///   活着的解码任务或原生播放器。
///
/// 位于 [DiaryMediaViewportScope] 内时接入统一协调器，单块零 `WidgetsBindingObserver`
/// 与零 `ScrollPosition` 监听；位于独立子树（如静态头图 / 单测）时自动回退为本地观测。
/// 使用滞回区间（[activateMargin] < [deactivateMargin]），避免在视口边缘轻微来回
/// 滚动时反复卸载与重解码。离开视口后调用方仍应保留既有占位高度，防止回滚跳动。
class DiaryMediaViewportGate extends StatefulWidget {
  const DiaryMediaViewportGate({
    super.key,
    required this.builder,
    this.activateMargin = 0.8,
    this.deactivateMargin = 1.5,
    this.suspendWhenTickerDisabled = true,
    this.onActiveChanged,
  }) : assert(deactivateMargin >= activateMargin);

  final Widget Function(BuildContext context, bool active) builder;

  /// 距离视口上下边界不超过该屏数时激活媒体。
  final double activateMargin;

  /// 距离视口上下边界超过该屏数时释放媒体。
  final double deactivateMargin;

  /// `TickerMode` 关闭（被其他路由遮挡或翻页器非当前页）时是否暂停激活。
  /// 正文视频借用原生播放器进入全屏页时传 false，避免全屏途中被回收。
  final bool suspendWhenTickerDisabled;

  /// 有效激活态发生变化时在帧后回调，供宿主安全释放/回收重资源。
  final ValueChanged<bool>? onActiveChanged;

  @override
  State<DiaryMediaViewportGate> createState() => _DiaryMediaViewportGateState();
}

class _DiaryMediaViewportGateState extends State<DiaryMediaViewportGate>
    with WidgetsBindingObserver {
  static const double _scrollStepThreshold = 48;

  _DiaryMediaViewportCoordinator? _coordinator;
  ScrollableState? _scrollable;
  ScrollPosition? _position;
  ValueListenable<bool>? _scrolling;
  LongImageCaptureController? _capture;
  bool _observingMetricsLocally = false;
  bool _inRange = false;
  bool _tickerEnabled = true;
  bool _scheduled = false;
  double _lastCheckedPixels = double.nan;
  double _lastCheckedViewportDimension = double.nan;
  bool? _notifiedActive;

  bool get _active =>
      _inRange && (!widget.suspendWhenTickerDisabled || _tickerEnabled);

  void _setLocalMetricsObserver(bool enable) {
    if (_observingMetricsLocally == enable) return;
    _observingMetricsLocally = enable;
    if (enable) {
      WidgetsBinding.instance.addObserver(this);
    } else {
      WidgetsBinding.instance.removeObserver(this);
    }
  }

  @override
  void didChangeMetrics() {
    if (_scrollable != null && _capture == null) {
      _scheduleLocalCheck();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final tickerEnabled = TickerMode.valuesOf(context).enabled;
    final tickerChanged = tickerEnabled != _tickerEnabled;
    _tickerEnabled = tickerEnabled;

    final capture = LongImageCaptureScope.maybeOf(context);
    if (!identical(capture, _capture)) {
      _capture?.bandListenable.removeListener(_onCaptureBandChanged);
      _capture = capture;
      _capture?.bandListenable.addListener(_onCaptureBandChanged);
      if (capture != null) {
        _detachCoordinator();
        _detachLocalScroll();
        _scrollable = null;
        // 离屏长图预布局阶段先保持未激活，等分带渲染逐带激活，避免整篇多图同时解码。
        _inRange = false;
      }
    }

    if (capture == null) {
      final coordinator = DiaryMediaViewportScope._maybeCoordinatorOf(context);
      final scrollable = _findVerticalScrollable(context);
      if (coordinator != null && scrollable != null) {
        _detachLocalScroll();
        _scrollable = scrollable;
        if (!identical(coordinator, _coordinator)) {
          _detachCoordinator();
          _coordinator = coordinator;
          _inRange = false;
        }
        coordinator.register(this, scrollable);
      } else {
        _detachCoordinator();
        if (!identical(scrollable, _scrollable)) {
          _detachLocalScroll();
          _scrollable = scrollable;
          if (scrollable != null) {
            _position = scrollable.position;
            _position?.addListener(_onLocalScroll);
            _scrolling = _position?.isScrollingNotifier;
            _scrolling?.addListener(_onLocalScrollingStateChanged);
            _setLocalMetricsObserver(true);
            _lastCheckedPixels = double.nan;
            _lastCheckedViewportDimension = double.nan;
            _inRange = false;
          } else {
            _inRange = true;
          }
        }
      }
    }

    if (capture != null ||
        tickerChanged ||
        _scrollable != null ||
        _notifiedActive != _active) {
      _requestCheck();
    }
  }

  @override
  void didUpdateWidget(DiaryMediaViewportGate oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.activateMargin != widget.activateMargin ||
        oldWidget.deactivateMargin != widget.deactivateMargin ||
        oldWidget.suspendWhenTickerDisabled !=
            widget.suspendWhenTickerDisabled ||
        oldWidget.onActiveChanged != widget.onActiveChanged) {
      _requestCheck();
    }
  }

  void _detachCoordinator() {
    _coordinator?.unregister(this);
    _coordinator = null;
  }

  void _detachLocalScroll() {
    _position?.removeListener(_onLocalScroll);
    _scrolling?.removeListener(_onLocalScrollingStateChanged);
    _position = null;
    _scrolling = null;
    _setLocalMetricsObserver(false);
  }

  void _onLocalScroll() {
    final position = _position;
    if (position == null || !position.hasPixels) return;
    final pixels = position.pixels;
    final viewportDimension = position.hasViewportDimension
        ? position.viewportDimension
        : double.nan;
    final viewportChanged =
        !viewportDimension.isNaN &&
        (_lastCheckedViewportDimension.isNaN ||
            (viewportDimension - _lastCheckedViewportDimension).abs() >= 1.0);
    if (viewportChanged ||
        _lastCheckedPixels.isNaN ||
        (pixels - _lastCheckedPixels).abs() >= _scrollStepThreshold) {
      _scheduleLocalCheck();
    }
  }

  void _onLocalScrollingStateChanged() {
    if (_scrolling?.value == false) {
      _scheduleLocalCheck();
    }
  }

  void _requestCheck() {
    final coordinator = _coordinator;
    if (coordinator != null && _capture == null) {
      coordinator.requestCheck();
    } else {
      _scheduleLocalCheck();
    }
  }

  void _scheduleLocalCheck() {
    if (_scheduled || !mounted) return;
    _scheduled = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      if (mounted) _checkLocal();
    });
  }

  void _onCaptureBandChanged() {
    if (!mounted) return;
    if (SchedulerBinding.instance.schedulerPhase !=
        SchedulerPhase.persistentCallbacks) {
      _checkLocal();
    } else {
      _scheduleLocalCheck();
    }
  }

  void _checkLocal() {
    final capture = _capture;
    if (capture != null) {
      final band = capture.band;
      if (band == null) {
        _updateRange(false);
        return;
      }
      final box = context.findRenderObject();
      final root = capture.rootRenderBox;
      if (box is! RenderBox || root == null || !box.attached || !box.hasSize) {
        _notifyActiveIfNeeded();
        return;
      }
      final top = box.localToGlobal(Offset.zero, ancestor: root).dy;
      final bottom = top + box.size.height;
      _updateRange(band.intersects(top, bottom));
      return;
    }
    final scrollable = _scrollable;
    if (scrollable == null) {
      _updateRange(true);
      return;
    }
    final viewportObj = scrollable.context.findRenderObject();
    final viewport =
        viewportObj is RenderBox &&
            viewportObj.attached &&
            viewportObj.hasSize &&
            viewportObj.size.height > 0
        ? viewportObj
        : null;
    if (viewport != null) {
      _lastCheckedPixels = _position?.hasPixels == true ? _position!.pixels : 0;
      _lastCheckedViewportDimension = _position?.hasViewportDimension == true
          ? _position!.viewportDimension
          : viewport.size.height;
    }
    _checkWithViewport(viewport, deferActivation: false);
  }

  void _checkWithViewport(
    RenderBox? viewport, {
    required bool deferActivation,
  }) {
    if (widget.suspendWhenTickerDisabled && !_tickerEnabled) {
      _notifyActiveIfNeeded();
      return;
    }
    final box = context.findRenderObject();
    if (box is! RenderBox ||
        viewport == null ||
        !box.attached ||
        !box.hasSize) {
      _notifyActiveIfNeeded();
      return;
    }
    final top = box.localToGlobal(Offset.zero, ancestor: viewport).dy;
    final bottom = top + box.size.height;
    final vh = viewport.size.height;
    final margin =
        vh * (_inRange ? widget.deactivateMargin : widget.activateMargin);
    final nextInRange = bottom >= -margin && top <= vh + margin;
    if (deferActivation && !_inRange && nextInRange) {
      // 高速甩动期间暂缓新图解码，避免阻塞当前滚动帧；减速/停稳后立即激活。
      return;
    }
    _updateRange(nextInRange);
  }

  void _updateRange(bool nextInRange) {
    if (nextInRange != _inRange) {
      setState(() => _inRange = nextInRange);
    }
    _notifyActiveIfNeeded();
  }

  void _notifyActiveIfNeeded() {
    final current = _active;
    if (_notifiedActive == current) return;
    _notifiedActive = current;
    widget.onActiveChanged?.call(current);
  }

  @override
  void dispose() {
    _capture?.bandListenable.removeListener(_onCaptureBandChanged);
    _detachCoordinator();
    _detachLocalScroll();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _active);

  /// 越过内联正文不可滚动的 `SingleChildScrollView(NeverScrollableScrollPhysics)`，
  /// 找到真正驱动滚动与视口裁切的外层竖向 [ScrollableState]。
  static ScrollableState? _findVerticalScrollable(BuildContext context) {
    ScrollableState? result;
    context.visitAncestorElements((element) {
      if (element is StatefulElement && element.state is ScrollableState) {
        final scrollable = element.state as ScrollableState;
        if ((scrollable.axisDirection == AxisDirection.down ||
                scrollable.axisDirection == AxisDirection.up) &&
            !_isNeverScrollable(scrollable.widget.physics)) {
          result = scrollable;
          return false;
        }
      }
      return true;
    });
    return result;
  }

  static bool _isNeverScrollable(ScrollPhysics? physics) {
    for (var current = physics; current != null; current = current.parent) {
      if (current is NeverScrollableScrollPhysics) return true;
    }
    return false;
  }
}
