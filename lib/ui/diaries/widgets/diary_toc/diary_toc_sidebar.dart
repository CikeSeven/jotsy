import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../../../app/theme/expressive_motion.dart';
import '../../../../l10n/app_localizations.dart';
import '../../models/diary_toc.dart';
import '../../models/diary_toc_find_highlights.dart';
import 'diary_toc_find_widgets.dart';
import 'diary_toc_track_painter.dart';

/// 宽窗口（expanded ≥ 1024 且右侧留白 ≥ 232dp）右侧常驻透明目录栏（#406 §1）：
/// - 透明底色与页面连成一片，不画卡片、不模糊、不画边框；
/// - 宽 204dp，从浮岛下缘再下 36dp 起固定在正文列右侧；
/// - 表头 36dp：「目录」+ 百分比进度 +「收起为细条」按钮（本机偏好）；
/// - 左侧 2dp 轨道 + 3×18 primary 当前段短条 + 悬停 / 键盘聚焦胶囊（零水波纹）。
class DiaryTocSidebar extends StatefulWidget {
  const DiaryTocSidebar({
    super.key,
    required this.layout,
    required this.headings,
    required this.activeIndex,
    required this.progressPercent,
    required this.focusNode,
    required this.onSelectHeading,
    required this.onCollapseToRail,
    this.findSummary,
    this.onSelectLeadingMatch,
  });

  final DiaryTocLayout layout;
  final List<DiaryTocHeading> headings;
  final ValueListenable<int> activeIndex;
  final ValueListenable<int> progressPercent;
  final ValueListenable<DiaryTocFindSummary>? findSummary;
  final FocusNode focusNode;
  final ValueChanged<int> onSelectHeading;
  final VoidCallback? onSelectLeadingMatch;
  final VoidCallback onCollapseToRail;

  @override
  State<DiaryTocSidebar> createState() => _DiaryTocSidebarState();
}

class _DiaryTocSidebarState extends State<DiaryTocSidebar>
    with TickerProviderStateMixin {
  static const Tolerance _pixelTolerance = Tolerance(
    distance: 0.25,
    velocity: 1.0,
  );

  // 不参与 PageStorage：避免与预览页外层的 PageStorageKey（翻页器 / 双栏
  // tab_diaries）串槽，把正文的滚动偏移恢复到目录列表里。
  late final ScrollController _scrollController = ScrollController(
    initialScrollOffset: _initialScrollOffset(),
    keepScrollOffset: false,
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

  int? _highlightedIndex;
  double? _pillTargetTop;
  bool _hoveringList = false;

  @override
  void initState() {
    super.initState();
    _syncActiveMarker(animate: false, autoScroll: false);
    widget.activeIndex.addListener(_onActiveChanged);
  }

  double _initialScrollOffset() {
    final active = widget.activeIndex.value;
    final count = widget.headings.length;
    if (active <= 0 || count == 0) return 0.0;
    final rowH = widget.layout.sidebarRowHeight;
    final viewport = math.min(
      count * rowH,
      math.max(
        0.0,
        widget.layout.sidebarMaxHeight -
            widget.layout.sidebarHeaderHeight -
            widget.layout.sidebarExtraTopHeight,
      ),
    );
    final maxScroll = math.max(0.0, count * rowH - viewport);
    if (maxScroll <= 0) return 0.0;
    return ((active + 0.5) * rowH - viewport / 2).clamp(0.0, maxScroll);
  }

  @override
  void didUpdateWidget(DiaryTocSidebar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.activeIndex != widget.activeIndex) {
      oldWidget.activeIndex.removeListener(_onActiveChanged);
      widget.activeIndex.addListener(_onActiveChanged);
      _syncActiveMarker(animate: false, autoScroll: false);
    } else if (oldWidget.layout.sidebarRowHeight !=
        widget.layout.sidebarRowHeight) {
      _syncActiveMarker(animate: false, autoScroll: false);
    }
  }

  @override
  void dispose() {
    widget.activeIndex.removeListener(_onActiveChanged);
    _scrollController.dispose();
    _markerY.dispose();
    _pillTop.dispose();
    _pillAlpha.dispose();
    _hasActiveMarker.dispose();
    super.dispose();
  }

  void _onActiveChanged() => _syncActiveMarker(animate: true, autoScroll: true);

  void _syncActiveMarker({required bool animate, required bool autoScroll}) {
    final active = widget.activeIndex.value;
    if (active < 0 || active >= widget.headings.length) {
      _hasActiveMarker.value = false;
      return;
    }
    final rowH = widget.layout.sidebarRowHeight;
    final targetY = (active + 0.5) * rowH;
    final wasVisible = _hasActiveMarker.value;
    _hasActiveMarker.value = true;
    if (!animate ||
        !wasVisible ||
        !mounted ||
        ExpressiveMotion.reduceMotion(context)) {
      _markerY.value = targetY;
    } else {
      ExpressiveMotion.springTo(
        context,
        _markerY,
        targetY,
        spring: ExpressiveMotion.springSpatial,
        tolerance: _pixelTolerance,
      );
    }

    if (autoScroll && !_hoveringList) {
      _ensureRowVisible(active);
    }
  }

  void _ensureRowVisible(int index) {
    if (!_scrollController.hasClients) return;
    final pos = _scrollController.position;
    if (pos.maxScrollExtent <= 0) return;
    final rowH = widget.layout.sidebarRowHeight;
    final top = index * rowH;
    final bottom = top + rowH;
    final margin = rowH;
    double? target;
    if (top < pos.pixels + margin) {
      target = (top - margin).clamp(pos.minScrollExtent, pos.maxScrollExtent);
    } else if (bottom > pos.pixels + pos.viewportDimension - margin) {
      target = (bottom - pos.viewportDimension + margin).clamp(
        pos.minScrollExtent,
        pos.maxScrollExtent,
      );
    }
    if (target == null || (target - pos.pixels).abs() < 1.0) return;
    final duration = ExpressiveMotion.duration(
      context,
      ExpressiveMotion.standard,
    );
    if (duration == Duration.zero) {
      _scrollController.jumpTo(target);
    } else {
      _scrollController.animateTo(
        target,
        duration: duration,
        curve: ExpressiveMotion.effects,
      );
    }
  }

  void _setHighlight(int? index) {
    if (index == null || index < 0 || index >= widget.headings.length) {
      _highlightedIndex = null;
      _pillTargetTop = null;
      if (!mounted || ExpressiveMotion.reduceMotion(context)) {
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

    _highlightedIndex = index;
    final targetTop = index * widget.layout.sidebarRowHeight;
    final firstShow = _pillAlpha.value <= 0.01 && _pillTargetTop == null;
    if (_pillTargetTop != targetTop) {
      _pillTargetTop = targetTop;
      if (firstShow || !mounted || ExpressiveMotion.reduceMotion(context)) {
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
    if (!mounted || ExpressiveMotion.reduceMotion(context)) {
      _pillAlpha.value = 1;
    } else if (_pillAlpha.value < 1 &&
        (_pillAlpha.status == AnimationStatus.dismissed ||
            _pillAlpha.status == AnimationStatus.reverse)) {
      _pillAlpha.animateTo(
        1,
        duration: ExpressiveMotion.menuHighlightIn,
        curve: ExpressiveMotion.menuHighlightCurve,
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
      _setHighlight(null);
      widget.focusNode.unfocus();
      return KeyEventResult.handled;
    }
    if (n == 0) return KeyEventResult.ignored;
    if (key == LogicalKeyboardKey.arrowDown) {
      final base =
          _highlightedIndex ??
          (widget.activeIndex.value >= 0 ? widget.activeIndex.value : -1);
      final next = (base + 1).clamp(0, n - 1);
      _setHighlight(next);
      _ensureRowVisible(next);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp) {
      final base =
          _highlightedIndex ??
          (widget.activeIndex.value >= 0 ? widget.activeIndex.value : n);
      final next = (base - 1).clamp(0, n - 1);
      _setHighlight(next);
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
    final textTheme = theme.textTheme;
    final l10n = context.l10n;
    final layout = widget.layout;

    final trackColor = colors.outlineVariant.withValues(
      alpha: isDark ? 1.0 : 0.85,
    );
    final pillColor = colors.onSurface.withValues(alpha: isDark ? 0.08 : 0.06);

    final headerTitleStyle = (textTheme.labelMedium ?? const TextStyle())
        .copyWith(
          fontSize: 13,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.6,
          color: colors.onSurfaceVariant,
        );
    final progressStyle = (textTheme.bodySmall ?? const TextStyle()).copyWith(
      fontSize: 12,
      fontWeight: FontWeight.w500,
      color: colors.onSurfaceVariant,
      fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
    );

    final listHeight = math.min(
      widget.headings.length * layout.sidebarRowHeight,
      math.max(
        0.0,
        layout.sidebarMaxHeight -
            layout.sidebarHeaderHeight -
            layout.sidebarExtraTopHeight,
      ),
    );
    final scrollable =
        widget.headings.length * layout.sidebarRowHeight > listHeight + 0.5;
    final findListenable = widget.findSummary;
    final rowListenable = findListenable == null
        ? widget.activeIndex
        : Listenable.merge(<Listenable>[widget.activeIndex, findListenable]);

    return Positioned(
      left: layout.sidebarLeft,
      top: layout.sidebarTop,
      width: layout.sidebarWidth,
      height:
          layout.sidebarHeaderHeight +
          layout.sidebarExtraTopHeight +
          listHeight,
      child: Focus(
        focusNode: widget.focusNode,
        onFocusChange: (focused) {
          if (focused && _highlightedIndex == null) {
            final active = widget.activeIndex.value;
            _setHighlight(active >= 0 ? active : 0);
          } else if (!focused && !_hoveringList) {
            _setHighlight(null);
          }
        },
        onKeyEvent: _handleKeyEvent,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            SizedBox(
              height: layout.sidebarHeaderHeight,
              child: Row(
                children: <Widget>[
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      l10n.diaryTocTitle,
                      style: headerTitleStyle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  ValueListenableBuilder<int>(
                    valueListenable: widget.progressPercent,
                    builder: (_, int percent, _) =>
                        Text('$percent%', style: progressStyle),
                  ),
                  const SizedBox(width: 4),
                  Tooltip(
                    message: l10n.diaryTocCollapseToRail,
                    child: Semantics(
                      button: true,
                      label: l10n.diaryTocCollapseToRail,
                      child: SizedBox(
                        width: 32,
                        height: 32,
                        child: IconButton(
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints.tightFor(
                            width: 32,
                            height: 32,
                          ),
                          visualDensity: VisualDensity.compact,
                          style: IconButton.styleFrom(
                            foregroundColor: colors.onSurfaceVariant,
                            shape: const CircleBorder(),
                          ),
                          icon: const FaIcon(
                            FontAwesomeIcons.anglesRight,
                            size: 12,
                          ),
                          onPressed: widget.onCollapseToRail,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (layout.sidebarExtraTopHeight > 0 &&
                findListenable != null &&
                widget.onSelectLeadingMatch != null)
              ValueListenableBuilder<DiaryTocFindSummary>(
                valueListenable: findListenable,
                builder:
                    (BuildContext context, DiaryTocFindSummary summary, _) {
                      if (!summary.hasLeadingMatches) {
                        return SizedBox(height: layout.sidebarExtraTopHeight);
                      }
                      return DiaryTocFindLeadingRow(
                        height: layout.sidebarExtraTopHeight,
                        count: summary.leadingMatchCount,
                        isCurrent: summary.isCurrentLeading,
                        horizontalPadding: const EdgeInsetsDirectional.only(
                          start: 12.0,
                          end: 4.0,
                        ),
                        onTap: widget.onSelectLeadingMatch!,
                      );
                    },
              ),
            Expanded(
              child: MouseRegion(
                onEnter: (_) => _hoveringList = true,
                onExit: (_) {
                  _hoveringList = false;
                  if (!widget.focusNode.hasFocus) {
                    _setHighlight(null);
                  }
                },
                child: NotificationListener<ScrollNotification>(
                  // 吞掉常驻侧栏内部滚动通知，避免触发外层浮岛收起。
                  onNotification: (_) => true,
                  child: ClipRect(
                    child: CustomPaint(
                      painter: DiaryTocTrackPainter(
                        scrollOffset: () => _scrollController.hasClients
                            ? _scrollController.offset
                            : 0.0,
                        markerCenterY: _markerY,
                        hasActiveMarker: _hasActiveMarker,
                        pillTop: _pillTop,
                        pillAlpha: _pillAlpha,
                        rowHeight: layout.sidebarRowHeight,
                        itemCount: widget.headings.length,
                        trackX: 6.0,
                        trackInset: 8.0,
                        pillHorizontalInsetLeft: 14.0,
                        pillHorizontalInsetRight: 0.0,
                        pillRadius: 14.0,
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
                            padding: EdgeInsets.zero,
                            itemExtent: layout.sidebarRowHeight,
                            itemCount: widget.headings.length,
                            physics: scrollable
                                ? const ClampingScrollPhysics()
                                : const NeverScrollableScrollPhysics(),
                            itemBuilder: (BuildContext context, int index) {
                              final heading = widget.headings[index];
                              final isActive = index == active;
                              final isTopLevel = heading.level == 0;
                              final matchCount =
                                  summary?.matchCountForHeading(index) ?? 0;
                              final isCurrentMatch =
                                  summary?.isCurrentHeading(index) ?? false;
                              final style =
                                  (textTheme.bodyMedium ?? const TextStyle())
                                      .copyWith(
                                        fontSize: isTopLevel ? 14.0 : 13.0,
                                        fontWeight: isTopLevel || isCurrentMatch
                                            ? FontWeight.w600
                                            : FontWeight.w500,
                                        color: isActive || isCurrentMatch
                                            ? colors.primary
                                            : (isTopLevel
                                                  ? colors.onSurface
                                                  : colors.onSurfaceVariant),
                                        height: 1.25,
                                      );
                              return Semantics(
                                button: true,
                                selected: isActive || isCurrentMatch,
                                label: matchCount > 0
                                    ? l10n.diaryTocSectionMatches(
                                        heading.title,
                                        matchCount,
                                      )
                                    : heading.title,
                                onTap: () => widget.onSelectHeading(index),
                                excludeSemantics: true,
                                child: MouseRegion(
                                  cursor: SystemMouseCursors.click,
                                  onEnter: (_) => _setHighlight(index),
                                  child: GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onTap: () => widget.onSelectHeading(index),
                                    child: Padding(
                                      padding: EdgeInsetsDirectional.only(
                                        start: 18.0 + heading.level * 14.0,
                                        end: 10.0,
                                      ),
                                      child: Row(
                                        children: <Widget>[
                                          Expanded(
                                            child: Align(
                                              alignment: AlignmentDirectional
                                                  .centerStart,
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
                            },
                          );
                        },
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
