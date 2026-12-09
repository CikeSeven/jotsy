import 'package:appflowy_editor/appflowy_editor.dart' as af;
// 上游的页面块把正文交给内部的 ScrollablePositionedList，页头 / 页尾套
// IgnoreEditorSelectionGesture，两者都没有导出；这里按固定版本复刻页面块
// 的滚动分支（见 DiaryScrollPageBuilder）。
// ignore: implementation_imports
import 'package:appflowy_editor/src/editor/block_component/base_component/widget/ignore_parent_gesture.dart'
    show IgnoreEditorSelectionGesture;
// ignore: implementation_imports
import 'package:appflowy_editor/src/flutter/scrollable_positioned_list/scrollable_positioned_list.dart'
    show ScrollablePositionedList;
import 'package:flutter/material.dart';

import '../../models/diary_thumbnail_rows.dart';
import '../diary_media_viewport_gate.dart';
import 'diary_desktop_selection_guard.dart';
import 'diary_thumbnail_row.dart';

/// 可滚动编辑器的页面块：与上游 `PageBlockComponent` 的滚动分支逐项相同，
/// 只多一层记忆——同一次页面构建内，每一项（页头、各顶层块、页尾）只构建
/// 一次。
///
/// 为什么：上游的 ScrollablePositionedList 在 LayoutBuilder 里按视口高度计算
/// 缓存范围，高度一变就重建整张列表。软键盘升降时 Scaffold 逐帧缩小 body，
/// 可见的每个段落块（连同选区层与文字排版）因此逐帧重建，键盘拉起、收起
/// 明显卡顿。这些重建的输入（节点、渲染器、样式）都没有变：交回上一次的
/// widget 实例，框架在每一项止步；块自己的内容变化仍由各块的
/// `Consumer<Node>` 刷新，选区由块内的监听刷新。
///
/// 记忆随页面构建失效：页面块每次重建（顶层块增删、换渲染器或样式而换上
/// 新的编辑器）都会生成新的 itemBuilder 闭包，带着空的记忆，所有项照上游
/// 重建（如有序列表的序号跟着前后块变化）。收缩（shrinkWrap）的编辑器原样
/// 交给上游页面块。
///
/// 与上游唯一的不同：顶层连续的小图三张一排（diary_thumbnail_rows.dart），
/// 一排画在它第一张那一项里，其余的项为空。分排变了也整页重建
/// （[DiaryThumbnailRowsBuilder]）。
class DiaryScrollPageBuilder extends af.BlockComponentBuilder {
  DiaryScrollPageBuilder({
    required this.state,
    required this.scroll,
    this.onScrollable,
    this.initialScrollIndex = 0,
  });

  final af.EditorState state;

  /// 交给上游编辑器的同一个滚动控制器（上游页面块从 Provider 读它）。
  final af.EditorScrollController scroll;

  /// 主滚动视图挂载时回调给外层 [DiaryEditor]，供标题目录等按真实
  /// [ScrollPosition] 做单列表滚动，避免触发上游双列表 `scrollTo` 冲突。
  final ValueChanged<ScrollableState>? onScrollable;

  /// 首次挂载虚拟列表时对齐到视口的项下标（用于恢复上次滚动位置）。
  final int initialScrollIndex;

  @override
  af.BlockComponentWidget build(af.BlockComponentContext context) =>
      _DiaryScrollPage(
        key: context.node.key,
        node: context.node,
        state: state,
        scroll: scroll,
        onScrollable: onScrollable,
        initialScrollIndex: initialScrollIndex,
        header: context.header,
        footer: context.footer,
        wrapper: context.wrapper,
      );
}

class _DiaryScrollPage extends af.BlockComponentStatefulWidget {
  const _DiaryScrollPage({
    super.key,
    required super.node,
    required this.state,
    required this.scroll,
    this.onScrollable,
    this.initialScrollIndex = 0,
    this.header,
    this.footer,
    this.wrapper,
  }) : super(configuration: const af.BlockComponentConfiguration());

  final af.EditorState state;
  final af.EditorScrollController scroll;
  final ValueChanged<ScrollableState>? onScrollable;
  final int initialScrollIndex;
  final Widget? header;
  final Widget? footer;
  final af.BlockComponentWrapper? wrapper;

  @override
  State<_DiaryScrollPage> createState() => _DiaryScrollPageState();
}

/// 顶层块在页面重建之间的复用条目：顶层块增删（回车换行、插入图片等）会触发
/// 页面根节点重建，未受影响的图片、视频与小图排直接复用同一 Widget 实例，
/// 避免虚拟列表 5 屏缓存区里的全部媒体块反复重建。
class _CachedScrollItem {
  const _CachedScrollItem({
    required this.nodeType,
    required this.inGrid,
    required this.align,
    required this.offsetInRun,
    required this.runLength,
    required this.rowNodes,
    required this.widget,
  });

  final String nodeType;
  final bool inGrid;
  final Object? align;
  final int offsetInRun;
  final int runLength;
  final List<af.Node> rowNodes;
  final Widget widget;

  bool matches({
    required String nodeType,
    required bool inGrid,
    required Object? align,
    required int offsetInRun,
    required int runLength,
    required List<af.Node> rowNodes,
  }) {
    if (this.nodeType != nodeType ||
        this.inGrid != inGrid ||
        this.align != align ||
        this.offsetInRun != offsetInRun ||
        this.runLength != runLength ||
        this.rowNodes.length != rowNodes.length) {
      return false;
    }
    for (var i = 0; i < rowNodes.length; i++) {
      if (!identical(this.rowNodes[i], rowNodes[i])) return false;
    }
    return true;
  }
}

class _DiaryScrollPageState extends State<_DiaryScrollPage> {
  final Map<af.Node, _CachedScrollItem> _itemCache =
      <af.Node, _CachedScrollItem>{};
  Object? _lastGlobalSignature;
  Widget? _lastHeader;
  Widget? _cachedHeader;
  Widget? _lastFooter;
  Widget? _cachedFooter;
  int _lastItemsLength = 0;

  @override
  Widget build(BuildContext context) {
    if (widget.scroll.shrinkWrap) {
      return af.PageBlockComponent(
        node: widget.node,
        header: widget.header,
        footer: widget.footer,
        wrapper: widget.wrapper,
      );
    }
    // 分排变了（某张图片设为 / 取消小图）也要整页重建，见该组件。
    return DiaryThumbnailRowsBuilder(
      state: widget.state,
      root: widget.node,
      builder: _buildList,
    );
  }

  Widget _buildList(BuildContext context) {
    final header = widget.header;
    final footer = widget.footer;
    final wrapper = widget.wrapper;
    final state = widget.state;
    final scroll = widget.scroll;
    final items = widget.node.children;
    final extentCount = (header == null ? 0 : 1) + (footer == null ? 0 : 1);
    final itemCount = items.length + extentCount;

    // 渲染器、样式、主题或是否单段发生变化时整体失效，保证换主题 / 改排版 /
    // 切换只读态时全部块按新配置重建。
    final globalSignature = (
      state,
      state.renderer,
      state.editorStyle.maxWidth,
      state.editorStyle.padding,
      wrapper,
      items.length == 1,
    );
    if (_lastGlobalSignature != globalSignature) {
      _lastGlobalSignature = globalSignature;
      _itemCache.clear();
    } else if (_itemCache.length > items.length ||
        items.length < _lastItemsLength) {
      // 块被删除后及时回收缓存条目，避免长期编辑持有已删节点引用。
      _itemCache.removeWhere((node, _) => node.parent != widget.node);
    }
    _lastItemsLength = items.length;

    if (!identical(header, _lastHeader)) {
      _lastHeader = header;
      _cachedHeader = header == null
          ? null
          : IgnoreEditorSelectionGesture(child: header);
    }
    if (!identical(footer, _lastFooter)) {
      _lastFooter = footer;
      _cachedFooter = footer == null
          ? null
          : IgnoreEditorSelectionGesture(child: footer);
    }

    // 本次构建内的下标记忆：软键盘逐帧改变视口高度时所有项（含列表）直接复用。
    final built = <int, Widget>{};

    Widget block(BuildContext context, af.Node node) {
      final child = state.renderer.build(context, node);
      return wrapper == null
          ? child
          : wrapper(context, node: node, child: child);
    }

    Widget buildItem(BuildContext context, int index) {
      if (_cachedHeader != null && index == 0) {
        return _cachedHeader!;
      }
      if (_cachedFooter != null && index == itemCount - 1) {
        return _cachedFooter!;
      }
      final position = index - (header == null ? 0 : 1);
      final node = items[position];
      // 并排的小图都画在这一排第一张那一项里（DiaryThumbnailRowView），其余
      // 的项是空的：列表的下标仍与顶层块一一对应，上游按下标算可见范围、
      // 跳转都不受影响。已知顶层下标直接 O(1) 分排，避免 `node.path` 扫描。
      final row = diaryThumbnailRowAt(items, position);
      if (row.start != position) return const SizedBox.shrink();

      // 有序 / 无序列表与引用块依赖相邻同级块（连续序号、继承样式或相接的引用竖条），
      // 顶层增删或块类型变化时照常重建。
      final siblingDependent =
          node.type == af.NumberedListBlockKeys.type ||
          node.type == af.BulletedListBlockKeys.type ||
          node.type == af.QuoteBlockKeys.type;
      final inGrid = diaryThumbnailRowInGrid(items, row);
      final List<af.Node> rowNodes;
      final Object? align;
      final int offsetInRun;
      final int runLength;
      if (inGrid) {
        rowNodes = <af.Node>[
          for (var i = row.start; i < row.end; i++) items[i],
        ];
        align = node.attributes['align'];
        final run = diaryThumbnailRunAt(items, position);
        offsetInRun = run == null ? -1 : row.start - run.start;
        runLength = run == null ? -1 : run.end - run.start;
      } else {
        rowNodes = const <af.Node>[];
        align = null;
        offsetInRun = -1;
        runLength = -1;
      }

      if (!siblingDependent) {
        final cached = _itemCache[node];
        if (cached != null &&
            cached.matches(
              nodeType: node.type,
              inGrid: inGrid,
              align: align,
              offsetInRun: offsetInRun,
              runLength: runLength,
              rowNodes: rowNodes,
            )) {
          return cached.widget;
        }
      }

      final Widget child;
      if (inGrid) {
        child = DiaryThumbnailRowView(
          align: align,
          nodes: rowNodes,
          children: <Widget>[for (final item in rowNodes) block(context, item)],
        );
      } else {
        child = block(context, node);
      }
      final wrapped = Center(
        child: Container(
          constraints: BoxConstraints(
            maxWidth: state.editorStyle.maxWidth ?? double.infinity,
          ),
          padding: state.editorStyle.padding,
          child: child,
        ),
      );
      if (!siblingDependent) {
        _itemCache[node] = _CachedScrollItem(
          nodeType: node.type,
          inGrid: inGrid,
          align: align,
          offsetInRun: offsetInRun,
          runLength: runLength,
          rowNodes: rowNodes,
          widget: wrapped,
        );
      }
      return wrapped;
    }

    final clampedInitialIndex = itemCount <= 0
        ? 0
        : widget.initialScrollIndex.clamp(0, itemCount - 1);
    // 协调器直接监听主 Scrollable 的 ScrollPosition（48dp 步进节流 + 滚停必查），
    // 不再把每帧触发的 itemPositions 作为 layoutChanges 传入，避免绕过节流。
    return DiarySelectionGestureGuard(
      editorState: state,
      selectionServiceKey: state.service.selectionServiceKey,
      child: DiaryMediaViewportScope(
        child: ScrollablePositionedList.builder(
          shrinkWrap: scroll.shrinkWrap,
          itemCount: itemCount,
          initialScrollIndex: clampedInitialIndex,
          itemBuilder: (BuildContext context, int index) {
            // 与上游相同，每次取项都把当前的滚动视图交给自动滚动。
            final scrollable = Scrollable.of(context);
            state.updateAutoScroller(scrollable);
            widget.onScrollable?.call(scrollable);
            return built[index] ??= buildItem(context, index);
          },
          itemScrollController: scroll.itemScrollController,
          scrollOffsetController: scroll.scrollOffsetController,
          itemPositionsListener: scroll.itemPositionsListener,
          scrollOffsetListener: scroll.scrollOffsetListener,
        ),
      ),
    );
  }
}
