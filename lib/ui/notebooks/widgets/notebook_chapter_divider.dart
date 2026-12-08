import 'package:flutter/material.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../../app/theme/app_spacing.dart';
import '../../../core/database/app_database.dart';
import '../../app_surface/widgets/app_page_backdrop.dart';
import '../viewmodels/notebook_book_layout.dart';

/// 首页按书序看一本日记本（全部章节）时，置顶区或每章第一篇卡片上方的
/// 分隔行：分组名（`labelLarge` w700 `primary`）+ 可选篇数，高 32dp。
/// 置顶排在最前，未分章排在最后。
class NotebookChapterDivider extends StatelessWidget {
  const NotebookChapterDivider({super.key, required this.title, this.count});

  static const double height = 32;

  final String title;

  /// 为 null 时省略篇数（例如分页未加载完且当前已加载项全部置顶时，避免
  /// 显示截断计数）。
  final int? count;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final count = this.count;
    return Semantics(
      header: true,
      child: SizedBox(
        height: height,
        child: Padding(
          padding: const EdgeInsetsDirectional.only(start: AppSpacing.xs),
          child: Row(
            children: <Widget>[
              Flexible(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  // 分隔行直接画在页面背景上（卡片之间），有背景图时加可读性兜底。
                  style: AppPageBackdrop.onBackgroundTextStyle(
                    context,
                    theme.textTheme.labelLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: scheme.primary,
                    ),
                  ),
                ),
              ),
              if (count != null) ...<Widget>[
                const SizedBox(width: AppSpacing.s),
                Text(
                  context.l10n.notebookEntryCount(count),
                  style: AppPageBackdrop.onBackgroundTextStyle(
                    context,
                    theme.textTheme.labelMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// 给 `DiariesListSection.sectionHeaderBuilder` 用：[diaries] 是首页正显示的
/// 列表（已按书序排好，置顶在前），[entryChapters] 是本子里每篇日记的章节
/// （`notebookEntryChaptersProvider`）。
///
/// 置顶日记独立归入最上方的“置顶”分组，不与下方各章交错或拆断章节；非置顶
/// 日记按章归组，某篇与上一篇章节不同（或是非置顶区的第一篇）时在它上方放
/// 一条章节分隔行，篇数为这一章的总篇数（与章节胶囊一致）。[hasMore] 为
/// true 且当前已加载项全部置顶时，置顶分组不显示篇数以免误报截断数。
Widget? Function(BuildContext context, int index) notebookBookSectionHeaders({
  required List<DiaryWithTags> diaries,
  required List<NotebookChapter> chapters,
  required Map<String, String?> entryChapters,
  bool hasMore = false,
}) {
  final counts = NotebookChapterCounts.from(chapters, entryChapters);
  var pinnedCount = 0;
  while (pinnedCount < diaries.length && diaries[pinnedCount].diary.isPinned) {
    pinnedCount++;
  }
  final exactPinnedCount = !hasMore || pinnedCount < diaries.length
      ? pinnedCount
      : null;
  String? chapterAt(int index) => validNotebookChapterId(
    chapters,
    entryChapters[diaries[index].diary.diaryId],
  );
  return (BuildContext context, int index) {
    if (diaries[index].diary.isPinned) {
      if (index > 0 && diaries[index - 1].diary.isPinned) {
        return null;
      }
      return NotebookChapterDivider(
        key: const ValueKey<String>('notebook_chapter_divider_pinned'),
        title: context.l10n.diaryFastScrollPinned,
        count: exactPinnedCount,
      );
    }
    final chapterId = chapterAt(index);
    if (index > 0 &&
        !diaries[index - 1].diary.isPinned &&
        chapterAt(index - 1) == chapterId) {
      return null;
    }
    if (chapterId == null) {
      return NotebookChapterDivider(
        key: const ValueKey<String>('notebook_chapter_divider_unassigned'),
        title: context.l10n.notebookChapterUnassigned,
        count: counts.unassigned,
      );
    }
    final chapter = chapters.firstWhere((c) => c.id == chapterId);
    return NotebookChapterDivider(
      key: ValueKey<String>('notebook_chapter_divider_$chapterId'),
      title: chapter.title,
      count: counts.of(chapterId),
    );
  };
}
