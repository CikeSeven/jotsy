import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../../app/theme/expressive_motion.dart';
import '../../home/widgets/home_hint_visibility_scope.dart';
import '../viewmodels/diary_timeline_stats.dart';

/// 时间线滚动锚点、时间跳转与返回票控制器。
///
/// 职责边界：
/// - 追踪已挂载的日期锚 / 章节锚 `GlobalKey`，在滚动时推算当前吸顶日期
///   [currentAnchorDate] 与是否远离今天 [farFromToday]；
/// - 执行“跳到某一天”：套用最近日落点规则（空日落到更近日，等距取更早）、
///   必要时通知列表扩容加载、近距平滑滚 / 远距先到位再轻滑、触发 1.6s 落点柔光；
/// - 维护“回到原处”返回票（连跳保留最初出发点，8 秒或滚动超一屏自动收起）。
class DiaryTimelineController extends ChangeNotifier {
  final Map<DateTime, GlobalKey> _dateKeys = <DateTime, GlobalKey>{};
  final Map<String, GlobalKey> _chapterKeys = <String, GlobalKey>{};

  DateTime? _currentAnchorDate;
  bool _anchorMovingDown = true;
  bool _showStickyAnchor = false;
  bool _farFromToday = false;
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

  DateTime? get currentAnchorDate => _currentAnchorDate;
  bool get anchorMovingDown => _anchorMovingDown;
  bool get showStickyAnchor => _showStickyAnchor;
  bool get farFromToday => _farFromToday;
  DateTime? get highlightedDate => _highlightedDate;
  DateTime? get returnOriginDate => _returnOriginDate;
  bool get hasReturnTicket => _returnOriginOffset != null;

  GlobalKey keyForDate(DateTime date) =>
      _dateKeys.putIfAbsent(DateUtils.dateOnly(date), GlobalKey.new);

  GlobalKey keyForChapter(String key) =>
      _chapterKeys.putIfAbsent(key, GlobalKey.new);

  void pruneKeys({
    required Set<DateTime> activeDates,
    required Set<String> activeChapters,
  }) {
    _dateKeys.removeWhere((DateTime k, _) => !activeDates.contains(k));
    _chapterKeys.removeWhere((String k, _) => !activeChapters.contains(k));
  }

  /// 由日记页的主滚动监听调用：同步吸顶日期、远离今天状态与返回票滚动距离。
  void handleScroll({
    required ScrollMetrics metrics,
    required double topBarBottomY,
    required bool trackReturnDismiss,
  }) {
    final viewport = metrics.viewportDimension;
    final far = viewport > 0 && metrics.pixels > viewport * 2;
    final sticky = metrics.pixels > 36;

    // 滚动超过一整屏后自动收起返回票。
    if (trackReturnDismiss &&
        _returnStartOffset != null &&
        viewport > 0 &&
        (metrics.pixels - _returnStartOffset!).abs() > viewport) {
      clearReturnTicket(notify: false);
    }

    DateTime? topDate;
    double bestY = double.negativeInfinity;
    for (final entry in _dateKeys.entries) {
      final ctx = entry.value.currentContext;
      if (ctx == null) continue;
      final render = ctx.findRenderObject();
      if (render is! RenderBox || !render.attached) continue;
      final y = render.localToGlobal(Offset.zero).dy;
      if (y <= topBarBottomY + 24 && y > bestY) {
        bestY = y;
        topDate = entry.key;
      }
    }

    var changed = false;
    if (far != _farFromToday) {
      _farFromToday = far;
      changed = true;
    }
    if (sticky != _showStickyAnchor) {
      _showStickyAnchor = sticky;
      changed = true;
    }
    if (topDate != null && topDate != _currentAnchorDate) {
      if (_currentAnchorDate != null) {
        _anchorMovingDown = topDate.isBefore(_currentAnchorDate!);
      }
      _currentAnchorDate = topDate;
      changed = true;
    }
    if (changed) {
      notifyListeners();
    }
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
    Scrollable.ensureVisible(
      anchorCtx,
      alignment: 0.04,
      duration: ExpressiveMotion.duration(context, ExpressiveMotion.standard),
      curve: ExpressiveMotion.effects,
    );
  }

  /// 按当前所在日向前/向后切换一个有日记的日子（纵向拨盘与桌面 Alt+↑/↓ 共用）。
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
    final nextIdx = (idx + delta).clamp(0, days.length - 1);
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
    await scrollController.animateTo(
      clamped,
      duration: ExpressiveMotion.duration(context, ExpressiveMotion.standard),
      curve: ExpressiveMotion.effects,
    );
  }

  /// 回到顶部 / 今天。
  Future<void> scrollToTop(
    BuildContext context,
    ScrollController? scrollController,
  ) async {
    if (scrollController == null || !scrollController.hasClients) return;
    await scrollController.animateTo(
      0,
      duration: ExpressiveMotion.duration(context, ExpressiveMotion.standard),
      curve: ExpressiveMotion.effects,
    );
  }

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
    Scrollable.ensureVisible(
      anchorCtx,
      alignment: 0.04,
      duration: duration,
      curve: ExpressiveMotion.effects,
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
