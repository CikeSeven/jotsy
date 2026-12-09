import 'package:appflowy_editor/appflowy_editor.dart' as af;
import 'package:flutter/gestures.dart' show Drag, PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../models/diary_thumbnail_rows.dart';
import '../diary_media_viewport_gate.dart';
import 'diary_desktop_selection_guard.dart';
import 'diary_text_hit_test.dart';
import 'diary_thumbnail_row.dart';

/// AppFlowy 的服务 Overlay 要求有限高度；阅读页的正文则在外部滚动视图中。
/// 此 page 先在有限视口内正常布局完整正文，再报告实际高度给外层编辑器。
/// 不使用 IntrinsicHeight：图片和长图含 LayoutBuilder，无法进行固有尺寸测量。
/// 图片解码、字体或宽度变化会重新报告尺寸，外层只在尺寸变化时更新。
class DiaryInlinePageBuilder extends af.BlockComponentBuilder {
  DiaryInlinePageBuilder({
    required this.state,
    required this.onHeight,
    required this.padding,
  });
  final af.EditorState state;
  final ValueChanged<double> onHeight;
  final EdgeInsets padding;
  @override
  af.BlockComponentWidget build(af.BlockComponentContext context) =>
      _InlinePage(
        node: context.node,
        state: state,
        onHeight: onHeight,
        padding: padding,
        header: context.header,
        footer: context.footer,
      );
}

class _InlinePage extends af.BlockComponentStatelessWidget {
  const _InlinePage({
    required super.node,
    required this.state,
    required this.onHeight,
    required this.padding,
    this.header,
    this.footer,
  }) : super(configuration: const af.BlockComponentConfiguration());
  final af.EditorState state;
  final ValueChanged<double> onHeight;
  final EdgeInsets padding;
  final Widget? header;
  final Widget? footer;

  /// 顶层块竖着排；连续的小图三张一排（diary_thumbnail_rows.dart），整排
  /// 放在第一张的位置，其余几张不再单独占行。
  Widget _buildColumn(BuildContext context) {
    final children = node.children.toList(growable: false);
    final rows = diaryThumbnailRows(children);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ?header,
        for (var i = 0; i < children.length; i++)
          if (rows[i].start == i)
            Padding(
              padding: padding,
              child: diaryThumbnailRowInGrid(children, rows[i])
                  ? DiaryThumbnailRowView(
                      align: children[i].attributes['align'],
                      nodes: children.sublist(i, rows[i].end),
                      children: [
                        for (var j = i; j < rows[i].end; j++)
                          state.renderer.build(context, children[j]),
                      ],
                    )
                  : state.renderer.build(context, children[i]),
            ),
        ?footer,
      ],
    );
  }

  @override
  Widget build(BuildContext context) => DiarySelectionGestureGuard(
    editorState: state,
    selectionServiceKey: state.service.selectionServiceKey,
    isOffsetOnDoubleTapText: !state.editable
        ? (Offset global) =>
              diaryHasTextHitAt(state, global, requireLineHorizontal: true)
        : null,
    isOffsetOnTripleTapText: !state.editable
        ? (Offset global) => diaryHasTextHitAt(state, global)
        : null,
    child: _InlineScrollProxy(
      position: Scrollable.maybeOf(context)?.position,
      // 纵向滚动转交给外层阅读页；把手命中测试由外层 DiaryEditorSelectionGestures
      // 经 OverlayPortal 提前接管，不与外层滚动争手势。
      child: _InlineViewportScope(
        onHeight: onHeight,
        // 分排变了（某张图片设为 / 取消小图）也要重建，见该组件。
        child: DiaryThumbnailRowsBuilder(
          state: state,
          root: node,
          builder: _buildColumn,
        ),
      ),
    ),
  );
}

/// 上游的 Android 泛方向 pan 识别器会赢过外层阅读页的纵向滚动，然后忽略
/// 纵向位移。正文内部的纵向识别器先接管，再交给外层 ScrollPosition，保留
/// 原有物理惯性；长按选字和选区把手不走这条链，媒体的横向拖动也不受影响。
/// 仅接收触控设备（`PointerDeviceKind.touch`），避免桌面鼠标 / 手写笔的
/// 垂直或斜向拖选被误劫持为滚动页面（#510）。
/// 同时为内层不能滚的 [SingleChildScrollView] 持有 `keepScrollOffset: false`
/// 的控制器，避免在预览翻页器中读回外层 `PageStorageKey` 的页面滚动偏移。
class _InlineScrollProxy extends StatefulWidget {
  const _InlineScrollProxy({required this.position, required this.child});
  final ScrollPosition? position;
  final Widget child;
  @override
  State<_InlineScrollProxy> createState() => _InlineScrollProxyState();
}

class _InlineScrollProxyState extends State<_InlineScrollProxy> {
  static const Set<PointerDeviceKind> _kTouchOnly = <PointerDeviceKind>{
    PointerDeviceKind.touch,
  };

  final ScrollController _controller = ScrollController(
    keepScrollOffset: false,
  );
  Drag? _drag;
  @override
  void dispose() {
    _drag?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final content = SingleChildScrollView(
      controller: _controller,
      primary: false,
      physics: const NeverScrollableScrollPhysics(),
      child: widget.child,
    );
    return widget.position == null
        ? content
        : GestureDetector(
            behavior: HitTestBehavior.translucent,
            supportedDevices: _kTouchOnly,
            onVerticalDragStart: (details) =>
                _drag = widget.position!.drag(details, () => _drag = null),
            onVerticalDragUpdate: (details) => _drag?.update(details),
            onVerticalDragEnd: (details) => _drag?.end(details),
            onVerticalDragCancel: () => _drag?.cancel(),
            child: content,
          );
  }
}

class _InlineLayoutNotifier extends ChangeNotifier {
  void notify() => notifyListeners();
}

/// 包装高度测量并向子树广播布局高度变化，供内联正文里的 [DiaryMediaViewportGate]
/// 在上方图片/块尺寸确定后重新测量与外层视口的相对位置。
class _InlineViewportScope extends StatefulWidget {
  const _InlineViewportScope({required this.onHeight, required this.child});

  final ValueChanged<double> onHeight;
  final Widget child;

  @override
  State<_InlineViewportScope> createState() => _InlineViewportScopeState();
}

class _InlineViewportScopeState extends State<_InlineViewportScope> {
  final _InlineLayoutNotifier _layoutChanges = _InlineLayoutNotifier();

  void _handleHeight(double height) {
    widget.onHeight(height);
    _layoutChanges.notify();
  }

  @override
  void dispose() {
    _layoutChanges.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => DiaryMediaViewportScope(
    layoutChanges: _layoutChanges,
    child: _MeasureHeight(onHeight: _handleHeight, child: widget.child),
  );
}

class _MeasureHeight extends SingleChildRenderObjectWidget {
  const _MeasureHeight({required this.onHeight, required super.child});
  final ValueChanged<double> onHeight;
  @override
  RenderObject createRenderObject(BuildContext context) =>
      _MeasureHeightRender(onHeight);
  @override
  void updateRenderObject(
    BuildContext context,
    covariant _MeasureHeightRender renderObject,
  ) {
    renderObject.onHeight = onHeight;
  }
}

class _MeasureHeightRender extends RenderProxyBox {
  _MeasureHeightRender(this.onHeight);
  ValueChanged<double> onHeight;
  double? _reportedHeight;
  bool _pending = false;
  @override
  void performLayout() {
    super.performLayout();
    if (size.height == _reportedHeight || _pending) return;
    _pending = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _pending = false;
      if (!attached || !hasSize || size.height == _reportedHeight) return;
      _reportedHeight = size.height;
      onHeight(size.height);
    });
  }
}
