import 'dart:async';

import 'package:appflowy_editor/appflowy_editor.dart' as af;
// 需要读取上游移动端光标拖动状态键，拖动光标时暂停闪烁。
// ignore: implementation_imports
import 'package:appflowy_editor/src/editor/editor_component/service/selection/mobile_selection_service.dart'
    show MobileSelectionDragMode, selectionDragModeKey;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';

import 'diary_node_path_cache.dart';

/// 事件驱动的单态块选区 / 光标容器，取代上游 `af.BlockSelectionContainer`。
///
/// 为什么：
/// 1. 上游 `BlockSelectionArea` 在每个挂载的块上都启动永久递归的
///    `addPostFrameCallback` 循环，并每帧调用 O(N) 的 `node.path`；
/// 2. 本组件始终只用一层极轻量的 [_DiarySelectionPaintBox]（单个 `RenderProxyBox`）
///    包住 [child]，选区进出时**绝不改变子树深度**，避免图片、视频或分割线在获得/
///    失去选区时被卸载重建；
/// 3. 未命中选区时（99.9% 的块）`paint` 与 `performLayout` 均直接透传，零
///    `Stack`、零 `GlobalKey`、零节点监听、零计时器；仅命中选区时在 `Canvas`
///    上直接绘制选区与闪烁光标，全部路径查询经 O(1) 的 [fastNodePath]。
class DiaryBlockSelectionContainer extends StatefulWidget {
  const DiaryBlockSelectionContainer({
    super.key,
    required this.node,
    required this.editorState,
    required this.delegate,
    required this.listenable,
    this.cursorColor = Colors.black,
    this.selectionColor = Colors.blue,
    this.blockColor = Colors.blue,
    this.supportTypes = const <af.BlockSelectionType>[
      af.BlockSelectionType.cursor,
      af.BlockSelectionType.selection,
    ],
    this.selectionAboveBlock = false,
    required this.child,
  });

  final af.Node node;
  final af.EditorState editorState;
  final af.SelectableMixin delegate;
  final ValueListenable<af.Selection?> listenable;
  final Color cursorColor;
  final Color selectionColor;
  final Color blockColor;
  final List<af.BlockSelectionType> supportTypes;
  final bool selectionAboveBlock;
  final Widget child;

  @override
  State<DiaryBlockSelectionContainer> createState() =>
      _DiaryBlockSelectionContainerState();
}

class _DiaryBlockSelectionContainerState
    extends State<DiaryBlockSelectionContainer> {
  static const Duration _blinkInterval = Duration(milliseconds: 500);

  Rect? _prevCursorRect;
  List<Rect>? _prevSelectionRects;
  Rect? _prevBlockRect;
  bool _inSelection = false;
  bool _listeningNode = false;
  bool _recomputeScheduled = false;
  bool _supportBlock = false;
  bool _supportSelection = false;
  bool _supportCursor = false;

  Timer? _blinkTimer;
  bool _cursorVisible = true;
  bool _blinkActive = false;

  @override
  void initState() {
    super.initState();
    _syncSupportFlags();
    widget.listenable.addListener(_onSelectionChanged);
    _evaluateInitialSelection();
  }

  @override
  void didUpdateWidget(DiaryBlockSelectionContainer oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncSupportFlags();
    if (!identical(oldWidget.listenable, widget.listenable)) {
      oldWidget.listenable.removeListener(_onSelectionChanged);
      widget.listenable.addListener(_onSelectionChanged);
    }
    if (!identical(oldWidget.node, widget.node)) {
      if (_listeningNode) {
        oldWidget.node.removeListener(_onNodeOrLayoutChanged);
        widget.node.addListener(_onNodeOrLayoutChanged);
      }
      _scheduleRecompute();
    } else if (_inSelection) {
      _scheduleRecompute();
    }
  }

  @override
  void dispose() {
    _stopBlink();
    widget.listenable.removeListener(_onSelectionChanged);
    _setListeningNode(false);
    super.dispose();
  }

  void _syncSupportFlags() {
    _supportBlock = widget.supportTypes.contains(af.BlockSelectionType.block);
    _supportSelection = widget.supportTypes.contains(
      af.BlockSelectionType.selection,
    );
    _supportCursor = widget.supportTypes.contains(af.BlockSelectionType.cursor);
  }

  void _setListeningNode(bool listen) {
    if (_listeningNode == listen) return;
    _listeningNode = listen;
    if (listen) {
      widget.node.addListener(_onNodeOrLayoutChanged);
    } else {
      widget.node.removeListener(_onNodeOrLayoutChanged);
    }
  }

  void _stopBlink() {
    _blinkTimer?.cancel();
    _blinkTimer = null;
    _blinkActive = false;
    _cursorVisible = true;
  }

  void _syncBlink({required bool hasCursor, required bool shouldBlink}) {
    if (!hasCursor || !shouldBlink) {
      _stopBlink();
      return;
    }
    // 每次光标移动或内容更新都先重置为可见并重算 500ms 周期，与上游 CursorState.show 一致。
    _cursorVisible = true;
    _blinkActive = true;
    _blinkTimer?.cancel();
    _blinkTimer = Timer.periodic(_blinkInterval, (_) {
      if (!mounted || !_blinkActive) {
        _stopBlink();
        return;
      }
      setState(() => _cursorVisible = !_cursorVisible);
    });
  }

  void _evaluateInitialSelection() {
    final selection = widget.listenable.value?.normalized;
    if (selection == null || !_mightApplyTo(selection)) return;
    final path = fastNodePath(widget.node);
    if (path.isEmpty || !path.inSelection(selection)) return;
    _inSelection = true;
    _setListeningNode(true);
    _scheduleRecompute();
  }

  bool _mightApplyTo(af.Selection selection) {
    if (selection.isCollapsed) {
      return _supportCursor || _supportBlock;
    }
    return _supportSelection || _supportBlock;
  }

  void _onSelectionChanged() {
    if (!mounted) return;
    final selection = widget.listenable.value?.normalized;
    if (selection == null || !_mightApplyTo(selection)) {
      _clearIfNeeded();
      return;
    }
    final path = fastNodePath(widget.node);
    if (path.isEmpty || !path.inSelection(selection)) {
      _clearIfNeeded();
      return;
    }
    final wasInSelection = _inSelection;
    _inSelection = true;
    _setListeningNode(true);
    if (!wasInSelection) {
      setState(() {});
    }
    _scheduleRecompute();
  }

  void _onNodeOrLayoutChanged() {
    if (!mounted || !_inSelection) return;
    _scheduleRecompute();
  }

  void _clearIfNeeded() {
    _stopBlink();
    if (!_inSelection &&
        _prevCursorRect == null &&
        _prevSelectionRects == null &&
        _prevBlockRect == null) {
      return;
    }
    _inSelection = false;
    _setListeningNode(false);
    _prevCursorRect = null;
    _prevSelectionRects = null;
    _prevBlockRect = null;
    if (mounted) {
      setState(() {});
    }
  }

  void _scheduleRecompute() {
    if (_recomputeScheduled || !mounted) return;
    _recomputeScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _recomputeScheduled = false;
      if (!mounted) return;
      _recomputeRects();
    });
    // 选区变化（如连续扩选）或节点内容变化发生在空闲期时不会触发 setState，
    // 必须 ensureVisualUpdate 以确保帧尾重算与选区重绘立即落到下一帧。
    SchedulerBinding.instance.ensureVisualUpdate();
  }

  void _recomputeRects() {
    final selection = widget.listenable.value?.normalized;
    if (selection == null || !_mightApplyTo(selection)) {
      _clearIfNeeded();
      return;
    }
    final path = fastNodePath(widget.node);
    if (path.isEmpty || !path.inSelection(selection)) {
      _clearIfNeeded();
      return;
    }
    final editorState = widget.editorState;
    if (editorState.selectionType == af.SelectionType.block) {
      _stopBlink();
      if (!_supportBlock || !path.inSelection(selection, isSameDepth: true)) {
        if (_prevBlockRect != null ||
            _prevCursorRect != null ||
            _prevSelectionRects != null) {
          setState(() {
            _prevBlockRect = null;
            _prevCursorRect = null;
            _prevSelectionRects = null;
          });
        }
        return;
      }
      final rect = widget.delegate.getBlockRect();
      if (_prevBlockRect != rect ||
          _prevCursorRect != null ||
          _prevSelectionRects != null) {
        setState(() {
          _prevBlockRect = rect;
          _prevCursorRect = null;
          _prevSelectionRects = null;
        });
      }
      return;
    }

    if (selection.isCollapsed) {
      if (!_supportCursor) {
        _stopBlink();
        if (_prevBlockRect != null ||
            _prevCursorRect != null ||
            _prevSelectionRects != null) {
          setState(() {
            _prevBlockRect = null;
            _prevCursorRect = null;
            _prevSelectionRects = null;
          });
        }
        return;
      }
      final rect = widget.delegate.getCursorRectInPosition(selection.start);
      final dragMode = editorState.selectionExtraInfo?[selectionDragModeKey];
      final shouldBlink =
          widget.delegate.shouldCursorBlink &&
          dragMode != MobileSelectionDragMode.cursor;
      _syncBlink(hasCursor: rect != null, shouldBlink: shouldBlink);
      if (rect != _prevCursorRect ||
          _prevBlockRect != null ||
          _prevSelectionRects != null ||
          !_cursorVisible) {
        setState(() {
          _prevCursorRect = rect;
          _prevBlockRect = null;
          _prevSelectionRects = null;
          _cursorVisible = true;
        });
      }
      return;
    }

    _stopBlink();
    if (_supportSelection) {
      final rects = widget.delegate.getRectsInSelection(selection);
      if (!listEquals(rects, _prevSelectionRects) ||
          _prevCursorRect != null ||
          _prevBlockRect != null) {
        setState(() {
          _prevSelectionRects = rects;
          _prevCursorRect = null;
          _prevBlockRect = null;
        });
      }
    } else if (_prevBlockRect != null ||
        _prevCursorRect != null ||
        _prevSelectionRects != null) {
      setState(() {
        _prevBlockRect = null;
        _prevCursorRect = null;
        _prevSelectionRects = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final selection = _inSelection ? widget.listenable.value?.normalized : null;
    if (!_inSelection || selection == null) {
      return _DiarySelectionPaintBox(
        active: false,
        selectionAboveBlock: widget.selectionAboveBlock,
        selectionColor: widget.selectionColor,
        blockColor: widget.blockColor,
        cursorColor: widget.cursorColor,
        cursorStyle: widget.delegate.cursorStyle,
        cursorVisible: false,
        selectionRadius: 0.0,
        child: widget.child,
      );
    }

    final editorState = widget.editorState;
    final isBlockSelection =
        editorState.selectionType == af.SelectionType.block;
    final Rect? blockRect = isBlockSelection && _supportBlock
        ? _prevBlockRect
        : null;
    final EdgeInsets? blockMargin = blockRect == null
        ? null
        : editorState.service.rendererService
              .blockComponentBuilder(widget.node.type)
              ?.configuration
              .blockSelectionAreaMargin(widget.node);

    List<Rect>? selectionRects;
    if (!isBlockSelection && !selection.isCollapsed && _supportSelection) {
      final rects = _prevSelectionRects;
      if (rects != null &&
          rects.isNotEmpty &&
          !(rects.length == 1 && rects.first.width == 0)) {
        selectionRects = rects;
      }
    }
    final selectionRadius = editorState.selectionExtraInfo is Map
        ? (editorState.selectionExtraInfo![af.selectionExtraInfoSelectionRadius]
                  as double?) ??
              0.0
        : 0.0;

    final Rect? cursorRect =
        !isBlockSelection && selection.isCollapsed && _supportCursor
        ? _prevCursorRect
        : null;

    return _DiarySelectionPaintBox(
      active: true,
      selectionAboveBlock: widget.selectionAboveBlock,
      blockRect: blockRect,
      blockMargin: blockMargin,
      blockColor: widget.blockColor,
      selectionRects: selectionRects,
      selectionColor: widget.selectionColor,
      selectionRadius: selectionRadius,
      cursorRect: cursorRect,
      cursorColor: widget.cursorColor,
      cursorStyle: widget.delegate.cursorStyle,
      cursorVisible: _cursorVisible,
      onLayoutChanged: _onNodeOrLayoutChanged,
      child: widget.child,
    );
  }
}

/// 恒定深度的轻量选区 / 光标绘制盒：
/// - 处于空闲态（`active == false`）时 `paint` 与 `performLayout` 零开销直通；
/// - 处于选中态时直接在同一 `Canvas` 绘制块选底色、文字选区矩形与闪烁光标，
///   并在子块尺寸变化时通知重新计算选区几何，绝不卸载重建 [child]。
class _DiarySelectionPaintBox extends SingleChildRenderObjectWidget {
  const _DiarySelectionPaintBox({
    required this.active,
    required this.selectionAboveBlock,
    this.blockRect,
    this.blockMargin,
    required this.blockColor,
    this.selectionRects,
    required this.selectionColor,
    required this.selectionRadius,
    this.cursorRect,
    required this.cursorColor,
    required this.cursorStyle,
    required this.cursorVisible,
    this.onLayoutChanged,
    required super.child,
  });

  final bool active;
  final bool selectionAboveBlock;
  final Rect? blockRect;
  final EdgeInsets? blockMargin;
  final Color blockColor;
  final List<Rect>? selectionRects;
  final Color selectionColor;
  final double selectionRadius;
  final Rect? cursorRect;
  final Color cursorColor;
  final af.CursorStyle cursorStyle;
  final bool cursorVisible;
  final VoidCallback? onLayoutChanged;

  @override
  _RenderDiarySelectionPaintBox createRenderObject(BuildContext context) =>
      _RenderDiarySelectionPaintBox(
        active: active,
        selectionAboveBlock: selectionAboveBlock,
        blockRect: blockRect,
        blockMargin: blockMargin,
        blockColor: blockColor,
        selectionRects: selectionRects,
        selectionColor: selectionColor,
        selectionRadius: selectionRadius,
        cursorRect: cursorRect,
        cursorColor: cursorColor,
        cursorStyle: cursorStyle,
        cursorVisible: cursorVisible,
        onLayoutChanged: onLayoutChanged,
      );

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderDiarySelectionPaintBox renderObject,
  ) {
    renderObject.update(
      active: active,
      selectionAboveBlock: selectionAboveBlock,
      blockRect: blockRect,
      blockMargin: blockMargin,
      blockColor: blockColor,
      selectionRects: selectionRects,
      selectionColor: selectionColor,
      selectionRadius: selectionRadius,
      cursorRect: cursorRect,
      cursorColor: cursorColor,
      cursorStyle: cursorStyle,
      cursorVisible: cursorVisible,
      onLayoutChanged: onLayoutChanged,
    );
  }
}

class _RenderDiarySelectionPaintBox extends RenderProxyBox {
  _RenderDiarySelectionPaintBox({
    required this.active,
    required this.selectionAboveBlock,
    required this.blockRect,
    required this.blockMargin,
    required this.blockColor,
    required this.selectionRects,
    required this.selectionColor,
    required this.selectionRadius,
    required this.cursorRect,
    required this.cursorColor,
    required this.cursorStyle,
    required this.cursorVisible,
    required this.onLayoutChanged,
  });

  bool active;
  bool selectionAboveBlock;
  Rect? blockRect;
  EdgeInsets? blockMargin;
  Color blockColor;
  List<Rect>? selectionRects;
  Color selectionColor;
  double selectionRadius;
  Rect? cursorRect;
  Color cursorColor;
  af.CursorStyle cursorStyle;
  bool cursorVisible;
  VoidCallback? onLayoutChanged;
  Size? _lastSize;

  void update({
    required bool active,
    required bool selectionAboveBlock,
    required Rect? blockRect,
    required EdgeInsets? blockMargin,
    required Color blockColor,
    required List<Rect>? selectionRects,
    required Color selectionColor,
    required double selectionRadius,
    required Rect? cursorRect,
    required Color cursorColor,
    required af.CursorStyle cursorStyle,
    required bool cursorVisible,
    required VoidCallback? onLayoutChanged,
  }) {
    final needsPaint =
        this.active != active ||
        this.selectionAboveBlock != selectionAboveBlock ||
        this.blockRect != blockRect ||
        this.blockMargin != blockMargin ||
        this.blockColor != blockColor ||
        !listEquals(this.selectionRects, selectionRects) ||
        this.selectionColor != selectionColor ||
        this.selectionRadius != selectionRadius ||
        this.cursorRect != cursorRect ||
        this.cursorColor != cursorColor ||
        this.cursorStyle != cursorStyle ||
        this.cursorVisible != cursorVisible;
    this.active = active;
    this.selectionAboveBlock = selectionAboveBlock;
    this.blockRect = blockRect;
    this.blockMargin = blockMargin;
    this.blockColor = blockColor;
    this.selectionRects = selectionRects;
    this.selectionColor = selectionColor;
    this.selectionRadius = selectionRadius;
    this.cursorRect = cursorRect;
    this.cursorColor = cursorColor;
    this.cursorStyle = cursorStyle;
    this.cursorVisible = cursorVisible;
    this.onLayoutChanged = onLayoutChanged;
    if (!active) {
      _lastSize = null;
    }
    if (needsPaint) {
      markNeedsPaint();
    }
  }

  @override
  void performLayout() {
    super.performLayout();
    if (!active) return;
    if (_lastSize != null && _lastSize != size) {
      onLayoutChanged?.call();
    }
    _lastSize = size;
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (!active) {
      super.paint(context, offset);
      return;
    }
    if (!selectionAboveBlock) {
      _paintNonCursor(context.canvas, offset);
    }
    super.paint(context, offset);
    if (selectionAboveBlock) {
      _paintNonCursor(context.canvas, offset);
    }
    _paintCursor(context.canvas, offset);
  }

  void _paintNonCursor(Canvas canvas, Offset offset) {
    final rect = blockRect;
    if (rect != null) {
      final adjusted = blockMargin != null
          ? blockMargin!.deflateRect(rect)
          : rect;
      if (!adjusted.isEmpty) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            adjusted.shift(offset),
            const Radius.circular(4),
          ),
          Paint()..color = blockColor,
        );
      }
      return;
    }
    final rects = selectionRects;
    if (rects == null || rects.isEmpty) return;
    final paint = Paint()..color = selectionColor;
    if (selectionRadius > 0) {
      final radius = Radius.circular(selectionRadius);
      for (final item in rects) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(item.shift(offset), radius),
          paint,
        );
      }
    } else {
      for (final item in rects) {
        canvas.drawRect(item.shift(offset), paint);
      }
    }
  }

  void _paintCursor(Canvas canvas, Offset offset) {
    final rect = cursorRect;
    if (rect == null || !cursorVisible) return;
    final shifted = rect.shift(offset);
    switch (cursorStyle) {
      case af.CursorStyle.verticalLine:
        canvas.drawRect(shifted, Paint()..color = cursorColor);
      case af.CursorStyle.borderLine:
        canvas.drawRect(
          shifted.deflate(1),
          Paint()
            ..color = cursorColor
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2,
        );
      case af.CursorStyle.cover:
        canvas.drawRect(
          shifted,
          Paint()..color = cursorColor.withValues(alpha: 0.2),
        );
    }
  }
}
