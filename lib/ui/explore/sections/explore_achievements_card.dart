import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../todos/providers/todo_achievement_providers.dart';
import '../../todos/viewmodels/todo_achievements.dart';
import '../../todos/viewmodels/todo_milestones.dart';
import '../../todos/widgets/todo_achievement_card.dart';
import '../../todos/widgets/todo_achievement_labels.dart';
import '../../todos/widgets/todo_milestone_badge.dart';
import '../controllers/explore_module_actions.dart';
import '../widgets/explore_shared_widgets.dart';

/// 探索页的“成就”卡（只在待办功能开启时出现）：本周有动静的天数，下面三枚
/// 徽章（最近解锁的在前，不够时补进度最高的未解锁）与“已解锁 n / m”。点按
/// 打开成就页（[ExploreModuleActions.openTodoAchievements]，预览里什么都不
/// 做）。只在这张卡显示时订阅待办、打卡与专注记录。
class ExploreAchievementsCard extends ConsumerWidget {
  const ExploreAchievementsCard({super.key});

  /// 卡上最多几枚徽章。
  static const int badgeCount = 3;

  /// 卡上要摆的徽章：最近解锁的在前，再是进度最高的未解锁。
  static List<TodoMilestone> badgesOf(TodoMilestoneBoard board) {
    final ordered = board.ordered;
    final unlocked = ordered.where((m) => m.unlocked).toList().reversed;
    final locked = ordered.where((m) => !m.unlocked);
    return <TodoMilestone>[...unlocked, ...locked].take(badgeCount).toList();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final actions = ExploreActionsScope.of(context);
    final data = ref.watch(todoAchievementsProvider);
    final board = ref.watch(todoMilestoneBoardProvider);
    final week = data?.period(TodoAchievementRange.week).totals.activeDays;
    return ExploreCard(
      onTap: actions.openTodoAchievements,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          ExploreCardHeader(
            icon: FontAwesomeIcons.trophy,
            title: l10n.exploreModuleAchievements,
          ),
          if (week != null) ...<Widget>[
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: <Widget>[
                Text(
                  TodoAchievementLabels.integer(l10n, week),
                  style: todoAchievementDigits(
                    theme.textTheme.displaySmall?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                Flexible(
                  child: Text(
                    l10n.todoAchieveDayUnit(week),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            Text(
              l10n.todoAchieveExploreWeek,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
          if (board != null) ...<Widget>[
            const SizedBox(height: 12),
            ExcludeSemantics(
              child: Row(
                children: <Widget>[
                  for (final milestone in badgesOf(board))
                    Padding(
                      padding: const EdgeInsetsDirectional.only(end: 6),
                      child: TodoMilestoneBadge(milestone: milestone, size: 36),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            Text(
              l10n.todoMilestonesUnlocked(
                board.unlockedCount,
                board.milestones.length,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelMedium?.copyWith(
                fontWeight: FontWeight.w600,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
