// 快照的「日记本」一节：所有普通、非私密（含继承）、未合上的日记本的封面、
// 颜色、简介、篇数、最近更新时间与写作目标进度。
//
// 隐私：涉及日记本名字、简介与封面图，开启应用锁时不写入快照（由
// `HomeWidgetSnapshotBuilder` 门控），原生显示锁定占位。

import 'dart:ui' show Brightness, Color;

import '../../../app/theme/app_color_scheme.dart';
import '../../../core/database/app_database.dart' show NotebookGoalPeriod;
import '../../../core/services/day_start_settings.dart';
import '../../../l10n/app_localizations.dart';
import '../../notebooks/viewmodels/notebook_goal_progress.dart';
import 'home_widget_data_source.dart';
import 'home_widget_today_section.dart';

List<Map<String, Object?>> buildHomeWidgetNotebooksSection({
  required DateTime now,
  required AppLocalizations l10n,
  required List<HomeWidgetNotebookSummary> notebooks,
  required int firstWeekday,
  required String? Function(String source) localImage,
  DayBoundary boundary = DayBoundary.midnight,
}) {
  return <Map<String, Object?>>[
    for (final summary in notebooks)
      _notebook(
        summary,
        now: now,
        l10n: l10n,
        firstWeekday: firstWeekday,
        localImage: localImage,
        boundary: boundary,
      ),
  ];
}

Map<String, Object?> _notebook(
  HomeWidgetNotebookSummary summary, {
  required DateTime now,
  required AppLocalizations l10n,
  required int firstWeekday,
  required String? Function(String source) localImage,
  required DayBoundary boundary,
}) {
  final nb = summary.notebook;
  final coverPath = nb.coverPath == null ? null : localImage(nb.coverPath!);
  final color = nb.color;
  int? lightBg;
  int? lightFg;
  int? darkBg;
  int? darkFg;
  if (color != null) {
    final light = appColorSchemeFromSeed(Color(color), Brightness.light);
    final dark = appColorSchemeFromSeed(Color(color), Brightness.dark);
    lightBg = light.primaryContainer.toARGB32();
    lightFg = light.onPrimaryContainer.toARGB32();
    darkBg = dark.primaryContainer.toARGB32();
    darkFg = dark.onPrimaryContainer.toARGB32();
  }
  final goal = nb.payload.goal;
  Map<String, Object?>? goalJson;
  if (goal != null) {
    final progress = NotebookGoalProgress.compute(
      goal,
      summary.entryCreatedAts,
      now: now,
      firstWeekday: firstWeekday,
      boundary: boundary,
    );
    goalJson = <String, Object?>{
      'period': goal.period.name,
      'label': switch (goal.period) {
        NotebookGoalPeriod.day => l10n.homeWidgetNotebookGoalDay,
        NotebookGoalPeriod.week => l10n.homeWidgetNotebookGoalWeek,
        NotebookGoalPeriod.month => l10n.homeWidgetNotebookGoalMonth,
      },
      'shortLabel': switch (goal.period) {
        NotebookGoalPeriod.day => l10n.homeWidgetNotebookGoalShortDay(
          progress.current,
          progress.target,
        ),
        NotebookGoalPeriod.week => l10n.homeWidgetNotebookGoalShortWeek(
          progress.current,
          progress.target,
        ),
        NotebookGoalPeriod.month => l10n.homeWidgetNotebookGoalShortMonth(
          progress.current,
          progress.target,
        ),
      },
      'current': progress.current,
      'target': progress.target,
    };
  }
  final last = summary.lastEntryAt == null
      ? null
      : boundary.dayOf(summary.lastEntryAt!);
  return <String, Object?>{
    'id': nb.id,
    'name': nb.name,
    if (nb.payload.description.isNotEmpty) 'desc': nb.payload.description,
    'icon': 'nb_${nb.icon.name}',
    'cover': ?coverPath,
    'lightBg': ?lightBg,
    'lightFg': ?lightFg,
    'darkBg': ?darkBg,
    'darkFg': ?darkFg,
    'count': summary.entryCount,
    'countLabel': l10n.homeWidgetNotebookCount(summary.entryCount),
    if (last != null) ...<String, Object?>{
      'lastDate': homeWidgetDayKey(last),
      'lastDateLabel': l10n.formatMonthDay(last),
    },
    'goal': ?goalJson,
  };
}
