// 快照的「专注」一节：今日专注分钟数、完成轮数与今天完成的几轮记录。
//
// 专注归属待办模块，应用锁开着时照常显示；带 `date` 字段，跨零点后原生发现
// 不是今天即按 0 分钟、空列表显示，等应用下次同步。

import '../../../l10n/app_localizations.dart';
import 'home_widget_data_source.dart';
import 'home_widget_today_section.dart';

/// 快照里最多保留几条今天的专注记录（4×2 放得下 2 条，多留几条备用）。
const int kHomeWidgetFocusSessionLimit = 6;

Map<String, Object?> buildHomeWidgetFocusSection({
  required DateTime now,
  required AppLocalizations l10n,
  required List<HomeWidgetFocusSession> sessions,
}) {
  var totalSeconds = 0;
  for (final session in sessions) {
    totalSeconds += session.focusedSeconds;
  }
  final minutes = (totalSeconds / 60).round();
  return <String, Object?>{
    'date': homeWidgetDayKey(now),
    'minutes': minutes,
    'rounds': sessions.length,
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
