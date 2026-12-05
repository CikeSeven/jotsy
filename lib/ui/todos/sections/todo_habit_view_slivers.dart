import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:intl/intl.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../../app/theme/app_effects.dart';
import '../../../app/theme/app_spacing.dart';
import '../../../app/theme/expressive_motion.dart';
import '../../../app/theme/expressive_surfaces.dart';
import '../../app_surface/widgets/app_glass_field.dart';
import '../../app_surface/widgets/app_glass_scope.dart';
import '../../diaries/controllers/diary_list_switch_motion.dart';
import '../../diaries/widgets/diary_list_switch_reveal.dart';
import '../../widgets/delayed_loading_indicator.dart';
import '../../widgets/empty_hint.dart';
import '../../widgets/expressive_entrance.dart';
import '../providers/todo_habit_providers.dart';
import '../providers/todo_providers.dart';
import '../widgets/todo_habit_row.dart';
import '../widgets/todo_habit_week_hero.dart';
import 'todo_habit_detail_sheet.dart';

/// “打卡”视图的全部内容（对齐设计稿《「打卡」视图》）：
///
/// 1. 顶部本周概览卡（[TodoHabitWeekHero]，周一–周日完成率与 7 个日进度环）；
/// 2. 筛选切换胶囊（`进行中 N | 已结束 M`）+ 与下方行圆点逐像素对齐的 `一 二 三 四 五 六 日`；
/// 3. 打卡卡片列表（[TodoHabitRow]）。
///
/// 还在加载时为延迟加载指示；没有任何打卡时展示空状态。
class TodoHabitViewSlivers extends ConsumerStatefulWidget {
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
  ConsumerState<TodoHabitViewSlivers> createState() =>
      _TodoHabitViewSliversState();
}

class _TodoHabitViewSliversState extends ConsumerState<TodoHabitViewSlivers> {
  bool _showEnded = false;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final board = ref.watch(todoHabitBoardProvider);
    final today = ref.watch(todoTodayProvider);
    if (board == null) {
      return const SliverFillRemaining(
        hasScrollBody: false,
        child: DelayedLoadingIndicator(),
      );
    }

    final glass = AppGlass.of(context).isGlass(AppGlassComponent.cards);
    Widget reveal(int index, Widget child) => DiaryListSwitchReveal(
      motion: widget.switchMotion,
      index: widget.firstRevealIndex + index,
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

    // 若切到“已结束”后全恢复/删除了，自动退回“进行中”。
    final showEnded = _showEnded && board.ended.isNotEmpty;
    final list = showEnded ? board.ended : board.active;

    final children = <Widget>[
      reveal(0, TodoHabitWeekHero(board: board, today: today)),
      Padding(
        padding: const EdgeInsets.only(top: 16, bottom: 2),
        child: _FilterAndWeekHeader(
          activeCount: board.active.length,
          endedCount: board.ended.length,
          showEnded: showEnded,
          todayWeekday: today.weekday,
          onChanged: (bool ended) => setState(() => _showEnded = ended),
        ),
      ),
      if (list.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.xl),
          child: EmptyHint(
            icon: FontAwesomeIcons.solidCalendarCheck,
            message: l10n.todoHabitEmpty,
            detail: l10n.todoHabitEmptyHint,
          ),
        )
      else
        for (final (index, entry) in list.indexed)
          reveal(
            index + 1,
            TodoHabitRow(
              key: ValueKey<String>(entry.id),
              entry: entry,
              onOpen: () =>
                  unawaited(showTodoHabitDetailSheet(context, entry.id)),
            ),
          ),
    ];

    return SliverPadding(
      padding: EdgeInsets.symmetric(horizontal: widget.horizontalPadding),
      sliver: SliverList.separated(
        itemCount: children.length,
        itemBuilder: (BuildContext context, int index) => children[index],
        separatorBuilder: (BuildContext context, int index) =>
            SizedBox(height: index <= 1 ? 8 : AppSpacing.s),
      ),
    );
  }
}

/// 筛选胶囊（`进行中 N | 已结束 M`）+ 与下方每行 7 颗周圆点逐像素对齐的星期表头。
class _FilterAndWeekHeader extends StatelessWidget {
  const _FilterAndWeekHeader({
    required this.activeCount,
    required this.endedCount,
    required this.showEnded,
    required this.todayWeekday,
    required this.onChanged,
  });

  final int activeCount;
  final int endedCount;
  final bool showEnded;
  final int todayWeekday;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final glassField = AppGlassField.of(context);
    final narrowWeekday = DateFormat('EEEEE', l10n.localeName);
    final cardColor = ExpressiveSurfaces.cardColor(scheme);
    final duration = ExpressiveMotion.duration(
      context,
      ExpressiveMotion.medium,
    );

    Widget pill({
      required String label,
      required bool selected,
      required VoidCallback onTap,
    }) => Material(
      type: MaterialType.transparency,
      borderRadius: BorderRadius.circular(17),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(17),
        child: AnimatedContainer(
          duration: duration,
          curve: ExpressiveMotion.habitEffectsCurve,
          height: 34,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected ? cardColor : Colors.transparent,
            borderRadius: BorderRadius.circular(17),
            boxShadow: selected ? AppEffects.restingCardShadow(scheme) : null,
          ),
          child: Text(
            label,
            style: theme.textTheme.labelLarge?.copyWith(
              fontSize: 13.5,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
              color: selected ? scheme.onSurface : scheme.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );

    return Row(
      children: <Widget>[
        Flexible(
          child: Container(
            height: 40,
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: glassField?.fill ?? scheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                pill(
                  label: l10n.todoHabitFilterActive(activeCount),
                  selected: !showEnded,
                  onTap: () => onChanged(false),
                ),
                if (endedCount > 0)
                  pill(
                    label: l10n.todoHabitFilterEnded(endedCount),
                    selected: showEnded,
                    onTap: () => onChanged(true),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 8),
        // 右侧留白 16dp 与 TodoHabitRow 右内边距 16dp 精确对齐。
        Padding(
          padding: const EdgeInsetsDirectional.only(end: 16),
          child: SizedBox(
            width: TodoHabitRow.dotsTrackWidth,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: <Widget>[
                for (var wd = DateTime.monday; wd <= DateTime.sunday; wd++)
                  SizedBox(
                    width: 14,
                    child: Text(
                      // 2026-06-01 是周一。
                      narrowWeekday.format(DateTime(2026, 6, wd)),
                      textAlign: TextAlign.center,
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontSize: 11,
                        fontWeight: wd == todayWeekday
                            ? FontWeight.w800
                            : FontWeight.w500,
                        color: wd == todayWeekday
                            ? scheme.primary
                            : scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
