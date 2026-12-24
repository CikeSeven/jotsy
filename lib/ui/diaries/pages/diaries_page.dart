import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderSliver, ScrollDirection;
import 'package:flutter/scheduler.dart' show SchedulerBinding, SchedulerPhase;
import 'package:node_diary/ui/widgets/delayed_loading_indicator.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/services/app_service.dart';
import 'package:node_diary/ui/app_surface/widgets/app_page_backdrop.dart';
import 'package:node_diary/ui/diaries/controllers/diary_export_flow.dart';
import 'package:node_diary/ui/diaries/pages/archived_diaries_page.dart';
import 'package:node_diary/ui/diaries/pages/diary_drafts_page.dart';
import 'package:node_diary/ui/diaries/pages/edit_diary_page.dart';
import 'package:node_diary/ui/diaries/providers/diary_draft_providers.dart';
import 'package:node_diary/ui/diaries/pages/diary_preview_page.dart';
import 'package:node_diary/ui/diaries/pages/diary_search_page.dart';
import 'package:node_diary/ui/diaries/controllers/diary_create_entry_flow.dart';
import 'package:node_diary/ui/diaries/providers/diary_filters.dart';
import 'package:node_diary/ui/diaries/sections/diary_head_section.dart';
import 'package:node_diary/ui/home/widgets/home_bar/home_chrome_scope.dart';
import 'package:node_diary/ui/home/widgets/home_bar/home_top_bar_surface.dart';
import 'package:node_diary/ui/home/widgets/home_hint_visibility_scope.dart';
import 'package:node_diary/ui/home/models/home_bar_style/home_bar_style_enums.dart';

import '../../ai/controllers/ai_assistant_entry.dart';
import '../../ai/providers/ai_providers.dart';
import '../../../app/theme/app_breakpoints.dart';
import '../../../app/theme/app_spacing.dart';
import '../../../app/theme/expressive_motion.dart';
import '../../../core/services/app_platform.dart';
import '../../../core/services/settings_service.dart';
import '../../../core/services/tag_order_codec.dart';
import '../../notebooks/controllers/notebook_lock_flow.dart';
import '../../notebooks/controllers/notebook_membership_ops.dart';
import '../../notebooks/models/notebook_scope_resolver.dart';
import '../../notebooks/providers/home_notebook_scope_provider.dart';
import '../../notebooks/providers/notebook_providers.dart';
import '../../notebooks/sections/notebook_action_flows.dart';
import '../../notebooks/pages/notebook_add_diaries_page.dart';
import '../../notebooks/pages/notebook_contents_page.dart';
import '../../notebooks/pages/notebook_editor_page.dart';
import '../../notebooks/controllers/notebook_book_export_flow.dart';
import '../../notebooks/pages/notebook_insights_page.dart';
import '../../notebooks/sections/notebook_action_sheets.dart';
import '../../notebooks/sections/notebook_picker_sheet.dart';
import '../../notebooks/viewmodels/notebook_view.dart';
import '../../notebooks/widgets/notebook_chapter_divider.dart';
import '../../notebooks/widgets/notebook_header_sliver.dart';
import '../../notebooks/widgets/notebook_switcher_chip.dart';
import '../../notebooks/controllers/notebook_switcher_controller.dart';
import '../../notebooks/viewmodels/notebook_deck_entries.dart';
import '../../notebooks/widgets/notebook_switcher/notebook_switcher_gesture.dart';
import '../../notebooks/widgets/notebook_switcher/notebook_switcher_overlay.dart';
import '../../app_surface/widgets/app_card_surface.dart';
import '../../app_surface/widgets/on_glass.dart';
import '../../settings/pages/diary_card_style_page.dart';
import '../../settings/providers/app_features_provider.dart';
import '../../settings/providers/day_start_settings_provider.dart';
import '../../widgets/action_loading_overlay.dart';
import '../../widgets/app_modal/app_dialog.dart';
import '../../widgets/fast_scroller/fast_scroller.dart' show FastScrollItemMap;
import '../../widgets/scroll_ensure_visible.dart';
import '../controllers/diary_card_menu_flows.dart';
import '../controllers/diary_list_start_scroll.dart';
import '../controllers/diary_list_switch_motion.dart';
import '../controllers/diary_open_flow.dart';
import '../controllers/diary_preview_edit_flow.dart';
import '../controllers/tag_filter_multi_select_tip.dart';
import '../controllers/tag_filter_pull_hint_controller.dart';
import '../models/diary_card_style/diary_card_style.dart';
import '../models/time_capsule.dart';
import '../providers/diary_card_style_provider.dart';
import '../providers/diary_mood_palette_provider.dart';
import '../providers/diary_comments_provider.dart';
import '../providers/diary_timeline_provider.dart';
import '../viewmodels/diaries_page_layout.dart';
import '../viewmodels/diary_selection_summary.dart';
import '../viewmodels/diary_view_preferences.dart';
import '../viewmodels/tag_switch_direction.dart';
import '../sections/diaries_list_section.dart';
import '../sections/diary_tag_batch_sheet.dart';
import '../sections/diary_view_options_menu.dart';
import '../widgets/diaries_fast_scroller.dart';
import '../widgets/diaries_header_sliver.dart';
import '../widgets/diary_card/diary_card_reading_ring.dart';
import '../widgets/diary_detail_pane/diary_detail_pane.dart';
import '../widgets/diary_list_switch_reveal.dart';
import '../widgets/diary_preview/diary_pager_view.dart';
import '../widgets/diary_preview/diary_preview_dialogs.dart';
import '../widgets/diary_preview/diary_preview_host.dart';
import '../widgets/diary_preview/diary_preview_neighbors.dart';
import '../widgets/diary_tag_filter_bar.dart';
import '../widgets/tag_filter_pull_hint.dart';
import 'package:node_diary/ui/widgets/image_viewer_hero.dart';
import 'package:node_diary/ui/widgets/container_transform/container_transform_source.dart';
import 'package:node_diary/ui/widgets/container_transform/morph_landing.dart';
import 'package:node_diary/ui/widgets/list_make_room.dart';
import '../controllers/diary_create_morph.dart';
import 'package:node_diary/ui/widgets/glass/glass_reveal.dart';
import 'package:node_diary/ui/widgets/launch_reveal.dart';
import 'package:node_diary/ui/widgets/page_header.dart';
import '../../ai/controllers/ai_chat_return_flow.dart';
import '../../ai/providers/ai_chat_return_provider.dart';
import '../../calendar/providers/calendar_focus_request_provider.dart';
import '../../home/models/home_tab.dart';
import '../../home/providers/home_tab_request_provider.dart';
import '../../notebooks/providers/notebook_insights_providers.dart';
import '../controllers/diary_timeline_controller.dart';
import '../models/diary_card_style/diary_timeline_behavior.dart';
import '../providers/diary_timeline_data_providers.dart';
import '../sections/diary_timeline_section.dart';
import '../viewmodels/diary_draft_list_item.dart';
import '../viewmodels/diary_timeline_stats.dart';
import '../widgets/diary_timeline/timeline_floating_pills.dart';
import '../widgets/diary_timeline/timeline_jump_sheet.dart';
import '../widgets/diary_timeline/timeline_rail.dart'
    show kTimelineHorizontalPadding;
import '../widgets/diary_timeline/timeline_sticky_anchor.dart';
import '../widgets/diary_timeline/timeline_top_rows.dart'
    show TimelinePinnedStrip;

part '../controllers/diaries_page_feedback.dart';
part '../controllers/diary_list_transition_coordinator.dart';
part '../controllers/diaries_page_controller.dart';
part '../controllers/diaries_notebook_scope_controller.dart';
part '../controllers/diaries_notebook_switcher_host.dart';
part '../controllers/diaries_notebook_membership_controller.dart';
part '../controllers/diaries_tag_batch_controller.dart';
part '../controllers/diaries_reading_selection_controller.dart';
part '../controllers/diaries_select_all_controller.dart';

/// 日记列表页。
///
/// 提供关键词搜索、标签筛选、列表展示与进入预览页能力。宽窗口（≥ 1024）
/// 时为列表–详情双栏：左栏即同宽手机上的列表，点卡片在右栏阅读（见
/// [DiariesReadingSelectionController]），不推入预览页。

class DiariesPage extends ConsumerStatefulWidget {
  const DiariesPage({
    super.key,
    this.pageBackgroundColor,
    this.onCreateActionChanged,
    this.onSearchActionChanged,
    this.onFabVisibilityChanged,
    this.onHandlesBackChanged,
    this.onOpenSettings,
  });

  final Color? pageBackgroundColor;
  final ValueChanged<Future<void> Function()?>? onCreateActionChanged;

  /// 向首页注册“打开搜索页”的入口（首页快捷键 Ctrl/⌘+F 使用），与
  /// [onCreateActionChanged] 同样在挂载时注册、销毁时注销（传 null）。
  final ValueChanged<VoidCallback?>? onSearchActionChanged;
  final ValueChanged<bool>? onFabVisibilityChanged;

  /// 向首页注册“当前返回键是否由日记页内部处理”的同步判定（卡组、多选、
  /// 展开的标签栏、子日记本）：当应用首页不是日记页时，首页的 PopScope 靠
  /// 它让位给日记页内部状态，避免一次返回同时收起内部状态又跳回应用首页。
  final ValueChanged<bool Function()?>? onHandlesBackChanged;

  /// 顶栏“更多 → 设置”：推入设置页；null 时菜单里没有这一项。
  final VoidCallback? onOpenSettings;

  @override
  ConsumerState<DiariesPage> createState() => _DiariesPage();
}

class _DiariesPage extends ConsumerState<DiariesPage>
    with TickerProviderStateMixin {
  // ==================== 动画与交互节奏常量 ====================
  static const Duration _deleteUndoSnackDuration = Duration(seconds: 4);
  static const Duration _archiveUndoSnackDuration = Duration(seconds: 4);
  static const Duration _restoreHintDuration = Duration(seconds: 2);
  static const Duration _listItemTransitionDuration =
      DiariesListSection.itemTransitionDuration;
  static const double _fabToggleScrollThreshold = 26;
  static const int _diaryPageSize = diaryFirstPageSize;
  static const double _loadMoreTriggerExtent = 420;
  static const double _listBottomExtraSpace = 12;

  /// 标签栏一行外再加的上下留白：栏自身上下已有 4dp，胶囊改为紧凑的 28dp
  /// 后外圈只补 0 / 2dp，免得整行显得空（上方紧邻搜索条，下方还有列表的
  /// 顶部间距）。
  static const double _tagSectionTopGap = 0;
  static const double _tagSectionBottomGap = 2;

  /// 收起时标签栏一行的高度（与加载占位同高）。
  static const double _tagBarHeight =
      DiaryTagFilterBar.chipExtent + AppSpacing.xs * 2;

  /// 快速滚动条轨道下端为右下角“新建”按钮让出的高度：按钮离底栏 10dp、
  /// 高 56dp，再留 8dp。
  static const double _fastScrollFabClearance = 74;

  /// 与 `DiaryHeadSection` 自身高度（顶部 4dp + 52dp 内容行）一致：多留的
  /// 空白会垫在搜索条与标签栏之间，让两者显得脱节。
  static const double _headerCollapsibleHeight = 56;
  static const Duration _tagFilterSnapDuration = ExpressiveMotion.medium;
  static const double _tagFilterFlingVelocity = 600;
  static const double _tagFilterDragCommitDistance = 24;

  // ==================== 列表选择与过渡状态 ====================
  final Set<String> _selectedDiaryIds = <String>{};

  /// 取消全选后选中为空、但仍留在多选模式（见 [DiariesSelectAllController]）。
  /// 只在选中为空时有意义：一旦又选上了日记即复位，之后取消最后一篇照常
  /// 退出多选；退出多选一律经 [_resetSelection]。
  bool _selectionKeptOpen = false;
  final Set<String> _optimisticHiddenDiaryIds = <String>{};
  final Set<String> _pendingHideDiaryIds = <String>{};
  final Set<String> _appearingDiaryIds = <String>{};
  final Set<String> _archivingDiaryIds = <String>{};

  /// 等待收起的日记 → 它所在那一批的共用计时器（见 [_HideBatch]）。
  final Map<String, _HideBatch> _pendingHideTimers = <String, _HideBatch>{};
  final Map<String, Timer> _appearingTimers = <String, Timer>{};

  /// 玻璃顶栏两片之间的纽带：刊头把自己此刻的高度报给标签栏，标签栏那一块
  /// 玻璃据此从刊头露出来的上缘起，自上而下渐变（见 [HomeTopBarStackLink]）。
  final HomeTopBarStackLink _topBarLink = HomeTopBarStackLink();

  /// 新建日记发表后整页落进列表时，其余卡片的让位动画（FLIP，见
  /// [MakeRoomController]）：点新建按钮时记下各卡片的位置，整页开始收回时
  /// 从记下的位置滑到插入新卡片后的位置。
  late final MakeRoomController _makeRoom = MakeRoomController(vsync: this);

  // ==================== 列表整体过渡动画 ====================
  /// 列表整体切换的退场 / 级联入场（见 [DiaryListSwitchMotion]），逐项经
  /// [DiaryListSwitchReveal] 读取。
  late final DiaryListSwitchMotion _listSwitchMotion;
  // 筛选过渡状态（由 DiaryListTransitionCoordinator 读写）：
  // - generation：每次筛选变更自增，过渡只为最新一轮入场；
  // - held：退场期间冻结的展示列表，防止新旧数据在半透明时互换；
  // - heldTagStripPosition：冻结时筛选在标签条上的位置，与最新位置比较定
  //   本轮的左右方向（listSwitchDirection，见 tagSwitchDirection）；
  // - scrollToTop：本轮过渡换数据时让列表回到最顶（切换排序、日记本时置位）；
  // - scrollToListStart：本轮过渡换数据时回到列表开头、刊头不动（切换标签）；
  // - lastDisplayed/currentQuery：build 写入，供冻结与等待首帧数据使用。
  int _filterMutationGeneration = 0;
  Future<void>? _queuedFilterTransition;
  Completer<void>? _filterQueryWaiter;
  List<DiaryWithTags>? _heldDisplayedItems;
  int? _heldTagStripPosition;
  int _listSwitchDirection = 0;
  bool _scrollToTopOnFilterRelease = false;
  bool _scrollToListStartOnFilterRelease = false;
  List<DiaryWithTags> _lastDisplayedItems = const <DiaryWithTags>[];
  DiaryPageQuery? _currentDiaryPageQuery;
  List<DiaryWithTags> _cachedVisibleItems = const <DiaryWithTags>[];
  List<DiaryWithTags>? _cachedVisibleSourceItemsRef;
  String _cachedHiddenDiaryIdsSignature = '';
  List<DiaryWithTags>? _lastSyncedVisibleItemsRef;
  List<Tag>? _cachedTagFilterSourceTagsRef;
  List<DiaryWithTags>? _cachedTagFilterVisibleItemsRef;
  String _cachedTagFilterKeyword = '';
  List<Tag> _cachedTagFilters = const <Tag>[];
  bool _fabVisibleByScroll = true;
  double _fabScrollDeltaAccumulator = 0;
  int _visibleDiaryLimit = _diaryPageSize;
  bool _hasMoreDiaries = false;
  String _pagingSignature = '';
  bool _isPagingCooldown = false;
  Timer? _pagingCooldownTimer;
  DiarySortMode _sortMode = DiarySortMode.updatedDesc;
  DiaryLayoutMode _layoutMode = DiaryLayoutMode.waterfall;
  bool _viewPreferencesLoaded = false;
  late final AnimationController _tagFilterExpansionController;
  double _tagFilterDragDelta = 0;

  /// 标签栏是否（部分）展开：决定系统返回是否先收起标签栏，变化时重建页面
  /// 以更新 PopScope。
  bool _tagFiltersExpanded = false;

  /// 标签栏“下拉展开”的一次性提示（时序与记录见控制器）。
  late final TagFilterPullHintController _pullHint;

  // ==================== 宽窗口双栏 ====================
  /// 右栏正在阅读的日记 id（见 [DiariesReadingSelectionController]）。
  String? _readingDiaryId;

  /// 最近一次布局是否为双栏：点卡片时据此决定在右栏阅读还是推入预览页。
  /// 在布局阶段（LayoutBuilder）写入，只供事件回调读取，不触发重建。
  bool _twoPane = false;

  /// 最近一次 build 时所在的是否为私密日记本（隐藏或上锁的普通本）：范围
  /// 变化时据此决定是否立即清除右栏的选中。
  bool _readingScopePrivate = false;

  /// 正在阅读的卡片把位置记在这里，用来把它滚进视口。
  final DiaryReadingCardLocator _readingCardLocator = DiaryReadingCardLocator();

  /// 列表 sliver 的外层 key：快速滚动条经它读取列表的布局（见
  /// [DiariesFastScroller]）。
  final GlobalKey _listSliverKey = GlobalKey(debugLabel: 'diaries_list');

  /// 桌面上 Shift + 点按选范围的起点（见 [DiarySelectionAnchor]）。
  final DiarySelectionAnchor _selectionAnchor = DiarySelectionAnchor();

  /// 常驻的标签栏在列表滚动视图里的 context（构建时记下）：要揭示的卡片还
  /// 没构建时，经它找到列表的滚动位置。切换布局换了滚动视图后旧的会被
  /// 卸载，用时先确认 `mounted`。
  BuildContext? _listScrollContext;

  /// 日记页焦点子树的根节点：双栏时的方向键、Enter、Esc 在这里处理（见
  /// [DiariesReadingSelectionController.handleKeyEvent]）；点卡片选中时焦点
  /// 移回这里。
  final FocusNode _keyboardFocusNode = FocusNode(debugLabel: 'diaries_page');

  // ==================== 页面职责拆分协作对象 ====================
  late final DiariesPageFeedback _feedback;
  late final DiaryListTransitionCoordinator _transitionCoordinator;
  late final DiariesPageController _controller;
  late final DiariesNotebookScopeController _scopeController;
  late final DiariesNotebookMembershipController _membershipController;
  late final DiariesTagBatchController _tagBatchController;
  late final DiariesReadingSelectionController _readingSelection;
  late final DiariesSelectAllController _selectAll;
  final DiaryTimelineController _timelineController = DiaryTimelineController();
  final LayerLink _tagBarLayerLink = LayerLink();
  final GlobalKey _tagBarTargetKey = GlobalKey(debugLabel: 'diaries_tag_bar');
  final ValueNotifier<double> _ascHeaderCollapse = ValueNotifier<double>(0);
  FastScrollItemMap? _timelineItemMap;
  bool _isTimelineAscending = false;
  DiarySortMode _currentVisualSortMode = DiarySortMode.updatedDesc;
  DiaryPageQuery? _currentPinnedQuery;
  String _cachedPinnedSignature = '';
  List<DiaryWithTags> _cachedPinnedDiaries = const <DiaryWithTags>[];
  double _lastTopBarBottomY = 120;
  int _firstWeekday = DateTime.monday;

  // ==================== 日记本卡组 ====================
  /// 右滑 / 点切换胶囊拉出的日记本卡组（见 [NotebookSwitcherController]）。
  late final NotebookSwitcherController _switcher;

  /// 卡组是否在屏上：看得见时系统返回先收起它（PopScope），拉动提示暂停。
  bool _switcherVisible = false;

  /// 列表栏（卡组的手势层与左缘）、刊头（搜索栏位置）与切换胶囊（卡组的
  /// 起点 / 落点）。
  final GlobalKey _switcherPaneKey = GlobalKey(debugLabel: 'diaries_pane');
  final GlobalKey _switcherHeaderKey = GlobalKey(debugLabel: 'diaries_head');
  final GlobalKey _switcherChipKey = GlobalKey(debugLabel: 'notebook_chip');

  bool get _isSelectionMode =>
      _selectedDiaryIds.isNotEmpty || _selectionKeptOpen;

  /// 退出多选：清空选中、复位“取消全选后留在多选”，并作废进行中的全选读取。
  /// 只改字段，调用方负责 setState。
  void _resetSelection() {
    _selectedDiaryIds.clear();
    _selectionKeptOpen = false;
    _selectAll.cancelPending();
  }

  @override
  void initState() {
    super.initState();
    _feedback = DiariesPageFeedback(this);
    _transitionCoordinator = DiaryListTransitionCoordinator(this);
    _controller = DiariesPageController(
      this,
      feedback: _feedback,
      transitionCoordinator: _transitionCoordinator,
    );
    _scopeController = DiariesNotebookScopeController(
      this,
      feedback: _feedback,
      transitionCoordinator: _transitionCoordinator,
    );
    _membershipController = DiariesNotebookMembershipController(
      this,
      feedback: _feedback,
      transitionCoordinator: _transitionCoordinator,
    );
    _tagBatchController = DiariesTagBatchController(
      this,
      feedback: _feedback,
      transitionCoordinator: _transitionCoordinator,
    );
    _readingSelection = DiariesReadingSelectionController(this);
    _selectAll = DiariesSelectAllController(this, feedback: _feedback);
    final switcherHost = DiariesNotebookSwitcherHost(this);
    _switcher = NotebookSwitcherController(vsync: this, host: switcherHost);
    switcherHost.attach(_switcher);
    _tagFilterExpansionController = AnimationController(
      vsync: this,
      duration: _tagFilterSnapDuration,
    )..addListener(_syncTagFiltersExpanded);
    _pullHint = TagFilterPullHintController(vsync: this)
      ..addListener(_handlePullHintChanged);
    widget.onCreateActionChanged?.call(_openCreateFromHomeFab);
    widget.onSearchActionChanged?.call(_controller.openSearchPage);
    widget.onFabVisibilityChanged?.call(_fabVisibleByScroll);
    widget.onHandlesBackChanged?.call(_handlesBackInternally);
    unawaited(_controller.restoreRememberedTagFiltersOnStartup());
    _listSwitchMotion = DiaryListSwitchMotion(vsync: this);
  }

  @override
  void didUpdateWidget(covariant DiariesPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.onCreateActionChanged != widget.onCreateActionChanged) {
      oldWidget.onCreateActionChanged?.call(null);
      widget.onCreateActionChanged?.call(_openCreateFromHomeFab);
    }
    if (oldWidget.onSearchActionChanged != widget.onSearchActionChanged) {
      oldWidget.onSearchActionChanged?.call(null);
      widget.onSearchActionChanged?.call(_controller.openSearchPage);
    }
    if (oldWidget.onFabVisibilityChanged != widget.onFabVisibilityChanged) {
      widget.onFabVisibilityChanged?.call(_fabVisibleByScroll);
    }
    if (oldWidget.onHandlesBackChanged != widget.onHandlesBackChanged) {
      oldWidget.onHandlesBackChanged?.call(null);
      widget.onHandlesBackChanged?.call(_handlesBackInternally);
    }
  }

  /// 所在 Tab 的 TickerMode：只旁听、不建立依赖——切 Tab 与首页的快照保持
  /// 都会翻转它，建立依赖会让整页跟着重建。
  ValueListenable<TickerModeData>? _tickerMode;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final tickerMode = TickerMode.getValuesNotifier(context);
    if (!identical(tickerMode, _tickerMode)) {
      _tickerMode?.removeListener(_handleTickerModeChanged);
      _tickerMode = tickerMode..addListener(_handleTickerModeChanged);
    }
  }

  /// 切到别的 Tab 时卡组立即收掉（浮层画在首页路由上，不随 Tab 隐藏）；
  /// 只是被推入的页面盖住（卡组里点了新建、管理，或上锁本的验证页）时
  /// 留着，回来接着用。
  void _handleTickerModeChanged() {
    final enabled = _tickerMode?.value.enabled ?? true;
    if (_switcher.isVisible &&
        !enabled &&
        mounted &&
        !Navigator.of(context).canPop()) {
      _switcher.dismissImmediately();
    }
  }

  @override
  void dispose() {
    _tickerMode?.removeListener(_handleTickerModeChanged);
    _switcher.dispose();
    widget.onCreateActionChanged?.call(null);
    widget.onSearchActionChanged?.call(null);
    widget.onHandlesBackChanged?.call(null);
    _transitionCoordinator.dispose();
    _keyboardFocusNode.dispose();
    _pagingCooldownTimer?.cancel();
    _tagFilterExpansionController.dispose();
    _topBarLink.dispose();
    _pullHint.dispose();
    _listSwitchMotion.dispose();
    _makeRoom.dispose();
    _ascHeaderCollapse.dispose();
    _timelineController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // 页面底色（Scaffold、列表底）与实色顶栏（刊头、标签栏）的底色分开取：
    // 日记区域设了背景时页面底透明、露出首页画的背景，实色顶栏仍是不透明
    // 的栏色（纯色背景时与背景同色）；没有背景时两者都是 surface，与接入
    // 前一致。
    final pageBgColor =
        widget.pageBackgroundColor ?? AppPageBackdrop.pageColorOf(context);
    final solidBarColor = AppPageBackdrop.solidBarColorOf(context);
    final diaryCardTagLimit = ref.watch(diaryCardTagLimitProvider);
    // 标签与日记列表分别独立监听，避免相互阻塞。
    final settingsAsync = ref.watch(settingsServiceProvider);
    final filterState = ref.watch(diaryFilterProvider);
    final tagsAsync = ref.watch(tagListProvider);
    // 首页顶栏用玻璃时，列表滚到状态栏下方，状态栏那一条并进顶栏（见
    // DiariesHeaderSliver）。两处高度都从页面自己的 context 读（在下面的
    // SafeArea 之外、首页 Scaffold 的 body 之内）：
    // - top：状态栏高度；
    // - bottom：底栏悬浮在内容之上（首页 Scaffold extendBody），为底栏槽位
    //   高度，末尾多留这一段，最后一篇才能完整滚到胶囊上方；没有底栏（宽
    //   窗口、只剩一个 Tab）时为 0。
    final glassTopBars = HomeChromeScope.glassTopBarsOf(context);
    // 标签栏下缘到第一张卡片的间距（四个 Tab 统一口径，见
    // HomeTopBarSurface.contentGapOf）。
    final topContentGap = HomeTopBarSurface.contentGapOf(context);
    // 实色顶栏且日记区域要画背景时状态栏那一条的垫色（否则为 null，不画）。
    final statusBarFill = HomeStatusBarFill.colorOf(context);
    final viewPadding = MediaQuery.paddingOf(context);
    final listBottomOffset = _listBottomExtraSpace + viewPadding.bottom;
    // 当前范围（全部日记 / 某本日记本）；全部日记时不订阅书架列表。
    final scopeResolution = ref.watch(homeNotebookScopeResolutionProvider);
    final currentNotebook = scopeResolution.notebook;
    _readingScopePrivate =
        currentNotebook != null &&
        currentNotebook.isManual &&
        currentNotebook.isPrivate;
    // 日记本功能关闭时隐藏入口，数据保留：不订阅书架，标签栏不留切换胶囊。
    final notebooksEnabled = ref.watch(
      appFeaturesProvider.select((features) => features.notebooks),
    );
    final hasNotebooks = notebooksEnabled && ref.watch(hasNotebooksProvider);
    // 功能管理里关闭侧滑归档时卡片不再左滑，仍可多选或在预览页归档。
    final swipeArchiveEnabled = ref.watch(
      appFeaturesProvider.select((features) => features.swipeArchive),
    );
    ref.listen<bool>(
      appFeaturesProvider.select((features) => features.notebooks),
      (_, bool enabled) {
        if (!enabled) _switcher.dismissImmediately();
        _scopeController.handleFeatureToggled(enabled);
      },
    );
    ref.listen<HomeNotebookScopeResolution>(
      homeNotebookScopeResolutionProvider,
      _scopeController.handleResolutionChanged,
    );
    ref.listen<String?>(
      homeNotebookScopeProvider.select((scope) => scope.key),
      (_, String? next) {
        _readingSelection.handleScopeChanged();
        _scopeController.handleScopeIdChanged(next);
      },
    );
    ref.listen<TimelineJumpRequest?>(timelineJumpRequestProvider, (
      _,
      TimelineJumpRequest? req,
    ) {
      if (req == null) return;
      ref.read(timelineJumpRequestProvider.notifier).clear(req.token);
      if (_layoutMode != DiaryLayoutMode.timeline) {
        setState(() => _layoutMode = DiaryLayoutMode.timeline);
        _controller._persistViewPreferences();
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        unawaited(_jumpTimelineToDate(req.targetDay, recordReturn: false));
      });
    });
    // 日记本里只列本子里用到的标签（已选的保留，好让用户取消）。
    final scopeTagIds = scopeResolution.isAll
        ? null
        : ref.watch(scopeTagIdsProvider(scopeResolution.scope)).value;

    return settingsAsync.when(
      // 设置读取中 / 出错的分支同样用页面底色，不盖住首页画的背景。
      // 状态栏那一条与正常页面一样垫成实色栏色（HomeStatusBarFill），有
      // 背景时不会在设置读完前短暂露出背景。
      loading: () => Scaffold(
        backgroundColor: pageBgColor,
        body: HomeStatusBarFill(
          color: statusBarFill,
          child: const DelayedLoadingIndicator(),
        ),
      ),
      error: (Object error, StackTrace stackTrace) => Scaffold(
        backgroundColor: pageBgColor,
        body: HomeStatusBarFill(
          color: statusBarFill,
          child: Center(child: Text(context.l10n.autoT0045(error.toString()))),
        ),
      ),
      data: (settingsService) {
        _controller.loadViewPreferencesIfNeeded(settingsService);
        // 日记本里按本子自己的排序，不用全局排序偏好。
        final notebookSort = scopeResolution.sort;
        final rawSortMode = notebookSort == null
            ? _sortMode
            : diarySortModeForNotebook(notebookSort);
        final isTimeline = _layoutMode == DiaryLayoutMode.timeline;
        final isBookOrder =
            scopeResolution.scope is DiaryNotebookScope &&
            (scopeResolution.scope as DiaryNotebookScope).bookOrder;
        final visualSortMode = isTimeline && !isBookOrder
            ? timelineEffectiveSortMode(rawSortMode)
            : rawSortMode;
        final isTimelineAscending = isTimelineReversedSort(
          layoutMode: _layoutMode,
          isBookOrder: isBookOrder,
          sortMode: visualSortMode,
        );
        final querySortMode = timelineStorageSortMode(
          visualSortMode,
          reversed: isTimelineAscending,
        );
        if (_isTimelineAscending != isTimelineAscending) {
          _isTimelineAscending = isTimelineAscending;
          _ascHeaderCollapse.value = 0;
        }
        _currentVisualSortMode = visualSortMode;
        _timelineController.syncReversed(isTimelineAscending, notify: false);
        final ignorePinned = isTimeline;
        final currentPagingSignature = _buildPagingSignature(
          filterState,
          sortMode: querySortMode,
          scope: scopeResolution.scope,
          ignorePinned: ignorePinned,
        );
        _syncPagingStateWithFilterSignature(currentPagingSignature);
        final diaryPageQuery = DiaryPageQuery(
          keyword: filterState.keyword.trim(),
          requiredTagIds: filterState.selectedTagIds.toList()..sort(),
          limit: _visibleDiaryLimit,
          sortMode: querySortMode,
          scope: scopeResolution.scope,
          ignorePinned: ignorePinned,
        );
        final diariesAsync = ref.watch(pagedDiariesProvider(diaryPageQuery));
        final latestPage = diariesAsync.asData?.value;
        final latestVisibleItems = latestPage == null
            ? null
            : _resolveVisibleItems(latestPage.items);

        if (latestPage != null) {
          _hasMoreDiaries = latestPage.hasMore;
        }

        if (latestVisibleItems != null &&
            !identical(latestVisibleItems, _lastSyncedVisibleItemsRef)) {
          _transitionCoordinator.syncAppearingTimers(latestVisibleItems);
          _lastSyncedVisibleItemsRef = latestVisibleItems;
        }
        // 右栏的选中只对照真正到达的新数据（筛选过渡冻结旧列表期间不对照）。
        if (latestVisibleItems != null && _heldDisplayedItems == null) {
          _readingSelection.syncWithList(latestVisibleItems);
        }

        // 筛选过渡退场期间优先展示冻结列表，新查询首帧数据到达后才释放。
        final displayedItems =
            _heldDisplayedItems ?? latestVisibleItems ?? _cachedVisibleItems;
        _lastDisplayedItems = displayedItems;
        _currentDiaryPageQuery = diaryPageQuery;
        final hasMoreDiaries = _hasMoreDiaries;
        // 普通日记本里多选才有“移出 / 移动到”；头部卡片与列表卡片同一侧边距。
        // 功能关闭的那一刻范围还没退回全部日记（见 handleFeatureToggled），
        // 这里先不给本子里的操作。
        final manualNotebook =
            notebooksEnabled &&
                currentNotebook != null &&
                currentNotebook.isManual
            ? currentNotebook
            : null;
        final cardStyle = ref.watch(diaryCardStyleProvider);
        final timelineStyle = isTimeline
            ? ref.watch(diaryTimelineStyleProvider)
            : DiaryTimelineStyle.defaults;
        final timelineBehavior = isTimeline
            ? ref.watch(diaryTimelineBehaviorProvider)
            : DiaryTimelineBehavior.defaults;
        // 时间线置顶横条在页面层订阅并拆成独立 SliverToBoxAdapter：
        // 1) 同范围切换排序时不丢旧缓存，避免首帧闪空；
        // 2) 不进 SliverList，滚回最顶/最底时不受长列表估算修正影响而闪现。
        final pinnedQuery = isTimeline && timelineBehavior.pinned
            ? DiaryPageQuery(
                keyword: filterState.keyword.trim(),
                requiredTagIds: filterState.selectedTagIds.toList()..sort(),
                limit: timelineBehavior.pinnedMax,
                sortMode: querySortMode,
                scope: scopeResolution.scope,
                ignorePinned: true,
              )
            : null;
        _currentPinnedQuery = pinnedQuery;
        final pinnedSignature = pinnedQuery == null
            ? ''
            : '${pinnedQuery.keyword}|${pinnedQuery.requiredTagIds.join(",")}'
                  '|${pinnedQuery.scope}|${pinnedQuery.limit}';
        if (pinnedSignature != _cachedPinnedSignature) {
          _cachedPinnedSignature = pinnedSignature;
          _cachedPinnedDiaries = const <DiaryWithTags>[];
        }
        final pinnedAsync = pinnedQuery == null
            ? null
            : ref.watch(pinnedDiariesProvider(pinnedQuery));
        final latestPinned = pinnedAsync?.asData?.value;
        if (latestPinned != null) {
          _cachedPinnedDiaries = latestPinned;
        }
        final displayedPinnedDiaries = pinnedQuery == null
            ? const <DiaryWithTags>[]
            : (latestPinned ?? _cachedPinnedDiaries);
        // 与列表（DiariesListSection 经 DiaryCardResolvedStyle）同一份模式样式：
        // resolved.modeStyle 就是 style.mode(mode)，边距与卡片间距两处一致。
        final cardModeStyle = cardStyle.mode(
          _layoutMode == DiaryLayoutMode.waterfall
              ? DiaryCardMode.waterfall
              : DiaryCardMode.list,
        );
        final cardSideMargin = isTimeline
            ? kTimelineHorizontalPadding
            : cardModeStyle.sideMargin;
        // 列表整体切换的进出场逐项进行（DiariesListSection 按 switchMotion
        // 给每张卡片套 DiaryListSwitchReveal，玻璃卡片不进透明度层）；加载与
        // 错误占位同样跟着走，不在退场后的空白里硬切出现。
        Widget switchReveal(Widget child) => DiaryListSwitchReveal(
          motion: _listSwitchMotion,
          index: 0,
          child: child,
        );
        final tagHeaderContent = tagsAsync.when(
          data: (tags) {
            final visibleTagFilters = _resolveTagFiltersForDisplay(
              allTags: _scopeTags(
                tags,
                scopeTagIds,
                filterState.selectedTagIds,
              ),
              visibleItems: displayedItems,
              keyword: filterState.keyword,
            );
            return Padding(
              padding: const EdgeInsets.only(
                top: _tagSectionTopGap,
                bottom: _tagSectionBottomGap,
              ),
              // 只在不多选、标签栏收着时提示；Tab 可见、路由与入场编排的
              // 时序由这一小块跟进，不让整页依赖它们。
              child: TagFilterPullHintSync(
                controller: _pullHint,
                settings: settingsService,
                enabled:
                    !_isSelectionMode &&
                    !_tagFiltersExpanded &&
                    !_switcherVisible,
                child: DiaryTagFilterBar(
                  tags: visibleTagFilters,
                  expansionProgress: _tagFilterExpansionController,
                  canExpand: () => _tagFilterExpansionController.value < 1,
                  canCollapse: () => _tagFilterExpansionController.value > 0,
                  selectedTagFilterIds: filterState.selectedTagIds,
                  multiSelect: filterState.isMultiSelect,
                  onSelectTag: _controller.selectTagFilter,
                  onToggleTagFilter: _controller.toggleTagFilter,
                  onClearTagFilters: _controller.clearTagFilters,
                  onVerticalDragStart: (_) => _handleTagFilterDragStart(),
                  onVerticalDragUpdate: _handleTagFilterDragUpdate,
                  onVerticalDragEnd: _handleTagFilterDragEnd,
                  onCollapse: () => _animateTagFiltersTo(false),
                  pullHintVisible: _pullHint.visible,
                  pullHintPeek: _pullHint.peek,
                  onPullHintTap: () => _animateTagFiltersTo(true),
                  onHiddenTagsChanged: _pullHint.reportHiddenTags,
                  leading: notebooksEnabled
                      ? _notebookChip(
                          NotebookSwitcherChip(
                            notebook: currentNotebook,
                            unfiled: scopeResolution.isUnfiled,
                            onTap: _scopeController.openSwitcher,
                          ),
                        )
                      : null,
                  leadingWidth: notebooksEnabled
                      ? NotebookSwitcherChip.measureWidth(
                          context,
                          currentNotebook,
                          unfiled: scopeResolution.isUnfiled,
                        )
                      : 0,
                  keepVisible:
                      notebooksEnabled &&
                      (hasNotebooks ||
                          currentNotebook != null ||
                          scopeResolution.isUnfiled),
                ),
              ),
            );
          },
          loading: () => const Padding(
            padding: EdgeInsets.only(
              top: _tagSectionTopGap,
              bottom: _tagSectionBottomGap,
            ),
            child: SizedBox(height: _tagBarHeight),
          ),
          error: (Object error, StackTrace stackTrace) => Padding(
            padding: const EdgeInsets.only(
              top: _tagSectionTopGap,
              bottom: _tagSectionBottomGap,
              left: AppSpacing.m,
              right: AppSpacing.m,
            ),
            child: SizedBox(
              height: _tagBarHeight,
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  context.l10n.autoT0042(error.toString()),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          ),
        );
        // Measure the animated bar itself instead of reserving a fixed
        // maximum-height sliver. Content changes and width/text-scale changes then
        // update the pinned extent in the same layout pass, without a delayed
        // size callback or a second independently calculated animation.
        // 底色留在编排之外：入场期间只有标签内容淡入上浮，不透出下方列表；
        // 玻璃时同理，玻璃绝不能放进 LaunchReveal 的透明度层（模糊采不到
        // 页面）。标签栏始终存在（没有标签时也留着上下间距），是顶栏最下面
        // 一片：整条顶栏只有它这一块玻璃，往上铺到刊头（连同状态栏那一条）
        // 之后，刊头只画内容（DiariesHeaderSliver）；顶栏的下缘（渐变到透明，
        // 或打开分隔线时的细线）也在这里。往上铺的高度取刊头完整展开时的
        // 高度，刊头经 _topBarLink 报上此刻的高度，渐变从刊头露出来的上缘
        // 铺到标签栏下缘：刊头收起、多选固定、标签栏展开时都跟着。
        // 宽窗口里底色仍铺满整页，只有标签内容收进内容列（[contentInset]）。
        Widget tagHeader(double contentInset) => PinnedHeaderSliver(
          child: CompositedTransformTarget(
            key: _tagBarTargetKey,
            link: _tagBarLayerLink,
            child: HomeTopBarSurface(
              solidColor: solidBarColor,
              glassAbove: viewPadding.top + _headerCollapsibleHeight,
              link: _topBarLink,
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: contentInset),
                child: Builder(
                  builder: (BuildContext context) {
                    _listScrollContext = context;
                    return LaunchReveal(
                      slot: LaunchRevealSlot.filters,
                      child: tagHeaderContent,
                    );
                  },
                ),
              ),
            ),
          ),
        );

        // 快速滚动条的轨道：上端让出刊头与收起的标签栏（玻璃顶栏时再加
        // 状态栏），下端让出底栏槽位与右下角的“新建”按钮（宽窗口与玻璃
        // 底栏并排按钮时没有）。标签栏展开时不出现，免得压在标签上。
        final barStyle = HomeChromeScope.maybeStyleOf(context);
        final cornerFab =
            !AppBreakpoints.of(context).isWide &&
            barStyle?.fabPlacement != HomeBarFabPlacement.inline;
        // 滚动条的“顶线”：始终固定在列表上方的高度——标签栏一行，玻璃顶栏
        // 时刊头收起后留下的状态栏那一条，多选时刊头也固定住。浮动的刊头
        // 时有时无，不算在内。
        final fastScrollPinnedExtent =
            (glassTopBars ? viewPadding.top : 0) +
            (_isSelectionMode ? _headerCollapsibleHeight : 0) +
            _tagSectionTopGap +
            _tagBarHeight +
            _tagSectionBottomGap;
        _lastTopBarBottomY = fastScrollPinnedExtent;
        if (isTimeline) {
          _firstWeekday = watchGoalFirstWeekday(context, ref);
        }
        final fastScrollPadding = EdgeInsets.only(
          top:
              (glassTopBars ? viewPadding.top : 0) +
              _headerCollapsibleHeight +
              _tagSectionTopGap +
              _tagBarHeight +
              _tagSectionBottomGap +
              AppSpacing.s,
          bottom:
              viewPadding.bottom +
              (cornerFab ? _fastScrollFabClearance : 0) +
              AppSpacing.s,
        );

        // 刊头内容（搜索条 / 多选操作栏）：正向模式放在 DiariesHeaderSliver，
        // 反向时间线模式放在顶部叠层栏内，保持同一套状态、键与交互。
        final headerContent = SizedBox(
          key: _switcherHeaderKey,
          height: _headerCollapsibleHeight,
          child: LaunchReveal.builder(
            slot: LaunchRevealSlot.masthead,
            // 滑入和缩放仍由启动编排驱动；原生按钮组不能进透明度层。
            builder: (context, opacity, child) => HomeHeaderActions.resolve(
              context,
              (native) => native
                  ? GlassReveal(progress: opacity, child: child!)
                  : Opacity(opacity: opacity, child: child),
            ),
            // 只让顶栏随草稿份数与（多选时）列表的完整时间轴重建，不牵动整页。
            child: Consumer(
              builder: (context, ref, _) {
                // 多选且列表还有没加载的部分时才订阅时间轴（只带键、不带正文），
                // 用来判断是否已全选与所选是否全部已置顶；平时不多一条查询。
                final timeline = _isSelectionMode && hasMoreDiaries
                    ? ref
                          .watch(
                            diaryTimelineProvider(diaryPageQuery.timelineKey),
                          )
                          .value
                    : null;
                final summary = _isSelectionMode
                    ? _selectAll.summaryOf(
                        loadedItems: displayedItems,
                        timeline: timeline,
                        hasMore: hasMoreDiaries,
                      )
                    : DiarySelectionSummary.none;
                return DiaryHeadSection(
                  isSelectionMode: _isSelectionMode,
                  selectedCount: _selectedDiaryIds.length,
                  onCancelSelection: _controller.clearSelection,
                  allSelected: summary.allSelected,
                  onToggleSelectAll: () => unawaited(
                    _selectAll.toggle(allSelected: summary.allSelected),
                  ),
                  isPinActionUnpin: summary.allPinned,
                  onPinSelected: () => unawaited(
                    _controller.pinSelectedDiaries(unpin: summary.allPinned),
                  ),
                  onArchiveSelected: () =>
                      unawaited(_controller.archiveSelectedDiaries()),
                  onSetTagsSelected: () =>
                      unawaited(_tagBatchController.editSelectedTags()),
                  onExportSelected: () =>
                      unawaited(_controller.exportSelectedDiaries()),
                  onDeleteSelected: () =>
                      unawaited(_controller.deleteSelectedDiaries()),
                  // 日记本功能关闭时多选栏不给收录 / 移出 / 移动。
                  onAddToNotebookSelected: !notebooksEnabled
                      ? null
                      : () => unawaited(
                          _membershipController.addSelectedToNotebooks(),
                        ),
                  onRemoveFromNotebookSelected: manualNotebook == null
                      ? null
                      : () => unawaited(
                          _membershipController.removeSelectedFromCurrent(),
                        ),
                  onMoveToNotebookSelected: manualNotebook == null
                      ? null
                      : () => unawaited(
                          _membershipController.moveSelectedToNotebook(),
                        ),
                  onOpenDrafts: _controller.openDraftsPage,
                  draftCount: ref.watch(diaryDraftCountProvider).value ?? 0,
                  viewOptions: _controller.viewMenuOptions(
                    notebooksEnabled: notebooksEnabled,
                  ),
                  onOpenSearchPage: _controller.openSearchPage,
                  onOpenAi: ref.watch(aiHubAvailableProvider)
                      ? () => unawaited(openAiAssistant(context, ref))
                      : null,
                  searchHint: scopeResolution.isAll
                      ? null
                      : context.l10n.notebookSearchIn(
                          NotebookSwitcherChip.labelFor(
                            context,
                            currentNotebook,
                            unfiled: scopeResolution.isUnfiled,
                          ),
                        ),
                );
              },
            ),
          ),
        );

        // 列表栏（单栏时即整页）：刊头、标签栏、日记本头部与列表。宽窗口里
        // 刊头以外的内容收进 [DiariesPageLayout.contentInset] 留白的内容列，
        // 底色铺满。
        Widget listPane(
          DiariesPageLayout layout, {
          required double listWidth,
          required String? readingId,
        }) {
          final contentInset = layout.contentInset;
          final twoPane = layout.twoPane;
          final showPinnedStrip =
              isTimeline &&
              displayedPinnedDiaries.isNotEmpty &&
              !(diariesAsync.isLoading && displayedItems.isEmpty) &&
              !(diariesAsync.hasError && displayedItems.isEmpty);
          final notebookHeaderSliver = SliverPadding(
            padding: EdgeInsets.symmetric(horizontal: contentInset),
            sliver: NotebookHeaderSliver(
              notebook: currentNotebook,
              horizontalMargin: cardSideMargin,
              onAction: (NotebookAction action) =>
                  unawaited(_scopeController.handleHeaderAction(action)),
              onExportBook: () => unawaited(_scopeController.exportBook()),
              onAddDiaries: manualNotebook == null
                  ? null
                  : () => unawaited(_scopeController.openAddDiaries()),
              onOpenContents: manualNotebook == null
                  ? null
                  : () => unawaited(_scopeController.openContents()),
              onOpenInsights: () => unawaited(_scopeController.openInsights()),
              selectedChapterId: scopeResolution.state.chapterId,
              unassignedChapterOnly:
                  scopeResolution.state.unassignedChapterOnly,
              onSelectChapter: _scopeController.selectChapter,
              onOpenNotebook: (String id) =>
                  unawaited(_scopeController.enter(id)),
              onCreateChild: () => unawaited(_scopeController.createChild()),
            ),
          );
          final pinnedGlass = AppCardSurface.isGlass(context);
          final pinnedStripContent = TimelinePinnedStrip(
            diaries: displayedPinnedDiaries,
            onOpenDiary: (DiaryWithTags item) =>
                _controller.openDiary(item, null, null),
          );
          final pinnedRevealSlot = switch (timelineBehavior.entrance) {
            TimelineEntranceStyle.grow => LaunchRevealSlot.content(0),
            TimelineEntranceStyle.fade => LaunchRevealSlot.content(0, rise: 0),
            TimelineEntranceStyle.none => null,
          };
          final pinnedStripRevealed = pinnedRevealSlot == null
              ? pinnedStripContent
              : pinnedGlass
              ? LaunchReveal.builder(
                  slot: pinnedRevealSlot,
                  builder: (BuildContext context, double opacity, Widget? c) =>
                      GlassReveal(progress: opacity, child: c!),
                  child: pinnedStripContent,
                )
              : LaunchReveal(slot: pinnedRevealSlot, child: pinnedStripContent);
          final pinnedStripSliver = SliverPadding(
            padding: EdgeInsets.symmetric(
              horizontal: contentInset + kTimelineHorizontalPadding,
            ),
            sliver: SliverToBoxAdapter(
              child: DiaryListSwitchReveal(
                motion: _listSwitchMotion,
                index: 0,
                glass: pinnedGlass,
                child: pinnedStripRevealed,
              ),
            ),
          );
          final mainListSliver = KeyedSubtree(
            key: _listSliverKey,
            child: SliverPadding(
              padding: EdgeInsets.symmetric(horizontal: contentInset),
              sliver:
                  // 数据状态优先级：
                  // 1) 首屏加载且无缓存；
                  // 2) 首屏错误且无缓存；
                  // 3) 渲染列表/空态内容。
                  diariesAsync.isLoading && displayedItems.isEmpty
                  ? SliverFillRemaining(
                      hasScrollBody: false,
                      child: switchReveal(
                        const DelayedLoadingIndicator(size: 22),
                      ),
                    )
                  : diariesAsync.hasError && displayedItems.isEmpty
                  ? SliverFillRemaining(
                      hasScrollBody: false,
                      child: switchReveal(
                        Center(
                          child: Text(
                            context.l10n.autoT0127(
                              diariesAsync.asError?.error.toString() ?? '',
                            ),
                          ),
                        ),
                      ),
                    )
                  : isTimeline
                  ? DiaryTimelineSection(
                      key: ValueKey<String>(
                        isTimelineAscending
                            ? 'diaries_list_timeline_asc'
                            : 'diaries_list_timeline',
                      ),
                      diaries: displayedItems,
                      query: diaryPageQuery,
                      timelineStyle: timelineStyle,
                      moodPalette: ref.watch(diaryMoodPaletteProvider),
                      availableWidth: listWidth,
                      selectedDiaryIds: _selectedDiaryIds,
                      isSelectionMode: _isSelectionMode,
                      readingDiaryId: readingId,
                      swipeArchiveEnabled: swipeArchiveEnabled,
                      commentCounts:
                          ref.watch(diaryCommentCountsProvider).value ??
                          const <String, int>{},
                      timelineController: _timelineController,
                      onOpenDiary: _controller.openDiary,
                      onOpenDiaryId: (String id) => _controller.openPreview(id),
                      onToggleSelection: (noteId, forceSelect) => _controller
                          .toggleSelection(noteId, forceSelect: forceSelect),
                      onSelectDayEntries: _controller.selectDayEntries,
                      onCreateDiary: () => unawaited(
                        _controller.openCreateEditorWithDraftPrompt(),
                      ),
                      onCreatePhotoDiary: AppPlatform.supportsCameraCapture
                          ? () => unawaited(
                              _controller.openCreateEditorWithDraftPrompt(
                                initialAction: DiaryCreateInitialAction.camera,
                              ),
                            )
                          : null,
                      onCreateVoiceDiary: AppPlatform.supportsAudioRecording
                          ? () => unawaited(
                              _controller.openCreateEditorWithDraftPrompt(
                                initialAction: DiaryCreateInitialAction.voice,
                              ),
                            )
                          : null,
                      onResumeDraft: (DiaryDraftListItem draft) =>
                          unawaited(_controller.openDraftById(draft.draftId)),
                      onJumpToDate: (DateTime day) =>
                          unawaited(_jumpTimelineToDate(day)),
                      onOpenJumpSheet: () =>
                          unawaited(_openTimelineJumpSheet()),
                      onOpenChapterDirectory: () => unawaited(
                        _openTimelineChapterDirectory(currentNotebook),
                      ),
                      onArchiveDiary: swipeArchiveEnabled
                          ? (diaryId) => unawaited(
                              _controller.archiveDiaryBySwipe(diaryId),
                            )
                          : null,
                      menuActions: _controller.menuActions(
                        notebooksEnabled: notebooksEnabled,
                      ),
                      readingCardLocator: _readingCardLocator,
                      switchMotion: _listSwitchMotion,
                      isBookOrder: isBookOrder,
                      reversed: isTimelineAscending,
                      hasMore: hasMoreDiaries,
                      includePinnedStrip: false,
                      onItemMapChanged: (FastScrollItemMap map) =>
                          _timelineItemMap = map,
                      notebookId: currentNotebook?.id,
                      bookChapters:
                          currentNotebook?.payload.chapters ??
                          const <NotebookChapter>[],
                      releaseStartSwipe:
                          notebooksEnabled &&
                          !_isSelectionMode &&
                          !_tagFiltersExpanded,
                      emptyState:
                          currentNotebook != null &&
                              filterState.selectedTagIds.isEmpty
                          ? NotebookEmptyState(
                              onWriteFirst: manualNotebook == null
                                  ? null
                                  : () => unawaited(
                                      _controller
                                          .openCreateEditorWithDraftPrompt(),
                                    ),
                              onPickExisting: manualNotebook == null
                                  ? null
                                  : () => unawaited(
                                      _scopeController.openAddDiaries(),
                                    ),
                            )
                          : null,
                    )
                  : DiariesListSection(
                      key: ValueKey<String>('diaries_list_${_layoutMode.name}'),
                      diaries: displayedItems,
                      commentCounts:
                          ref.watch(diaryCommentCountsProvider).value ??
                          const <String, int>{},
                      layoutMode: _layoutMode,
                      availableWidth: listWidth,
                      minWaterfallColumns: layout.minWaterfallColumns,
                      isSelectionMode: _isSelectionMode,
                      selectedDiaryIds: _selectedDiaryIds,
                      // 双栏：卡片带阅读环，点按在右栏阅读（未
                      // 解封胶囊也在右栏显示封存页），不抓取
                      // 封面做共享元素。
                      readingRing: twoPane,
                      readingDiaryId: readingId,
                      readingCardLocator: _readingCardLocator,
                      enableCoverHero: !twoPane,
                      opensLockedCapsulePage: !twoPane,
                      maxVisibleTags: diaryCardTagLimit,
                      cardStyle: cardStyle,
                      switchMotion: _listSwitchMotion,
                      moodPalette: ref.watch(diaryMoodPaletteProvider),
                      pendingHideDiaryIds: _pendingHideDiaryIds,
                      appearingDiaryIds: _appearingDiaryIds,
                      hiddenDiaryIds: _optimisticHiddenDiaryIds,
                      animateChanges: true,
                      makeRoom: _makeRoom,
                      onOpenEditor: _controller.openDiary,
                      onToggleSelection: (noteId, forceSelect) => _controller
                          .toggleSelection(noteId, forceSelect: forceSelect),
                      onArchiveDiary: swipeArchiveEnabled
                          ? (diaryId) => unawaited(
                              _controller.archiveDiaryBySwipe(diaryId),
                            )
                          : null,
                      isSearchResultEmpty: false,
                      selectionAnchor: _selectionAnchor,
                      menuActions: _controller.menuActions(
                        notebooksEnabled: notebooksEnabled,
                      ),
                      sectionHeaderBuilder: _bookSectionHeaders(
                        scopeResolution,
                        displayedItems,
                        hasMore: hasMoreDiaries,
                      ),
                      // 日记本里没筛选时的空列表：“这本还空着”。
                      emptyState:
                          currentNotebook != null &&
                              filterState.selectedTagIds.isEmpty
                          ? NotebookEmptyState(
                              onWriteFirst: manualNotebook == null
                                  ? null
                                  : () => unawaited(
                                      _controller
                                          .openCreateEditorWithDraftPrompt(),
                                    ),
                              onPickExisting: manualNotebook == null
                                  ? null
                                  : () => unawaited(
                                      _scopeController.openAddDiaries(),
                                    ),
                            )
                          : null,
                    ),
            ),
          );
          final loadMoreSlotSliver = SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.only(top: 6),
              child: SizedBox(
                height: 18,
                child: diariesAsync.isLoading
                    ? const DelayedLoadingIndicator(size: 18)
                    : null,
              ),
            ),
          );
          final ascTopClearance =
              (glassTopBars ? viewPadding.top : 0) +
              _headerCollapsibleHeight +
              _tagSectionTopGap +
              _tagBarHeight +
              _tagSectionBottomGap +
              topContentGap;
          // 玻璃顶栏时不让出状态栏：列表滚到状态栏下方，由刊头的玻璃盖住。
          // 底部始终不让：实色时本就为 0，玻璃时列表要滚到悬浮胶囊下方
          // （末尾占位已补上胶囊高度）。双栏时右侧安全区归右栏。
          // 实色时让出的状态栏那一条垫成顶栏色（HomeStatusBarFill）：有背景
          // 时页面底透明，不垫就露出背景、与下面的实色刊头断开；垫在 SafeArea
          // 之外，刊头浮动收起、多选固定时都一直在。
          return HomeStatusBarFill(
            color: statusBarFill,
            child: SafeArea(
              top: !glassTopBars,
              right: !twoPane,
              bottom: false,
              child: ColoredBox(
                color: pageBgColor,
                child: NotificationListener<ScrollNotification>(
                  onNotification: _handlePrimaryScrollNotification,
                  // 快速滚动条叠在列表右缘，替代桌面上默认的滚动条。
                  child: Stack(
                    children: <Widget>[
                      DiariesFastScroller(
                        query: diaryPageQuery,
                        items: displayedItems,
                        hasMore: hasMoreDiaries,
                        listKey: _listSliverKey,
                        chapterTitles: DiariesFastScroller.chapterTitlesFor(
                          scopeResolution.scope,
                          currentNotebook,
                        ),
                        onNeedItems: _ensureDiaryLimit,
                        pinnedExtent: isTimelineAscending
                            ? 0
                            : fastScrollPinnedExtent,
                        padding: fastScrollPadding,
                        enabled: !_tagFiltersExpanded,
                        itemMapOf: isTimeline ? () => _timelineItemMap : null,
                        reverse: isTimelineAscending,
                        visualSortMode: visualSortMode,
                        child: CustomScrollView(
                          key: PageStorageKey<String>(
                            isTimelineAscending
                                ? 'diaries_scroll_timeline_asc'
                                : 'diaries_scroll_${_layoutMode.name}',
                          ),
                          reverse: isTimelineAscending,
                          scrollBehavior: ScrollConfiguration.of(
                            context,
                          ).copyWith(scrollbars: false),
                          slivers: isTimelineAscending
                              ? <Widget>[
                                  SliverToBoxAdapter(
                                    child: Builder(
                                      builder: (BuildContext ctx) {
                                        _listScrollContext = ctx;
                                        return SizedBox(
                                          height: listBottomOffset,
                                        );
                                      },
                                    ),
                                  ),
                                  if (showPinnedStrip) pinnedStripSliver,
                                  mainListSliver,
                                  if (hasMoreDiaries) loadMoreSlotSliver,
                                  notebookHeaderSliver,
                                  SliverToBoxAdapter(
                                    child: SizedBox(height: ascTopClearance),
                                  ),
                                ]
                              : <Widget>[
                                  DiariesHeaderSliver(
                                    pinned: _isSelectionMode,
                                    height: _headerCollapsibleHeight,
                                    glass: glassTopBars,
                                    topInset: viewPadding.top,
                                    link: _topBarLink,
                                    backgroundColor: solidBarColor,
                                    // 刊头不收进内容列：首页各 Tab 的页头标题在任何
                                    // 宽度下都距左缘 16，切换 Tab 时停在同一位置
                                    // （#308）。
                                    child: headerContent,
                                  ),
                                  tagHeader(contentInset),
                                  // 顶栏下缘看得见时（玻璃顶栏，或日记区域有背景、实色
                                  // 栏与透明页面底分开），第一张卡片（或日记本头部卡片）
                                  // 贴着它显得挤：留出四个 Tab 统一的顶部间距
                                  // kHomeTopContentGap，与日历、探索、设置的第一块内容
                                  // 离顶栏一样远。放成随内容滚走的普通 sliver，而不是
                                  // 加高固定的标签栏：滚动后不多占顶栏。经典且无背景时
                                  // 栏与页面同色、下缘看不出来，不插入，布局与改版前
                                  // 逐像素一致。
                                  if (topContentGap > 0)
                                    SliverToBoxAdapter(
                                      key: const ValueKey<String>(
                                        'diaries_top_content_gap',
                                      ),
                                      child: SizedBox(height: topContentGap),
                                    ),
                                  notebookHeaderSliver,
                                  if (showPinnedStrip) pinnedStripSliver,
                                  mainListSliver,
                                  // 还有下一页时常驻一个固定高度的槽位（加载前后
                                  // 列表底部不跳），指示器只在下一页真正加载且超过
                                  // 300ms 时出现：常驻的循环指示器即使滚出屏幕、
                                  // 切到其他 Tab 也会逐帧出帧耗电。
                                  if (hasMoreDiaries) loadMoreSlotSliver,
                                  SliverToBoxAdapter(
                                    // 底部留白用于避让 Home 底部导航和 FAB。
                                    child: SizedBox(height: listBottomOffset),
                                  ),
                                ],
                        ),
                      ),
                      if (isTimelineAscending)
                        Positioned(
                          top: 0,
                          left: 0,
                          right: 0,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              ValueListenableBuilder<double>(
                                valueListenable: _ascHeaderCollapse,
                                builder:
                                    (
                                      BuildContext context,
                                      double collapse,
                                      Widget? child,
                                    ) {
                                      final visibleHeader = _isSelectionMode
                                          ? _headerCollapsibleHeight
                                          : (_headerCollapsibleHeight -
                                                    collapse)
                                                .clamp(
                                                  0.0,
                                                  _headerCollapsibleHeight,
                                                );
                                      final content = SizedBox(
                                        height: visibleHeader,
                                        width: double.infinity,
                                        child: DiariesHeaderViewport(
                                          height: _headerCollapsibleHeight,
                                          child: child!,
                                        ),
                                      );
                                      if (!glassTopBars) {
                                        return ColoredBox(
                                          color: solidBarColor,
                                          child: content,
                                        );
                                      }
                                      return HomeTopBarSurface.upper(
                                        solidColor: solidBarColor,
                                        link: _topBarLink,
                                        child: Padding(
                                          padding: EdgeInsets.only(
                                            top: viewPadding.top,
                                          ),
                                          child: content,
                                        ),
                                      );
                                    },
                                child: headerContent,
                              ),
                              CompositedTransformTarget(
                                key: _tagBarTargetKey,
                                link: _tagBarLayerLink,
                                child: HomeTopBarSurface(
                                  solidColor: solidBarColor,
                                  glassAbove:
                                      viewPadding.top +
                                      _headerCollapsibleHeight,
                                  link: _topBarLink,
                                  child: Padding(
                                    padding: EdgeInsets.symmetric(
                                      horizontal: contentInset,
                                    ),
                                    child: LaunchReveal(
                                      slot: LaunchRevealSlot.filters,
                                      child: tagHeaderContent,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      if (isTimeline)
                        Positioned.fill(
                          child: _buildTimelineOverlays(
                            context: context,
                            isBookOrder: isBookOrder,
                            timelineStyle: timelineStyle,
                            contentInset: contentInset,
                            bottomClearance:
                                viewPadding.bottom + (cornerFab ? 72 : 18),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          );
        }

        return Scaffold(
          backgroundColor: pageBgColor,
          resizeToAvoidBottomInset: false,
          // 日记本卡组画在首页路由之上（盖住底栏、新建按钮与侧边栏），之后
          // 推入的页面（验证、编辑、管理）照常盖在它上面。
          body: OverlayPortal(
            controller: _switcher.portal,
            overlayChildBuilder: (BuildContext context) =>
                NotebookSwitcherOverlay(
                  controller: _switcher,
                  chipReplica: _buildChipReplica,
                ),
            child: Stack(
              children: [
                // 返回键优先处理页面内部状态，再交给路由栈。范围里只有子本拦下
                // 返回（回到上级）：全部日记、未收录与顶层本子都直接放行，应用
                // 退到后台、留在这个范围里（#196），冷启动经记住的范围恢复。
                PopScope(
                  canPop:
                      !_switcherVisible &&
                      !_isSelectionMode &&
                      !_tagFiltersExpanded &&
                      scopeResolution.notebook?.parentId == null &&
                      ref.watch(aiChatReturnProvider) == null,
                  onPopInvokedWithResult: (didPop, result) {
                    if (didPop) {
                      return;
                    }
                    _handlePopBlocked();
                  },
                  child: Focus(
                    focusNode: _keyboardFocusNode,
                    autofocus: true,
                    onKeyEvent: _handleKeyEvent,
                    // 按日记页拿到的宽度排布（宽窗口里已扣掉左侧导航栏）：
                    // 紧凑窗口与改版前一致；中等窗口内容列限宽居中；展开窗口
                    // 为双栏，右栏阅读选中的一篇。左栏始终是 Row 的第一个
                    // 孩子、外包同一种 SizedBox，跨过分界时列表不会被重新挂载
                    // （滚动位置与顶栏状态保留），选中也留着，回到双栏时
                    // 重新显示。
                    child: LayoutBuilder(
                      builder:
                          (BuildContext context, BoxConstraints constraints) {
                            final layout = DiariesPageLayout.resolve(
                              windowClass: AppBreakpoints.of(context),
                              width: constraints.maxWidth,
                              waterfall:
                                  _layoutMode == DiaryLayoutMode.waterfall,
                            );
                            final twoPane = layout.twoPane;
                            _twoPane = twoPane;
                            // 列表可用宽度再扣掉左右安全区（竖屏手机为 0；双栏
                            // 时右侧安全区归右栏）。
                            final listWidth =
                                layout.listWidth -
                                viewPadding.left -
                                (twoPane ? 0 : viewPadding.right);
                            final readingId = twoPane ? _readingDiaryId : null;
                            final readingItem = _readingItem(
                              displayedItems,
                              readingId,
                            );
                            return Row(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: <Widget>[
                                SizedBox(
                                  width: layout.listPaneWidth,
                                  // 列表栏上右滑拉出日记本卡组（右栏阅读区
                                  // 不接）。
                                  child: NotebookSwitcherGesture(
                                    controller: _switcher,
                                    enabled:
                                        notebooksEnabled &&
                                        !_isSelectionMode &&
                                        !_tagFiltersExpanded,
                                    onDragStart:
                                        _pullHint.handleUserInteraction,
                                    child: KeyedSubtree(
                                      key: _switcherPaneKey,
                                      child: listPane(
                                        layout,
                                        listWidth: listWidth,
                                        readingId: readingId,
                                      ),
                                    ),
                                  ),
                                ),
                                if (twoPane)
                                  Expanded(
                                    child: DiaryDetailPane(
                                      diary: readingItem,
                                      host: _readingSelection.host,
                                      showTimelineShortcutsHint:
                                          _layoutMode ==
                                          DiaryLayoutMode.timeline,
                                      paging: readingItem == null
                                          ? null
                                          : _readingSelection.pagingFor(
                                              context,
                                              readingItem.diary.diaryId,
                                            ),
                                    ),
                                  ),
                              ],
                            );
                          },
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// 标签栏最前面的切换胶囊：卡组占着它的位置时不画（由卡组里的副本代替），
  /// 卡组落回时弹一下（[NotebookSwitcherController.chipBounce]）。
  Widget _notebookChip(Widget chip) {
    return ValueListenableBuilder<bool>(
      valueListenable: _switcher.chipHidden,
      child: ScaleTransition(
        scale: _switcher.chipBounce,
        child: KeyedSubtree(key: _switcherChipKey, child: chip),
      ),
      builder: (BuildContext context, bool hidden, Widget? child) => Visibility(
        visible: !hidden,
        maintainSize: true,
        maintainAnimation: true,
        maintainState: true,
        child: child!,
      ),
    );
  }

  /// 卡组收进 / 从切换胶囊打开时盖在胶囊位置上的副本：与真实胶囊同一个
  /// 组件、同一个范围；真实胶囊在玻璃上时副本也按玻璃上的样式画。
  Widget _buildChipReplica(BuildContext context) {
    return Consumer(
      builder: (BuildContext context, WidgetRef ref, Widget? _) {
        final resolution = ref.watch(homeNotebookScopeResolutionProvider);
        Widget chip = NotebookSwitcherChip(
          notebook: resolution.notebook,
          unfiled: resolution.isUnfiled,
          onTap: () {},
        );
        final chipContext = _switcherChipKey.currentContext;
        if (chipContext != null &&
            chipContext.getInheritedWidgetOfExactType<OnGlass>() != null) {
          chip = OnGlass(child: chip);
        }
        return chip;
      },
    );
  }

  /// 日记页的按键：卡组开着时 Esc 先收起它，时间线模式下接管桌面跳转快捷键，
  /// 其余交给双栏阅读的方向键处理。
  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    if (_switcherVisible &&
        event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.escape) {
      if (!_switcher.closeDeckMenu()) _switcher.close();
      return KeyEventResult.handled;
    }
    if (AppPlatform.isDesktop &&
        _layoutMode == DiaryLayoutMode.timeline &&
        event is KeyDownEvent &&
        !_isSelectionMode) {
      final hw = HardwareKeyboard.instance;
      final primaryMod = AppPlatform.isMacOS
          ? hw.isMetaPressed
          : hw.isControlPressed;
      if (primaryMod &&
          !hw.isAltPressed &&
          event.logicalKey == LogicalKeyboardKey.keyG) {
        unawaited(_openTimelineJumpSheet());
        return KeyEventResult.handled;
      }
      if (hw.isAltPressed &&
          !primaryMod &&
          (event.logicalKey == LogicalKeyboardKey.arrowUp ||
              event.logicalKey == LogicalKeyboardKey.arrowDown)) {
        final delta = event.logicalKey == LogicalKeyboardKey.arrowDown ? 1 : -1;
        unawaited(_stepTimelineDay(delta));
        return KeyEventResult.handled;
      }
      if (!primaryMod &&
          !hw.isAltPressed &&
          event.logicalKey == LogicalKeyboardKey.home) {
        unawaited(
          _timelineController.scrollToTop(
            context,
            _resolveListScrollController(),
          ),
        );
        return KeyEventResult.handled;
      }
    }
    return _readingSelection.handleKeyEvent(node, event);
  }

  /// 右栏要显示的那一篇：在当前显示的列表里按 [readingId] 找（找不到时为
  /// null，右栏显示“选一篇日记来读”）。
  static DiaryWithTags? _readingItem(
    List<DiaryWithTags> displayedItems,
    String? readingId,
  ) {
    if (readingId == null) {
      return null;
    }
    for (final item in displayedItems) {
      if (item.diary.diaryId == readingId) {
        return item;
      }
    }
    return null;
  }

  /// 书序分隔行：只在普通日记本按书序、选着“全部”章节、列表布局且本子有
  /// 章节时提供（瀑布流不分隔，保持简单）。只在这时订阅本子的章节归属，
  /// 其他情况不多一条查询。
  Widget? Function(BuildContext, int)? _bookSectionHeaders(
    HomeNotebookScopeResolution resolution,
    List<DiaryWithTags> displayedItems, {
    required bool hasMore,
  }) {
    final notebook = resolution.notebook;
    if (notebook == null ||
        !notebook.isManual ||
        resolution.sort != NotebookSort.book ||
        resolution.state.chapterId != null ||
        resolution.state.unassignedChapterOnly ||
        _layoutMode != DiaryLayoutMode.list ||
        notebook.payload.chapters.isEmpty) {
      return null;
    }
    final entryChapters = ref
        .watch(notebookEntryChaptersProvider(notebook.id))
        .value;
    if (entryChapters == null) {
      return null;
    }
    return notebookBookSectionHeaders(
      diaries: displayedItems,
      chapters: notebook.payload.chapters,
      entryChapters: entryChapters,
      hasMore: hasMore,
    );
  }

  /// 日记页当前是否有内部状态需要拦截返回键（供外层 [HomePage] 的 PopScope
  /// 判断是否让位）。
  bool _handlesBackInternally() =>
      _switcher.isVisible ||
      _isSelectionMode ||
      _tagFiltersExpanded ||
      _scopeController.resolution.notebook?.parentId != null;

  /// 返回被拦下时的顺序：收起日记本卡组（里面开着长按菜单时先收菜单）→
  /// 退出多选 → 收起展开的标签栏 →
  /// AI 卡片带过来的回到那段对话（`aiChatReturnProvider`）→ 子本里回到上级
  /// 本子。顶层本子与未收录不拦返回，不在这里回到全部日记。
  ///
  /// 日记页在 Home 里保活，切到别的 Tab 后它的 PopScope 仍会收到返回；那时
  /// 返回只用于切回日记页（Home 处理），后两步只在日记页可见时执行。
  void _handlePopBlocked() {
    if (_switcher.isVisible) {
      if (!_switcher.closeDeckMenu()) _switcher.close();
      return;
    }
    if (_isSelectionMode) {
      _controller.clearSelection();
      return;
    }
    if (!TickerMode.valuesOf(context).enabled) {
      return;
    }
    if (_tagFiltersExpanded) {
      _animateTagFiltersTo(false);
      return;
    }
    // 是 AI 卡片带到这本 / 这页来的：返回回到那段对话，而不是上一级日记本
    // 或退出应用。
    if (ref.read(aiChatReturnProvider) != null) {
      unawaited(reopenAiChat(context, ref));
      return;
    }
    _scopeController.back();
  }

  void _syncTagFiltersExpanded() {
    if (_tagFilterExpansionController.value >= 1) {
      _pullHint.handleExpanded();
    }
    final expanded = _tagFilterExpansionController.value > 0;
    if (expanded != _tagFiltersExpanded && mounted) {
      setState(() => _tagFiltersExpanded = expanded);
    }
  }

  /// 标签栏的候选标签：全部日记时为全部标签；日记本里只留本子里用到的与
  /// 已选的（[scopeTagIds] 还没查出来时先显示全部）。
  List<Tag> _scopeTags(
    List<Tag> tags,
    Set<int>? scopeTagIds,
    Set<int> selectedTagIds,
  ) {
    if (scopeTagIds == null) {
      return tags;
    }
    final filtered = <Tag>[
      for (final tag in tags)
        if (scopeTagIds.contains(tag.id) || selectedTagIds.contains(tag.id))
          tag,
    ];
    // 内容没变时沿用上次的列表实例，下游的标签缓存按引用复用。
    final previous = _cachedScopeTags;
    if (previous != null &&
        previous.length == filtered.length &&
        identical(_cachedScopeTagsSource, tags) &&
        _sameTagIds(previous, filtered)) {
      return previous;
    }
    _cachedScopeTagsSource = tags;
    return _cachedScopeTags = filtered;
  }

  List<Tag>? _cachedScopeTags;
  List<Tag>? _cachedScopeTagsSource;

  static bool _sameTagIds(List<Tag> a, List<Tag> b) {
    for (var index = 0; index < a.length; index++) {
      if (a[index].id != b[index].id) {
        return false;
      }
    }
    return true;
  }

  Future<void> _openCreateFromHomeFab() async {
    await _controller.openCreateEditorWithDraftPrompt(fromCreateButton: true);
  }

  void _handlePullHintChanged() {
    if (mounted) setState(() {});
  }

  bool _handlePrimaryScrollNotification(ScrollNotification notification) {
    if (notification.depth != 0 || notification.metrics.axis != Axis.vertical) {
      return false;
    }

    // 用户自己滑动列表（拖动或滚轮；快速滚动条的跳转不算）。
    if (notification is UserScrollNotification &&
        notification.direction != ScrollDirection.idle) {
      _pullHint.handleUserInteraction();
    }

    if (notification.metrics.extentAfter < _loadMoreTriggerExtent) {
      _requestLoadMoreDiaries();
    }

    if (_layoutMode == DiaryLayoutMode.timeline &&
        (notification is ScrollUpdateNotification ||
            notification is ScrollEndNotification)) {
      _timelineController.handleScroll(
        metrics: notification.metrics,
        topBarBottomY: _currentTagBarGlobalBottomY(),
        trackReturnDismiss: notification is ScrollUpdateNotification,
        scrollDelta: notification is ScrollUpdateNotification
            ? notification.scrollDelta
            : null,
        reversed: _isTimelineAscending,
      );
      _scheduleTimelineAnchorSync(notification.metrics);
    }

    if (notification is ScrollEndNotification) {
      _fabScrollDeltaAccumulator = 0;
      return false;
    }

    if (notification is! ScrollUpdateNotification) {
      return false;
    }
    final delta = notification.scrollDelta;
    if (delta == null || delta.abs() < 0.5) {
      return false;
    }

    if (_isTimelineAscending && !_isSelectionMode) {
      if (notification.metrics.pixels <= 0) {
        _ascHeaderCollapse.value = 0;
      } else {
        _ascHeaderCollapse.value = (_ascHeaderCollapse.value + delta).clamp(
          0.0,
          _headerCollapsibleHeight,
        );
      }
    }

    if (notification.metrics.pixels <= 0) {
      _fabScrollDeltaAccumulator = 0;
      _updateFabVisibilityByScroll(true);
      return false;
    }

    _fabScrollDeltaAccumulator += delta;
    if (_fabScrollDeltaAccumulator >= _fabToggleScrollThreshold) {
      _fabScrollDeltaAccumulator = 0;
      _updateFabVisibilityByScroll(false);
      return false;
    }
    if (_fabScrollDeltaAccumulator <= -_fabToggleScrollThreshold) {
      _fabScrollDeltaAccumulator = 0;
      _updateFabVisibilityByScroll(true);
      return false;
    }
    return false;
  }

  void _handleTagFilterDragStart() {
    _pullHint.handleUserInteraction();
    _tagFilterExpansionController.stop();
    _tagFilterDragDelta = 0;
  }

  void _handleTagFilterDragUpdate(double delta, double expansionExtent) {
    // The sliver extent and the bar's clipping viewport share this normalized
    // progress, so the content follows the finger without a second animation.
    _tagFilterDragDelta += delta;
    if (expansionExtent <= 0) {
      return;
    }
    final nextProgress =
        (_tagFilterExpansionController.value + delta / expansionExtent).clamp(
          0.0,
          1.0,
        );
    _tagFilterExpansionController.value = nextProgress;
  }

  void _handleTagFilterDragEnd(double velocity) {
    // A deliberate short pull should not require traversing half of the
    // visible panel. Use net displacement for slow gestures so moving back
    // towards the start cancels the intent; tiny movements retain the nearest
    // state, while a fling can still override the final position.
    final bool shouldExpand;
    if (velocity.abs() >= _tagFilterFlingVelocity) {
      shouldExpand = velocity > 0;
    } else if (_tagFilterDragDelta.abs() >= _tagFilterDragCommitDistance) {
      shouldExpand = _tagFilterDragDelta > 0;
    } else {
      shouldExpand = _tagFilterExpansionController.value >= 0.5;
    }
    _animateTagFiltersTo(shouldExpand);
  }

  void _animateTagFiltersTo(bool expanded) {
    final target = expanded ? 1.0 : 0.0;
    final duration = ExpressiveMotion.duration(context, _tagFilterSnapDuration);
    if (duration == Duration.zero) {
      _tagFilterExpansionController.value = target;
      return;
    }
    unawaited(
      _tagFilterExpansionController.animateTo(
        target,
        duration: duration,
        curve: ExpressiveMotion.effects,
      ),
    );
  }

  /// 解析当前可见日记列表，并在输入不变时复用上次结果。
  ///
  /// 缓存失效条件：
  /// 1) provider 返回的日记源引用发生变化（换排序即换查询，源引用随之变化）；
  /// 2) 乐观隐藏集合变化（归档/删除过渡）。
  List<DiaryWithTags> _resolveVisibleItems(List<DiaryWithTags> sourceItems) {
    final hiddenSignature = _buildDiaryIdSignature(_optimisticHiddenDiaryIds);
    final canReuseCache =
        identical(sourceItems, _cachedVisibleSourceItemsRef) &&
        _cachedHiddenDiaryIdsSignature == hiddenSignature;
    if (canReuseCache) {
      return _cachedVisibleItems;
    }

    final resolved = _controller.buildVisibleItems(sourceItems);
    _cachedVisibleSourceItemsRef = sourceItems;
    _cachedHiddenDiaryIdsSignature = hiddenSignature;
    _cachedVisibleItems = resolved;
    return resolved;
  }

  /// 解析顶部标签筛选列表，并在可复用时直接返回缓存。
  List<Tag> _resolveTagFiltersForDisplay({
    required List<Tag> allTags,
    required List<DiaryWithTags> visibleItems,
    required String keyword,
  }) {
    final normalizedKeyword = keyword.trim();
    final canReuseCache =
        identical(allTags, _cachedTagFilterSourceTagsRef) &&
        identical(visibleItems, _cachedTagFilterVisibleItemsRef) &&
        _cachedTagFilterKeyword == normalizedKeyword;
    if (canReuseCache) {
      return _cachedTagFilters;
    }

    final resolved = _controller.buildTagFiltersForDisplay(
      allTags: allTags,
      visibleItems: visibleItems,
      keyword: normalizedKeyword,
    );
    _cachedTagFilterSourceTagsRef = allTags;
    _cachedTagFilterVisibleItemsRef = visibleItems;
    _cachedTagFilterKeyword = normalizedKeyword;
    _cachedTagFilters = resolved;
    return resolved;
  }

  String _buildDiaryIdSignature(Set<String> ids) {
    if (ids.isEmpty) {
      return '';
    }
    final sorted = ids.toList()..sort();
    return sorted.join(',');
  }

  /// 构建当前分页上下文签名。
  ///
  /// 当关键词、标签筛选、排序或范围（全部日记 / 日记本）发生变化时，签名会
  /// 变化，分页会自动回到首屏 20 条。
  String _buildPagingSignature(
    DiaryFilterState filterState, {
    required DiarySortMode sortMode,
    required DiaryListScope scope,
    bool ignorePinned = false,
  }) {
    final normalizedKeyword = filterState.keyword.trim();
    final sortedTagIds = filterState.selectedTagIds.toList()..sort();
    return '$normalizedKeyword|${sortedTagIds.join(",")}|${sortMode.name}'
        '|$scope|$ignorePinned';
  }

  /// 同步分页状态与筛选条件。
  ///
  /// 只要筛选条件变化，就重置分页窗口，避免旧分页状态污染新结果集。
  void _syncPagingStateWithFilterSignature(String signature) {
    if (_pagingSignature == signature) {
      return;
    }
    _pagingSignature = signature;
    _hasMoreDiaries = false;
    _visibleDiaryLimit = _diaryPageSize;
    _isPagingCooldown = false;
    _pagingCooldownTimer?.cancel();
    _pagingCooldownTimer = null;
  }

  /// 请求加载下一批日记（每次 +20）。
  ///
  /// 数据库查询会随 [_visibleDiaryLimit] 变化重新带 `LIMIT` 拉取窗口，
  /// 因此这里不再依赖全量结果数量，只根据 provider 返回的 hasMore 推进。
  void _requestLoadMoreDiaries() {
    if (_isPagingCooldown || !_hasMoreDiaries) {
      return;
    }
    setState(() {
      _visibleDiaryLimit += _diaryPageSize;
      _isPagingCooldown = true;
    });
    // 冷却只是“连续触底时不重复加页”的节流标志，与 UI 无关，到期无需重建；
    // 底部加载指示器只由 hasMore 决定（下一页返回前仍为 true）。
    _pagingCooldownTimer?.cancel();
    _pagingCooldownTimer = Timer(const Duration(milliseconds: 140), () {
      _isPagingCooldown = false;
    });
  }

  /// 快速滚动条要跳到还没加载的部分：一次把窗口放大到 [count] 篇（取整到
  /// 整页），不逐页追加；筛选、排序或范围变化时照常回到首屏窗口。
  void _ensureDiaryLimit(int count) {
    if (count <= _visibleDiaryLimit || !mounted) {
      return;
    }
    final pages = (count + _diaryPageSize - 1) ~/ _diaryPageSize;
    setState(() => _visibleDiaryLimit = pages * _diaryPageSize);
  }

  void _updateFabVisibilityByScroll(bool visible) {
    if (_fabVisibleByScroll == visible) {
      return;
    }
    _fabVisibleByScroll = visible;
    widget.onFabVisibilityChanged?.call(visible);
  }

  ScrollController? _resolveListScrollController() {
    final ctx = _listScrollContext;
    if (ctx != null && ctx.mounted) {
      final primary = PrimaryScrollController.maybeOf(ctx);
      if (primary != null) return primary;
    }
    return PrimaryScrollController.maybeOf(context);
  }

  TimelineJumpIndex _currentTimelineJumpIndex() {
    final query = _currentDiaryPageQuery;
    if (query == null) return TimelineJumpIndex.empty;
    final boundary = ref.read(diaryDayBoundaryProvider);
    final overviews =
        ref.read(timelineOverviewsProvider(query.scope)).value ??
        const <ExploreDiaryOverview>[];
    if (overviews.isNotEmpty) {
      return TimelineJumpIndex.fromOverviews(
        overviews,
        requiredTagIds: query.requiredTagIds.toSet(),
        keyword: query.keyword,
        boundary: boundary,
      );
    }
    // 概览流尚未到达时用当前已加载列表兜底，确保跳转和拨盘即刻可用。
    final fallback = <ExploreDiaryOverview>[
      for (final item in _lastDisplayedItems)
        ExploreDiaryOverview(
          diaryId: item.diary.diaryId,
          title: item.diary.title,
          contentText: item.diary.contentText,
          metadata: item.diary.metadata,
          createdAt: item.diary.createdAt,
          updatedAt: item.diary.updatedAt,
          tags: item.tags,
          cover: item.diary.cover,
        ),
    ];
    return TimelineJumpIndex.fromOverviews(fallback, boundary: boundary);
  }

  Future<void> _jumpTimelineToDate(
    DateTime day, {
    bool recordReturn = true,
  }) async {
    final behavior = ref.read(diaryTimelineBehaviorProvider);
    final index = _currentTimelineJumpIndex();
    await _timelineController.jumpToDate(
      context: context,
      targetDate: day,
      index: index,
      scrollController: _resolveListScrollController(),
      recordReturnTicket: recordReturn && behavior.jumpBack,
      onEnsureLoaded: (int count) async {
        _ensureDiaryLimit(count);
      },
    );
  }

  Future<void> _stepTimelineDay(int delta) async {
    final index = _currentTimelineJumpIndex();
    await _timelineController.stepDay(
      context: context,
      delta: delta,
      index: index,
      scrollController: _resolveListScrollController(),
      onEnsureLoaded: (int count) async {
        _ensureDiaryLimit(count);
      },
    );
  }

  Future<void> _openTimelineJumpSheet() async {
    final resolution = ref.read(homeNotebookScopeResolutionProvider);
    final isBookOrder =
        resolution.scope is DiaryNotebookScope &&
        (resolution.scope as DiaryNotebookScope).bookOrder;
    if (isBookOrder) {
      await _openTimelineChapterDirectory(resolution.notebook);
      return;
    }
    final index = _currentTimelineJumpIndex();
    final features = ref.read(appFeaturesProvider);
    final firstWeekday = _firstWeekday;
    if (!mounted) return;
    await showTimelineJumpSheet(
      context,
      index: index,
      currentDate: _timelineController.currentAnchorDate,
      firstWeekday: firstWeekday,
      showOpenInCalendar: features.calendar,
      onSelectDate: (DateTime day) => unawaited(_jumpTimelineToDate(day)),
      onOpenInCalendar: features.calendar
          ? (DateTime day) {
              ref.read(calendarFocusRequestProvider.notifier).request(day);
              ref
                  .read(homeTabRequestProvider.notifier)
                  .request(HomeTab.calendar);
            }
          : null,
    );
  }

  Future<void> _openTimelineChapterDirectory(NotebookView? notebook) async {
    if (notebook == null) return;
    final chapters = notebook.payload.chapters;
    final entryChapters =
        ref.read(notebookEntryChaptersProvider(notebook.id)).value ??
        const <String, String?>{};
    final counts = <String?, int>{};
    for (final cid in entryChapters.values) {
      counts[cid] = (counts[cid] ?? 0) + 1;
    }
    await showTimelineChapterDirectorySheet(
      context,
      chapters: chapters,
      countsByChapterId: counts,
      onSelectChapterId: (String? cid) {
        _timelineController.jumpToChapter(
          context: context,
          chapterKey: cid ?? '__unassigned__',
        );
      },
    );
  }

  bool _timelineAnchorSyncScheduled = false;
  ScrollMetrics? _lastTimelineScrollMetrics;

  void _scheduleTimelineAnchorSync(ScrollMetrics metrics) {
    _lastTimelineScrollMetrics = metrics;
    if (_timelineAnchorSyncScheduled) return;
    _timelineAnchorSyncScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _timelineAnchorSyncScheduled = false;
      if (!mounted || _layoutMode != DiaryLayoutMode.timeline) return;
      final latest = _lastTimelineScrollMetrics;
      if (latest == null) return;
      _timelineController.syncStickyAnchor(
        metrics: latest,
        topBarBottomY: _currentTagBarGlobalBottomY(),
        reversed: _isTimelineAscending,
      );
    });
  }

  double _currentTagBarGlobalBottomY() {
    final ctx = _tagBarTargetKey.currentContext;
    if (ctx != null && ctx.mounted) {
      final render = ctx.findRenderObject();
      if (render is RenderBox && render.attached && render.hasSize) {
        return render.localToGlobal(Offset(0, render.size.height)).dy;
      }
    }
    return _lastTopBarBottomY;
  }

  Widget _buildTimelineOverlays({
    required BuildContext context,
    required bool isBookOrder,
    required DiaryTimelineStyle timelineStyle,
    required double contentInset,
    required double bottomClearance,
  }) {
    final behavior = ref.watch(diaryTimelineBehaviorProvider);
    final calendarEnabled = ref.watch(
      appFeaturesProvider.select((f) => f.calendar),
    );
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    return ListenableBuilder(
      listenable: _timelineController,
      builder: (BuildContext context, Widget? _) {
        final stickyDate = _timelineController.currentAnchorDate;
        final showSticky =
            !isBookOrder &&
            !_tagFiltersExpanded &&
            behavior.sticky &&
            timelineStyle.anchor != TimelineAnchorStyle.none &&
            _timelineController.showStickyAnchor &&
            stickyDate != null;
        final showReturn =
            behavior.jumpBack && _timelineController.hasReturnTicket;
        final showBackToday =
            !isBookOrder &&
            behavior.backToday &&
            _timelineController.showBackToToday;
        if (!showSticky && !showReturn && !showBackToday) {
          return const SizedBox.shrink();
        }
        final today = ref.watch(diaryTodayProvider);
        final stickyOffsetX = contentInset + kTimelineHorizontalPadding;
        return Stack(
          children: <Widget>[
            if (showSticky)
              PositionedDirectional(
                top: 0,
                start: 0,
                child: CompositedTransformFollower(
                  link: _tagBarLayerLink,
                  showWhenUnlinked: false,
                  targetAnchor: isRtl
                      ? Alignment.bottomRight
                      : Alignment.bottomLeft,
                  followerAnchor: isRtl
                      ? Alignment.topRight
                      : Alignment.topLeft,
                  offset: Offset(isRtl ? -stickyOffsetX : stickyOffsetX, 8),
                  child: TimelineStickyAnchor(
                    date: stickyDate,
                    movingDown: _timelineController.anchorMovingDown,
                    isToday: stickyDate == today,
                    dialEnabled: behavior.anchorDial,
                    onTap: () {
                      switch (behavior.anchorTap) {
                        case TimelineAnchorTap.start:
                          if (_timelineController.isAtStartOfDate(
                            stickyDate,
                            topBarBottomY: _currentTagBarGlobalBottomY(),
                          )) {
                            unawaited(_openTimelineJumpSheet());
                          } else {
                            unawaited(
                              _jumpTimelineToDate(
                                stickyDate,
                                recordReturn: false,
                              ),
                            );
                          }
                        case TimelineAnchorTap.jump:
                          unawaited(_openTimelineJumpSheet());
                        case TimelineAnchorTap.calendar:
                          if (calendarEnabled) {
                            ref
                                .read(calendarFocusRequestProvider.notifier)
                                .request(stickyDate);
                            ref
                                .read(homeTabRequestProvider.notifier)
                                .request(HomeTab.calendar);
                          } else {
                            unawaited(_openTimelineJumpSheet());
                          }
                      }
                    },
                    onLongPress: () {
                      if (_isSelectionMode) {
                        _controller.selectDayEntries(stickyDate);
                      } else {
                        unawaited(_openTimelineJumpSheet());
                      }
                    },
                    onDialStep: (int delta) =>
                        unawaited(_stepTimelineDay(delta)),
                  ),
                ),
              ),
            if (showReturn || showBackToday)
              Positioned(
                left: 0,
                right: 0,
                bottom: bottomClearance,
                child: Center(
                  child: TimelineFloatingPills(
                    showReturnTicket: showReturn,
                    returnOriginDate: _timelineController.returnOriginDate,
                    showBackToToday: showBackToday,
                    backToTodayPointsDown: _isTimelineAscending,
                    onReturnToOrigin: () => unawaited(
                      _timelineController.returnToOrigin(
                        context,
                        _resolveListScrollController(),
                      ),
                    ),
                    onBackToToday: () => unawaited(
                      _timelineController.scrollToToday(
                        context,
                        _resolveListScrollController(),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}
