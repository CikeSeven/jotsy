import 'dart:ui';

/// 追踪画布上的用户视口手势累计幅度，决定何时触发收起顶栏。
///
/// 职责边界：纯状态机，只负责累计连续手势（拖动 / 捏合 / 触控板）与离散
/// 滚轮（平移 / Ctrl 缩放）的幅度并按阈值判定，不操作视口也不持有 UI 引用。
///
/// 状态切换：
/// - 连续手势：`startGesture` 清空当次手势与离散滚轮累计；`recordGestureUpdate`
///   累计位移与缩放比例，单次手势只上报一次；`finishGesture` 清理状态并把
///   松手后的惯性滑行位移合并进未上报的手势判定。
/// - 离散滚轮：相邻两次滚轮间隔超过 [wheelAccumulateWindow]（或时间戳回退）
///   时重置累计，避免零散微调跨时段叠加触发收起；达到阈值后清零以便下次
///   从头累计。
class MindMapViewportGestureTracker {
  MindMapViewportGestureTracker({
    this.panThreshold = defaultPanThreshold,
    this.scaleThreshold = defaultScaleThreshold,
    this.wheelAccumulateWindow = defaultWheelAccumulateWindow,
  });

  /// 画布平移超过这个屏幕距离（dp）才判定为有效视口手势，与
  /// `FloatingTopBarHost.hideScrollThreshold` 保持同一手感。
  static const double defaultPanThreshold = 72;

  /// 画布捏合 / 滚轮缩放比例变化超过这个幅度（放大至 `1 + 阈值` 或缩小至
  /// `1 / (1 + 阈值)`）才判定为有效视口手势。
  static const double defaultScaleThreshold = 0.1;

  /// 离散滚轮累计的空闲重置窗口（手势超时，非动画时长）。
  static const Duration defaultWheelAccumulateWindow = Duration(
    milliseconds: 400,
  );

  final double panThreshold;
  final double scaleThreshold;
  final Duration wheelAccumulateWindow;

  Offset _gesturePanDelta = Offset.zero;
  double _gestureZoomFactor = 1;
  bool _gestureReported = false;

  Offset _wheelPanDelta = Offset.zero;
  double _wheelZoomFactor = 1;
  Duration? _lastWheelTimestamp;

  bool _exceedsScaleThreshold(double factor) {
    if (factor <= 0) return false;
    final ratio = factor >= 1 ? factor : 1 / factor;
    return ratio >= 1 + scaleThreshold;
  }

  /// 清空离散滚轮累计（点空白处或开始新连续手势时调用）。
  void resetWheel() {
    _wheelPanDelta = Offset.zero;
    _wheelZoomFactor = 1;
    _lastWheelTimestamp = null;
  }

  /// 开始一次连续手势（拖动 / 捏合 / 触控板），同步重置离散滚轮累计。
  void startGesture() {
    _gesturePanDelta = Offset.zero;
    _gestureZoomFactor = 1;
    _gestureReported = false;
    resetWheel();
  }

  /// 记录一次连续手势更新；首次跨过平移或缩放阈值时返回 `true`。
  bool recordGestureUpdate({required Offset panDelta, double zoomFactor = 1}) {
    _gesturePanDelta += panDelta;
    if (zoomFactor > 0 && zoomFactor != 1) {
      _gestureZoomFactor *= zoomFactor;
    }
    if (_gestureReported) return false;
    final panned = _gesturePanDelta.distance >= panThreshold;
    if (panned || _exceedsScaleThreshold(_gestureZoomFactor)) {
      _gestureReported = true;
      return true;
    }
    return false;
  }

  /// 结束一次连续手势并清理状态；若此前尚未触发且叠加松手惯性 [inertialPanDelta]
  /// 后跨过平移阈值，则返回 `true`。
  bool finishGesture({Offset inertialPanDelta = Offset.zero}) {
    final panDelta = _gesturePanDelta;
    final reported = _gestureReported;
    _gesturePanDelta = Offset.zero;
    _gestureZoomFactor = 1;
    _gestureReported = false;
    if (reported || inertialPanDelta == Offset.zero) return false;
    return (panDelta + inertialPanDelta).distance >= panThreshold;
  }

  void _prepareWheel(Duration timestamp) {
    final last = _lastWheelTimestamp;
    if (last != null &&
        (timestamp < last || timestamp - last > wheelAccumulateWindow)) {
      resetWheel();
    }
    _lastWheelTimestamp = timestamp;
  }

  /// 记录一次桌面滚轮平移；跨过平移阈值时清零并返回 `true`。
  bool recordWheelPan(Offset delta, Duration timestamp) {
    _prepareWheel(timestamp);
    _wheelPanDelta += delta;
    if (_wheelPanDelta.distance >= panThreshold) {
      resetWheel();
      return true;
    }
    return false;
  }

  /// 记录一次桌面 Ctrl / ⌘ + 滚轮缩放；跨过缩放阈值时清零并返回 `true`。
  bool recordWheelZoom(double factor, Duration timestamp) {
    _prepareWheel(timestamp);
    if (factor > 0) _wheelZoomFactor *= factor;
    if (_exceedsScaleThreshold(_wheelZoomFactor)) {
      resetWheel();
      return true;
    }
    return false;
  }
}
