import 'package:appflowy_editor/appflowy_editor.dart' as af;
import 'package:flutter/material.dart';
import '../../../../core/database/diary_blocks/diary_blocks_schema.dart';
import '../../../../core/database/diary_blocks/diary_link_target.dart';
import '../../../../core/services/video_poster_cache.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../widgets/image_viewer_hero.dart';
import '../../controllers/diary_block_language_tracker.dart';
import '../../models/diary_toolbar_preferences.dart';
import '../../viewmodels/diary_code_block_look.dart';
import '../../viewmodels/diary_text_appearance.dart';
import 'diary_code_block_surface.dart';
import 'diary_divider_block.dart';
import 'diary_editor_styles.dart';
import '../../controllers/diary_editor_controller.dart';
import 'diary_media_block.dart';
import 'diary_block_marker_metrics.dart';
import 'diary_block_markers.dart';
import 'diary_callout_block.dart';
import 'diary_heading_block.dart';
import 'diary_link_card_block.dart';
import 'diary_mind_map_block.dart';
import 'diary_paragraph_block.dart';
import 'diary_quote_bar.dart';
import 'diary_table_block.dart';
import 'diary_text_background.dart';
import 'diary_toggle_block.dart';

/// 原生块组件的单一注册点：共享排版、段落首行缩进、行首标记（列表、待办、
/// 引用）、提示块、折叠块、代码外壳、媒体、日记链接卡片（[onOpenLink] 打开
/// 卡片的目标）与思维导图。段落把手不在块里，见 [DiaryBlockHandleLayer]。
Map<String, af.BlockComponentBuilder> buildDiaryEditorBlocks(
  BuildContext context, {
  required DiaryEditorController controller,
  required DiaryTextAppearance appearance,
  required DiaryCodeBlockLook code,
  required DiaryBlockLanguageTracker tracker,
  required af.BlockComponentBuilder page,
  String? placeholder,
  required bool todoToggle,
  void Function(String, ImageViewerHero?)? onImageOpen,
  void Function(BuildContext, af.Node)? onImageMenu,
  required bool foldLongImages,
  ValueChanged<DiaryLinkTarget>? onOpenLink,
  VideoPosterCache? videoPosters,
  DiaryTextBackgroundStore? backgroundStore,
  Map<String, af.BlockComponentBuilder> overrides = const {},
}) {
  af.BlockComponentBuilder wrapUpstream(af.BlockComponentBuilder inner) =>
      backgroundStore == null
      ? inner
      : DiaryBackgroundBlockBuilder(inner: inner, store: backgroundStore);
  final body = diaryEditorBodyStyle(context, appearance);
  final markers = DiaryMarkerMetrics.measure(
    body,
    diaryEditorTextScaler(context),
  );
  final text = diaryTextBlockConfiguration(
    context,
    appearance,
    markers: markers,
    placeholder: placeholder,
    editable: !controller.readOnly,
  );
  final colors = Theme.of(context).colorScheme;
  final media = DiaryMediaBlockBuilder(
    controller: controller,
    onImageOpen: onImageOpen,
    onImageMenu: onImageMenu,
    foldLongImages: foldLongImages,
    videoPosters: videoPosters,
  );
  final builders = <String, af.BlockComponentBuilder>{
    'page': page,
    // 不缩进的段落（全局不缩进、也没有工具栏的首行缩进标记）用上游段落块，
    // 默认排版与改版前逐像素一致。
    'paragraph': DiaryParagraphBlockBuilder(
      configuration: text,
      firstLineIndent: appearance.typography.firstLineIndentExtent,
      markedFirstLineIndent:
          appearance.typography.paragraphFirstLineIndentExtent,
      backgroundStore: backgroundStore,
    ),
    'heading': DiaryHeadingBlockBuilder(
      configuration: text,
      editorState: controller.state,
      textStyleBuilder: (level) => diaryHeadingTextStyle(appearance, level),
      backgroundStore: backgroundStore,
    ),
    'bulleted_list': wrapUpstream(
      af.BulletedListBlockComponentBuilder(
        configuration: text,
        iconBuilder: (context, node) =>
            DiaryBulletMarker(node: node, metrics: markers),
      ),
    ),
    'numbered_list': wrapUpstream(
      af.NumberedListBlockComponentBuilder(
        configuration: text,
        iconBuilder: (context, node, _) =>
            DiaryNumberMarker(node: node, metrics: markers, textStyle: body),
      ),
    ),
    // 竖条与相邻的引用相接时画进本块的上下留白（padding + margin），
    // 连续几行引用连成一条，见 DiaryQuoteBar。
    'quote': wrapUpstream(
      af.QuoteBlockComponentBuilder(
        configuration: text,
        iconBuilder: (context, node) => DiaryQuoteBar(
          node: node,
          blockInsets: text.padding(node) + text.margin(node),
        ),
      ),
    ),
    'callout': DiaryCalloutBlockBuilder(
      configuration: text,
      markers: markers,
      backgroundStore: backgroundStore,
    ),
    'toggle_list': DiaryToggleBlockBuilder(
      configuration: text,
      markers: markers,
      controller: controller,
      backgroundStore: backgroundStore,
    ),
    'todo_list': wrapUpstream(
      af.TodoListBlockComponentBuilder(
        configuration: text,
        // 勾选后文字转为次要色并划线，划线与文字同色、不抢眼。
        textStyleBuilder: (checked) => checked
            ? TextStyle(
                color: colors.onSurfaceVariant,
                decoration: TextDecoration.lineThrough,
                decorationColor: colors.onSurfaceVariant,
              )
            : const TextStyle(),
        iconBuilder: (context, node, onCheck) => DiaryTodoCheckbox(
          checked: node.attributes['checked'] == true,
          metrics: markers,
          semanticLabel: DiaryToolbarItem.checkList.label(context.l10n),
          onToggle: controller.readOnly && !todoToggle
              ? null
              : () {
                  final transaction = controller.state.transaction
                    ..updateNode(node, {
                      'checked': node.attributes['checked'] != true,
                    })
                    ..afterSelection = controller.selection;
                  controller.apply(transaction, allowReadOnly: true);
                },
        ),
      ),
    ),
    'code': DiaryCodeBlockBuilder(
      configuration: text.copyWith(
        padding: (_) => EdgeInsets.zero,
        textStyle: (_, {textSpan}) => code.codeTextStyle,
        placeholderText: (_) => ' ',
        // 代码按原文排版，不随两端对齐拉开空格。
        textAlign: (_) => TextAlign.start,
      ),
      look: code,
      tracker: tracker,
      backgroundStore: backgroundStore,
    ),
    // 独占一行的 1dp 细线，上下各留 12dp（DESIGN §3.2）。
    'divider': DiaryDividerBlockBuilder(
      controller: controller,
      configuration: text.copyWith(padding: (_) => EdgeInsets.zero),
      lineColor: colors.outlineVariant,
      height: 24,
    ),
    for (final type in ['image', 'video', 'audio', 'attachment', 'quill_embed'])
      type: media,
    kDiaryBlockLinkCard: DiaryLinkCardBlockBuilder(
      controller: controller,
      onOpen: onOpenLink ?? (_) {},
    ),
    kDiaryBlockMindMap: DiaryMindMapBlockBuilder(controller: controller),
    // 表格与格子：格内段落经同一份渲染器构建（见 DiaryTableBlock）。
    'table': DiaryTableBlockBuilder(
      configuration: text,
      editorState: controller.state,
    ),
    'table/cell': DiaryTableCellBlockBuilder(editorState: controller.state),
    for (final entry in overrides.entries)
      entry.key: _wrapOverrideBuilder(entry.key, entry.value, backgroundStore),
  };
  return builders;
}

const Set<String> _kTextBackgroundBlockTypes = <String>{
  'paragraph',
  'heading',
  'bulleted_list',
  'numbered_list',
  'quote',
  'callout',
  'toggle_list',
  'todo_list',
  'code',
};

af.BlockComponentBuilder _wrapOverrideBuilder(
  String type,
  af.BlockComponentBuilder builder,
  DiaryTextBackgroundStore? store,
) {
  if (store == null ||
      !_kTextBackgroundBlockTypes.contains(type) ||
      builder is DiaryBackgroundBlockBuilder ||
      builder is DiaryParagraphBlockBuilder ||
      builder is DiaryHeadingBlockBuilder ||
      builder is DiaryCalloutBlockBuilder ||
      builder is DiaryToggleBlockBuilder ||
      builder is DiaryCodeBlockBuilder) {
    return builder;
  }
  return DiaryBackgroundBlockBuilder(inner: builder, store: store);
}
