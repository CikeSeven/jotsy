import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../widgets/floating_top_bar/floating_top_bar.dart';
import '../../../widgets/text_selection_menu/app_text_context_menu.dart';
import '../../viewmodels/diary_code_block_look.dart';
import '../../viewmodels/diary_text_appearance.dart';
import 'diary_markdown_source_controller.dart';

/// Markdown 源码编辑区域：与富文本 [DiaryEditor] 共用同一份页头、页尾与左右边距，
/// 单个滚动容器承载，避免双层滚动；使用等宽字体（中文回落正文字体），亮暗主题与
/// 预览纸色均保持可读。
///
/// 输入：源码控制器、焦点、滚动控制器、页头/页尾与排版外观；
/// 输出：占据正文区域的滚动编辑组件；
/// 副作用：点击正文空白区聚焦至源码输入框。
class DiaryMarkdownSourceEditor extends StatelessWidget {
  const DiaryMarkdownSourceEditor({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.scrollController,
    required this.appearance,
    required this.gutter,
    required this.header,
    required this.footer,
    required this.placeholder,
    required this.bottomCover,
    this.fieldKey,
    this.bodyColor,
    this.readOnly = false,
  });

  final DiaryMarkdownSourceController controller;
  final FocusNode focusNode;
  final ScrollController scrollController;
  final DiaryTextAppearance appearance;
  final double gutter;
  final Widget header;
  final Widget footer;
  final String placeholder;
  final double bottomCover;

  /// 挂在源码输入容器上的键：供滚动同步读取已布局的 `RenderEditable`。
  final GlobalKey? fieldKey;
  final Color? bodyColor;
  final bool readOnly;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final mono = DiaryCodeBlockLook.monospaceFamily(theme.platform);
    // 等宽字体常缺中文字形，缺字优先回落正文字体（Linux 上避免方块字）。
    final bodyFamily =
        appearance.fontFamily ?? theme.textTheme.bodyLarge?.fontFamily;
    final fallback = <String>[
      if (bodyFamily != null && bodyFamily != mono) bodyFamily,
    ];
    final typography = appearance.typography;
    final textStyle = TextStyle(
      fontFamily: mono,
      fontFamilyFallback: fallback,
      fontSize: typography.fontSize * 0.94,
      height: typography.lineHeight,
      color: bodyColor ?? scheme.onSurface,
    );
    final topCover =
        MediaQuery.viewPaddingOf(context).top + FloatingTopBar.extent;

    return SingleChildScrollView(
      controller: scrollController,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.manual,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          header,
          Padding(
            padding: EdgeInsets.symmetric(horizontal: gutter),
            child: KeyedSubtree(
              key: fieldKey,
              child: TextField(
                key: const ValueKey<String>('diary-markdown-source-field'),
                controller: controller,
                focusNode: focusNode,
                enabled: !readOnly,
                readOnly: readOnly,
                maxLines: null,
                minLines: 12,
                keyboardType: TextInputType.multiline,
                textInputAction: TextInputAction.newline,
                scrollPhysics: const NeverScrollableScrollPhysics(),
                scrollPadding: EdgeInsets.fromLTRB(
                  0,
                  topCover + 16,
                  0,
                  math.max(24.0, bottomCover + 24.0),
                ),
                style: textStyle,
                cursorColor: scheme.primary,
                decoration: InputDecoration(
                  filled: false,
                  isCollapsed: true,
                  contentPadding: const EdgeInsets.only(top: 4, bottom: 16),
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  disabledBorder: InputBorder.none,
                  hintText: placeholder,
                  hintStyle: textStyle.copyWith(color: scheme.onSurfaceVariant),
                ),
                contextMenuBuilder: appTextContextMenuBuilder,
              ),
            ),
          ),
          footer,
        ],
      ),
    );
  }
}
