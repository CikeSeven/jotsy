import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../../app/theme/app_spacing.dart';
import '../../../core/database/app_database.dart';
import '../../app_surface/widgets/app_page_background.dart';
import '../../settings/providers/app_features_provider.dart';
import '../../widgets/animated_rolling_text.dart';
import '../../widgets/width_layout_builder.dart';
import '../controllers/todo_focus_controller.dart';
import '../controllers/todo_focus_flow.dart';
import '../controllers/todo_habit_actions.dart';
import '../providers/todo_habit_providers.dart';
import '../viewmodels/todo_habit_board.dart';
import '../widgets/todo_habit_motion.dart';
import '../widgets/todo_habit_tile.dart';
import 'todo_habit_detail_sheet.dart';

/// “今天”视图里专注卡下面的“今日打卡”区块（对齐设计稿《今天 · 打卡区》）：
///
/// - 无外层套壳卡，直接以分区标题行起头：“今日打卡” + `secondaryContainer` 滚动计数
///   胶囊 + 右侧“全部”与“＋”新建入口；
/// - 计量 / 计时（以及多目标打勾）排成 2 列（宽屏 3 列）表达力卡片网格，每卡含 52dp
///   波浪进度环、44dp 快捷胶囊按钮、连续火焰与 26px Roboto Flex 大号数字；
/// - 单次打勾打卡排成下方 2 列 56dp 胶囊，点按原地变形为容器色 + 八瓣饼干对勾，
///   长按打开详情；
/// - 今天没有该打的整块不占位，打完原地变形、不换位。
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
    final focusEnabled = ref.watch(
      appFeaturesProvider.select((features) => features.todoFocusEnabled),
    );
    final activeFocusTodoId = focusEnabled
        ? ref.watch(todoFocusProvider.select((state) => state.run?.todoId))
        : null;

    final cardEntries = <TodoHabitEntry>[];
    final checkEntries = <TodoHabitEntry>[];
    for (final entry in due) {
      if (entry.habit.kind == TodoHabitKind.check && entry.habit.goal <= 1) {
        checkEntries.add(entry);
      } else {
        cardEntries.add(entry);
      }
    }

    return Padding(
      padding: const EdgeInsets.only(top: 10, bottom: AppSpacing.xs),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(4, 0, 0, 4),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Row(
                    children: <Widget>[
                      Flexible(
                        child: Text(
                          allDone
                              ? l10n.todoHabitTodayAllDone
                              : l10n.todoHabitTodayTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppPageBackdrop.onBackgroundTextStyle(
                            context,
                            theme.textTheme.titleSmall?.copyWith(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        height: 22,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: scheme.secondaryContainer,
                          borderRadius: BorderRadius.circular(11),
                        ),
                        child: AnimatedRollingText(
                          '${count.done}/${count.total}',
                          style: habitDigitsStyle(
                            theme.textTheme.labelMedium,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: scheme.onSecondaryContainer,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                TextButton(
                  style: TextButton.styleFrom(
                    minimumSize: const Size(0, 36),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    textStyle: theme.textTheme.labelLarge?.copyWith(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  onPressed: onOpenAll,
                  child: Text(l10n.todoHabitSeeAll),
                ),
                IconButton(
                  tooltip: l10n.todoHabitNew,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints.tightFor(
                    width: 36,
                    height: 36,
                  ),
                  style: IconButton.styleFrom(
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onPressed: () => unawaited(createTodoHabitFlow(context, ref)),
                  icon: FaIcon(
                    FontAwesomeIcons.plus,
                    size: 16,
                    color: scheme.primary,
                  ),
                ),
              ],
            ),
          ),
          if (cardEntries.isNotEmpty)
            WidthLayoutBuilder(
              builder: (BuildContext context, double maxWidth) {
                const gap = 12.0;
                final columns = maxWidth >= 620 ? 3 : 2;
                final itemWidth = (maxWidth - gap * (columns - 1)) / columns;
                return Wrap(
                  spacing: gap,
                  runSpacing: gap,
                  children: <Widget>[
                    for (final entry in cardEntries)
                      SizedBox(
                        width: itemWidth,
                        child: TodoHabitTile(
                          key: ValueKey<String>(entry.id),
                          entry: entry,
                          focusEnabled: focusEnabled,
                          focusing: activeFocusTodoId == entry.id,
                          onOpen: () => unawaited(
                            showTodoHabitDetailSheet(context, entry.id),
                          ),
                          onQuickLog: () =>
                              unawaited(quickLogTodoHabit(context, ref, entry)),
                          onStartFocus: () => unawaited(
                            startTodoFocus(context, ref, entry.row),
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          if (checkEntries.isNotEmpty) ...<Widget>[
            if (cardEntries.isNotEmpty) const SizedBox(height: 12),
            WidthLayoutBuilder(
              builder: (BuildContext context, double maxWidth) {
                const gap = 12.0;
                final columns = checkEntries.length == 1
                    ? 1
                    : maxWidth >= 620
                    ? 3
                    : 2;
                final itemWidth = (maxWidth - gap * (columns - 1)) / columns;
                return Wrap(
                  spacing: gap,
                  runSpacing: gap,
                  children: <Widget>[
                    for (final entry in checkEntries)
                      SizedBox(
                        width: itemWidth,
                        child: TodoHabitCheckPill(
                          key: ValueKey<String>('check_${entry.id}'),
                          entry: entry,
                          onToggle: () =>
                              unawaited(toggleCheckTodoHabit(ref, entry)),
                          onOpen: () => unawaited(
                            showTodoHabitDetailSheet(context, entry.id),
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ],
        ],
      ),
    );
  }
}
