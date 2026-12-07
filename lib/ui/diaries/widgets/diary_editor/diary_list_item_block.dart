import 'package:appflowy_editor/appflowy_editor.dart' as af;
import 'package:flutter/material.dart';

import 'diary_block_selection_container.dart';
import 'diary_rich_text.dart';
import 'diary_text_background.dart';

/// 高性能列表 / 待办项块构建器（无序列表、有序列表、待办）：
/// 与上游对应块逐像素保持结构、缩进与子块嵌套，但内部改用事件驱动的
/// [DiaryRichText] 与 [DiaryBlockSelectionContainer]，消除每帧选区轮询。
class DiaryListItemBlockBuilder extends af.BlockComponentBuilder {
  DiaryListItemBlockBuilder({
    super.configuration,
    required this.iconBuilder,
    this.textStyleBuilder,
    this.backgroundStore,
  });

  final Widget Function(BuildContext context, af.Node node) iconBuilder;
  final TextStyle Function(af.Node node)? textStyleBuilder;
  final DiaryTextBackgroundStore? backgroundStore;

  @override
  af.BlockComponentWidget build(
    af.BlockComponentContext blockComponentContext,
  ) {
    final node = blockComponentContext.node;
    return DiaryListItemBlock(
      key: node.key,
      node: node,
      configuration: configuration,
      iconBuilder: iconBuilder,
      textStyleBuilder: textStyleBuilder,
      backgroundStore: backgroundStore,
    );
  }

  @override
  af.BlockComponentValidate get validate =>
      (node) => node.delta != null;
}

class DiaryListItemBlock extends af.BlockComponentStatefulWidget {
  const DiaryListItemBlock({
    super.key,
    required super.node,
    super.configuration = const af.BlockComponentConfiguration(),
    required this.iconBuilder,
    this.textStyleBuilder,
    this.backgroundStore,
  });

  final Widget Function(BuildContext context, af.Node node) iconBuilder;
  final TextStyle Function(af.Node node)? textStyleBuilder;
  final DiaryTextBackgroundStore? backgroundStore;

  @override
  State<DiaryListItemBlock> createState() => _DiaryListItemBlockState();
}

class _DiaryListItemBlockState extends State<DiaryListItemBlock>
    with
        af.SelectableMixin,
        af.DefaultSelectableMixin,
        af.BlockComponentConfigurable,
        af.BlockComponentBackgroundColorMixin,
        af.NestedBlockComponentStatefulWidgetMixin,
        af.BlockComponentTextDirectionMixin,
        af.BlockComponentAlignMixin {
  @override
  final forwardKey = GlobalKey(debugLabel: 'diary_rich_text');

  @override
  GlobalKey<State<StatefulWidget>> get containerKey => widget.node.key;

  @override
  GlobalKey<State<StatefulWidget>> blockComponentKey = GlobalKey(
    debugLabel: 'diary_list_item',
  );

  @override
  af.BlockComponentConfiguration get configuration => widget.configuration;

  @override
  af.Node get node => widget.node;

  @override
  Widget buildComponent(
    BuildContext context, {
    bool withBackgroundColor = true,
  }) {
    final textDirection = calculateTextDirection(
      layoutDirection: Directionality.maybeOf(context),
    );
    final extraStyle = widget.textStyleBuilder?.call(node);
    Widget richText = DiaryRichText(
      key: forwardKey,
      delegate: this,
      node: widget.node,
      editorState: editorState,
      textAlign: alignment?.toTextAlign ?? textAlign,
      placeholderText: placeholderText,
      textSpanDecorator: (TextSpan textSpan) {
        var result = textSpan.updateTextStyle(
          textStyleWithTextSpan(textSpan: textSpan),
        );
        if (extraStyle != null) {
          result = result.updateTextStyle(extraStyle);
        }
        return result;
      },
      placeholderTextSpanDecorator: (TextSpan textSpan) =>
          textSpan.updateTextStyle(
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

    Widget child = Container(
      width: double.infinity,
      alignment: alignment,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        textDirection: textDirection,
        children: <Widget>[
          widget.iconBuilder(context, node),
          Flexible(child: richText),
        ],
      ),
    );

    child = Container(
      decoration: withBackgroundColor ? decoration : null,
      key: blockComponentKey,
      padding: padding,
      child: child,
    );

    if (!editorState.editable) return child;
    return DiaryBlockSelectionContainer(
      node: node,
      editorState: editorState,
      delegate: this,
      listenable: editorState.selectionNotifier,
      blockColor: editorState.editorStyle.selectionColor,
      supportTypes: const <af.BlockSelectionType>[af.BlockSelectionType.block],
      child: child,
    );
  }
}

/// 高性能引用块构建器：与上游 `QuoteBlockComponentWidget` 逐像素一致（行首竖条按
/// `IntrinsicHeight` 贴齐块高，支持相邻引用无缝相接），改用 [DiaryRichText] 与
/// [DiaryBlockSelectionContainer]。
class DiaryQuoteBlockBuilder extends af.BlockComponentBuilder {
  DiaryQuoteBlockBuilder({
    super.configuration,
    required this.iconBuilder,
    this.backgroundStore,
  });

  final Widget Function(BuildContext context, af.Node node) iconBuilder;
  final DiaryTextBackgroundStore? backgroundStore;

  @override
  af.BlockComponentWidget build(
    af.BlockComponentContext blockComponentContext,
  ) {
    final node = blockComponentContext.node;
    return DiaryQuoteBlock(
      key: node.key,
      node: node,
      configuration: configuration,
      iconBuilder: iconBuilder,
      backgroundStore: backgroundStore,
    );
  }

  @override
  af.BlockComponentValidate get validate =>
      (node) => node.delta != null;
}

class DiaryQuoteBlock extends af.BlockComponentStatefulWidget {
  const DiaryQuoteBlock({
    super.key,
    required super.node,
    super.configuration = const af.BlockComponentConfiguration(),
    required this.iconBuilder,
    this.backgroundStore,
  });

  final Widget Function(BuildContext context, af.Node node) iconBuilder;
  final DiaryTextBackgroundStore? backgroundStore;

  @override
  State<DiaryQuoteBlock> createState() => _DiaryQuoteBlockState();
}

class _DiaryQuoteBlockState extends State<DiaryQuoteBlock>
    with
        af.SelectableMixin,
        af.DefaultSelectableMixin,
        af.BlockComponentConfigurable,
        af.BlockComponentBackgroundColorMixin,
        af.NestedBlockComponentStatefulWidgetMixin,
        af.BlockComponentTextDirectionMixin,
        af.BlockComponentAlignMixin {
  @override
  final forwardKey = GlobalKey(debugLabel: 'diary_rich_text');

  @override
  GlobalKey<State<StatefulWidget>> get containerKey => widget.node.key;

  @override
  GlobalKey<State<StatefulWidget>> blockComponentKey = GlobalKey(
    debugLabel: af.QuoteBlockKeys.type,
  );

  @override
  af.BlockComponentConfiguration get configuration => widget.configuration;

  @override
  af.Node get node => widget.node;

  @override
  Widget buildComponent(
    BuildContext context, {
    bool withBackgroundColor = true,
  }) {
    final textDirection = calculateTextDirection(
      layoutDirection: Directionality.maybeOf(context),
    );
    Widget richText = DiaryRichText(
      key: forwardKey,
      delegate: this,
      node: widget.node,
      editorState: editorState,
      textAlign: alignment?.toTextAlign ?? textAlign,
      placeholderText: placeholderText,
      textSpanDecorator: (TextSpan textSpan) =>
          textSpan.updateTextStyle(textStyleWithTextSpan(textSpan: textSpan)),
      placeholderTextSpanDecorator: (TextSpan textSpan) =>
          textSpan.updateTextStyle(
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

    Widget child = Container(
      width: double.infinity,
      alignment: alignment,
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          textDirection: textDirection,
          children: <Widget>[
            widget.iconBuilder(context, node),
            Flexible(child: richText),
          ],
        ),
      ),
    );

    child = Container(
      decoration: withBackgroundColor ? decoration : null,
      key: blockComponentKey,
      padding: padding,
      child: child,
    );

    if (!editorState.editable) return child;
    return DiaryBlockSelectionContainer(
      node: node,
      editorState: editorState,
      delegate: this,
      listenable: editorState.selectionNotifier,
      blockColor: editorState.editorStyle.selectionColor,
      supportTypes: const <af.BlockSelectionType>[af.BlockSelectionType.block],
      child: child,
    );
  }
}
