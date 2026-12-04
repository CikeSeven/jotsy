/// 正文编辑器的统一文字背景绘制层（用户背景色、行内代码底色、查找高亮）。
///
/// - 输入：上游 `AppFlowyRichText` 的片段装饰回调与背景构建回调、行内代码
///   默认底色；
/// - 输出：
///   - [diaryTextBackgroundSpanDecorator]：包在行内片段装饰链最外层，按
///     UTF-16 偏移提取所有有效背景色区段（含 [DiaryScriptGlyph] 上下标与
///     查找高亮），并把 [TextSpan] 上的 `backgroundColor` 置空，避免 Skia
///     按带行距行盒 / 单行快速路径画出参差不齐的背景；
///   - [diaryTextBackgroundBuilder]：挂进 `EditorStyle.textSpanBackgroundBuilder`，
///     在 `AppFlowyRichText` 的 `Stack` 内正文 [RichText] 正下方（选区之上、
///     提示块 / 代码块 / 表头底色之上、文字与光标之下）统一绘制稳定如 PDF
///     排版的背景带；
/// - 副作用：[DiaryTextBackgroundStore] 按 [af.Node] 以 [Expando] 暂存本次
///   构建收集到的背景区段，随节点垃圾回收，不修改文档内容与偏移。
library;

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:appflowy_editor/appflowy_editor.dart' as af;
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../../../../core/database/diary_blocks/diary_blocks_schema.dart';
import 'diary_first_line_indent.dart';
import 'diary_script_spans.dart';
import 'diary_text_background_layout.dart';

/// 单份 `DiaryEditor` 持有的文字背景区段暂存表（按块节点弱引用缓存）。
///
/// 配合 `AppFlowyRichText.build` 的固定顺序工作：
/// 1. `_buildRichTextBackground` 先执行，调用 [beginBuild] 清空本节点暂存；
/// 2. `_buildRichText` 随后执行，装饰器逐片段调用 [recordSpan] 追加区段；
/// 3. `build` 返回后框架协调子 Element，调用背景层的 `createRenderObject` /
///    `updateRenderObject`，经 [finishBuild] 提交合并后的不可变区间列表。
///
/// 首帧挂载时上游 `textKey.currentContext == null`，步骤 1 尚未执行；步骤 2
/// 在 `offset == 0` 时同样重置暂存，随后首帧回调触发第 2 帧完成挂载，不留
/// 重复或陈旧记录。
class DiaryTextBackgroundStore {
  final Expando<List<DiaryTextBackgroundRun>> _staging =
      Expando<List<DiaryTextBackgroundRun>>('diaryTextBackgroundStaging');
  final Expando<List<DiaryTextBackgroundRun>> _committed =
      Expando<List<DiaryTextBackgroundRun>>('diaryTextBackgroundCommitted');

  /// 开始本节点的新一次构建，清空暂存区（空段落由此自然得到空列表）。
  void beginBuild(af.Node node) {
    _staging[node] = <DiaryTextBackgroundRun>[];
    _committed[node] = null;
  }

  /// 记录本次构建中从单个行内片段提取出的背景区段。
  void recordRuns(
    af.Node node, {
    required int insertOffset,
    required List<DiaryTextBackgroundRun> runs,
  }) {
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
    store.recordRuns(node, insertOffset: index, runs: collector.runs);
    return stripped;
  };
}

/// 传给 `EditorStyle.textSpanBackgroundBuilder` 的统一背景绘制构建器。
af.AppFlowyTextSpanBackgroundBuilder diaryTextBackgroundBuilder(
  DiaryTextBackgroundStore store,
) {
  return (BuildContext context, af.Node node, af.SelectableMixin delegate) {
    store.beginBuild(node);
    return <Widget>[
      Positioned.fill(
        child: IgnorePointer(
          child: DiaryTextBackgroundLayer(node: node, store: store),
        ),
      ),
    ];
  };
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

/// 挂在 `AppFlowyRichText` 内部 `Stack` 中的正文文字背景层（仅内部构建，
/// 公开只读接口供测试核对节点提交的背景区段）。
class DiaryTextBackgroundLayer extends LeafRenderObjectWidget {
  const DiaryTextBackgroundLayer({
    super.key,
    required this.node,
    required this.store,
  });

  final af.Node node;
  final DiaryTextBackgroundStore store;

  /// 该块最近一次提交的背景区段（已合并相邻同色区段）。
  List<DiaryTextBackgroundRun> get runs => store.runsOf(node);

  @override
  RenderDiaryTextBackground createRenderObject(BuildContext context) =>
      RenderDiaryTextBackground(node: node, runs: store.finishBuild(node));

  @override
  void updateRenderObject(
    BuildContext context,
    RenderDiaryTextBackground renderObject,
  ) {
    renderObject.update(node: node, runs: store.finishBuild(node));
  }
}

/// 画在 `AppFlowyRichText` 的 `Stack` 中正文 [RenderParagraph] 正下方的渲染对象。
///
/// 布局时由 `Positioned.fill` 铺满 `Stack`（在非定位子节点 [RenderParagraph]
/// 排版完成后布局），绘制时读取紧邻的下一个兄弟节点 [RenderParagraph] 当帧
/// 已排版好的紧密字框，确保编辑、改色、窗口缩放与切换行距时零延迟同步。
class RenderDiaryTextBackground extends RenderBox {
  RenderDiaryTextBackground({required this._node, required this._runs});

  af.Node _node;
  List<DiaryTextBackgroundRun> _runs;

  /// 更新节点与背景区段。即便区间本身未变，只要存在非空背景（例如单行
  /// 段落仅改了缩进宽度、字间距、字体或对齐方式而容器宽高未变），也主动
  /// 标记重绘，保证背景坐标与当帧文字零滞后。
  void update({
    required af.Node node,
    required List<DiaryTextBackgroundRun> runs,
  }) {
    final changed = !identical(_node, node) || !_sameRuns(_runs, runs);
    _node = node;
    _runs = runs;
    if (changed || _runs.isNotEmpty) {
      markNeedsPaint();
    }
  }

  @override
  bool get sizedByParent => true;

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.biggest;

  @override
  bool hitTestSelf(Offset position) => false;

  @override
  void paint(PaintingContext context, Offset offset) {
    if (_runs.isEmpty) return;
    final paragraph = _findSiblingParagraph();
    if (paragraph == null || !paragraph.hasSize) return;
    final plainText = paragraph.text.toPlainText(includeSemanticsLabels: false);
    if (plainText.isEmpty) return;

    final scale = paragraph.textScaler.scale(1);
    final leadIndent = _findIndentedFirstGlyph(paragraph.text);
    final scaledIndent = leadIndent == null ? 0.0 : leadIndent.indent * scale;
    final rawText = _node.delta?.toPlainText() ?? '';
    final firstGraphemeLength = leadIndent == null || rawText.isEmpty
        ? 0
        : rawText.characters.first.length;

    final maxBoxes = paragraph.getBoxesForSelection(
      TextSelection(baseOffset: 0, extentOffset: plainText.length),
      boxHeightStyle: ui.BoxHeightStyle.max,
    );
    final rects = computeDiaryTextBackgroundRects(
      runs: _runs,
      plainText: plainText,
      fullLineMaxBoxes: maxBoxes,
      tightBoxesForRange: (int start, int end) =>
          paragraph.getBoxesForSelection(
            TextSelection(baseOffset: start, extentOffset: end),
            boxHeightStyle: ui.BoxHeightStyle.tight,
          ),
      scaledFirstLineIndent: scaledIndent,
      firstGraphemeLength: firstGraphemeLength,
      indentDirection: leadIndent?.direction ?? paragraph.textDirection,
      placeholderSnapTolerance: math.max(1.0, scale),
    );
    if (rects.isEmpty) return;

    final paragraphOffset = (paragraph.parentData is BoxParentData)
        ? (paragraph.parentData! as BoxParentData).offset
        : Offset.zero;
    final origin = offset + paragraphOffset;
    final canvas = context.canvas;
    final sharpPaint = Paint()..isAntiAlias = false;
    final roundedPaint = Paint()..isAntiAlias = true;

    for (final item in rects) {
      final rrect = item.toRRect(offset: origin);
      if (rrect != null) {
        roundedPaint.color = item.color;
        canvas.drawRRect(rrect, roundedPaint);
      } else {
        // 轴对齐直角高亮带关闭抗锯齿：边缘锐利且同行邻接色块与极紧行距截断
        // 处按像素中心划分，避免半透明色在小数边界叠深或露白缝。
        sharpPaint.color = item.color;
        canvas.drawRect(item.rect.shift(origin), sharpPaint);
      }
    }
  }

  /// 在 `AppFlowyRichText` 的 `Stack` 中定位紧跟在本背景层之后的正文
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

  static bool _sameRuns(
    List<DiaryTextBackgroundRun> a,
    List<DiaryTextBackgroundRun> b,
  ) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

/// 检查段落偏移 0 是否是首行缩进占位（[DiaryIndentedFirstGlyph]），直接从
/// 实际渲染的片段树读取缩进宽度与方向，与段落块保持单一真源、零失步。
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
