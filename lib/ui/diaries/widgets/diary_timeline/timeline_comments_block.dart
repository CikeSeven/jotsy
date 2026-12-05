import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:intl/intl.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../../../app/theme/expressive_motion.dart';
import '../../../../core/database/app_database.dart';
import '../../../widgets/image_viewer_page.dart';
import '../../models/diary_card_style/diary_card_style.dart';
import '../../models/diary_mood_palette.dart';
import '../../providers/diary_comments_provider.dart';
import '../../viewmodels/diary_comment_timeline.dart';
import '../diary_card/diary_card_cover.dart';

/// 供样式编辑器预览或真实数据共用的轻量留言项。
@immutable
class TimelineCommentPreviewData {
  const TimelineCommentPreviewData({
    required this.content,
    required this.createdAt,
    this.mood,
    this.imagePaths = const <String>[],
    this.quoteText,
  });

  factory TimelineCommentPreviewData.fromRow(DiaryCommentRow row) {
    return TimelineCommentPreviewData(
      content: row.content,
      createdAt: row.createdAt,
      mood: row.mood,
      imagePaths: row.imagePaths,
      quoteText: row.parsedQuote?.text,
    );
  }

  final String content;
  final DateTime createdAt;
  final String? mood;
  final List<String> imagePaths;
  final String? quoteText;
}

/// 按时间线留言样式截取与排序留言列表（纯函数，供渲染与单测共用）。
List<T> selectTimelineComments<T>({
  required List<T> allAsc,
  required int count,
  required TimelineCommentPick pick,
  required TimelineCommentOrder order,
  required bool expandedAll,
}) {
  if (allAsc.isEmpty) return const [];
  if (expandedAll) {
    return order == TimelineCommentOrder.desc
        ? allAsc.reversed.toList(growable: false)
        : List<T>.of(allAsc, growable: false);
  }
  final n = count == DiaryTimelineStyle.allValue
      ? allAsc.length
      : math.min(count, allAsc.length);
  if (n <= 0) return const [];
  late final List<T> picked;
  switch (pick) {
    case TimelineCommentPick.earliest:
      picked = allAsc.sublist(0, n);
    case TimelineCommentPick.ends:
      picked = n == 1
          ? <T>[allAsc.first]
          : <T>[allAsc.first, ...allAsc.sublist(allAsc.length - (n - 1))];
    case TimelineCommentPick.latest:
      picked = allAsc.sublist(allAsc.length - n);
  }
  return order == TimelineCommentOrder.desc
      ? picked.reversed.toList(growable: false)
      : picked;
}

/// 时间线卡片底部的内联留言区。
///
/// 只在留言功能开启且 `style.commentCount != 0` 时订阅 `diaryCommentsProvider`；
/// 支持摘录块 / 小时间线 / 对话气泡三种样式，以及就地展开其余或跳至全部留言。
class TimelineCommentsBlock extends ConsumerStatefulWidget {
  const TimelineCommentsBlock({
    super.key,
    required this.diaryId,
    required this.diaryCreatedAt,
    required this.style,
    required this.moodPalette,
    required this.onOpenAllComments,
    this.overrideComments,
  });

  final String diaryId;
  final DateTime diaryCreatedAt;
  final DiaryTimelineStyle style;
  final DiaryMoodPalette moodPalette;
  final VoidCallback onOpenAllComments;

  /// 设置页实时预览传入的示例留言；不为 null 时不订阅数据库。
  final List<TimelineCommentPreviewData>? overrideComments;

  @override
  ConsumerState<TimelineCommentsBlock> createState() =>
      _TimelineCommentsBlockState();
}

class _TimelineCommentsBlockState extends ConsumerState<TimelineCommentsBlock> {
  bool _expandedAll = false;

  @override
  Widget build(BuildContext context) {
    final style = widget.style;
    if (style.commentCount == 0) return const SizedBox.shrink();

    final List<TimelineCommentPreviewData> allComments;
    if (widget.overrideComments case final sample?) {
      allComments = sample;
    } else {
      final enabled = ref.watch(diaryCommentsEnabledProvider);
      if (!enabled) return const SizedBox.shrink();
      final rows = ref.watch(diaryCommentsProvider(widget.diaryId)).value;
      if (rows == null || rows.isEmpty) return const SizedBox.shrink();
      allComments = <TimelineCommentPreviewData>[
        for (final row in rows) TimelineCommentPreviewData.fromRow(row),
      ];
    }

    if (allComments.isEmpty) return const SizedBox.shrink();

    final shown = selectTimelineComments(
      allAsc: allComments,
      count: style.commentCount,
      pick: style.commentPick,
      order: style.commentOrder,
      expandedAll: _expandedAll,
    );
    if (shown.isEmpty) return const SizedBox.shrink();

    final hiddenCount = allComments.length - shown.length;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final l10n = context.l10n;

    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: AnimatedSize(
        duration: ExpressiveMotion.durationNonZero(
          context,
          ExpressiveMotion.medium,
        ),
        curve: ExpressiveMotion.timelineExpandCurve,
        alignment: Alignment.topCenter,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            switch (style.commentStyle) {
              TimelineCommentStyle.block => _buildExcerptBlock(context, shown),
              TimelineCommentStyle.thread => _buildThreadList(context, shown),
              TimelineCommentStyle.bubble => _buildBubbleList(context, shown),
            },
            if (hiddenCount > 0 || _expandedAll) ...<Widget>[
              const SizedBox(height: 6),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: InkWell(
                  onTap: () {
                    if (_expandedAll) {
                      setState(() => _expandedAll = false);
                    } else if (style.commentMore ==
                        TimelineCommentMore.expand) {
                      setState(() => _expandedAll = true);
                    } else {
                      widget.onOpenAllComments();
                    }
                  },
                  borderRadius: BorderRadius.circular(8),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 2,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Text(
                          _expandedAll
                              ? l10n.timelineCommentsCollapse
                              : (style.commentMore == TimelineCommentMore.expand
                                    ? l10n.timelineCommentsExpandMore(
                                        hiddenCount,
                                      )
                                    : l10n.timelineCommentsViewAll(
                                        allComments.length,
                                      )),
                          style: theme.textTheme.labelMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                            color: colorScheme.primary,
                          ),
                        ),
                        if (!_expandedAll &&
                            style.commentMore ==
                                TimelineCommentMore.link) ...<Widget>[
                          const SizedBox(width: 4),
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
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildExcerptBlock(
    BuildContext context,
    List<TimelineCommentPreviewData> items,
  ) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.fromLTRB(11, 8, 10, 8),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
        border: Border(
          left: BorderSide(
            color: colorScheme.primary.withValues(alpha: 0.45),
            width: 3,
          ),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          for (var i = 0; i < items.length; i += 1) ...<Widget>[
            if (i > 0)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Divider(
                  height: 1,
                  color: colorScheme.outlineVariant.withValues(alpha: 0.5),
                ),
              ),
            _CommentBodyContent(
              comment: items[i],
              diaryCreatedAt: widget.diaryCreatedAt,
              style: widget.style,
              moodPalette: widget.moodPalette,
              interactiveImages: widget.overrideComments == null,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildThreadList(
    BuildContext context,
    List<TimelineCommentPreviewData> items,
  ) {
    final colorScheme = Theme.of(context).colorScheme;
    final brightness = colorScheme.brightness;
    return Column(
      children: <Widget>[
        for (var i = 0; i < items.length; i += 1)
          Stack(
            children: <Widget>[
              Padding(
                padding: EdgeInsetsDirectional.only(
                  start: 22,
                  bottom: i < items.length - 1 ? 8 : 0,
                ),
                child: _CommentBodyContent(
                  comment: items[i],
                  diaryCreatedAt: widget.diaryCreatedAt,
                  style: widget.style,
                  moodPalette: widget.moodPalette,
                  interactiveImages: widget.overrideComments == null,
                ),
              ),
              PositionedDirectional(
                start: 0,
                top: 0,
                bottom: 0,
                width: 16,
                child: Column(
                  children: <Widget>[
                    const SizedBox(height: 5),
                    Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: widget.style.commentMood
                            ? (widget.moodPalette.accentOf(
                                    items[i].mood,
                                    brightness,
                                  ) ??
                                  colorScheme.outline)
                            : colorScheme.outline,
                      ),
                    ),
                    if (i < items.length - 1)
                      Expanded(
                        child: Container(
                          width: 1.5,
                          margin: const EdgeInsets.symmetric(vertical: 3),
                          color: colorScheme.outlineVariant,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
      ],
    );
  }

  Widget _buildBubbleList(
    BuildContext context,
    List<TimelineCommentPreviewData> items,
  ) {
    final colorScheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        for (var i = 0; i < items.length; i += 1) ...<Widget>[
          if (i > 0) const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.fromLTRB(11, 8, 11, 8),
            decoration: BoxDecoration(
              color: colorScheme.surfaceContainerHigh.withValues(alpha: 0.7),
              borderRadius: const BorderRadiusDirectional.only(
                topStart: Radius.circular(4),
                topEnd: Radius.circular(14),
                bottomStart: Radius.circular(14),
                bottomEnd: Radius.circular(14),
              ),
            ),
            child: _CommentBodyContent(
              comment: items[i],
              diaryCreatedAt: widget.diaryCreatedAt,
              style: widget.style,
              moodPalette: widget.moodPalette,
              interactiveImages: widget.overrideComments == null,
            ),
          ),
        ],
      ],
    );
  }
}

class _CommentBodyContent extends StatelessWidget {
  const _CommentBodyContent({
    required this.comment,
    required this.diaryCreatedAt,
    required this.style,
    required this.moodPalette,
    required this.interactiveImages,
  });

  final TimelineCommentPreviewData comment;
  final DateTime diaryCreatedAt;
  final DiaryTimelineStyle style;
  final DiaryMoodPalette moodPalette;
  final bool interactiveImages;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final l10n = context.l10n;
    final locale = Localizations.localeOf(context).toLanguageTag();

    final timeLabel = style.commentTime == TimelineCommentTime.date
        ? DateFormat.MMMd(locale).format(comment.createdAt.toLocal())
        : diaryCommentRelativeLabel(l10n, diaryCreatedAt, comment.createdAt);
    final mood = style.commentMood ? comment.mood?.trim() : null;
    final moodColor = mood != null && mood.isNotEmpty
        ? moodPalette.accentOf(mood, colorScheme.brightness)
        : null;
    final maxLines = style.commentLines == DiaryTimelineStyle.allValue
        ? null
        : style.commentLines;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            if (mood != null && mood.isNotEmpty) ...<Widget>[
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                decoration: BoxDecoration(
                  color: (moodColor ?? colorScheme.primary).withValues(
                    alpha: 0.16,
                  ),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  mood,
                  style: theme.textTheme.labelSmall?.copyWith(fontSize: 11),
                ),
              ),
              const SizedBox(width: 6),
            ],
            Expanded(
              child: Text(
                timeLabel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelSmall?.copyWith(
                  fontSize: 11,
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
        if (style.commentQuote &&
            comment.quoteText != null &&
            comment.quoteText!.trim().isNotEmpty) ...<Widget>[
          const SizedBox(height: 4),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
            decoration: BoxDecoration(
              color: colorScheme.surfaceContainerHighest.withValues(
                alpha: 0.65,
              ),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              l10n.timelineCommentQuotePrefix(comment.quoteText!.trim()),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelSmall?.copyWith(
                fontSize: 11,
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
        if (comment.content.trim().isNotEmpty) ...<Widget>[
          const SizedBox(height: 3),
          Text(
            comment.content.trim(),
            maxLines: maxLines,
            overflow: maxLines == null ? null : TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(
              fontSize: 13,
              height: 1.45,
              color: colorScheme.onSurface,
            ),
          ),
        ],
        if (style.commentImages && comment.imagePaths.isNotEmpty) ...<Widget>[
          const SizedBox(height: 6),
          Wrap(
            spacing: 5,
            runSpacing: 5,
            children: <Widget>[
              for (
                var i = 0;
                i < math.min(4, comment.imagePaths.length);
                i += 1
              )
                GestureDetector(
                  onTap: interactiveImages
                      ? () => openImageViewer(
                          context,
                          items: <ImageViewerItem>[
                            for (final p in comment.imagePaths)
                              ImageViewerItem(source: p),
                          ],
                          initialIndex: i,
                        )
                      : null,
                  child: DiaryCardCoverImage(
                    source: comment.imagePaths[i],
                    width: 44,
                    height: 44,
                    radius: 8,
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }
}
