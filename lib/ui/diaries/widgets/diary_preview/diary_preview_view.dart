import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:appflowy_editor/appflowy_editor.dart' as af;
import 'package:node_diary/ui/diaries/controllers/diary_editor_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/theme/expressive_motion.dart';
import '../../../../core/database/app_database.dart';
import '../../../../core/database/content_codec.dart';
import '../../../../core/services/app_platform.dart';
import '../../../../core/services/app_service.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../home/widgets/home_hint_visibility_scope.dart';
import '../../../notebooks/controllers/notebook_navigation.dart';
import '../../../notebooks/providers/notebook_providers.dart';
import '../../../notebooks/viewmodels/notebook_view.dart';
import '../../../settings/providers/app_features_provider.dart';
import '../../../widgets/action_loading_overlay.dart';
import '../../../widgets/delayed_loading_indicator.dart';
import '../../../widgets/floating_top_bar/floating_island.dart';
import '../../../widgets/floating_top_bar/floating_top_bar_host.dart';
import '../../../widgets/image_viewer_hero.dart';
import '../../controllers/diary_comment_flows.dart';
import '../../controllers/diary_preview_extras.dart';
import '../../controllers/diary_preview_edit_flow.dart';
import '../../controllers/diary_preview_export_controller.dart';
import '../../controllers/diary_preview_long_image_renderer.dart';
import '../../controllers/diary_preview_scroll_memory.dart';
import '../../controllers/diary_quote_annotation_controller.dart';
import '../../controllers/diary_quote_navigation.dart';
import '../../controllers/diary_tag_search_flow.dart';
import '../../controllers/diary_toc_controller.dart';
import '../../controllers/diary_toc_scroll_targets.dart';
import '../../controllers/diary_todo_autosave_controller.dart';
import '../../models/diary_find_query.dart';
import '../../models/diary_preview_result.dart';
import '../../models/diary_preview_style/diary_preview_style.dart';
import '../../models/time_capsule.dart';
import '../../pages/locked_diary_page.dart';
import '../../providers/diary_detail_provider.dart';
import '../../providers/diary_mood_palette_provider.dart';
import '../../providers/diary_preview_style_provider.dart';
import '../../providers/diary_scroll_position_provider.dart';
import '../../viewmodels/diary_preview_resolved_style.dart';
import '../../viewmodels/diary_preview_view_data.dart';
import 'diary_preview_chrome_board.dart';
import 'diary_preview_content.dart';
import 'diary_preview_dialogs.dart';
import 'diary_preview_find.dart';
import 'diary_preview_host.dart';
import 'diary_preview_more_menu.dart';
import 'diary_preview_neighbors.dart';
import 'diary_preview_surface.dart';
import 'diary_preview_top_bar.dart';
import '../diary_comments/diary_comment_focus_controller.dart';
import '../diary_editor/diary_quote_tap_layer.dart';
import '../diary_toc/diary_toc_glow.dart';
import '../diary_toc/diary_toc_overlay.dart';
import '../diary_toc/diary_toc_shortcuts.dart';
import '../../../app_surface/widgets/app_page_backdrop.dart';

/// 一篇日记的预览（阅读优先）：数据、只读正文与动作。
///
/// 输入：日记业务 id，可选的入口数据（同一篇的 `DiaryWithTags`，首帧直接
/// 渲染）与列表封面抓取的共享元素（本组件销毁时释放）。输出：整页
/// Scaffold；未解封的时间胶囊内联显示封存页。副作用：勾选待办写库（见
/// [DiaryTodoAutoSaveController]）、分享、导出与删除。
///
/// 状态：详情查询返回前用入口数据渲染，返回后由最新数据接管；正文只在内容
/// 变化时重建 原生块控制器。
///
/// 放在翻页器（`DiaryPreviewPager`）里时：[paging] 给出位置与相邻篇，
/// [onBusyChanged] 报告导出 / 分享长图的忙碌态（翻页器据此暂停翻页），共享
/// 元素的标签与占位画面的所有权由翻页器决定（见 [coverHeroTag]、
/// [ownsCoverHero]）。
///
/// 正文查找（只找不替换）见 [DiaryPreviewFindHost]：“更多 → 查找”、桌面
/// Ctrl / ⌘ + F（路由层经 [DiaryPreviewFindShortcuts] 转交），从搜索结果打开
/// 时带着搜索词（[initialFind]）。
///
/// 嵌在页面里（宽窗口日记页的右栏）时传入 [host]：顶栏没有返回按钮，头图
/// 不建立共享元素（列表卡片与右栏同在一个路由，同名 Hero 会冲突），删除与
/// “日记不见了”交给宿主而不是退出路由；未解封的胶囊同样内联显示封存页
/// （也没有返回按钮）。[paging] 的上一篇 / 下一篇由宿主给出（在列表里换选）。
class DiaryPreviewView extends ConsumerStatefulWidget {
  const DiaryPreviewView({
    super.key,
    required this.diaryId,
    this.initialDetail,
    this.coverHero,
    this.ownsCoverHero = true,
    this.coverHeroTag,
    this.paging,
    this.onBusyChanged,
    this.host,
    this.initialFind,
  });

  final String diaryId;

  /// 入口已持有的同一篇日记（`diary.diaryId` 必须等于 [diaryId]）。
  final DiaryWithTags? initialDetail;

  /// 列表封面抓取的画面：头图以它为共享元素落点与占位。
  final ImageViewerHero? coverHero;

  /// 为 true 时本组件销毁即释放 [coverHero]；翻页器里翻走的初始页会被回收
  /// 又可能翻回来，占位画面改由翻页器在路由结束时释放。
  final bool ownsCoverHero;

  /// 头图的共享元素标签；null 时为 `diaryCoverHeroTag`（返回时飞回列表卡片）。
  final Object? coverHeroTag;

  /// 在翻页顺序里的位置；单篇打开时为 null。
  final DiaryPreviewPaging? paging;

  /// 导出、分享长图等忙碌态变化时回调。
  final ValueChanged<bool>? onBusyChanged;

  /// 嵌在页面里时的宿主；独立路由时为 null。
  final DiaryPreviewHost? host;

  /// 打开后带着的查找条件（从搜索结果打开）：查找栏显示、跳到第一处，不弹
  /// 键盘；正文里没有匹配时不打开。
  final DiaryFindQuery? initialFind;

  /// 翻页器离屏缓存页的延迟解码阈值：正文 JSON 达到此大小时，在尚未滑入视口
  /// （`TickerMode` 关闭）前跳过正文解析与编辑器构建，避免浏览相邻短日记时
  /// 被百万字邻页拖慢；一旦开始滑动露出该页立即绑定。
  static const int kOffscreenDeferContentBytes = 128 * 1024;

  /// 仅测试用：覆盖后台 Isolate 解码开关（默认仅在真实 [WidgetsFlutterBinding]
  /// 下自动启用，避免 `TestWidgetsFlutterBinding` 的 FakeAsync 与真实线程竞态）。
  @visibleForTesting
  static bool? debugForceBackgroundDecode;

  /// 仅测试用：替换后台解码执行器（例如用 Completer 精确暂停在解码交接窗口）。
  @visibleForTesting
  static Future<Map<String, dynamic>> Function(String contentRaw)?
  debugBackgroundDecoder;

  @override
  ConsumerState<DiaryPreviewView> createState() => _DiaryPreviewViewState();
}

class _DiaryPreviewViewState extends ConsumerState<DiaryPreviewView>
    with DiaryPreviewFindHost<DiaryPreviewView> {
  final GlobalKey _contentBoxKey = GlobalKey();
  final GlobalKey _commentsKey = GlobalKey();
  final DiaryQuoteAnnotationController _quoteAnnotations =
      DiaryQuoteAnnotationController();
  final DiaryCommentsFocusController _commentsFocus =
      DiaryCommentsFocusController();

  /// 页头末尾的锚点：浮岛的标题胶囊在它滚过之后浮出。
  final GlobalKey _titleAnchor = GlobalKey();

  /// 放在 [DiaryPreviewSurface.content] 内部，用于向所属浮岛顶栏申请隐藏锁。
  final GlobalKey _scrollSurfaceKey = GlobalKey();

  /// 翻页器收浮岛内容的看板（不在翻页器里时为 null），销毁时从上面撤下。
  DiaryPreviewChromeBoard? _chromeBoard;
  late final ScrollController _scrollController;
  DiaryLongImageSnapshot? _latestLongImageSnapshot;
  late final DiaryPreviewExportController _export =
      DiaryPreviewExportController(
        readLongImageSnapshot: _readLongImageSnapshot,
        onHint: _showHint,
      )..addListener(_handleExportChanged);
  late final DiaryTodoAutoSaveController _todoAutoSave;
  late final DiaryScrollMemoryStore _scrollMemoryStore;
  late final DiaryPreviewScrollMemory _scrollMemory;
  bool _rememberScrollPosition = true;

  DiaryEditorController? _controller;
  DiaryTocController? _tocController;
  DiaryPreviewTocRequests? _tocRequests;
  int _lastTocRequestSeq = 0;
  int _tocEntranceSeq = 0;
  bool _tocEnabled = false;
  String? _lastActiveDiaryId;
  String? _boundContentRaw;
  String? _deferredContentRaw;
  String? _pendingDecodeContentRaw;
  DiaryWithTags? _pendingDecodeDetail;
  int _decodeEpoch = 0;
  bool _tickerEnabled = true;
  StreamSubscription<af.EditorTransactionValue>? _docChanges;
  DiaryWithTags? _latestDetail;
  DiaryWithTags? _currentDetail;
  DiaryPreviewViewData? _viewData;
  bool _hadLoadedData = false;
  bool _reportedBusy = false;

  /// 已有旧正文控制器，但最新详情正文不同（例如新版长文仍在后台 Isolate 解码中）。
  /// 交接完成前禁止旧控制器触发任何待办写回，避免旧正文覆写数据库里的新版。
  bool get _hasPendingBodyHandoff {
    final latest = _latestDetail;
    return _controller != null &&
        latest != null &&
        _boundContentRaw != latest.diary.content;
  }

  @override
  void initState() {
    super.initState();
    // 嵌在宽窗口右栏（host != null）时位于首页 tab_diaries 的 PageStorageKey
    // 之下；换选日记应从头开始，不读写外层 PageStorage。
    _scrollController = ScrollController(keepScrollOffset: widget.host == null);
    // 待办可能在本组件销毁时才补写（翻走后被回收、勾完立即返回），那时已
    // 不能再用 ref：写库与刷新详情都经提前取得的 container。
    final container = ProviderScope.containerOf(context, listen: false);
    final diaryId = widget.diaryId;
    _todoAutoSave = DiaryTodoAutoSaveController(
      readDetail: () => _hasPendingBodyHandoff ? null : _currentDetail,
      readDocument: () => _hasPendingBodyHandoff ? null : _controller?.document,
      readDatabase: () => container.read(appDatabaseProvider),
      onSaved: () => container.invalidate(diaryDetailProvider(diaryId)),
      onSaveError: (error) =>
          _showHint(context.l10n.autoT0087(error.toString())),
    );
    // 提前缓存存储实例与开关状态：dispose 时不再经 container.read 访问 Provider，
    // 防止整棵 ProviderScope 卸载时容器已先释放导致 StateError。
    _scrollMemoryStore = container.read(diaryScrollMemoryProvider);
    _rememberScrollPosition = container
        .read(diaryPreviewBehaviorProvider)
        .rememberScrollPosition;
    _scrollMemory = DiaryPreviewScrollMemory(
      diaryId: diaryId,
      scrollController: _scrollController,
      readEditorController: () => _controller,
      readStore: () => _scrollMemoryStore,
      readEnabled: () => _rememberScrollPosition,
      readSuppressed: () => false,
      readTopBarContext: () => _scrollSurfaceKey.currentContext,
      isMounted: () => mounted,
      hasInitialFind: widget.initialFind != null,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final tickerEnabled = TickerMode.valuesOf(context).enabled;
    final becameActive = tickerEnabled && !_tickerEnabled;
    _tickerEnabled = tickerEnabled;
    _scrollMemory.onActiveChanged(tickerEnabled);
    _scrollMemory.onRouteCurrentChanged(
      ModalRoute.isCurrentOf(context) ?? true,
    );
    if (becameActive) {
      final deferred = _deferredContentRaw;
      final latest = _latestDetail ?? _currentDetail;
      if (deferred != null && latest != null) {
        _deferredContentRaw = null;
        _bindController(latest);
      }
    }
    final requests = DiaryPreviewTocRequests.maybeOf(context);
    if (!identical(_tocRequests, requests)) {
      _tocRequests?.removeListener(_onTocRequest);
      _tocRequests?.activeDiaryId.removeListener(_onActiveDiaryChanged);
      _tocRequests = requests;
      _lastTocRequestSeq = requests?.seq ?? 0;
      _lastActiveDiaryId = requests?.activeDiaryId.value;
      requests?.addListener(_onTocRequest);
      requests?.activeDiaryId.addListener(_onActiveDiaryChanged);
    }
  }

  @override
  void dispose() {
    _decodeEpoch += 1;
    _pendingDecodeContentRaw = null;
    _pendingDecodeDetail = null;
    _deferredContentRaw = null;
    _tocRequests?.removeListener(_onTocRequest);
    _tocRequests?.activeDiaryId.removeListener(_onActiveDiaryChanged);
    _chromeBoard?.retract(widget.diaryId);
    // 返回飞行在本帧绘制前已结束，此时释放占位画面是安全的。
    if (widget.ownsCoverHero) {
      widget.coverHero?.dispose();
    }
    // 先于正文与滚动控制器释放：销毁前捕获并刷盘最后的阅读位置，补写待办也要读文档。
    _scrollMemory.dispose();
    _todoAutoSave.dispose();
    _docChanges?.cancel();
    detachFind();
    _quoteAnnotations.dispose();
    _commentsFocus.dispose();
    _tocController?.dispose();
    _controller?.dispose();
    _latestLongImageSnapshot = null;
    _export
      ..removeListener(_handleExportChanged)
      ..dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _onTocRequest() {
    final requests = _tocRequests;
    final toc = _tocController;
    if (!mounted || requests == null || toc == null) return;
    if (requests.seq == _lastTocRequestSeq) return;
    _lastTocRequestSeq = requests.seq;
    if (requests.targetDiaryId != widget.diaryId) return;
    // 与 DiaryTocOverlay 保持同一门控：关闭标题目录、导出加载遮罩覆盖或非正文态时快捷键不生效。
    if (!_tocEnabled || _export.busy) return;
    final reduced = ExpressiveMotion.reduceMotion(context);
    switch (requests.kind) {
      case DiaryTocShortcutKind.toggle:
        toc.toggleOverlay();
      case DiaryTocShortcutKind.prevHeading:
        unawaited(
          toc.jumpStep(-1, isDesktop: AppPlatform.isDesktop, reduced: reduced),
        );
      case DiaryTocShortcutKind.nextHeading:
        unawaited(
          toc.jumpStep(1, isDesktop: AppPlatform.isDesktop, reduced: reduced),
        );
      case null:
        break;
    }
  }

  void _onActiveDiaryChanged() {
    final activeId = _tocRequests?.activeDiaryId.value;
    if (activeId == _lastActiveDiaryId) return;
    final wasActive = _lastActiveDiaryId == widget.diaryId;
    _lastActiveDiaryId = activeId;
    if (!mounted) return;
    if (activeId == widget.diaryId && !wasActive) {
      // 翻页器滑到本篇：让细条重放一次进场长出动效（#406 §4）。
      setState(() => _tocEntranceSeq += 1);
    } else if (wasActive && activeId != widget.diaryId) {
      _tocController?.closeOverlayIfOpen();
      _scrollMemory.captureNow(flush: true);
    }
  }

  void _handleExportChanged() {
    if (!mounted) {
      return;
    }
    setState(() {});
    final busy = _export.busy;
    if (busy != _reportedBusy) {
      _reportedBusy = busy;
      widget.onBusyChanged?.call(busy);
    }
  }

  /// 按当前预览内容区的实时宽度组装导出长图快照。
  DiaryLongImageSnapshot? _readLongImageSnapshot() {
    final base = _latestLongImageSnapshot;
    if (base == null || !mounted) {
      return null;
    }
    final renderBox = _contentBoxKey.currentContext?.findRenderObject();
    final measuredWidth = renderBox is RenderBox && renderBox.hasSize
        ? renderBox.size.width
        : MediaQuery.sizeOf(context).width;
    final logicalWidth = measuredWidth.isFinite && measuredWidth > 0
        ? measuredWidth
        : base.logicalWidth;
    if ((logicalWidth - base.logicalWidth).abs() < 0.01) {
      return base;
    }
    return DiaryLongImageSnapshot(
      detail: base.detail,
      viewData: base.viewData,
      document: base.document,
      resolved: base.resolved.atWidth(logicalWidth),
      behavior: base.behavior,
      notebooks: base.notebooks,
      background: base.background,
      logicalWidth: logicalWidth,
    );
  }

  static bool _shouldDecodeInBackground(String contentRaw) {
    if (contentRaw.length < kBackgroundDecodeContentBytes) return false;
    final override = DiaryPreviewView.debugForceBackgroundDecode;
    if (override != null) return override;
    return WidgetsBinding.instance.runtimeType == WidgetsFlutterBinding;
  }

  /// 根据正文 JSON 绑定只读控制器；仅在内容变化时重建，避免 build 阶段重复
  /// 构造 controller。
  ///
  /// - 翻页器离屏超长邻页（`!_tickerEnabled` 且体积 >= 128 KB）延迟到露出时再解析；
  /// - 活跃页超长正文（>= 256 KB）在后台 Isolate 完成 JSON 解析与结构规范化，
  ///   主线程首帧先画出页头与共享元素，解析就绪后再与新版详情原子交接。
  void _bindController(DiaryWithTags detail) {
    final contentRaw = detail.diary.content;
    // 若刷新回来的正文正是本页待办自动保存刚写出的版本，直接推进已绑定版本：
    // 既避免超长正文勾选待办后重复后台解码，也保留继续勾选中的内存文档与录音播放。
    if (_controller != null &&
        _boundContentRaw != contentRaw &&
        _todoAutoSave.matchesLastSaved(widget.diaryId, contentRaw)) {
      _boundContentRaw = contentRaw;
      _deferredContentRaw = null;
      _pendingDecodeContentRaw = null;
      _pendingDecodeDetail = null;
      _currentDetail = detail;
      return;
    }
    if (_boundContentRaw == contentRaw && _controller != null) {
      _deferredContentRaw = null;
      _pendingDecodeContentRaw = null;
      _pendingDecodeDetail = null;
      _currentDetail = detail;
      return;
    }
    // 外部刷新到了不同正文版本：立即丢弃旧正文的待办待存，禁止旧正文写回覆盖新版。
    if (_controller != null) {
      _todoAutoSave.discardPending();
    }
    if (!_tickerEnabled &&
        widget.paging != null &&
        _controller == null &&
        contentRaw.length >= DiaryPreviewView.kOffscreenDeferContentBytes) {
      _deferredContentRaw = contentRaw;
      _pendingDecodeContentRaw = null;
      _pendingDecodeDetail = null;
      _currentDetail = detail;
      return;
    }
    _deferredContentRaw = null;
    if (_pendingDecodeContentRaw == contentRaw) {
      _pendingDecodeDetail = detail;
      if (_controller == null) {
        _currentDetail = detail;
      }
      return;
    }
    if (_shouldDecodeInBackground(contentRaw)) {
      _pendingDecodeContentRaw = contentRaw;
      _pendingDecodeDetail = detail;
      if (_controller == null) {
        _currentDetail = detail;
      }
      final epoch = ++_decodeEpoch;
      unawaited(_decodeInBackground(contentRaw, epoch));
      return;
    }
    _decodeEpoch += 1;
    _pendingDecodeContentRaw = null;
    _pendingDecodeDetail = null;
    _currentDetail = detail;
    _attachDocument(contentRaw, diaryEditorDocument(contentRaw));
  }

  Future<void> _decodeInBackground(String contentRaw, int epoch) async {
    final decoder =
        DiaryPreviewView.debugBackgroundDecoder ??
        decodeDiaryBlocksForDocumentInBackground;
    final prepared = await decoder(contentRaw);
    if (!mounted || _decodeEpoch != epoch) return;
    final document = diaryDocumentFromPreparedBlocks(prepared);
    if (!mounted || _decodeEpoch != epoch) {
      document.dispose();
      return;
    }
    setState(() {
      _pendingDecodeContentRaw = null;
      final handoff = _pendingDecodeDetail;
      _pendingDecodeDetail = null;
      if (handoff != null && handoff.diary.content == contentRaw) {
        _currentDetail = handoff;
      }
      _attachDocument(contentRaw, document);
    });
  }

  void _attachDocument(String contentRaw, af.Document document) {
    _docChanges?.cancel();
    final previous = _controller;
    _boundContentRaw = contentRaw;
    final controller = DiaryEditorController(
      document: document,
      selection: af.Selection.single(path: [0], startOffset: 0),
      readOnly: true,
    );
    _controller = controller;
    _quoteAnnotations.attachEditor(controller);
    // 查找与标题目录交接到新会话（开着的查找不消失）；首次绑定时按入口带的
    // 搜索词打开。旧控制器在交接之后才释放。
    attachFind(
      controller,
      initial: previous == null ? widget.initialFind : null,
    );
    if (_tocController == null) {
      _tocController = DiaryTocController(
        editorController: controller,
        scrollTarget: DiaryPreviewTocScrollTarget(
          scrollController: _scrollController,
        ),
        editing: false,
      );
    } else {
      _tocController!.updateEditorController(controller);
    }
    _scrollMemory.onControllerBound(
      isInitial: previous == null,
      contentChanged: true,
    );
    previous?.dispose();
    _docChanges = controller.state.transactionStream.listen((
      af.EditorTransactionValue change,
    ) {
      // 预览页是只读模式，唯一允许的本地变更是待办勾选状态；新版正文仍在后台
      // 解码交接期间禁止旧控制器写回。
      if (change.$1 != af.TransactionTime.after ||
          change.$2.operations.isEmpty ||
          _hasPendingBodyHandoff) {
        return;
      }
      _todoAutoSave.schedule();
    });
  }

  void _showHint(String message) {
    unawaited(
      HomeHintVisibilityScope.showTrackedSnackBar(
        context: context,
        snackBar: SnackBar(
          content: Text(message),
          duration: const Duration(seconds: 2),
        ),
      ),
    );
  }

  void _openImageViewer(
    List<String> sources,
    String initialSource,
    ImageViewerHero? hero,
  ) {
    openDiaryPreviewImages(
      context,
      sources: sources,
      initialSource: initialSource,
      hero: hero,
    );
  }

  /// 打开编辑页；[caret] 为双击正文处的文字位置（编辑页把光标放在那里并
  /// 弹出键盘），顶栏按钮进入时为 null。
  Future<void> _openEditor({Position? caret}) async {
    _scrollMemory.onBeforeOpenEditor();
    // 编辑页里删除了这一篇：按“已删除”收尾，入口给出撤销。
    final deleted = await openDiaryEditorFromPreview(
      context,
      ref,
      widget.diaryId,
      caret: caret,
      // 编辑页与预览页同一版式：直接用手上的最新数据渲染首帧，不先出加载页。
      initialDetail: _latestDetail ?? _currentDetail,
    );
    if (!mounted) {
      return;
    }
    if (deleted) {
      _finishDeleted();
      return;
    }
    _scrollMemory.onReturnedFromEditor();
  }

  /// 这一篇已删除：独立路由以 [DiaryPreviewResult.deleted] 退出，由入口给出
  /// 撤销；嵌在页面里时交给宿主。
  void _finishDeleted() {
    final host = widget.host;
    if (host != null) {
      host.onDeleted(widget.diaryId);
      return;
    }
    Navigator.of(context).pop(DiaryPreviewResult.deleted(widget.diaryId));
  }

  /// 写留言（留言区末尾的“写留言…”）。
  Future<void> _writeComment(Diary diary) =>
      writeDiaryComment(context, ref, diary: diary);

  Future<void> _deleteDiary() async {
    final shouldDelete = await confirmDiaryPreviewDelete(context);
    if (!mounted || !shouldDelete) {
      return;
    }
    final db = ref.read(appDatabaseProvider);
    await db.softDeleteDiary(widget.diaryId, touchUpdatedAt: false);
    if (!mounted) {
      return;
    }
    _finishDeleted();
  }

  Widget _messageScaffold(Widget body) {
    final embedded = widget.host != null;
    final pageColor = AppPageBackdrop.pageColorOf(context);
    return Scaffold(
      // 读取中 / 出错：独立页面时透出预览区域背景，嵌在右栏时透出宿主日记页
      // 的背景；都没有背景时就是原来的 surface。
      backgroundColor: pageColor,
      body: FloatingTopBarHost(
        insetChild: true,
        // 嵌入时与正文一致：不要返回岛，也不画状态栏底条。
        leading: embedded ? null : const FloatingBackIsland(),
        statusBarColor: embedded
            ? null
            : AppPageBackdrop.solidBarColorOf(context),
        child: body,
      ),
    );
  }

  @override
  String get findDiaryId => widget.diaryId;

  @override
  Widget build(BuildContext context) {
    final page = _buildPage(context);
    // 嵌入时让顶栏知道不画返回按钮（顶栏由版式组件构建，不经这里传参）。
    return widget.host == null ? page : DiaryPreviewHostScope(child: page);
  }

  Widget _buildPage(BuildContext context) {
    _tocEnabled = false;
    final detailAsync = ref.watch(diaryDetailProvider(widget.diaryId));

    // 入口（列表、搜索、日历）已持有同一篇日记的完整数据（分页查询包含正文与
    // 标签）：详情首查返回前直接用它渲染整页，路由滑入时就是完整内容，而不是
    // 先出 1~2 帧空壳再整页硬切。查询返回后渲染同一结构；正文未变时 原生编辑器
    // 控制器不会重建，画面没有变化。
    final initialDetail = widget.initialDetail;
    if (initialDetail != null &&
        !detailAsync.hasValue &&
        !detailAsync.hasError) {
      return _buildDetailPage(initialDetail, isLoading: detailAsync.isLoading);
    }

    return detailAsync.when(
      loading: () {
        _latestLongImageSnapshot = null;
        _scrollMemory.onDetailBuild(isLoading: true, hasDetail: false);
        return _messageScaffold(const DelayedLoadingIndicator());
      },
      error: (Object error, StackTrace stackTrace) {
        _latestLongImageSnapshot = null;
        _scrollMemory.onDetailBuild(isLoading: false, hasDetail: false);
        return _messageScaffold(
          Center(child: Text(context.l10n.autoT0121(error.toString()))),
        );
      },
      data: (DiaryWithTags? detail) {
        if (detail == null) {
          _latestDetail = null;
          _decodeEpoch += 1;
          _pendingDecodeContentRaw = null;
          _pendingDecodeDetail = null;
          _todoAutoSave.discardPending();
          _latestLongImageSnapshot = null;
          _scrollMemory.onDetailBuild(
            isLoading: detailAsync.isLoading,
            hasDetail: false,
          );
          if (_hadLoadedData) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted) {
                return;
              }
              _showHint(context.l10n.autoT0122);
              final host = widget.host;
              if (host != null) {
                host.onVanished();
                return;
              }
              Navigator.of(context).pop();
            });
            return _messageScaffold(
              Center(child: Text(context.l10n.autoT0123)),
            );
          }
          return _messageScaffold(Center(child: Text(context.l10n.autoT0124)));
        }
        return _buildDetailPage(detail, isLoading: detailAsync.isLoading);
      },
    );
  }

  /// 已拿到日记数据时的完整页面（首查返回前的入口数据与查询结果共用）。
  Widget _buildDetailPage(DiaryWithTags detail, {required bool isLoading}) {
    _hadLoadedData = true;
    final capsuleState = TimeCapsuleState.fromFields(
      lockedAt: detail.diary.capsuleLockedAt,
      unlockAt: detail.diary.capsuleUnlockAt,
      now: DateTime.now(),
    );
    if (capsuleState.isLocked) {
      _latestDetail = detail;
      _decodeEpoch += 1;
      _pendingDecodeContentRaw = null;
      _pendingDecodeDetail = null;
      _todoAutoSave.discardPending();
      _latestLongImageSnapshot = null;
      _scrollMemory.onDetailBuild(isLoading: isLoading, hasDetail: false);
      // 封存页自己画返回岛，翻页器不再替这一篇画浮岛。
      DiaryPreviewChromeScope.maybeOf(context)?.retract(widget.diaryId);
      return LockedDiaryPage(
        diaryId: widget.diaryId,
        initialDetail: detail,
        host: widget.host,
      );
    }
    _latestDetail = detail;
    final style = ref.watch(diaryPreviewStyleProvider);
    final behavior = ref.watch(diaryPreviewBehaviorProvider);
    _rememberScrollPosition = behavior.rememberScrollPosition;
    _bindController(detail);
    final controller = _controller;
    final pendingBodyHandoff =
        controller != null && _boundContentRaw != detail.diary.content;
    // 详情与控制器按同一正文版本交接：已有旧控制器而新版正文仍在后台解码时，
    // 展示数据与派生缓存仍绑定旧版详情，等新控制器解码完成后在同一帧一并切换，
    // 并于交接窗口关闭旧正文的待办勾选，禁止旧正文写回覆盖新版。
    final presentedDetail =
        pendingBodyHandoff &&
            _currentDetail != null &&
            _currentDetail!.diary.content == _boundContentRaw
        ? _currentDetail!
        : detail;
    if (!pendingBodyHandoff) {
      _currentDetail = detail;
    }
    final controllerMatchesPresented =
        controller != null && _boundContentRaw == presentedDetail.diary.content;
    final awaitingBody =
        !controllerMatchesPresented &&
        (_deferredContentRaw != null || _pendingDecodeContentRaw != null);
    final effectiveBehavior = pendingBodyHandoff
        ? behavior.copyWith(todoToggle: false)
        : behavior;
    _scrollMemory.onDetailBuild(
      isLoading: isLoading || _pendingDecodeContentRaw != null,
      hasDetail: true,
    );
    final viewData = DiaryPreviewViewData.resolve(
      presentedDetail.diary,
      previous: _viewData,
      document: controllerMatchesPresented ? controller.document : null,
      scanBody: !awaitingBody,
      deferStats: controller == null && _deferredContentRaw != null,
    );
    _viewData = viewData;
    final resolved = DiaryPreviewResolvedStyle.resolve(
      style: style,
      appTheme: Theme.of(context),
      appSeed: ref.watch(appThemeSeedColorProvider),
      screenSize: MediaQuery.sizeOf(context),
      reduceMotion: MediaQuery.disableAnimationsOf(context),
      moodPalette: ref.watch(diaryMoodPaletteProvider),
      moodEmoji: viewData.moodEmoji,
      firstTagColor: presentedDetail.tags.isEmpty
          ? null
          : presentedDetail.tags.first.color,
    );
    // 日记本功能关闭时隐藏入口，数据保留：不订阅这篇所在的本子，信息栏
    // 没有日记本胶囊（也不因它显示信息栏）。
    final notebooksEnabled = ref.watch(
      appFeaturesProvider.select((features) => features.notebooks),
    );
    final notebooks = notebooksEnabled
        ? ref.watch(diaryNotebooksProvider(widget.diaryId)).value ??
              const <NotebookView>[]
        : const <NotebookView>[];
    final longImageBackground = diaryPreviewLongImageBackground(
      context,
      resolved,
      embedded: widget.host != null,
    );
    if (controller != null && controllerMatchesPresented) {
      _latestLongImageSnapshot = DiaryLongImageSnapshot(
        detail: presentedDetail,
        viewData: viewData,
        document: controller.document,
        resolved: resolved,
        behavior: effectiveBehavior,
        notebooks: notebooks,
        background: longImageBackground,
        logicalWidth: MediaQuery.sizeOf(context).width,
      );
    }
    final comments = DiaryPreviewExtras.comments(
      context,
      ref,
      diary: presentedDetail.diary,
      sectionKey: _commentsKey,
      onWrite: () => unawaited(_writeComment(presentedDetail.diary)),
      focusController: _commentsFocus,
      isQuoteAnchored: (String commentId) =>
          _quoteAnnotations.index.isResolved(commentId),
      quoteAnchorListenable: _quoteAnnotations.anchorListenable,
      onJumpToQuote: (DiaryCommentRow comment) => unawaited(
        jumpToDiaryQuoteInBody(
          _commentsKey.currentContext ?? context,
          comment: comment,
          editorController: _controller,
          quoteAnnotations: _quoteAnnotations,
          pageScrollController: _scrollController,
          coveredHeight: findBottomPadding,
        ),
      ),
    );
    _quoteAnnotations.updateComments(
      comments?.comments ?? const <DiaryCommentRow>[],
    );
    if (controller != null) {
      controller.quoteCommentSelectionHandler = comments == null
          ? null
          : () => unawaited(
              writeDiaryQuoteCommentFromSelection(
                context,
                ref,
                diary: presentedDetail.diary,
                editorController: controller,
                quoteAnnotations: _quoteAnnotations,
              ),
            );
    }
    final actions = DiaryPreviewActions(
      onEdit: _openEditor,
      onEditAt: (Position caret) => unawaited(_openEditor(caret: caret)),
      onShare: () => openDiaryPreviewShare(
        context,
        ref,
        export: _export,
        detail: presentedDetail,
      ),
      moreItems: diaryPreviewMoreItems(
        context,
        ref,
        export: _export,
        detail: presentedDetail,
        viewData: viewData,
        onDelete: _deleteDiary,
        notebooks: notebooks,
        onFind: _controller == null ? null : openFind,
      ),
    );
    final chrome = DiaryPreviewChrome.of(
      context.l10n,
      diary: presentedDetail.diary,
      style: style.page,
      actions: actions,
      paging: widget.paging,
      titleAnchor: _titleAnchor,
    );
    // 在翻页器里时浮岛由翻页器画在所有页之上（不随页面滑走），这里只登记。
    final board = _chromeBoard = DiaryPreviewChromeScope.maybeOf(context);
    board?.publish(
      widget.diaryId,
      DiaryPreviewChromeEntry(
        chrome: chrome,
        resolved: resolved,
        barColor: diaryPreviewPageColors(context, resolved).bar,
        scrollController: _scrollController,
      ),
    );
    final toc = _tocController;
    final tocEnabled = behavior.headingToc && toc != null;
    _tocEnabled = tocEnabled;
    final tocBottomAvoid = findBottomPadding > 0
        ? math.max(72.0, findBottomPadding + 24.0)
        : 72.0;
    final tocBottomMargin = findBottomPadding > 0
        ? math.max(16.0, findBottomPadding + 12.0)
        : 16.0;
    final bodyContent = DiaryQuoteGlowHost(
      controller: _quoteAnnotations,
      child: KeyedSubtree(
        key: _contentBoxKey,
        child: DiaryPreviewContent(
          detail: presentedDetail,
          viewData: viewData,
          controller: _controller,
          bodyLoading: _controller == null && _pendingDecodeContentRaw != null,
          scrollController: _scrollController,
          resolved: resolved,
          behavior: effectiveBehavior,
          // 嵌入时不建立共享元素：列表卡片与右栏同在一个路由。
          coverHeroTag: widget.host != null
              ? null
              : widget.coverHeroTag ?? diaryCoverHeroTag(widget.diaryId),
          coverPlaceholder: widget.coverHero?.placeholder,
          // 开着查找时最后几行也能滚到查找栏上方。
          extraBottomPadding: findBottomPadding,
          paging: widget.paging,
          notebooks: notebooks,
          comments: comments,
          backlinks: DiaryPreviewExtras.backlinks(ref, presentedDetail.diary),
          aiRepliesFor: DiaryPreviewExtras.aiRepliesFor(
            ref,
            presentedDetail.diary,
          ),
          onAiContinueChat: DiaryPreviewExtras.aiContinueChat(context, ref),
          onOpenNotebook: notebooksEnabled
              ? (NotebookView notebook) =>
                    unawaited(openNotebookFromAnywhere(context, ref, notebook))
              : null,
          onOpenTag: (int tagId) =>
              unawaited(openDiaryTagSearch(context, tagId)),
          onOpenImage: _openImageViewer,
          actions: actions,
          titleAnchor: _titleAnchor,
          quoteAnnotations: comments == null ? null : _quoteAnnotations,
          onTapQuote: comments == null
              ? null
              : (List<String> ids) => unawaited(
                  handleTapDiaryBodyQuote(
                    context,
                    ref,
                    diary: presentedDetail.diary,
                    allComments: comments.comments,
                    hitCommentIds: ids,
                    commentsFocus: _commentsFocus,
                    quoteAnnotations: _quoteAnnotations,
                    pageScrollController: _scrollController,
                  ),
                ),
        ),
      ),
    );
    final surface = DiaryPreviewSurface(
      resolved: resolved,
      scrollController: _scrollController,
      chrome: board == null ? chrome : null,
      // 只有翻页器会让整页淡入。按配置而非滑动进度回退，避免途中切换平台视图。
      bottomBar: buildFindBar(
        context,
        forceFlutter:
            AppPlatform.isIOS &&
            board != null &&
            style.navigation.transition == DiaryPreviewPageTransition.fade,
      ),
      tocCardOpen: toc?.cardOpen,
      tocOverlay: toc == null
          ? null
          : DiaryTocOverlay(
              controller: toc,
              enabled: tocEnabled,
              findOverviewEnabled: true,
              contentMaxWidth: resolved.maxContentWidth,
              contentHorizontalPadding: resolved.horizontalPadding,
              embedded: widget.host != null,
              bottomAvoid: tocBottomAvoid,
              bottomCardMargin: tocBottomMargin,
              entranceKey: _tocEntranceSeq,
            ),
      content: KeyedSubtree(
        key: _scrollSurfaceKey,
        child: NotificationListener<ScrollMetricsNotification>(
          onNotification: (_) {
            toc?.invalidateLayout();
            _scrollMemory.onScrollMetricsChanged();
            return false;
          },
          child: NotificationListener<ScrollNotification>(
            onNotification: (ScrollNotification notification) {
              if (notification is UserScrollNotification &&
                  notification.direction != ScrollDirection.idle) {
                toc?.notifyUserScroll();
              }
              _scrollMemory.onScrollNotification(notification);
              return false;
            },
            child: toc == null
                ? bodyContent
                : DiaryTocGlowHost(controller: toc.glow, child: bodyContent),
          ),
        ),
      ),
      overlay: ActionLoadingOverlay(
        visible: _export.showLoading,
        label: _export.loadingLabel,
      ),
    );
    if (toc == null) {
      return wrapFindPopScope(surface);
    }
    return ValueListenableBuilder<bool>(
      valueListenable: toc.cardOpen,
      child: surface,
      builder: (BuildContext context, bool tocOpen, Widget? child) {
        return wrapFindPopScope(
          child!,
          extraBlocked: tocOpen,
          onBeforeCloseFind: toc.closeOverlayIfOpen,
        );
      },
    );
  }
}
