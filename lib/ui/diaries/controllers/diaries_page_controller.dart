// ignore_for_file: library_private_types_in_public_api, invalid_use_of_protected_member

part of 'package:node_diary/ui/diaries/pages/diaries_page.dart';

/// 日记列表页业务控制器。
///
/// 职责边界：
/// - 处理页面事件与业务流程（搜索、筛选、归档、删除、导航）；
/// - 与 Provider/数据库交互；
/// - 不直接构建任何 UI 组件。
class DiariesPageController {
  DiariesPageController(
    this._state, {
    required this.feedback,
    required this.transitionCoordinator,
  });

  /// 页面状态对象。
  ///
  /// 该控制器是“事件编排层”，所有用户交互最终都会回写到这个 state。
  final _DiariesPage _state;

  /// 统一处理弹窗/SnackBar 的反馈层，避免流程代码到处散落提示逻辑。
  final DiariesPageFeedback feedback;

  /// 列表过渡协调器，集中控制筛选切换和项目删改时的过渡动画节奏。
  final DiaryListTransitionCoordinator transitionCoordinator;

  /// 退出多选（取消按钮、系统返回）：选中为空但仍在多选（取消全选后）时
  /// 同样退出。
  void clearSelection() {
    if (!_state._isSelectionMode) {
      return;
    }
    _state.setState(_state._resetSelection);
  }

  /// 打开独立搜索页。
  ///
  /// 使用淡入覆盖式路由，弱化“页面跳转”感，保持同场景搜索体验。
  /// 在日记本里时带上这本作为搜索范围（搜索页里可移除）。
  void openSearchPage() {
    final selectedTagIds = <int>{
      ..._state.ref.read(diaryFilterProvider).selectedTagIds,
    };
    final scope = _state._scopeController.searchScope();
    Navigator.of(_state.context).push(
      DiarySearchPage.buildRoute(
        initialTagIds: selectedTagIds,
        scope: scope.scope,
        scopeLabel: scope.label,
        scopeIcon: scope.icon,
      ),
    );
  }

  /// 应用启动后按“标签记忆”设置恢复上次的标签筛选。记的是全部日记里的
  /// 选择：正常冷启动路径下设置与范围恢复均已早于首页挂载，由
  /// `DiaryFilterNotifier` / `HomeNotebookScopeNotifier` 同步采纳（分别记录
  /// `startupTagMemoryApplied`）；这里只在两者均未应用过启动标签记忆的场景
  /// （如独立挂载日记页且设置晚于 provider 初始化）下作为异步兜底。
  Future<void> restoreRememberedTagFiltersOnStartup() async {
    try {
      final scopeNotifier = _state.ref.read(homeNotebookScopeProvider.notifier);
      final filterNotifier = _state.ref.read(diaryFilterProvider.notifier);
      if (scopeNotifier.startupTagMemoryApplied ||
          filterNotifier.startupTagMemoryApplied) {
        return;
      }
      final settingsService = await _state.ref.read(
        settingsServiceProvider.future,
      );
      if (!_state.mounted) {
        return;
      }
      final rememberedTagIds = startupRememberedTagIds(settingsService);
      if (rememberedTagIds.isEmpty) {
        return;
      }
      _state.ref
          .read(homeNotebookScopeProvider.notifier)
          .restoreAllScopeTags(rememberedTagIds);
    } catch (_) {
      // 设置服务加载失败时由页面主体错误态兜底，这里避免启动恢复流程抛出未处理异常。
    }
  }

  /// “长按可以多选”的一次性提示，见 [selectTagFilter]。
  late final TagFilterMultiSelectTip _multiSelectTip = TagFilterMultiSelectTip(
    () => _state.ref.read(settingsServiceProvider).asData?.value,
  );

  /// 单击标签。
  ///
  /// - 单选模式（默认）：只看这一个标签，已是唯一选中的再点一次取消
  ///   （#196）。按标签条上的左右位置定列表进出方向，新列表从开头看起
  ///   （刊头保持原状）。把已选的别的标签换掉时，用户还没长按过就提示一次
  ///   长按可以多选（频率见 [TagFilterMultiSelectTip]）；
  /// - 多选模式（长按进入，见 [toggleTagFilter]）：在已选的标签里加上或
  ///   去掉它，不丢掉其余的。
  ///
  /// 写入一律经过渡协调器排队，确保列表过渡连续。
  void selectTagFilter(int tagId) {
    final filter = _state.ref.read(diaryFilterProvider);
    if (filter.isMultiSelect) {
      _queueToggle(tagId, !filter.selectedTagIds.contains(tagId));
      return;
    }
    final replacesOthers = filter.selectedTagIds.any((int id) => id != tagId);
    transitionCoordinator.queueFilterMutation(
      () {
        _state.ref.read(diaryFilterProvider.notifier).selectOnlyTag(tagId);
        _persistTagFilterMemoryIfNeeded();
      },
      directional: true,
      scrollToListStart: true,
    );
    if (replacesOthers && _multiSelectTip.takeHint()) {
      final l10n = _state.context.l10n;
      unawaited(
        feedback.showInfoSnackBar(
          AppPlatform.isDesktop
              ? l10n.diaryTagFilterMultiSelectTipDesktop(
                  AppPlatform.isMacOS ? '⌘' : 'Ctrl',
                )
              : l10n.diaryTagFilterMultiSelectTip,
        ),
      );
    }
  }

  /// 长按标签（桌面上也可以按住 Ctrl / ⌘ 点击）。
  ///
  /// - 单选模式：进入多选模式并选上它，已选的那一个保留（长按的正是已选
  ///   中的那一个时只换模式，筛选不变、列表不动）；
  /// - 多选模式：与单击相同，按 [selected] 加上或去掉它。
  ///
  /// 多选没有左右之分，列表纵向进出，同样从开头看起。
  void toggleTagFilter(int tagId, bool selected) {
    _multiSelectTip.markLearned();
    final filter = _state.ref.read(diaryFilterProvider);
    if (!filter.isMultiSelect) {
      if (filter.selectedTagIds.contains(tagId)) {
        _state.ref.read(diaryFilterProvider.notifier).enterMultiSelect();
        return;
      }
      _queueToggle(tagId, true);
      return;
    }
    _queueToggle(tagId, selected);
  }

  void _queueToggle(int tagId, bool selected) {
    transitionCoordinator.queueFilterMutation(() {
      _state.ref.read(diaryFilterProvider.notifier).toggleTag(tagId, selected);
      _persistTagFilterMemoryIfNeeded();
    }, scrollToListStart: true);
  }

  /// 标签栏的 ✕：清空所有标签筛选并回到单选模式。多选模式下已经一个都
  /// 没选时只退出多选，筛选不变、列表不动。
  void clearTagFilters() {
    final filter = _state.ref.read(diaryFilterProvider);
    if (filter.selectedTagIds.isEmpty) {
      _state.ref.read(diaryFilterProvider.notifier).clearTags();
      return;
    }
    transitionCoordinator.queueFilterMutation(
      () {
        _state.ref.read(diaryFilterProvider.notifier).clearTags();
        _persistTagFilterMemoryIfNeeded();
      },
      directional: true,
      scrollToListStart: true,
    );
  }

  /// “记住标签筛选”只记全部日记里的选择：日记本里的筛选各自独立、不落盘。
  void _persistTagFilterMemoryIfNeeded() {
    if (!_state.ref.read(homeNotebookScopeProvider).isAll) {
      return;
    }
    final settingsService = _state.ref
        .read(settingsServiceProvider)
        .asData
        ?.value;
    if (settingsService == null || !settingsService.isTagFilterMemoryEnabled) {
      return;
    }
    final rememberedTagIds =
        _state.ref
            .read(diaryFilterProvider)
            .selectedTagIds
            .toList(growable: false)
          ..sort();
    unawaited(
      settingsService.setRememberedTagFilterIdsRaw(
        encodeTagOrder(rememberedTagIds),
      ),
    );
  }

  /// 阅读顺序：当前显示的列表，去掉正在归档、删除而暂时隐藏的条目。预览页
  /// 左右滑动与宽窗口右栏的上一篇 / 下一篇共用这一口径。
  ///
  /// 反向时间线（最早的在前）底层按 DESC 分页以把今天锚在底端，对外暴露的
  /// 阅读顺序仍还原为从早到晚，与视觉顺序一致。
  List<DiaryWithTags> readingOrder() {
    final hidden = _readingHiddenIds();
    final visible = _state._lastDisplayedItems.where(
      (DiaryWithTags item) => !hidden.contains(item.diary.diaryId),
    );
    if (_state._isTimelineAscending) {
      return visible.toList(growable: false).reversed.toList(growable: false);
    }
    return visible.toList(growable: false);
  }

  Set<String> _readingHiddenIds() => <String>{
    ..._state._optimisticHiddenDiaryIds,
    ..._state._pendingHideDiaryIds,
  };

  /// 预览页左右滑动的顺序（[readingOrder]）；列表还有没加载的部分时带上同一
  /// 查询条件，预览页据此接上。
  DiaryPreviewSequence _previewSequence() {
    final hidden = _readingHiddenIds();
    final query = _state._currentDiaryPageQuery;
    return DiaryPreviewSequence.fromItems(
      readingOrder(),
      query: _state._hasMoreDiaries && query != null
          ? DiaryPreviewListQuery(
              keyword: query.keyword,
              requiredTagIds: query.requiredTagIds,
              sortMode: _state._isTimelineAscending
                  ? _state._currentVisualSortMode
                  : query.sortMode,
              scope: query.scope,
              excludedIds: hidden,
              ignorePinned: query.ignorePinned,
            )
          : null,
    );
  }

  /// 点按列表卡片（普通模式）：双栏时在右栏阅读（选中这一篇，不推入路由；
  /// 双栏不抓取封面、也不量卡片，这里只兜底释放）；否则从这张卡片展开预览页。
  /// 导图日记没有预览，双栏时也直接推入编辑页（见 [openDiaryPage]）。
  void openDiary(
    DiaryWithTags diary,
    ImageViewerHero? coverHero,
    ContainerTransformOrigin? origin,
  ) {
    if (_state._twoPane && !isMindMapDiary(diary)) {
      coverHero?.dispose();
      _state._readingSelection.select(diary.diary.diaryId);
      return;
    }
    openPreview(
      diary.diary.diaryId,
      initialDetail: diary,
      coverHero: coverHero,
      origin: origin,
    );
  }

  /// 打开日记预览页（列表默认入口；“打开日记时直接编辑”开启时为编辑页，
  /// 见 [openDiaryPage]）。
  ///
  /// 预览页（或编辑页）内可能触发删除或编辑：
  /// - 删除通过返回值触发撤销提示；
  /// - 其余数据变更依赖数据库流自动回推，避免强制刷新导致滚动回跳。
  void openPreview(
    String diaryId, {
    DiaryWithTags? initialDetail,
    ImageViewerHero? coverHero,
    ContainerTransformOrigin? origin,
  }) {
    final sequence = _previewSequence();
    unawaited(
      openDiaryPage(
        _state.context,
        _state.ref,
        diaryId: diaryId,
        initialDetail: initialDetail,
        coverHero: coverHero,
        sequence: sequence,
        origin: origin,
      ).then((DiaryPreviewResult? result) async {
        if (!_state.mounted) {
          return;
        }
        // 预览页返回不再强制触发列表重建：
        // - 列表本身由数据库流驱动，数据变更会自动刷新；
        // - 强制刷新会导致滚动位置回跳，影响“返回后继续浏览”体验。
        // 预览页里可能已滑到别的日记再删除：恢复的是结果里的那一篇。
        if (result case DiaryPreviewResult(:final diaryId)) {
          await offerUndoForDeletedDiary(diaryId);
        }
      }),
    );
  }

  /// 预览（独立页面或宽窗口右栏）里删除了 [diaryId]：给出撤销提示，撤销时
  /// 恢复（不改更新时间，回到原来的位置）。
  Future<void> offerUndoForDeletedDiary(String diaryId) async {
    final l10n = _state.context.l10n;
    final undoRequested = await feedback.showUndoSnackBar(
      message: l10n.autoT0075,
      duration: _DiariesPage._deleteUndoSnackDuration,
    );
    if (!_state.mounted || !undoRequested) {
      return;
    }
    try {
      final db = _state.ref.read(appDatabaseProvider);
      await db.restoreDiary(diaryId, touchUpdatedAt: false);
      if (!_state.mounted) {
        return;
      }
      await feedback.showInfoSnackBar(l10n.autoT0076);
    } catch (_) {
      if (!_state.mounted) {
        return;
      }
      await feedback.showInfoSnackBar(l10n.autoT0077);
    }
  }

  /// 从编辑页返回后主动触发刷新节拍。
  ///
  /// `invalidate` 让分页 Provider 重取当前窗口数据（refresh 语义，不会回到
  /// loading）。不再整表重挂载：瀑布流空位由按 id + 更新时间生成的布局签名
  /// key 处理，重挂载只会让返回首帧所有卡片整体重建、新卡片也无从播放出现
  /// 动画。[createdDiaryId] 为新建发布的日记，交给协调器在退场后放出。
  void refreshAfterEditorReturn({String? createdDiaryId}) {
    _state.ref.invalidate(pagedDiariesProvider);
    if (createdDiaryId != null) {
      transitionCoordinator.revealCreatedDiary(createdDiaryId);
    }
  }

  /// 处理“新建日记”入口（FAB、空列表）：经共用的新建流程（有草稿时先弹
  /// 草稿选择面板），返回后刷新列表；编辑页直接发布的新日记交给协调器，
  /// 在发布页退场后以出现动画插入。在普通日记本里新建空白日记时预先收进
  /// 这本（与当前章节），并套用这本的默认模板。
  ///
  /// [fromCreateButton]（首页的新建按钮）：编辑页从按钮展开、返回时整页收回
  /// （见 [DiaryCreateMorph]）。此刻列表还在屏上，先记下各卡片的位置，发表后
  /// 整页落进列表时其余卡片从这里让位（[MakeRoomController]）。
  Future<void> openCreateEditorWithDraftPrompt({
    bool fromCreateButton = false,
    DiaryCreateInitialAction? initialAction,
  }) async {
    final target = _state._scopeController.createTarget();
    if (fromCreateButton) _state._makeRoom.captureBaseline();
    final result = await runDiaryCreateEntryFlow(
      _state.context,
      _state.ref,
      notebookId: target.notebookId,
      chapterId: target.chapterId,
      initialAction: initialAction,
      fromCreateButton: fromCreateButton,
    );
    if (!_state.mounted || !result.opened) {
      return;
    }
    refreshAfterEditorReturn(createdDiaryId: result.createdDiaryId);
  }

  /// 直接续写指定草稿（时间线“此刻”下方的“继续写”胶囊）。
  Future<void> openDraftById(String draftId) async {
    final createdId = await Navigator.of(_state.context).push<Object?>(
      MaterialPageRoute<Object?>(
        builder: (BuildContext _) => EditDiaryPage(
          entryMode: EditDiaryEntryMode.create,
          createDraftId: draftId,
        ),
      ),
    );
    if (!_state.mounted) return;
    refreshAfterEditorReturn(
      createdDiaryId: createdId is String ? createdId : null,
    );
  }

  /// 多选态下长按某天日期锚：选中当前可见列表中属于该天的全部日记。
  void selectDayEntries(DateTime day) {
    final target = DateUtils.dateOnly(day);
    final boundary = _state.ref.read(diaryDayBoundaryProvider);
    final ids = <String>[
      for (final item in _state._lastDisplayedItems)
        if (boundary.dayOf(item.diary.createdAt) == target) item.diary.diaryId,
    ];
    if (ids.isEmpty) return;
    _state.setState(() {
      final allSelected = ids.every(_state._selectedDiaryIds.contains);
      if (allSelected) {
        _state._selectedDiaryIds.removeAll(ids);
      } else {
        _state._selectedDiaryIds.addAll(ids);
        _state._selectionKeptOpen = false;
      }
    });
  }

  /// 批量置顶所选日记。
  ///
  /// 设计为“仅置顶不改更新时间”，避免只做排序管理时污染“最近编辑”语义。
  /// 一个事务写完（全选可能含几千篇未加载的日记，见 `setDiariesPinned`），
  /// 失败时数据不变、保持多选以便重试。
  Future<void> pinSelectedDiaries({bool unpin = false}) async {
    if (_state._selectedDiaryIds.isEmpty) {
      return;
    }

    final targetIds = _state._selectedDiaryIds.toList(growable: false);
    final db = _state.ref.read(appDatabaseProvider);
    try {
      await db.setDiariesPinned(targetIds, pinned: !unpin);
    } catch (error) {
      debugPrint('Pinning selected diaries failed: $error');
      if (_state.mounted) {
        await feedback.showInfoSnackBar(_state.context.l10n.commonRetry);
      }
      return;
    }

    if (!_state.mounted) {
      return;
    }
    clearSelection();
  }

  /// 批量删除所选日记，并提供撤销入口。
  Future<void> deleteSelectedDiaries() async {
    if (_state._selectedDiaryIds.isEmpty) {
      return;
    }

    final targetIds = _state._selectedDiaryIds.toList(growable: false);
    final confirmed = await feedback.showDeleteSelectedConfirmDialog(
      targetIds.length,
    );
    if (!_state.mounted || !confirmed) {
      return;
    }
    await _deleteDiaries(targetIds, fromSelection: true);
  }

  /// 删除一篇（桌面右键菜单、双栏里的 Delete 键）：确认（与预览页同一个
  /// 对话框）后与多选删除同一条链路（收起动画 → 写库 → 撤销），不动多选
  /// 状态。正在右栏阅读的是它时，选中先移到下一篇（与右栏里删除一致）。
  Future<void> deleteDiary(String diaryId) async {
    final confirmed = await confirmDiaryPreviewDelete(_state.context);
    if (!_state.mounted || !confirmed) {
      return;
    }
    _state._readingSelection.moveAwayFrom(diaryId);
    await _deleteDiaries(<String>[diaryId], fromSelection: false);
  }

  /// 删除主流程：[fromSelection] 为多选入口（先清空选择，失败时恢复选择）。
  Future<void> _deleteDiaries(
    List<String> targetIds, {
    required bool fromSelection,
  }) async {
    // 先在 UI 层启动“收起并隐藏”动画，再执行真实删除。
    if (fromSelection) {
      _state.setState(_state._resetSelection);
    }
    transitionCoordinator.startHideAnimations(targetIds);

    // 删除流程不更新 modified 时间，避免撤销后排序错位。一个事务写完全部
    // （全选可能含几千篇未加载的日记）：失败时整体回滚、数据不变，只需把
    // 卡片放回来并恢复原选择态。
    final db = _state.ref.read(appDatabaseProvider);
    var failed = false;
    try {
      await db.softDeleteDiaries(targetIds);
    } catch (error) {
      debugPrint('Deleting diaries failed: $error');
      failed = true;
    }

    if (!_state.mounted) {
      return;
    }

    if (failed) {
      transitionCoordinator.revealDiaries(targetIds, animate: true);
      if (fromSelection) {
        _state.setState(() {
          _state._selectedDiaryIds.addAll(targetIds);
        });
      }
      await feedback.showInfoSnackBar(_state.context.l10n.autoT0073);
      return;
    }

    final l10n = _state.context.l10n;
    final undoRequested = await feedback.showUndoSnackBar(
      message: fromSelection
          ? l10n.autoT0074(targetIds.length.toString())
          : l10n.autoT0075,
      duration: _DiariesPage._deleteUndoSnackDuration,
    );

    if (!_state.mounted) {
      return;
    }

    if (undoRequested) {
      try {
        await db.restoreDiaries(targetIds);
      } catch (error) {
        debugPrint('Undoing diary deletion failed: $error');
      }
      if (!_state.mounted) {
        return;
      }
      transitionCoordinator.revealDiaries(targetIds, animate: true);
      await feedback.showInfoSnackBar(l10n.autoT0076);
      return;
    }

    _state.setState(() {
      _state._optimisticHiddenDiaryIds.removeAll(targetIds);
      _state._pendingHideDiaryIds.removeAll(targetIds);
      _state._appearingDiaryIds.removeAll(targetIds);
    });
    transitionCoordinator.clearTransitionTimers(targetIds);
  }

  /// 桌面右键菜单的动作：编辑、置顶、日记本、归档与删除，各自接到与多选栏、
  /// 右栏相同的写入与撤销。日记本功能关闭时没有日记本一项；在普通日记本里
  /// 是“移动到日记本…”，其他范围是“收进日记本…”。
  DiaryCardMenuActions menuActions({required bool notebooksEnabled}) {
    final inManualNotebook =
        _state._membershipController.currentManualNotebook != null;
    return DiaryCardMenuActions(
      onEdit: (diary) => unawaited(editDiary(diary.diary.diaryId)),
      onTogglePin: (diary) => unawaited(
        setDiaryPinned(
          _state.context,
          _state.ref,
          diary.diary.diaryId,
          pinned: !diary.diary.isPinned,
        ),
      ),
      onNotebooks: notebooksEnabled
          ? (diary) => unawaited(
              _state._membershipController.pickNotebooksForDiary(
                diary.diary.diaryId,
              ),
            )
          : null,
      notebooksMovesDiary: notebooksEnabled && inManualNotebook,
      onToggleArchive: (diary) => unawaited(
        _archiveDiaries(
          <String>[diary.diary.diaryId],
          clearSelection: false,
          showUndoSnack: true,
        ),
      ),
      onDelete: (diary) => unawaited(deleteDiary(diary.diary.diaryId)),
    );
  }

  /// 编辑一篇（右键菜单）：与右栏的“编辑”、Enter 同一流程，编辑页里删除时
  /// 按右栏删除收尾（选中移到下一篇，给撤销）。
  Future<void> editDiary(String diaryId) async {
    final deleted = await openDiaryEditorFromPreview(
      _state.context,
      _state.ref,
      diaryId,
    );
    if (_state.mounted && deleted) {
      _state._readingSelection.handleDeleted(diaryId);
    }
  }

  /// 导出所选日记：按 id 从库中取最新的完整详情（列表项可能只是分页
  /// 快照，全选时还有没加载的日记），交给共用导出流程；导出不改动数据，
  /// 保持多选状态，方便接着归档或再导出成别的格式。
  ///
  /// 读取期间盖一层动作遮罩（150ms 内读完不显示）：全选几千篇时逐篇读取
  /// 要一会儿，遮罩同时挡住重复点按。
  Future<void> exportSelectedDiaries() async {
    if (_state._selectedDiaryIds.isEmpty) {
      return;
    }
    final db = _state.ref.read(appDatabaseProvider);
    final targetIds = _state._selectedDiaryIds.toList(growable: false);
    final diaries = await runWithActionLoadingOverlay(
      _state.context,
      label: _state.context.l10n.commonLoading,
      task: () async {
        final loaded = <DiaryWithTags>[];
        for (final diaryId in targetIds) {
          final detail = await db.getDiaryWithTagsByDiaryId(diaryId);
          if (detail != null) {
            loaded.add(detail);
          }
        }
        return loaded;
      },
    );
    if (!_state.mounted) {
      return;
    }
    await runDiaryExportFlow(
      _state.context,
      _state.ref,
      diaries: diaries,
      showHint: (String message) =>
          unawaited(feedback.showInfoSnackBar(message)),
    );
  }

  /// 批量归档所选日记并提供撤销。
  Future<void> archiveSelectedDiaries() async {
    if (_state._selectedDiaryIds.isEmpty) {
      return;
    }
    await _archiveDiaries(
      _state._selectedDiaryIds.toList(growable: false),
      clearSelection: true,
      showUndoSnack: true,
    );
  }

  /// 列表左滑单条归档入口。
  Future<void> archiveDiaryBySwipe(String diaryId) async {
    await _archiveDiaries(
      <String>[diaryId],
      clearSelection: false,
      showUndoSnack: true,
      animateHide: false,
    );
  }

  /// 执行归档主流程，复用多选与左滑两种入口。
  Future<void> _archiveDiaries(
    List<String> diaryIds, {
    required bool clearSelection,
    required bool showUndoSnack,
    bool animateHide = true,
  }) async {
    // 做 ID 去重与清洗，避免后续数据库操作出现重复请求。
    final targetIds = diaryIds
        .map((id) => id.trim())
        .where((id) => id.isNotEmpty)
        .toSet()
        .toList(growable: false);
    if (targetIds.isEmpty) {
      return;
    }
    if (targetIds.any(_state._archivingDiaryIds.contains)) {
      return;
    }

    _state.setState(() {
      // 仅多选入口需要同步退出选择模式；左滑入口保持当前选择态不变。
      if (clearSelection) {
        _state._selectedDiaryIds.removeAll(targetIds);
      }
      _state._archivingDiaryIds.addAll(targetIds);
    });
    if (animateHide) {
      transitionCoordinator.startHideAnimations(targetIds);
    } else {
      transitionCoordinator.hideDiariesImmediately(targetIds);
    }

    // 一个事务写完全部（全选可能含几千篇未加载的日记）：失败时整体回滚、
    // 数据不变，只需回滚界面。
    final db = _state.ref.read(appDatabaseProvider);
    var failed = false;
    try {
      await db.setDiariesArchived(targetIds, archived: true);
    } catch (error) {
      debugPrint('Archiving diaries failed: $error');
      failed = true;
    }

    if (!_state.mounted) {
      return;
    }

    if (failed) {
      _state.setState(() {
        _state._archivingDiaryIds.removeAll(targetIds);
        if (clearSelection) {
          _state._selectedDiaryIds.addAll(targetIds);
        }
      });
      transitionCoordinator.revealDiaries(targetIds, animate: true);
      await feedback.showInfoSnackBar(_state.context.l10n.autoT0078);
      return;
    }

    if (showUndoSnack) {
      final l10n = _state.context.l10n;
      final undoRequested = await feedback.showUndoSnackBar(
        message: l10n.autoT0079(targetIds.length.toString()),
        duration: _DiariesPage._archiveUndoSnackDuration,
      );

      if (!_state.mounted) {
        return;
      }

      if (undoRequested) {
        try {
          await db.setDiariesArchived(targetIds, archived: false);
        } catch (error) {
          debugPrint('Undoing diary archive failed: $error');
        }
        if (!_state.mounted) {
          return;
        }
        _state.setState(() {
          _state._archivingDiaryIds.removeAll(targetIds);
        });
        transitionCoordinator.revealDiaries(targetIds, animate: true);
        await feedback.showInfoSnackBar(l10n.autoT0080);
        return;
      }
    }

    _state.setState(() {
      _state._optimisticHiddenDiaryIds.removeAll(targetIds);
      _state._pendingHideDiaryIds.removeAll(targetIds);
      _state._appearingDiaryIds.removeAll(targetIds);
      _state._archivingDiaryIds.removeAll(targetIds);
    });
    transitionCoordinator.clearTransitionTimers(targetIds);
  }

  /// 切换单条选中状态，支持强制选中（长按进入选择模式时使用）。
  void toggleSelection(String noteId, {bool forceSelect = false}) {
    _state.setState(() {
      if (forceSelect || !_state._selectedDiaryIds.contains(noteId)) {
        _state._selectedDiaryIds.add(noteId);
        // 取消全选后又勾上一篇：回到“取消最后一篇即退出多选”。
        _state._selectionKeptOpen = false;
        return;
      }
      _state._selectedDiaryIds.remove(noteId);
    });
  }

  /// 打开归档页。
  void openArchivedPage() {
    Navigator.of(_state.context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => const ArchivedDiariesPage(),
      ),
    );
  }

  /// 打开草稿箱（顶栏草稿箱按钮）。
  void openDraftsPage() {
    Navigator.of(_state.context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => const DiaryDraftsPage(),
      ),
    );
  }

  /// 组装顶栏“更多”菜单的当前值与回调（归档、排序、布局、卡片样式、设置）。
  ///
  /// 在日记本里时排序换成本子的排序（写回本子，布局仍是全局的）；日记本
  /// 功能关闭时没有本子排序，数据保留。
  DiaryViewMenuOptions viewMenuOptions({required bool notebooksEnabled}) {
    final scope = _state._scopeController.resolution;
    final notebook = scope.notebook;
    return DiaryViewMenuOptions(
      onOpenArchived: openArchivedPage,
      sortMode: _state._sortMode,
      layoutMode: _state._layoutMode,
      onSortModeChanged: _changeSortMode,
      onLayoutModeChanged: _changeLayoutMode,
      onOpenCardStyle: openCardStyleEditor,
      notebookSort: notebooksEnabled ? scope.sort : null,
      allowBookOrder: notebook != null && !notebook.isSmart,
      onNotebookSortChanged: _state._scopeController.changeNotebookSort,
      onOpenSettings: _state.widget.onOpenSettings,
    );
  }

  /// 从“更多 → 显示布局 → 卡片样式”进入卡片样式页，预览并编辑当前所用的布局。
  void openCardStyleEditor() {
    final settingsService = _state.ref
        .read(settingsServiceProvider)
        .asData
        ?.value;
    if (settingsService == null) {
      return;
    }
    Navigator.of(_state.context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => DiaryCardStylePage(
          settingsService: settingsService,
          initialMode: switch (_state._layoutMode) {
            DiaryLayoutMode.list => DiaryCardMode.list,
            DiaryLayoutMode.waterfall => DiaryCardMode.waterfall,
            DiaryLayoutMode.timeline => DiaryCardMode.timeline,
          },
        ),
      ),
    );
  }

  /// 切换排序：与标签筛选走同一套过渡——旧列表冻结并淡出，新排序的分页数据
  /// 到齐后再淡入。此前直接 setState，本地缓存先按新规则重排（卡片瞬间换位），
  /// 新窗口数据到达后又变一次。
  ///
  /// 新顺序从头展示：分页窗口随排序重置为首屏，停在原滚动位置只会落到新顺序
  /// 中的任意一段（常常直接贴底又触发加载更多），所以换入新数据时回到顶部。
  void _changeSortMode(DiarySortMode mode) {
    if (_state._sortMode == mode) {
      return;
    }
    transitionCoordinator.queueFilterMutation(() {
      _state.setState(() => _state._sortMode = mode);
    }, scrollToTop: true);
    _persistViewPreferences();
  }

  /// 切换列表/瀑布流：先整体淡出，再换布局并淡入，而不是整表硬切成另一种排布。
  void _changeLayoutMode(DiaryLayoutMode mode) {
    if (_state._layoutMode == mode) {
      return;
    }
    unawaited(
      transitionCoordinator.switchLayout(() {
        _state.setState(() => _state._layoutMode = mode);
        _persistViewPreferences();
      }),
    );
  }

  /// 持久化当前视图偏好，确保下次打开页面仍保持同样展示方式。
  void _persistViewPreferences() {
    final settingsService = _state.ref
        .read(settingsServiceProvider)
        .asData
        ?.value;
    if (settingsService == null) {
      return;
    }
    unawaited(settingsService.setDiarySortModeRaw(_state._sortMode.name));
    unawaited(settingsService.setDiaryLayoutModeRaw(_state._layoutMode.name));
  }

  /// 首次进入页面时加载视图偏好，仅执行一次。
  void loadViewPreferencesIfNeeded(SettingsService settingsService) {
    if (_state._viewPreferencesLoaded) {
      return;
    }
    final prefs = DiaryViewPreferences.fromRaw(
      sortRaw: settingsService.diarySortModeRaw,
      layoutRaw: settingsService.diaryLayoutModeRaw,
    );
    _state._sortMode = prefs.sortMode;
    _state._layoutMode = prefs.layoutMode;
    _state._viewPreferencesLoaded = true;
  }

  /// 生成当前可见日记列表：排除正在归档/删除过渡中的项。
  ///
  /// 顺序以 SQL 为准（`watchDiaries` 的排序子句），这里不再二次排序：两处
  /// 口径稍有出入（同值次序、大小写折叠），分页窗口扩大重新查询时卡片就会
  /// 换位，而且每次数据回推都要在 UI 线程上重排整个窗口。
  List<DiaryWithTags> buildVisibleItems(List<DiaryWithTags> items) {
    final hiddenIds = _state._optimisticHiddenDiaryIds;
    if (hiddenIds.isEmpty) {
      return items;
    }
    // 数据库流已把删除/归档项移走后，隐藏集合里的 id 不再出现在源列表里：
    // 直接复用源列表引用，避免收起计时到期或撤销条关闭时产生新列表实例、
    // 触发不必要的列表变化同步与让位重绘。
    var anyHidden = false;
    for (final item in items) {
      if (hiddenIds.contains(item.diary.diaryId)) {
        anyHidden = true;
        break;
      }
    }
    if (!anyHidden) {
      return items;
    }
    return items
        .where((DiaryWithTags item) => !hiddenIds.contains(item.diary.diaryId))
        .toList(growable: false);
  }

  /// 构建顶部标签筛选可见项。
  ///
  /// 规则：若有关键词，仅展示“在当前搜索结果中出现过”的标签。
  List<Tag> buildTagFiltersForDisplay({
    required List<Tag> allTags,
    required List<DiaryWithTags> visibleItems,
    required String keyword,
  }) {
    final normalizedKeyword = keyword.trim();
    if (normalizedKeyword.isEmpty) {
      return allTags;
    }

    final visibleTagIds = <int>{};
    for (final item in visibleItems) {
      for (final tag in item.tags) {
        visibleTagIds.add(tag.id);
      }
    }

    return allTags.where((tag) => visibleTagIds.contains(tag.id)).toList();
  }
}
