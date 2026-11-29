import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// 离屏长图捕获当前正在光栅化的逻辑纵坐标带（相对捕获根 [RepaintBoundary]）。
///
/// [margin] 为上下预留的安全余量（逻辑像素），让紧邻边界的图片、阴影或长图
/// 分片在当前带已激活并完成解码，避免跨带边界处出现缺图或闪烁。
@immutable
class LongImageCaptureBand {
  const LongImageCaptureBand({
    required this.top,
    required this.bottom,
    this.margin = 48,
  });

  final double top;
  final double bottom;
  final double margin;

  double get activeTop => top - margin;
  double get activeBottom => bottom + margin;

  /// 纵坐标区间 `[itemTop, itemBottom]` 是否与本带的激活区间相交。
  bool intersects(double itemTop, double itemBottom) =>
      itemBottom >= activeTop && itemTop <= activeBottom;

  @override
  bool operator ==(Object other) =>
      other is LongImageCaptureBand &&
      other.top == top &&
      other.bottom == bottom &&
      other.margin == margin;

  @override
  int get hashCode => Object.hash(top, bottom, margin);
}

/// 离屏长图捕获会话的协调器。
///
/// - 通过 [bandListenable] 向 `DiaryMediaViewportGate` 与 `LongImageScrollRange`
///   广播当前要光栅化的逻辑像素带：预布局阶段为 `null`（所有门控保持占位、
///   不解码大量图片），分带光栅化阶段逐带推进，只激活与当前带相交的媒体，
///   从而在多图超长日记下既不 OOM 又保持精确布局；
/// - 通过 [track] 登记非 `Image` 类的异步准备任务（如视频封面帧提取与元信息
///   探测），让捕获管线精确等待当前带所有异步资源落定后再光栅化，无需盲猜延时。
class LongImageCaptureController {
  LongImageCaptureController({
    Map<String, Size?> pinnedImageDimensions = const <String, Size?>{},
  }) : _pinnedImageDimensions = Map<String, Size?>.unmodifiable(
         pinnedImageDimensions,
       ),
       boundaryKey = GlobalKey(debugLabel: 'long_image_capture_boundary');

  /// 包住整棵离屏内容的 [RepaintBoundary] 键，同时作为各门控计算相对纵坐标的
  /// 祖先坐标系。
  final GlobalKey boundaryKey;

  /// 本次离屏捕获会话钉住的图片原始像素尺寸表（含无法读取的 null），独立于
  /// 全局 512 容量 LRU `ImageDimensions`，避免超过 512 张不同图片的日记前序
  /// 条目被淘汰后在预布局阶段退回默认占位高度。
  final Map<String, Size?> _pinnedImageDimensions;

  final ValueNotifier<LongImageCaptureBand?> _band =
      ValueNotifier<LongImageCaptureBand?>(null);
  final Set<Future<void>> _pending = <Future<void>>{};
  bool _disposed = false;

  /// 本次捕获会话是否已钉住 [source] 的尺寸结果（含 null）。
  bool isImageDimensionPinned(String source) =>
      _pinnedImageDimensions.containsKey(source);

  /// 本次捕获会话钉住的 [source] 尺寸；先用 [isImageDimensionPinned] 区分
  /// “未钉住”与“已探测为 null”。
  Size? pinnedImageDimension(String source) => _pinnedImageDimensions[source];

  /// 当前激活的逻辑纵坐标带；预布局阶段为 null。
  ValueListenable<LongImageCaptureBand?> get bandListenable => _band;
  LongImageCaptureBand? get band => _band.value;

  /// 捕获根对应的 [RenderBox]；未挂载或尚未布局时为 null。
  RenderBox? get rootRenderBox {
    final obj = boundaryKey.currentContext?.findRenderObject();
    return obj is RenderBox && obj.attached && obj.hasSize ? obj : null;
  }

  /// 切换当前待光栅化的逻辑纵坐标带。
  void setBand(LongImageCaptureBand? next) {
    if (_disposed || _band.value == next) {
      return;
    }
    _band.value = next;
  }

  /// 登记一项与当前画面相关的异步任务（失败会被吞掉并视为结束，避免阻断捕获）。
  void track(Future<Object?>? future) {
    if (_disposed || future == null) {
      return;
    }
    late final Future<void> wrapped;
    wrapped = future
        .then<void>((_) {}, onError: (Object _, StackTrace _) {})
        .whenComplete(() => _pending.remove(wrapped));
    _pending.add(wrapped);
  }

  /// 等待所有已登记的异步任务完成（含等待期间新登记的）；返回是否实际有任务在
  /// 超时前完成（需要再推进一帧绘制）。
  ///
  /// 发生超时时立即把本轮已超时的任务从 `_pending` 中移除，防止外层收敛循环
  /// 在后续轮次或后续条带反复对同一个永不完成的 Future 干等完整的 [timeout]。
  Future<bool> waitForPendingTasks({
    Duration timeout = const Duration(seconds: 10),
  }) async {
    if (_pending.isEmpty) {
      return false;
    }
    final deadline = DateTime.now().add(timeout);
    var completedAny = false;
    while (_pending.isNotEmpty) {
      final remaining = deadline.difference(DateTime.now());
      if (remaining <= Duration.zero) {
        _pending.clear();
        break;
      }
      final snapshot = _pending.toList(growable: false);
      try {
        await Future.wait<void>(snapshot).timeout(remaining);
        completedAny = true;
      } on TimeoutException {
        _pending.removeAll(snapshot);
        break;
      }
    }
    return completedAny;
  }

  void dispose() {
    if (_disposed) {
      return;
    }
    _disposed = true;
    _pending.clear();
    _band.dispose();
  }
}

/// 向离屏长图捕获子树提供 [LongImageCaptureController]。
///
/// 非捕获场景下 [maybeOf] 返回 null，日常阅读与编辑组件零开销、行为完全不变。
/// 当前像素带变化经 [LongImageCaptureController.bandListenable] 精准通知门控
/// 组件，不触发整棵页面树重建。
class LongImageCaptureScope extends InheritedWidget {
  const LongImageCaptureScope({
    super.key,
    required this.controller,
    required super.child,
  });

  final LongImageCaptureController controller;

  static LongImageCaptureController? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<LongImageCaptureScope>()
      ?.controller;

  /// 读取最近的捕获控制器而不建立依赖（适合在 `initState` 或回调中调用）。
  static LongImageCaptureController? readOf(BuildContext context) => context
      .getInheritedWidgetOfExactType<LongImageCaptureScope>()
      ?.controller;

  /// 是否正处于离屏长图捕获子树中（跳过图片淡入与播放器过渡动画）。
  static bool isCapturingOf(BuildContext context) => maybeOf(context) != null;

  @override
  bool updateShouldNotify(LongImageCaptureScope oldWidget) =>
      !identical(controller, oldWidget.controller);
}
