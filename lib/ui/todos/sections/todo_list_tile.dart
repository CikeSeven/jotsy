import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../../app/theme/app_radii.dart';
import '../../../core/database/app_database.dart';
import '../../../core/services/app_platform.dart';
import '../../diaries/widgets/diary_swipe_action_item.dart';
import '../models/todo_settings.dart';
import '../widgets/todo_hover_actions.dart';
import '../widgets/todo_row_drag.dart';
import '../widgets/todo_tile.dart';
import '../widgets/todo_tile_meta.dart';
import '../widgets/todo_tile_context_menu.dart';
import 'todo_list_callbacks.dart';

/// 待办页列表里的一行：[TodoTile] 加上按平台的交互外壳。
///
/// - 手机：左右滑各自按设置（[TodoListRowState.swipeLeft] /
///   [TodoListRowState.swipeRight]）执行完成 / 恢复、改期、移到清单、更改
///   优先级、开始专注、删除或无操作；会移走行或重置状态的动作（完成 /
///   恢复、删除）滑出收起，弹出面板或打开页面的动作（改期、移到清单、更改
///   优先级、开始专注）松手即回调、这一行弹回原位；设为无操作的方向（以及
///   专注计时关着、已完成的行上的“开始专注”）不拦截拖动，留给首页
///   PageView 切页；
/// - 桌面：右键菜单；鼠标悬停时行尾浮出改期与删除（[TodoHoverActions]）；
///   按住拖动可把这一行（多选时是全部选中的）拖到左栏的今天、收集箱或清单
///   上（[TodoRowDraggable]）；键盘焦点行挂上 [TodoListRowState.cursorKey]；
/// - 读屏：整行挂着完成 / 恢复、改期、移到清单、更改优先级、删除动作（专注
///   计时开着时还有开始专注），与滑动和右键菜单等价。
///
/// 多选时不挂滑动、右键与读屏动作（点行只切换选中），桌面仍可拖动选中的。
class TodoListTile extends StatelessWidget {
  const TodoListTile({
    super.key,
    required this.row,
    required this.callbacks,
    required this.state,
    required this.today,
    required this.list,
    this.trailing,
    this.dueHint,
  });

  final TodoRow row;
  final TodoListCallbacks callbacks;
  final TodoListRowState state;
  final DateTime today;

  /// 行上显示的所在清单（跨清单的视图里）。
  final TodoListRow? list;
  final Widget? trailing;

  /// “接下来”里截止胶囊的附加说法（见 [TodoTile.dueHint]）。
  final TodoDueHint? dueHint;

  SwipeActionSpec? _swipeSpec(
    TodoSwipeAction action, {
    required ColorScheme scheme,
    required bool done,
  }) => switch (action) {
    TodoSwipeAction.complete => SwipeActionSpec(
      icon: done ? FontAwesomeIcons.rotateLeft : FontAwesomeIcons.check,
      actionColor: done ? scheme.secondaryContainer : scheme.primaryContainer,
      actionIconColor: done
          ? scheme.onSecondaryContainer
          : scheme.onPrimaryContainer,
      onSwiped: () => callbacks.onSwipeToggle(row),
    ),
    TodoSwipeAction.reschedule => SwipeActionSpec(
      icon: FontAwesomeIcons.calendarDay,
      actionColor: scheme.tertiaryContainer,
      actionIconColor: scheme.onTertiaryContainer,
      collapseOnSwipe: false,
      onSwiped: () => callbacks.onReschedule(row),
    ),
    TodoSwipeAction.moveToList => SwipeActionSpec(
      icon: FontAwesomeIcons.folderOpen,
      actionColor: scheme.secondaryContainer,
      actionIconColor: scheme.onSecondaryContainer,
      collapseOnSwipe: false,
      onSwiped: () => callbacks.onMoveToList(row),
    ),
    TodoSwipeAction.priority => SwipeActionSpec(
      icon: FontAwesomeIcons.solidFlag,
      actionColor: scheme.tertiaryContainer,
      actionIconColor: scheme.onTertiaryContainer,
      collapseOnSwipe: false,
      onSwiped: () => callbacks.onSetPriority(row),
    ),
    // 已完成的不专注：这一侧不拦截拖动。
    TodoSwipeAction.focus when done || !state.focusEnabled => null,
    TodoSwipeAction.focus => SwipeActionSpec(
      icon: FontAwesomeIcons.stopwatch,
      actionColor: scheme.primary,
      actionIconColor: scheme.onPrimary,
      collapseOnSwipe: false,
      onSwiped: () => callbacks.onFocus(row),
    ),
    TodoSwipeAction.delete => SwipeActionSpec(
      icon: FontAwesomeIcons.trashCan,
      actionColor: scheme.errorContainer,
      actionIconColor: scheme.onErrorContainer,
      onSwiped: () => callbacks.onDelete(row),
    ),
    TodoSwipeAction.none => null,
  };

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final done = row.completedAt != null;
    final selecting = state.selectionMode;
    final selected = selecting
        ? state.selected.contains(row.todoId)
        : state.highlightedId == row.todoId;
    Widget child = TodoTile(
      row: row,
      today: today,
      list: list,
      trailing: trailing,
      dueHint: dueHint,
      selectionMode: selecting,
      selected: selected,
      onToggle: () => callbacks.onToggle(row),
      onTap: () => callbacks.onTap(row),
      onLongPress: () => callbacks.onLongPress(row),
      stepsExpanded: state.expandedSteps.contains(row.todoId),
      onToggleSteps: () => callbacks.onToggleSteps(row),
      onToggleStep: (TodoStep step) => callbacks.onToggleStep(row, step),
      semanticActions: <CustomSemanticsAction, VoidCallback>{
        CustomSemanticsAction(
          label: done ? l10n.todoMarkUndone : l10n.todoMarkDone,
        ): () =>
            callbacks.onSwipeToggle(row),
        CustomSemanticsAction(label: l10n.todoReschedule): () =>
            callbacks.onReschedule(row),
        CustomSemanticsAction(label: l10n.todoSwipeActionMoveToList): () =>
            callbacks.onMoveToList(row),
        CustomSemanticsAction(label: l10n.todoSwipeActionPriority): () =>
            callbacks.onSetPriority(row),
        if (state.focusEnabled && !done)
          CustomSemanticsAction(label: l10n.todoFocusAction): () =>
              callbacks.onFocus(row),
        CustomSemanticsAction(label: l10n.commonDelete): () =>
            callbacks.onDelete(row),
      },
    );
    if (AppPlatform.isDesktop) {
      final dragged = selecting && state.selected.contains(row.todoId)
          ? state.selected.toList()
          : <String>[row.todoId];
      final cursorKey = state.cursorKey;
      if (cursorKey != null && state.highlightedId == row.todoId) {
        child = KeyedSubtree(key: cursorKey, child: child);
      }
      if (!selecting) {
        child = TodoHoverActions(
          endInset: trailing == null ? 0 : 48,
          actions: <TodoHoverAction>[
            if (!done)
              TodoHoverAction(
                icon: FontAwesomeIcons.calendarDay,
                tooltip: l10n.todoReschedule,
                onPressed: () => callbacks.onReschedule(row),
              ),
            TodoHoverAction(
              icon: FontAwesomeIcons.trashCan,
              tooltip: l10n.commonDelete,
              onPressed: () => callbacks.onDelete(row),
            ),
          ],
          child: child,
        );
        child = TodoTileContextMenu(
          done: done,
          onToggle: () => callbacks.onSwipeToggle(row),
          onReschedule: () => callbacks.onReschedule(row),
          onMoveToList: () => callbacks.onMoveToList(row),
          onDelete: () => callbacks.onDelete(row),
          child: child,
        );
      }
      if (selecting && !dragged.contains(row.todoId)) return child;
      return TodoRowDraggable(
        payload: TodoDragPayload(ids: dragged, title: row.title),
        child: child,
      );
    }
    final endAction = _swipeSpec(state.swipeLeft, scheme: scheme, done: done);
    final startAction = _swipeSpec(
      state.swipeRight,
      scheme: scheme,
      done: done,
    );
    if (endAction == null && startAction == null) return child;
    // 按 updated_at 换 key：滑出后组件一直保持收起，重复待办侧滑完成后
    // 推到下一次、仍留在原位（清单 / 全部视图）时要换一个新的，不然这一行
    // 一直是 0 高。
    return DiarySwipeActionItem(
      key: ValueKey<DateTime>(row.updatedAt),
      diaryId: row.todoId,
      enabled: !selecting,
      borderRadius: AppRadii.input,
      endAction: endAction,
      startAction: startAction,
      // 设为无操作的方向不拦截拖动，留给首页 PageView 左右切换 Tab。
      releaseStartDrags: true,
      releaseEndDrags: true,
      child: child,
    );
  }
}
