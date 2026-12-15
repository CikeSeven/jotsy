part of 'package:node_diary/ui/diaries/pages/edit_diary_page.dart';

/// 阅读式编辑的退出门禁。只刷新 PopScope，不因保存、选区或面板变化换掉
/// child，避免销毁编辑器、播放器与输入法连接。退出动作仍由持久化流程处理。
extension _EditDiaryPopScope on _EditDiaryPageState {
  /// 已经开始的 Cupertino 手势松手时会直接 pop，不会再咨询 canPop。
  /// 若此时输入法又提交了内容，用一条临时本地历史消费本次 pop，恢复整页；
  /// 用户自行取消手势时立即撤掉，不能吞掉下一次正常返回。
  void _guardSwipeInProgress() {
    final dragging = _backGesture;
    // 同时监听手势开始和落盘确认的撤销，覆盖输入先于本帧 PopScope 刷新的情况。
    if (dragging == null ||
        !dragging.value ||
        _controller._editAutoSave.confirmedSaved.value ||
        !_isActivePage) {
      return;
    }
    final route = ModalRoute.of(context);
    if (route == null || !route.isCurrent || route.willHandlePopInternally) {
      return;
    }
    late final LocalHistoryEntry guard;
    void removeWhenDone() {
      if (!dragging.value) guard.remove();
    }

    guard = LocalHistoryEntry(
      impliesAppBarDismissal: false,
      onRemove: () {
        dragging.removeListener(removeWhenDone);
        if (dragging.value) route.handleUpdateBackGestureProgress(progress: 1);
      },
    );
    dragging.addListener(removeWhenDone);
    route.addLocalHistoryEntry(guard);
  }

  Widget _buildExitScope(
    BuildContext context, {
    required bool publishOnLeave,
    required Widget child,
  }) {
    final active = DiaryEditActiveScope.isActiveOf(context);
    final iosEditor = AppPlatform.isIOS && _isEditEntry;

    Widget scope(bool canPop) => PopScope(
      // 同一路由换篇期间，滑出的旧页不能再次询问或处理返回。
      canPop: !active || canPop,
      onPopInvokedWithResult: (didPop, result) {
        if (!active) return;
        if (!didPop) {
          unawaited(_controller.attemptExit());
        } else if (_isCreateEntry) {
          unawaited(_controller.flushCreateDraft());
        } else if (iosEditor && canPop) {
          // 侧滑不经过 attemptExit，仍要在下层预览恢复前同步滚动锚点。
          _controller._recordScrollBeforeLeaving();
        }
      },
      child: child,
    );

    if (!iosEditor) {
      return scope(
        !_isEditEntry &&
            !_bottomPanelOpen &&
            !publishOnLeave &&
            !_contentController.blockSelection.isActive &&
            !_findOpen,
      );
    }

    // iOS 在手指落下时就决定是否接受侧滑，拦截后不会再回调 attemptExit。
    // 只有不用补存、询问或先收起页内交互时才把手势交给系统路由。
    return ListenableBuilder(
      listenable: Listenable.merge([
        _controller._editAutoSave.confirmedSaved,
        _titleController,
        _sourceController,
        _contentController.state.selectionNotifier,
        _contentController.blockSelection.active,
        _readingToc.cardOpen,
        _toolbarPanelExtent,
        _aiActivities,
        _readingExport,
      ]),
      builder: (_, _) => scope(_canSwipeBack),
    );
  }

  bool get _canSwipeBack =>
      _initialized &&
      _mindMapSession == null &&
      !_saving &&
      _controller._editAutoSave.confirmedSaved.value &&
      !_readingToc.cardOpen.value &&
      !_contentController.blockSelection.isActive &&
      !_findOpen &&
      !_bottomPanelOpen &&
      !_metaPanelOpen &&
      _toolbarPanelExtent.value == 0 &&
      !_mediaImportController.isBusy &&
      !_sourceImportLocked &&
      !_aiBusy &&
      _aiActivities.value.isEmpty &&
      !_readingExport.busy &&
      _titleController.selection.isCollapsed &&
      _titleController.value.composing.isCollapsed &&
      (_sourceMode
          ? _sourceController.selection.isCollapsed &&
                _sourceController.value.composing.isCollapsed
          : _contentController.state.selection?.isCollapsed != false);
}
