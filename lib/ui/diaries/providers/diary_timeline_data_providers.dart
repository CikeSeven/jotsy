import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../../../core/services/app_service.dart';
import '../../../utils/provider_retention.dart';

/// 时间线在某个范围下的轻量日记概览流（不含富文本正文）。
///
/// 供月份分隔卡的心情色带与统计、连续记录天数、那年今日、“跳到…”热力图与
/// 日历点选统计共用；直接订阅 Drift 流，写库与局域网同步后自动刷新。
final timelineOverviewsProvider = StreamProvider.autoDispose
    .family<List<ExploreDiaryOverview>, DiaryListScope>((
      Ref ref,
      DiaryListScope scope,
    ) {
      retainQueryWhileRecentlyUsed(ref);
      final db = ref.watch(appDatabaseProvider);
      return db.watchExploreDiaryOverviews(
        scope: scope,
        includeArchived: false,
      );
    });

/// 跨 Tab / 日历页向日记时间线发出的跳转请求（镜像 `calendarFocusRequestProvider`）。
@immutable
class TimelineJumpRequest {
  const TimelineJumpRequest({
    required this.targetDay,
    required this.token,
    this.openJumpSheet = false,
  });

  final DateTime targetDay;
  final int token;
  final bool openJumpSheet;
}

class TimelineJumpRequestNotifier extends Notifier<TimelineJumpRequest?> {
  int _nextToken = 0;

  @override
  TimelineJumpRequest? build() => null;

  void jumpToDay(DateTime day) {
    _nextToken += 1;
    state = TimelineJumpRequest(
      targetDay: DateUtils.dateOnly(day),
      token: _nextToken,
    );
  }

  void clear(int token) {
    if (state?.token == token) {
      state = null;
    }
  }
}

final timelineJumpRequestProvider =
    NotifierProvider<TimelineJumpRequestNotifier, TimelineJumpRequest?>(
      TimelineJumpRequestNotifier.new,
    );

/// 记录用户在“那年今日”条上点击“今天不再显示”的日期（`YYYY-MM-DD`），
/// 跨天后自动恢复显示，不落盘。
class TimelineOtdDismissedDayNotifier extends Notifier<String?> {
  @override
  String? build() => null;

  void dismissFor(DateTime day) {
    state = _dayKey(day);
  }

  bool isDismissedOn(DateTime day) => state == _dayKey(day);

  static String _dayKey(DateTime day) =>
      '${day.year}-${day.month.toString().padLeft(2, '0')}-${day.day.toString().padLeft(2, '0')}';
}

final timelineOtdDismissedDayProvider =
    NotifierProvider<TimelineOtdDismissedDayNotifier, String?>(
      TimelineOtdDismissedDayNotifier.new,
    );
