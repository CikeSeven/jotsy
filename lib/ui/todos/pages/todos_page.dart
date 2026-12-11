import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../../app/theme/app_breakpoints.dart';
import '../../../core/database/app_database.dart';
import '../../../core/services/app_platform.dart';
import '../../../core/services/app_service.dart';
import '../../home/widgets/home_bar/home_chrome_scope.dart';
import '../../settings/providers/app_features_provider.dart';
import '../../settings/providers/day_start_settings_provider.dart';
import '../../home/widgets/home_bar/home_top_bar_surface.dart';
import '../../widgets/list_make_room.dart';
import '../../widgets/page_header.dart';
import '../../widgets/width_layout_builder.dart';
import '../controllers/todo_actions.dart';
import '../controllers/todo_appearance_tracker.dart';
import '../controllers/todo_completion_queue.dart';
import '../controllers/todo_completion_undo.dart';
import '../controllers/todo_focus_flow.dart';
import '../controllers/todo_habit_actions.dart';
import '../controllers/todo_keyboard.dart';
import '../controllers/todo_list_actions.dart';
import '../controllers/todo_navigation.dart';
import '../controllers/todo_page_rows.dart';
import '../controllers/todo_page_selection.dart';
import '../controllers/todo_reorder.dart';
import '../controllers/todo_section_actions.dart';
import '../controllers/todo_view_switch.dart';
import '../models/todo_settings.dart';
import '../models/todo_view.dart';
import '../providers/todo_habit_providers.dart';
import '../providers/todo_providers.dart';
import '../providers/todo_reminder_providers.dart';
import '../sections/todo_list_callbacks.dart';
import '../sections/todo_selection_bar.dart';
import '../sections/todo_view_sheet.dart';
import '../sections/todos_page_frame.dart';
import '../sections/todos_page_header.dart';
import '../sections/todos_page_list.dart';
import '../sections/todos_page_menu.dart';
import '../sections/todos_wide_layout.dart';
import '../viewmodels/todo_groups.dart';
import '../viewmodels/todo_list_entries.dart';
import '../viewmodels/todo_list_model.dart';
import '../widgets/todo_labels.dart';
import '../widgets/todo_day_plan_sheet.dart';
import '../widgets/todo_quick_add_sheet.dart';
import '../widgets/todo_row_drag.dart';
import '../widgets/todo_sidebar.dart';

part 'todos_page_views.dart';

/// 待办 Tab。
///
/// 页面职责（AGENTS §3：页面只装配）：
/// - 订阅未完成 / 已完成的待办、清单、清单进度与待办偏好；
/// - 持有页面临时状态：当前视图（初始取“打开时显示”）、折叠的分组、多选、
///   勾选后正在收起的行（[TodoCompletionQueue]）、刚出现的行、内联新建是否
///   在输入、宽窗口详情栏正在看的那一条、拖动排序（[TodoReorder]）；
/// - 动效：列表数据变化时各项滑到新位置（[MakeRoomController]，按整个滚动
///   视图的坐标记位置，跨组也能滑），切换视图时旧列表退场、新列表错峰入场
///   （[TodoViewSwitch]），页头标题朝同一方向滑换；
/// - “今天”取 [todoTodayProvider]（跨零点自动换到新的一天），回到前台时
///   校正一次；
/// - 窄窗口：页头标题“今天 ▾”点开视图面板（[showTodoViewSheet]），列表
///   顶部是概览卡；宽窗口（≥1024）：左栏视图与清单，可用宽度够时右侧再
///   加详情栏（点开待办放进去），不够时弹底部面板；
/// - 分组与列表项交给 [TodoListModelCache]（同一份数据不重算），sliver 交给
///   [buildTodosPageList]；行的交互在 [buildTodoPageCallbacks]，勾选、删除、
///   批量操作的流程在 controllers。
///
/// 新建入口在首页的 FAB（只在待办 Tab 出现，经 [onCreateActionChanged] 注册
/// 本页的新建动作：按当前视图预先带上清单 / 今天 / 高优先级；长按时经
/// [onOpenViewsActionChanged] 弹出切换视图面板），列表末尾另有内联新建。
/// 多选时经 [onSelectionModeChanged] 告诉首页：隐藏新建入口，返回键交给
/// 本页退出多选。
class TodosPage extends ConsumerStatefulWidget {
  const TodosPage({
    super.key,
    this.onCreateActionChanged,
    this.onOpenViewsActionChanged,
    this.onSelectionModeChanged,
  });

  final ValueChanged<Future<void> Function()?>? onCreateActionChanged;
  final ValueChanged<Future<void> Function()?>? onOpenViewsActionChanged;
  final ValueChanged<bool>? onSelectionModeChanged;

  @override
  ConsumerState<TodosPage> createState() => _TodosPageState();
}

class _TodosPageState extends ConsumerState<TodosPage>
    with TickerProviderStateMixin {
  TodoView? _view;
  final Set<String> _collapsed = <String>{};

  late final TodoReorder _reorder = TodoReorder(onChanged: _rebuild);
  late final TodoCompletionQueue _queue = TodoCompletionQueue(
    onChanged: _rebuild,
    undo: _completionUndo,
  );
  late final TodoCompletionUndo _completionUndo = TodoCompletionUndo(
    todayOf: () => ref.read(todoTodayProvider),
  );

  /// 步骤就地展开的行。
  final Set<String> _expandedSteps = <String>{};
  late final TodoPageSelection _selection = TodoPageSelection(
    onChanged: (bool selecting) {
      if (!mounted) return;
      setState(() {});
      widget.onSelectionModeChanged?.call(selecting);
    },
  );

  /// 页面打开时已有的待办；之后才出现的（新建、同步来的）展开进场。
  final TodoAppearanceTracker _appearance = TodoAppearanceTracker();
  bool _inlineEditing = false;

  /// 视图面板是否已展开：避免点页头标题与长按新建待办并发叠开两层面板。
  bool _viewSheetOpen = false;

  /// 内联新建按视图各用一把 GlobalKey：组的增减会让它在 sliver 列表里换位置
  /// （空列表时在空状态之上，有组后在最后一组未完成之后，上面多出一组也会
  /// 挪），普通 key 只在同级之间对应，换了位置就重建——输入框失焦、键盘收起、
  /// 打到一半的字丢掉，在空视图里记第一条时尤其明显。换视图时换一把，预填与
  /// 输入框跟着视图走。
  final Map<String, GlobalKey> _inlineAddKeys = <String, GlobalKey>{};

  /// 宽窗口详情栏正在看的那一条；[_threePane] 为当前布局能否放详情栏。
  String? _detailId;
  bool _threePane = false;

  late final MakeRoomController _makeRoom = MakeRoomController(
    vsync: this,
    acrossSlivers: true,
  );
  late final TodoViewSwitch _viewSwitch = TodoViewSwitch(
    vsync: this,
    onSwap: _applyView,
  );

  /// 上一次换视图的方向：页头标题朝这边滑换。
  int _titleDirection = 0;
  final TodoListModelCache _model = TodoListModelCache();

  /// 桌面的键盘焦点行与它的焦点节点（见 [TodoKeyboardCursor]）。
  late final TodoKeyboardCursor _cursor = TodoKeyboardCursor(
    onChanged: _rebuild,
  );
  final FocusNode _keys = FocusNode(
    debugLabel: 'todos_keyboard',
    skipTraversal: true,
  );

  /// 当前列表里的行（按显示顺序），键盘与 Shift 连选用。
  List<TodoRow> _visibleRows = const <TodoRow>[];

  /// 回到前台时校正“今天”：零点的计时器在后台可能被系统推迟或冻结。
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    widget.onCreateActionChanged?.call(_create);
    widget.onOpenViewsActionChanged?.call(_openCurrentViewSheet);
    if (AppPlatform.isDesktop) {
      // 打开待办 Tab 即可用方向键：页面的键盘焦点节点先拿到焦点（首页的
      // 快捷键在外层，按键照样冒泡过去）。
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _keys.requestFocus();
      });
    }
    _lifecycle = AppLifecycleListener(
      onResume: () => ref.read(todoTodayProvider.notifier).refresh(),
    );
    // 点每日摘要通知：首页切过来并要求换到“今天”（本页还没建好时请求先到，
    // fireImmediately 接住）。换视图要用到布局与动效，消费请求也不能在
    // 构建中改 provider，都放到帧后。
    ref.listenManual<TodoView?>(todoViewRequestProvider, (_, TodoView? view) {
      if (view == null) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ref.read(todoViewRequestProvider.notifier).consume();
        _select(view);
      });
    }, fireImmediately: true);
  }

  @override
  void dispose() {
    widget.onCreateActionChanged?.call(null);
    widget.onOpenViewsActionChanged?.call(null);
    // 卸载时树已锁定，首页的 setState 放到帧后（功能关闭时本页带着多选被
    // 卸掉，首页不能一直以为还在多选、藏着新建入口）。
    final onSelectionModeChanged = widget.onSelectionModeChanged;
    if (_selection.active && onSelectionModeChanged != null) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => onSelectionModeChanged(false),
      );
    }
    _reorder.dispose();
    _queue.dispose();
    _lifecycle.dispose();
    _keys.dispose();
    _viewSwitch.dispose();
    _makeRoom.dispose();
    super.dispose();
  }

  void _rebuild() {
    if (mounted) setState(() {});
  }

  /// 给 [_TodosPageViews] 用的 setState（扩展里不能直接调受保护的成员）。
  void _update(VoidCallback fn) => setState(fn);

  AppDatabase get _db => ref.read(appDatabaseProvider);

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final open = ref.watch(openTodosProvider).value;
    final completed = ref.watch(completedTodosProvider).value;
    final listsValue = ref.watch(todoListsProvider).value;
    final lists = listsValue ?? const <TodoListRow>[];
    final progress =
        ref.watch(todoListProgressProvider).value ??
        const <String?, TodoListProgress>{};
    final settings = ref.watch(todoSettingsProvider);
    final view = _effectiveView(listsValue);
    final today = ref.watch(todoTodayProvider);
    if (open != null) {
      _queue.prune(open);
      _reorder.settle(open);
    }
    _appearance.track(open, completed);
    // 收集箱与清单按拖动顺序排时，拖动后先用本地顺序。
    final manualOrder =
        view.isSingleList && settings.sort == TodoSortMode.manual;

    final headerHeight =
        MediaQuery.paddingOf(context).top + PageHeader.contentHeight;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final listsById = <String, TodoListRow>{
      for (final list in lists) list.listId: list,
    };
    final habitBoard = ref.watch(todoHabitBoardProvider);
    final todoBoundary = ref.watch(todoDayBoundaryProvider);
    final habitsRemaining = ref.watch(todoHabitRemainingTodayProvider);
    final counts = <TodoSmartView, int>{
      if (open != null)
        ...todoSmartViewCounts(open, today, repeatLead: settings.repeatLead),
      TodoSmartView.habits: ?habitsRemaining,
    };
    TodoListModel? resolveModel() => open == null || completed == null
        ? null
        : _model.resolve(
            view: view,
            open: open,
            completed: completed,
            lists: lists,
            sort: settings.sort,
            showCompleted: settings.showCompleted,
            today: today,
            boundary: todoBoundary,
            localOrder: manualOrder ? _reorder.order : null,
            applyLocalOrder: _reorder.apply,
            localSections: manualOrder
                ? _reorder.sections
                : const <String, String?>{},
            collapsed: _collapsed,
            repeatLead: settings.repeatLead,
          );
    var model = resolveModel();
    // 刚出现的一条（多是刚新建的没有日期的待办）落进默认折着的组时把那一组
    // 展开，否则回车后它像没建成一样看不见。
    if (model != null && _unfoldForAppearing(model.groups)) {
      model = resolveModel();
    }
    final groups = model?.groups;
    final visibleRows = <TodoRow>[
      for (final group in groups ?? const <TodoGroup>[]) ...group.rows,
    ];
    _selection.retain(visibleRows);
    _visibleRows = visibleRows;

    Widget list(double width, {required bool wide}) => buildTodosPageList(
      context: context,
      view: view,
      today: today,
      boundary: todoBoundary,
      groups: groups,
      entries: model?.entries,
      open: open,
      completed: completed,
      counts: counts,
      listsById: listsById,
      progress: progress,
      wide: wide,
      width: width,
      topInset: wide ? 0 : headerHeight + kHomeTopContentGap,
      bottomInset: bottomInset,
      inlineEditing: _inlineEditing,
      reorderable: manualOrder && !_selection.active,
      collapsed: _collapsed,
      onToggleCollapsed: (String key) => setState(
        () => _collapsed.contains(key)
            ? _collapsed.remove(key)
            : _collapsed.add(key),
      ),
      rowState: TodoListRowState(
        selectionMode: _selection.active,
        selected: _selection.ids,
        leaving: _queue.leaving.toSet(),
        appearing: _appearance.appearing,
        highlightedId: _cursor.id ?? (_threePane ? _detailId : null),
        cursorKey: _cursor.id == null ? null : _cursor.rowKey,
        expandedSteps: _expandedSteps,
        swipeLeft: settings.swipeLeft,
        swipeRight: settings.swipeRight,
        focusEnabled: ref.watch(
          appFeaturesProvider.select((features) => features.todoFocusEnabled),
        ),
      ),
      callbacks: buildTodoPageCallbacks(
        context: context,
        ref: ref,
        selection: _selection,
        queue: _queue,
        reorder: _reorder,
        undo: _completionUndo,
        openDetail: _openDetail,
        visibleRows: () => _visibleRows,
        sections: switch (view.listId) {
          final String id when listsById[id] != null =>
            buildTodoSectionCallbacks(
              context: context,
              ref: ref,
              listId: id,
              sections: TodoSections.ofList(listsById[id]!.metadata),
              reorder: _reorder,
              preset: () => _presetFor(view),
            ),
          _ => null,
        },
        onToggleSteps: (TodoRow row) => setState(
          () =>
              _expandedSteps.remove(row.todoId) ||
              _expandedSteps.add(row.todoId),
        ),
      ),
      inlinePreset:
          view.smart == TodoSmartView.completed ||
              view.smart == TodoSmartView.habits
          ? null
          : _presetFor(view),
      inlineAddKey: _inlineAddKeys.putIfAbsent(
        view.key,
        () => GlobalKey(debugLabel: 'todo_inline_add_${view.key}'),
      ),
      onInlineEditingChanged: (bool editing) {
        if (mounted && editing != _inlineEditing) {
          setState(() => _inlineEditing = editing);
        }
      },
      onEditList: view.listId == null || listsById[view.listId] == null
          ? null
          : () => unawaited(
              editTodoListFlow(context, ref, listsById[view.listId]!),
            ),
      makeRoom: _makeRoom,
      switchMotion: _viewSwitch.motion,
      onPlanToday: () => unawaited(showTodoDayPlanSheet(context)),
      onOpenHabits: () => _select(const TodoView.smart(TodoSmartView.habits)),
      onOpenAchievements: () => unawaited(openTodoAchievementsPage(context)),
      habitCount: habitBoard?.todayCount,
      hasActiveHabits: habitBoard?.active.isNotEmpty ?? false,
      onPickDay: (DateTime day) => unawaited(
        showTodoQuickAddSheet(
          context,
          preset: TodoQuickAddPreset(
            listId: view.createListId(settings.defaultListId),
            dueDate: day,
          ),
        ),
      ),
      onDropOnDay: AppPlatform.isDesktop
          ? (DateTime day, TodoDragPayload payload) => unawaited(
              dropTodosOnDay(context, ref, day: day, payload: payload),
            )
          : null,
    );

    // 按页面实际可用宽度（扣掉左右安全区）分档：窄窗口单栏，宽窗口左栏 +
    // 列表 (+ 详情栏)。
    Widget layout(double width) {
      if (width < AppBreakpoints.expanded) {
        _threePane = false;
        return list(width, wide: false);
      }
      _threePane = TodosWideLayout.canShowPane(width);
      return TodosWideLayout(
        width: width,
        topInset: headerHeight + kHomeTopContentGap,
        detailId: _detailId,
        sidebar: TodoSidebar(
          // 退场途中就标出新选的视图。
          view: _viewSwitch.target ?? view,
          lists: lists,
          counts: counts,
          progress: progress,
          onSelected: _select,
          onDrop: AppPlatform.isDesktop
              ? (TodoView target, TodoDragPayload payload) => unawaited(
                  dropTodosOnView(
                    context,
                    ref,
                    target: target,
                    payload: payload,
                    selection: _selection,
                  ),
                )
              : null,
          onCreateList: () => unawaited(_createList()),
          onManageLists: () => unawaited(openTodoListsManage(context)),
          tags: ref.watch(todoTagsProvider).value ?? const <TodoTagUsage>[],
          onManageTags: () => unawaited(openTodoTagsManage(context)),
        ),
        list: (double listWidth) => list(listWidth, wide: true),
        onCloseDetail: () => setState(() => _detailId = null),
        onOpenDetail: (String id) => setState(() => _detailId = id),
        onDeleteDetail: (String id) {
          setState(() => _detailId = null);
          unawaited(deleteTodoWithUndo(context, _db, id));
        },
      );
    }

    final selecting = _selection.active;
    final listId = view.listId;
    return WidthLayoutBuilder(
      builder: (BuildContext context, double fullWidth) {
        final width = fullWidth - MediaQuery.paddingOf(context).horizontal;
        final frame = TodosPageFrame(
          selecting: selecting,
          onExitSelection: _selection.clear,
          bottomInset: bottomInset,
          body: layout(width),
          header: TodosPageHeader(
            view: view,
            title: TodoLabels.viewName(
              l10n,
              view,
              listsById.values,
              missing: l10n.navTodos,
            ),
            titleDirection: _titleDirection,
            narrow: width < AppBreakpoints.expanded,
            wideShell: HomeChromeScope.wideShellOf(context),
            settings: settings,
            completedInView: completed == null
                ? 0
                : countCompletedInView(view, completed),
            list: listId == null ? null : listsById[listId],
            onOpenViews: () => unawaited(_openCurrentViewSheet()),
            onCreate: () => unawaited(_create()),
            selection: selecting
                ? TodosHeaderSelection(
                    count: _selection.ids.length,
                    allSelected: _selection.containsAll(visibleRows),
                    onToggleAll: () => _selection.toggleAll(visibleRows),
                    onClose: _selection.clear,
                  )
                : null,
          ),
          actionBar: selecting
              ? buildTodoSelectionActionBar(
                  context,
                  ref,
                  selection: _selection,
                  rows: visibleRows,
                  today: today,
                  sections: listId == null || listsById[listId] == null
                      ? const <TodoSection>[]
                      : TodoSections.ofList(listsById[listId]!.metadata),
                )
              : null,
        );
        return AppPlatform.isDesktop ? _withKeyboard(frame) : frame;
      },
    );
  }
}
