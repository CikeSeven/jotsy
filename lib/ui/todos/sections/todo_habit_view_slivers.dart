import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../../app/theme/app_spacing.dart';
import '../../app_surface/widgets/app_glass_scope.dart';
import '../../diaries/controllers/diary_list_switch_motion.dart';
import '../../diaries/widgets/diary_list_switch_reveal.dart';
import '../../widgets/delayed_loading_indicator.dart';
import '../../widgets/empty_hint.dart';
import '../../widgets/expressive_entrance.dart';
import '../controllers/todo_habit_actions.dart';
import '../providers/todo_habit_providers.dart';
import '../viewmodels/todo_habit_board.dart';
import '../widgets/todo_habit_row.dart';
import 'todo_habit_detail_sheet.dart';

/// “打卡”视图在概览卡下面的内容：进行中的打卡（拖动顺序）一张一卡，已
/// 结束的在后面另起一组。还在加载时为延迟出现的加载指示，一个打卡都没有
/// 时是空状态（新建在 FAB / 页头的＋）。
///
/// 各卡挂着视图切换的错峰入场（[switchMotion]，从 [firstRevealIndex] 起）。
class TodoHabitViewSlivers extends ConsumerWidget {
  const TodoHabitViewSlivers({
    super.key,
    required this.horizontalPadding,
    required this.switchMotion,
    required this.firstRevealIndex,
  });

  final double horizontalPadding;
  final DiaryListSwitchMotion switchMotion;
  final int firstRevealIndex;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final board = ref.watch(todoHabitBoardProvider);
    if (board == null) {
      return const SliverFillRemaining(
        hasScrollBody: false,
        child: DelayedLoadingIndicator(),
      );
    }
    final glass = AppGlass.of(context).isGlass(AppGlassComponent.cards);
    Widget reveal(int index, Widget child) => DiaryListSwitchReveal(
      motion: switchMotion,
      index: firstRevealIndex + index,
      glass: glass,
      child: child,
    );
    if (board.isEmpty) {
      return SliverFillRemaining(
        hasScrollBody: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.xxl),
          child: reveal(
            0,
            ExpressiveEntrance(
              child: EmptyHint(
                icon: FontAwesomeIcons.solidCalendarCheck,
                message: l10n.todoHabitEmpty,
                detail: l10n.todoHabitEmptyHint,
              ),
            ),
          ),
        ),
      );
    }
    Widget card(TodoHabitEntry entry) => TodoHabitRow(
      key: ValueKey<String>(entry.id),
      entry: entry,
      onOpen: () => unawaited(showTodoHabitDetailSheet(context, entry.id)),
      onQuickLog: () => unawaited(quickLogTodoHabit(context, ref, entry)),
    );
    final theme = Theme.of(context);
    final children = <Widget>[
      for (final (index, entry) in board.active.indexed)
        reveal(index, card(entry)),
      if (board.ended.isNotEmpty) ...<Widget>[
        reveal(
          board.active.length,
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.s,
              AppSpacing.m,
              AppSpacing.s,
              0,
            ),
            child: Text(
              l10n.todoHabitEndedSection(board.ended.length),
              style: theme.textTheme.titleSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
        for (final (index, entry) in board.ended.indexed)
          reveal(board.active.length + 1 + index, card(entry)),
      ],
    ];
    return SliverPadding(
      padding: EdgeInsets.symmetric(horizontal: horizontalPadding),
      sliver: SliverList.separated(
        itemCount: children.length,
        itemBuilder: (BuildContext context, int index) => children[index],
        separatorBuilder: (BuildContext context, int index) =>
            const SizedBox(height: AppSpacing.s),
      ),
    );
  }
}
