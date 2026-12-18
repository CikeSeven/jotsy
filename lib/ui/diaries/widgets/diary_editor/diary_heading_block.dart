import 'package:appflowy_editor/appflowy_editor.dart' as af;
import 'package:flutter/material.dart';

import '../diary_toc/diary_toc_glow.dart';
import 'diary_block_selection_container.dart';
import 'diary_rich_text.dart';
import 'diary_text_background.dart';

/// 标题块组件：与上游 `HeadingBlockComponentBuilder` 逐像素一致，只有两处
/// 不同：文字背后挂载 [DiaryHeadingGlowBackdrop]，供标题目录跳转到达时画一次
/// 短暂微光（#406）；叠标题字阶时保留行内加粗（见 [diaryOverlayHeadingStyle]）。
///
/// 保持 `key: node.key` 挂在顶层块组件上，且 [DiaryHeadingGlowBackdrop] 始终
/// 留在树里（不发光时 painter 为 null），避免影响光标测量或重挂 `AppFlowyRichText`。
class DiaryHeadingBlockBuilder extends af.BlockComponentBuilder {
  DiaryHeadingBlockBuilder({
    super.configuration,
    required this.editorState,
    this.textStyleBuilder,
    this.backgroundStore,
  });

  final af.EditorState editorState;
  final TextStyle Function(int level)? textStyleBuilder;
  final DiaryTextBackgroundStore? backgroundStore;

  @override
  af.BlockComponentWidget build(
    af.BlockComponentContext blockComponentContext,
  ) {
    final node = blockComponentContext.node;
    return DiaryHeadingBlock(
      key: node.key,
      node: node,
      editorState: editorState,
      configuration: configuration,
      textStyleBuilder: textStyleBuilder,
      backgroundStore: backgroundStore,
      showActions: showActions(node),
      actionBuilder: (context, state) =>
          actionBuilder(blockComponentContext, state),
      actionTrailingBuilder: (context, state) =>
          actionTrailingBuilder(blockComponentContext, state),
    );
  }
}

class DiaryHeadingBlock extends af.BlockComponentStatefulWidget {
  const DiaryHeadingBlock({
    super.key,
    required super.node,
    required this.editorState,
    super.showActions,
    super.actionBuilder,
    super.actionTrailingBuilder,
    super.configuration = const af.BlockComponentConfiguration(),
    this.textStyleBuilder,
    this.backgroundStore,
  });

  final af.EditorState editorState;
  final TextStyle Function(int level)? textStyleBuilder;
  final DiaryTextBackgroundStore? backgroundStore;

  @override
  State<DiaryHeadingBlock> createState() => _DiaryHeadingBlockState();
}

class _DiaryHeadingBlockState extends State<DiaryHeadingBlock>
    with
        af.SelectableMixin,
        af.DefaultSelectableMixin,
        af.BlockComponentConfigurable,
        af.BlockComponentBackgroundColorMixin,
        af.BlockComponentTextDirectionMixin,
        af.BlockComponentAlignMixin {
  @override
  final forwardKey = GlobalKey(debugLabel: 'flowy_rich_text');

  @override
  GlobalKey<State<StatefulWidget>> get containerKey => widget.node.key;

  @override
  GlobalKey<State<StatefulWidget>> blockComponentKey = GlobalKey(
    debugLabel: af.HeadingBlockKeys.type,
  );

  @override
  af.BlockComponentConfiguration get configuration => widget.configuration;

  @override
  af.Node get node => widget.node;

  @override
  af.EditorState get editorState => widget.editorState;

  int get level =>
      widget.node.attributes[af.HeadingBlockKeys.level] as int? ?? 1;

  @override
  Widget build(BuildContext context) {
    final textDirection = calculateTextDirection(
      layoutDirection: Directionality.maybeOf(context),
    );

    Widget richText = DiaryRichText(
      key: forwardKey,
      delegate: this,
      node: widget.node,
      editorState: editorState,
      textAlign: alignment?.toTextAlign ?? textAlign,
      textSpanDecorator: (textSpan) {
        var result = diaryOverlayHeadingStyle(
          textSpan,
          textStyleWithTextSpan(textSpan: textSpan),
        );
        result = diaryOverlayHeadingStyle(
          result,
          widget.textStyleBuilder?.call(level) ?? _defaultTextStyle(level),
        );
        return result;
      },
      placeholderText: placeholderText,
      placeholderTextSpanDecorator: (textSpan) => textSpan
          .updateTextStyle(
            widget.textStyleBuilder?.call(level) ?? _defaultTextStyle(level),
          )
          .updateTextStyle(
            placeholderTextStyleWithTextSpan(textSpan: textSpan),
          ),
      textDirection: textDirection,
      cursorColor: editorState.editorStyle.cursorColor,
      selectionColor: editorState.editorStyle.selectionColor,
      cursorWidth: editorState.editorStyle.cursorWidth,
    );
    final backgroundStore = widget.backgroundStore;
    if (backgroundStore != null) {
      richText = DiaryTextBackgroundLayer(
        node: widget.node,
        store: backgroundStore,
        child: richText,
      );
    }

    Widget child = DiaryHeadingGlowBackdrop(
      node: widget.node,
      child: Container(
        width: double.infinity,
        alignment: alignment,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          textDirection: textDirection,
          children: [Flexible(child: richText)],
        ),
      ),
    );

    child = Padding(
      key: editorState.editable ? null : blockComponentKey,
      padding: padding,
      child: child,
    );
    if (editorState.editable) {
      child = DiaryBlockSelectionContainer(
        node: node,
        editorState: editorState,
        key: blockComponentKey,
        delegate: this,
        listenable: editorState.selectionNotifier,
        blockColor: editorState.editorStyle.selectionColor,
        supportTypes: const [af.BlockSelectionType.block],
        child: child,
      );
    }

    final decoration = this.decoration;
    if (decoration != null) {
      child = DecoratedBox(decoration: decoration, child: child);
    }

    if (widget.showActions && widget.actionBuilder != null) {
      child = af.BlockComponentActionWrapper(
        node: node,
        actionBuilder: widget.actionBuilder!,
        actionTrailingBuilder: widget.actionTrailingBuilder,
        child: child,
      );
    }

    return Padding(padding: margin, child: child);
  }

  TextStyle _defaultTextStyle(int level) {
    const fontSizes = <double>[32.0, 28.0, 24.0, 18.0, 18.0, 18.0];
    final fontSize = fontSizes.elementAtOrNull(level) ?? 18.0;
    return TextStyle(fontSize: fontSize, fontWeight: FontWeight.bold);
  }
}

/// 把标题字阶叠到每个片段上（同上游 `TextSpan.updateTextStyle`），但片段自己
/// 比标题更粗时保留片段的字重。
///
/// 为什么：上游整层覆盖 `fontWeight`，标题原来统一 Bold 时看不出来；h1、h2
/// 改用 Medium 后（#605），标题里手动加粗的字会被一起压成 Medium，强调就
/// 没了。只保留“更粗”：未加粗的片段带的是正文 Regular，照常换成标题字重。
TextSpan diaryOverlayHeadingStyle(TextSpan span, TextStyle? style) {
  if (style == null) return span;
  final own = span.style?.fontWeight;
  final heading = style.fontWeight;
  final keepOwn = own != null && heading != null && own.value > heading.value;
  return span.copyWith(
    style: span.style?.combine(
      keepOwn ? style.copyWith(fontWeight: own) : style,
    ),
    children: span.children
        ?.map(
          (child) => child is TextSpan
              ? diaryOverlayHeadingStyle(child, style)
              : child,
        )
        .toList(growable: false),
  );
}
