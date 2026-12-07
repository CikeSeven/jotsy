import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:intl/intl.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../../../app/theme/app_effects.dart';
import '../../../../app/theme/app_fonts.dart';
import '../../../../app/theme/expressive_motion.dart';
import '../../../../app/theme/expressive_surfaces.dart';
import '../../../../core/database/app_database.dart';
import '../../../../core/database/diary_blocks/diary_link_target.dart';
import '../../../../core/services/app_platform.dart';
import '../../../../core/services/app_service.dart';
import '../../../../utils/relative_time_formatter.dart';
import '../../../widgets/container_transform/container_transform_source.dart';
import '../../../widgets/container_transform/morph_live_target.dart';
import '../../../widgets/expressive_menu/expressive_menu.dart';
import '../../../widgets/qweather_icon.dart';
import '../../controllers/diary_comment_flows.dart';
import '../../controllers/diary_link_open_flow.dart';
import '../../models/diary_card_style/diary_card_style.dart';
import '../../models/diary_card_style/diary_timeline_behavior.dart';
import '../../models/diary_mood_palette.dart';
import '../../viewmodels/diary_card_shadows.dart';
import '../../viewmodels/diary_card_surface_spec.dart';
import '../../viewmodels/diary_card_view_data.dart';
import '../../viewmodels/diary_timeline_post_content.dart';
import '../../viewmodels/diary_timeline_rows.dart';
import '../diary_card/diary_card_context_menu.dart';
import '../diary_card/diary_card_reading_ring.dart';
import '../diary_item_tag_row.dart';
import '../diary_link/diary_backlinks_section.dart';
import '../diary_pangu_text.dart';
import '../diary_selection_surface.dart';
import '../diary_swipe_action_item.dart';
import '../energy_battery_indicator.dart';
import 'timeline_comments_block.dart';
import 'timeline_media_widgets.dart';
import 'timeline_photo_grid.dart';
import 'timeline_rail.dart';

/// 时间线单条日记卡片（对齐设计稿《解剖》《媒体》《动效》《宽屏》）。
///
/// 表面材质与玻璃效果一律经 `DiarySelectionSurface` 绘制；正文遵循用户正文字体、
/// 字号缩放与盘古之白；超过 1,500 字的长文始终收起为长文胶囊；支持原地展开
/// 收起、正文待办就地勾选、九宫格图片、16:9 视频、单/多段录音、思维导图、
/// 日记链接卡片、被提到反向链接与内联留言块。
class TimelinePostCard extends ConsumerStatefulWidget {
  const TimelinePostCard({
    super.key,
    required this.row,
    required this.timelineStyle,
    required this.behavior,
    required this.moodPalette,
    required this.now,
    required this.isSelectionMode,
    required this.isSelected,
    required this.isReadingActive,
    required this.swipeArchiveEnabled,
    required this.commentsEnabled,
    required this.commentCount,
    this.backlinkCount = 0,
    required this.onTap,
    required this.onLongPress,
    this.onTapTag,
    this.onSwipeArchive,
    this.menuActions,
    this.readingLocator,
    this.releaseStartSwipe = false,
    this.overrideComments,
  });

  final TimelinePostRow row;
  final DiaryTimelineStyle timelineStyle;
  final DiaryTimelineBehavior behavior;
  final DiaryMoodPalette moodPalette;
  final DateTime now;
  final bool isSelectionMode;
  final bool isSelected;
  final bool isReadingActive;
  final bool swipeArchiveEnabled;
  final bool commentsEnabled;
  final int commentCount;

  /// 该日记被其他日记提及的篇数（由列表层批量查询传入，避免卡片逐篇全表扫描）。
  final int backlinkCount;
  final void Function(BuildContext cardContext, DiaryWithTags item) onTap;
  final ValueChanged<DiaryWithTags> onLongPress;
  final ValueChanged<Tag>? onTapTag;
  final ValueChanged<DiaryWithTags>? onSwipeArchive;
  final DiaryCardMenuActions? menuActions;
  final DiaryReadingCardLocator? readingLocator;
  final bool releaseStartSwipe;

  /// 设置页实时预览传入的示例留言；不为 null 时卡片内直接展示并跳过数据库查询。
  final List<TimelineCommentPreviewData>? overrideComments;

  @override
  ConsumerState<TimelinePostCard> createState() => _TimelinePostCardState();
}

class _TimelinePostCardState extends ConsumerState<TimelinePostCard> {
  bool _bodyExpanded = false;

  /// 就地勾选待办时的即时乐观状态（键为块路径 `'0.1'`）与在途写入计数，
  /// 保证快速连点立刻响应且不因中间流回推而反复闪烁。
  final Map<String, bool> _optimisticChecks = <String, bool>{};
  final Map<String, int> _pendingCheckWrites = <String, int>{};

  static String _pathKey(List<int> path) => path.join('.');

  @override
  void didUpdateWidget(covariant TimelinePostCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldDiary = oldWidget.row.item.diary;
    final newDiary = widget.row.item.diary;
    if (oldDiary.diaryId != newDiary.diaryId) {
      _optimisticChecks.clear();
      _pendingCheckWrites.clear();
      return;
    }
    if (oldDiary.content != newDiary.content && _optimisticChecks.isNotEmpty) {
      final parsed = DiaryTimelinePostContent.of(newDiary);
      for (final item in parsed.checklistItems) {
        final key = _pathKey(item.path);
        if ((_pendingCheckWrites[key] ?? 0) == 0 &&
            _optimisticChecks[key] == item.checked) {
          _optimisticChecks.remove(key);
        }
      }
    }
  }

  List<TimelineChecklistItem> _effectiveChecklistItems(
    List<TimelineChecklistItem> items,
  ) {
    if (_optimisticChecks.isEmpty) return items;
    return <TimelineChecklistItem>[
      for (final item in items)
        if (_optimisticChecks.containsKey(_pathKey(item.path)))
          TimelineChecklistItem(
            path: item.path,
            text: item.text,
            checked: _optimisticChecks[_pathKey(item.path)]!,
          )
        else
          item,
    ];
  }

  Future<void> _handleChecklistToggle(
    Diary diary,
    List<int> path,
    bool checked,
  ) async {
    final key = _pathKey(path);
    setState(() {
      _optimisticChecks[key] = checked;
      _pendingCheckWrites[key] = (_pendingCheckWrites[key] ?? 0) + 1;
    });
    var succeeded = false;
    try {
      await toggleTimelineChecklistItem(
        database: ref.read(appDatabaseProvider),
        diary: diary,
        path: path,
        checked: checked,
      );
      succeeded = true;
    } catch (_) {
      // 落库异常时交由 finally 撤销乐观状态，回到数据库真实值。
    } finally {
      if (mounted) {
        final remaining = (_pendingCheckWrites[key] ?? 1) - 1;
        if (remaining <= 0) {
          _pendingCheckWrites.remove(key);
          if (!succeeded) {
            setState(() => _optimisticChecks.remove(key));
          } else {
            // 若数据库流已先一步更新到匹配状态，顺手清理乐观覆盖。
            final parsed = DiaryTimelinePostContent.of(widget.row.item.diary);
            for (final item in parsed.checklistItems) {
              if (_pathKey(item.path) == key &&
                  item.checked == _optimisticChecks[key]) {
                _optimisticChecks.remove(key);
                break;
              }
            }
          }
        } else {
          _pendingCheckWrites[key] = remaining;
        }
      }
    }
  }

  void _toggleBodyExpanded() {
    final collapsing = _bodyExpanded;
    setState(() => _bodyExpanded = !_bodyExpanded);
    if (collapsing) {
      // 收起长正文时若卡片顶部已滚出视口，温和滚回卡片顶部避免读者迷失位置。
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        Scrollable.ensureVisible(
          context,
          alignment: 0.08,
          duration: ExpressiveMotion.duration(context, ExpressiveMotion.medium),
          curve: ExpressiveMotion.effects,
        );
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final tl = widget.timelineStyle;
    final item = widget.row.item;
    final diary = item.diary;
    final view = DiaryCardViewData.of(diary);
    final content = DiaryTimelinePostContent.of(diary);
    final metrics = timelineDensityMetrics(tl.density);

    final moodSlot = widget.moodPalette.slotOf(view.moodEmoji);
    final moodColor = moodSlot != null
        ? widget.moodPalette.accentForSlot(moodSlot, colorScheme.brightness)
        : null;
    final clockLabel = DateFormat.Hm().format(diary.createdAt.toLocal());

    final node = TimelinePostNode(
      nodeStyle: tl.node,
      nodeSize: tl.nodeSize,
      showHalo: tl.halo && widget.row.isLatestPost,
      isSelectionMode: widget.isSelectionMode,
      isSelected: widget.isSelected,
      postIndex: widget.row.postIndex,
      moodSlot: moodSlot,
      moodEmoji: view.moodEmoji,
      moodColor: moodColor,
      clockLabel: clockLabel,
      thumbSource: content.images.isNotEmpty ? content.images.first : null,
      onToggleSelect: () => widget.onTap(context, item),
    );

    final cardRadius = tl.material == TimelineCardMaterial.flat
        ? 0.0
        : tl.radius;
    final surfaceSpec = _buildSurfaceSpec(
      colorScheme: colorScheme,
      tl: tl,
      moodColor: moodColor,
    );

    Widget cardBody = _buildCardInner(
      context: context,
      view: view,
      content: content,
      padding: metrics.cardPadding,
      borderRadius: surfaceSpec.resolvedBorderRadius(
        Directionality.of(context),
      ),
    );

    if (tl.material == TimelineCardMaterial.flat) {
      cardBody = DecoratedBox(
        decoration: BoxDecoration(
          color: widget.isSelected
              ? colorScheme.primary.withValues(alpha: 0.12)
              : Colors.transparent,
          border: Border(
            bottom: BorderSide(
              color: colorScheme.outlineVariant.withValues(alpha: 0.55),
              width: 0.8,
            ),
          ),
        ),
        child: cardBody,
      );
    } else {
      cardBody = DiarySelectionSurface(
        diaryId: diary.diaryId,
        selected: widget.isSelected,
        compact: false,
        spec: surfaceSpec,
        child: cardBody,
      );
    }

    cardBody = DiaryCardReadingRing(
      diaryId: diary.diaryId,
      active: widget.isReadingActive,
      radius: cardRadius,
      locator: widget.readingLocator,
      child: cardBody,
    );

    cardBody = ContainerTransformSource(
      tag: diary.diaryId,
      borderRadius: cardRadius,
      shadows: tl.material == TimelineCardMaterial.flat
          ? const <BoxShadow>[]
          : surfaceSpec.shadows,
      child: cardBody,
    );

    cardBody = MorphLiveTarget(
      tag: diary.diaryId,
      borderRadius: cardRadius,
      child: cardBody,
    );

    if (AppPlatform.isDesktop && widget.menuActions != null) {
      cardBody = DiaryCardContextMenu(
        diary: item,
        actions: widget.menuActions!,
        enabled: !widget.isSelectionMode,
        child: cardBody,
      );
    }

    final allowSwipe =
        !AppPlatform.isDesktop &&
        !widget.isSelectionMode &&
        widget.swipeArchiveEnabled &&
        widget.behavior.swipe == TimelineSwipeAction.archive &&
        widget.onSwipeArchive != null;
    if (allowSwipe) {
      cardBody = DiarySwipeActionItem(
        diaryId: diary.diaryId,
        enabled: true,
        icon: FontAwesomeIcons.boxArchive,
        actionColor: colorScheme.tertiaryContainer,
        actionIconColor: colorScheme.onTertiaryContainer,
        borderRadius: cardRadius,
        releaseStartDrags: widget.releaseStartSwipe,
        onSwiped: () => widget.onSwipeArchive!(item),
        child: cardBody,
      );
    }

    return TimelineRailRow(
      railStyle: tl.rail,
      isTodayRail: widget.row.isToday && tl.todayRail,
      connectTop: widget.row.connectTop,
      connectBottom: widget.row.connectBottom,
      nodeTopOffset: tl.material == TimelineCardMaterial.flat ? 6 : 10,
      nodeExtent: timelineNodeExtent(tl.nodeSize),
      bottomGap: metrics.rowBottomGap,
      node: node,
      child: cardBody,
    );
  }

  DiaryCardSurfaceSpec _buildSurfaceSpec({
    required ColorScheme colorScheme,
    required DiaryTimelineStyle tl,
    required Color? moodColor,
  }) {
    final r = tl.radius;
    final BorderRadiusGeometry? customRadius =
        tl.material == TimelineCardMaterial.bubble
        ? BorderRadiusDirectional.only(
            topStart: const Radius.circular(6),
            topEnd: Radius.circular(r),
            bottomStart: Radius.circular(r),
            bottomEnd: Radius.circular(r),
          )
        : null;

    var baseColor = ExpressiveSurfaces.cardColor(colorScheme);
    if (tl.tint == TimelineCardTint.mood && moodColor != null) {
      baseColor = Color.alphaBlend(
        moodColor.withValues(alpha: 0.09),
        baseColor,
      );
    }

    if (tl.glass) {
      final isLight = colorScheme.brightness == Brightness.light;
      return DiaryCardSurfaceSpec(
        color: baseColor.withValues(alpha: 0.55),
        radius: r,
        borderRadius: customRadius,
        borderColor: isLight
            ? colorScheme.surface.withValues(alpha: 0.65)
            : colorScheme.outlineVariant.withValues(alpha: 0.45),
        borderWidth: 0.8,
        shadows: diaryCardShadows(
          surface: const DiaryCardSurfaceStyle(
            opacity: 0.55,
            material: DiaryCardMaterial.glass,
            blurSigma: 18,
            shadow: DiaryCardShadowStyle.soft,
          ),
          scheme: colorScheme,
          pinnedTinted: false,
          color: null,
          translucent: true,
        ),
        glass: true,
        blurSigma: 18,
      );
    }

    return DiaryCardSurfaceSpec(
      color: baseColor,
      radius: r,
      borderRadius: customRadius,
      borderColor: ExpressiveSurfaces.cardBorderColor(colorScheme),
      borderWidth: 0.8,
      shadows: AppEffects.restingCardShadow(colorScheme) ?? const <BoxShadow>[],
      glass: false,
      blurSigma: 0,
    );
  }

  Widget _buildCardInner({
    required BuildContext context,
    required DiaryCardViewData view,
    required DiaryTimelinePostContent content,
    required EdgeInsets padding,
    required BorderRadius borderRadius,
  }) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final l10n = context.l10n;
    final tl = widget.timelineStyle;
    final item = widget.row.item;
    final diary = item.diary;
    final appFonts = AppFonts.of(theme);
    final diaryFont = appFonts.diary;
    final pangu = appFonts.diaryPanguSpacing;

    final rawTitle = diary.title.trim();
    final promoteFirstLine =
        rawTitle.isEmpty &&
        tl.untitled == TimelineUntitledMode.first &&
        content.leadingLine != null;
    final shownTitle = rawTitle.isNotEmpty
        ? rawTitle
        : (promoteFirstLine ? content.leadingLine! : '');
    final shownBody = promoteFirstLine
        ? content.bodyWithoutLeadingLine
        : content.bodyText;

    final bodyStyle = theme.textTheme.bodyMedium?.copyWith(
      fontFamily: diaryFont,
      fontSize: 15,
      height: 1.62,
      color: colorScheme.onSurface,
    );
    const titleWeight = FontWeight.w700;

    return Builder(
      builder: (BuildContext cardCtx) {
        return Material(
          color: Colors.transparent,
          borderRadius: borderRadius,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => widget.onTap(cardCtx, item),
            onLongPress: () => widget.onLongPress(item),
            child: Padding(
              padding: padding,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  _buildMetaRow(context, view),
                  if (shownTitle.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 5),
                    DiaryPanguText(
                      shownTitle,
                      panguSpacing: pangu,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontFamily: diaryFont,
                        fontSize: 16.5,
                        fontWeight: titleWeight,
                        height: 1.32,
                        color: colorScheme.onSurface,
                      ),
                    ),
                  ],
                  if (shownBody.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 5),
                    _buildBodySection(
                      context: context,
                      cardCtx: cardCtx,
                      body: shownBody,
                      style: bodyStyle,
                      pangu: pangu,
                      content: content,
                    ),
                  ],
                  if (content.checklistItems.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 8),
                    TimelineChecklistSection(
                      items: _effectiveChecklistItems(content.checklistItems),
                      onToggle: widget.isSelectionMode
                          ? null
                          : (List<int> path, bool checked) {
                              unawaited(
                                _handleChecklistToggle(diary, path, checked),
                              );
                            },
                    ),
                  ],
                  if (content.images.isNotEmpty &&
                      tl.imgLayout != TimelineImageLayout.none) ...<Widget>[
                    const SizedBox(height: 10),
                    TimelinePhotoGrid(
                      images: content.images,
                      layout: tl.imgLayout,
                      maxImages: tl.imgMax,
                      diaryId: diary.diaryId,
                      interactive: !widget.isSelectionMode,
                    ),
                  ],
                  if (content.videos.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 10),
                    TimelineVideoCard(
                      videoPath: content.videos.first,
                      mediaPlay: tl.mediaPlay && !widget.isSelectionMode,
                      onFallbackOpenDiary: () => widget.onTap(cardCtx, item),
                    ),
                  ],
                  if (content.audios.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 10),
                    TimelineAudioSection(
                      audios: content.audios,
                      mediaPlay: tl.mediaPlay && !widget.isSelectionMode,
                      onFallbackOpenDiary: () => widget.onTap(cardCtx, item),
                    ),
                  ],
                  if (content.mindMap case final map?) ...<Widget>[
                    const SizedBox(height: 10),
                    TimelineMindMapCard(
                      summary: map,
                      onTap: () => widget.onTap(cardCtx, item),
                    ),
                  ],
                  if (content.linkCard case final link?) ...<Widget>[
                    const SizedBox(height: 10),
                    TimelineLinkCardEmbed(item: link),
                  ],
                  if (tl.showTags && item.tags.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 10),
                    _buildTagsRow(context, item.tags, tl.tagMax),
                  ],
                  const SizedBox(height: 8),
                  _buildFooterRow(context, cardCtx, view, content, l10n),
                  if (widget.overrideComments != null ||
                      (widget.commentsEnabled &&
                          tl.commentCount != 0 &&
                          widget.commentCount > 0))
                    TimelineCommentsBlock(
                      diaryId: diary.diaryId,
                      diaryCreatedAt: diary.createdAt,
                      style: tl,
                      moodPalette: widget.moodPalette,
                      overrideComments: widget.overrideComments,
                      onOpenAllComments: () => widget.onTap(cardCtx, item),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildMetaRow(BuildContext context, DiaryCardViewData view) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final tl = widget.timelineStyle;
    final item = widget.row.item;
    final diary = item.diary;
    final timeLabel = formatTimelinePostTime(
      context.l10n,
      Localizations.localeOf(context).toLanguageTag(),
      diary.createdAt.toLocal(),
      widget.now,
      tl.timeFmt,
      includeDate: tl.anchor == TimelineAnchorStyle.none,
    );
    final hasWeather =
        tl.showWeather &&
        (view.weather != null || view.weatherIconCode != null);
    final showNotebook = tl.showNotebook && item.notebooks.isNotEmpty;

    // 外层 Expanded 占满左侧剩余宽度让日记本胶囊贴右；内层把时间与天气收进
    // 单条 Text.rich，空间不足时先省略天气、极端窄屏再省略时间，避免
    // Flexible + Spacer 平分空间或极窄宽度下 RenderFlex 溢出。
    final leading = Row(
      children: <Widget>[
        Flexible(
          child: Text.rich(
            TextSpan(
              children: <InlineSpan>[
                TextSpan(
                  text: timeLabel,
                  style: theme.textTheme.labelSmall?.copyWith(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: colorScheme.onSurfaceVariant,
                    fontFeatures: const <FontFeature>[
                      FontFeature.tabularFigures(),
                    ],
                  ),
                ),
                if (hasWeather) ...<InlineSpan>[
                  WidgetSpan(
                    alignment: PlaceholderAlignment.middle,
                    child: Padding(
                      padding: EdgeInsetsDirectional.only(
                        start: 8,
                        end: view.weather != null ? 3 : 0,
                      ),
                      child: QWeatherIcon(
                        iconCode: view.weatherIconCode,
                        weatherText: view.weather,
                        size: 13,
                        fallbackColor: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  if (view.weather != null)
                    TextSpan(
                      text: view.weather!,
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontSize: 11.5,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ],
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        if (diary.isPinned) ...<Widget>[
          const SizedBox(width: 7),
          FaIcon(
            FontAwesomeIcons.thumbtack,
            size: 10.5,
            color: colorScheme.primary,
          ),
        ],
      ],
    );

    if (!showNotebook) {
      return leading;
    }

    // 日记本胶囊内部用 Flexible 省略超长名称，需要有界最大宽度；按可用宽度
    // 收窄上限，避免极窄卡片上把左侧时间与天气挤溢出。
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final maxNotebookWidth = constraints.maxWidth.isFinite
            ? (constraints.maxWidth * 0.45).clamp(0.0, 160.0)
            : 160.0;
        return Row(
          children: <Widget>[
            Expanded(child: leading),
            const SizedBox(width: 8),
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: maxNotebookWidth),
              child: DiaryNotebookChip(
                notebook: item.notebooks.first,
                borderRadius: 8,
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildBodySection({
    required BuildContext context,
    required BuildContext cardCtx,
    required String body,
    required TextStyle? style,
    required bool pangu,
    required DiaryTimelinePostContent content,
  }) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final l10n = context.l10n;
    final locale = Localizations.localeOf(context).toLanguageTag();
    final tl = widget.timelineStyle;

    // 超过 1,500 字的长文始终收起为长文胶囊，不原地展开以免挤占时间流。
    if (content.isLongArticle) {
      final wordsText = NumberFormat.decimalPattern(
        locale,
      ).format(content.wordCount);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          DiaryPanguText(
            body,
            panguSpacing: pangu,
            maxLines: 4,
            overflow: TextOverflow.ellipsis,
            style: style,
          ),
          const SizedBox(height: 8),
          InkWell(
            onTap: () => widget.onTap(cardCtx, widget.row.item),
            borderRadius: BorderRadius.circular(12),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: colorScheme.secondaryContainer.withValues(alpha: 0.65),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 5,
                      vertical: 1,
                    ),
                    decoration: BoxDecoration(
                      color: colorScheme.primary,
                      borderRadius: BorderRadius.circular(5),
                    ),
                    child: Text(
                      l10n.timelineLongArticleBadge,
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        color: colorScheme.onPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      l10n.timelineLongArticleMeta(
                        wordsText,
                        content.readingMinutes,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: colorScheme.onSecondaryContainer,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    l10n.timelineReadFullEntry,
                    style: theme.textTheme.labelSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: colorScheme.primary,
                    ),
                  ),
                  const SizedBox(width: 2),
                  FaIcon(
                    FontAwesomeIcons.angleRight,
                    size: 10,
                    color: colorScheme.primary,
                  ),
                ],
              ),
            ),
          ),
        ],
      );
    }

    final maxLines = tl.lines == DiaryTimelineStyle.allValue ? null : tl.lines;
    if (maxLines == null) {
      return DiaryPanguText(body, panguSpacing: pangu, style: style);
    }

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final painter = TextPainter(
          text: TextSpan(text: body, style: style),
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
          maxLines: maxLines,
        )..layout(maxWidth: constraints.maxWidth);
        final overflows = painter.didExceedMaxLines;
        painter.dispose();

        return AnimatedSize(
          duration: ExpressiveMotion.durationNonZero(
            context,
            ExpressiveMotion.medium,
          ),
          curve: ExpressiveMotion.timelineExpandCurve,
          alignment: Alignment.topCenter,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              DiaryPanguText(
                body,
                panguSpacing: pangu,
                maxLines: _bodyExpanded ? null : maxLines,
                overflow: _bodyExpanded ? null : TextOverflow.ellipsis,
                style: style,
              ),
              if (overflows || _bodyExpanded) ...<Widget>[
                const SizedBox(height: 4),
                InkWell(
                  onTap: tl.expand == TimelineExpandMode.inline
                      ? _toggleBodyExpanded
                      : () => widget.onTap(cardCtx, widget.row.item),
                  borderRadius: BorderRadius.circular(8),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Text(
                          _bodyExpanded
                              ? l10n.timelineCollapseInline
                              : (tl.expand == TimelineExpandMode.inline
                                    ? l10n.timelineExpandInline
                                    : l10n.timelineReadFullEntry),
                          style: theme.textTheme.labelMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: colorScheme.primary,
                          ),
                        ),
                        if (tl.expand == TimelineExpandMode.open &&
                            !_bodyExpanded) ...<Widget>[
                          const SizedBox(width: 3),
                          FaIcon(
                            FontAwesomeIcons.angleRight,
                            size: 11,
                            color: colorScheme.primary,
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _buildTagsRow(BuildContext context, List<Tag> tags, int maxTags) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final shown = tags.take(maxTags).toList(growable: false);
    final rest = tags.length - shown.length;

    return Wrap(
      spacing: 6,
      runSpacing: 5,
      children: <Widget>[
        for (final tag in shown)
          InkWell(
            onTap: widget.onTapTag == null ? null : () => widget.onTapTag!(tag),
            borderRadius: BorderRadius.circular(11),
            child: Container(
              height: 22,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: colorScheme.secondaryContainer.withValues(alpha: 0.65),
                borderRadius: BorderRadius.circular(11),
              ),
              child: Text(
                '#${tag.name}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelSmall?.copyWith(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: colorScheme.onSecondaryContainer,
                ),
              ),
            ),
          ),
        if (rest > 0)
          Container(
            height: 22,
            padding: const EdgeInsets.symmetric(horizontal: 7),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(11),
            ),
            child: Text(
              '+$rest',
              style: theme.textTheme.labelSmall?.copyWith(
                fontSize: 11,
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildFooterRow(
    BuildContext context,
    BuildContext cardCtx,
    DiaryCardViewData view,
    DiaryTimelinePostContent content,
    AppLocalizations l10n,
  ) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final locale = Localizations.localeOf(context).toLanguageTag();
    final tl = widget.timelineStyle;
    final item = widget.row.item;
    final diary = item.diary;

    final backlinkCount = widget.overrideComments == null
        ? widget.backlinkCount
        : 0;

    return Row(
      children: <Widget>[
        Expanded(
          child: Wrap(
            spacing: 10,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              if (tl.showLocation && view.location != null)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    FaIcon(
                      FontAwesomeIcons.locationDot,
                      size: 10.5,
                      color: colorScheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 4),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 140),
                      child: Text(
                        view.location!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelSmall?.copyWith(
                          fontSize: 11.5,
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
              if (tl.showEnergy && view.energyLevel != null)
                EnergyBatteryIndicator(value: view.energyLevel!, iconSize: 12),
              if (tl.showWords && content.wordCount > 0)
                Text(
                  l10n.timelineWordCountChip(
                    NumberFormat.decimalPattern(
                      locale,
                    ).format(content.wordCount),
                  ),
                  style: theme.textTheme.labelSmall?.copyWith(
                    fontSize: 11.5,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              if (tl.showLinks && backlinkCount > 0)
                InkWell(
                  onTap: () => showDiaryBacklinksSheet(
                    context,
                    target: DiaryLinkTarget.diary(diary.diaryId),
                    title: diary.title.trim().isNotEmpty
                        ? diary.title.trim()
                        : l10n.autoT0033,
                    onOpen: (String targetId) => openDiaryLinkTarget(
                      context,
                      ref,
                      DiaryLinkTarget.diary(targetId),
                    ),
                  ),
                  borderRadius: BorderRadius.circular(8),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      FaIcon(
                        FontAwesomeIcons.link,
                        size: 10,
                        color: colorScheme.primary,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        l10n.timelineBacklinksChip(backlinkCount),
                        style: theme.textTheme.labelSmall?.copyWith(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: colorScheme.primary,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        if (widget.commentsEnabled)
          InkWell(
            onTap: widget.isSelectionMode
                ? null
                : () => writeDiaryComment(context, ref, diary: diary),
            borderRadius: BorderRadius.circular(10),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  FaIcon(
                    FontAwesomeIcons.comment,
                    size: 12,
                    color: colorScheme.onSurfaceVariant,
                  ),
                  if (widget.commentCount > 0) ...<Widget>[
                    const SizedBox(width: 4),
                    Text(
                      '${widget.commentCount}',
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontSize: 11.5,
                        color: colorScheme.onSurfaceVariant,
                        fontFeatures: const <FontFeature>[
                          FontFeature.tabularFigures(),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        if (!widget.isSelectionMode && widget.menuActions != null)
          _TimelinePostMoreMenu(diary: item, actions: widget.menuActions!),
      ],
    );
  }
}

class _TimelinePostMoreMenu extends StatelessWidget {
  const _TimelinePostMoreMenu({required this.diary, required this.actions});

  final DiaryWithTags diary;
  final DiaryCardMenuActions actions;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colorScheme = Theme.of(context).colorScheme;
    final entry = diary.diary;

    final items = <Widget>[
      if (actions.onEdit != null)
        ExpressiveMenuItem(
          leadingIcon: const FaIcon(FontAwesomeIcons.pen),
          onPressed: () => actions.onEdit!(diary),
          child: Text(l10n.commonEdit),
        ),
      if (actions.onTogglePin != null)
        ExpressiveMenuItem(
          leadingIcon: const FaIcon(FontAwesomeIcons.thumbtack),
          onPressed: () => actions.onTogglePin!(diary),
          child: Text(
            entry.isPinned ? l10n.diaryUnpinSelected : l10n.diaryPinSelected,
          ),
        ),
      if (actions.onNotebooks != null)
        ExpressiveMenuItem(
          leadingIcon: const FaIcon(FontAwesomeIcons.bookBookmark),
          onPressed: () => actions.onNotebooks!(diary),
          child: Text(
            actions.notebooksMovesDiary
                ? l10n.notebookMoveTo
                : l10n.notebookPickerTitle,
          ),
        ),
      if (actions.onToggleArchive != null)
        ExpressiveMenuItem(
          leadingIcon: const FaIcon(FontAwesomeIcons.boxArchive),
          onPressed: () => actions.onToggleArchive!(diary),
          child: Text(l10n.autoT0140),
        ),
      if (actions.onDelete != null)
        ExpressiveMenuItem(
          leadingIcon: FaIcon(
            FontAwesomeIcons.trashCan,
            color: colorScheme.error,
          ),
          destructive: true,
          onPressed: () => actions.onDelete!(diary),
          child: Text(l10n.commonDelete),
        ),
    ];
    if (items.isEmpty) return const SizedBox.shrink();

    return ExpressiveMenuButton(
      tooltip: l10n.notebookSelectionMore,
      icon: FaIcon(
        FontAwesomeIcons.ellipsisVertical,
        size: 13,
        color: colorScheme.onSurfaceVariant,
      ),
      items: items,
    );
  }
}

/// 格式化时间线条目的时间戳（支持 21:40 / 3 小时前 / 晚上，无日期锚时并入日期）。
String formatTimelinePostTime(
  AppLocalizations l10n,
  String locale,
  DateTime timestamp,
  DateTime now,
  TimelineTimeFormat fmt, {
  bool includeDate = false,
}) {
  final timePart = switch (fmt) {
    TimelineTimeFormat.clock => DateFormat.Hm(locale).format(timestamp),
    TimelineTimeFormat.relative => _formatRelativeTime(
      l10n,
      locale,
      timestamp,
      now,
    ),
    TimelineTimeFormat.period => _formatDayPeriod(l10n, timestamp.hour),
  };
  if (!includeDate) return timePart;
  final datePart = DateFormat.MMMd(locale).format(timestamp);
  return '$datePart · $timePart';
}

String _formatRelativeTime(
  AppLocalizations l10n,
  String locale,
  DateTime timestamp,
  DateTime now,
) {
  return RelativeTimeFormatter.formatUpdatedAt(
    updatedAt: timestamp,
    now: now.toLocal(),
    l10n: l10n,
  );
}

String _formatDayPeriod(AppLocalizations l10n, int hour) {
  if (hour >= 5 && hour < 8) return l10n.timelinePeriodDawn;
  if (hour >= 8 && hour < 12) return l10n.timelinePeriodMorning;
  if (hour >= 12 && hour < 14) return l10n.timelinePeriodNoon;
  if (hour >= 14 && hour < 17) return l10n.timelinePeriodAfternoon;
  if (hour >= 17 && hour < 20) return l10n.timelinePeriodEvening;
  if (hour >= 20 && hour < 23) return l10n.timelinePeriodNight;
  return l10n.timelinePeriodLateNight;
}
