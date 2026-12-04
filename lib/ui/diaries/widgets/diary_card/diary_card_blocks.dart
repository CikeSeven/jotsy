import 'package:flutter/material.dart';

import '../../../../core/database/app_database.dart';
import '../../models/diary_card_style/diary_card_style.dart';
import '../../viewmodels/diary_card_appearance.dart';
import '../../viewmodels/diary_card_resolved_style.dart';
import '../../viewmodels/diary_card_view_data.dart';
import '../../viewmodels/search_highlight.dart';
import '../../../../core/database/mind_map/mind_map_text.dart';
import '../../../mind_maps/widgets/mind_map_card_outline.dart';
import '../diary_item_tag_row.dart';
import '../diary_pangu_text.dart';
import 'diary_card_badges.dart';
import 'diary_card_lines.dart';
import 'diary_card_selection_mark.dart';

/// 卡片的标题行：要显示的文字，以及它是否取自正文第一行（是时摘要从第二行
/// 起，不重复这一行）。
typedef DiaryCardTitleLine = ({String text, bool fromContent});

/// 卡片正文：按样式中的区块顺序排出眉线、标题、标签、摘要与底栏。
///
/// 输入为已解析的样式与颜色；不持有状态。区块之间用 `elementGap` 分隔，
/// 底栏前用略大的 `footerGap`；没有内容的区块（隐藏、没有标签或摘要为空）
/// 连同它前面的间距一起省略。默认样式下产出的部件结构与改版前逐项相同。
///
/// 没写标题的日记取正文第一行当标题行，摘要从第二行起（见 [titleLine]）。
///
/// 选择标记挂在标题行末尾；这篇不显示标题行时（样式隐藏标题，或没写标题
/// 且关闭了“没有标题时用正文第一行作标题”）挂到眉线行，两者都没有时由
/// 卡片以浮层显示（见 [selectionMarkHost]）。
class DiaryCardBlocks extends StatelessWidget {
  const DiaryCardBlocks({
    super.key,
    required this.diary,
    required this.viewData,
    required this.title,
    required this.resolved,
    required this.appearance,
    required this.selected,
    required this.isSelectionMode,
    required this.maxVisibleTags,
    required this.metaPosition,
    required this.selectionMarkDuration,
    this.commentCount = 0,
    this.highlightTerms = const <String>[],
  });

  final DiaryWithTags diary;
  final DiaryCardViewData viewData;

  /// 标题行；null 表示这篇不显示标题行（见 [titleLine]）。
  final DiaryCardTitleLine? title;
  final DiaryCardResolvedStyle resolved;
  final DiaryCardAppearance appearance;
  final bool selected;
  final bool isSelectionMode;
  final int maxVisibleTags;

  /// 心情天气实际所在位置（封面上时这里不画）。
  final DiaryCardMetaPosition metaPosition;
  final Duration selectionMarkDuration;

  /// 这篇的留言条数（底栏的留言数；留言功能关闭时为 0）。
  final int commentCount;

  /// 搜索页的关键词；为空时标题与摘要是普通 `Text`，与改版前逐项相同。
  final List<String> highlightTerms;

  /// 标题行：样式隐藏标题时为 null。日记没写标题时看开关
  /// [DiaryCardContentStyle.showUntitled]：开启时取正文第一行（像便签那样，
  /// 摘要随之从第二行起），正文没有文字（如只有图片）或是导图日记时退回
  /// [untitled]；关闭时为 null，不显示标题行。
  static DiaryCardTitleLine? titleLine(
    DiaryCardContentStyle content, {
    required String title,
    required DiaryCardViewData viewData,
    required String untitled,
  }) {
    if (!content.showTitle) {
      return null;
    }
    if (title.trim().isNotEmpty) {
      return (text: title, fromContent: false);
    }
    if (!content.showUntitled) {
      return null;
    }
    // 导图日记的正文是大纲摘要，第一行是某个主题，不拿来当标题（会与大纲
    // 重复）；中心主题没写字时按没写标题显示。
    if (viewData.mindMap != null) {
      return (text: untitled, fromContent: false);
    }
    final leading = viewData.leadingLine;
    return leading == null
        ? (text: untitled, fromContent: false)
        : (text: leading.line, fromContent: true);
  }

  /// 选择标记所在的区块；null 表示标题行与眉线都不显示，由卡片以浮层显示。
  static DiaryCardBlock? selectionMarkHost({
    required bool hasTitle,
    required bool hasEyebrow,
  }) {
    if (hasTitle) {
      return DiaryCardBlock.title;
    }
    return hasEyebrow ? DiaryCardBlock.eyebrow : null;
  }

  /// 眉线是否有内容（日期、置顶徽章或位于眉线的心情天气）。
  static bool hasEyebrowContent({
    required DiaryCardStyle style,
    required bool pinned,
    required bool hasIndicators,
    required DiaryCardMetaPosition metaPosition,
  }) {
    return style.meta.showDate ||
        (pinned && style.content.pinnedBadge != DiaryCardPinnedBadge.hidden) ||
        (hasIndicators && metaPosition == DiaryCardMetaPosition.eyebrow);
  }

  @override
  Widget build(BuildContext context) {
    final style = resolved.style;
    final compact = resolved.compact;
    final pinned = diary.diary.isPinned;
    final indicators = buildIndicators();
    final hasIndicators = !indicators.isEmpty;
    final hasEyebrow = hasEyebrowContent(
      style: style,
      pinned: pinned,
      hasIndicators: hasIndicators,
      metaPosition: metaPosition,
    );
    final title = this.title;
    final markHost = selectionMarkHost(
      hasTitle: title != null,
      hasEyebrow: hasEyebrow,
    );
    final lines = DiaryCardLines(
      diary: diary,
      viewData: viewData,
      resolved: resolved,
      appearance: appearance,
      commentCount: commentCount,
    );
    final mark = DiaryCardSelectionMark(
      selected: selected,
      isSelectionMode: isSelectionMode,
      compact: compact,
      selectedColor: appearance.accentColor,
      unselectedColor: appearance.mutedColor,
      duration: selectionMarkDuration,
    );

    final children = <Widget>[];
    for (final block in style.content.blocks) {
      final Widget? built = switch (block) {
        DiaryCardBlock.eyebrow =>
          hasEyebrow
              ? lines.eyebrow(
                  context,
                  indicators: metaPosition == DiaryCardMetaPosition.eyebrow
                      ? indicators
                      : null,
                  mark: markHost == DiaryCardBlock.eyebrow ? mark : null,
                )
              : null,
        DiaryCardBlock.title => title == null ? null : _title(title.text, mark),
        DiaryCardBlock.tags => _tags(),
        DiaryCardBlock.preview => _preview(),
        DiaryCardBlock.footer => lines.footer(
          context,
          indicators: metaPosition == DiaryCardMetaPosition.footer
              ? indicators
              : null,
        ),
      };
      if (built == null) {
        continue;
      }
      if (children.isNotEmpty) {
        children.add(
          SizedBox(
            height: block == DiaryCardBlock.footer
                ? resolved.footerGap
                : resolved.elementGap,
          ),
        );
      }
      children.add(built);
    }
    return Column(
      crossAxisAlignment: resolved.centered
          ? CrossAxisAlignment.center
          : CrossAxisAlignment.start,
      children: children,
    );
  }

  /// 心情天气指示器（按样式开关过滤；位置由调用方决定）。
  DiaryCardMetaIndicators buildIndicators({bool onCover = false}) {
    final meta = resolved.style.meta;
    return DiaryCardMetaIndicators(
      moodEmoji: meta.showMood ? viewData.moodEmoji : null,
      weatherCode: meta.showWeather ? viewData.weatherIconCode : null,
      weatherText: meta.showWeather ? viewData.weather : null,
      compact: resolved.compact,
      plain: meta.indicatorStyle == DiaryCardIndicatorStyle.plain,
      fill: onCover
          ? resolved.colorScheme.surface.withValues(alpha: 0.82)
          : appearance.chipFill,
      border: onCover
          ? resolved.colorScheme.outlineVariant.withValues(alpha: 0.4)
          : appearance.chipBorder,
      iconColor: onCover
          ? resolved.colorScheme.onSurfaceVariant
          : appearance.bodyColor,
      scale: resolved.metaScale,
    );
  }

  Widget _title(String title, Widget mark) {
    final m = resolved.modeStyle;
    return Row(
      crossAxisAlignment: resolved.compact
          ? CrossAxisAlignment.center
          : CrossAxisAlignment.start,
      children: [
        Expanded(
          child: _maybeHighlighted(
            title,
            maxLines: m.titleMaxLines,
            style: resolved.titleStyle?.copyWith(color: appearance.titleColor),
          ),
        ),
        mark,
      ],
    );
  }

  Widget? _tags() {
    final notebooks = resolved.style.content.showNotebooks
        ? diary.notebooks
        : const <DiaryNotebookRef>[];
    if ((diary.tags.isEmpty || maxVisibleTags <= 0) && notebooks.isEmpty) {
      return null;
    }
    final inverted = appearance.inverted;
    return DiaryItemTagRow(
      tags: diary.tags,
      notebooks: notebooks,
      maxVisibleTags: maxVisibleTags,
      style: resolved.style.content.tagStyle,
      scale: resolved.metaScale,
      alignment: resolved.centered ? WrapAlignment.center : WrapAlignment.start,
      textColor: appearance.bodyColor,
      overflowFill: inverted ? appearance.chipFill : null,
      overflowBorder: inverted ? appearance.chipBorder : null,
    );
  }

  Widget? _preview() {
    if (!resolved.style.content.showPreview) {
      return null;
    }
    // 导图日记的摘要是大纲（搜索时仍显示命中处的文字）。
    if (viewData.mindMap case final map? when highlightTerms.isEmpty) {
      final lines = mindMapCardOutline(
        map,
        maxLines: MindMapCardOutline.lineBudget(
          resolved.modeStyle.previewMaxLines,
          compact: resolved.compact,
        ),
      );
      if (lines.isEmpty) {
        return null;
      }
      return MindMapCardOutline(
        lines: lines,
        textStyle: resolved.previewStyle?.copyWith(
          color: appearance.previewColor,
        ),
        accentColor: appearance.accentColor,
        centered: resolved.centered,
      );
    }
    // 摘要最多行数 ≥ 2 时保留正文换行（记事本分条/分段不再挤成一团）；
    // 1 行摘要沿用单行化文本，避免短首行后整行留白。
    // 正文第一行已当作标题时，摘要（含搜索开窗）只取它之后的文字，不重复
    // 显示同一行；只命中第一行时，标题里已经标出，摘要照常从第二行起。
    final maxLines = resolved.modeStyle.previewMaxLines;
    final multiline = maxLines > 1;
    final leading = title?.fromContent == true ? viewData.leadingLine : null;
    final fallback = multiline
        ? (leading == null
              ? viewData.multilinePreviewText
              : viewData.multilinePreviewTextAfterLeadingLine)
        : (leading == null
              ? viewData.previewText
              : viewData.previewTextAfterLeadingLine);
    // 搜索时摘要从第一个命中处前开窗（命中就在开头附近时与平时相同），
    // 否则命中在截取窗口之后的日记摘要里看不到关键词。就地计算、不进
    // DiaryCardViewData 的缓存：缓存按日记版本复用，与关键词无关。
    final text = diary.diary.contentText;
    final preview = highlightTerms.isEmpty
        ? fallback
        : searchExcerpt(
                leading == null ? text : leading.restOf(text),
                highlightTerms,
                maxLength: multiline
                    ? DiaryCardViewData.multilinePreviewTextMaxLength
                    : DiaryCardViewData.previewTextMaxLength,
              ) ??
              fallback;
    if (preview.isEmpty) {
      return null;
    }
    return _maybeHighlighted(
      preview,
      maxLines: maxLines,
      style: resolved.previewStyle?.copyWith(color: appearance.previewColor),
    );
  }

  /// 有搜索词时标出命中处，开启盘古之白时叠加渲染间距；两者都未触发时
  /// 返回普通 `Text`，与改版前逐项相同。
  Widget _maybeHighlighted(
    String text, {
    required int maxLines,
    required TextStyle? style,
  }) {
    final align = resolved.centered ? TextAlign.center : null;
    final spans = highlightTerms.isEmpty
        ? null
        : searchHighlightSpans(
            text,
            highlightTerms,
            searchHighlightStyle(resolved.colorScheme),
          );
    return DiaryPanguText(
      text,
      panguSpacing: resolved.panguSpacing,
      spans: spans,
      maxLines: maxLines,
      overflow: TextOverflow.ellipsis,
      textAlign: align,
      style: style,
    );
  }
}
