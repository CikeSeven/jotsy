import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/theme/expressive_motion.dart';
import '../../../../core/services/app_platform.dart';
import '../../../../core/services/app_service.dart';
import '../../../widgets/floating_top_bar/floating_top_bar.dart';
import '../../../widgets/floating_top_bar/floating_top_bar_host.dart';
import '../../../widgets/route_entrance_waiter.dart';
import '../../controllers/diary_toc_controller.dart';
import '../../models/diary_find_rail_layout.dart';
import '../../models/diary_toc.dart';
import '../../providers/diary_preview_style_provider.dart';
import 'diary_find_rail.dart';
import 'diary_toc_card.dart';
import 'diary_toc_rail.dart';
import 'diary_toc_sidebar.dart';

enum _CardOpenKind { sticky, scrub, hover }

/// 标题目录的页面级覆盖层（#406），按可用宽度自动在「隐藏 / 边缘细条 + 玻璃卡片 /
/// 宽窗口右侧常驻栏」之间切换。
///
/// 职责边界：
/// - 经 `LayoutBuilder` 测量可用空间（禁止读取 `MediaQuery.sizeOf`）；
/// - 经 `FloatingTopBarCover.coveredBottomOf` 查询浮岛遮挡高度，不建立重建依赖；
/// - 卡片打开期间经 [FloatingTopBarCover.acquireHideLockOf] 持有幂等隐藏锁句柄
///   防止浮岛随滚动收起，关闭或卸载时成对释放（在 `dispose` 中无需查找祖先）；
/// - 管理桌面悬停延迟（80ms 开 / 180ms 关）、路由入场等待与翻页重放进场。
class DiaryTocOverlay extends ConsumerStatefulWidget {
  const DiaryTocOverlay({
    super.key,
    required this.controller,
    required this.enabled,
    required this.contentMaxWidth,
    this.findOverviewEnabled = false,
    this.contentHorizontalPadding = 16,
    this.embedded = false,
    this.editing = false,
    this.bottomAvoid = 72,
    this.bottomCardMargin = 16,
    this.entranceKey,
    this.sidebarPinnedOverride,
  });

  final DiaryTocController controller;

  /// 功能开关与场景门控（设置关闭、长图截图、软键盘升起、非正文视图时为 false）。
  final bool enabled;

  /// 无标题目录或目录未显示时，查找命中是否兜底展示右侧全文比例关键词定位条（#504）。
  final bool findOverviewEnabled;
  final double? contentMaxWidth;
  final double contentHorizontalPadding;
  final bool embedded;
  final bool editing;

  /// 细条底部避让高度（默认 72dp；查找栏或底部工具栏打开时抬高）。
  final double bottomAvoid;

  /// 浮动卡片底部最小安全边距（默认 16dp；查找栏打开时抬高）。
  final double bottomCardMargin;

  /// 翻页器切换当前页时变化，触发细条重新执行一次右向左错峰长出动画。
  final Object? entranceKey;

  /// 预览样式设置页实时预览等非持久化场景下覆盖“常驻 / 收起”状态。
  final bool? sidebarPinnedOverride;

  @override
  ConsumerState<DiaryTocOverlay> createState() => _DiaryTocOverlayState();
}

class _DiaryTocOverlayState extends ConsumerState<DiaryTocOverlay>
    with SingleTickerProviderStateMixin {
  final RouteEntranceWaiter _entranceWaiter = RouteEntranceWaiter();
  final FocusNode _railFocusNode = FocusNode(debugLabel: 'diary_toc_rail');
  final FocusNode _sidebarFocusNode = FocusNode(
    debugLabel: 'diary_toc_sidebar',
  );
  final GlobalKey<DiaryTocCardState> _cardKey = GlobalKey<DiaryTocCardState>();

  late final AnimationController _railOpacity = AnimationController(
    vsync: this,
    value: 1,
  );

  bool _routeEntered = false;
  bool _cardMounted = false;
  bool _cardClosing = false;
  bool _focusCardOnOpen = false;
  _CardOpenKind _cardKind = _CardOpenKind.sticky;
  DiaryTocCardPlacement? _cardPlacement;
  int? _cardInitialHighlight;
  int _cardAnchorHeading = 0;

  bool _hoveringRail = false;
  bool _hoveringCard = false;
  Timer? _hoverOpenTimer;
  Timer? _hoverCloseTimer;
  VoidCallback? _releaseTopBarLock;
  DiaryTocLayout? _latestLayout;
  double? _measuredTopCover;
  Size? _lastViewportSize;
  bool _topCoverSyncScheduled = false;
  bool _lastFindActive = false;
  bool _lastHasLeadingMatches = false;

  @override
  void initState() {
    super.initState();
    _attachController();
    _scheduleTopCoverSync();
    _entranceWaiter.schedule(this, () {
      if (!mounted) return;
      setState(() => _routeEntered = true);
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _scheduleTopCoverSync();
  }

  @override
  void didUpdateWidget(DiaryTocOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.findSummary.removeListener(_onFindSummaryChanged);
      oldWidget.controller.detachOverlayActions();
      oldWidget.controller.topCoverInViewportProvider = null;
      _forceResetCard(controller: oldWidget.controller, deferCardOpen: true);
      _attachController();
    }
    if (!widget.enabled && oldWidget.enabled) {
      _forceResetCard(deferCardOpen: true);
    }
  }

  @override
  void dispose() {
    final hadCard = _cardMounted || _cardClosing;
    widget.controller.findSummary.removeListener(_onFindSummaryChanged);
    widget.controller.detachOverlayActions(resetCardOpen: hadCard);
    widget.controller.topCoverInViewportProvider = null;
    _setTopBarLocked(false);
    _cancelHoverTimers();
    _entranceWaiter.dispose();
    _railOpacity.dispose();
    _railFocusNode.dispose();
    _sidebarFocusNode.dispose();
    super.dispose();
  }

  void _attachController() {
    widget.controller.topCoverInViewportProvider = _measureTopCoverInOverlay;
    widget.controller.attachOverlayActions(
      onToggle: _handleShortcutToggle,
      onClose: () => _closeCard(restoreFocusToRail: false),
    );
    final summary = widget.controller.findSummary.value;
    _lastFindActive = summary.active;
    _lastHasLeadingMatches = summary.hasLeadingMatches;
    widget.controller.findSummary.addListener(_onFindSummaryChanged);
  }

  /// 仅在“是否激活查找 / 是否有文首命中行”切换时重建覆盖层；单纯切换当前匹配
  /// （上/下一个或拖动定位条）由细条与列表局部重绘，零覆盖层重建。
  void _onFindSummaryChanged() {
    final summary = widget.controller.findSummary.value;
    final active = summary.active;
    final hasLeading = summary.hasLeadingMatches;
    if (active == _lastFindActive && hasLeading == _lastHasLeadingMatches) {
      return;
    }
    _lastFindActive = active;
    _lastHasLeadingMatches = hasLeading;
    if (mounted) {
      setState(() {});
    }
  }

  /// 查询浮岛盖住本覆盖层顶部的高度（局部像素）：只在布局完成之后调用
  /// （滚动、点按或帧尾回调），不在 `build` / `LayoutBuilder` 阶段读几何。
  double _measureTopCoverInOverlay() {
    if (!mounted) return _measuredTopCover ?? 0;
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) {
      return _measuredTopCover ?? 0;
    }
    final globalBottom = FloatingTopBarCover.coveredBottomOf(context);
    if (globalBottom == null) return 0;
    final topGlobal = box.localToGlobal(Offset.zero).dy;
    return (globalBottom - topGlobal).clamp(0.0, 240.0);
  }

  void _scheduleTopCoverSync() {
    if (_topCoverSyncScheduled) return;
    _topCoverSyncScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _topCoverSyncScheduled = false;
      if (!mounted) return;
      final measured = _measureTopCoverInOverlay();
      if (_measuredTopCover == null ||
          (measured - _measuredTopCover!).abs() > 0.5) {
        setState(() => _measuredTopCover = measured);
      }
      widget.controller.syncMetricsNow();
    });
  }

  void _setTopBarLocked(bool locked) {
    if (locked) {
      if (_releaseTopBarLock != null || !mounted) return;
      _releaseTopBarLock = FloatingTopBarCover.acquireHideLockOf(context);
    } else {
      final release = _releaseTopBarLock;
      _releaseTopBarLock = null;
      release?.call();
    }
  }

  void _cancelHoverTimers() {
    _hoverOpenTimer?.cancel();
    _hoverOpenTimer = null;
    _hoverCloseTimer?.cancel();
    _hoverCloseTimer = null;
  }

  void _handleShortcutToggle() {
    if (!mounted || !widget.enabled) return;
    final layout = _latestLayout;
    if (layout == null || layout.mode == DiaryTocMode.hidden) return;
    if (layout.mode == DiaryTocMode.sidebar) {
      if (_sidebarFocusNode.hasFocus) {
        _sidebarFocusNode.unfocus();
      } else {
        _sidebarFocusNode.requestFocus();
      }
      return;
    }
    if (_cardMounted && !_cardClosing) {
      _closeCard(restoreFocusToRail: true);
      return;
    }
    final active = widget.controller.activeIndex.value;
    _openCard(
      anchorHeadingIndex: active >= 0 ? active : 0,
      kind: _CardOpenKind.sticky,
      focusList: true,
    );
  }

  void _openCard({
    required int anchorHeadingIndex,
    required _CardOpenKind kind,
    bool focusList = false,
    int? initialHighlight,
  }) {
    final layout = _latestLayout;
    if (!mounted || layout == null || layout.mode != DiaryTocMode.rail) return;
    _cancelHoverTimers();
    if (_cardMounted && !_cardClosing) {
      if (kind == _CardOpenKind.sticky) {
        _cardKind = _CardOpenKind.sticky;
        if (focusList) _cardKey.currentState?.requestKeyboardFocus();
        setState(() {});
      }
      return;
    }

    final active = widget.controller.activeIndex.value;
    // 常驻 / 悬停打开超高卡片时以当前阅读行定位；尚未滚过首个标题（active < 0）
    // 说明正处于文首，应从第 0 节开场，避免点在细条中下部时误滚到目录中底部。
    final scrollTarget = kind == _CardOpenKind.scrub
        ? anchorHeadingIndex
        : (active >= 0 ? active : 0);
    final placement = layout.placementForHeading(
      anchorHeadingIndex,
      scrollToHeadingIndex: scrollTarget,
    );
    _cardMounted = true;
    _cardClosing = false;
    _cardKind = kind;
    _focusCardOnOpen = focusList;
    _cardPlacement = placement;
    _cardAnchorHeading = anchorHeadingIndex;
    _cardInitialHighlight = initialHighlight;
    widget.controller.setCardOpen(true);
    _setTopBarLocked(true);

    if (ExpressiveMotion.reduceMotion(context)) {
      _railOpacity.value = 0;
    } else {
      _railOpacity.animateTo(
        0,
        duration: ExpressiveMotion.tocRailFadeOut,
        curve: ExpressiveMotion.effects,
      );
    }
    setState(() {});
  }

  void _closeCard({int? targetHeadingIndex, required bool restoreFocusToRail}) {
    _cancelHoverTimers();
    if (!_cardMounted || _cardClosing) return;
    _cardClosing = true;
    final layout = _latestLayout;
    final placement = _cardPlacement;
    final reduced = mounted && ExpressiveMotion.reduceMotion(context);

    final targetIndex = targetHeadingIndex ?? _cardAnchorHeading;
    final targetOriginY = (layout != null && placement != null)
        ? layout.originLocalYForTarget(targetIndex, placement.top)
        : (placement?.originLocalY ?? 48.0);

    if (reduced) {
      _railOpacity.value = 1;
    } else {
      _railOpacity.animateTo(
        1,
        duration: ExpressiveMotion.tocRailFadeIn,
        curve: ExpressiveMotion.effects,
      );
    }

    final cardState = _cardKey.currentState;
    if (cardState == null) {
      _completeClose(restoreFocusToRail: restoreFocusToRail);
      return;
    }
    cardState.closeTo(
      targetOriginLocalY: targetOriginY,
      reduced: reduced,
      onClosed: () => _completeClose(restoreFocusToRail: restoreFocusToRail),
    );
  }

  void _completeClose({required bool restoreFocusToRail}) {
    if (!mounted) return;
    setState(() {
      _cardMounted = false;
      _cardClosing = false;
      _cardPlacement = null;
      _cardInitialHighlight = null;
    });
    widget.controller.setCardOpen(false);
    _setTopBarLocked(false);
    if (restoreFocusToRail && _railFocusNode.canRequestFocus) {
      _railFocusNode.requestFocus();
    }
  }

  void _forceResetCard({
    DiaryTocController? controller,
    bool deferCardOpen = false,
  }) {
    _cancelHoverTimers();
    if (_cardMounted || _cardClosing) {
      _cardMounted = false;
      _cardClosing = false;
      _cardPlacement = null;
      _cardInitialHighlight = null;
      _railOpacity.value = 1;
      (controller ?? widget.controller).setCardOpen(
        false,
        deferNotify: deferCardOpen,
      );
      _setTopBarLocked(false);
    }
  }

  void _selectAndJump(int index, {required bool closeCard}) {
    final reduced = ExpressiveMotion.reduceMotion(context);
    if (closeCard) {
      _closeCard(targetHeadingIndex: index, restoreFocusToRail: false);
    }
    unawaited(
      widget.controller.selectHeadingOrMatch(
        index,
        isDesktop: AppPlatform.isDesktop,
        reduced: reduced,
      ),
    );
  }

  void _selectLeadingFindMatch({required bool closeCard}) {
    if (closeCard) {
      _closeCard(targetHeadingIndex: 0, restoreFocusToRail: false);
    }
    widget.controller.selectLeadingFindMatch();
  }

  void _onRailHoverEnter() {
    _hoveringRail = true;
    _hoverCloseTimer?.cancel();
    _hoverCloseTimer = null;
    if (_cardMounted && !_cardClosing) return;
    _hoverOpenTimer?.cancel();
    _hoverOpenTimer = Timer(ExpressiveMotion.tocHoverOpenDelay, () {
      if (!mounted || !_hoveringRail) return;
      final active = widget.controller.activeIndex.value;
      _openCard(
        anchorHeadingIndex: active >= 0 ? active : 0,
        kind: _CardOpenKind.hover,
      );
    });
  }

  void _onRailHoverExit() {
    _hoveringRail = false;
    _hoverOpenTimer?.cancel();
    _hoverOpenTimer = null;
    _scheduleHoverCloseIfNeeded();
  }

  void _onCardHoverEnter() {
    _hoveringCard = true;
    _hoverCloseTimer?.cancel();
    _hoverCloseTimer = null;
  }

  void _onCardHoverExit() {
    _hoveringCard = false;
    _scheduleHoverCloseIfNeeded();
  }

  void _scheduleHoverCloseIfNeeded() {
    if (!_cardMounted || _cardClosing || _cardKind != _CardOpenKind.hover) {
      return;
    }
    if (_hoveringRail || _hoveringCard) return;
    _hoverCloseTimer?.cancel();
    _hoverCloseTimer = Timer(ExpressiveMotion.tocHoverCloseDelay, () {
      if (!mounted ||
          _hoveringRail ||
          _hoveringCard ||
          _cardKind != _CardOpenKind.hover) {
        return;
      }
      _closeCard(restoreFocusToRail: false);
    });
  }

  void _setSidebarPinned(bool pinned) {
    setState(() => _forceResetCard());
    final settings = ref.read(settingsServiceProvider).asData?.value;
    if (settings != null) {
      unawaited(settings.setDiaryTocSidebarPinned(pinned));
    }
  }

  Widget _buildFindOverviewFallback(Size viewportSize, double topCover) {
    final railLayout = DiaryFindRailLayout.compute(
      viewportSize: viewportSize,
      topCover: topCover,
      bottomAvoid: widget.bottomAvoid,
      contentMaxWidth: widget.contentMaxWidth,
      contentHorizontalPadding: widget.contentHorizontalPadding,
      editing: widget.editing,
    );
    if (!railLayout.visible) return const SizedBox.shrink();
    return DiaryFindOverviewRail(
      layout: railLayout,
      findSummary: widget.controller.findSummary,
      onJumpToMatch: widget.controller.jumpToFindMatch,
    );
  }

  @override
  Widget build(BuildContext context) {
    final findSummary = widget.controller.findSummary.value;
    final showFindFallbackCandidate =
        widget.findOverviewEnabled && findSummary.active;

    if (!widget.enabled && !showFindFallbackCandidate) {
      if (_cardMounted) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && !widget.enabled) {
            setState(() => _forceResetCard());
          }
        });
      }
      return const SizedBox.shrink();
    }

    final bool sidebarPinned =
        widget.sidebarPinnedOverride ??
        ref.watch(diaryTocSidebarPinnedProvider);
    final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;

    final fallbackTopCover = widget.embedded
        ? 0.0
        : MediaQuery.viewPaddingOf(context).top + FloatingTopBar.extent;

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final viewportSize = constraints.biggest;
        if (viewportSize.isEmpty) return const SizedBox.shrink();
        if (_lastViewportSize != viewportSize) {
          _lastViewportSize = viewportSize;
          _scheduleTopCoverSync();
        }

        final topCover = _measuredTopCover ?? fallbackTopCover;
        if (!widget.enabled) {
          _latestLayout = null;
          if (_cardMounted) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted && !widget.enabled) {
                setState(() => _forceResetCard());
              }
            });
          }
          return _buildFindOverviewFallback(viewportSize, topCover);
        }

        return ListenableBuilder(
          listenable: Listenable.merge(<Listenable>[
            widget.controller.headings,
            widget.controller.longEnoughForRail,
          ]),
          builder: (BuildContext context, _) {
            final headings = widget.controller.headings.value;
            final currentFindSummary = widget.controller.findSummary.value;
            final layout = DiaryTocLayout.compute(
              headings: headings,
              viewportSize: viewportSize,
              topCover: topCover,
              bottomAvoid: widget.bottomAvoid,
              bottomCardMargin: widget.bottomCardMargin,
              contentMaxWidth: widget.contentMaxWidth,
              contentHorizontalPadding: widget.contentHorizontalPadding,
              embedded: widget.embedded,
              sidebarPinned: sidebarPinned,
              longEnoughForRail: widget.controller.longEnoughForRail.value,
              editing: widget.editing,
              textScale: textScale,
              isDesktop: AppPlatform.isDesktop,
              hasLeadingFindMatches: currentFindSummary.hasLeadingMatches,
            );
            _latestLayout = layout;

            if (layout.mode == DiaryTocMode.hidden) {
              if (_cardMounted) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted && _latestLayout?.mode == DiaryTocMode.hidden) {
                    setState(() => _forceResetCard());
                  }
                });
              }
              if (widget.findOverviewEnabled && currentFindSummary.active) {
                return _buildFindOverviewFallback(viewportSize, topCover);
              }
              return const SizedBox.shrink();
            }

            if (layout.mode == DiaryTocMode.sidebar) {
              if (_cardMounted) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted && _latestLayout?.mode == DiaryTocMode.sidebar) {
                    setState(() => _forceResetCard());
                  }
                });
              }
              return Stack(
                fit: StackFit.expand,
                children: <Widget>[
                  DiaryTocSidebar(
                    layout: layout,
                    headings: headings,
                    activeIndex: widget.controller.activeIndex,
                    progressPercent: widget.controller.progressPercent,
                    findSummary: widget.controller.findSummary,
                    focusNode: _sidebarFocusNode,
                    onSelectHeading: (index) =>
                        _selectAndJump(index, closeCard: false),
                    onSelectLeadingMatch: () =>
                        _selectLeadingFindMatch(closeCard: false),
                    onCollapseToRail: () => _setSidebarPinned(false),
                  ),
                ],
              );
            }

            final rawPlacement = _cardPlacement;
            // 卡片打开期间若窗口旋转或缩放，夹紧 top 与 originLocalY 避免越出视口。
            final placement = rawPlacement == null
                ? null
                : DiaryTocCardPlacement(
                    top: rawPlacement.top.clamp(
                      layout.cardMinTop,
                      math.max(
                        layout.cardMinTop,
                        layout.cardMaxBottom - layout.cardHeight,
                      ),
                    ),
                    initialScrollOffset: rawPlacement.initialScrollOffset,
                    originLocalY: rawPlacement.originLocalY
                        .clamp(16.0, math.max(16.0, layout.cardHeight - 16.0))
                        .toDouble(),
                  );
            return Stack(
              fit: StackFit.expand,
              children: <Widget>[
                DiaryTocRail(
                  layout: layout,
                  headings: headings,
                  activeIndex: widget.controller.activeIndex,
                  findSummary: widget.controller.findSummary,
                  railOpacity: _railOpacity,
                  entranceAllowed: _routeEntered,
                  entranceKey: widget.entranceKey,
                  focusNode: _railFocusNode,
                  onTapOpen: (anchor) => _openCard(
                    anchorHeadingIndex: anchor,
                    kind: _CardOpenKind.sticky,
                  ),
                  onScrubStart: (anchor, globalY) {
                    _openCard(
                      anchorHeadingIndex: anchor,
                      kind: _CardOpenKind.scrub,
                      initialHighlight: anchor,
                    );
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      _cardKey.currentState?.updateScrubGlobalY(globalY);
                    });
                  },
                  onScrubUpdate: (globalY) =>
                      _cardKey.currentState?.updateScrubGlobalY(globalY),
                  onScrubEnd: ({required bool quickTap}) {
                    final target = _cardKey.currentState?.endScrub();
                    if (quickTap) {
                      setState(() => _cardKind = _CardOpenKind.sticky);
                      return;
                    }
                    if (target != null) {
                      _selectAndJump(target, closeCard: true);
                    } else {
                      _closeCard(restoreFocusToRail: false);
                    }
                  },
                  onScrubCancel: () {
                    _cardKey.currentState?.endScrub();
                    _closeCard(restoreFocusToRail: false);
                  },
                  onHoverEnter: _onRailHoverEnter,
                  onHoverExit: _onRailHoverExit,
                ),
                // 常驻卡片态：无变暗遮罩，但拦截外部点按关闭卡片且不穿透到正文（#406 §3）。
                if (_cardMounted &&
                    !_cardClosing &&
                    _cardKind == _CardOpenKind.sticky)
                  Positioned.fill(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => _closeCard(restoreFocusToRail: false),
                      child: const SizedBox.expand(),
                    ),
                  ),
                if (_cardMounted && placement != null)
                  DiaryTocCard(
                    key: _cardKey,
                    layout: layout,
                    headings: headings,
                    activeIndex: widget.controller.activeIndex,
                    progressPercent: widget.controller.progressPercent,
                    findSummary: widget.controller.findSummary,
                    placement: placement,
                    focusOnOpen: _focusCardOnOpen,
                    initialHighlightIndex: _cardInitialHighlight,
                    onSelectHeading: (index) =>
                        _selectAndJump(index, closeCard: true),
                    onSelectLeadingMatch: () =>
                        _selectLeadingFindMatch(closeCard: true),
                    onRequestClose: () => _closeCard(restoreFocusToRail: false),
                    onEscapeClose: () => _closeCard(restoreFocusToRail: true),
                    onHoverEnter: _onCardHoverEnter,
                    onHoverExit: _onCardHoverExit,
                    onPinToSidebar: layout.canPinSidebar
                        ? () => _setSidebarPinned(true)
                        : null,
                  ),
              ],
            );
          },
        );
      },
    );
  }
}
