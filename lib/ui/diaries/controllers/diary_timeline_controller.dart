import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../../app/theme/expressive_motion.dart';
import '../../home/widgets/home_hint_visibility_scope.dart';
import '../../widgets/scroll_ensure_visible.dart';
import '../viewmodels/diary_timeline_stats.dart';

/// 时间线滚动锚点、时间跳转与返回票控制器。
///
/// 职责边界：
/// - 追踪已挂载的日期锚 / 章节锚 `GlobalKey`，在滚动时推算当前吸顶日期
///   [currentAnchorDate] 与是否显示“回到今天” [showBackToToday]；
/// - “回到今天”不常驻：仅在远离今天（超过 1.2 屏）且用户朝今天方向持续滚动
///   超过 [_backTodayRevealDistance] 时出现，反向滚离或回到今天附近立即收起；
/// - 兼容正向（最新在前，`pixels = 0` 在顶）与反向（最早在前，`pixels = 0` 在底）
///   两种滚动方向：两种模式下 `pixels` 均代表离今天的距离，`scrollDelta < 0`
///   均代表朝今天滚动；
/// - 执行“跳到某一天”：套用最近日落点规则（空日落到更近日，等距取更早）、
///   必要时通知列表扩容加载、近距平滑滚 / 远距先到位再轻滑、触发 1.6s 落点柔光；
/// - 维护“回到原处”返回票（连跳保留最初出发点，8 秒或滚动超一屏自动收起）。
class DiaryTimelineController extends ChangeNotifier {
  static const double _backTodayMinDistanceScreens = 1.2;
  static const double _backTodayHideDistanceScreens = 0.5;
  static const double _backTodayRevealDistance = 120;
  static const double _backTodayHideAwayDistance = 40;

  final Map<DateTime, GlobalKey> _dateKeys = <DateTime, GlobalKey>{};
  final Map<String, GlobalKey> _chapterKeys = <String, GlobalKey>{};

  /// 按当前视觉从上到下顺序排列的日期锚列表（正向为新→旧，反向为旧→新）。
  ///
  /// 用于在某天顶部日期锚已滚出 `SliverList` 250dp 缓存区并被卸载时，
  /// 根据视口下方首个可见日期锚精确反推当前仍停留在顶部的那一天，
  /// 避免稍微向下滚动吸顶锚点就突然消失。
  List<DateTime> _visualDatesTopToBottom = const <DateTime>[];

  bool _reversed = false;
  DateTime? _currentAnchorDate;
  bool _anchorMovingDown = true;
  bool _showStickyAnchor = false;
  bool _showBackToToday = false;
  double _towardTodayAccum = 0;
  double _awayFromTodayAccum = 0;
  bool _programmaticScroll = false;
  DateTime? _highlightedDate;
  Timer? _highlightTimer;

  // 返回票状态（连跳只记最初出发点）。
  double? _returnOriginOffset;
  DateTime? _returnOriginDate;
  double? _returnStartOffset;
  Timer? _returnTimer;

  // 扩容分页后等待落定的待跳目标。
  DateTime? _pendingJumpDate;
  int _pendingJumpAttempts = 0;

  bool get isReversed => _reversed;
  DateTime? get currentAnchorDate => _currentAnchorDate;
  bool get anchorMovingDown => _anchorMovingDown;
  bool get showStickyAnchor => _showStickyAnchor;
  bool get showBackToToday => _showBackToToday;
  bool get farFromToday => _showBackToToday;
  DateTime? get highlightedDate => _highlightedDate;
  DateTime? get returnOriginDate => _returnOriginDate;
  bool get hasReturnTicket => _returnOriginOffset != null;

  /// 同步时间线是否处于“最早的在前”（反向滚动）模式；方向切换时重置瞬态状态。
  ///
  /// [notify] 为 false 时可在 build 阶段静默同步，避免触发构建期通知异常。
  void syncReversed(bool reversed, {bool notify = true}) {
    if (_reversed == reversed) return;
    _reversed = reversed;
    _currentAnchorDate = null;
    _showStickyAnchor = false;
    _showBackToToday = false;
    _towardTodayAccum = 0;
    _awayFromTodayAccum = 0;
    clearReturnTicket(notify: false);
    if (notify) {
      notifyListeners();
    }
  }

  GlobalKey keyForDate(DateTime date) =>
      _dateKeys.putIfAbsent(DateUtils.dateOnly(date), GlobalKey.new);

  GlobalKey keyForChapter(String key) =>
      _chapterKeys.putIfAbsent(key, GlobalKey.new);

  void pruneKeys({
    required Set<DateTime> activeDates,
    required Set<String> activeChapters,
    List<DateTime>? visualDatesTopToBottom,
  }) {
    _dateKeys.removeWhere((DateTime k, _) => !activeDates.contains(k));
    _chapterKeys.removeWhere((String k, _) => !activeChapters.contains(k));
    if (visualDatesTopToBottom != null) {
      _visualDatesTopToBottom = List<DateTime>.unmodifiable(
        visualDatesTopToBottom.map(DateUtils.dateOnly),
      );
    }
  }

  /// 由日记页的主滚动监听调用：同步吸顶日期、“回到今天”显隐与返回票滚动距离。
  void handleScroll({
    required ScrollMetrics metrics,
    required double topBarBottomY,
    required bool trackReturnDismiss,
    double? scrollDelta,
    bool? reversed,
  }) {
    if (reversed != null && reversed != _reversed) {
      _reversed = reversed;
    }
    final viewport = metrics.viewportDimension;
    var nextShowBackToday = _showBackToToday;

    if (viewport <= 0 ||
        metrics.pixels <= viewport * _backTodayHideDistanceScreens) {
      nextShowBackToday = false;
      _towardTodayAccum = 0;
      _awayFromTodayAccum = 0;
    } else if (!_programmaticScroll &&
        scrollDelta != null &&
        scrollDelta.abs() >= 0.5) {
      // 无论正向（今天在顶）还是反向（今天在底），pixels 都是离今天的距离：
      // scrollDelta < 0 表示朝今天方向滚动，scrollDelta > 0 表示远离今天。
      if (scrollDelta < 0) {
        _awayFromTodayAccum = 0;
        _towardTodayAccum += -scrollDelta;
        if (!nextShowBackToday &&
            metrics.pixels > viewport * _backTodayMinDistanceScreens &&
            _towardTodayAccum >= _backTodayRevealDistance) {
          nextShowBackToday = true;
        }
      } else {
        _towardTodayAccum = 0;
        _awayFromTodayAccum += scrollDelta;
        if (nextShowBackToday &&
            _awayFromTodayAccum >= _backTodayHideAwayDistance) {
          nextShowBackToday = false;
        }
      }
    }

    // 滚动超过一整屏后自动收起返回票。
    if (trackReturnDismiss &&
        _returnStartOffset != null &&
        viewport > 0 &&
        (metrics.pixels - _returnStartOffset!).abs() > viewport) {
      clearReturnTicket(notify: false);
    }

    final anchorChanged = _updateStickyAnchor(
      metrics: metrics,
      topBarBottomY: topBarBottomY,
    );

    var changed = anchorChanged;
    if (nextShowBackToday != _showBackToToday) {
      _showBackToToday = nextShowBackToday;
      changed = true;
    }
    if (changed) {
      notifyListeners();
    }
  }

  /// 在帧末布局完成后重新量测一次吸顶日期锚：滚动通知先于当帧布局发出，
  /// 单帧拖动或惯性停止的最后一帧需等 `RenderBox` 更新后再对齐一次，避免
  /// 停在刚越过锚点的位置时漏掉吸顶状态。
  void syncStickyAnchor({
    required ScrollMetrics metrics,
    required double topBarBottomY,
    bool? reversed,
  }) {
    if (reversed != null && reversed != _reversed) {
      _reversed = reversed;
    }
    if (_updateStickyAnchor(metrics: metrics, topBarBottomY: topBarBottomY)) {
      notifyListeners();
    }
  }

  bool _updateStickyAnchor({
    required ScrollMetrics metrics,
    required double topBarBottomY,
  }) {
    DateTime? passedDate;
    double bestPassedY = double.negativeInfinity;
    DateTime? firstBelowDate;
    double bestBelowY = double.infinity;
    final thresholdY = topBarBottomY + 4;
    for (final entry in _dateKeys.entries) {
      final ctx = entry.value.currentContext;
      if (ctx == null) continue;
      final render = ctx.findRenderObject();
      if (render is! RenderBox || !render.attached) continue;
      final y = render.localToGlobal(Offset.zero).dy;
      if (y <= thresholdY) {
        if (y > bestPassedY) {
          bestPassedY = y;
          passedDate = entry.key;
        }
      } else if (y < bestBelowY) {
        bestBelowY = y;
        firstBelowDate = entry.key;
      }
    }

    DateTime? resolvedDate = passedDate;
    var hasPassedAnchor = passedDate != null;
    if (resolvedDate == null && firstBelowDate != null) {
      // 该天日期锚已滚出 SliverList 默认 250dp 缓存区而被卸载：若视口中首个
      // 可见锚点不是整条时间线视觉最顶端的那一天，则它前一天正贴在顶栏下方。
      final idx = _visualDatesTopToBottom.indexOf(firstBelowDate);
      if (idx > 0) {
        resolvedDate = _visualDatesTopToBottom[idx - 1];
        hasPassedAnchor = true;
      } else if (idx == 0) {
        // 视觉第一天的真实日期锚本身就在顶栏下方可见，不重复叠画吸顶锚。
        hasPassedAnchor = false;
      } else if (_currentAnchorDate != null &&
          (_reversed || metrics.pixels > 36)) {
        resolvedDate = _currentAnchorDate;
        hasPassedAnchor = true;
      }
    } else if (resolvedDate == null &&
        firstBelowDate == null &&
        _currentAnchorDate != null &&
        (_reversed || metrics.pixels > 36)) {
      // 单天内容极长、上下两天锚点均在缓存区外时，保留当前日期不消失。
      resolvedDate = _currentAnchorDate;
      hasPassedAnchor = true;
    }

    final sticky =
        hasPassedAnchor &&
        resolvedDate != null &&
        (_reversed || metrics.pixels > 36);

    var changed = false;
    if (sticky != _showStickyAnchor) {
      _showStickyAnchor = sticky;
      changed = true;
    }
    if (resolvedDate != null && resolvedDate != _currentAnchorDate) {
      if (_currentAnchorDate != null) {
        _anchorMovingDown = _reversed
            ? resolvedDate.isAfter(_currentAnchorDate!)
            : resolvedDate.isBefore(_currentAnchorDate!);
      }
      _currentAnchorDate = resolvedDate;
      changed = true;
    }
    return changed;
  }

  /// 执行时间跳转（遵守设计稿《跳到…》的全部落点、近远距与返回票规则）。
  Future<void> jumpToDate({
    required BuildContext context,
    required DateTime targetDate,
    required TimelineJumpIndex index,
    required ScrollController? scrollController,
    required bool recordReturnTicket,
    required Future<void> Function(int requiredCount) onEnsureLoaded,
    bool showEmptyNotice = true,
  }) async {
    final resolved = index.findNearestDate(targetDate);
    if (resolved == null) return;

    final landed = resolved.date;
    if (resolved.wasEmpty && showEmptyNotice && context.mounted) {
      final l10n = context.l10n;
      final locale = Localizations.localeOf(context).toLanguageTag();
      HomeHintVisibilityScope.showTrackedSnackBar(
        context: context,
        snackBar: SnackBar(
          content: Text(
            l10n.timelineJumpNearestNotice(
              DateFormat.MMMd(locale).format(targetDate),
              DateFormat.MMMd(locale).format(landed),
            ),
          ),
        ),
      );
    }

    if (recordReturnTicket &&
        scrollController != null &&
        scrollController.hasClients) {
      _armReturnTicket(
        currentOffset: scrollController.offset,
        currentDate: _currentAnchorDate,
      );
    }

    if (_scrollToMountedDate(context, landed, scrollController)) {
      _triggerHighlight(landed);
      return;
    }

    // 目标日期还没分页加载到：估算所需篇数并扩容，再在下一帧滚动落位。
    var needed = 0;
    for (final d in index.sortedDaysDesc) {
      needed += index.countOnDay(d);
      if (d == landed) break;
    }
    _pendingJumpDate = landed;
    _pendingJumpAttempts = 0;
    await onEnsureLoaded(needed + 12);
    if (context.mounted) {
      schedulePendingJumpRetry(context, scrollController);
    }
  }

  void schedulePendingJumpRetry(
    BuildContext context,
    ScrollController? scrollController,
  ) {
    final target = _pendingJumpDate;
    if (target == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!context.mounted) return;
      final date = _pendingJumpDate;
      if (date == null) return;
      if (_scrollToMountedDate(context, date, scrollController)) {
        _pendingJumpDate = null;
        _triggerHighlight(date);
        return;
      }
      _pendingJumpAttempts += 1;
      if (_pendingJumpAttempts <= 4) {
        schedulePendingJumpRetry(context, scrollController);
      } else {
        _pendingJumpDate = null;
      }
    });
  }

  /// 跳到指定章节锚点（成书顺序笔记本的章节目录用）。
  void jumpToChapter({
    required BuildContext context,
    required String chapterKey,
  }) {
    final anchorCtx = _chapterKeys[chapterKey]?.currentContext;
    if (anchorCtx == null) return;
    ensureVisibleAlongAxis(
      anchorCtx,
      alignment: 0.04,
      duration: ExpressiveMotion.duration(context, ExpressiveMotion.standard),
      curve: ExpressiveMotion.effects,
    );
  }

  /// 按当前所在日向前/向后切换一个有日记的日子（纵向拨盘与桌面 Alt+↑/↓ 共用）。
  ///
  /// `delta = +1` 表示视觉向下切一天，`-1` 表示视觉向上切一天；正向排序时
  /// 视觉向下更早，反向排序时视觉向下更新。
  Future<void> stepDay({
    required BuildContext context,
    required int delta,
    required TimelineJumpIndex index,
    required ScrollController? scrollController,
    required Future<void> Function(int requiredCount) onEnsureLoaded,
  }) async {
    final days = index.sortedDaysDesc;
    if (days.isEmpty) return;
    final current = _currentAnchorDate ?? days.first;
    var idx = days.indexOf(current);
    if (idx < 0) idx = 0;
    final effectiveDelta = _reversed ? -delta : delta;
    final nextIdx = (idx + effectiveDelta).clamp(0, days.length - 1);
    if (nextIdx == idx) return;
    await jumpToDate(
      context: context,
      targetDate: days[nextIdx],
      index: index,
      scrollController: scrollController,
      recordReturnTicket: false,
      onEnsureLoaded: onEnsureLoaded,
      showEmptyNotice: false,
    );
  }

  /// 点击“回到原处”返回票。
  Future<void> returnToOrigin(
    BuildContext context,
    ScrollController? scrollController,
  ) async {
    final offset = _returnOriginOffset;
    clearReturnTicket();
    if (offset == null ||
        scrollController == null ||
        !scrollController.hasClients) {
      return;
    }
    final clamped = offset.clamp(
      scrollController.position.minScrollExtent,
      scrollController.position.maxScrollExtent,
    );
    _programmaticScroll = true;
    try {
      await scrollController.animateTo(
        clamped,
        duration: ExpressiveMotion.duration(context, ExpressiveMotion.standard),
        curve: ExpressiveMotion.effects,
      );
    } finally {
      _programmaticScroll = false;
    }
  }

  /// 回到今天（正向排序回到列表顶部，反向排序回到列表底部，均为偏移 0）。
  Future<void> scrollToToday(
    BuildContext context,
    ScrollController? scrollController,
  ) async {
    _towardTodayAccum = 0;
    _awayFromTodayAccum = 0;
    if (_showBackToToday) {
      _showBackToToday = false;
      notifyListeners();
    }
    if (scrollController == null || !scrollController.hasClients) return;
    _programmaticScroll = true;
    try {
      await scrollController.animateTo(
        0,
        duration: ExpressiveMotion.duration(context, ExpressiveMotion.standard),
        curve: ExpressiveMotion.effects,
      );
    } finally {
      _programmaticScroll = false;
    }
  }

  /// 兼容旧名：回到今天所在端。
  Future<void> scrollToTop(
    BuildContext context,
    ScrollController? scrollController,
  ) => scrollToToday(context, scrollController);

  /// 判定当前是否已经停在 [date] 这一天的开头（用于“回到这天开头 → 再点打开跳到…”）。
  bool isAtStartOfDate(DateTime date, {required double topBarBottomY}) {
    final ctx = _dateKeys[DateUtils.dateOnly(date)]?.currentContext;
    if (ctx == null) return false;
    final render = ctx.findRenderObject();
    if (render is! RenderBox || !render.attached) return false;
    final y = render.localToGlobal(Offset.zero).dy;
    return (y - topBarBottomY).abs() <= 40;
  }

  void clearReturnTicket({bool notify = true}) {
    _returnTimer?.cancel();
    _returnTimer = null;
    if (_returnOriginOffset == null && _returnOriginDate == null) return;
    _returnOriginOffset = null;
    _returnOriginDate = null;
    _returnStartOffset = null;
    if (notify) notifyListeners();
  }

  bool _scrollToMountedDate(
    BuildContext context,
    DateTime date,
    ScrollController? scrollController,
  ) {
    final anchorCtx = _dateKeys[DateUtils.dateOnly(date)]?.currentContext;
    if (anchorCtx == null) return false;
    final duration = ExpressiveMotion.duration(
      context,
      ExpressiveMotion.standard,
    );
    _programmaticScroll = true;
    unawaited(
      ensureVisibleAlongAxis(
        anchorCtx,
        // 反向滚动（AxisDirection.up）下 alignment=1 贴顶、0 贴底，取 0.82
        // 让目标日期锚停在顶栏下方；正向滚动取 0.04。
        alignment: _reversed ? 0.82 : 0.04,
        duration: duration,
        curve: ExpressiveMotion.effects,
      ).whenComplete(() {
        _programmaticScroll = false;
      }),
    );
    if (scrollController != null && scrollController.hasClients) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (scrollController.hasClients) {
          _returnStartOffset = scrollController.offset;
        }
      });
    }
    return true;
  }

  void _armReturnTicket({
    required double currentOffset,
    required DateTime? currentDate,
  }) {
    // 连续跳转只保留最初出发点，不被中间点覆盖。
    _returnOriginOffset ??= currentOffset;
    _returnOriginDate ??= currentDate;
    _returnStartOffset = currentOffset;
    _returnTimer?.cancel();
    _returnTimer = Timer(
      ExpressiveMotion.timelineReturnTicketTimeout,
      clearReturnTicket,
    );
    notifyListeners();
  }

  void _triggerHighlight(DateTime date) {
    _highlightedDate = DateUtils.dateOnly(date);
    _highlightTimer?.cancel();
    _highlightTimer = Timer(ExpressiveMotion.timelineAnchorGlow, () {
      _highlightedDate = null;
      notifyListeners();
    });
    notifyListeners();
  }

  @override
  void dispose() {
    _highlightTimer?.cancel();
    _returnTimer?.cancel();
    super.dispose();
  }
}
