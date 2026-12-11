part of 'todos_page.dart';

/// 待办页的视图与导航：当前视图、新建的预填、换视图（经 [TodoViewSwitch]
/// 先退场再换）、新建 / 管理清单与打开详情。
extension _TodosPageViews on _TodosPageState {
  List<TodoListRow> get _lists =>
      ref.read(todoListsProvider).value ?? const <TodoListRow>[];

  /// 当前视图；清单被删掉（本机或同步）时回到“接下来”。
  TodoView _effectiveView(List<TodoListRow>? lists) {
    final view = _view ?? ref.read(todoSettingsProvider).defaultView;
    final listId = view.listId;
    if (listId != null &&
        lists != null &&
        !lists.any((list) => list.listId == listId)) {
      return TodoView.next;
    }
    return view;
  }

  /// 刚出现的行（[TodoAppearanceTracker.appearing]）落在折着的“没有日期” /
  /// “稍后出现”里时，把那一组记为展开（页面临时状态，在构建中直接改、不另
  /// 触发重建）；改了返回 true，由调用方重新取分组。
  bool _unfoldForAppearing(List<TodoGroup> groups) {
    final appearing = _appearance.appearing;
    if (appearing.isEmpty) return false;
    var changed = false;
    for (final group in groups) {
      if (!isFoldedByDefaultTodoGroup(group.kind) ||
          !isTodoGroupCollapsed(group, _collapsed)) {
        continue;
      }
      if (group.rows.any((TodoRow row) => appearing.contains(row.todoId))) {
        _collapsed.add(group.key);
        changed = true;
      }
    }
    return changed;
  }

  TodoQuickAddPreset _presetFor(TodoView view) {
    final settings = ref.read(todoSettingsProvider);
    return TodoQuickAddPreset(
      listId: view.createListId(settings.defaultListId),
      dueDate: view.presetsToday ? ref.read(todoTodayProvider) : null,
      priority: view.presetsHighPriority
          ? TodoPriority.high
          : TodoPriority.none,
      tags: view.presetTags,
    );
  }

  /// 新建：打卡视图里建打卡，其余视图按视图预填建待办。
  Future<void> _create() async {
    final view = _effectiveView(ref.read(todoListsProvider).value);
    if (view.smart == TodoSmartView.habits) {
      await createTodoHabitFlow(context, ref);
      return;
    }
    await showTodoQuickAddSheet(context, preset: _presetFor(view));
  }

  /// 选了视图 [next]：旧列表退场、换成新视图、新列表错峰入场（左栏与视图
  /// 面板立即标出新的选中）。
  void _select(TodoView next) {
    _selection.clear();
    final current = _effectiveView(_lists);
    if (next == current && _viewSwitch.target == null) return;
    unawaited(
      _viewSwitch.switchTo(
        context,
        next,
        direction: TodoViewSwitch.directionOf(current, next, _lists),
      ),
    );
    _update(() {});
  }

  /// 列表看不见的那一帧换成 [view]（[TodoViewSwitch] 回调）。
  void _applyView(TodoView view) {
    if (!mounted) return;
    final from = _effectiveView(_lists);
    _update(() {
      _titleDirection = TodoViewSwitch.directionOf(from, view, _lists);
      _view = view;
      _reorder.clear();
    });
  }

  Future<void> _createList() async {
    final id = await createTodoListFlow(context, ref);
    if (id != null && mounted) _select(TodoView.list(id));
  }

  Future<void> _openCurrentViewSheet() => _openViewSheet(
    _viewSwitch.target ?? _effectiveView(ref.read(todoListsProvider).value),
  );

  Future<void> _openViewSheet(TodoView current) async {
    if (_viewSheetOpen || !mounted) return;
    _viewSheetOpen = true;
    final TodoViewSheetResult? result;
    try {
      result = await showTodoViewSheet(context, current: current);
    } finally {
      _viewSheetOpen = false;
    }
    if (!mounted || result == null) return;
    switch (result) {
      case TodoViewPicked(:final view):
        _select(view);
      case TodoViewCreateList():
        await _createList();
      case TodoViewManageLists():
        await openTodoListsManage(context);
      case TodoViewManageTags():
        await openTodoTagsManage(context);
    }
  }

  void _openDetail(TodoRow row) {
    if (_threePane) {
      _update(() => _detailId = row.todoId);
    } else {
      unawaited(openTodoDetail(context, row.todoId));
    }
  }

  /// 桌面：页面的键盘焦点节点接住方向键等（见 [TodoKeyboardActions]）；点到
  /// 列表里任何地方先把焦点交给它（点进输入框时随后由输入框接过去）。
  Widget _withKeyboard(Widget child) {
    final callbacks = buildTodoPageCallbacks(
      context: context,
      ref: ref,
      selection: _selection,
      queue: _queue,
      reorder: _reorder,
      undo: _completionUndo,
      openDetail: _openDetail,
      onToggleSteps: (_) {},
      visibleRows: () => _visibleRows,
    );
    final actions = TodoKeyboardActions(
      move: (int delta) {
        _cursor.move(_visibleRows, delta);
        // 宽窗口详情栏开着时跟着焦点行换。
        final id = _cursor.id;
        if (_threePane && _detailId != null && id != null) {
          _update(() => _detailId = id);
        }
        WidgetsBinding.instance.addPostFrameCallback(
          (_) => _cursor.reveal(context, delta),
        );
      },
      toggle: () => _onCursor(callbacks.onToggle),
      open: () => _onCursor(_openDetail),
      delete: () => _onCursor(callbacks.onDelete),
      reschedule: () => _onCursor(callbacks.onReschedule),
      selectView: _select,
      focus: ref.read(appFeaturesProvider).todoFocusEnabled
          ? () => _onCursor(
              (TodoRow row) => unawaited(startTodoFocus(context, ref, row)),
            )
          : null,
      escape: () {
        if (_selection.active) {
          _selection.clear();
        } else if (_threePane && _detailId != null) {
          _update(() => _detailId = null);
        } else if (_cursor.id != null) {
          _cursor.clear();
        } else {
          return false;
        }
        return true;
      },
    );
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) {
        if (!_keys.hasFocus) _keys.requestFocus();
      },
      child: Focus(
        focusNode: _keys,
        includeSemantics: false,
        onKeyEvent: (FocusNode node, KeyEvent event) =>
            // 只在页面自己拿着焦点时处理：输入框里的按键归输入框。
            node.hasPrimaryFocus
            ? actions.handle(event)
            : KeyEventResult.ignored,
        child: child,
      ),
    );
  }

  void _onCursor(ValueChanged<TodoRow> action) {
    final row = _cursor.rowIn(_visibleRows);
    if (row != null) action(row);
  }
}
