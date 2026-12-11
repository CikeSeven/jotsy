import 'package:flutter/material.dart';

import '../../../core/services/home_widgets/home_widget_content.dart';
import '../controllers/home_widget_studio_controller.dart';
import 'home_widget_anniversary_options.dart';
import 'home_widget_focus_options.dart';
import 'home_widget_glance_options.dart';
import 'home_widget_habits_options.dart';
import 'home_widget_mood_calendar_options.dart';
import 'home_widget_notebook_options.dart';
import 'home_widget_on_this_day_options.dart';
import 'home_widget_photo_options.dart';
import 'home_widget_quick_capture_options.dart';
import 'home_widget_quick_shortcut_options.dart';
import 'home_widget_recent_options.dart';
import 'home_widget_stats_options.dart';
import 'home_widget_time_progress_options.dart';
import 'home_widget_today_options.dart';
import 'home_widget_todo_options.dart';
import 'home_widget_week_options.dart';
import 'home_widget_year_pixels_options.dart';

/// 工作室「内容」标签页：按小组件种类分派到各自的选项（各自是一个可滚动
/// 列表——快速记录的动作要能拖动排序）。
class HomeWidgetContentTab extends StatelessWidget {
  const HomeWidgetContentTab({super.key, required this.controller});

  final HomeWidgetStudioController controller;

  @override
  Widget build(BuildContext context) {
    return switch (controller.content) {
      final QuickCaptureContent content => HomeWidgetQuickCaptureOptions(
        content: content,
        onChanged: controller.updateContent,
      ),
      final QuickShortcutContent content => HomeWidgetQuickShortcutOptions(
        content: content,
        onChanged: controller.updateContent,
      ),
      final NotebookWidgetContent content => HomeWidgetNotebookOptions(
        content: content,
        onChanged: controller.updateContent,
      ),
      final OnThisDayContent content => HomeWidgetOnThisDayOptions(
        content: content,
        onChanged: controller.updateContent,
      ),
      final RecentDiariesContent content => HomeWidgetRecentOptions(
        content: content,
        onChanged: controller.updateContent,
      ),
      final GlanceContent content => HomeWidgetGlanceOptions(
        content: content,
        onChanged: controller.updateContent,
      ),
      final TodayContent content => HomeWidgetTodayOptions(
        content: content,
        onChanged: controller.updateContent,
      ),
      final WeekContent content => HomeWidgetWeekOptions(
        content: content,
        onChanged: controller.updateContent,
      ),
      final TimeProgressContent content => HomeWidgetTimeProgressOptions(
        content: content,
        onChanged: controller.updateContent,
      ),
      final AnniversaryContent content => HomeWidgetAnniversaryOptions(
        content: content,
        onChanged: controller.updateContent,
      ),
      final MoodCalendarContent content => HomeWidgetMoodCalendarOptions(
        content: content,
        onChanged: controller.updateContent,
      ),
      final HabitsWidgetContent content => HomeWidgetHabitsOptions(
        content: content,
        onChanged: controller.updateContent,
      ),
      final TodoListContent content => HomeWidgetTodoOptions(
        content: content,
        onChanged: controller.updateContent,
      ),
      final FocusContent content => HomeWidgetFocusOptions(
        content: content,
        onChanged: controller.updateContent,
        onPreviewChanged: (FocusContent next) =>
            controller.updateContent(next, commit: false),
        onCommit: controller.commit,
      ),
      final WritingStatsContent content => HomeWidgetStatsOptions(
        content: content,
        onChanged: controller.updateContent,
        onPreviewChanged: (WritingStatsContent next) =>
            controller.updateContent(next, commit: false),
        onCommit: controller.commit,
      ),
      final YearPixelsContent content => HomeWidgetYearPixelsOptions(
        content: content,
        onChanged: controller.updateContent,
      ),
      final PhotoMemoriesContent content => HomeWidgetPhotoOptions(
        content: content,
        onChanged: controller.updateContent,
      ),
    };
  }
}
