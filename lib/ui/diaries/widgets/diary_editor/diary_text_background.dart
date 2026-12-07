/// 正文编辑器的统一文字背景绘制层（用户背景色、行内代码底色、查找高亮）。
///
/// - 输入：上游 `AppFlowyRichText` 的片段装饰回调、行内代码默认底色，以及各
///   文字块中紧贴正文挂载的 [DiaryTextBackgroundLayer]（或用于带块底色 / 未包装
///   自定义块的 [diaryTextBackgroundBuilder] 兜底）；
/// - 输出：
///   - [diaryTextBackgroundSpanDecorator]：包在行内片段装饰链最外层，按
///     UTF-16 偏移提取所有有效背景色区段（含 [DiaryScriptGlyph] 上下标与
///     查找高亮）并绑定节点对应的 `AppFlowyRichText` 上下文，同时剥离
///     [TextSpan] 的原生 `backgroundColor`；
///   - [DiaryTextBackgroundLayer] / [DiaryBackgroundBlockBuilder]：在块首帧
///     即挂载，位于容器底色（提示块 / 代码块 / 表头 / 块底色）之上、选区 /
///     正文文字 / 光标之下，首帧零延迟绘制稳定如 PDF 排版的背景带，并按布局
///     缓存与真实滚动视口可见切片保证长块重绘性能；
/// - 副作用：[DiaryTextBackgroundStore] 按 [af.Node] 以 [Expando] 弱引用缓存
///   区段、正文上下文与挂载的渲染层，随节点垃圾回收，不修改文档内容与偏移。
library;

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:appflowy_editor/appflowy_editor.dart' as af;
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../../../../core/database/diary_blocks/diary_blocks_schema.dart';
import '../../controllers/diary_quote_annotation_controller.dart';
import 'diary_first_line_indent.dart';
import 'diary_quote_annotation_painter.dart';
import 'diary_rich_text.dart';
import 'diary_script_spans.dart';
import 'diary_text_background_layout.dart';

/// 该块是否配置了上游块级背景色（`data.bgColor`）：带块底色的上游块会在内部
/// 最外层画不透明 `DecoratedBox`，外包宿主会被它盖住，需由块内部承接绘制。
bool diaryNodeHasBlockBackground(af.Node node) {
  final raw = node.attributes[af.blockComponentBackgroundColor];
  return raw is String && raw.trim().isNotEmpty;
}

/// 单份 `DiaryEditor` 持有的文字背景区段暂存表（按块节点弱引用缓存）。
///
/// 配合首帧即挂载的 [DiaryTextBackgroundLayer] 与上游 `AppFlowyRichText` 工作：
/// 1. 首帧挂载时 `AppFlowyRichText._buildRichText` 立即调用装饰器，通过
///    [recordRuns] 写入区段并绑定正文 `BuildContext`；同帧绘制阶段宿主直接
///    读取已排版的正文 [RenderParagraph] 完成绘制（无一帧延迟）；
/// 2. 后续构建中 `_buildRichTextBackground` 先调用 [beginBuild] 清空暂存并
///    触发宿主及兜底层失效（确保整段删空或清除最后一个背景时立刻清空画布），
///    随后 `_buildRichText` 重新写入最新区段并通知当帧重绘。
class DiaryTextBackgroundStore {
  final Expando<List<DiaryTextBackgroundRun>> _staging =
      Expando<List<DiaryTextBackgroundRun>>('diaryTextBackgroundStaging');
  final Expando<List<DiaryTextBackgroundRun>> _committed =
      Expando<List<DiaryTextBackgroundRun>>('diaryTextBackgroundCommitted');
  final Expando<BuildContext> _richTextContexts = Expando<BuildContext>(
    'diaryTextBackgroundRichTextContext',
  );
  final Expando<RenderDiaryTextBackground> _hosts =
      Expando<RenderDiaryTextBackground>('diaryTextBackgroundHost');
  final Expando<RenderDiaryTextBackground> _fallbacks =
      Expando<RenderDiaryTextBackground>('diaryTextBackgroundFallback');
  final Set<RenderDiaryTextBackground> _mountedLayers =
      <RenderDiaryTextBackground>{};

  DiaryQuoteAnnotationController? _quoteAnnotations;
  DiaryQuotePaintPalette? _quotePalette;

  DiaryQuoteAnnotationController? get quoteAnnotations => _quoteAnnotations;
  DiaryQuotePaintPalette? get quotePalette => _quotePalette;

  /// 配置正文引用评论标注的控制器与主题配色；切换或数据变化时仅通知受影响的
  /// 已挂载渲染层重绘，不触发 `AppFlowyEditor` 重建。
  void configureQuoteAnnotations({
    required DiaryQuoteAnnotationController? controller,
    required DiaryQuotePaintPalette? palette,
  }) {
    final controllerChanged = !identical(_quoteAnnotations, controller);
    final paletteChanged = _quotePalette != palette;
    if (!controllerChanged && !paletteChanged) return;
    if (controllerChanged) {
      _quoteAnnotations?.removeListener(_onQuoteAnnotationsChanged);
      _quoteAnnotations?.glowOpacity.removeListener(_onQuoteGlowTick);
      _quoteAnnotations = controller;
      controller?.addListener(_onQuoteAnnotationsChanged);
      controller?.glowOpacity.addListener(_onQuoteGlowTick);
    }
    _quotePalette = palette;
    _invalidateQuoteLayers(all: true);
  }

  void clearQuoteHits(af.Node node) {
    _quoteAnnotations?.clearHitRegions(node);
  }

  void _onQuoteAnnotationsChanged() => _invalidateQuoteLayers(all: true);

  void _onQuoteGlowTick() {
    final glowingId = _quoteAnnotations?.glowingCommentId;
    if (glowingId == null) {
      _invalidateQuoteLayers(all: false);
      return;
    }
    for (final layer in _mountedLayers) {
      if (!layer.attached) continue;
      final spans = _quoteAnnotations?.spansForNode(layer._node);
      if (spans != null && spans.any((s) => s.commentId == glowingId)) {
        layer.invalidateQuotes();
      }
    }
  }

  void _invalidateQuoteLayers({required bool all}) {
    final controller = _quoteAnnotations;
    for (final layer in _mountedLayers) {
      if (!layer.attached) continue;
      final hasNow =
          controller != null && controller.spansForNode(layer._node).isNotEmpty;
      if (all ? (hasNow || layer._hadQuotes) : layer._hadQuotes) {
        layer.invalidateQuotes();
      }
    }
  }

  void dispose() {
    _quoteAnnotations?.removeListener(_onQuoteAnnotationsChanged);
    _quoteAnnotations?.glowOpacity.removeListener(_onQuoteGlowTick);
    _quoteAnnotations = null;
    _quotePalette = null;
    _mountedLayers.clear();
  }

  /// 开始本节点的新一次构建，清空暂存区（空段落由此自然得到空列表）。
  void beginBuild(af.Node node) {
    _staging[node] = <DiaryTextBackgroundRun>[];
    _committed[node] = null;
    _notifyLayers(node);
  }

  /// 记录本次构建中从单个行内片段提取出的背景区段，并绑定本节点对应的
  /// `AppFlowyRichText` 构建上下文。
  void recordRuns(
    af.Node node, {
    BuildContext? richTextContext,
    required int insertOffset,
    required List<DiaryTextBackgroundRun> runs,
  }) {
    if (richTextContext != null) {
      _richTextContexts[node] = richTextContext;
    }
    var list = _staging[node];
    if (list == null || insertOffset == 0) {
      list = <DiaryTextBackgroundRun>[];
      _staging[node] = list;
    }
    if (runs.isNotEmpty) {
      list.addAll(runs);
    }
    // 失效已提交缓存，等 finishBuild / runsOf 按需线性合并一次（避免多片段 O(n²)）。
    _committed[node] = null;
    _notifyLayers(node);
  }

  void _notifyLayers(af.Node node) {
    _hosts[node]?.invalidateFromStore();
    _fallbacks[node]?.invalidateFromStore();
  }

  /// 结束本次构建并取出合并后的不可变区段列表交给绘制对象。
  List<DiaryTextBackgroundRun> finishBuild(af.Node node) {
    final cached = _committed[node];
    if (cached != null) return cached;
    final merged = mergeAdjacentDiaryBackgroundRuns(
      _staging[node] ?? const <DiaryTextBackgroundRun>[],
    );
    _committed[node] = merged;
    return merged;
  }

  /// 节点最近一次提交的合并后背景区段（只读，供测试与诊断使用）。
  List<DiaryTextBackgroundRun> runsOf(af.Node node) => finishBuild(node);

  /// 登记首帧宿主模式挂载的背景渲染对象。
  void attachHost(af.Node node, RenderDiaryTextBackground host) {
    _hosts[node] = host;
    _mountedLayers.add(host);
  }

  /// 注销已卸载或切换节点的宿主渲染对象。
  void detachHost(af.Node node, RenderDiaryTextBackground host) {
    if (identical(_hosts[node], host)) {
      _hosts[node] = null;
    }
    _mountedLayers.remove(host);
  }

  /// 登记兜底模式挂载的背景渲染对象，确保清空背景时同样能立即重绘。
  void attachFallback(af.Node node, RenderDiaryTextBackground layer) {
    _fallbacks[node] = layer;
    _mountedLayers.add(layer);
  }

  /// 注销兜底模式渲染对象。
  void detachFallback(af.Node node, RenderDiaryTextBackground layer) {
    if (identical(_fallbacks[node], layer)) {
      _fallbacks[node] = null;
    }
    _mountedLayers.remove(layer);
  }

  /// 该节点是否已由块内/块外壳的宿主模式 [DiaryTextBackgroundLayer] 接管绘制。
  bool hasMountedHost(af.Node node) => _hosts[node]?.attached ?? false;

  /// 节点已被删空（不再触发行内片段装饰）时清掉旧暂存背景。
  void clearIfNodeEmpty(af.Node node) {
    if (node.delta?.isNotEmpty == true) return;
    final existing = _staging[node];
    if (existing == null || existing.isEmpty) return;
    beginBuild(node);
  }

  /// 定位 [node] 对应的正文 [RenderParagraph]（排除 placeholder 与嵌套子块）。
  RenderParagraph? findParagraphOf(af.Node node, {RenderObject? within}) {
    final ctx = _richTextContexts[node];
    if (ctx == null || !ctx.mounted) return null;
    if (ctx is StatefulElement && ctx.state is DiaryRichTextState) {
      final direct = (ctx.state as DiaryRichTextState).mainRenderParagraph;
      if (direct != null &&
          (within == null || _isDescendantOf(direct, within))) {
        return direct;
      }
    }
    final root = ctx.findRenderObject();
    if (root == null) return null;
    final paragraph = _findMainParagraphUnderRichText(root);
    if (paragraph == null) return null;
    if (within != null && !_isDescendantOf(paragraph, within)) return null;
    return paragraph;
  }
}

/// 挂在正文行内片段装饰链最外层：提取全部背景色并从 `TextSpan` 上剥离。
///
/// [inlineCodeBackground] 为当前明暗下的行内代码默认底色：仅当片段是行内
/// 代码、未设用户 `bg_color` 且底色未被查找高亮覆写时，标记为微圆角。
af.TextSpanDecoratorForAttribute diaryTextBackgroundSpanDecorator({
  required DiaryTextBackgroundStore store,
  required Color inlineCodeBackground,
  required af.TextSpanDecoratorForAttribute inner,
}) {
  return (context, node, index, insert, before, after) {
    final decorated = inner(context, node, index, insert, before, after);
    final attrs = insert.attributes;
    final canBeInlineCodePill =
        node.type != kDiaryBlockCode &&
        attrs?['code'] == true &&
        attrs?['bg_color'] == null;
    final collector = _SpanBackgroundCollector(
      startOffset: index,
      inlineCodeBackground: canBeInlineCodePill ? inlineCodeBackground : null,
    );
    final stripped = collector.strip(decorated, null);
    store.recordRuns(
      node,
      richTextContext: context,
      insertOffset: index,
      runs: collector.runs,
    );
    return stripped;
  };
}

/// 传给 `EditorStyle.textSpanBackgroundBuilder` 的背景回调：
/// - 始终调用 `store.beginBuild(node)` 清理上一帧暂存（防止段落被删空时残余旧记录）；
/// - 正常内置文字块已首帧挂载宿主 [DiaryTextBackgroundLayer]，此处返回空列表
///   避免双画；仅对带上游块级底色或未被包装的自定义块在正文内侧兜底挂载。
af.AppFlowyTextSpanBackgroundBuilder diaryTextBackgroundBuilder(
  DiaryTextBackgroundStore store,
) {
  return (BuildContext context, af.Node node, af.SelectableMixin delegate) {
    store.beginBuild(node);
    if (store.hasMountedHost(node)) {
      return const <Widget>[];
    }
    return <Widget>[
      Positioned.fill(
        child: IgnorePointer(
          child: DiaryTextBackgroundLayer(node: node, store: store),
        ),
      ),
    ];
  };
}

/// 包裹上游块构建器（无缩进段落、无序/有序列表、引用、待办及自定义覆盖块），
/// 使这些块在首帧即挂载 [DiaryTextBackgroundLayer]，同时把 `node.key` 完整保留
/// 在内层块上。若该块带不透明块级底色（`data.bgColor`），跳过外包宿主，自动
/// 交由正文内侧的 `textSpanBackgroundBuilder` 在块底色之上绘制，避免被遮盖。
class DiaryBackgroundBlockBuilder extends af.BlockComponentBuilder {
  DiaryBackgroundBlockBuilder({required this.inner, required this.store})
    : super(configuration: inner.configuration);

  final af.BlockComponentBuilder inner;
  final DiaryTextBackgroundStore store;

  @override
  af.BlockComponentValidate get validate => inner.validate;

  @override
  bool Function(af.Node node) get showActions => inner.showActions;

  @override
  af.BlockActionBuilder get actionBuilder => inner.actionBuilder;

  @override
  af.BlockActionTrailingBuilder get actionTrailingBuilder =>
      inner.actionTrailingBuilder;

  @override
  af.Position start(af.Node node) => inner.start(node);

  @override
  af.Position end(af.Node node) => inner.end(node);

  @override
  af.BlockComponentWidget build(
    af.BlockComponentContext blockComponentContext,
  ) {
    final node = blockComponentContext.node;
    final built = inner.build(blockComponentContext);
    if (diaryNodeHasBlockBackground(node)) {
      return built;
    }
    return DiaryTextBackgroundBlock(
      node: node,
      configuration: configuration,
      store: store,
      child: built,
    );
  }
}

/// 为上游块提供首帧文字背景宿主的透明块外壳；`node.key` 仍保留在 [child] 上，
/// [RenderProxyBox] 布局尺寸与 [child] 逐像素一致，不影响 `layerLink` 与选区。
class DiaryTextBackgroundBlock extends af.BlockComponentStatelessWidget {
  const DiaryTextBackgroundBlock({
    super.key,
    required super.node,
    required super.configuration,
    required this.store,
    required this.child,
  });

  final DiaryTextBackgroundStore store;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return DiaryTextBackgroundLayer(node: node, store: store, child: child);
  }
}

/// 从装饰后的 [InlineSpan] 子树提取带偏移的背景区段，同时剥离 `TextSpan`
/// 的 `backgroundColor`（保留所有其他样式、事件与语义属性，不改变码元数）。
class _SpanBackgroundCollector {
  _SpanBackgroundCollector({
    required int startOffset,
    required this.inlineCodeBackground,
  }) : _cursor = startOffset;

  final Color? inlineCodeBackground;
  final List<DiaryTextBackgroundRun> runs = <DiaryTextBackgroundRun>[];
  int _cursor;

  InlineSpan strip(InlineSpan span, Color? inheritedBackground) {
    if (span is WidgetSpan) {
      final start = _cursor;
      _cursor += 1;
      final child = span.child;
      final Color? bg;
      if (child is DiaryScriptGlyph) {
        bg = child.style.backgroundColor;
      } else {
        bg = _effectiveBackground(
          span.style?.backgroundColor,
          inheritedBackground,
        );
      }
      _record(start, _cursor, bg);
      final strippedStyle = _withoutBackgroundColor(span.style);
      if (identical(strippedStyle, span.style)) return span;
      return WidgetSpan(
        child: span.child,
        alignment: span.alignment,
        baseline: span.baseline,
        style: strippedStyle,
      );
    }

    if (span is! TextSpan) {
      _cursor += span.toPlainText(includeSemanticsLabels: false).length;
      return span;
    }

    final effectiveBg = _effectiveBackground(
      span.style?.backgroundColor,
      inheritedBackground,
    );
    final text = span.text;
    if (text != null && text.isNotEmpty) {
      final start = _cursor;
      _cursor += text.length;
      _record(start, _cursor, effectiveBg);
    }

    final children = span.children;
    List<InlineSpan>? nextChildren;
    var childChanged = false;
    if (children != null) {
      nextChildren = List<InlineSpan>.generate(children.length, (i) {
        final original = children[i];
        final updated = strip(original, effectiveBg);
        if (!identical(updated, original)) childChanged = true;
        return updated;
      }, growable: false);
    }

    final strippedStyle = _withoutBackgroundColor(span.style);
    if (!childChanged && identical(strippedStyle, span.style)) {
      return span;
    }
    return TextSpan(
      text: span.text,
      children: childChanged ? nextChildren : children,
      style: strippedStyle,
      recognizer: span.recognizer,
      mouseCursor: span.mouseCursor,
      onEnter: span.onEnter,
      onExit: span.onExit,
      semanticsLabel: span.semanticsLabel,
      locale: span.locale,
      spellOut: span.spellOut,
    );
  }

  void _record(int start, int end, Color? color) {
    if (color == null || color.a == 0 || end <= start) return;
    final codeBg = inlineCodeBackground;
    final rounded = codeBg != null && color.toARGB32() == codeBg.toARGB32();
    runs.add(
      DiaryTextBackgroundRun(
        start: start,
        end: end,
        color: color,
        rounded: rounded,
      ),
    );
  }
}

Color? _effectiveBackground(Color? own, Color? inherited) {
  if (own == null) return inherited;
  return own.a == 0 ? null : own;
}

/// 去掉 `backgroundColor`（真正置为 null，避免 Skia 为零透明背景走多余绘制）。
/// 若原样式本来无 `backgroundColor`，原样返回实现零分配。
TextStyle? _withoutBackgroundColor(TextStyle? style) {
  if (style == null || style.backgroundColor == null) return style;
  return TextStyle(
    inherit: style.inherit,
    color: style.color,
    fontSize: style.fontSize,
    fontWeight: style.fontWeight,
    fontStyle: style.fontStyle,
    letterSpacing: style.letterSpacing,
    wordSpacing: style.wordSpacing,
    textBaseline: style.textBaseline,
    height: style.height,
    leadingDistribution: style.leadingDistribution,
    locale: style.locale,
    foreground: style.foreground,
    background: style.background,
    shadows: style.shadows,
    fontFeatures: style.fontFeatures,
    fontVariations: style.fontVariations,
    decoration: style.decoration,
    decorationColor: style.decorationColor,
    decorationStyle: style.decorationStyle,
    decorationThickness: style.decorationThickness,
    debugLabel: style.debugLabel,
    fontFamily: style.fontFamily,
    fontFamilyFallback: style.fontFamilyFallback,
    overflow: style.overflow,
  );
}

/// 正文文字背景层：
/// - 宿主模式（传入 [child]）：紧贴正文块挂载，在首帧即位于容器底色之上、
///   选区 / 正文文字 / 光标之下完成绘制，无延迟闪白；
/// - 兜底模式（[child] 为 null）：由 [diaryTextBackgroundBuilder] 在带块底色或
///   未包装的自定义块里挂在 `AppFlowyRichText` 内部 `Stack` 中。
class DiaryTextBackgroundLayer extends SingleChildRenderObjectWidget {
  const DiaryTextBackgroundLayer({
    super.key,
    required this.node,
    required this.store,
    super.child,
  });

  final af.Node node;
  final DiaryTextBackgroundStore store;

  /// 该块最近一次提交的背景区段（已合并相邻同色区段）。
  List<DiaryTextBackgroundRun> get runs => store.runsOf(node);

  @override
  RenderDiaryTextBackground createRenderObject(BuildContext context) {
    store.clearIfNodeEmpty(node);
    return RenderDiaryTextBackground(
      node: node,
      store: store,
      devicePixelRatio: MediaQuery.maybeDevicePixelRatioOf(context) ?? 1.0,
      isHost: child != null,
    );
  }

  @override
  void updateRenderObject(
    BuildContext context,
    RenderDiaryTextBackground renderObject,
  ) {
    store.clearIfNodeEmpty(node);
    renderObject.update(
      node: node,
      store: store,
      devicePixelRatio: MediaQuery.maybeDevicePixelRatioOf(context) ?? 1.0,
      isHost: child != null,
    );
  }
}

/// 统一文字背景渲染对象。
///
/// 在 `paint` 时读取当帧已排版好的正文 [RenderParagraph] 紧密字框并缓存几何：
/// - 仅当段落文本、布局尺寸、对齐、方向、缩放、背景区段或长块可见窗口变化时
///   重新计算；光标闪烁、选区拖拽与小幅滚动直接复用缓存；
/// - 超长段落即使位于虚拟列表的 `RepaintBoundary`（画布裁切 `±10⁹`）内，仍
///   通过祖先 `RenderAbstractViewport` 计算真实屏幕可见区域及上下预取缓冲，
///   并惰性监听该视口的 `ViewportOffset` 仅在滚出预取区时重绘，避免万行段落
///   卡顿与巨型 Picture；
/// - 绘制阶段将背景水平裁切在正文内容区 `[0, paragraph.size.width]` 内，并按
///   全局屏幕变换矩阵把邻接共享边对齐到屏幕物理像素边界，杜绝表格溢格与圆角
///   交界浅色竖线。
class RenderDiaryTextBackground extends RenderProxyBox {
  RenderDiaryTextBackground({
    required this._node,
    required this._store,
    required this._devicePixelRatio,
    required this._isHost,
  });

  af.Node _node;
  DiaryTextBackgroundStore _store;
  double _devicePixelRatio;
  bool _isHost;

  int _storeRevision = 0;
  bool _hadRuns = false;
  bool _hadQuotes = false;
  ViewportOffset? _observedViewportOffset;

  // 几何缓存状态。
  List<DiaryTextBackgroundRect>? _cachedRects;
  InlineSpan? _cachedSpan;
  InlineSpan? _cachedPlainTextSpan;
  String? _cachedPlainText;
  Size? _cachedSize;
  TextAlign? _cachedTextAlign;
  TextDirection? _cachedTextDirection;
  TextScaler? _cachedTextScaler;
  int _cachedRevision = -1;
  int _cachedWindowStart = -1;
  int _cachedWindowEnd = -1;
  double? _cachedScrollPixels;
  double _cachedLeadIndent = -1;
  TextDirection? _cachedLeadDirection;
  int _cachedLeadReplacedLength = -1;

  /// 当前缓存的背景矩形条数（供测试核验长段落视口切片确实生效）。
  @visibleForTesting
  int get debugCachedRectCount => _cachedRects?.length ?? 0;

  /// 超长段落启用真实视口切片的码元门槛。
  static const int _kLongParagraphChars = 1500;

  /// 长段落视口切片上下各预取的缓冲高度（逻辑像素）：既保留邻行交叠上下文，
  /// 又使连续小幅滚动期间 100% 命中缓存、零 Picture 重录。
  static const double _kViewportPrefetchMargin = 360.0;

  /// 紧邻可见视口所需的最少安全上下文边距（逻辑像素）。
  static const double _kViewportRequiredMargin = 48.0;

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _registerInStore();
  }

  @override
  void detach() {
    _stopScrollListening();
    _unregisterFromStore();
    super.detach();
  }

  void _registerInStore() {
    if (_isHost) {
      _store.attachHost(_node, this);
    } else {
      _store.attachFallback(_node, this);
    }
  }

  void _unregisterFromStore() {
    _store.clearQuoteHits(_node);
    if (_isHost) {
      _store.detachHost(_node, this);
    } else {
      _store.detachFallback(_node, this);
    }
  }

  void _startScrollListening() {
    if (!attached) return;
    final viewport = RenderAbstractViewport.maybeOf(this);
    final nextOffset = viewport is RenderViewportBase ? viewport.offset : null;
    if (identical(_observedViewportOffset, nextOffset)) return;
    _stopScrollListening();
    if (nextOffset != null) {
      nextOffset.addListener(_onScroll);
      _observedViewportOffset = nextOffset;
    }
  }

  void _stopScrollListening() {
    final observed = _observedViewportOffset;
    if (observed == null) return;
    observed.removeListener(_onScroll);
    _observedViewportOffset = null;
  }

  void _onScroll() {
    if (!attached) return;
    final observed = _observedViewportOffset;
    if (observed == null || !observed.hasPixels) return;
    final cachedPixels = _cachedScrollPixels;
    // ScrollPosition 在 Viewport.performLayout 之前触发监听，此时 transform 仍是
    // 滚动前的值；直接比较 pixels 位移，超过预取安全距离才安排同帧重绘。
    if (cachedPixels != null &&
        (observed.pixels - cachedPixels).abs() <=
            _kViewportPrefetchMargin - _kViewportRequiredMargin) {
      return;
    }
    markNeedsPaint();
  }

  /// 由 [DiaryTextBackgroundStore] 在本节点重建区段时调用，立刻失效缓存并
  /// 安排当帧重绘。
  void invalidateFromStore() {
    _storeRevision++;
    if (attached) {
      markNeedsPaint();
    }
  }

  /// 仅当引用评论标注或其微光动画变化时调用：不动文字背景几何缓存，直接重绘。
  void invalidateQuotes() {
    if (attached) {
      markNeedsPaint();
    }
  }

  /// 更新节点、暂存表、设备像素比与模式。
  void update({
    required af.Node node,
    required DiaryTextBackgroundStore store,
    required double devicePixelRatio,
    required bool isHost,
  }) {
    final hostChanged =
        !identical(_node, node) ||
        !identical(_store, store) ||
        _isHost != isHost;
    if (hostChanged && attached) {
      _unregisterFromStore();
    }
    final dprChanged = _devicePixelRatio != devicePixelRatio;
    _node = node;
    _store = store;
    _devicePixelRatio = devicePixelRatio;
    _isHost = isHost;
    if (hostChanged && attached) {
      _registerInStore();
    }
    final hasRuns = _store.runsOf(_node).isNotEmpty;
    if (hostChanged) {
      _storeRevision++;
      markNeedsPaint();
    } else if (dprChanged && (hasRuns || _hadRuns)) {
      markNeedsPaint();
    } else if (!_isHost && (hasRuns || _hadRuns)) {
      _storeRevision++;
      markNeedsPaint();
    }
  }

  @override
  void performLayout() {
    if (child != null) {
      super.performLayout();
    } else {
      size = constraints.biggest;
    }
  }

  @override
  bool hitTestSelf(Offset position) => false;

  String _plainTextOf(RenderParagraph paragraph) {
    final span = paragraph.text;
    if (identical(_cachedPlainTextSpan, span) && _cachedPlainText != null) {
      return _cachedPlainText!;
    }
    _cachedPlainTextSpan = span;
    return _cachedPlainText = span.toPlainText(includeSemanticsLabels: false);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final runs = _store.runsOf(_node);
    final quoteController = _store.quoteAnnotations;
    final quotePalette = _store.quotePalette;
    final quoteSpans = quoteController != null && quotePalette != null
        ? quoteController.spansForNode(_node)
        : null;

    // 99% 的普通段落既无背景色也无引用标注：直接跳过子树查找与矩阵换算。
    if (runs.isEmpty && (quoteSpans == null || quoteSpans.isEmpty)) {
      _hadRuns = false;
      _stopScrollListening();
      if (_hadQuotes) {
        _hadQuotes = false;
        quoteController?.clearHitRegions(_node);
      }
      if (child != null) {
        super.paint(context, offset);
      }
      return;
    }

    final resolvedParagraph = _resolveParagraph();
    _paintBackgrounds(context, offset, resolvedParagraph, runs);

    DiaryQuoteNodeLayout? quoteLayout;
    RenderParagraph? quoteParagraph;
    Offset quoteOrigin = offset;

    if (resolvedParagraph != null &&
        quoteController != null &&
        quotePalette != null &&
        quoteSpans != null &&
        quoteSpans.isNotEmpty) {
      final (paragraph, paragraphOffset) = resolvedParagraph;
      final plainText = _plainTextOf(paragraph);
      if (plainText.isNotEmpty) {
        final scale = paragraph.textScaler.scale(1);
        final leadIndent = _findIndentedFirstGlyph(paragraph.text);
        final scaledIndent = leadIndent == null
            ? 0.0
            : leadIndent.indent * scale;
        final leadDirection = leadIndent?.direction ?? paragraph.textDirection;
        quoteLayout = computeDiaryQuoteNodeLayout(
          paragraph: paragraph,
          plainText: plainText,
          spans: quoteSpans,
          palette: quotePalette,
          scaledFirstLineIndent: scaledIndent,
          indentDirection: leadDirection,
          hoveredCommentIds: quoteController.hoveredCommentIds,
          glowingCommentId: quoteController.glowingCommentId,
          glowOpacity: quoteController.glowOpacity.value,
        );
        quoteParagraph = paragraph;
        quoteOrigin = offset + paragraphOffset;
      }
    }

    _hadQuotes = quoteLayout != null;
    if (quoteLayout != null && quotePalette != null) {
      paintDiaryQuoteUnderlay(
        context.canvas,
        quoteOrigin,
        quoteLayout,
        quotePalette,
        glowOpacity: quoteController!.glowOpacity.value,
      );
    } else {
      quoteController?.clearHitRegions(_node);
    }

    if (child != null) {
      super.paint(context, offset);
    }

    if (quoteLayout != null && quotePalette != null && quoteParagraph != null) {
      paintDiaryQuoteOverlay(
        context.canvas,
        quoteOrigin,
        quoteParagraph.size,
        quoteLayout,
        quotePalette,
      );
      quoteController!.recordHitRegions(
        _node,
        quoteParagraph,
        quoteLayout.hitRegions,
      );
    }
  }

  (RenderParagraph, Offset)? _resolveParagraph() {
    if (child != null) {
      final paragraph = _store.findParagraphOf(_node, within: this);
      if (paragraph == null || !paragraph.hasSize) return null;
      final paragraphOffset = MatrixUtils.transformPoint(
        paragraph.getTransformTo(this),
        Offset.zero,
      );
      return (paragraph, paragraphOffset);
    }
    final paragraph = _findSiblingParagraph();
    if (paragraph == null || !paragraph.hasSize) return null;
    final paragraphOffset = (paragraph.parentData is BoxParentData)
        ? (paragraph.parentData! as BoxParentData).offset
        : Offset.zero;
    return (paragraph, paragraphOffset);
  }

  void _paintBackgrounds(
    PaintingContext context,
    Offset offset,
    (RenderParagraph, Offset)? resolvedParagraph,
    List<DiaryTextBackgroundRun> runs,
  ) {
    _hadRuns = runs.isNotEmpty;
    if (runs.isEmpty) {
      _stopScrollListening();
      return;
    }

    if (resolvedParagraph == null) return;
    final (paragraph, paragraphOffset) = resolvedParagraph;

    final plainText = _plainTextOf(paragraph);
    if (plainText.isEmpty) return;

    final origin = offset + paragraphOffset;
    final canvas = context.canvas;
    final visibleBand = _resolveVisibleVerticalBand(
      paragraph: paragraph,
      origin: origin,
      localClip: canvas.getLocalClipBounds(),
    );

    final rects = _resolveRects(
      runs: runs,
      paragraph: paragraph,
      plainText: plainText,
      visibleTop: visibleBand?.$1,
      visibleBottom: visibleBand?.$2,
    );
    if (rects.isEmpty) return;

    final sharpPaint = Paint()..isAntiAlias = false;
    final roundedPaint = Paint()..isAntiAlias = true;
    final (dprX, dprY, globalDelta) = _screenPixelAlignment(paragraph, origin);

    // 水平裁切到正文内容区 [0, paragraph.size.width]，防止表格尾随空格或两端
    // 对齐的字框越界涂进相邻单元格或页边距；关闭裁切抗锯齿避免误淡化贴边像素。
    canvas.save();
    canvas.clipRect(
      Rect.fromLTRB(
        origin.dx,
        origin.dy - 64.0,
        origin.dx + paragraph.size.width,
        origin.dy + paragraph.size.height + 64.0,
      ),
      doAntiAlias: false,
    );
    final cullTop = visibleBand != null
        ? visibleBand.$1 - _kViewportPrefetchMargin
        : double.negativeInfinity;
    final cullBottom = visibleBand != null
        ? visibleBand.$2 + _kViewportPrefetchMargin
        : double.infinity;

    for (final item in rects) {
      if (item.rect.bottom < cullTop || item.rect.top > cullBottom) {
        continue;
      }
      final paintRect = item.snappedPaintRect(
        origin: origin,
        devicePixelRatio: dprX,
        devicePixelRatioY: dprY,
        globalDelta: globalDelta,
      );
      final rrect = item.toRRectFor(paintRect);
      if (rrect != null) {
        roundedPaint.color = item.color;
        canvas.drawRRect(rrect, roundedPaint);
      } else {
        // 轴对齐直角高亮带关闭抗锯齿：边缘锐利且同行邻接色块与极紧行距截断
        // 处按像素边界划分，避免半透明色在小数边界叠深或露白缝。
        sharpPaint.color = item.color;
        canvas.drawRect(paintRect, sharpPaint);
      }
    }
    canvas.restore();
  }

  /// 计算把本地画布坐标对齐到真实屏幕物理像素边界所需的有效 DPR 与全局
  /// 平移相位差（覆盖 `RepaintBoundary` 外层存在 `Transform.translate` /
  /// `Transform.scale` 合成变换的场景）。
  (double dprX, double dprY, Offset globalDelta) _screenPixelAlignment(
    RenderParagraph paragraph,
    Offset origin,
  ) {
    final dpr = _devicePixelRatio;
    final toScreen = paragraph.getTransformTo(null);
    final s = toScreen.storage;
    // 无旋转 / 错切时按全局缩放与平移换算屏幕物理像素网格；否则回退本地 DPR。
    if (s[1].abs() < 1e-6 && s[4].abs() < 1e-6) {
      final scaleX = s[0].abs();
      final scaleY = s[5].abs();
      if (scaleX > 1e-6 && scaleY > 1e-6) {
        return (
          dpr * scaleX,
          dpr * scaleY,
          Offset(s[12] / scaleX - origin.dx, s[13] / scaleY - origin.dy),
        );
      }
    }
    return (dpr, dpr, Offset.zero);
  }

  /// 结合祖先 `RenderAbstractViewport` 与当前 `canvas.getLocalClipBounds()`
  /// 求段落在当前视口中的真实纵向可见范围；离屏长图导出（无滚动视口且画布
  /// 裁切涵盖全段）返回 null，走全量绘制。
  (double, double)? _resolveVisibleVerticalBand({
    required RenderParagraph paragraph,
    required Offset origin,
    required Rect localClip,
  }) {
    final viewportBand = _viewportBandInParagraph(paragraph);
    final hasFiniteClip =
        localClip.top.isFinite &&
        localClip.bottom.isFinite &&
        localClip.height < 1e6;
    if (viewportBand == null && !hasFiniteClip) return null;

    var top = viewportBand?.$1 ?? (localClip.top - origin.dy);
    var bottom = viewportBand?.$2 ?? (localClip.bottom - origin.dy);
    if (viewportBand != null && hasFiniteClip) {
      final clipTop = localClip.top - origin.dy;
      final clipBottom = localClip.bottom - origin.dy;
      top = math.max(top, clipTop);
      bottom = math.min(bottom, clipBottom);
    }
    if (!top.isFinite || !bottom.isFinite || bottom <= top) return null;
    return (top, bottom);
  }

  /// 将最近祖先 `RenderAbstractViewport` 的可见纵轴映射回 [paragraph] 局部坐标，
  /// 即使当前节点位于画布裁切为 `±10⁹` 的 `RepaintBoundary` 内也能拿到真实视口。
  (double, double)? _viewportBandInParagraph(RenderParagraph paragraph) {
    final RenderObject? viewport = RenderAbstractViewport.maybeOf(this);
    if (viewport is! RenderBox || !viewport.hasSize) return null;
    final vpHeight = viewport.size.height;
    if (!vpHeight.isFinite || vpHeight <= 0) return null;
    final toViewport = paragraph.getTransformTo(viewport);
    final s = toViewport.storage;
    if (s[4].abs() >= 1e-6) return null;
    final scaleY = s[5];
    if (scaleY.abs() < 1e-6) return null;
    final paraTopInVp = s[13];
    final a = (0.0 - paraTopInVp) / scaleY;
    final b = (vpHeight - paraTopInVp) / scaleY;
    return a <= b ? (a, b) : (b, a);
  }

  List<DiaryTextBackgroundRect> _resolveRects({
    required List<DiaryTextBackgroundRun> runs,
    required RenderParagraph paragraph,
    required String plainText,
    required double? visibleTop,
    required double? visibleBottom,
  }) {
    final scale = paragraph.textScaler.scale(1);
    final leadIndent = _findIndentedFirstGlyph(paragraph.text);
    final scaledIndent = leadIndent == null ? 0.0 : leadIndent.indent * scale;
    final leadDirection = leadIndent?.direction ?? paragraph.textDirection;
    final leadReplacedLength = leadIndent?.replacedLength ?? 0;

    final length = plainText.length;
    final useWindow =
        length > _kLongParagraphChars &&
        visibleTop != null &&
        visibleBottom != null &&
        visibleBottom > visibleTop &&
        paragraph.size.height > (visibleBottom - visibleTop) * 2.0;

    if (useWindow) {
      _startScrollListening();
    } else {
      _stopScrollListening();
    }

    int reqStart = 0;
    int reqEnd = length;
    if (useWindow) {
      (reqStart, reqEnd) = _offsetRangeForVerticalBand(
        paragraph: paragraph,
        plainText: plainText,
        top: visibleTop - _kViewportRequiredMargin,
        bottom: visibleBottom + _kViewportRequiredMargin,
      );
    }

    final baseCacheValid =
        _cachedRects != null &&
        identical(_cachedSpan, paragraph.text) &&
        _cachedSize == paragraph.size &&
        _cachedTextAlign == paragraph.textAlign &&
        _cachedTextDirection == paragraph.textDirection &&
        _cachedTextScaler == paragraph.textScaler &&
        _cachedRevision == _storeRevision &&
        _cachedLeadIndent == scaledIndent &&
        _cachedLeadDirection == leadDirection &&
        _cachedLeadReplacedLength == leadReplacedLength;

    if (baseCacheValid &&
        reqStart >= _cachedWindowStart &&
        reqEnd <= _cachedWindowEnd) {
      return _cachedRects!;
    }

    int winStart = 0;
    int winEnd = length;
    if (useWindow) {
      (winStart, winEnd) = _offsetRangeForVerticalBand(
        paragraph: paragraph,
        plainText: plainText,
        top: visibleTop - _kViewportPrefetchMargin,
        bottom: visibleBottom + _kViewportPrefetchMargin,
      );
    }

    final rawText = _node.delta?.toPlainText();
    final clusterSource = rawText != null && rawText.length == plainText.length
        ? rawText
        : plainText;

    final maxBoxes = paragraph.getBoxesForSelection(
      TextSelection(baseOffset: winStart, extentOffset: winEnd),
      boxHeightStyle: ui.BoxHeightStyle.max,
    );
    final rects = computeDiaryTextBackgroundRects(
      runs: runs,
      plainText: plainText,
      rawText: rawText,
      fullLineMaxBoxes: maxBoxes,
      tightBoxesForRange: (int start, int end) =>
          paragraph.getBoxesForSelection(
            TextSelection(baseOffset: start, extentOffset: end),
            boxHeightStyle: ui.BoxHeightStyle.tight,
          ),
      scaledFirstLineIndent: scaledIndent,
      firstGraphemeLength: leadReplacedLength,
      indentDirection: leadDirection,
      placeholderSnapTolerance: math.max(1.0, scale),
      maxWidth: paragraph.size.width,
      findMidGraphemeCluster: (int offset) =>
          _midGraphemeClusterAt(clusterSource, offset),
      windowStart: winStart,
      windowEnd: winEnd,
    );

    _cachedRects = rects;
    _cachedSpan = paragraph.text;
    _cachedSize = paragraph.size;
    _cachedTextAlign = paragraph.textAlign;
    _cachedTextDirection = paragraph.textDirection;
    _cachedTextScaler = paragraph.textScaler;
    _cachedRevision = _storeRevision;
    _cachedWindowStart = winStart;
    _cachedWindowEnd = winEnd;
    _cachedScrollPixels =
        useWindow && (_observedViewportOffset?.hasPixels ?? false)
        ? _observedViewportOffset!.pixels
        : null;
    _cachedLeadIndent = scaledIndent;
    _cachedLeadDirection = leadDirection;
    _cachedLeadReplacedLength = leadReplacedLength;
    return rects;
  }

  /// 将垂直区间 `[top, bottom]` 映射为安全覆盖所有可见行（含 BiDi 双向行）的
  /// UTF-16 偏移窗口 `[start, end]`，并确保端点落在完整字形簇边界上。
  (int, int) _offsetRangeForVerticalBand({
    required RenderParagraph paragraph,
    required String plainText,
    required double top,
    required double bottom,
  }) {
    final length = plainText.length;
    final h = paragraph.size.height;
    final w = paragraph.size.width;
    final clampedTop = top.clamp(0.0, h);
    final clampedBottom = bottom.clamp(clampedTop, h);

    final topLeft = paragraph.getPositionForOffset(Offset(0, clampedTop));
    final topRight = paragraph.getPositionForOffset(Offset(w, clampedTop));
    final botLeft = paragraph.getPositionForOffset(Offset(0, clampedBottom));
    final botRight = paragraph.getPositionForOffset(Offset(w, clampedBottom));

    var start = math.min(topLeft.offset, topRight.offset).clamp(0, length);
    var end = math.max(botLeft.offset, botRight.offset).clamp(start, length);

    // 若窗口接近段首，直接从 0 起算以完整覆盖首行缩进占位。
    if (clampedTop <= 0.0) start = 0;
    if (clampedBottom >= h) end = length;

    // 端点向完整字形簇边界外扩，避免切在多码元字形簇或代理对中间。
    if (start > 0 && start < length) {
      final mid = _midGraphemeClusterAt(plainText, start);
      if (mid != null) start = mid.$1;
    }
    if (end > 0 && end < length) {
      final mid = _midGraphemeClusterAt(plainText, end);
      if (mid != null) end = mid.$2;
    }
    return (start, end);
  }

  /// 兜底模式：在 `AppFlowyRichText` 的 `Stack` 中定位紧跟在本背景层之后的正文
  /// [RenderParagraph]（占位提示在前面，正文紧跟在后面）。
  RenderParagraph? _findSiblingParagraph() {
    RenderObject? cursor = this;
    while (cursor != null && cursor.parent is! RenderStack) {
      cursor = cursor.parent;
    }
    if (cursor == null || cursor.parentData is! StackParentData) return null;
    RenderBox? sibling = (cursor.parentData! as StackParentData).nextSibling;
    while (sibling != null) {
      if (sibling is RenderParagraph) return sibling;
      final data = sibling.parentData;
      sibling = data is StackParentData ? data.nextSibling : null;
    }
    return null;
  }
}

/// 若 [offset] 严格落在某个多码元字形簇（如 `e` + `\u0301`、ZWJ emoji、代理对）
/// 内部，返回该完整字形簇的 UTF-16 区间 `(start, end)`；已在边界上返回 null。
(int, int)? _midGraphemeClusterAt(String text, int offset) {
  if (offset <= 0 || offset >= text.length) return null;
  final range = CharacterRange.at(text, offset, offset);
  if (range.isEmpty) return null;
  final start = range.stringBeforeLength;
  return (start, start + range.current.length);
}

/// 从 `AppFlowyRichText` 根 [RenderObject] 精准定位本节点的正文 [RenderParagraph]。
///
/// `AppFlowyRichText` 结构固定为：
/// `BlockSelectionContainer(Stack) -> MouseRegion -> [autoComplete Stack?] ->`
/// `Stack([placeholder RenderParagraph, ..., 正文 RenderParagraph, ...])`。
/// 取正文所在 `Stack` 的最后一个直接子 [RenderParagraph]，绝不误入 `WidgetSpan`
/// 内部或邻近子块。
RenderParagraph? _findMainParagraphUnderRichText(RenderObject root) {
  RenderStack? innerStack;
  void locateStack(RenderObject node) {
    if (node is RenderParagraph) return;
    if (node is RenderStack) {
      RenderParagraph? lastDirectParagraph;
      RenderStack? nestedStack;
      var child = node.firstChild;
      while (child != null) {
        if (child is RenderParagraph) {
          lastDirectParagraph = child;
        } else if (child is RenderStack) {
          nestedStack = child;
        }
        final data = child.parentData;
        child = data is StackParentData ? data.nextSibling : null;
      }
      if (nestedStack != null) {
        locateStack(nestedStack);
        if (innerStack != null) return;
      }
      if (lastDirectParagraph != null) {
        innerStack = node;
        return;
      }
    }
    node.visitChildren((child) {
      if (innerStack == null) locateStack(child);
    });
  }

  locateStack(root);
  final stack = innerStack;
  if (stack == null) return null;

  RenderParagraph? lastParagraph;
  var child = stack.firstChild;
  while (child != null) {
    if (child is RenderParagraph) {
      lastParagraph = child;
    }
    final data = child.parentData;
    child = data is StackParentData ? data.nextSibling : null;
  }
  return lastParagraph;
}

bool _isDescendantOf(RenderObject node, RenderObject ancestor) {
  RenderObject? cursor = node;
  while (cursor != null) {
    if (identical(cursor, ancestor)) return true;
    cursor = cursor.parent;
  }
  return false;
}

/// 检查段落偏移 0 是否是首行缩进占位（[DiaryIndentedFirstGlyph]），直接从
/// 实际渲染的片段树读取缩进宽度、方向与替换码元长度，与段落块保持单一真源。
DiaryIndentedFirstGlyph? _findIndentedFirstGlyph(InlineSpan span) {
  if (span is WidgetSpan) {
    final child = span.child;
    return child is DiaryIndentedFirstGlyph ? child : null;
  }
  if (span is TextSpan) {
    if (span.text != null && span.text!.isNotEmpty) return null;
    final children = span.children;
    if (children != null) {
      for (final child in children) {
        final found = _findIndentedFirstGlyph(child);
        if (found != null) return found;
        if (child is WidgetSpan ||
            (child is TextSpan && (child.text?.isNotEmpty ?? false))) {
          return null;
        }
      }
    }
  }
  return null;
}
