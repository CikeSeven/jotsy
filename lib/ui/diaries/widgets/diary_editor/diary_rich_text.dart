import 'dart:math';
import 'dart:ui';

import 'package:appflowy_editor/appflowy_editor.dart' as af;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../../../core/services/app_platform.dart';
import 'diary_block_selection_container.dart';
import 'diary_node_path_cache.dart';

/// 高性能富文本块内核，取代上游 `af.AppFlowyRichText`。
///
/// 相比上游实现的核心优化（保持 `af.SelectableMixin` 与行内属性协议 100% 一致）：
/// 1. 使用事件驱动的 [DiaryBlockSelectionContainer]，彻底消除每帧递归
///    `addPostFrameCallback` + O(N) `node.path` 轮询与无用的远端选区层；
/// 2. 移除了上游 `confirmContextEnabled()` 在每个新挂载块第二帧强行触发整块
///    `setState` 的双倍重建风暴（文字背景由外层 `DiaryTextBackgroundLayer` 首帧绘制）；
/// 3. 非空文字块不再挂载多余的占位 `RichText` 与 `Stack`，将每段排版与 `RenderParagraph`
///    开销直接减半；空块仍保留占位段落以对齐光标高度与空行提示；
/// 4. 全部路径查询经 O(1) 的 [fastNodePath]，并在单次构建内只解析一次 `delta`。
class DiaryRichText extends StatefulWidget {
  const DiaryRichText({
    super.key,
    this.cursorHeight,
    this.cursorWidth = 2.0,
    this.lineHeight,
    this.textSpanDecorator,
    this.placeholderText = ' ',
    this.placeholderTextSpanDecorator,
    this.textDirection = TextDirection.ltr,
    this.textSpanDecoratorForCustomAttributes,
    this.textSpanOverlayBuilder,
    this.textSpanBackgroundBuilder,
    this.textAlign,
    this.cursorColor = const Color.fromARGB(255, 0, 0, 0),
    this.selectionColor = const Color.fromARGB(53, 111, 201, 231),
    required this.delegate,
    required this.node,
    required this.editorState,
    this.useFallbackBackgroundBuilder = false,
  });

  final af.Node node;
  final af.EditorState editorState;
  final double? cursorHeight;
  final double cursorWidth;
  final double? lineHeight;
  final af.AppFlowyTextSpanDecorator? textSpanDecorator;
  final String placeholderText;
  final af.AppFlowyTextSpanDecorator? placeholderTextSpanDecorator;
  final TextAlign? textAlign;
  final af.SelectableMixin delegate;
  final af.TextSpanDecoratorForAttribute? textSpanDecoratorForCustomAttributes;
  final af.AppFlowyTextSpanOverlayBuilder? textSpanOverlayBuilder;
  final af.AppFlowyTextSpanBackgroundBuilder? textSpanBackgroundBuilder;
  final TextDirection textDirection;
  final Color cursorColor;
  final Color selectionColor;

  /// 外层未包裹 `DiaryTextBackgroundLayer` 时设为 true，启用上游背景回落。
  final bool useFallbackBackgroundBuilder;

  @override
  State<DiaryRichText> createState() => DiaryRichTextState();
}

class DiaryRichTextState extends State<DiaryRichText>
    with af.SelectableMixin<DiaryRichText> {
  final GlobalKey textKey = GlobalKey();
  final GlobalKey placeholderTextKey = GlobalKey();

  /// 最近一次构建算出的块级基准样式（含标题字号、代码字体等），供
  /// `DiaryBlockLineGeometry` 在省去占位段落后仍 O(1) 测出首行字形中心。
  TextStyle? _firstLineBaseStyle;

  RenderParagraph? get mainRenderParagraph =>
      textKey.currentContext?.findRenderObject() as RenderParagraph?;

  RenderParagraph? get _placeholderRenderParagraph =>
      placeholderTextKey.currentContext?.findRenderObject() as RenderParagraph?;

  /// 供 `DiaryBlockLineGeometry` 读取首行坐标与字形样式的段落。
  RenderParagraph? get firstLineRenderParagraph =>
      _placeholderRenderParagraph ?? mainRenderParagraph;

  TextStyle? get firstLineBaseStyle => _firstLineBaseStyle;

  af.TextSpanDecoratorForAttribute? get _textSpanDecoratorForAttribute =>
      widget.textSpanDecoratorForCustomAttributes ??
      widget.editorState.editorStyle.textSpanDecorator;

  af.TextStyleConfiguration get _textStyleConfiguration =>
      widget.editorState.editorStyle.textStyleConfiguration;

  af.AppFlowyTextSpanOverlayBuilder? get _textSpanOverlayBuilder =>
      widget.textSpanOverlayBuilder ??
      widget.editorState.editorStyle.textSpanOverlayBuilder;

  af.AppFlowyTextSpanBackgroundBuilder? get _textSpanBackgroundBuilder =>
      widget.useFallbackBackgroundBuilder
      ? (widget.textSpanBackgroundBuilder ??
            widget.editorState.editorStyle.textSpanBackgroundBuilder)
      : widget.textSpanBackgroundBuilder;

  @override
  void initState() {
    super.initState();
    // 仅在真正需要 `textKey.currentContext` 的回落背景或自定义 overlay 时安排单次确认，
    // 常规块零第二帧重建。
    if (_textSpanOverlayBuilder != null || _textSpanBackgroundBuilder != null) {
      _confirmContextOnce();
    }
  }

  void _confirmContextOnce() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (textKey.currentContext != null) {
        setState(() {});
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final delta = widget.node.delta;
    final hasText = delta != null && delta.isNotEmpty;
    final basePlaceholder = _getPlaceholderTextSpan();
    final decoratedBase =
        widget.placeholderTextSpanDecorator?.call(basePlaceholder) ??
        basePlaceholder;
    _firstLineBaseStyle = decoratedBase.style;

    final richText = _buildRichText(context, delta);
    final overlay = _buildRichTextOverlay(context);
    final background = _buildRichTextBackground(context);

    Widget child;
    if (hasText && overlay.isEmpty && background.isEmpty) {
      // 最常见路径（98% 以上的正文段落）：直接返回单个 RichText，零多余 Stack/占位节点。
      child = richText;
    } else {
      child = Stack(
        children: <Widget>[
          if (!hasText) _buildPlaceholderText(decoratedBase),
          ...background,
          richText,
          ...overlay,
        ],
      );
    }

    if (AppPlatform.isDesktop) {
      child = MouseRegion(cursor: SystemMouseCursors.text, child: child);
    }

    return DiaryBlockSelectionContainer(
      delegate: widget.delegate,
      editorState: widget.editorState,
      listenable: widget.editorState.selectionNotifier,
      node: widget.node,
      cursorColor: widget.cursorColor,
      selectionColor: widget.selectionColor,
      supportTypes: widget.editorState.editable
          ? const <af.BlockSelectionType>[
              af.BlockSelectionType.cursor,
              af.BlockSelectionType.selection,
            ]
          : const <af.BlockSelectionType>[af.BlockSelectionType.selection],
      child: child,
    );
  }

  @override
  af.Position start() => af.Position(path: fastNodePath(widget.node));

  @override
  af.Position end() => af.Position(
    path: fastNodePath(widget.node),
    offset: widget.node.delta?.length ?? 0,
  );

  @override
  Rect getBlockRect({bool shiftWithBaseOffset = false}) {
    throw UnimplementedError();
  }

  @override
  Rect? getCursorRectInPosition(
    af.Position position, {
    bool shiftWithBaseOffset = false,
  }) {
    final renderParagraph = mainRenderParagraph;
    if (kDebugMode && renderParagraph?.debugNeedsLayout == true) {
      return null;
    }

    final delta = widget.node.delta;
    if (position.offset < 0 ||
        (delta != null && position.offset > delta.length)) {
      return null;
    }

    final textPosition = TextPosition(offset: position.offset);
    final placeholderParagraph = _placeholderRenderParagraph;
    final double? placeholderCursorHeight = placeholderParagraph
        ?.getFullHeightForCaret(textPosition);
    Offset? placeholderCursorOffset =
        placeholderParagraph?.getOffsetForCaret(textPosition, Rect.zero) ??
        Offset.zero;
    if (textDirection() == TextDirection.rtl) {
      if (widget.placeholderText.trim().isNotEmpty) {
        placeholderCursorOffset = placeholderCursorOffset.translate(
          placeholderParagraph?.size.width ?? 0,
          0,
        );
      }
    }

    double? cursorHeight = renderParagraph?.getFullHeightForCaret(textPosition);
    Offset? cursorOffset =
        renderParagraph?.getOffsetForCaret(textPosition, Rect.zero) ??
        Offset.zero;

    if (placeholderCursorHeight != null) {
      cursorHeight = max(cursorHeight ?? 0, placeholderCursorHeight);
    }

    if (delta?.isEmpty == true) {
      cursorOffset = placeholderCursorOffset;
    }

    if (widget.cursorHeight != null && cursorHeight != null) {
      cursorOffset = Offset(
        cursorOffset.dx,
        cursorOffset.dy + (cursorHeight - widget.cursorHeight!) / 2,
      );
      cursorHeight = widget.cursorHeight;
    }
    return Rect.fromLTWH(
      max(0, cursorOffset.dx - (widget.cursorWidth / 2.0)),
      cursorOffset.dy,
      widget.cursorWidth,
      cursorHeight ?? 16.0,
    );
  }

  @override
  af.Position getPositionInOffset(Offset start) {
    final renderParagraph = mainRenderParagraph;
    final offset = renderParagraph?.globalToLocal(start) ?? Offset.zero;
    final baseOffset =
        renderParagraph?.getPositionForOffset(offset).offset ?? -1;
    return af.Position(path: fastNodePath(widget.node), offset: baseOffset);
  }

  @override
  af.Selection? getWordEdgeInOffset(Offset start) {
    final renderParagraph = mainRenderParagraph;
    final localOffset = renderParagraph?.globalToLocal(start) ?? Offset.zero;
    final textPosition =
        renderParagraph?.getPositionForOffset(localOffset) ??
        const TextPosition(offset: 0);
    final textRange =
        renderParagraph?.getWordBoundary(textPosition) ?? TextRange.empty;
    final wordEdgeOffset = textPosition.offset <= textRange.start
        ? textRange.start
        : textRange.end;
    return af.Selection.collapsed(
      af.Position(path: fastNodePath(widget.node), offset: wordEdgeOffset),
    );
  }

  @override
  af.Selection? getWordBoundaryInOffset(Offset start) {
    final renderParagraph = mainRenderParagraph;
    final localOffset = renderParagraph?.globalToLocal(start) ?? Offset.zero;
    final textPosition =
        renderParagraph?.getPositionForOffset(localOffset) ??
        const TextPosition(offset: 0);
    final textRange =
        renderParagraph?.getWordBoundary(textPosition) ?? TextRange.empty;
    final path = fastNodePath(widget.node);
    return af.Selection(
      start: af.Position(path: path, offset: textRange.start),
      end: af.Position(path: path, offset: textRange.end),
    );
  }

  @override
  af.Selection? getWordBoundaryInPosition(af.Position position) {
    final renderParagraph = mainRenderParagraph;
    final textPosition = TextPosition(offset: position.offset);
    final textRange =
        renderParagraph?.getWordBoundary(textPosition) ?? TextRange.empty;
    final path = fastNodePath(widget.node);
    return af.Selection(
      start: af.Position(path: path, offset: textRange.start),
      end: af.Position(path: path, offset: textRange.end),
    );
  }

  @override
  List<Rect> getRectsInSelection(
    af.Selection selection, {
    bool shiftWithBaseOffset = false,
    RenderParagraph? paragraph,
  }) {
    paragraph ??= mainRenderParagraph;
    if (kDebugMode && paragraph?.debugNeedsLayout == true) {
      return const <Rect>[];
    }
    final textSelection = textSelectionFromEditorSelection(selection);
    if (textSelection == null) {
      return const <Rect>[];
    }
    final rects = paragraph
        ?.getBoxesForSelection(
          textSelection,
          boxHeightStyle: BoxHeightStyle.max,
        )
        .map((TextBox box) => box.toRect())
        .toList(growable: false);
    if (rects == null || rects.isEmpty) {
      Offset position = Offset.zero;
      double height = paragraph?.size.height ?? 0.0;
      double width = 0;
      if (!selection.isCollapsed) {
        final textPosition = TextPosition(offset: textSelection.baseOffset);
        position =
            paragraph?.getOffsetForCaret(textPosition, Rect.zero) ?? position;
        height = paragraph?.getFullHeightForCaret(textPosition) ?? height;
        width = 2;
      }
      return <Rect>[Rect.fromLTWH(position.dx, position.dy, width, height)];
    }
    return rects;
  }

  @override
  af.Selection getSelectionInRange(Offset start, Offset end) {
    final path = fastNodePath(widget.node);
    final delta = widget.node.delta;
    if (delta == null) {
      return af.Selection.single(path: path, startOffset: 0, endOffset: 0);
    }
    final renderParagraph = mainRenderParagraph;
    final localStart = renderParagraph?.globalToLocal(start) ?? Offset.zero;
    final localEnd = renderParagraph?.globalToLocal(end) ?? Offset.zero;
    final baseOffset =
        renderParagraph?.getPositionForOffset(localStart).offset ?? -1;
    final extentOffset =
        renderParagraph?.getPositionForOffset(localEnd).offset ?? -1;
    return af.Selection.single(
      path: path,
      startOffset: baseOffset,
      endOffset: extentOffset,
    );
  }

  @override
  Offset localToGlobal(Offset offset, {bool shiftWithBaseOffset = false}) =>
      mainRenderParagraph?.localToGlobal(offset) ?? Offset.zero;

  @override
  TextDirection textDirection() => widget.textDirection;

  TextHeightBehavior _textHeightBehavior() => TextHeightBehavior(
    applyHeightToFirstAscent: _textStyleConfiguration.applyHeightToFirstAscent,
    applyHeightToLastDescent: _textStyleConfiguration.applyHeightToLastDescent,
    leadingDistribution: _textStyleConfiguration.leadingDistribution,
  );

  Widget _buildPlaceholderText(TextSpan decorated) {
    final textSpan = _adjustTextSpan(decorated);
    return RichText(
      key: placeholderTextKey,
      textHeightBehavior: _textHeightBehavior(),
      text: textSpan,
      textDirection: textDirection(),
      textScaler: TextScaler.linear(
        widget.editorState.editorStyle.textScaleFactor,
      ),
    );
  }

  List<Widget> _buildRichTextBackground(BuildContext context) {
    final builder = _textSpanBackgroundBuilder;
    if (builder == null || textKey.currentContext == null) {
      return const <Widget>[];
    }
    return builder(context, widget.node, this);
  }

  Widget _buildRichText(BuildContext context, af.Delta? delta) {
    final textInserts =
        delta?.whereType<af.TextInsert>() ?? const <af.TextInsert>[];
    TextSpan textSpan = _getTextSpan(textInserts: textInserts);
    if (widget.textSpanDecorator != null) {
      textSpan = widget.textSpanDecorator!(textSpan);
    }
    textSpan = _adjustTextSpan(textSpan);

    return RichText(
      key: textKey,
      textAlign: widget.textAlign ?? TextAlign.start,
      textHeightBehavior: _textHeightBehavior(),
      text: textSpan,
      textDirection: textDirection(),
      textScaler: TextScaler.linear(
        widget.editorState.editorStyle.textScaleFactor,
      ),
    );
  }

  List<Widget> _buildRichTextOverlay(BuildContext context) {
    final builder = _textSpanOverlayBuilder;
    if (builder == null || textKey.currentContext == null) {
      return const <Widget>[];
    }
    return builder(context, widget.node, this);
  }

  TextSpan _adjustTextSpan(TextSpan textSpan) {
    if (textSpan.style == null && textSpan.children != null) {
      double height = 0.0;
      double fontSize = 0.0;
      textSpan.visitChildren((InlineSpan span) {
        final style = span.style;
        if (style != null) {
          if (style.height != null) {
            height = max(height, style.height!);
          }
          if (style.fontSize != null) {
            fontSize = max(fontSize, style.fontSize!);
          }
        }
        return true;
      });
      if (height == 0.0 || fontSize == 0.0) {
        return textSpan;
      }
      return textSpan.copyWith(
        style: _textStyleConfiguration.text.copyWith(
          height: height,
          fontSize: fontSize,
        ),
      );
    }
    return textSpan;
  }

  TextSpan _getPlaceholderTextSpan() => TextSpan(
    text: widget.placeholderText,
    style: _textStyleConfiguration.text.copyWith(
      height: _textStyleConfiguration.lineHeight,
    ),
  );

  TextSpan _getTextSpan({required Iterable<af.TextInsert> textInserts}) {
    int offset = 0;
    final baseStyle = _textStyleConfiguration.text.copyWith(
      height: _textStyleConfiguration.lineHeight,
    );
    final decorator = _textSpanDecoratorForAttribute;
    final List<InlineSpan> textSpans = <InlineSpan>[];
    for (final textInsert in textInserts) {
      TextStyle textStyle = baseStyle;
      final attributes = textInsert.attributes;
      if (attributes != null && attributes.isNotEmpty) {
        if (attributes.bold) {
          textStyle = textStyle.combine(_textStyleConfiguration.bold);
        }
        if (attributes.italic) {
          textStyle = textStyle.combine(_textStyleConfiguration.italic);
        }
        if (attributes.underline) {
          textStyle = textStyle.combine(_textStyleConfiguration.underline);
        }
        if (attributes.strikethrough) {
          textStyle = textStyle.combine(_textStyleConfiguration.strikethrough);
        }
        if (attributes.href != null) {
          textStyle = textStyle.combine(_textStyleConfiguration.href);
        }
        if (attributes.code) {
          textStyle = textStyle.combine(_textStyleConfiguration.code);
        }
        final bgColor = attributes.backgroundColor;
        if (bgColor != null) {
          textStyle = textStyle.combine(TextStyle(backgroundColor: bgColor));
        }
        final findBgColor = attributes.findBackgroundColor;
        if (findBgColor != null) {
          textStyle = textStyle.combine(
            TextStyle(backgroundColor: findBgColor),
          );
        }
        final fgColor = attributes.color;
        if (fgColor != null) {
          textStyle = textStyle.combine(TextStyle(color: fgColor));
        }
        final fontFamily = attributes.fontFamily;
        if (fontFamily != null) {
          textStyle = textStyle.combine(TextStyle(fontFamily: fontFamily));
        }
        final fontSize = attributes.fontSize;
        if (fontSize != null) {
          textStyle = textStyle.combine(TextStyle(fontSize: fontSize));
        }
        if (attributes.autoComplete) {
          textStyle = textStyle.combine(_textStyleConfiguration.autoComplete);
        }
        if (attributes.transparent) {
          textStyle = textStyle.combine(
            const TextStyle(color: Colors.transparent),
          );
        }
      }
      final textSpan = TextSpan(text: textInsert.text, style: textStyle);
      textSpans.add(
        decorator != null
            ? decorator(
                context,
                widget.node,
                offset,
                textInsert,
                textSpan,
                widget.textSpanDecorator?.call(textSpan) ?? textSpan,
              )
            : textSpan,
      );
      offset += textInsert.length;
    }

    return TextSpan(children: textSpans);
  }

  TextSelection? textSelectionFromEditorSelection(af.Selection? selection) {
    if (selection == null) return null;
    final normalized = selection.normalized;
    final path = fastNodePath(widget.node);
    if (path.isEmpty ||
        path < normalized.start.path ||
        path > normalized.end.path) {
      return null;
    }
    final length = widget.node.delta?.length;
    if (length == null) return null;

    if (normalized.isSingle) {
      if (path.equals(normalized.start.path)) {
        return normalized.isCollapsed
            ? TextSelection.collapsed(offset: normalized.startIndex)
            : TextSelection(
                baseOffset: normalized.startIndex,
                extentOffset: normalized.endIndex,
              );
      }
      return null;
    }

    if (path.equals(normalized.start.path)) {
      return TextSelection(
        baseOffset: normalized.startIndex,
        extentOffset: length,
      );
    }
    if (path.equals(normalized.end.path)) {
      return TextSelection(baseOffset: 0, extentOffset: normalized.endIndex);
    }
    return TextSelection(baseOffset: 0, extentOffset: length);
  }
}
