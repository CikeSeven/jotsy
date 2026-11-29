import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:node_diary/core/services/long_image_tile_service.dart';
import 'package:node_diary/ui/diaries/widgets/diary_media_viewport_gate.dart';
import 'package:node_diary/ui/widgets/long_image/long_image_capture_scope.dart';
import 'package:node_diary/ui/widgets/long_image/long_image_tile_window.dart';
import 'package:node_diary/ui/widgets/long_image/long_image_tiles_view.dart';

/// 面向正文完整展示长图（`DiaryLongImageFull`）的零冗余重建分片视口。
///
/// 与通用 [LongImageScrollRange]（按连续浮点千分之一阈值重建）相比，本组件把
/// 滚动视口直接映射为离散的分片下标区间（[computeLongImageTileWindow]）：
/// - **滚动内零重建**：在同一批分片覆盖的数百～上千像素滚动过程中，分片下标
///   区间不变，绝不触发 `setState`、不重建 `Stack` / `Image`；
/// - **首帧零浪费**：位于滚动容器内时首帧先挂载空区间，等首帧布局测量完成后
///   直接挂载实际可见分片——从日记底部向上滚入长图末尾时不再白白解码第 0 片；
/// - **方向预取 + 滞回防抖**：沿滚动方向提前 0.75 屏预取，已挂分片在 1.25 屏
///   滞回带内保活，消除接缝回拉抖动；
/// - **高速甩动抑制**：连续高速度甩动时关闭视口外预取，停稳或减速后立刻补齐；
/// - **布局联动 + 路由挂起**：监听 [DiaryMediaViewportScope] 与 [TickerMode]，
///   上方块展开/折叠或离开页面时立即校正/卸载全部分片。
class LongImageTiledViewport extends StatefulWidget {
  const LongImageTiledViewport({
    super.key,
    required this.tiles,
    required this.decodeWidth,
    required this.providerOf,
    this.onTileLoadError,
  });

  final LongImageTiles tiles;
  final int decodeWidth;
  final ImageProvider Function(String path) providerOf;
  final VoidCallback? onTileLoadError;

  @override
  State<LongImageTiledViewport> createState() => _LongImageTiledViewportState();
}

class _LongImageTiledViewportState extends State<LongImageTiledViewport> {
  /// 主动拖动/滚动期间忽略小于该步长（逻辑像素）的微位移，减少几何查询；
  /// 停止滚动或程序 `jumpTo` 时立即无条件校正。
  static const double _scrollStepThreshold = 24;

  final Stopwatch _clock = Stopwatch()..start();
  ScrollableState? _scrollable;
  ScrollPosition? _position;
  ValueListenable<bool>? _scrolling;
  Listenable? _layoutChanges;
  LongImageCaptureController? _capture;
  bool _tickerEnabled = true;
  bool _scheduled = false;

  LongImageTileRange _range = LongImageTileRange.empty;
  double _lastCheckedPixels = double.nan;
  double _lastScrollPixels = double.nan;
  int _lastScrollMicros = 0;
  double _scrollDirection = 0;
  double _velocityDpPerSec = 0;
  bool _flinging = false;
  Size? _lastLayoutSize;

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
        _detachScroll();
        _scrollable = null;
        _layoutChanges?.removeListener(_scheduleUpdate);
        _layoutChanges = null;
        _resetMotion();
        _range = LongImageTileRange.empty;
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
        _resetMotion();
        _range = scrollable == null
            ? _allTilesRange()
            : LongImageTileRange.empty;
      }

      final layoutChanges = DiaryMediaViewportScope.maybeOf(context);
      if (!identical(layoutChanges, _layoutChanges)) {
        _layoutChanges?.removeListener(_scheduleUpdate);
        _layoutChanges = layoutChanges;
        _layoutChanges?.addListener(_scheduleUpdate);
      }

      if (!_tickerEnabled && _scrollable != null) {
        _range = LongImageTileRange.empty;
      }
    }

    if (capture != null || tickerChanged || _scrollable != null) {
      _scheduleUpdate();
    }
  }

  @override
  void didUpdateWidget(LongImageTiledViewport oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.tiles, widget.tiles)) {
      _range = _capture == null && _scrollable == null
          ? _allTilesRange()
          : LongImageTileRange.empty;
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

  LongImageTileRange _allTilesRange() => widget.tiles.tiles.isEmpty
      ? LongImageTileRange.empty
      : LongImageTileRange(0, widget.tiles.tiles.length - 1);

  void _detachScroll() {
    _position?.removeListener(_onScroll);
    _scrolling?.removeListener(_onScrollingChanged);
    _position = null;
    _scrolling = null;
  }

  void _resetMotion() {
    _lastCheckedPixels = double.nan;
    _lastScrollPixels = double.nan;
    _lastScrollMicros = 0;
    _scrollDirection = 0;
    _velocityDpPerSec = 0;
    _flinging = false;
  }

  void _onScroll() {
    final pixels = _position?.pixels;
    if (pixels == null) return;
    final nowMicros = _clock.elapsedMicroseconds;
    final isScrolling = _scrolling?.value ?? false;

    if (!_lastScrollPixels.isNaN) {
      final delta = pixels - _lastScrollPixels;
      if (delta != 0) {
        _scrollDirection = delta > 0 ? 1 : -1;
      }
      final dtMicros = nowMicros - _lastScrollMicros;
      if (isScrolling && dtMicros > 0 && dtMicros < 250000) {
        final instant = delta.abs() * 1e6 / dtMicros;
        _velocityDpPerSec = _velocityDpPerSec == 0
            ? instant
            : _velocityDpPerSec * 0.65 + instant * 0.35;
        _flinging = _velocityDpPerSec >= kLongImageFlingVelocityThreshold;
      } else {
        // 非连续滚动（例如程序 jumpTo 或停顿后重新开始）不算高速甩动。
        _velocityDpPerSec = 0;
        _flinging = false;
      }
    }
    _lastScrollPixels = pixels;
    _lastScrollMicros = nowMicros;

    if (!isScrolling ||
        _lastCheckedPixels.isNaN ||
        (pixels - _lastCheckedPixels).abs() >= _scrollStepThreshold) {
      _scheduleUpdate();
    }
  }

  void _onScrollingChanged() {
    if (_scrolling?.value == false) {
      _velocityDpPerSec = 0;
      _flinging = false;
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

  void _scheduleUpdate() {
    if (_scheduled || !mounted) {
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
        _applyRange(LongImageTileRange.empty);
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
        _applyRange(LongImageTileRange.empty);
        return;
      }
      _applyRange(
        longImageTilesInNormalizedRange(
          widget.tiles,
          rawStart.clamp(0.0, 1.0),
          rawEnd.clamp(0.0, 1.0),
        ),
      );
      return;
    }
    if (_scrollable == null) {
      _applyRange(_allTilesRange());
      return;
    }
    if (!_tickerEnabled) {
      _applyRange(LongImageTileRange.empty);
      return;
    }
    final box = context.findRenderObject();
    final viewport = _scrollable?.context.findRenderObject();
    if (box is! RenderBox ||
        viewport is! RenderBox ||
        !box.attached ||
        !box.hasSize ||
        !viewport.hasSize ||
        box.size.height <= 0 ||
        viewport.size.height <= 0) {
      return;
    }
    _lastCheckedPixels = _position?.pixels ?? 0;
    final top = box.localToGlobal(Offset.zero, ancestor: viewport).dy;
    final next = computeLongImageTileWindow(
      tiles: widget.tiles,
      boxTop: top,
      boxHeight: box.size.height,
      viewportHeight: viewport.size.height,
      previous: _range,
      scrollDirection: _scrollDirection,
      flinging: _flinging,
    );
    _applyRange(next);
  }

  void _applyRange(LongImageTileRange next) {
    if (next == _range) {
      return;
    }
    setState(() => _range = next);
  }

  @override
  Widget build(BuildContext context) {
    final view = LongImageTilesView(
      tiles: widget.tiles,
      decodeWidth: widget.decodeWidth,
      visibleTileRange: _range,
      providerOf: widget.providerOf,
      onTileLoadError: widget.onTileLoadError,
    );
    if (_scrollable == null) {
      return view;
    }
    // 只有布局尺寸变化（转屏、缩放滑条拖动）时才在帧后校正一次；滚动期间
    // 自身约束不变，LayoutBuilder 不会触发。
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final size = constraints.biggest;
        if (size != _lastLayoutSize) {
          _lastLayoutSize = size;
          _scheduleUpdate();
        }
        return view;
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
