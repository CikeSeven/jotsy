import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../../app/theme/app_spacing.dart';
import '../../../app/theme/expressive_motion.dart';
import '../../../core/database/app_database.dart';
import '../../../core/services/app_service.dart';
import '../../home/widgets/home_hint_visibility_scope.dart';
import '../../widgets/app_modal/app_modal_bottom_sheet.dart';
import '../../widgets/expressive_entrance.dart';
import '../../widgets/expressive_menu/expressive_menu.dart';
import '../controllers/todo_habit_actions.dart';
import '../providers/todo_habit_providers.dart';
import '../providers/todo_providers.dart';
import '../viewmodels/todo_habit_board.dart';
import '../../../core/services/todo_reminders/todo_habit_format.dart';
import '../widgets/todo_habit_detail_log.dart';
import '../widgets/todo_habit_detail_stats.dart';
import '../widgets/todo_habit_reminder_fields.dart';
import '../widgets/todo_habit_tile.dart';
import '../widgets/todo_view_hero.dart';
import '../viewmodels/todo_habit_style.dart';

/// 打卡详情的可拖动底部面板（打开时占屏高 72%，上拉吸附到全屏）。
///
/// 打卡详情以记录与统计为核心，内容自上而下：
/// 名字与菜单（编辑 / 结束 / 删除）→ 大进度环、补记的日子、记一次的按钮与
/// 那天的记录（[TodoHabitDetailLog]）→ 连续、累计、完成率与热力图
/// （[TodoHabitDetailStats]）。
///
/// 面板内有自己的 [ScaffoldMessenger]：记一次的撤销提示弹在面板里。删除
/// 时先关面板，再在打开它的那一页弹可撤销提示。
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
  static const double _initialSize = 0.72;

  /// 补记的日子；null 为今天（跨零点时跟着换天）。
  DateTime? _day;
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

  @override
  Widget build(BuildContext context) {
    final board = ref.watch(todoHabitBoardProvider);
    final entry = board?.byId(widget.todoId);
    final today = ref.watch(todoTodayProvider);
    final day = _day ?? today;
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: _initialSize,
      minChildSize: 0.3,
      snap: true,
      snapSizes: const <double>[_initialSize],
      builder: (BuildContext context, ScrollController scrollController) =>
          ScaffoldMessenger(
            key: widget.messengerKey,
            child: Scaffold(
              backgroundColor: Colors.transparent,
              body: entry == null
                  ? const SizedBox.shrink()
                  : ListView(
                      controller: scrollController,
                      padding: const EdgeInsets.fromLTRB(
                        AppSpacing.l,
                        0,
                        AppSpacing.l,
                        AppSpacing.xxl,
                      ),
                      children: <Widget>[
                        // 菜单的回调用 Builder 的 context：它在面板自己的
                        // ScaffoldMessenger 之下，撤销提示弹在面板里。
                        Builder(
                          builder: (BuildContext inner) => _Header(
                            entry: entry,
                            onEdit: () =>
                                unawaited(editTodoHabitFlow(inner, ref, entry)),
                            onToggleEnded: () => unawaited(
                              setTodoHabitEndedWithUndo(
                                inner,
                                ref,
                                entry,
                                ended: !entry.ended,
                              ),
                            ),
                            onDelete: () async {
                              if (await confirmDeleteTodoHabit(inner, entry)) {
                                widget.onDelete();
                              }
                            },
                          ),
                        ),
                        const SizedBox(height: AppSpacing.l),
                        ExpressiveEntrance(
                          child: TodoHabitDetailLog(
                            entry: entry,
                            day: day,
                            onDayChanged: (DateTime next) => setState(
                              () => _day =
                                  TodoHabitRules.dayIndex(next) ==
                                      TodoHabitRules.dayIndex(today)
                                  ? null
                                  : next,
                            ),
                          ),
                        ),
                        const SizedBox(height: AppSpacing.l),
                        ExpressiveEntrance(
                          delay: ExpressiveMotion.beat,
                          child: TodoHabitDetailStats(entry: entry),
                        ),
                      ],
                    ),
            ),
          ),
    );
  }
}

/// 名字、一行摘要与“更多”菜单。已结束的打卡摘要后注明“已结束”。
class _Header extends StatelessWidget {
  const _Header({
    required this.entry,
    required this.onEdit,
    required this.onToggleEnded,
    required this.onDelete,
  });

  final TodoHabitEntry entry;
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
    final reminderSummary = formatHabitReminderSummary(context, entry.habit);
    return Row(
      children: <Widget>[
        TodoIconBlock(
          icon: TodoHabitStyle.iconOf(entry.habit).data,
          background: colors.container,
          foreground: colors.onContainer,
        ),
        const SizedBox(width: AppSpacing.m),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                entry.row.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
              Text(
                entry.ended
                    ? '$summary · ${l10n.todoHabitEndedLabel}'
                    : summary,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              if (reminderSummary != null)
                Text(
                  reminderSummary,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
            ],
          ),
        ),
        ExpressiveMenuButton(
          tooltip: l10n.todoMore,
          icon: const FaIcon(FontAwesomeIcons.ellipsisVertical, size: 18),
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
    );
  }
}
