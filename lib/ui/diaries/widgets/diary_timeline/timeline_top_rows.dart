import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:intl/intl.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../../../core/database/app_database.dart';
import '../../../app_surface/widgets/app_card_surface.dart';
import '../../../widgets/day_boundary_scope.dart';
import '../../../widgets/desktop_horizontal_scroll.dart';
import '../../../widgets/glass/glass_reveal.dart';
import '../../models/diary_card_style/diary_card_style.dart';
import '../../viewmodels/diary_card_view_data.dart';
import '../../viewmodels/diary_draft_list_item.dart';
import '../../viewmodels/diary_timeline_stats.dart';
import '../diary_card/diary_card_cover.dart';
import 'timeline_rail.dart';

/// 顶部置顶日记横向条（置顶日记留在原时间位不插队，同时在此快捷直达）。
class TimelinePinnedStrip extends StatelessWidget {
  const TimelinePinnedStrip({
    super.key,
    required this.diaries,
    required this.onOpenDiary,
  });

  final List<DiaryWithTags> diaries;
  final ValueChanged<DiaryWithTags> onOpenDiary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final l10n = context.l10n;
    final locale = Localizations.localeOf(context).toLanguageTag();
    final boundary = DiaryDayBoundaryScope.of(context);

    return Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          GlassRevealContent(
            child: Padding(
              padding: const EdgeInsets.only(left: 4, bottom: 6),
              child: Row(
                children: <Widget>[
                  FaIcon(
                    FontAwesomeIcons.thumbtack,
                    size: 11,
                    color: colorScheme.primary,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    l10n.timelinePinnedHeader(diaries.length),
                    style: theme.textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
          SizedBox(
            height: 68,
            child: DesktopHorizontalScroll(
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: diaries.length,
                separatorBuilder: (BuildContext _, int _) =>
                    const SizedBox(width: 8),
                itemBuilder: (BuildContext context, int index) {
                  final item = diaries[index];
                  final view = DiaryCardViewData.of(item.diary);
                  final title = item.diary.title.trim().isNotEmpty
                      ? item.diary.title.trim()
                      : (view.leadingLine?.line ?? l10n.autoT0033);
                  final dateText = DateFormat.MMMd(
                    locale,
                  ).format(boundary.dayOf(item.diary.createdAt));

                  return SizedBox(
                    width: 172,
                    child: AppCardSurface(
                      borderRadius: const BorderRadius.all(Radius.circular(16)),
                      shadow: false,
                      child: InkWell(
                        onTap: () => onOpenDiary(item),
                        borderRadius: BorderRadius.circular(16),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 9,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: <Widget>[
                              Row(
                                children: <Widget>[
                                  FaIcon(
                                    FontAwesomeIcons.thumbtack,
                                    size: 10,
                                    color: colorScheme.primary,
                                  ),
                                  const SizedBox(width: 5),
                                  Text(
                                    dateText,
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      fontSize: 11,
                                      color: colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.titleSmall?.copyWith(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                  color: colorScheme.onSurface,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// “此刻”快速新建入口 + 有草稿时的“继续写”胶囊。
class TimelineComposerRowWidget extends StatelessWidget {
  const TimelineComposerRowWidget({
    super.key,
    required this.railStyle,
    required this.todayRail,
    this.connectTop = false,
    required this.connectBottom,
    this.latestDraft,
    required this.onCreateDiary,
    this.onCreatePhotoDiary,
    this.onCreateVoiceDiary,
    this.onResumeDraft,
  });

  final TimelineRailStyle railStyle;
  final bool todayRail;
  final bool connectTop;
  final bool connectBottom;
  final DiaryDraftListItem? latestDraft;
  final VoidCallback onCreateDiary;
  final VoidCallback? onCreatePhotoDiary;
  final VoidCallback? onCreateVoiceDiary;
  final ValueChanged<DiaryDraftListItem>? onResumeDraft;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final l10n = context.l10n;
    final boundary = DiaryDayBoundaryScope.of(context);

    return TimelineRailRow(
      railStyle: railStyle,
      isTodayRail: todayRail,
      connectTop: connectTop,
      connectBottom: connectBottom,
      nodeTopOffset: 11,
      nodeExtent: 26,
      bottomGap: 10,
      node: TimelineDashedCircleNode(
        diameter: 26,
        borderColor: colorScheme.primary.withValues(alpha: 0.6),
        fillColor: colorScheme.primaryContainer.withValues(alpha: 0.45),
        child: FaIcon(
          FontAwesomeIcons.plus,
          size: 11,
          color: colorScheme.primary,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          AppCardSurface(
            borderRadius: const BorderRadius.all(Radius.circular(24)),
            shadow: false,
            child: InkWell(
              onTap: onCreateDiary,
              borderRadius: BorderRadius.circular(24),
              child: SizedBox(
                height: 48,
                child: Padding(
                  padding: const EdgeInsets.only(left: 16, right: 6),
                  child: Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          l10n.timelineComposerPrompt,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                      if (onCreatePhotoDiary != null)
                        IconButton(
                          tooltip: l10n.timelineComposerPhotoTooltip,
                          onPressed: onCreatePhotoDiary,
                          visualDensity: VisualDensity.compact,
                          icon: FaIcon(
                            FontAwesomeIcons.camera,
                            size: 15,
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      if (onCreateVoiceDiary != null)
                        IconButton(
                          tooltip: l10n.timelineComposerVoiceTooltip,
                          onPressed: onCreateVoiceDiary,
                          visualDensity: VisualDensity.compact,
                          icon: FaIcon(
                            FontAwesomeIcons.microphone,
                            size: 15,
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (latestDraft case final draft?) ...<Widget>[
            const SizedBox(height: 6),
            GlassRevealContent(
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: InkWell(
                  onTap: onResumeDraft == null
                      ? null
                      : () => onResumeDraft!(draft),
                  borderRadius: BorderRadius.circular(14),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: colorScheme.secondaryContainer.withValues(
                        alpha: 0.72,
                      ),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        FaIcon(
                          FontAwesomeIcons.filePen,
                          size: 11,
                          color: colorScheme.onSecondaryContainer,
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            draft.displayTitle?.isNotEmpty == true
                                ? l10n.timelineDraftResumeTitle(
                                    draft.displayTitle!,
                                  )
                                : l10n.timelineDraftResumeUntitled,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                              color: colorScheme.onSecondaryContainer,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          l10n.timelineDraftUpdatedMeta(
                            l10n.formatClockTime(
                              draft.updatedAt,
                              boundary: boundary,
                            ),
                          ),
                          style: theme.textTheme.labelSmall?.copyWith(
                            fontSize: 11,
                            color: colorScheme.onSecondaryContainer.withValues(
                              alpha: 0.78,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// “那年今日 / 那年这周”横向回忆卡片条。
class TimelineOtdStrip extends StatelessWidget {
  const TimelineOtdStrip({
    super.key,
    required this.railStyle,
    required this.todayRail,
    required this.items,
    required this.range,
    this.connectTop = true,
    this.connectBottom = true,
    required this.onOpenDiaryId,
    required this.onDismissToday,
  });

  final TimelineRailStyle railStyle;
  final bool todayRail;
  final List<TimelineOtdItem> items;
  final TimelineOtdRange range;
  final bool connectTop;
  final bool connectBottom;
  final ValueChanged<String> onOpenDiaryId;
  final VoidCallback onDismissToday;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final l10n = context.l10n;
    final heading = range == TimelineOtdRange.week
        ? l10n.timelineOnThisWeekTitle
        : l10n.timelineOnThisDayTitle;

    return TimelineRailRow(
      railStyle: railStyle,
      isTodayRail: todayRail,
      connectTop: connectTop,
      connectBottom: connectBottom,
      nodeTopOffset: 4,
      nodeExtent: 26,
      bottomGap: 12,
      node: Container(
        width: 26,
        height: 26,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: colorScheme.tertiaryContainer,
        ),
        child: FaIcon(
          FontAwesomeIcons.clockRotateLeft,
          size: 11,
          color: colorScheme.onTertiaryContainer,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          GlassRevealContent(
            child: Row(
              children: <Widget>[
                Text(
                  heading,
                  style: theme.textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: colorScheme.onSurface,
                  ),
                ),
                const Spacer(),
                Tooltip(
                  message: l10n.timelineOtdDismissToday,
                  child: InkWell(
                    onTap: onDismissToday,
                    borderRadius: BorderRadius.circular(12),
                    child: Padding(
                      padding: const EdgeInsets.all(4),
                      child: FaIcon(
                        FontAwesomeIcons.xmark,
                        size: 12,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          SizedBox(
            height: 76,
            child: DesktopHorizontalScroll(
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: items.length,
                separatorBuilder: (BuildContext _, int _) =>
                    const SizedBox(width: 8),
                itemBuilder: (BuildContext context, int index) {
                  final item = items[index];
                  final title = item.title.isNotEmpty
                      ? item.title
                      : (item.preview.isNotEmpty
                            ? item.preview
                            : l10n.autoT0033);
                  return SizedBox(
                    width: 196,
                    child: AppCardSurface(
                      borderRadius: const BorderRadius.all(Radius.circular(16)),
                      shadow: false,
                      child: InkWell(
                        onTap: () => onOpenDiaryId(item.diaryId),
                        borderRadius: BorderRadius.circular(16),
                        child: Padding(
                          padding: const EdgeInsets.all(10),
                          child: Row(
                            children: <Widget>[
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: <Widget>[
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 6,
                                        vertical: 1.5,
                                      ),
                                      decoration: BoxDecoration(
                                        color: colorScheme.tertiaryContainer,
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: Text(
                                        l10n.timelineOtdYearsAgo(item.yearsAgo),
                                        style: theme.textTheme.labelSmall
                                            ?.copyWith(
                                              fontSize: 10.5,
                                              fontWeight: FontWeight.w700,
                                              color: colorScheme
                                                  .onTertiaryContainer,
                                            ),
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      title,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.textTheme.bodySmall
                                          ?.copyWith(
                                            fontSize: 12.5,
                                            height: 1.3,
                                            fontWeight: FontWeight.w600,
                                            color: colorScheme.onSurface,
                                          ),
                                    ),
                                  ],
                                ),
                              ),
                              if (item.cover != null) ...<Widget>[
                                const SizedBox(width: 8),
                                DiaryCardCoverImage(
                                  source: item.cover!,
                                  width: 52,
                                  height: 52,
                                  radius: 10,
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}
