import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../../app/theme/app_spacing.dart';
import '../../app_surface/widgets/app_card_surface.dart';
import '../../widgets/animated_rolling_text.dart';
import '../../widgets/desktop_horizontal_scroll.dart';
import '../controllers/todo_habit_actions.dart';
import '../providers/todo_habit_providers.dart';
import '../viewmodels/todo_habit_board.dart';
import '../widgets/todo_habit_tile.dart';
import 'todo_habit_detail_sheet.dart';

/// “今天”视图里概览卡下面的“今日打卡”：今天该打的打卡排成一行（多了横向
/// 滚动），标题行是“完成 / 全部”与进入“打卡”视图的“全部”。
///
/// 今天没有该打的（没建打卡、都结束了、今天不是要求日）时整块不占位——
/// 不在“今天”里推销打卡。打完的格子原地变形，不换位置。
class TodoHabitTodaySection extends ConsumerWidget {
  const TodoHabitTodaySection({super.key, required this.onOpenAll});

  /// 切到“打卡”视图。
  final VoidCallback onOpenAll;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final board = ref.watch(todoHabitBoardProvider);
    final due = board?.dueToday ?? const <TodoHabitEntry>[];
    if (due.isEmpty) return const SizedBox.shrink();
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final count = board!.todayCount;
    final allDone = count.done == count.total;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.xs),
      child: AppCardSurface(
        shadow: false,
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.xl,
          AppSpacing.m,
          AppSpacing.s,
          AppSpacing.s,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                Flexible(
                  child: Text(
                    allDone
                        ? l10n.todoHabitTodayAllDone
                        : l10n.todoHabitTodayTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.s),
                AnimatedRollingText(
                  '${count.done}/${count.total}',
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: scheme.primary,
                    fontWeight: FontWeight.w700,
                    fontFeatures: const <FontFeature>[
                      FontFeature.tabularFigures(),
                    ],
                  ),
                ),
                const Spacer(),
                TextButton(
                  onPressed: onOpenAll,
                  child: Text(l10n.todoHabitSeeAll),
                ),
              ],
            ),
            DesktopHorizontalScroll(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                // 右下角的小圆钮伸出环外几像素：留出余量，不被裁掉。
                clipBehavior: Clip.none,
                child: Row(
                  children: <Widget>[
                    for (final entry in due)
                      TodoHabitTile(
                        key: ValueKey<String>(entry.id),
                        entry: entry,
                        onOpen: () => unawaited(
                          showTodoHabitDetailSheet(context, entry.id),
                        ),
                        onQuickLog: () =>
                            unawaited(quickLogTodoHabit(context, ref, entry)),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
