// 回答末尾“参考了 N 篇日记”横向日记卡片条（见设计稿 03）：
//
// - 头部：书本图标 + “参考了 N 篇日记” + 右侧“全部”按钮（打开完整引用列表面板）；
// - 主体：`DesktopHorizontalScroll` 横向卡片带，每张 156dp 宽、18 圆角，显示编号胶囊、
//   日期、心情色点与两行标题；正在内联预览的那张高亮边框与编号底色；
// - 点按卡片优先切换内联预览，也可在“全部”面板里一键打开对应日记。

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:intl/intl.dart';

import '../../../../app/theme/expressive_surfaces.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../app_surface/widgets/app_glass_field.dart';
import '../../../diaries/models/diary_context_info.dart';
import '../../../diaries/providers/diary_link_providers.dart';
import '../../../diaries/providers/diary_mood_palette_provider.dart';
import '../../../widgets/app_modal/app_modal_bottom_sheet.dart';
import '../../../widgets/desktop_horizontal_scroll.dart';
import '../../models/ai_tool_subject.dart';
import '../../providers/ai_records_providers.dart';
import '../../viewmodels/ai_task_prompts.dart';

class AiCitationCardsStrip extends StatelessWidget {
  const AiCitationCardsStrip({
    super.key,
    required this.citations,
    required this.contextEntries,
    required this.onSelectCitation,
    required this.onOpenSubject,
    this.activeCitationRef,
  });

  final List<AiCitation> citations;
  final int contextEntries;
  final String? activeCitationRef;
  final ValueChanged<AiCitation> onSelectCitation;
  final ValueChanged<AiToolSubject> onOpenSubject;

  AiToolSubject _subjectOf(AiCitation citation) => AiToolSubject(
    kind: AiSubjectKind.diary,
    id: citation.diaryId,
    title: citation.title,
    date: citation.date,
  );

  void _showAllSheet(BuildContext context) {
    showAppModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      constraints: const BoxConstraints(maxWidth: 560),
      builder: (BuildContext sheetContext) {
        final l10n = sheetContext.l10n;
        final theme = Theme.of(sheetContext);
        final colors = theme.colorScheme;
        return SafeArea(
          top: false,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.72,
            ),
            child: ListView.separated(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
              itemCount: citations.length + 1,
              separatorBuilder: (_, index) => index == 0
                  ? const SizedBox(height: 8)
                  : Divider(
                      height: 1,
                      color: colors.outlineVariant.withValues(alpha: 0.4),
                    ),
              itemBuilder: (context, index) {
                if (index == 0) {
                  return Text(
                    l10n.aiChatCitations(citations.length),
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontSize: 19,
                      fontWeight: FontWeight.w700,
                    ),
                  );
                }
                final citation = citations[index - 1];
                final refNum = citation.ref.startsWith('D')
                    ? citation.ref.substring(1)
                    : citation.ref;
                final date = DateFormat.yMMMd(
                  l10n.localeName,
                ).format(citation.date);
                final title = citation.title.trim().isNotEmpty
                    ? citation.title.trim()
                    : date;
                return ListTile(
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 4,
                    vertical: 2,
                  ),
                  leading: Container(
                    width: 26,
                    height: 26,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: colors.primaryContainer,
                      shape: BoxShape.circle,
                    ),
                    child: Text(
                      refNum,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: colors.onPrimaryContainer,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  title: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyLarge?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  subtitle: Text(
                    date,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  trailing: FaIcon(
                    FontAwesomeIcons.angleRight,
                    size: 13,
                    color: colors.onSurfaceVariant,
                  ),
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    onOpenSubject(_subjectOf(citation));
                  },
                );
              },
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    if (citations.isEmpty) {
      if (contextEntries != 0) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Row(
          children: <Widget>[
            FaIcon(
              FontAwesomeIcons.bookOpen,
              size: 12,
              color: colors.onSurfaceVariant,
            ),
            const SizedBox(width: 6),
            Text(
              l10n.aiChatNoCitations,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(top: 14, bottom: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Row(
            children: <Widget>[
              FaIcon(
                FontAwesomeIcons.bookOpen,
                size: 12,
                color: colors.primary,
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  l10n.aiChatCitations(citations.length),
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
              if (citations.length > 1)
                TextButton(
                  style: TextButton.styleFrom(
                    foregroundColor: colors.primary,
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    minimumSize: const Size(0, 28),
                    textStyle: theme.textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  onPressed: () => _showAllSheet(context),
                  child: Text(l10n.aiChatCitationsAll),
                ),
            ],
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: (84 * MediaQuery.textScalerOf(context).scale(1.0)).clamp(
              84.0,
              140.0,
            ),
            child: DesktopHorizontalScroll(
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: citations.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (context, index) {
                  final citation = citations[index];
                  return _CitedDiaryCard(
                    citation: citation,
                    active: activeCitationRef == citation.ref,
                    onTap: () => onSelectCitation(citation),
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

class _CitedDiaryCard extends ConsumerWidget {
  const _CitedDiaryCard({
    required this.citation,
    required this.active,
    required this.onTap,
  });

  final AiCitation citation;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final glass = AppGlassField.of(context);
    final isLight = theme.brightness == Brightness.light;
    final liveDiary = ref
        .watch(diaryLinkDiaryProvider(citation.diaryId))
        .value
        ?.diary;
    final isPrivate =
        liveDiary == null &&
        (ref
                .watch(aiPrivateDiaryIdsProvider)
                .value
                ?.contains(citation.diaryId) ??
            false);
    final moodPalette = ref.watch(diaryMoodPaletteProvider);
    final moodEmoji = liveDiary == null
        ? null
        : DiaryContextInfo.parse(liveDiary.metadata).moodEmoji;
    final moodColor = moodEmoji == null
        ? null
        : moodPalette.accentOf(moodEmoji, theme.brightness);

    final refNum = citation.ref.startsWith('D')
        ? citation.ref.substring(1)
        : citation.ref;
    final date = liveDiary?.createdAt ?? citation.date;
    final dateText = DateFormat.MMMd(l10n.localeName).format(date);
    final title = isPrivate
        ? l10n.diaryLinkCardPrivate
        : (liveDiary?.title.trim().isNotEmpty == true
                  ? liveDiary!.title.trim()
                  : citation.title.trim())
              .ifEmpty(dateText.ifEmpty(l10n.aiChatScopeEntry));

    final fill = active
        ? colors.primaryContainer.withValues(alpha: 0.42)
        : glass?.fill ??
              (isLight
                  ? ExpressiveSurfaces.cardColor(colors)
                  : colors.surfaceContainerLow);
    final border = active
        ? BorderSide(color: colors.primary.withValues(alpha: 0.65), width: 1.1)
        : glass?.border ??
              BorderSide(
                color: ExpressiveSurfaces.cardBorderColor(colors),
                width: 0.8,
              );

    return SizedBox(
      width: 156,
      child: Material(
        color: fill,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: border,
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 11),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 1.5,
                      ),
                      decoration: BoxDecoration(
                        color: active
                            ? colors.primary
                            : colors.primaryContainer,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        refNum,
                        style: theme.textTheme.labelSmall?.copyWith(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: active
                              ? colors.onPrimary
                              : colors.onPrimaryContainer,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        dateText,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelSmall?.copyWith(
                          fontSize: 11.5,
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ),
                    if (isPrivate)
                      FaIcon(
                        FontAwesomeIcons.lock,
                        size: 10,
                        color: colors.onSurfaceVariant,
                      )
                    else if (moodColor != null)
                      Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                          color: moodColor,
                          shape: BoxShape.circle,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    height: 1.3,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

extension on String {
  String ifEmpty(String fallback) => isEmpty ? fallback : this;
}
