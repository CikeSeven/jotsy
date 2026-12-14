// 快照里给原生用的文案与图标。
//
// 文案一律来自 ARB（随应用的界面语言，而不是系统语言）：原生不另存一份
// 翻译，只有启动器列表里的名称与描述是 Android 资源（docs/rules/home_widgets.md
// 「文案」）。带变量、要由原生在绘制时代入的文案导出为模板，变量位置写成
// `%s`（原生 `WidgetStrings.format`）；按日期变化的文案（几项待办）在今日
// 一节里逐日算好，原生不做复数。
//
// 图标导出字体族与码位，原生从应用自带的字体（flutter_assets）里画出同一个
// 字形，与应用内的 FontAwesome 图标完全一致。图标在这里以 const 引用，
// 发布构建的图标字体裁剪会保留这些字形。

import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../../core/database/app_database.dart' show DayMood;
import '../../../l10n/app_localizations.dart';
import '../../calendar/widgets/day_mood_face.dart' show dayMoodLabel;
import '../../notebooks/models/notebook_icon.dart';
import '../../todos/viewmodels/todo_habit_style.dart' show TodoHabitIcon;

String _twoArgTemplate(String formatted) =>
    formatted.replaceFirst('11111', '%1\$s').replaceFirst('22222', '%2\$s');

/// 原生取用的文案（键名与 `WidgetStrings.kt` 一致）。
Map<String, String> homeWidgetStringsOf(
  AppLocalizations l10n,
) => <String, String>{
  'greetingMorning': l10n.homeWidgetGreetingMorning,
  'greetingAfternoon': l10n.homeWidgetGreetingAfternoon,
  'greetingEvening': l10n.homeWidgetGreetingEvening,
  'greetingNight': l10n.homeWidgetGreetingNight,
  'quickPrompt': l10n.homeWidgetQuickPrompt,
  'actionWrite': l10n.homeWidgetQuickActionWrite,
  'actionCamera': l10n.homeWidgetQuickActionCamera,
  'actionVoice': l10n.homeWidgetQuickActionVoice,
  'actionTodo': l10n.homeWidgetQuickActionTodo,
  'actionCalendar': l10n.homeWidgetQuickActionCalendar,
  'actionSearch': l10n.homeWidgetQuickActionSearch,
  'actionBrowse': l10n.homeWidgetQuickActionBrowse,
  'actionHabit': l10n.homeWidgetQuickActionHabit,
  'actionFocus': l10n.homeWidgetQuickActionFocus,
  'actionMindMap': l10n.homeWidgetQuickActionMindMap,
  'actionAi': l10n.homeWidgetQuickActionAi,
  'shortcutStatusBrowse': l10n.homeWidgetShortcutStatusBrowse,
  'shortcutStatusSearch': l10n.homeWidgetShortcutStatusSearch,
  'shortcutStatusMindMap': l10n.homeWidgetShortcutStatusMindMap,
  'shortcutStatusAi': l10n.homeWidgetShortcutStatusAi,
  'shortcutStatusHabit': _twoArgTemplate(
    l10n.homeWidgetShortcutStatusHabit(11111, 22222),
  ),
  'shortcutStatusFocus': l10n
      .homeWidgetShortcutStatusFocus(11111)
      .replaceFirst('11111', '%s'),
  'todayNotWritten': l10n.homeWidgetTodayNotWritten,
  'yearProgress': l10n.homeWidgetYearProgress('%s'),
  'featureOff': l10n.homeWidgetFeatureOff,
  'openToUpdate': l10n.homeWidgetOpenToUpdate,
  'openToSetup': l10n.homeWidgetOpenToSetup,
  'isToday': l10n.anniversaryIsToday,
  'anniversaryTitle': l10n.anniversaryListTitle,
  'anniversaryEmpty': l10n.homeWidgetAnniversaryEmpty,
  'moodPrompt': l10n.homeWidgetTodayMoodPrompt,
  for (final mood in DayMood.values)
    'mood_${mood.name}': dayMoodLabel(l10n, mood),
  'monthPrevious': l10n.homeWidgetMonthPrevious,
  'monthNext': l10n.homeWidgetMonthNext,
  'todoViewToday': l10n.todoViewToday,
  'todoViewPlanned': l10n.todoViewPlanned,
  'todoViewAll': l10n.todoViewAll,
  'todoToday': l10n.todoDueToday,
  'todoTomorrow': l10n.todoDueTomorrow,
  'todoYesterday': l10n.todoDueYesterday,
  'todoOverdue': l10n.todoGroupOverdue,
  'todoEmptyToday': l10n.todoEmptyToday,
  'todoEmpty': l10n.todoEmptyList,
  'todoAllDone': l10n.todoHeroAllDone,
  'todoAdd': l10n.homeWidgetQuickActionTodo,
  'todoCheck': l10n.homeWidgetTodoCheck,
  'todoUncheck': l10n.homeWidgetTodoUncheck,
  'todosCompletedGroup': l10n.homeWidgetTodosCompletedGroup,
  'todosOpenAll': l10n.homeWidgetTodosOpenAll,
  'locked': l10n.homeWidgetLocked,
  'lockedHint': l10n.homeWidgetLockedHint,
  'lockedDetail': l10n.homeWidgetLockedDetail,
  'onThisDayTitle': l10n.homeWidgetKindOnThisDay,
  'onThisDayEmpty': l10n.homeWidgetOnThisDayEmpty,
  'entryPrevious': l10n.homeWidgetEntryPrevious,
  'entryNext': l10n.homeWidgetEntryNext,
  'writeOne': l10n.homeWidgetWriteOne,
  'recentTitle': l10n.homeWidgetKindRecentDiaries,
  'recentPinned': l10n.homeWidgetRecentPinned,
  'recentEmpty': l10n.homeWidgetRecentEmpty,
  // 没有标题也没有正文的日记（只有照片或录音）显示这句，与探索页一致。
  'untitled': l10n.autoT0186,
  'statsTitle': l10n.homeWidgetKindWritingStats,
  'statsMonthEntries': l10n.homeWidgetStatsMonthEntries,
  'statsMonthWords': l10n.homeWidgetStatsMonthWords,
  'statsYearEntries': l10n.homeWidgetStatsYearEntries,
  'statsMonthShort': l10n.homeWidgetStatsMonthShort,
  'statsMonthWordsShort': l10n.homeWidgetStatsMonthWordsShort,
  'statsYearShort': l10n.homeWidgetStatsYearShort,
  'statsTotalEntriesShort': l10n.homeWidgetStatsTotalEntriesShort,
  'statsTotalWordsShort': l10n.homeWidgetStatsTotalWordsShort,
  'statsWrittenDaysShort': l10n.homeWidgetStatsWrittenDaysShort,
  'statsMetricStreak': l10n.homeWidgetStatsMetricStreak,
  'statsMetricWrittenDays': l10n.homeWidgetStatsMetricWrittenDays,
  'statsMetricTotalEntries': l10n.homeWidgetStatsMetricTotalEntries,
  'statsMetricTotalWords': l10n.homeWidgetStatsMetricTotalWords,
  'statsMetricMonthEntries': l10n.homeWidgetStatsMetricMonthEntries,
  'statsMetricMonthWords': l10n.homeWidgetStatsMetricMonthWords,
  'statsMetricYearEntries': l10n.homeWidgetStatsMetricYearEntries,
  'statsUnitDays': l10n.homeWidgetStatsUnitDays,
  'statsUnitEntries': l10n.homeWidgetStatsUnitEntries,
  'statsUnitWords': l10n.homeWidgetStatsUnitWords,
  'statsMonthDelta': l10n.homeWidgetStatsMonthDelta('%s'),
  'statsMonthLabel': l10n.homeWidgetStatsMonthLabel,
  'statsNoEntriesYet': l10n.homeWidgetStatsNoEntriesYet,
  'statsHalfYear': l10n.homeWidgetStatsHalfYear,
  'statsBestLabel': l10n.homeWidgetStatsBestLabel,
  'statsRecordNew': l10n.homeWidgetStatsRecordNew,
  'statsRecordBeat': _twoArgTemplate(
    l10n.homeWidgetStatsRecordBeat(11111, 22222),
  ),
  'statsMonthlyGoal': l10n.homeWidgetStatsMonthlyGoal,
  'statsGoalProgress': _twoArgTemplate(
    l10n.homeWidgetStatsGoalProgress(11111, 22222),
  ),
  'statsWroteToday': l10n.homeWidgetStatsWroteToday,
  'statsNotYetToday': l10n.homeWidgetStatsNotYetToday,
  'photoTitle': l10n.homeWidgetKindPhotoMemories,
  'photoShuffle': l10n.homeWidgetPhotoShuffle,
  'photoEmpty': l10n.homeWidgetPhotoEmpty,
  'glanceTitle': l10n.homeWidgetKindGlance,
  'glanceStreakLabel': l10n.homeWidgetGlanceStreakLabel,
  'glanceTodoLabel': l10n.homeWidgetGlanceTodoLabel,
  'glanceMoodLabel': l10n.homeWidgetGlanceMoodLabel,
  'weekTitle': l10n.homeWidgetKindWeek,
  'weekNumber': l10n.homeWidgetWeekNumber(11111).replaceFirst('11111', '%s'),
  'yearPixelsTitle': l10n.homeWidgetYearPixelsTitle('%s'),
  'yearPixelsRecent13Weeks': l10n.homeWidgetYearPixelsRecent13Weeks,
  'yearPixelsSad': l10n.homeWidgetYearPixelsSad,
  'yearPixelsHappy': l10n.homeWidgetYearPixelsHappy,
  'focusTitle': l10n.homeWidgetFocusTitle,
  'focusStart': l10n.homeWidgetFocusStart,
  'focusStartShort': l10n.homeWidgetFocusStartShort,
  'focusRunning': l10n.homeWidgetFocusRunning,
  'focusBreak': l10n.homeWidgetFocusBreak,
  'focusPaused': l10n.homeWidgetFocusPaused,
  'focusEndsAt': l10n.homeWidgetFocusEndsAt('%s'),
  'focusEndShort': l10n.homeWidgetFocusEndShort,
  'focusRemainingMin': l10n
      .homeWidgetFocusRemainingMin(11111)
      .replaceFirst('11111', '%s'),
  'focusMinutesUnit': l10n.homeWidgetFocusMinutesUnit,
  'focusMinutesShort': l10n
      .homeWidgetFocusMinutesShort(11111)
      .replaceFirst('11111', '%s'),
  'focusSummary': l10n
      .homeWidgetFocusSummary(11111)
      .replaceFirst('11111', '%s'),
  'focusGoalRounds': _twoArgTemplate(
    l10n.homeWidgetFocusGoalRounds(11111, 22222),
  ),
  'focusEmpty': l10n.homeWidgetFocusEmpty,
  'habitsTitle': l10n.homeWidgetHabitsTitle,
  'habitsDoneSummary': _twoArgTemplate(
    l10n.homeWidgetHabitsDoneSummary(11111, 22222),
  ),
  'habitsAllDone': l10n.homeWidgetHabitsAllDone,
  'habitsStep': l10n.homeWidgetHabitsStep('%s'),
  'habitsDone': l10n.homeWidgetHabitsDone,
  'habitsRestToday': l10n.homeWidgetHabitsRestToday,
  'habitsOffToday': l10n.homeWidgetHabitsOffToday,
  'habitsEmptyTitle': l10n.homeWidgetHabitsEmptyTitle,
  'habitsEmptyHint': l10n.homeWidgetHabitsEmptyHint,
  'habitsNoDueToday': l10n.homeWidgetHabitsNoDueToday,
  'habitsWeekRate': l10n.homeWidgetHabitsWeekRate,
  'habitsLogAction': l10n.homeWidgetHabitsLogAction,
  'notebookTitle': l10n.homeWidgetKindNotebook,
  'notebookEmpty': l10n.homeWidgetNotebookEmpty,
  'notebookUpdated': l10n.homeWidgetNotebookUpdated('%s'),
  'notebookLastDate': l10n.homeWidgetNotebookLastDate('%s'),
  'timeProgressTitle': l10n.homeWidgetKindTimeProgress,
  'timeDay': l10n.homeWidgetTimeDay,
  'timeWeek': l10n.homeWidgetTimeWeek,
  'timeMonth': l10n.homeWidgetTimeMonth,
  'timeYear': l10n.homeWidgetTimeYear,
  'timePassed': l10n.homeWidgetTimePassed,
  'timePassedLabel': l10n.homeWidgetTimePassedLabel('%s'),
};

/// 一个图标：字体族在 `FontManifest.json` 里的键与码位。
Map<String, Object?> _icon(FaIconData icon) => <String, Object?>{
  'f': icon.fontPackage == null
      ? icon.fontFamily
      : 'packages/${icon.fontPackage}/${icon.fontFamily}',
  'c': icon.codePoint,
};

/// 原生取用的图标（键名与 `WidgetIcons.kt` 一致）。
Map<String, Object?> homeWidgetIcons() => <String, Object?>{
  'write': _icon(FontAwesomeIcons.penNib),
  'todo': _icon(FontAwesomeIcons.solidSquareCheck),
  'calendar': _icon(FontAwesomeIcons.solidCalendar),
  'search': _icon(FontAwesomeIcons.magnifyingGlass),
  'words': _icon(FontAwesomeIcons.featherPointed),
  'list': _icon(FontAwesomeIcons.listCheck),
  'leaf': _icon(FontAwesomeIcons.leaf),
  'anniversary': _icon(FontAwesomeIcons.solidHeart),
  'countdown': _icon(FontAwesomeIcons.solidFlag),
  'pin': _icon(FontAwesomeIcons.thumbtack),
  'previous': _icon(FontAwesomeIcons.angleLeft),
  'next': _icon(FontAwesomeIcons.angleRight),
  'unchecked': _icon(FontAwesomeIcons.circle),
  'checked': _icon(FontAwesomeIcons.solidCircleCheck),
  'check': _icon(FontAwesomeIcons.check),
  'plus': _icon(FontAwesomeIcons.plus),
  'repeat': _icon(FontAwesomeIcons.arrowsRotate),
  'camera': _icon(FontAwesomeIcons.camera),
  'voice': _icon(FontAwesomeIcons.microphone),
  'lock': _icon(FontAwesomeIcons.lock),
  'memory': _icon(FontAwesomeIcons.clockRotateLeft),
  'diary': _icon(FontAwesomeIcons.bookOpen),
  'tag': _icon(FontAwesomeIcons.hashtag),
  'stats': _icon(FontAwesomeIcons.chartSimple),
  'streak': _icon(FontAwesomeIcons.fire),
  'shuffle': _icon(FontAwesomeIcons.shuffle),
  'photo': _icon(FontAwesomeIcons.solidImages),
  'play': _icon(FontAwesomeIcons.play),
  'stopwatch': _icon(FontAwesomeIcons.stopwatch),
  'quoteLeft': _icon(FontAwesomeIcons.quoteLeft),
  'more': _icon(FontAwesomeIcons.ellipsisVertical),
  'book': _icon(FontAwesomeIcons.book),
  'hourglass': _icon(FontAwesomeIcons.hourglassHalf),
  'grid': _icon(FontAwesomeIcons.tableCells),
  'browse': _icon(FontAwesomeIcons.solidRectangleList),
  'habit': _icon(FontAwesomeIcons.solidCalendarCheck),
  'calendarCheck': _icon(FontAwesomeIcons.calendarCheck),
  'mindMap': _icon(FontAwesomeIcons.sitemap),
  'ai': _icon(FontAwesomeIcons.wandMagicSparkles),
  'moon': _icon(FontAwesomeIcons.solidMoon),
  'pause': _icon(FontAwesomeIcons.pause),
  'mug': _icon(FontAwesomeIcons.mugHot),
  for (final icon in NotebookIcon.values) 'nb_${icon.name}': _icon(icon.data),
  for (final icon in TodoHabitIcon.values)
    'habit_${icon.name}': _icon(icon.data),
};
