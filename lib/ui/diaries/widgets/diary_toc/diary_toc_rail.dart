import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../app/theme/expressive_motion.dart';
import '../../../../core/services/app_platform.dart';
import '../../../../l10n/app_localizations.dart';
import '../../models/diary_toc.dart';
import '../../models/diary_toc_find_highlights.dart';

/// 标题目录的侧边刻度细条（#406 §2）：
/// - 长度表示层级（一级 9 / 二级 6 / 三级 4，当前 13×2.5 primary）；
/// - 读过 58%（暗 56%）/ 未读 26%（暗 24%，高对比度提至 45%）；
/// - 路由入场后逐根自上而下错峰 24ms 从右缘长出（420ms spatial）；
/// - 仅认轻点、按住与纵向滑选；横向滑动直接让给翻页器与 Android 系统返回手势。
class DiaryTocRail extends StatefulWidget {
  const DiaryTocRail({
    super.key,
    required this.layout,
    required this.headings,
    required this.activeIndex,
    required this.railOpacity,
    required this.entranceAllowed,
    required this.entranceKey,
    required this.focusNode,
    required this.onTapOpen,
    required this.onScrubStart,
    required this.onScrubUpdate,
    required this.onScrubEnd,
    required this.onScrubCancel,
    required this.onHoverEnter,
    required this.onHoverExit,
    this.findSummary,
  });

  final DiaryTocLayout layout;
  final List<DiaryTocHeading> headings;
  final ValueListenable<int> activeIndex;
  final ValueListenable<DiaryTocFindSummary>? findSummary;
  final Animation<double> railOpacity;
  final bool entranceAllowed;
  final Object? entranceKey;
  final FocusNode focusNode;

  /// 轻点或键盘激活：以锚定标题下标打开常驻浮动卡片。
  final ValueChanged<int> onTapOpen;

  /// 按住或纵向滑选开始：传出锚定标题下标与全局纵坐标。
  final void Function(int anchorHeadingIndex, double globalY) onScrubStart;

  /// 滑选过程手指纵向移动：传出全局纵坐标。
  final ValueChanged<double> onScrubUpdate;

  /// 滑选松手：[quickTap] 为 true 表示极短按住后未移动，转为常驻卡片而非跳转。
  final void Function({required bool quickTap}) onScrubEnd;
  final VoidCallback onScrubCancel;
  final VoidCallback onHoverEnter;
  final VoidCallback onHoverExit;

  @override
  State<DiaryTocRail> createState() => _DiaryTocRailState();
}

class _DiaryTocRailState extends State<DiaryTocRail>
    with TickerProviderStateMixin {
  late final AnimationController _entrance = AnimationController(vsync: this);
  late final AnimationController _activeTransition = AnimationController(
    vsync: this,
    value: 1,
  );

  int _prevActiveTick = -1;
  int _currActiveTick = -1;
  bool _hasPlayedEntrance = false;

  // 区分“按住极短时间即松手”与“真正滑选”。
  DateTime? _pressDownAt;
  double? _pressDownGlobalY;
  bool _scrubMoved = false;
  bool _scrubbing = false;

  @override
  void initState() {
    super.initState();
    _currActiveTick = widget.layout.tickIndexForHeading(
      widget.activeIndex.value,
    );
    _prevActiveTick = _currActiveTick;
    widget.activeIndex.addListener(_onActiveChanged);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (widget.entranceAllowed && !_hasPlayedEntrance) {
      _playEntrance();
    }
  }

  @override
  void didUpdateWidget(DiaryTocRail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.activeIndex != widget.activeIndex) {
      oldWidget.activeIndex.removeListener(_onActiveChanged);
      widget.activeIndex.addListener(_onActiveChanged);
      _syncActiveTick(animate: false);
    } else if (oldWidget.layout.ticks.length != widget.layout.ticks.length) {
      _syncActiveTick(animate: false);
    }

    final shouldReplay =
        (widget.entranceAllowed && !_hasPlayedEntrance) ||
        (widget.entranceAllowed && oldWidget.entranceKey != widget.entranceKey);
    if (shouldReplay) {
      _playEntrance();
    }
  }

  @override
  void dispose() {
    widget.activeIndex.removeListener(_onActiveChanged);
    _entrance.dispose();
    _activeTransition.dispose();
    super.dispose();
  }

  void _playEntrance() {
    _hasPlayedEntrance = true;
    final reduced =
        mounted && MediaQuery.maybeDisableAnimationsOf(context) == true;
    if (reduced || widget.layout.ticks.isEmpty) {
      _entrance.value = 1;
      return;
    }
    final staggerCount = math.min(widget.layout.ticks.length - 1, 14);
    final total =
        ExpressiveMotion.tocTickEntrance +
        ExpressiveMotion.tocTickStagger * staggerCount;
    _entrance.duration = total;
    _entrance.forward(from: 0);
  }

  void _onActiveChanged() {
    _syncActiveTick(animate: true);
  }

  void _syncActiveTick({required bool animate}) {
    final nextTick = widget.layout.tickIndexForHeading(
      widget.activeIndex.value,
    );
    if (nextTick == _currActiveTick) return;
    _prevActiveTick = _currActiveTick;
    _currActiveTick = nextTick;
    if (!animate || !mounted || ExpressiveMotion.reduceMotion(context)) {
      _activeTransition.value = 1;
      return;
    }
    _activeTransition.duration = ExpressiveMotion.standard;
    _activeTransition.forward(from: 0);
  }

  int _headingForGlobalY(double globalY) {
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached) {
      return widget.activeIndex.value >= 0 ? widget.activeIndex.value : 0;
    }
    // 将全局纵坐标换算回覆盖层局部坐标（hitRect.top 即本组件在覆盖层里的 top）。
    final localInHit = box.globalToLocal(Offset(0, globalY)).dy;
    final overlayY = widget.layout.hitRect.top + localInHit;
    return widget.layout.headingIndexForRailY(overlayY);
  }

  void _beginScrub(double globalY) {
    if (_scrubbing) return;
    _scrubbing = true;
    _pressDownAt ??= DateTime.now();
    _pressDownGlobalY ??= globalY;
    _scrubMoved = false;
    final anchor = _headingForGlobalY(globalY);
    widget.onScrubStart(anchor < 0 ? 0 : anchor, globalY);
  }

  void _updateScrub(double globalY) {
    if (!_scrubbing) return;
    final startY = _pressDownGlobalY;
    if (startY != null && (globalY - startY).abs() > 8.0) {
      _scrubMoved = true;
    }
    widget.onScrubUpdate(globalY);
  }

  void _finishScrub({required bool forceMove}) {
    if (!_scrubbing) return;
    _scrubbing = false;
    final elapsed = _pressDownAt == null
        ? ExpressiveMotion.tocQuickTapMax
        : DateTime.now().difference(_pressDownAt!);
    final quickTap =
        !forceMove && !_scrubMoved && elapsed < ExpressiveMotion.tocQuickTapMax;
    _pressDownAt = null;
    _pressDownGlobalY = null;
    _scrubMoved = false;
    widget.onScrubEnd(quickTap: quickTap);
  }

  void _cancelScrub() {
    if (!_scrubbing) return;
    _scrubbing = false;
    _pressDownAt = null;
    _pressDownGlobalY = null;
    _scrubMoved = false;
    widget.onScrubCancel();
  }

  String _semanticsLabel(BuildContext context) {
    final l10n = context.l10n;
    final count = widget.headings.length;
    final summary = widget.findSummary?.value;
    if (summary != null && summary.active) {
      final total = summary.truncated
          ? '${summary.totalMatches}+'
          : '${summary.totalMatches}';
      return l10n.diaryTocRailSemanticsMatches(count, total);
    }
    final active = widget.activeIndex.value;
    if (active >= 0 && active < count) {
      return l10n.diaryTocRailSemanticsCurrent(
        count,
        widget.headings[active].title,
      );
    }
    return l10n.diaryTocRailSemantics(count);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final highContrast = MediaQuery.highContrastOf(context);
    final layout = widget.layout;
    final hit = layout.hitRect;

    final readColor = colors.onSurfaceVariant.withValues(
      alpha: isDark ? 0.56 : 0.58,
    );
    final unreadColor = colors.onSurfaceVariant.withValues(
      alpha: highContrast ? 0.45 : (isDark ? 0.24 : 0.26),
    );
    final findMatchColor = colors.tertiary.withValues(
      alpha: highContrast ? 1.0 : (isDark ? 0.90 : 0.88),
    );
    final findListenable = widget.findSummary;

    final painter = _DiaryTocRailPainter(
      layout: layout,
      hitTop: hit.top,
      hitLeft: hit.left,
      entrance: _entrance,
      activeTransition: _activeTransition,
      railOpacity: widget.railOpacity,
      prevActiveTick: () => _prevActiveTick,
      currActiveTick: () => _currActiveTick,
      primaryColor: colors.primary,
      readColor: readColor,
      unreadColor: unreadColor,
      findSummary: findListenable,
      findMatchColor: findMatchColor,
      repaint: Listenable.merge(<Listenable>[
        _entrance,
        _activeTransition,
        widget.railOpacity,
        if (findListenable != null) findListenable,
      ]),
    );

    final semanticsListenable = findListenable == null
        ? widget.activeIndex
        : Listenable.merge(<Listenable>[widget.activeIndex, findListenable]);

    return Positioned(
      left: hit.left,
      top: hit.top,
      width: hit.width,
      height: hit.height,
      child: ListenableBuilder(
        listenable: semanticsListenable,
        builder: (BuildContext context, Widget? child) {
          final active = widget.activeIndex.value;
          return Semantics(
            container: true,
            button: true,
            excludeSemantics: true,
            label: _semanticsLabel(context),
            onTap: () => widget.onTapOpen(active >= 0 ? active : 0),
            child: child,
          );
        },
        child: Focus(
          focusNode: widget.focusNode,
          onKeyEvent: (_, KeyEvent event) {
            if (event is! KeyDownEvent) return KeyEventResult.ignored;
            if (event.logicalKey == LogicalKeyboardKey.enter ||
                event.logicalKey == LogicalKeyboardKey.space) {
              final active = widget.activeIndex.value;
              widget.onTapOpen(active >= 0 ? active : 0);
              return KeyEventResult.handled;
            }
            return KeyEventResult.ignored;
          },
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            onEnter: AppPlatform.isDesktop
                ? (_) => widget.onHoverEnter()
                : null,
            onExit: AppPlatform.isDesktop ? (_) => widget.onHoverExit() : null,
            child: RawGestureDetector(
              behavior: HitTestBehavior.translucent,
              gestures: <Type, GestureRecognizerFactory>{
                TapGestureRecognizer:
                    GestureRecognizerFactoryWithHandlers<TapGestureRecognizer>(
                      () => TapGestureRecognizer(debugOwner: this),
                      (TapGestureRecognizer instance) {
                        instance.onTapUp = (TapUpDetails details) {
                          final idx = _headingForGlobalY(
                            details.globalPosition.dy,
                          );
                          widget.onTapOpen(idx < 0 ? 0 : idx);
                        };
                      },
                    ),
                VerticalDragGestureRecognizer:
                    GestureRecognizerFactoryWithHandlers<
                      VerticalDragGestureRecognizer
                    >(() => VerticalDragGestureRecognizer(debugOwner: this), (
                      VerticalDragGestureRecognizer instance,
                    ) {
                      instance
                        ..onDown = (DragDownDetails details) {
                          _pressDownAt = DateTime.now();
                          _pressDownGlobalY = details.globalPosition.dy;
                          _scrubMoved = false;
                        }
                        ..onStart = (DragStartDetails details) {
                          _beginScrub(details.globalPosition.dy);
                        }
                        ..onUpdate = (DragUpdateDetails details) {
                          _updateScrub(details.globalPosition.dy);
                        }
                        ..onEnd = (_) {
                          _finishScrub(forceMove: true);
                        }
                        ..onCancel = _cancelScrub;
                    }),
                // 按住 150ms 即在手指下长出卡片进入滑选；横向起滑时翻页器在 150ms 前
                // 已经赢得竞技场并取消此处，不与翻页或 Android 侧滑返回冲突。
                LongPressGestureRecognizer:
                    GestureRecognizerFactoryWithHandlers<
                      LongPressGestureRecognizer
                    >(
                      () => LongPressGestureRecognizer(
                        debugOwner: this,
                        duration: ExpressiveMotion.beat,
                      ),
                      (LongPressGestureRecognizer instance) {
                        instance
                          ..onLongPressStart = (LongPressStartDetails details) {
                            _beginScrub(details.globalPosition.dy);
                          }
                          ..onLongPressMoveUpdate =
                              (LongPressMoveUpdateDetails details) {
                                _updateScrub(details.globalPosition.dy);
                              }
                          ..onLongPressEnd = (_) {
                            _finishScrub(forceMove: false);
                          }
                          ..onLongPressCancel = _cancelScrub;
                      },
                    ),
              },
              child: CustomPaint(
                painter: painter,
                child: const SizedBox.expand(),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DiaryTocRailPainter extends CustomPainter {
  _DiaryTocRailPainter({
    required this.layout,
    required this.hitTop,
    required this.hitLeft,
    required this.entrance,
    required this.activeTransition,
    required this.railOpacity,
    required this.prevActiveTick,
    required this.currActiveTick,
    required this.primaryColor,
    required this.readColor,
    required this.unreadColor,
    required this.findSummary,
    required this.findMatchColor,
    required Listenable repaint,
  }) : super(repaint: repaint);

  final DiaryTocLayout layout;
  final double hitTop;
  final double hitLeft;
  final AnimationController entrance;
  final AnimationController activeTransition;
  final Animation<double> railOpacity;
  final int Function() prevActiveTick;
  final int Function() currActiveTick;
  final Color primaryColor;
  final Color readColor;
  final Color unreadColor;
  final ValueListenable<DiaryTocFindSummary>? findSummary;
  final Color findMatchColor;

  @override
  void paint(Canvas canvas, Size size) {
    final globalAlpha = railOpacity.value.clamp(0.0, 1.0);
    if (globalAlpha <= 0.001) return;
    final ticks = layout.ticks;
    if (ticks.isEmpty) return;

    final prev = prevActiveTick();
    final curr = currActiveTick();
    final rawT = activeTransition.value.clamp(0.0, 1.0);
    // 宽度 350ms spatial；高度与颜色 250ms effects（#406 §4）。
    final spatialT = ExpressiveMotion.spatial.transform(rawT);
    final effectsT = ExpressiveMotion.effects.transform(
      (rawT * (350.0 / 250.0)).clamp(0.0, 1.0),
    );

    final totalEntranceMs =
        entrance.duration?.inMilliseconds.toDouble() ??
        ExpressiveMotion.tocTickEntrance.inMilliseconds.toDouble();
    final tickDurMs = ExpressiveMotion.tocTickEntrance.inMilliseconds
        .toDouble();
    final staggerMs = ExpressiveMotion.tocTickStagger.inMilliseconds.toDouble();
    final elapsedMs = entrance.value * totalEntranceMs;
    final rightEdgeX = layout.railRightEdge - hitLeft;
    final paint = Paint()..style = PaintingStyle.fill;
    final summary = findSummary?.value;
    final findActive = summary != null && summary.active;

    // 首个标题之前（文首）存在查找命中时，在首根刻度上方补一颗前置提示点 + 短横线，
    // 兼顾彩色与黑白/色弱辨识（全部落在 hitRect 顶部 18dp 留白内，绝不裁切）。
    if (findActive && summary.hasLeadingMatches) {
      final leadingCy = math.max(
        3.0,
        ticks.first.centerY - layout.pitch - hitTop,
      );
      final isLeadingCurrent = summary.isCurrentLeading;
      final color = isLeadingCurrent ? primaryColor : findMatchColor;
      paint.color = color.withValues(
        alpha: (color.a * globalAlpha).clamp(0.0, 1.0),
      );
      final barW = isLeadingCurrent ? 10.5 : 7.5;
      final barH = isLeadingCurrent ? 3.0 : 2.5;
      final rect = Rect.fromLTWH(
        rightEdgeX - barW,
        leadingCy - barH / 2,
        barW,
        barH,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          rect,
          const Radius.circular(DiaryTocLayout.tickRadius),
        ),
        paint,
      );
      final dotRadius = isLeadingCurrent ? 1.5 : 1.25;
      final dotCx = rightEdgeX - barW - 1.75 - dotRadius;
      canvas.drawCircle(Offset(dotCx, leadingCy), dotRadius, paint);
    }

    for (var i = 0; i < ticks.length; i += 1) {
      final tick = ticks[i];

      // 进场右向左长出（错峰 24ms，420ms spatial）。
      double scaleX = 1.0;
      double entryAlpha = 1.0;
      if (entrance.value < 1.0 && totalEntranceMs > 0) {
        final startMs = math.min(i, 14) * staggerMs;
        final localT = ((elapsedMs - startMs) / tickDurMs).clamp(0.0, 1.0);
        if (localT <= 0.0) continue;
        scaleX = ExpressiveMotion.spatial.transform(localT).clamp(0.0, 1.25);
        entryAlpha = ExpressiveMotion.effects.transform(localT).clamp(0.0, 1.0);
      }

      // 细条按层级过滤或抽样后，每根刻度覆盖 [startHeading, endHeading) 全部标题章节；
      // 首根刻度从 0 起算，确保排在首根 H1/H2 之前的深层标题命中也不会遗漏。
      var hasMatch = false;
      var isCurrentMatch = false;
      if (findActive) {
        final startHeading = i == 0 ? 0 : tick.headingIndex;
        final endHeading = i + 1 < ticks.length
            ? ticks[i + 1].headingIndex
            : layout.headingCount;
        final hit = summary.tickHighlightForRange(startHeading, endHeading);
        hasMatch = hit.hasMatch;
        isCurrentMatch = hit.isCurrent;
      }

      final prevWidth = i == prev
          ? DiaryTocLayout.activeTickWidth
          : tick.restWidth;
      final currWidth = i == curr
          ? DiaryTocLayout.activeTickWidth
          : tick.restWidth;
      var width =
          (lerpDouble(prevWidth, currWidth, spatialT) ?? currWidth) * scaleX;
      if (isCurrentMatch) {
        width = 10.5 * scaleX;
      } else if (hasMatch) {
        width = math.max(width, 9.0 * scaleX);
      }
      if (width <= 0.2) continue;

      final prevHeight = i == prev
          ? DiaryTocLayout.activeTickHeight
          : DiaryTocLayout.restTickHeight;
      final currHeight = i == curr
          ? DiaryTocLayout.activeTickHeight
          : DiaryTocLayout.restTickHeight;
      var height = lerpDouble(prevHeight, currHeight, effectsT) ?? currHeight;
      if (isCurrentMatch) {
        height = 3.0;
      } else if (hasMatch) {
        height = math.max(height, 2.5);
      }

      final Color color;
      if (isCurrentMatch) {
        color = primaryColor;
      } else if (hasMatch) {
        color = findMatchColor;
      } else {
        final prevColor = _colorFor(i, prev);
        final currColor = _colorFor(i, curr);
        color = Color.lerp(prevColor, currColor, effectsT) ?? currColor;
      }

      paint.color = color.withValues(
        alpha: (color.a * globalAlpha * entryAlpha).clamp(0.0, 1.0),
      );
      final cy = tick.centerY - hitTop;
      final rect = Rect.fromLTWH(
        rightEdgeX - width,
        cy - height / 2,
        width,
        height,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          rect,
          const Radius.circular(DiaryTocLayout.tickRadius),
        ),
        paint,
      );

      // 含关键词命中的刻度左侧追加圆点（总宽 <= 15.25dp，严格落在 16dp 视觉盒内；
      // 形态 + 色彩双区分，黑白主题与色弱用户同样一目了然）。
      if (hasMatch || isCurrentMatch) {
        final dotRadius = isCurrentMatch ? 1.5 : 1.25;
        final dotCx = rightEdgeX - width - 1.75 - dotRadius;
        canvas.drawCircle(Offset(dotCx, cy), dotRadius, paint);
      }
    }
  }

  Color _colorFor(int tickIndex, int activeTick) {
    if (tickIndex == activeTick) return primaryColor;
    if (activeTick >= 0 && tickIndex < activeTick) return readColor;
    return unreadColor;
  }

  @override
  bool shouldRepaint(_DiaryTocRailPainter oldDelegate) =>
      oldDelegate.layout != layout ||
      oldDelegate.hitTop != hitTop ||
      oldDelegate.hitLeft != hitLeft ||
      oldDelegate.primaryColor != primaryColor ||
      oldDelegate.readColor != readColor ||
      oldDelegate.unreadColor != unreadColor ||
      oldDelegate.findSummary != findSummary ||
      oldDelegate.findMatchColor != findMatchColor;
}
