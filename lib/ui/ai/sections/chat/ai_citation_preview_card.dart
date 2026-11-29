// 正文引用内联预览卡（见设计稿 07）：
//
// 点击回答正文里的 `[1]` / `[2]` 引用胶囊后，在回答下方原位平滑展开此卡，
// 懒加载对应日记的标题、日期、心情色点与三行正文摘录；支持一键“复制引文”
// 或直接“打开日记 →”。关闭后自动释放对日记流的订阅（`autoDispose`）。

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:intl/intl.dart';

import '../../../../app/theme/expressive_motion.dart';
import '../../../../core/database/content_codec.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../app_surface/widgets/app_glass_field.dart';
import '../../../diaries/models/diary_context_info.dart';
import '../../../diaries/models/time_capsule.dart';
import '../../../diaries/providers/diary_link_providers.dart';
import '../../../diaries/providers/diary_mood_palette_provider.dart';
import '../../../home/widgets/home_hint_visibility_scope.dart';
import '../../providers/ai_records_providers.dart';
import '../../viewmodels/ai_task_prompts.dart';

class AiCitationPreviewCard extends ConsumerWidget {
  const AiCitationPreviewCard({
    super.key,
    required this.citation,
    required this.onOpenDiary,
    required this.onClose,
  });

  final AiCitation citation;
  final VoidCallback onOpenDiary;
  final VoidCallback onClose;

  Future<void> _copyQuote(
    BuildContext context,
    String title,
    String excerpt,
  ) async {
    final quote = excerpt.isEmpty ? title : '$title\n$excerpt';
    await Clipboard.setData(ClipboardData(text: quote));
    if (!context.mounted) return;
    unawaited(
      HomeHintVisibilityScope.showTrackedSnackBar(
        context: context,
        snackBar: SnackBar(
          persist: false,
          content: Text(context.l10n.aiPanelCopied),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final glass = AppGlassField.of(context);
    final isLight = theme.brightness == Brightness.light;
    final asyncDiary = ref.watch(diaryLinkDiaryProvider(citation.diaryId));
    final asyncPrivateIds = ref.watch(aiPrivateDiaryIdsProvider);
    final moodPalette = ref.watch(diaryMoodPaletteProvider);
    final diary = asyncDiary.value?.diary;
    // `diaryLinkDiaryProvider` 底层排除了私密日记（返回 null），因此必须结合
    // `aiPrivateDiaryIdsProvider` 区分“私密日记”与“不存在/已删除”，且在私密集合
    // 尚未就绪时不提前判为缺失。
    final isPrivate =
        diary == null &&
        (asyncPrivateIds.value?.contains(citation.diaryId) ?? false);
    final checkingPrivate =
        diary == null && asyncDiary.hasValue && asyncPrivateIds.isLoading;
    final missing =
        asyncDiary.hasValue && diary == null && !isPrivate && !checkingPrivate;
    final isLoading = asyncDiary.isLoading || checkingPrivate;

    final now = DateTime.now();
    final isSealed =
        diary != null &&
        TimeCapsuleState.fromFields(
          lockedAt: diary.capsuleLockedAt,
          unlockAt: diary.capsuleUnlockAt,
          now: now,
        ).isLocked;

    final rawTitle = isPrivate
        ? l10n.diaryLinkCardPrivate
        : (diary?.title.trim().isNotEmpty == true
              ? diary!.title.trim()
              : citation.title.trim());
    final date = diary?.createdAt ?? citation.date;
    final dateText = DateFormat.yMMMd(l10n.localeName).format(date);
    final title = rawTitle.isNotEmpty ? rawTitle : dateText;

    final moodEmoji = diary == null || isSealed
        ? ''
        : (DiaryContextInfo.parse(diary.metadata).moodEmoji?.trim() ?? '');
    final moodColor = moodEmoji.isEmpty
        ? null
        : moodPalette.accentOf(moodEmoji, theme.brightness);

    final rawBody = diary == null || isSealed
        ? ''
        : (diary.contentText.trim().isNotEmpty
              ? diary.contentText
              : diaryContentToPlainText(diary.content));
    final excerpt = rawBody.replaceAll(RegExp(r'\s+'), ' ').trim();
    // 按字素簇截断，避免落在 Emoji UTF-16 代理对中间切出乱码。
    final excerptChars = excerpt.characters;
    final shortExcerpt = excerptChars.length > 180
        ? '${excerptChars.take(180)}…'
        : excerpt;

    final bodyText = missing
        ? l10n.aiChatCitationMissing
        : isPrivate
        ? l10n.diaryLinkCardPrivate
        : isSealed
        ? l10n.diaryLinkCardSealed(
            DateFormat.yMMMd(l10n.localeName).format(diary.capsuleUnlockAt!),
          )
        : isLoading && shortExcerpt.isEmpty
        ? l10n.aiChatCitationLoading
        : shortExcerpt;
    final canCopyQuote =
        !missing && !isPrivate && !isSealed && shortExcerpt.isNotEmpty;

    final refNum = citation.ref.startsWith('D')
        ? citation.ref.substring(1)
        : citation.ref;
    final fill =
        glass?.fill ??
        (isLight ? colors.surfaceContainerLowest : colors.surfaceContainerHigh);

    return Material(
      color: fill,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side:
            glass?.border ??
            BorderSide(
              color: colors.outlineVariant.withValues(alpha: 0.55),
              width: 0.9,
            ),
      ),
      elevation: glass != null || !isLight ? 0 : 1,
      shadowColor: colors.shadow.withValues(alpha: 0.14),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 8, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Row(
              children: <Widget>[
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: colors.primary,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    refNum,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: colors.onPrimary,
                      fontWeight: FontWeight.w700,
                      fontSize: 11,
                    ),
                  ),
                ),
                if (dateText.isNotEmpty) ...<Widget>[
                  const SizedBox(width: 8),
                  Text(
                    dateText,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: colors.onSurfaceVariant,
                      fontSize: 12.5,
                    ),
                  ),
                ],
                if (isPrivate) ...<Widget>[
                  const SizedBox(width: 8),
                  FaIcon(
                    FontAwesomeIcons.lock,
                    size: 11,
                    color: colors.onSurfaceVariant,
                  ),
                ] else if (isSealed) ...<Widget>[
                  const SizedBox(width: 8),
                  FaIcon(
                    FontAwesomeIcons.hourglassHalf,
                    size: 11,
                    color: colors.onSurfaceVariant,
                  ),
                ] else if (moodEmoji.isNotEmpty) ...<Widget>[
                  const SizedBox(width: 8),
                  if (moodColor != null) ...<Widget>[
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: moodColor,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 4),
                  ],
                  Text(
                    moodEmoji,
                    style: const TextStyle(fontSize: 12, height: 1),
                  ),
                ],
                const Spacer(),
                IconButton(
                  tooltip: l10n.aiReplyDismiss,
                  visualDensity: VisualDensity.compact,
                  constraints: const BoxConstraints.tightFor(
                    width: 40,
                    height: 40,
                  ),
                  onPressed: onClose,
                  icon: FaIcon(
                    FontAwesomeIcons.xmark,
                    size: 13,
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (bodyText.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 6),
                    AnimatedSwitcher(
                      duration: ExpressiveMotion.duration(
                        context,
                        ExpressiveMotion.fast,
                      ),
                      child: Align(
                        key: ValueKey<String>(
                          missing
                              ? 'missing'
                              : isPrivate
                              ? 'private'
                              : isSealed
                              ? 'sealed'
                              : isLoading
                              ? 'loading'
                              : 'ready',
                        ),
                        alignment: AlignmentDirectional.centerStart,
                        child: Text(
                          bodyText,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontSize: 13.5,
                            height: 1.55,
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  Row(
                    children: <Widget>[
                      if (canCopyQuote)
                        TextButton.icon(
                          style: TextButton.styleFrom(
                            foregroundColor: colors.onSurfaceVariant,
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            textStyle: theme.textTheme.labelMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          onPressed: () => unawaited(
                            _copyQuote(context, title, shortExcerpt),
                          ),
                          icon: const FaIcon(FontAwesomeIcons.copy, size: 12),
                          label: Text(l10n.aiChatCitationCopyQuote),
                        ),
                      const Spacer(),
                      if (!missing)
                        FilledButton.tonalIcon(
                          style:
                              (AppGlassField.tonalButtonStyle(context) ??
                                      FilledButton.styleFrom())
                                  .copyWith(
                                    visualDensity: VisualDensity.compact,
                                    shape:
                                        const WidgetStatePropertyAll<
                                          OutlinedBorder
                                        >(StadiumBorder()),
                                    padding:
                                        const WidgetStatePropertyAll<
                                          EdgeInsets
                                        >(
                                          EdgeInsets.symmetric(
                                            horizontal: 14,
                                            vertical: 8,
                                          ),
                                        ),
                                    textStyle:
                                        WidgetStatePropertyAll<TextStyle?>(
                                          theme.textTheme.labelMedium?.copyWith(
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                  ),
                          onPressed: onOpenDiary,
                          iconAlignment: IconAlignment.end,
                          icon: const FaIcon(
                            FontAwesomeIcons.arrowRight,
                            size: 11,
                          ),
                          label: Text(l10n.todoOpenDiary),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
