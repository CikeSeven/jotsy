import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../../../app/theme/expressive_motion.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../widgets/expressive_menu/expressive_menu_surface.dart';
import '../../../widgets/glass/glass_surface.dart';
import '../../models/diary_toc.dart';
import '../../models/diary_toc_find_highlights.dart';
import 'diary_toc_find_widgets.dart';
import 'diary_toc_track_painter.dart';

/// 标题目录的浮动毛玻璃卡片（#406 §3）：
/// - 与弹出菜单共用同一套 [GlassSurface] 视觉（亮 82% / 暗 84%，σ20，
///   saturation 1.35，0.8dp 细描边，外侧投影，22dp 圆角；高对比度与减弱动画
///   退回不透明实色且不做模糊）；绝不用外层 `Opacity` 包玻璃，统一经
///   `GlassSurface.progress` 驱动显现；
/// - 以对应刻度为变换原点从 `0.06 × 0.2` 欠阻尼弹簧长成卡片，收回时以
///   `menuMorphExit`（340ms `Cubic(0, 0, 0, 1)`）缩回目标刻度；
/// - 超高时经 `ListView.builder(itemExtent: ...)` 内部滚动并吞掉滚动通知，
///   不触发外层浮岛收起或翻页；滑选靠近列表上下边缘时自动平滑滚屏。
class DiaryTocCard extends StatefulWidget {
  const DiaryTocCard({
    super.key,
    required this.layout,
    required this.headings,
    required this.activeIndex,
    required this.progressPercent,
    required this.placement,
    required this.focusOnOpen,
    required this.initialHighlightIndex,
    required this.onSelectHeading,
    required this.onRequestClose,
    required this.onEscapeClose,
    required this.onHoverEnter,
    required this.onHoverExit,
    this.onPinToSidebar,
    this.findSummary,
    this.onSelectLeadingMatch,
  });

  final DiaryTocLayout layout;
  final List<DiaryTocHeading> headings;
  final ValueListenable<int> activeIndex;
  final ValueListenable<int> progressPercent;
  final ValueListenable<DiaryTocFindSummary>? findSummary;
  final DiaryTocCardPlacement placement;
  final bool focusOnOpen;
  final int? initialHighlightIndex;
  final ValueChanged<int> onSelectHeading;
  final VoidCallback? onSelectLeadingMatch;
  final VoidCallback onRequestClose;
  final VoidCallback onEscapeClose;
  final VoidCallback onHoverEnter;
  final VoidCallback onHoverExit;
  final VoidCallback? onPinToSidebar;

  @override
  State<DiaryTocCard> createState() => DiaryTocCardState();
}

class DiaryTocCardState extends State<DiaryTocCard>
    with TickerProviderStateMixin {
  static const Tolerance _springTolerance = Tolerance(
    distance: 1e-4,
    velocity: 1e-3,
  );
  static const Tolerance _pixelTolerance = Tolerance(
    distance: 0.25,
    velocity: 1.0,
  );

  late final ScrollController _scrollController = ScrollController(
    initialScrollOffset: widget.placement.initialScrollOffset,
    // 不参与 PageStorage：预览翻页器（diary_preview_page_$id）与双栏日记 Tab
    // （tab_diaries）外层带有 PageStorageKey；若保留默认 keepScrollOffset: true，
    // 目录列表挂载时会先恢复正文的大像素滚动偏移并忽略 initialScrollOffset，
    // 越过 maxScrollExtent 后立刻回弹滚到最底部。
    keepScrollOffset: false,
  );
  late final AnimationController _scale = AnimationController.unbounded(
    vsync: this,
    value: 0,
  );
  late final AnimationController _glassAlpha = AnimationController(
    vsync: this,
    value: 0,
  );
  late final AnimationController _rowEntrance = AnimationController(
    vsync: this,
    value: 0,
  );
  late final AnimationController _rowExit = AnimationController(
    vsync: this,
    value: 0,
  );
  late final AnimationController _markerY = AnimationController.unbounded(
    vsync: this,
  );
  late final AnimationController _pillTop = AnimationController.unbounded(
    vsync: this,
  );
  late final AnimationController _pillAlpha = AnimationController(
    vsync: this,
    value: 0,
  );
  final ValueNotifier<bool> _hasActiveMarker = ValueNotifier<bool>(false);
  final FocusNode _focusNode = FocusNode(debugLabel: 'diary_toc_card');

  /// 挂在缩放 `Transform` 外侧的稳定定位框，确保卡片展开动画期间 Scrub 命中
  /// 按最终逻辑坐标计算、不受瞬时缩放矩阵放大失真。
  final GlobalKey _cardFrameKey = GlobalKey();

  late double _originLocalY = widget.placement.originLocalY;
  late int _initialFirstVisibleRow;
  int? _highlightedIndex;
  double? _pillTargetTop;
  bool _closing = false;
  bool _openStarted = false;
  Timer? _alphaCloseDelay;
  Ticker? _autoScrollTicker;
  double _autoScrollVelocity = 0; // px/sec
  Duration _lastAutoScrollElapsed = Duration.zero;
  double? _lastScrubGlobalY;

  int? get highlightedIndex => _highlightedIndex;

  @override
  void initState() {
    super.initState();
    _initialFirstVisibleRow = widget.layout.cardRowHeight > 0
        ? (widget.placement.initialScrollOffset / widget.layout.cardRowHeight)
              .floor()
              .clamp(0, math.max(0, widget.headings.length - 1))
        : 0;
    _syncActiveMarker(animate: false);
    widget.activeIndex.addListener(_onActiveChanged);

    if (widget.initialHighlightIndex != null) {
      _setHighlight(
        widget.initialHighlightIndex,
        animate: false,
        haptic: false,
      );
    }

    if (widget.focusOnOpen) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_closing) {
          _focusNode.requestFocus();
        }
      });
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_openStarted && !_closing) {
      _openStarted = true;
      _runOpenAnimation();
    }
  }

  @override
  void didUpdateWidget(DiaryTocCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    final rowHeightChanged =
        oldWidget.layout.cardRowHeight != widget.layout.cardRowHeight;
    final countChanged = oldWidget.headings.length != widget.headings.length;
    if (oldWidget.activeIndex != widget.activeIndex) {
      oldWidget.activeIndex.removeListener(_onActiveChanged);
      widget.activeIndex.addListener(_onActiveChanged);
      _syncActiveMarker(animate: false);
    } else if (rowHeightChanged || countChanged) {
      _syncActiveMarker(animate: false);
    }
    if (countChanged || rowHeightChanged) {
      final hi = _highlightedIndex;
      if (hi != null) {
        if (widget.headings.isEmpty) {
          _setHighlight(null, animate: false, haptic: false);
        } else {
          _setHighlight(
            hi.clamp(0, widget.headings.length - 1),
            animate: false,
            haptic: false,
          );
        }
      }
    }
  }

  @override
  void dispose() {
    widget.activeIndex.removeListener(_onActiveChanged);
    _alphaCloseDelay?.cancel();
    _stopAutoScroll();
    _scrollController.dispose();
    _scale.dispose();
    _glassAlpha.dispose();
    _rowEntrance.dispose();
    _rowExit.dispose();
    _markerY.dispose();
    _pillTop.dispose();
    _pillAlpha.dispose();
    _hasActiveMarker.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _runOpenAnimation() {
    final reduced = ExpressiveMotion.reduceMotion(context);
    if (reduced) {
      _scale.value = 1;
      _glassAlpha.value = 1;
      _rowEntrance.value = 1;
      return;
    }
    _scale.animateWith(
      SpringSimulation(
        ExpressiveMotion.tocCardOpenSpring,
        _scale.value,
        1,
        _scale.velocity,
        tolerance: _springTolerance,
        snapToEnd: true,
      ),
    );
    _glassAlpha.animateTo(
      1,
      duration: ExpressiveMotion.tocCardAlphaIn,
      curve: ExpressiveMotion.effects,
    );
    final totalRowsMs =
        ExpressiveMotion.tocRowStaggerBase +
        ExpressiveMotion.tocRowStaggerStep * 15 +
        ExpressiveMotion.tocRowSlideIn;
    _rowEntrance.duration = totalRowsMs;
    _rowEntrance.forward(from: 0);
  }

  /// 收回卡片到目标刻度 [targetOriginLocalY]，动画完成后调用 [onClosed]。
  void closeTo({
    required double targetOriginLocalY,
    required bool reduced,
    required VoidCallback onClosed,
  }) {
    if (_closing) return;
    _closing = true;
    _stopAutoScroll();
    _originLocalY = targetOriginLocalY;

    if (reduced) {
      _scale.value = 0;
      _glassAlpha.value = 0;
      _rowExit.value = 1;
      onClosed();
      return;
    }

    _rowExit.duration = ExpressiveMotion.tocRowSlideOut;
    _rowExit.forward(from: 0);

    _alphaCloseDelay?.cancel();
    _alphaCloseDelay = Timer(ExpressiveMotion.tocCardAlphaOutDelay, () {
      if (!mounted) return;
      _glassAlpha.animateTo(
        0,
        duration: ExpressiveMotion.tocCardAlphaOut,
        curve: ExpressiveMotion.exit,
      );
    });

    _scale
        .animateTo(
          0,
          duration: ExpressiveMotion.menuMorphExit,
          curve: ExpressiveMotion.menuMorphExitCurve,
        )
        .then((_) {
          if (mounted) onClosed();
        });
  }

  /// 供外部焦点快捷键（`Ctrl/⌘ + Shift + O`）把键盘焦点移入卡片。
  void requestKeyboardFocus() {
    if (!_closing && mounted) {
      _focusNode.requestFocus();
    }
  }

  /// 基于缩放 `Transform` 外侧的稳定定位框把全局纵坐标换算成列表区逻辑纵坐标与视口高。
  ({double localY, double viewHeight})? _scrubListMetrics(double globalY) {
    final cardBox = _cardFrameKey.currentContext?.findRenderObject();
    if (cardBox is! RenderBox || !cardBox.attached || !cardBox.hasSize) {
      return null;
    }
    final topOffset =
        widget.layout.cardHeaderHeight + widget.layout.cardExtraTopHeight;
    final viewH = cardBox.size.height - topOffset;
    if (viewH <= 0) return null;
    final cardLocalY = cardBox.globalToLocal(Offset(0, globalY)).dy;
    return (localY: cardLocalY - topOffset, viewHeight: viewH);
  }

  /// 细条滑选时由覆盖层逐帧送入全局纵坐标：更新高亮胶囊、触发轻触感、
  /// 并在卡片可滚动且手指靠近列表上下 36dp 边缘时平滑自动滚动。
  void updateScrubGlobalY(double globalY) {
    if (_closing || !mounted || widget.headings.isEmpty) return;
    _lastScrubGlobalY = globalY;
    final metrics = _scrubListMetrics(globalY);
    if (metrics == null) return;

    final localY = metrics.localY;
    final viewH = metrics.viewHeight;
    final scroll = _scrollController.hasClients
        ? _scrollController.offset
        : 0.0;
    final rowH = widget.layout.cardRowHeight;
    final rawIdx = ((localY + scroll) / rowH).floor();
    final clamped = rawIdx.clamp(0, widget.headings.length - 1);
    _setHighlight(clamped, animate: true, haptic: true);

    // 超高列表滑选到上下边缘 36dp 内时自动滚动（#406 超长日记流畅滑选）。
    if (widget.layout.cardScrollable && _scrollController.hasClients) {
      const edgeZone = 36.0;
      const maxSpeed = 520.0;
      if (localY < edgeZone) {
        final factor = ((edgeZone - localY) / edgeZone).clamp(0.0, 1.5);
        _setAutoScroll(-maxSpeed * factor);
      } else if (localY > viewH - edgeZone) {
        final factor = ((localY - (viewH - edgeZone)) / edgeZone).clamp(
          0.0,
          1.5,
        );
        _setAutoScroll(maxSpeed * factor);
      } else {
        _stopAutoScroll();
      }
    }
  }

  int? endScrub() {
    _stopAutoScroll();
    _lastScrubGlobalY = null;
    return _highlightedIndex;
  }

  void _setAutoScroll(double velocity) {
    _autoScrollVelocity = velocity;
    if (_autoScrollTicker != null) return;
    _lastAutoScrollElapsed = Duration.zero;
    _autoScrollTicker = createTicker(_onAutoScrollTick)..start();
  }

  void _stopAutoScroll() {
    _autoScrollVelocity = 0;
    _autoScrollTicker?.stop();
    _autoScrollTicker?.dispose();
    _autoScrollTicker = null;
  }

  void _onAutoScrollTick(Duration elapsed) {
    final dt = (elapsed - _lastAutoScrollElapsed).inMicroseconds / 1e6;
    _lastAutoScrollElapsed = elapsed;
    if (dt <= 0 || !_scrollController.hasClients || _closing) return;
    final pos = _scrollController.position;
    final next = (pos.pixels + _autoScrollVelocity * dt).clamp(
      pos.minScrollExtent,
      pos.maxScrollExtent,
    );
    if ((next - pos.pixels).abs() > 0.1) {
      _scrollController.jumpTo(next);
      final y = _lastScrubGlobalY;
      if (y != null && widget.headings.isNotEmpty) {
        final metrics = _scrubListMetrics(y);
        if (metrics != null) {
          final idx = ((metrics.localY + next) / widget.layout.cardRowHeight)
              .floor()
              .clamp(0, widget.headings.length - 1);
          _setHighlight(idx, animate: true, haptic: true);
        }
      }
    }
  }

  void _onActiveChanged() => _syncActiveMarker(animate: true);

  void _syncActiveMarker({required bool animate}) {
    final active = widget.activeIndex.value;
    if (active < 0 || active >= widget.headings.length) {
      _hasActiveMarker.value = false;
      return;
    }
    final targetY = (active + 0.5) * widget.layout.cardRowHeight;
    final wasVisible = _hasActiveMarker.value;
    _hasActiveMarker.value = true;
    if (!animate ||
        !wasVisible ||
        !mounted ||
        ExpressiveMotion.reduceMotion(context)) {
      _markerY.value = targetY;
      return;
    }
    ExpressiveMotion.springTo(
      context,
      _markerY,
      targetY,
      spring: ExpressiveMotion.springSpatial,
      tolerance: _pixelTolerance,
    );
  }

  void _setHighlight(
    int? index, {
    required bool animate,
    required bool haptic,
  }) {
    if (_closing) return;
    if (index == null || index < 0 || index >= widget.headings.length) {
      _highlightedIndex = null;
      _pillTargetTop = null;
      if (!animate || !mounted || ExpressiveMotion.reduceMotion(context)) {
        _pillAlpha.value = 0;
      } else {
        _pillAlpha.animateTo(
          0,
          duration: ExpressiveMotion.menuHighlightOut,
          curve: ExpressiveMotion.menuHighlightCurve,
        );
      }
      return;
    }

    final changed = _highlightedIndex != index;
    _highlightedIndex = index;
    if (changed && haptic) {
      unawaited(HapticFeedback.selectionClick());
    }

    final targetTop = index * widget.layout.cardRowHeight;
    final firstShow = _pillAlpha.value <= 0.01 && _pillTargetTop == null;
    if (_pillTargetTop != targetTop) {
      _pillTargetTop = targetTop;
      if (!animate ||
          firstShow ||
          !mounted ||
          ExpressiveMotion.reduceMotion(context)) {
        _pillTop.value = targetTop;
      } else {
        ExpressiveMotion.springTo(
          context,
          _pillTop,
          targetTop,
          spring: ExpressiveMotion.tocHighlightSpring,
          tolerance: _pixelTolerance,
        );
      }
    }

    if (!animate || !mounted || ExpressiveMotion.reduceMotion(context)) {
      _pillAlpha.value = 1;
    } else if (_pillAlpha.value < 1 && !_pillAlpha.isAnimating) {
      _pillAlpha.animateTo(
        1,
        duration: ExpressiveMotion.menuHighlightIn,
        curve: ExpressiveMotion.menuHighlightCurve,
      );
    } else if (_pillAlpha.status == AnimationStatus.reverse) {
      _pillAlpha.animateTo(
        1,
        duration: ExpressiveMotion.menuHighlightIn,
        curve: ExpressiveMotion.menuHighlightCurve,
      );
    }
  }

  void _ensureRowVisible(int index) {
    if (!_scrollController.hasClients) return;
    final rowH = widget.layout.cardRowHeight;
    final top = index * rowH;
    final bottom = top + rowH;
    final pos = _scrollController.position;
    if (top < pos.pixels) {
      _scrollController.animateTo(
        top,
        duration: ExpressiveMotion.duration(context, ExpressiveMotion.fast),
        curve: ExpressiveMotion.effects,
      );
    } else if (bottom > pos.pixels + pos.viewportDimension) {
      _scrollController.animateTo(
        (bottom - pos.viewportDimension).clamp(
          pos.minScrollExtent,
          pos.maxScrollExtent,
        ),
        duration: ExpressiveMotion.duration(context, ExpressiveMotion.fast),
        curve: ExpressiveMotion.effects,
      );
    }
  }

  KeyEventResult _handleKeyEvent(FocusNode _, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    final n = widget.headings.length;
    if (key == LogicalKeyboardKey.escape) {
      widget.onEscapeClose();
      return KeyEventResult.handled;
    }
    if (n == 0) return KeyEventResult.ignored;
    if (key == LogicalKeyboardKey.arrowDown) {
      final base =
          _highlightedIndex ??
          (widget.activeIndex.value >= 0 ? widget.activeIndex.value : -1);
      final next = (base + 1).clamp(0, n - 1);
      _setHighlight(next, animate: true, haptic: false);
      _ensureRowVisible(next);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp) {
      final base =
          _highlightedIndex ??
          (widget.activeIndex.value >= 0 ? widget.activeIndex.value : n);
      final next = (base - 1).clamp(0, n - 1);
      _setHighlight(next, animate: true, haptic: false);
      _ensureRowVisible(next);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.enter || key == LogicalKeyboardKey.space) {
      final target =
          _highlightedIndex ??
          (widget.activeIndex.value >= 0 ? widget.activeIndex.value : 0);
      widget.onSelectHeading(target);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final layout = widget.layout;
    final solid = ExpressiveMenuSurface.solidOf(context);
    final tint = ExpressiveMenuSurface.tintOf(colors);
    final fill = solid ? Color.alphaBlend(tint, colors.surface) : tint;
    final border = BorderSide(
      color: ExpressiveMenuSurface.borderOf(colors),
      width: 0.8,
    );
    final shadow = ExpressiveMenuSurface.shadowOf(colors);
    const borderRadius = BorderRadius.all(
      Radius.circular(DiaryTocLayout.cardRadius),
    );

    final trackColor = colors.outlineVariant.withValues(
      alpha: isDark ? 1.0 : 0.85,
    );
    final pillColor = colors.onSurface.withValues(alpha: isDark ? 0.09 : 0.07);
    final findListenable = widget.findSummary;
    final rowListenable = findListenable == null
        ? widget.activeIndex
        : Listenable.merge(<Listenable>[widget.activeIndex, findListenable]);

    final listContent = NotificationListener<ScrollNotification>(
      // 吞掉目录内部的滚动通知，防止传给外层 FloatingTopBarHost 或翻页器。
      onNotification: (_) => true,
      child: ClipRect(
        child: CustomPaint(
          painter: DiaryTocTrackPainter(
            scrollOffset: () =>
                _scrollController.hasClients ? _scrollController.offset : 0.0,
            markerCenterY: _markerY,
            hasActiveMarker: _hasActiveMarker,
            pillTop: _pillTop,
            pillAlpha: _pillAlpha,
            rowHeight: layout.cardRowHeight,
            itemCount: widget.headings.length,
            trackX: 17.0,
            trackInset: 10.0,
            pillHorizontalInsetLeft: 6.0,
            pillHorizontalInsetRight: 6.0,
            pillRadius: 16.0,
            trackColor: trackColor,
            markerColor: colors.primary,
            pillColor: pillColor,
            findSummary: findListenable,
            findMatchColor: colors.tertiary,
            repaint: Listenable.merge(<Listenable>[
              _scrollController,
              _markerY,
              _hasActiveMarker,
              _pillTop,
              _pillAlpha,
              if (findListenable != null) findListenable,
            ]),
          ),
          child: ListenableBuilder(
            listenable: rowListenable,
            builder: (BuildContext context, _) {
              final active = widget.activeIndex.value;
              final summary = findListenable?.value;
              return ListView.builder(
                controller: _scrollController,
                padding: const EdgeInsets.only(
                  bottom: DiaryTocLayout.cardBottomPadding,
                ),
                itemExtent: layout.cardRowHeight,
                itemCount: widget.headings.length,
                physics: layout.cardScrollable
                    ? const ClampingScrollPhysics()
                    : const NeverScrollableScrollPhysics(),
                itemBuilder: (BuildContext context, int index) {
                  final heading = widget.headings[index];
                  final isActive = index == active;
                  final matchCount = summary?.matchCountForHeading(index) ?? 0;
                  final isCurrentMatch =
                      summary?.isCurrentHeading(index) ?? false;
                  final relIndex = (index - _initialFirstVisibleRow).clamp(
                    0,
                    15,
                  );
                  return _TocCardRow(
                    heading: heading,
                    isActive: isActive,
                    matchCount: matchCount,
                    isCurrentMatch: isCurrentMatch,
                    relIndex: relIndex,
                    entrance: _rowEntrance,
                    exit: _rowExit,
                    closing: () => _closing,
                    onHoverEnter: () =>
                        _setHighlight(index, animate: true, haptic: false),
                    onHoverExit: () {
                      if (_highlightedIndex == index) {
                        _setHighlight(null, animate: true, haptic: false);
                      }
                    },
                    onTap: () => widget.onSelectHeading(index),
                  );
                },
              );
            },
          ),
        ),
      ),
    );

    final cardInner = Focus(
      focusNode: _focusNode,
      onKeyEvent: _handleKeyEvent,
      child: MouseRegion(
        onEnter: (_) => widget.onHoverEnter(),
        onExit: (_) => widget.onHoverExit(),
        child: SizedBox(
          width: layout.cardWidth,
          height: layout.cardHeight,
          child: Column(
            children: <Widget>[
              _TocCardHeader(
                height: layout.cardHeaderHeight,
                progressPercent: widget.progressPercent,
                onPinToSidebar: widget.onPinToSidebar,
              ),
              if (layout.cardExtraTopHeight > 0 &&
                  findListenable != null &&
                  widget.onSelectLeadingMatch != null)
                ValueListenableBuilder<DiaryTocFindSummary>(
                  valueListenable: findListenable,
                  builder:
                      (BuildContext context, DiaryTocFindSummary summary, _) {
                        if (!summary.hasLeadingMatches) {
                          return SizedBox(height: layout.cardExtraTopHeight);
                        }
                        return DiaryTocFindLeadingRow(
                          height: layout.cardExtraTopHeight,
                          count: summary.leadingMatchCount,
                          isCurrent: summary.isCurrentLeading,
                          horizontalPadding: const EdgeInsetsDirectional.only(
                            start: 12.0,
                            end: 10.0,
                          ),
                          onTap: widget.onSelectLeadingMatch!,
                        );
                      },
                ),
              Expanded(child: listContent),
            ],
          ),
        ),
      ),
    );

    // 卡片缩放 + 玻璃显现进度分驱动：绝不用外层 Opacity 包裹 GlassSurface。
    return Positioned(
      left: layout.cardLeft,
      top: widget.placement.top,
      width: layout.cardWidth,
      height: layout.cardHeight,
      child: SizedBox.expand(
        key: _cardFrameKey,
        child: AnimatedBuilder(
          animation: Listenable.merge(<Listenable>[_scale, _glassAlpha]),
          child: cardInner,
          builder: (BuildContext context, Widget? child) {
            final s = _scale.value;
            final sx = (0.06 + (1.0 - 0.06) * s).clamp(0.01, 1.25);
            final sy = (0.20 + (1.0 - 0.20) * s).clamp(0.01, 1.25);
            final ox = layout.cardWidth;
            final oy = _originLocalY;
            final matrix = Matrix4.diagonal3Values(sx, sy, 1)
              ..setTranslationRaw(ox * (1 - sx), oy * (1 - sy), 0);
            return Transform(
              transform: matrix,
              child: GlassSurface(
                borderRadius: borderRadius,
                fill: fill,
                blurSigma: ExpressiveMenuSurface.blurSigma,
                saturation: 1.35,
                blur: !solid,
                border: border,
                shadowColor: shadow,
                progress: _glassAlpha.value.clamp(0.0, 1.0),
                child: child!,
              ),
            );
          },
        ),
      ),
    );
  }
}

class _TocCardHeader extends StatelessWidget {
  const _TocCardHeader({
    required this.height,
    required this.progressPercent,
    required this.onPinToSidebar,
  });

  final double height;
  final ValueListenable<int> progressPercent;
  final VoidCallback? onPinToSidebar;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final titleStyle = (textTheme.titleSmall ?? const TextStyle()).copyWith(
      fontSize: 14.5,
      fontWeight: FontWeight.w700,
      color: colors.onSurface,
    );
    final progressStyle = (textTheme.bodySmall ?? const TextStyle()).copyWith(
      fontSize: 12,
      fontWeight: FontWeight.w500,
      color: colors.onSurfaceVariant,
      fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
    );

    return SizedBox(
      height: height,
      child: Padding(
        padding: EdgeInsetsDirectional.only(
          start: 18,
          end: onPinToSidebar != null ? 10 : 18,
        ),
        child: Row(
          children: <Widget>[
            Expanded(
              child: Text(
                l10n.diaryTocTitle,
                style: titleStyle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            ValueListenableBuilder<int>(
              valueListenable: progressPercent,
              builder: (BuildContext context, int percent, _) {
                return Text(
                  l10n.diaryTocReadProgress(percent),
                  style: progressStyle,
                );
              },
            ),
            if (onPinToSidebar != null) ...<Widget>[
              const SizedBox(width: 4),
              _TocHeaderIconButton(
                icon: FontAwesomeIcons.thumbtack,
                tooltip: l10n.diaryTocPinToSidebar,
                onPressed: onPinToSidebar!,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _TocHeaderIconButton extends StatelessWidget {
  const _TocHeaderIconButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final FaIconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        label: tooltip,
        child: SizedBox(
          width: 32,
          height: 32,
          child: IconButton(
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints.tightFor(width: 32, height: 32),
            visualDensity: VisualDensity.compact,
            style: IconButton.styleFrom(
              foregroundColor: colors.onSurfaceVariant,
              shape: const CircleBorder(),
            ),
            icon: FaIcon(icon, size: 13),
            onPressed: onPressed,
          ),
        ),
      ),
    );
  }
}

class _TocCardRow extends StatelessWidget {
  const _TocCardRow({
    required this.heading,
    required this.isActive,
    required this.matchCount,
    required this.isCurrentMatch,
    required this.relIndex,
    required this.entrance,
    required this.exit,
    required this.closing,
    required this.onHoverEnter,
    required this.onHoverExit,
    required this.onTap,
  });

  final DiaryTocHeading heading;
  final bool isActive;
  final int matchCount;
  final bool isCurrentMatch;
  final int relIndex;
  final AnimationController entrance;
  final AnimationController exit;
  final bool Function() closing;
  final VoidCallback onHoverEnter;
  final VoidCallback onHoverExit;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final l10n = context.l10n;
    final isTopLevel = heading.level == 0;
    final style = (textTheme.bodyMedium ?? const TextStyle()).copyWith(
      fontSize: isTopLevel ? 14.5 : 13.5,
      fontWeight: isTopLevel || isCurrentMatch
          ? FontWeight.w600
          : FontWeight.w500,
      color: isActive || isCurrentMatch
          ? colors.primary
          : (isTopLevel ? colors.onSurface : colors.onSurfaceVariant),
      height: 1.25,
    );

    final row = Semantics(
      button: true,
      selected: isActive || isCurrentMatch,
      label: matchCount > 0
          ? l10n.diaryTocSectionMatches(heading.title, matchCount)
          : heading.title,
      onTap: onTap,
      excludeSemantics: true,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => onHoverEnter(),
        onExit: (_) => onHoverExit(),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Padding(
            padding: EdgeInsetsDirectional.only(
              start: 32.0 + heading.level * 14.0,
              end: 16.0,
            ),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(
                      heading.title,
                      style: style,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
                if (matchCount > 0) ...<Widget>[
                  const SizedBox(width: 6),
                  DiaryTocFindCountBadge(
                    count: matchCount,
                    isCurrent: isCurrentMatch,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );

    return AnimatedBuilder(
      animation: Listenable.merge(<Listenable>[entrance, exit]),
      child: row,
      builder: (BuildContext context, Widget? child) {
        double alpha = 1.0;
        double dx = 0.0;
        if (closing()) {
          final exitMs =
              exit.value * ExpressiveMotion.tocRowSlideOut.inMilliseconds;
          final fadeT = (exitMs / ExpressiveMotion.tocRowFadeOut.inMilliseconds)
              .clamp(0.0, 1.0);
          final slideT = exit.value.clamp(0.0, 1.0);
          alpha = 1.0 - ExpressiveMotion.exit.transform(fadeT);
          dx = 6.0 * ExpressiveMotion.exit.transform(slideT);
        } else if (entrance.value < 1.0) {
          final totalMs = entrance.duration?.inMilliseconds.toDouble() ?? 1.0;
          final elapsedMs = entrance.value * totalMs;
          final startMs =
              ExpressiveMotion.tocRowStaggerBase.inMilliseconds +
              relIndex * ExpressiveMotion.tocRowStaggerStep.inMilliseconds;
          final fadeT =
              ((elapsedMs - startMs) /
                      ExpressiveMotion.tocRowFadeIn.inMilliseconds)
                  .clamp(0.0, 1.0);
          final slideT =
              ((elapsedMs - startMs) /
                      ExpressiveMotion.tocRowSlideIn.inMilliseconds)
                  .clamp(0.0, 1.0);
          alpha = ExpressiveMotion.effects.transform(fadeT);
          dx = 10.0 * (1.0 - ExpressiveMotion.spatial.transform(slideT));
        }

        if (alpha >= 0.999 && dx.abs() < 0.05) {
          return child!;
        }
        return Transform.translate(
          offset: Offset(dx, 0),
          child: Opacity(opacity: alpha.clamp(0.0, 1.0), child: child),
        );
      },
    );
  }
}
