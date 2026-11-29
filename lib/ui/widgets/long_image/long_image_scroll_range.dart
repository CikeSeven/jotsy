import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:node_diary/ui/diaries/widgets/diary_media_viewport_gate.dart';

import 'long_image_capture_scope.dart';

/// 算出自身落在最近的真实竖向滚动视口里（上下各多算 [marginViewports] 个视口高）
/// 的那一段，按占自身高度的比例（0 为顶、1 为底）交给 [builder]。
///
/// 完整展开的长图可能有十几屏高，整张的分片同时解码要几十 MB；按可见范围只
/// 构建附近的分片（`LongImageTilesView`），滚走的分片卸载后可被 ImageCache
/// 回收。上下多留的视口让滚动或长图截屏时下一段已在解码。
///
/// - 范围在帧后计算（布局完成才知道位置），滚动时按步长节流且停滚必校，变化
///   超过千分之一才重建；
/// - 越过内联正文不可滚动的 `SingleChildScrollView(NeverScrollableScrollPhysics)`，
///   直接跟踪外层真实滚动视口，并监听 [DiaryMediaViewportScope] 布局变化；
/// - 整张完全落在视口与预留范围之外、或所在页 `TickerMode` 关闭时，返回空区间
///   （`start > end`），保证一张离屏长图不保留任何分片纹理；
/// - 首帧位置未知，只给顶部（0～0）；外面没有竖向滚动容器时给出整段 0～1。
class LongImageScrollRange extends StatefulWidget {
  const LongImageScrollRange({
    super.key,
    required this.builder,
    this.marginViewports = 1,
  });

  final Widget Function(BuildContext context, double start, double end) builder;
  final double marginViewports;

  @override
  State<LongImageScrollRange> createState() => _LongImageScrollRangeState();
}

class _LongImageScrollRangeState extends State<LongImageScrollRange> {
  static const double _emptyStart = 2;
  static const double _emptyEnd = -1;
  static const double _scrollStepThreshold = 24;

  ScrollableState? _scrollable;
  ScrollPosition? _position;
  ValueListenable<bool>? _scrolling;
  Listenable? _layoutChanges;
  LongImageCaptureController? _capture;
  bool _tickerEnabled = true;
  bool _scheduled = false;
  double _start = 0;
  double _end = 1;
  double _lastCheckedPixels = double.nan;
  Size? _lastLayoutSize;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _tickerEnabled = TickerMode.valuesOf(context).enabled;
    final capture = LongImageCaptureScope.maybeOf(context);
    if (!identical(capture, _capture)) {
      _capture?.bandListenable.removeListener(_onCaptureBandChanged);
      _capture = capture;
      _capture?.bandListenable.addListener(_onCaptureBandChanged);
      if (capture != null) {
        _detachScroll();
        _scrollable = null;
        _layoutChanges?.removeListener(_scheduleUpdate);
        _layoutChanges = null;
        _start = _emptyStart;
        _end = _emptyEnd;
      }
    }
    if (capture == null) {
      final scrollable = _findVerticalScrollable(context);
      if (!identical(scrollable, _scrollable)) {
        _detachScroll();
        _scrollable = scrollable;
        _position = scrollable?.position;
        _position?.addListener(_onScroll);
        _scrolling = _position?.isScrollingNotifier;
        _scrolling?.addListener(_onScrollingChanged);
        _lastCheckedPixels = double.nan;
        // 在滚动容器里：位置算出来之前只放顶部那一段，免得首帧把整张的分片
        // 都发去解码；没有滚动容器时全部构建。
        _start = 0;
        _end = scrollable == null ? 1 : 0;
      }
      final layoutChanges = DiaryMediaViewportScope.maybeOf(context);
      if (!identical(layoutChanges, _layoutChanges)) {
        _layoutChanges?.removeListener(_scheduleUpdate);
        _layoutChanges = layoutChanges;
        _layoutChanges?.addListener(_scheduleUpdate);
      }
      if (!_tickerEnabled && _scrollable != null) {
        _start = _emptyStart;
        _end = _emptyEnd;
      }
    }
    _scheduleUpdate();
  }

  @override
  void didUpdateWidget(LongImageScrollRange oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.marginViewports != widget.marginViewports) {
      _scheduleUpdate();
    }
  }

  @override
  void dispose() {
    _capture?.bandListenable.removeListener(_onCaptureBandChanged);
    _detachScroll();
    _layoutChanges?.removeListener(_scheduleUpdate);
    super.dispose();
  }

  void _detachScroll() {
    _position?.removeListener(_onScroll);
    _scrolling?.removeListener(_onScrollingChanged);
    _position = null;
    _scrolling = null;
  }

  void _onScroll() {
    final pixels = _position?.pixels;
    if (pixels == null) return;
    final isScrolling = _scrolling?.value ?? false;
    if (!isScrolling ||
        _lastCheckedPixels.isNaN ||
        (pixels - _lastCheckedPixels).abs() >= _scrollStepThreshold) {
      _scheduleUpdate();
    }
  }

  void _onScrollingChanged() {
    if (_scrolling?.value == false) {
      _scheduleUpdate();
    }
  }

  void _onCaptureBandChanged() {
    if (!mounted) {
      return;
    }
    if (SchedulerBinding.instance.schedulerPhase !=
        SchedulerPhase.persistentCallbacks) {
      _update();
    } else {
      _scheduleUpdate();
    }
  }

  /// 滚动通知可能发生在布局中途，统一推到帧后计算再 setState。
  void _scheduleUpdate() {
    if (_scheduled) {
      return;
    }
    _scheduled = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      if (mounted) {
        _update();
      }
    });
  }

  void _update() {
    final capture = _capture;
    if (capture != null) {
      final band = capture.band;
      if (band == null) {
        _applyRange(_emptyStart, _emptyEnd);
        return;
      }
      final box = context.findRenderObject();
      final root = capture.rootRenderBox;
      if (box is! RenderBox ||
          root == null ||
          !box.attached ||
          !box.hasSize ||
          box.size.height <= 0) {
        return;
      }
      final top = box.localToGlobal(Offset.zero, ancestor: root).dy;
      final height = box.size.height;
      final rawStart = (band.activeTop - top) / height;
      final rawEnd = (band.activeBottom - top) / height;
      if (rawEnd < 0 || rawStart > 1) {
        _applyRange(_emptyStart, _emptyEnd);
        return;
      }
      _applyRange(rawStart.clamp(0.0, 1.0), rawEnd.clamp(0.0, 1.0));
      return;
    }
    if (!_tickerEnabled && _scrollable != null) {
      _applyRange(_emptyStart, _emptyEnd);
      return;
    }
    final box = context.findRenderObject();
    final viewport = _scrollable?.context.findRenderObject();
    if (box is! RenderBox ||
        viewport is! RenderBox ||
        !box.attached ||
        !box.hasSize ||
        !viewport.hasSize ||
        box.size.height <= 0) {
      return;
    }
    _lastCheckedPixels = _position?.pixels ?? 0;
    final top = box.localToGlobal(Offset.zero, ancestor: viewport).dy;
    final viewportHeight = viewport.size.height;
    final margin = viewportHeight * widget.marginViewports;
    final height = box.size.height;
    final rawStart = (-top - margin) / height;
    final rawEnd = (-top + viewportHeight + margin) / height;
    if (rawEnd < 0 || rawStart > 1) {
      _applyRange(_emptyStart, _emptyEnd);
      return;
    }
    final start = rawStart.clamp(0.0, 1.0);
    final end = rawEnd.clamp(0.0, 1.0);
    _applyRange(start, end);
  }

  void _applyRange(double start, double end) {
    if ((start - _start).abs() < 1e-3 && (end - _end).abs() < 1e-3) {
      return;
    }
    setState(() {
      _start = start;
      _end = end;
    });
  }

  @override
  Widget build(BuildContext context) {
    final child = widget.builder(context, _start, _end);
    if (_scrollable == null) {
      return child;
    }
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final size = constraints.biggest;
        if (size != _lastLayoutSize) {
          _lastLayoutSize = size;
          _scheduleUpdate();
        }
        return child;
      },
    );
  }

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
