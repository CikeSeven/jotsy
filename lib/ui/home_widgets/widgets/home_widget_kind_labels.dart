// 小组件种类、分组与快速记录动作在应用内的名字与图标（小组件页、工作室共用）。

import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../../core/services/home_widgets/home_widget_content.dart';
import '../../../core/services/home_widgets/home_widget_kind.dart';
import '../../../l10n/app_localizations.dart';

String homeWidgetKindName(AppLocalizations l10n, HomeWidgetKind kind) =>
    switch (kind) {
      HomeWidgetKind.quickCapture => l10n.homeWidgetKindQuickCapture,
      HomeWidgetKind.quickShortcut => l10n.homeWidgetKindQuickShortcut,
      HomeWidgetKind.notebook => l10n.homeWidgetKindNotebook,
      HomeWidgetKind.onThisDay => l10n.homeWidgetKindOnThisDay,
      HomeWidgetKind.recentDiaries => l10n.homeWidgetKindRecentDiaries,
      HomeWidgetKind.glance => l10n.homeWidgetKindGlance,
      HomeWidgetKind.today => l10n.homeWidgetKindToday,
      HomeWidgetKind.week => l10n.homeWidgetKindWeek,
      HomeWidgetKind.timeProgress => l10n.homeWidgetKindTimeProgress,
      HomeWidgetKind.anniversary => l10n.homeWidgetKindAnniversary,
      HomeWidgetKind.moodCalendar => l10n.homeWidgetKindMoodCalendar,
      HomeWidgetKind.habits => l10n.homeWidgetKindHabits,
      HomeWidgetKind.todos => l10n.homeWidgetKindTodos,
      HomeWidgetKind.focus => l10n.homeWidgetKindFocus,
      HomeWidgetKind.writingStats => l10n.homeWidgetKindWritingStats,
      HomeWidgetKind.yearPixels => l10n.homeWidgetKindYearPixels,
      HomeWidgetKind.photoMemories => l10n.homeWidgetKindPhotoMemories,
    };

String homeWidgetKindDescription(
  AppLocalizations l10n,
  HomeWidgetKind kind,
) => switch (kind) {
  HomeWidgetKind.quickCapture => l10n.homeWidgetKindQuickCaptureDescription,
  HomeWidgetKind.quickShortcut => l10n.homeWidgetKindQuickShortcutDescription,
  HomeWidgetKind.notebook => l10n.homeWidgetKindNotebookDescription,
  HomeWidgetKind.onThisDay => l10n.homeWidgetKindOnThisDayDescription,
  HomeWidgetKind.recentDiaries => l10n.homeWidgetKindRecentDiariesDescription,
  HomeWidgetKind.glance => l10n.homeWidgetKindGlanceDescription,
  HomeWidgetKind.today => l10n.homeWidgetKindTodayDescription,
  HomeWidgetKind.week => l10n.homeWidgetKindWeekDescription,
  HomeWidgetKind.timeProgress => l10n.homeWidgetKindTimeProgressDescription,
  HomeWidgetKind.anniversary => l10n.homeWidgetKindAnniversaryDescription,
  HomeWidgetKind.moodCalendar => l10n.homeWidgetKindMoodCalendarDescription,
  HomeWidgetKind.habits => l10n.homeWidgetKindHabitsDescription,
  HomeWidgetKind.todos => l10n.homeWidgetKindTodosDescription,
  HomeWidgetKind.focus => l10n.homeWidgetKindFocusDescription,
  HomeWidgetKind.writingStats => l10n.homeWidgetKindWritingStatsDescription,
  HomeWidgetKind.yearPixels => l10n.homeWidgetKindYearPixelsDescription,
  HomeWidgetKind.photoMemories => l10n.homeWidgetKindPhotoMemoriesDescription,
};

FaIconData homeWidgetKindIcon(HomeWidgetKind kind) => switch (kind) {
  HomeWidgetKind.quickCapture => FontAwesomeIcons.penNib,
  HomeWidgetKind.quickShortcut => FontAwesomeIcons.bolt,
  HomeWidgetKind.notebook => FontAwesomeIcons.book,
  HomeWidgetKind.onThisDay => FontAwesomeIcons.clockRotateLeft,
  HomeWidgetKind.recentDiaries => FontAwesomeIcons.bookOpen,
  HomeWidgetKind.glance => FontAwesomeIcons.tableCells,
  HomeWidgetKind.today => FontAwesomeIcons.solidCalendar,
  HomeWidgetKind.week => FontAwesomeIcons.calendarWeek,
  HomeWidgetKind.timeProgress => FontAwesomeIcons.hourglassHalf,
  HomeWidgetKind.anniversary => FontAwesomeIcons.heart,
  HomeWidgetKind.moodCalendar => FontAwesomeIcons.faceSmile,
  HomeWidgetKind.habits => FontAwesomeIcons.solidCalendarCheck,
  HomeWidgetKind.todos => FontAwesomeIcons.solidSquareCheck,
  HomeWidgetKind.focus => FontAwesomeIcons.stopwatch,
  HomeWidgetKind.writingStats => FontAwesomeIcons.chartSimple,
  HomeWidgetKind.yearPixels => FontAwesomeIcons.calendarDays,
  HomeWidgetKind.photoMemories => FontAwesomeIcons.solidImages,
};

String homeWidgetGroupName(AppLocalizations l10n, HomeWidgetGroup group) =>
    switch (group) {
      HomeWidgetGroup.capture => l10n.homeWidgetGroupCapture,
      HomeWidgetGroup.time => l10n.homeWidgetGroupTime,
      HomeWidgetGroup.todos => l10n.homeWidgetGroupTodos,
      HomeWidgetGroup.stats => l10n.homeWidgetGroupStats,
    };

String quickCaptureActionName(
  AppLocalizations l10n,
  QuickCaptureAction action,
) => switch (action) {
  QuickCaptureAction.write => l10n.homeWidgetQuickActionWrite,
  QuickCaptureAction.camera => l10n.homeWidgetQuickActionCamera,
  QuickCaptureAction.voice => l10n.homeWidgetQuickActionVoice,
  QuickCaptureAction.todo => l10n.homeWidgetQuickActionTodo,
  QuickCaptureAction.calendar => l10n.homeWidgetQuickActionCalendar,
  QuickCaptureAction.search => l10n.homeWidgetQuickActionSearch,
  QuickCaptureAction.browse => l10n.homeWidgetQuickActionBrowse,
  QuickCaptureAction.habit => l10n.homeWidgetQuickActionHabit,
  QuickCaptureAction.focus => l10n.homeWidgetQuickActionFocus,
  QuickCaptureAction.mindMap => l10n.homeWidgetQuickActionMindMap,
  QuickCaptureAction.ai => l10n.homeWidgetQuickActionAi,
};

FaIconData quickCaptureActionIcon(QuickCaptureAction action) =>
    switch (action) {
      QuickCaptureAction.write => FontAwesomeIcons.penNib,
      QuickCaptureAction.camera => FontAwesomeIcons.camera,
      QuickCaptureAction.voice => FontAwesomeIcons.microphone,
      QuickCaptureAction.todo => FontAwesomeIcons.solidSquareCheck,
      QuickCaptureAction.calendar => FontAwesomeIcons.solidCalendar,
      QuickCaptureAction.search => FontAwesomeIcons.magnifyingGlass,
      QuickCaptureAction.browse => FontAwesomeIcons.solidRectangleList,
      QuickCaptureAction.habit => FontAwesomeIcons.solidCalendarCheck,
      QuickCaptureAction.focus => FontAwesomeIcons.play,
      QuickCaptureAction.mindMap => FontAwesomeIcons.sitemap,
      QuickCaptureAction.ai => FontAwesomeIcons.wandMagicSparkles,
    };
