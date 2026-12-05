import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:intl/intl.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../../app/theme/app_spacing.dart';
import '../../../app/theme/expressive_motion.dart';
import '../../../core/database/app_database.dart';
import '../../../core/services/app_service.dart';
import '../../../core/services/todo_reminders/todo_habit_format.dart';
import '../../home/widgets/home_hint_visibility_scope.dart';
import '../../widgets/app_modal/app_modal_bottom_sheet.dart';
import '../../widgets/desktop_horizontal_scroll.dart';
import '../../widgets/expressive_entrance.dart';
import '../../widgets/expressive_menu/expressive_menu.dart';
import '../controllers/todo_habit_actions.dart';
import '../providers/todo_habit_providers.dart';
import '../providers/todo_providers.dart';
import '../viewmodels/todo_habit_board.dart';
import '../viewmodels/todo_habit_style.dart';
import '../widgets/todo_habit_detail_log.dart';
import '../widgets/todo_habit_detail_stats.dart';
import '../widgets/todo_habit_motion.dart';
import '../widgets/todo_habit_tile.dart';
import '../widgets/todo_labels.dart';

/// 打卡详情的可拖动底部面板（对齐设计稿《打卡详情》）：
///
/// 打开时占屏高 78%，上拉吸附到全屏。内容自上而下：
/// 页头（48dp 九瓣饼干徽章、名称与摘要、编辑铅笔与更多菜单）→ 216dp 波浪大进度环
/// 与连接动作按钮组 + 今天的记录（[TodoHabitDetailLog]）→ 3 列统计、近 7 天柱图、
/// 4 级热力图与 3 行设置摘要（[TodoHabitDetailStats]）→ 底部“补打卡 / 今天休息”
/// 与说明脚注。
///
/// 面板内有自己的 [ScaffoldMessenger]：结束打卡的撤销提示弹在面板里（单条记录
/// 的增删改为静默 + 原地恢复）。删除打卡时先关面板，再在打开它的那一页弹可撤销提示。
Future<void> showTodoHabitDetailSheet(BuildContext context, String todoId) {
  final navigatorContext = Navigator.of(context).context;
  final database = ProviderScope.containerOf(
    context,
    listen: false,
  ).read(appDatabaseProvider);
  final messengerKey = GlobalKey<ScaffoldMessengerState>();
  return showAppModalBottomSheet<void>(
    context: context,
    useSafeArea: true,
    showDragHandle: true,
    isScrollControlled: true,
    sheetAnimationStyle: ExpressiveMotion.reduceMotion(context)
        ? AnimationStyle.noAnimation
        : null,
    builder: (BuildContext sheetContext) => _HabitDetailSheet(
      todoId: todoId,
      messengerKey: messengerKey,
      onDelete: () {
        Navigator.of(sheetContext).pop();
        if (navigatorContext.mounted) {
          unawaited(
            deleteTodoHabitWithUndo(navigatorContext, database, todoId),
          );
        }
      },
    ),
  ).whenComplete(() {
    // 面板关闭时显式结束内部 ScaffoldMessenger 上的撤销提示，释放撤销窗口。
    HomeHintVisibilityScope.dismissTrackedSnackBars(messengerKey.currentState);
  });
}

class _HabitDetailSheet extends ConsumerStatefulWidget {
  const _HabitDetailSheet({
    required this.todoId,
    required this.messengerKey,
    required this.onDelete,
  });

  final String todoId;
  final GlobalKey<ScaffoldMessengerState> messengerKey;
  final VoidCallback onDelete;

  @override
  ConsumerState<_HabitDetailSheet> createState() => _HabitDetailSheetState();
}

class _HabitDetailSheetState extends ConsumerState<_HabitDetailSheet> {
  static const double _initialSize = 0.78;

  /// 补记的日子；null 为今天（跨零点时跟着换天）。
  DateTime? _day;
  bool _backfillOpen = false;
  ScaffoldMessengerState? _messenger;

  @override
  void deactivate() {
    _messenger ??= widget.messengerKey.currentState;
    super.deactivate();
  }

  @override
  void dispose() {
    HomeHintVisibilityScope.dismissTrackedSnackBars(
      widget.messengerKey.currentState ?? _messenger,
    );
    super.dispose();
  }

  void _pickDay(
    DateTime next,
    DateTime today,
    ScrollController scrollController,
  ) {
    final sameAsToday =
        TodoHabitRules.dayIndex(next) == TodoHabitRules.dayIndex(today);
    setState(() => _day = sameAsToday ? null : next);
    if (scrollController.hasClients && scrollController.offset > 80) {
      final duration = ExpressiveMotion.duration(
        context,
        ExpressiveMotion.standard,
      );
      if (duration == Duration.zero) {
        scrollController.jumpTo(0);
      } else {
        unawaited(
          scrollController.animateTo(
            0,
            duration: duration,
            curve: ExpressiveMotion.habitSpatialCurve,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final board = ref.watch(todoHabitBoardProvider);
    final entry = board?.byId(widget.todoId);
    final today = ref.watch(todoTodayProvider);
    final day = _day ?? today;
    final isToday =
        TodoHabitRules.dayIndex(day) == TodoHabitRules.dayIndex(today);
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: _initialSize,
      minChildSize: 0.35,
      snap: true,
      snapSizes: const <double>[_initialSize],
      builder: (BuildContext context, ScrollController scrollController) =>
          ScaffoldMessenger(
            key: widget.messengerKey,
            child: Scaffold(
              backgroundColor: Colors.transparent,
              body: entry == null
                  ? const SizedBox.shrink()
                  : Builder(
                      // 内部 Builder 让所有操作使用面板自带的 ScaffoldMessenger。
                      builder: (BuildContext inner) {
                        void onEdit() =>
                            unawaited(editTodoHabitFlow(inner, ref, entry));
                        final canRest =
                            !entry.ended && entry.progress.canRestOn(day);
                        return ListView(
                          controller: scrollController,
                          padding: const EdgeInsets.only(
                            bottom: AppSpacing.xxl,
                          ),
                          children: <Widget>[
                            _Header(
                              entry: entry,
                              day: day,
                              isToday: isToday,
                              onEdit: onEdit,
                              onToggleEnded: () => unawaited(
                                setTodoHabitEndedWithUndo(
                                  inner,
                                  ref,
                                  entry,
                                  ended: !entry.ended,
                                ),
                              ),
                              onDelete: () async {
                                if (await confirmDeleteTodoHabit(
                                  inner,
                                  entry,
                                )) {
                                  widget.onDelete();
                                }
                              },
                            ),
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 20,
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: <Widget>[
                                  const SizedBox(height: 20),
                                  ExpressiveEntrance(
                                    child: TodoHabitDetailLog(
                                      entry: entry,
                                      day: day,
                                      onResetToday: () =>
                                          setState(() => _day = null),
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  ExpressiveEntrance(
                                    delay: ExpressiveMotion.habitStagger,
                                    child: TodoHabitDetailStats(
                                      entry: entry,
                                      onEdit: onEdit,
                                    ),
                                  ),
                                  if (!entry.ended) ...<Widget>[
                                    const SizedBox(height: 16),
                                    _BottomActions(
                                      isToday: isToday,
                                      backfillOpen: _backfillOpen,
                                      canRest: canRest,
                                      onToggleBackfill: () => setState(
                                        () => _backfillOpen = !_backfillOpen,
                                      ),
                                      onRest: () => unawaited(
                                        restTodoHabit(ref, entry, day),
                                      ),
                                    ),
                                    HabitFold(
                                      open: _backfillOpen,
                                      child: Padding(
                                        padding: const EdgeInsets.only(top: 12),
                                        child: _BackfillDayStrip(
                                          today: today,
                                          day: day,
                                          onChanged: (DateTime next) =>
                                              _pickDay(
                                                next,
                                                today,
                                                scrollController,
                                              ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 10),
                                    Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 4,
                                      ),
                                      child: Text(
                                        context.l10n.todoHabitDetailFooterNote,
                                        textAlign: TextAlign.center,
                                        style: Theme.of(context)
                                            .textTheme
                                            .bodySmall
                                            ?.copyWith(
                                              fontSize: 12,
                                              height: 1.45,
                                              color: Theme.of(
                                                context,
                                              ).colorScheme.onSurfaceVariant,
                                            ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ],
                        );
                      },
                    ),
            ),
          ),
    );
  }
}

/// 页头：48dp 九瓣饼干徽章、名称与日期摘要、直接编辑铅笔与“更多”菜单。
class _Header extends StatelessWidget {
  const _Header({
    required this.entry,
    required this.day,
    required this.isToday,
    required this.onEdit,
    required this.onToggleEnded,
    required this.onDelete,
  });

  final TodoHabitEntry entry;
  final DateTime day;
  final bool isToday;
  final VoidCallback onEdit;
  final VoidCallback onToggleEnded;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = todoHabitColorsOf(entry, scheme);
    final summary = TodoHabitFormat.summary(l10n, entry.habit);
    final dateText = DateFormat.MMMd(l10n.localeName).format(day);
    final dayPart = isToday ? '${l10n.todoViewToday} $dateText' : dateText;
    final subtitle = entry.ended
        ? '$summary · ${l10n.todoHabitEndedLabel}'
        : '$summary · $dayPart';

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 4, 0),
      child: Row(
        children: <Widget>[
          HabitCookieBadge(
            size: 48,
            iconSize: 20,
            background: colors.container,
            foreground: colors.onContainer,
            icon: TodoHabitStyle.iconOf(entry.habit).data,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  entry.row.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    height: 1.25,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontSize: 13,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: l10n.todoHabitEdit,
            onPressed: onEdit,
            icon: FaIcon(
              FontAwesomeIcons.pen,
              size: 16,
              color: scheme.onSurfaceVariant,
            ),
          ),
          ExpressiveMenuButton(
            tooltip: l10n.todoMore,
            icon: FaIcon(
              FontAwesomeIcons.ellipsisVertical,
              size: 18,
              color: scheme.onSurfaceVariant,
            ),
            items: <Widget>[
              ExpressiveMenuItem(
                leadingIcon: const FaIcon(FontAwesomeIcons.pen),
                onPressed: onEdit,
                child: Text(l10n.commonEdit),
              ),
              ExpressiveMenuItem(
                leadingIcon: FaIcon(
                  entry.ended
                      ? FontAwesomeIcons.rotateLeft
                      : FontAwesomeIcons.flagCheckered,
                ),
                onPressed: onToggleEnded,
                child: Text(
                  entry.ended ? l10n.todoHabitResume : l10n.todoHabitEnd,
                ),
              ),
              ExpressiveMenuItem(
                leadingIcon: const FaIcon(FontAwesomeIcons.trashCan),
                destructive: true,
                onPressed: onDelete,
                child: Text(l10n.commonDelete),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _BottomActions extends StatelessWidget {
  const _BottomActions({
    required this.isToday,
    required this.backfillOpen,
    required this.canRest,
    required this.onToggleBackfill,
    required this.onRest,
  });

  final bool isToday;
  final bool backfillOpen;
  final bool canRest;
  final VoidCallback onToggleBackfill;
  final VoidCallback onRest;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final backfillBg = backfillOpen
        ? scheme.primary
        : scheme.secondaryContainer;
    final backfillFg = backfillOpen
        ? scheme.onPrimary
        : scheme.onSecondaryContainer;
    final restFg = canRest
        ? scheme.onSurface
        : scheme.onSurfaceVariant.withValues(alpha: 0.45);

    return Row(
      children: <Widget>[
        Expanded(
          child: HabitPressable(
            onTap: onToggleBackfill,
            minHeight: 48,
            borderRadius: 24,
            pressedRadius: 12,
            backgroundColor: backfillBg,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                FaIcon(
                  FontAwesomeIcons.calendarPlus,
                  size: 15,
                  color: backfillFg,
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    l10n.todoHabitBackfillAction,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelLarge?.copyWith(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                      color: backfillFg,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: HabitPressable(
            onTap: canRest ? onRest : null,
            minHeight: 48,
            borderRadius: 24,
            pressedRadius: 12,
            backgroundColor: Colors.transparent,
            border: Border.all(
              color: scheme.outline.withValues(alpha: canRest ? 1.0 : 0.35),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                FaIcon(FontAwesomeIcons.moon, size: 15, color: restFg),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    isToday
                        ? l10n.todoHabitRestTodayAction
                        : l10n.todoHabitRestAction,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelLarge?.copyWith(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                      color: restFg,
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

/// 可补记的最近 7 天（今天在最右，往左为前 7 天）。
class _BackfillDayStrip extends StatelessWidget {
  const _BackfillDayStrip({
    required this.today,
    required this.day,
    required this.onChanged,
  });

  final DateTime today;
  final DateTime day;
  final ValueChanged<DateTime> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final days = <DateTime>[
      for (var i = TodoHabitRules.backfillDays; i >= 0; i--)
        DateTime(today.year, today.month, today.day - i),
    ];
    return DesktopHorizontalScroll(
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        reverse: true,
        child: Row(
          children: <Widget>[
            for (final date in days)
              Padding(
                padding: const EdgeInsetsDirectional.only(end: AppSpacing.xs),
                child: ChoiceChip(
                  label: Text(
                    TodoHabitRules.dayIndex(date) ==
                            TodoHabitRules.dayIndex(today)
                        ? l10n.todoViewToday
                        : '${TodoLabels.weekdayName(l10n, date.weekday)} '
                              '${date.day}',
                  ),
                  selected:
                      TodoHabitRules.dayIndex(date) ==
                      TodoHabitRules.dayIndex(day),
                  onSelected: (_) => onChanged(date),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
