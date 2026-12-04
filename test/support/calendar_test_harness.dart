import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/services/app_service.dart';
import 'package:node_diary/core/services/settings_service.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/anniversaries/providers/anniversary_providers.dart';
import 'package:node_diary/ui/calendar/pages/calendar_page.dart';
import 'package:node_diary/ui/calendar/providers/calendar_diary_providers.dart';
import 'package:node_diary/ui/calendar/providers/day_mood_providers.dart';
import 'package:node_diary/ui/calendar/widgets/calendar_month_grid.dart';
import 'package:node_diary/ui/notebooks/providers/notebook_providers.dart';
import 'package:node_diary/ui/notebooks/viewmodels/notebook_view.dart';
import 'package:node_diary/ui/todos/providers/todo_habit_providers.dart';
import 'package:node_diary/ui/todos/providers/todo_providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'expressive_test_theme.dart';

/// 日历页组件测试脚手架：设置服务用真实实现（SharedPreferences mock），
/// 打点、当天日记、那年今日与纪念日用固定数据，不打开数据库；需要写库的
/// 测试经 [extraOverrides] 注入内存数据库。[notebooks] 非空时固定书架（筛选
/// 面板的日记本分组读它）；打开筛选面板而不注入数据库的测试须传它。
/// [dayMoods] 为固定的“这天的心情”；传 null 时不固定，读注入的数据库（设定、
/// 清除心情的测试用）。
///
/// 页宽默认 401.6：日历面板左右合计 25.6dp 内缩（卡片外 8、内 4、边框
/// 0.8），网格宽为整数 376，避免 PageView 在数千页后触发 SliverFillViewport
/// 的浮点精度断言；自定义 [width] 也要满足“减 25.6 为整数”（如窄屏用
/// 321.6）。宽窗口（≥ 600）
/// 的网格宽度由网格自己取整，任意宽度都可翻页。[height] 为窗口高度。
/// 主题与应用同源（[expressiveTestTheme]），[brightness] 用于明暗双跑。
Future<SettingsService> pumpCalendarPage(
  WidgetTester tester, {
  Locale locale = const Locale('zh'),
  Brightness brightness = Brightness.light,
  double width = 401.6,
  double height = 900,
  Map<String, Object> prefs = const <String, Object>{},
  List<DiaryCalendarMarker> markers = const <DiaryCalendarMarker>[],
  List<DiaryWithTags> Function(DateTime day)? dayDiaries,
  List<DiaryWithTags> onThisDay = const <DiaryWithTags>[],
  List<Tag> tags = const <Tag>[],
  List<Anniversary> anniversaries = const <Anniversary>[],
  Map<String, DiaryWithTags> linkedDiaries = const <String, DiaryWithTags>{},
  List<NotebookView>? notebooks,
  Map<DateTime, DayMood>? dayMoods = const <DateTime, DayMood>{},
  List<TodoRow> openTodos = const <TodoRow>[],
  List<TodoRow> completedTodos = const <TodoRow>[],
  List<TodoRow> habits = const <TodoRow>[],
  List<TodoCheckinRow> habitCheckins = const <TodoCheckinRow>[],
  List<Override> extraOverrides = const <Override>[],
}) async {
  tester.view.physicalSize = Size(width, height);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues(prefs);
  final settings = await SettingsService.create();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        settingsServiceProvider.overrideWith((ref) async => settings),
        calendarMonthMarkersProvider.overrideWith(
          (ref, month) => Stream.value(markers),
        ),
        calendarYearMarkersProvider.overrideWith(
          (ref, year) => Stream.value(markers),
        ),
        calendarRangeMarkersProvider.overrideWith(
          (ref, range) => Stream.value(markers),
        ),
        calendarDayDiariesProvider.overrideWith(
          (ref, day) =>
              Stream.value(dayDiaries?.call(day) ?? const <DiaryWithTags>[]),
        ),
        calendarOnThisDayProvider.overrideWith(
          (ref, day) => Stream.value(onThisDay),
        ),
        calendarMonthInlineImagesProvider.overrideWith(
          (ref, month) => Stream.value(const <String, String>{}),
        ),
        moodOptionsProvider.overrideWith(
          (ref) => Stream.value(SettingsService.defaultMoodOptions),
        ),
        diaryCardTagLimitProvider.overrideWith((ref) => Stream.value(2)),
        tagListProvider.overrideWith((ref) => Stream.value(tags)),
        anniversaryListProvider.overrideWith(
          (ref) => Stream.value(anniversaries),
        ),
        anniversaryLinkedDiaryProvider.overrideWith(
          (ref, diaryId) => Stream.value(linkedDiaries[diaryId]),
        ),
        if (notebooks != null)
          notebooksProvider.overrideWith((ref) => Stream.value(notebooks)),
        if (dayMoods != null)
          dayMoodsProvider.overrideWith((ref) => Stream.value(dayMoods)),
        // 待办只在功能开启时订阅；覆盖掉，免得打开真实数据库。
        openTodosProvider.overrideWith((ref) => Stream.value(openTodos)),
        completedTodosProvider.overrideWith(
          (ref) => Stream.value(completedTodos),
        ),
        todoListsProvider.overrideWith(
          (ref) => Stream.value(const <TodoListRow>[]),
        ),
        todoHabitRowsProvider.overrideWith((ref) => Stream.value(habits)),
        todoHabitCheckinsProvider.overrideWith(
          (ref) => Stream.value(habitCheckins),
        ),
        ...extraOverrides,
      ],
      child: MaterialApp(
        locale: locale,
        theme: expressiveTestTheme(brightness),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        // 与 Home 的真实装配一致，覆盖多个滚动控件共用路由存储的场景。
        home: const CalendarPage(key: PageStorageKey<String>('tab_calendar')),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return settings;
}

/// 测试用日记；[createdAt] 同时作为更新时间，[diaryId] 需在测试间唯一
/// （DiaryCardViewData 按 id + 更新时间缓存）。
DiaryWithTags calendarTestDiary(
  String diaryId,
  DateTime createdAt, {
  String title = '',
  String text = 'body',
  DateTime? capsuleUnlockAt,
}) {
  return DiaryWithTags(
    diary: Diary(
      id: diaryId.hashCode,
      diaryId: diaryId,
      title: title,
      content: '[{"insert":"$text\\n"}]',
      contentText: text,
      metadata: '{}',
      createdAt: createdAt,
      updatedAt: createdAt,
      isArchived: false,
      isPinned: false,
      capsuleLockedAt: capsuleUnlockAt == null ? null : createdAt,
      capsuleUnlockAt: capsuleUnlockAt,
      isDeleted: false,
    ),
    tags: const <Tag>[],
  );
}

/// 在月 / 周网格上左右滑一页（[forward] 为下一页）：手机页头没有翻月箭头，
/// 与用户的操作一致。[settle] 为 false 时只发出手势，由调用方逐帧推进。
Future<void> swipeCalendarPage(
  WidgetTester tester, {
  bool forward = true,
  bool settle = true,
}) async {
  await tester.fling(
    find.byType(CalendarMonthGrid),
    Offset(forward ? -300 : 300, 0),
    1500,
  );
  if (settle) await tester.pumpAndSettle();
}

/// 打开日历页头最右侧的“更多”（⋮）菜单。
Future<void> openCalendarMoreMenu(WidgetTester tester) async {
  final l10n = tester.element(find.byType(CalendarPage)).l10n;
  await tester.tap(find.byTooltip(l10n.autoT0125));
  await tester.pumpAndSettle();
}

/// 打开日历页头“更多”（⋮）菜单并点按指定条目。
Future<void> tapCalendarMoreAction(WidgetTester tester, String label) async {
  await openCalendarMoreMenu(tester);
  await tester.tap(find.text(label));
  await tester.pumpAndSettle();
}
