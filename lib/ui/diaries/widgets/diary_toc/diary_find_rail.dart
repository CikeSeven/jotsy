import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../app/theme/app_effects.dart';
import '../../../../app/theme/expressive_motion.dart';
import '../../../../l10n/app_localizations.dart';
import '../../models/diary_find_rail_layout.dart';
import '../../models/diary_toc_find_highlights.dart';

/// 无标题目录或目录未显示时，在屏幕最右侧临时出现的关键词全文位置刻度条（#504）。
///
/// 职责边界：
/// - 输入：[DiaryTocFindSummary]（归一化匹配位置与当前项）、视口与避让几何；
/// - 输出：仅接管轻点与纵向拖动，横向滑动让给翻页与系统手势返回；点击或拖动
///   触发 [onJumpToMatch] 直达最近匹配并同步查找栏计数，绝不移动光标或弹键盘；
/// - 视觉：2dp 细底轨 + 像素桶聚合的 `tertiary` 密度刻度 + 顶层 `primary` 当前项，
///   拖动时在左侧浮出同款水滴形计数胶囊（`3/24`）。
class DiaryFindOverviewRail extends StatefulWidget {
  const DiaryFindOverviewRail({
    super.key,
    required this.layout,
    required this.findSummary,
    required this.onJumpToMatch,
  });

  final DiaryFindRailLayout layout;
  final ValueListenable<DiaryTocFindSummary> findSummary;
  final ValueChanged<int> onJumpToMatch;

  @override
  State<DiaryFindOverviewRail> createState() => _DiaryFindOverviewRailState();
}

class _DiaryFindOverviewRailState extends State<DiaryFindOverviewRail>
    with TickerProviderStateMixin {
  late final AnimationController _appear = AnimationController(
    vsync: this,
    value: 0,
  );
  late final AnimationController _bubbleOpacity = AnimationController(
    vsync: this,
    value: 0,
  );
  late final AnimationController _currentFraction =
      AnimationController.unbounded(vsync: this, value: 0);

  bool _dragging = false;
  int _lastJumpedIndex = -1;
  bool _hasFraction = false;

  @override
  void initState() {
    super.initState();
    _syncFraction(animate: false);
    widget.findSummary.addListener(_onSummaryChanged);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_appear.value == 0 && !_appear.isAnimating) {
      if (ExpressiveMotion.reduceMotion(context)) {
        _appear.value = 1;
      } else {
        _appear.animateTo(
          1,
          duration: ExpressiveMotion.fast,
          curve: ExpressiveMotion.effects,
        );
      }
    }
  }

  @override
  void didUpdateWidget(DiaryFindOverviewRail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.findSummary != widget.findSummary) {
      oldWidget.findSummary.removeListener(_onSummaryChanged);
      widget.findSummary.addListener(_onSummaryChanged);
      _syncFraction(animate: false);
    }
  }

  @override
  void dispose() {
    widget.findSummary.removeListener(_onSummaryChanged);
    _appear.dispose();
    _bubbleOpacity.dispose();
    _currentFraction.dispose();
    super.dispose();
  }

  void _onSummaryChanged() => _syncFraction(animate: !_dragging);

  void _syncFraction({required bool animate}) {
    final frac = widget.findSummary.value.currentMatchFraction;
    if (frac == null) {
      _hasFraction = false;
      return;
    }
    final first = !_hasFraction;
    _hasFraction = true;
    if (!animate ||
        first ||
        !mounted ||
        ExpressiveMotion.reduceMotion(context)) {
      _currentFraction.value = frac;
      return;
    }
    _currentFraction.animateTo(
      frac,
      duration: ExpressiveMotion.fast,
      curve: ExpressiveMotion.effects,
    );
  }

  int _matchIndexForGlobalY(double globalY) {
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached) return -1;
    // 本组件根节点是铺满覆盖层的 Stack，globalToLocal.dy 直接就是覆盖层局部纵坐标。
    final overlayY = box.globalToLocal(Offset(0, globalY)).dy;
    final fraction = widget.layout.fractionForOverlayY(overlayY);
    return widget.findSummary.value.nearestMatchIndexForFraction(fraction);
  }

  void _jumpToGlobalY(double globalY, {required bool forceJump}) {
    final target = _matchIndexForGlobalY(globalY);
    if (target < 0) return;
    if (!forceJump && target == _lastJumpedIndex) return;
    _lastJumpedIndex = target;
    unawaited(HapticFeedback.selectionClick());
    widget.onJumpToMatch(target);
  }

  void _beginDrag(double globalY) {
    _dragging = true;
    _lastJumpedIndex = -1;
    if (ExpressiveMotion.reduceMotion(context)) {
      _bubbleOpacity.value = 1;
    } else {
      _bubbleOpacity.animateTo(
        1,
        duration: ExpressiveMotion.fast,
        curve: ExpressiveMotion.effects,
      );
    }
    _jumpToGlobalY(globalY, forceJump: true);
  }

  void _endDrag() {
    if (!_dragging) return;
    _dragging = false;
    _lastJumpedIndex = -1;
    if (ExpressiveMotion.reduceMotion(context)) {
      _bubbleOpacity.value = 0;
    } else {
      _bubbleOpacity.animateTo(
        0,
        duration: ExpressiveMotion.fast,
        curve: ExpressiveMotion.exit,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final layout = widget.layout;
    if (!layout.visible) return const SizedBox.shrink();

    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final highContrast = MediaQuery.highContrastOf(context);
    final hit = layout.hitRect;

    final trackColor = colors.outlineVariant.withValues(
      alpha: isDark ? 0.36 : 0.42,
    );
    final matchColor = colors.tertiary.withValues(
      alpha: highContrast ? 0.96 : (isDark ? 0.84 : 0.80),
    );

    final painter = _DiaryFindOverviewPainter(
      layout: layout,
      hitTop: hit.top,
      hitLeft: hit.left,
      findSummary: widget.findSummary,
      appear: _appear,
      currentFraction: _currentFraction,
      trackColor: trackColor,
      matchColor: matchColor,
      currentColor: colors.primary,
      repaint: Listenable.merge(<Listenable>[
        widget.findSummary,
        _appear,
        _currentFraction,
      ]),
    );

    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        Positioned(
          left: hit.left,
          top: hit.top,
          width: hit.width,
          height: hit.height,
          child: ValueListenableBuilder<DiaryTocFindSummary>(
            valueListenable: widget.findSummary,
            builder:
                (
                  BuildContext context,
                  DiaryTocFindSummary summary,
                  Widget? child,
                ) {
                  final l10n = context.l10n;
                  final current = summary.currentMatchIndex >= 0
                      ? '${summary.currentMatchIndex + 1}'
                      : '0';
                  final total = summary.truncated
                      ? '${summary.totalMatches}+'
                      : '${summary.totalMatches}';
                  return Semantics(
                    container: true,
                    button: true,
                    excludeSemantics: true,
                    label: l10n.diaryFindRailSemantics(current, total),
                    onTap: () {
                      if (summary.totalMatches <= 0) return;
                      final next =
                          (summary.currentMatchIndex + 1) %
                          summary.totalMatches;
                      widget.onJumpToMatch(next);
                    },
                    child: child,
                  );
                },
            child: MouseRegion(
              cursor: SystemMouseCursors.click,
              child: RawGestureDetector(
                behavior: HitTestBehavior.translucent,
                gestures: <Type, GestureRecognizerFactory>{
                  TapGestureRecognizer:
                      GestureRecognizerFactoryWithHandlers<
                        TapGestureRecognizer
                      >(() => TapGestureRecognizer(debugOwner: this), (
                        TapGestureRecognizer instance,
                      ) {
                        instance.onTapUp = (TapUpDetails details) {
                          _jumpToGlobalY(
                            details.globalPosition.dy,
                            forceJump: true,
                          );
                        };
                      }),
                  VerticalDragGestureRecognizer:
                      GestureRecognizerFactoryWithHandlers<
                        VerticalDragGestureRecognizer
                      >(() => VerticalDragGestureRecognizer(debugOwner: this), (
                        VerticalDragGestureRecognizer instance,
                      ) {
                        instance
                          ..onStart = (DragStartDetails details) {
                            _beginDrag(details.globalPosition.dy);
                          }
                          ..onUpdate = (DragUpdateDetails details) {
                            _jumpToGlobalY(
                              details.globalPosition.dy,
                              forceJump: false,
                            );
                          }
                          ..onEnd = (_) {
                            _endDrag();
                          }
                          ..onCancel = _endDrag;
                      }),
                },
                child: CustomPaint(
                  painter: painter,
                  child: const SizedBox.expand(),
                ),
              ),
            ),
          ),
        ),
        // 纵向拖动刻度条时在左侧浮出同款水滴形进度胶囊（`3/24`），不拦截手势。
        IgnorePointer(
          child: AnimatedBuilder(
            animation: Listenable.merge(<Listenable>[
              _bubbleOpacity,
              _currentFraction,
              widget.findSummary,
            ]),
            builder: (BuildContext context, _) {
              final alpha = _bubbleOpacity.value.clamp(0.0, 1.0);
              final summary = widget.findSummary.value;
              if (alpha <= 0.001 || !summary.active) {
                return const SizedBox.shrink();
              }
              final frac = _currentFraction.value.clamp(0.0, 1.0);
              const pillHeight = 32.0;
              final centerY = layout.trackTop + frac * layout.trackHeight;
              final minTop = layout.trackTop;
              final maxTop = math.max(
                minTop,
                layout.trackTop + layout.trackHeight - pillHeight,
              );
              final pillTop = (centerY - pillHeight / 2).clamp(minTop, maxTop);
              final current = summary.currentMatchIndex >= 0
                  ? '${summary.currentMatchIndex + 1}'
                  : '0';
              final total = summary.truncated
                  ? '${summary.totalMatches}+'
                  : '${summary.totalMatches}';
              final label = context.l10n.diaryFindPosition(current, total);

              final availableWidth = math.max(0.0, layout.railBoxLeft - 18.0);
              if (availableWidth <= 0) return const SizedBox.shrink();

              return Stack(
                children: <Widget>[
                  Positioned(
                    left: 8.0,
                    width: availableWidth,
                    top: pillTop,
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: Opacity(
                        opacity: alpha,
                        child: _DiaryFindScrubPill(label: label),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}

class _DiaryFindScrubPill extends StatelessWidget {
  const _DiaryFindScrubPill({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final textStyle = (theme.textTheme.labelMedium ?? const TextStyle())
        .copyWith(
          fontSize: 12.5,
          fontWeight: FontWeight.w700,
          height: 1.2,
          color: scheme.onPrimaryContainer,
          fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
        );

    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.25,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: scheme.primaryContainer,
          borderRadius: const BorderRadius.horizontal(
            left: Radius.circular(16),
            right: Radius.circular(8),
          ),
          boxShadow: AppEffects.softShadow(scheme),
        ),
        child: Text(
          label,
          style: textStyle,
          maxLines: 1,
          softWrap: false,
          overflow: TextOverflow.fade,
        ),
      ),
    );
  }
}

class _DiaryFindOverviewPainter extends CustomPainter {
  _DiaryFindOverviewPainter({
    required this.layout,
    required this.hitTop,
    required this.hitLeft,
    required this.findSummary,
    required this.appear,
    required this.currentFraction,
    required this.trackColor,
    required this.matchColor,
    required this.currentColor,
    required Listenable repaint,
  }) : super(repaint: repaint);

  final DiaryFindRailLayout layout;
  final double hitTop;
  final double hitLeft;
  final ValueListenable<DiaryTocFindSummary> findSummary;
  final Animation<double> appear;
  final Animation<double> currentFraction;
  final Color trackColor;
  final Color matchColor;
  final Color currentColor;

  @override
  void paint(Canvas canvas, Size size) {
    final summary = findSummary.value;
    final alpha = appear.value.clamp(0.0, 1.0);
    if (!summary.active || alpha <= 0.001 || layout.trackHeight <= 0) return;

    final rightEdgeX = layout.railRightEdge - hitLeft;
    final trackTopY = layout.trackTop - hitTop;
    final trackBottomY = trackTopY + layout.trackHeight;
    final paint = Paint()..style = PaintingStyle.fill;

    // 1. 极轻 2dp 纵向参考轨，标示全文 0%..100% 范围。
    paint.color = trackColor.withValues(alpha: trackColor.a * alpha);
    final guideRect = Rect.fromLTRB(
      rightEdgeX - 3.5,
      trackTopY,
      rightEdgeX - 1.5,
      trackBottomY,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(guideRect, const Radius.circular(1.0)),
      paint,
    );

    // 2. 像素桶聚合的其余匹配刻度（按命中密度微调宽度：1 处 8dp、2–3 处 10dp、4+ 处 11.5dp）。
    final bands = computeFindRailBands(
      matchFractions: summary.matchFractions,
      trackHeight: layout.trackHeight,
      excludeMatchIndex: summary.currentMatchIndex,
    );
    paint.color = matchColor.withValues(alpha: matchColor.a * alpha);
    for (final band in bands) {
      final width = band.count >= 4 ? 11.5 : (band.count >= 2 ? 10.0 : 8.0);
      final cy = trackTopY + band.centerY;
      final rect = Rect.fromLTWH(rightEdgeX - width, cy - 1.0, width, 2.0);
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(1.0)),
        paint,
      );
    }

    // 3. 当前匹配主色加粗刻度（最顶层绘制，绝不被其他命中遮挡）。
    if (summary.currentMatchFraction != null) {
      final frac = currentFraction.value.clamp(0.0, 1.0);
      final cy = trackTopY + frac * layout.trackHeight;
      paint.color = currentColor.withValues(alpha: currentColor.a * alpha);
      const width = 14.0;
      const height = 3.0;
      final rect = Rect.fromLTWH(
        rightEdgeX - width,
        cy - height / 2,
        width,
        height,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(1.5)),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_DiaryFindOverviewPainter oldDelegate) =>
      oldDelegate.layout != layout ||
      oldDelegate.hitTop != hitTop ||
      oldDelegate.hitLeft != hitLeft ||
      oldDelegate.trackColor != trackColor ||
      oldDelegate.matchColor != matchColor ||
      oldDelegate.currentColor != currentColor;
}
