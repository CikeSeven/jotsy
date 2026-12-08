import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../../../app/theme/app_spacing.dart';
import '../../../../app/theme/expressive_motion.dart';
import '../../../../core/database/app_database.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../app_surface/widgets/app_card_surface.dart';
import '../../../app_surface/widgets/app_glass_field.dart';
import '../../../widgets/app_modal/app_modal_bottom_sheet.dart';
import '../../../widgets/day_boundary_scope.dart';
import '../../viewmodels/diary_comment_timeline.dart';

/// 重叠引用选择面板的返回动作：跳到某条评论，或为这段文字追加一条新评论。
@immutable
sealed class DiaryQuotePickerResult {
  const DiaryQuotePickerResult();
}

@immutable
class DiaryQuotePickerJump extends DiaryQuotePickerResult {
  const DiaryQuotePickerJump(this.commentId);

  final String commentId;
}

@immutable
class DiaryQuotePickerAdd extends DiaryQuotePickerResult {
  const DiaryQuotePickerAdd(this.quote);

  final DiaryCommentQuote quote;
}

/// 当正文同一处叠加了多条引用评论时弹出的选择面板，预览各条评论并点按直达。
Future<DiaryQuotePickerResult?> showDiaryQuotePickerSheet(
  BuildContext context, {
  required DateTime diaryCreatedAt,
  required List<DiaryCommentRow> comments,
  bool allowAdd = true,
}) {
  return showAppModalBottomSheet<DiaryQuotePickerResult>(
    context: context,
    useSafeArea: true,
    showDragHandle: true,
    isScrollControlled: true,
    constraints: const BoxConstraints(maxWidth: 560),
    sheetAnimationStyle: ExpressiveMotion.reduceMotion(context)
        ? AnimationStyle.noAnimation
        : null,
    builder: (BuildContext sheetContext) => _DiaryQuotePickerSheet(
      diaryCreatedAt: diaryCreatedAt,
      comments: comments,
      allowAdd: allowAdd,
    ),
  );
}

class _DiaryQuotePickerSheet extends StatelessWidget {
  const _DiaryQuotePickerSheet({
    required this.diaryCreatedAt,
    required this.comments,
    required this.allowAdd,
  });

  final DateTime diaryCreatedAt;
  final List<DiaryCommentRow> comments;
  final bool allowAdd;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    final quotes = <DiaryCommentQuote>[
      for (final c in comments)
        if (c.parsedQuote case final q?) q,
    ];
    final sharedExcerpt = quotes.isEmpty ? '' : quotes.first.singleLineExcerpt;
    final hasDistinctQuotes =
        quotes.length > 1 &&
        quotes.any((q) => q.singleLineExcerpt != sharedExcerpt);
    final primaryQuote = quotes.isEmpty ? null : quotes.first;

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.xl,
          AppSpacing.xs,
          AppSpacing.xl,
          AppSpacing.l,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: scheme.primaryContainer,
                    shape: BoxShape.circle,
                  ),
                  child: Center(
                    child: FaIcon(
                      FontAwesomeIcons.quoteLeft,
                      size: 14,
                      color: scheme.onPrimaryContainer,
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.m),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        l10n.diaryQuotePickerTitle(comments.length),
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (sharedExcerpt.isNotEmpty && !hasDistinctQuotes)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(
                            sharedExcerpt,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.m),
            Flexible(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 360),
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: comments.length,
                  separatorBuilder: (_, _) =>
                      const SizedBox(height: AppSpacing.s),
                  itemBuilder: (BuildContext context, int index) {
                    final comment = comments[index];
                    return _QuotePickerTile(
                      comment: comment,
                      diaryCreatedAt: diaryCreatedAt,
                      showQuoteExcerpt: hasDistinctQuotes,
                      onTap: () => Navigator.of(
                        context,
                      ).pop(DiaryQuotePickerJump(comment.commentId)),
                    );
                  },
                ),
              ),
            ),
            if (allowAdd && primaryQuote != null) ...<Widget>[
              const SizedBox(height: AppSpacing.m),
              FilledButton.tonalIcon(
                style: AppGlassField.tonalButtonStyle(context),
                onPressed: () => Navigator.of(
                  context,
                ).pop(DiaryQuotePickerAdd(primaryQuote)),
                icon: const FaIcon(FontAwesomeIcons.plus, size: 14),
                label: Text(l10n.diaryQuotePickerAdd),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _QuotePickerTile extends StatelessWidget {
  const _QuotePickerTile({
    required this.comment,
    required this.diaryCreatedAt,
    required this.showQuoteExcerpt,
    required this.onTap,
  });

  final DiaryCommentRow comment;
  final DateTime diaryCreatedAt;
  final bool showQuoteExcerpt;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final mood = comment.mood?.trim();
    final images = comment.imagePaths;
    final quote = comment.parsedQuote;
    final bodyText = comment.content.replaceAll(RegExp(r'\s+'), ' ').trim();
    final meta = <String>[
      diaryCommentRelativeLabel(l10n, diaryCreatedAt, comment.createdAt),
      l10n.formatPreciseDateTime(
        comment.createdAt,
        DateTime.now(),
        boundary: DiaryDayBoundaryScope.of(context),
      ),
    ].join(' · ');

    return AppCardSurface(
      color: scheme.surfaceContainerLow,
      shadow: false,
      borderRadius: const BorderRadius.all(Radius.circular(16)),
      border: BorderSide(
        color: scheme.outlineVariant.withValues(alpha: dark ? 0.24 : 0.36),
        width: 0.8,
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: <Widget>[
                SizedBox(
                  width: 24,
                  child: Center(
                    child: mood != null && mood.isNotEmpty
                        ? Text(
                            mood,
                            style: const TextStyle(fontSize: 16, height: 1),
                          )
                        : Container(
                            width: 8,
                            height: 8,
                            decoration: BoxDecoration(
                              color: scheme.primary,
                              shape: BoxShape.circle,
                            ),
                          ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        meta,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      if (showQuoteExcerpt && quote != null) ...<Widget>[
                        const SizedBox(height: 4),
                        Row(
                          children: <Widget>[
                            Container(
                              width: 2.5,
                              height: 12,
                              decoration: BoxDecoration(
                                color: scheme.primary.withValues(alpha: 0.72),
                                borderRadius: BorderRadius.circular(2),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                quote.singleLineExcerpt,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                      const SizedBox(height: 4),
                      Text(
                        bodyText.isNotEmpty
                            ? bodyText
                            : l10n.diaryCommentImageCount(images.length),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: bodyText.isNotEmpty
                              ? scheme.onSurface
                              : scheme.onSurfaceVariant,
                          height: 1.42,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                FaIcon(
                  FontAwesomeIcons.angleRight,
                  size: 13,
                  color: scheme.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
