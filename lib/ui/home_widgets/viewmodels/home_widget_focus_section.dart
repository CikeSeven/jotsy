// 快照的「专注」一节：今日专注分钟数、完成轮数、今天完成的几轮记录与正在进行的计时。
//
// 专注归属待办模块，应用锁开着时照常显示；带 `date` 字段，跨零点后原生发现
// 不是今天即按 0 分钟、空列表显示，等应用下次同步。进行中的计时带 `endsAtMs`，
// 原生渲染时发现已过结束时刻即自动回退为空闲态。

import '../../../core/services/day_start_settings.dart';
import '../../../l10n/app_localizations.dart';
import '../../todos/models/todo_focus_run.dart';
import 'home_widget_data_source.dart';
import 'home_widget_today_section.dart';

/// 快照里最多保留几条今天的专注记录（4×2 放得下 2 条，多留几条备用）。
const int kHomeWidgetFocusSessionLimit = 6;

Map<String, Object?> buildHomeWidgetFocusSection({
  required DateTime now,
  required DateTime logicalToday,
  required AppLocalizations l10n,
  required List<HomeWidgetFocusSession> sessions,
  TodoFocusRun? activeRun,
  DayBoundary boundary = DayBoundary.midnight,
}) {
  var totalSeconds = 0;
  for (final session in sessions) {
    totalSeconds += session.focusedSeconds;
  }
  final minutes = (totalSeconds / 60).round();
  Map<String, Object?>? activeJson;
  if (activeRun != null && (activeRun.paused || !activeRun.finished(now))) {
    final remaining = activeRun.remaining(now);
    activeJson = <String, Object?>{
      'phase': activeRun.phase.name,
      if (activeRun.title.trim().isNotEmpty) 'title': activeRun.title.trim(),
      'paused': activeRun.paused,
      'startedAtMs': activeRun.startedAt.millisecondsSinceEpoch,
      'plannedSeconds': activeRun.plannedSeconds,
      'pausedSeconds': activeRun.pausedSeconds,
      'elapsedSeconds': activeRun.elapsed(now),
      'remainingMinutes': (remaining / 60).ceil().clamp(1, 999),
      if (!activeRun.paused) ...<String, Object?>{
        'endsAtMs': activeRun.endsAt.millisecondsSinceEpoch,
        'endsAtLabel': l10n.formatClockTime(
          activeRun.endsAt,
          boundary: boundary,
        ),
      },
    };
  }
  return <String, Object?>{
    'date': homeWidgetDayKey(logicalToday),
    'minutes': minutes,
    'rounds': sessions.length,
    'active': ?activeJson,
    'sessions': <Object?>[
      for (final session in sessions.take(kHomeWidgetFocusSessionLimit))
        <String, Object?>{
          'title': session.title.trim().isEmpty
              ? l10n.homeWidgetFocusUntitled
              : session.title.trim(),
          'minutes': (session.focusedSeconds / 60).round().clamp(1, 999),
        },
    ],
  };
}
