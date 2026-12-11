// 桌面小组件的快照：原生绘制所需的一切，一份 JSON（docs/rules/home_widgets.md
// 「快照」有逐字段说明）。
//
// 输入：当前时刻、界面语言、主题色、功能开关、应用锁、小组件设置与桌面上的
// 实例，加上经 [HomeWidgetDataSource] 读到的数据。输出：可直接 jsonEncode 的
// Map。无副作用。
//
// 各数据节只为用得到的种类计算（[HomeWidgetSnapshotInput.kinds]）：桌面上
// 有的，加上小组件页打开期间要预览的全部种类。快照不含构建时刻以外的
// 易变字段，同样的输入得到同样的 JSON，调用方据此跳过没有变化的写入
// （`HomeWidgetSyncController`）。
//
// 应用锁开着时（[HomeWidgetSnapshotInput.appLocked]）涉及日记内容的四节
// （`diaries`、`onThisDay`、`recent`、`photos`）一概不算、不写，原生按 `redacted` 显示
// 锁定占位；写作统计不是日记内容，照常写。

import 'package:intl/date_symbol_data_local.dart';

import '../../../core/database/app_database.dart' show DayMood;
import '../../../core/services/home_widgets/home_widget_content.dart';
import '../../../core/services/home_widgets/home_widget_kind.dart';
import '../../../core/services/home_widgets/home_widget_settings.dart';
import 'home_widget_anniversary_section.dart';
import 'home_widget_data_source.dart';
import 'home_widget_focus_section.dart';
import 'home_widget_habits_section.dart';
import 'home_widget_month_section.dart';
import 'home_widget_native_config.dart';
import 'home_widget_notebook_section.dart';
import 'home_widget_palette.dart';
import 'home_widget_plurals.dart';
import 'home_widget_snapshot_diaries.dart';
import 'home_widget_snapshot_input.dart';
import 'home_widget_snapshot_stats.dart';
import 'home_widget_snapshot_strings.dart';
import 'home_widget_today_section.dart';
import 'home_widget_todos_section.dart';
import 'home_widget_year_moods_section.dart';

export 'home_widget_snapshot_input.dart';

/// 快照格式版本；原生遇到更高的版本时仍按认得的字段尽量绘制。
const int kHomeWidgetSnapshotVersion = 2;

/// 应用自带的展示字体（大数字与日期用），原生经 `FontManifest.json` 取用。
const String kHomeWidgetDisplayFont = 'HarmonyOSSansSC';

class HomeWidgetSnapshotBuilder {
  const HomeWidgetSnapshotBuilder(this.data);

  final HomeWidgetDataSource data;

  Future<Map<String, Object?>> build(HomeWidgetSnapshotInput input) async {
    final l10n = input.l10n;
    // 星期、月份按界面语言格式化（intl）。应用里 MaterialApp 的本地化已加载过
    // 这份数据，后台 isolate 里没有：自己加载一次（已加载时立即返回）。
    await initializeDateFormatting(l10n.localeName);
    final kinds = input.kinds;
    final firstWeekday = homeWidgetFirstWeekday(
      input.weekStart,
      l10n.localeName,
    );
    final hasQuick =
        kinds.contains(HomeWidgetKind.quickCapture) ||
        kinds.contains(HomeWidgetKind.quickShortcut);
    final needsWritable =
        hasQuick ||
        kinds.contains(HomeWidgetKind.recentDiaries) ||
        kinds.contains(HomeWidgetKind.notebook);
    final needsRecent =
        kinds.contains(HomeWidgetKind.recentDiaries) ||
        kinds.contains(HomeWidgetKind.photoMemories);
    final nativeContext = HomeWidgetNativeContext(
      features: input.features,
      aiHubAvailable: input.aiHubAvailable,
      languageCode: l10n.localeName,
      writableNotebooks: needsWritable
          ? await data.writableNotebooks()
          : const <String, String>{},
      writableNotebookChapters: hasQuick
          ? await data.writableNotebookChapters()
          : const <String, Set<String>>{},
      readableNotebooks: needsRecent
          ? await data.readableNotebooks()
          : const <String, String>{},
      tagNames: needsRecent ? await data.tagNames() : const <String>{},
    );
    final instances = <String, Object?>{};
    final styles = [
      for (final widget in input.installed)
        input.settings.instanceFor(widget.widgetId, widget.kind).style,
      for (final pin in input.settings.pending) pin.instance.style,
    ];
    for (final widget in input.installed) {
      instances['${widget.widgetId}'] = homeWidgetNativeConfig(
        input.settings.instanceFor(widget.widgetId, widget.kind),
        nativeContext,
      );
    }
    final needsMoods =
        kinds.contains(HomeWidgetKind.today) ||
        kinds.contains(HomeWidgetKind.glance) ||
        kinds.contains(HomeWidgetKind.week) ||
        kinds.contains(HomeWidgetKind.moodCalendar) ||
        kinds.contains(HomeWidgetKind.yearPixels);
    final dayMoods = needsMoods
        ? await data.dayMoods()
        : const <String, DayMood>{};
    final needsToday =
        kinds.contains(HomeWidgetKind.today) ||
        hasQuick ||
        kinds.contains(HomeWidgetKind.glance) ||
        kinds.contains(HomeWidgetKind.week) ||
        kinds.contains(HomeWidgetKind.timeProgress);
    final needsCalendar =
        (kinds.contains(HomeWidgetKind.moodCalendar) ||
            kinds.contains(HomeWidgetKind.week)) &&
        input.features.calendar;
    final needsYearMoods =
        kinds.contains(HomeWidgetKind.yearPixels) && input.features.calendar;
    final needsAnniversaries =
        (kinds.contains(HomeWidgetKind.anniversary) ||
            kinds.contains(HomeWidgetKind.glance)) &&
        input.features.anniversariesEnabled;
    final needsTodos =
        (kinds.contains(HomeWidgetKind.todos) ||
            kinds.contains(HomeWidgetKind.glance) ||
            hasQuick) &&
        input.features.todos;
    final needsHabits =
        (kinds.contains(HomeWidgetKind.habits) || hasQuick) &&
        input.features.todos;
    final needsStats =
        (kinds.contains(HomeWidgetKind.writingStats) ||
            kinds.contains(HomeWidgetKind.glance)) &&
        input.features.explore;
    final needsFocus =
        (kinds.contains(HomeWidgetKind.focus) || hasQuick) &&
        input.features.todoFocusEnabled;
    final needsNotebooks =
        kinds.contains(HomeWidgetKind.notebook) &&
        input.features.notebooks &&
        !input.appLocked;
    final diarySections = input.appLocked
        ? const <String, Object?>{}
        : await buildHomeWidgetDiarySections(data, input, nativeContext);
    final diaryBoundary = input.diaryDayBoundary;
    final todoBoundary = input.todoDayBoundary;
    final diaryToday = diaryBoundary.dayOf(input.now);
    final todoToday = todoBoundary.dayOf(input.now);
    return <String, Object?>{
      'v': kHomeWidgetSnapshotVersion,
      'locale': l10n.localeName,
      'redacted': input.appLocked,
      'displayFont': kHomeWidgetDisplayFont,
      if (diaryBoundary.startHour > 0)
        'diaryDayStartHour': diaryBoundary.startHour,
      if (todoBoundary.startHour > 0)
        'todoDayStartHour': todoBoundary.startHour,
      'palettes': homeWidgetPalettesFor(input.appSeed, styles),
      'strings': homeWidgetStringsOf(l10n),
      'plurals': homeWidgetPluralsOf(l10n),
      'icons': homeWidgetIcons(),
      'instances': instances,
      'defaults': <String, Object?>{
        for (final kind in HomeWidgetKind.values)
          kind.id: homeWidgetNativeConfig(
            HomeWidgetInstance.defaultsFor(kind),
            nativeContext,
          ),
      },
      // 快速记录、今日速览、本周、时光进度也取这一节（逐日预算的日期文字）。
      if (needsToday)
        'today': buildHomeWidgetTodaySection(
          now: diaryToday,
          l10n: l10n,
          todoDueDates: input.features.todos
              ? await data.openTodoDueDates()
              : const <String?>[],
          todayWords: await data.wordsOn(diaryToday, boundary: diaryBoundary),
          dayMoods: dayMoods,
          firstWeekday: firstWeekday,
        ),
      if (needsAnniversaries)
        'anniversaries': buildHomeWidgetAnniversaries(
          now: diaryToday,
          l10n: l10n,
          rows: await data.anniversaries(),
        ),
      if (needsTodos)
        'todos': buildHomeWidgetTodosSection(
          now: input.now,
          l10n: l10n,
          open: await data.openTodos(),
          completed: await data.completedTodos(),
          lists: await data.todoLists(),
          boundary: todoBoundary,
        ),
      if (needsHabits)
        'habits': buildHomeWidgetHabitsSection(
          now: input.now,
          l10n: l10n,
          appSeed: input.appSeed,
          habits: await data.todoHabits(),
          checkins: await data.todoCheckins(),
          boundary: todoBoundary,
          priorityHabitIds: <String>{
            for (final content in input.usedContents)
              if (content is HabitsWidgetContent &&
                  content.mode == HabitsWidgetMode.single &&
                  content.habitId != null &&
                  content.habitId!.isNotEmpty)
                content.habitId!,
          },
        ),
      if (needsCalendar)
        'calendar': buildHomeWidgetMonthSection(
          now: input.now,
          l10n: l10n,
          markers: await data.markersBetween(
            homeWidgetMonthRange(input.now, boundary: diaryBoundary).$1,
            homeWidgetMonthRange(input.now, boundary: diaryBoundary).$2,
          ),
          dayMoods: dayMoods,
          moodOptions: input.moodOptions,
          weekStart: input.weekStart,
          boundary: diaryBoundary,
        ),
      if (needsYearMoods)
        'yearMoods': buildHomeWidgetYearMoodsSection(
          now: input.now,
          l10n: l10n,
          markers: await data.markersBetween(
            homeWidgetYearRange(
              input.now,
              boundary: diaryBoundary,
              firstWeekday: firstWeekday,
            ).$1,
            homeWidgetYearRange(
              input.now,
              boundary: diaryBoundary,
              firstWeekday: firstWeekday,
            ).$2,
          ),
          dayMoods: dayMoods,
          moodOptions: input.moodOptions,
          weekStart: input.weekStart,
          boundary: diaryBoundary,
        ),
      if (needsStats) 'stats': await buildHomeWidgetStats(data, input),
      if (needsFocus)
        'focus': buildHomeWidgetFocusSection(
          now: input.now,
          logicalToday: todoToday,
          l10n: l10n,
          sessions: await data.focusSessionsOn(
            todoToday,
            boundary: todoBoundary,
          ),
          activeRun: input.activeFocusRun,
          boundary: todoBoundary,
        ),
      if (needsNotebooks)
        'notebooks': buildHomeWidgetNotebooksSection(
          now: input.now,
          l10n: l10n,
          notebooks: await data.writableNotebookDetails(),
          firstWeekday: firstWeekday,
          localImage: data.localImage,
          boundary: diaryBoundary,
        ),
      ...diarySections,
    };
  }
}
