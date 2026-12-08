import 'dart:convert';
import 'dart:ui' show Color, Locale;

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/services/app_features.dart';
import 'package:node_diary/core/services/day_start_settings.dart';
import 'package:node_diary/core/services/home_widgets/home_widget_gateway.dart';
import 'package:node_diary/core/services/home_widgets/home_widget_kind.dart';
import 'package:node_diary/core/services/home_widgets/home_widget_settings.dart';
import 'package:node_diary/core/services/settings_service.dart';
import 'package:node_diary/l10n/app_localizations_gen.dart';
import 'package:node_diary/ui/calendar/viewmodels/calendar_day_agenda.dart';
import 'package:node_diary/ui/calendar/viewmodels/calendar_day_summary.dart';
import 'package:node_diary/ui/diaries/models/diary_card_style/diary_card_style.dart';
import 'package:node_diary/ui/diaries/models/publish_time.dart';
import 'package:node_diary/ui/diaries/viewmodels/diary_card_date_formatter.dart';
import 'package:node_diary/ui/explore/controllers/explore_page_controller.dart';
import 'package:node_diary/ui/explore/models/explore_module_options.dart';
import 'package:node_diary/ui/home_widgets/controllers/home_widget_refresh_plan.dart';
import 'package:node_diary/ui/home_widgets/viewmodels/home_widget_snapshot_builder.dart';
import 'package:node_diary/ui/todos/viewmodels/todo_focus_today.dart';
import 'package:node_diary/ui/todos/viewmodels/todo_habit_calendar.dart';

import '../../support/fake_home_widget_data.dart';

void main() {
  const cutoff4 = DayBoundary(
    startHour: 4,
    timeDisplay: DayStartTimeDisplay.extended24,
  );
  const cutoff4NextDay = DayBoundary(
    startHour: 4,
    timeDisplay: DayStartTimeDisplay.nextDay,
  );
  final zh = lookupAppLocalizations(const Locale('zh'));

  group('resolvePublishAt with shifted day boundary', () {
    test(
      'keeps now for logical today and offsets overnight backdated entries',
      () {
        final nowOvernight = DateTime(2026, 12, 9, 1, 30, 15);
        // 逻辑今天是 12 月 8 日，请求 12-08 直接取 now。
        expect(
          resolvePublishAt(
            DateTime(2026, 12, 8),
            now: nowOvernight,
            boundary: cutoff4,
          ),
          nowOvernight,
        );

        // 凌晨 01:30 补写 12-05：物理日期顺延到 12-06 01:30，其逻辑日精确落回 12-05。
        final backdated = resolvePublishAt(
          DateTime(2026, 12, 5),
          now: nowOvernight,
          boundary: cutoff4,
        );
        expect(backdated, DateTime(2026, 12, 6, 1, 30, 15));
        expect(cutoff4.dayOf(backdated), DateTime(2026, 12, 5));

        // 请求未来日期夹紧到 now。
        expect(
          resolvePublishAt(
            DateTime(2026, 12, 10),
            now: nowOvernight,
            boundary: cutoff4,
          ),
          nowOvernight,
        );
      },
    );
  });

  group('DiaryCardDateFormatter overnight display', () {
    test(
      'formats overnight date on logical day with extended24 or nextDay clock',
      () {
        final created = DateTime(2026, 12, 9, 1, 30);
        final now = DateTime(2026, 12, 9, 2, 0);

        final extended = DiaryCardDateFormatter.format(
          l10n: zh,
          format: DiaryCardDateFormat.eyebrow,
          showWeekday: false,
          showTime: true,
          date: created,
          now: now,
          boundary: cutoff4,
        );
        expect(extended, contains('12月8日'));
        expect(extended, contains('25:30'));

        final nextDay = DiaryCardDateFormatter.format(
          l10n: zh,
          format: DiaryCardDateFormat.eyebrow,
          showWeekday: false,
          showTime: true,
          date: created,
          now: now,
          boundary: cutoff4NextDay,
        );
        expect(nextDay, contains('12月8日'));
        expect(nextDay, contains('次日 01:30'));
      },
    );
  });

  group('Calendar grouping and agenda sorting across midnight', () {
    test(
      'buckets overnight markers to previous day and sorts 01:30 after 23:30',
      () {
        final night = DateTime(2026, 12, 8, 23, 30);
        final overnight = DateTime(2026, 12, 9, 1, 30);
        final grouped = CalendarDaySummary.groupByDay(
          <DiaryCalendarMarker>[
            DiaryCalendarMarker(
              diaryId: 'd1',
              createdAt: night,
              wordCount: 100,
            ),
            DiaryCalendarMarker(
              diaryId: 'd2',
              createdAt: overnight,
              wordCount: 200,
            ),
          ],
          now: DateTime(2026, 12, 9, 2, 0),
          moodOptions: SettingsService.defaultMoodOptions,
          boundary: cutoff4,
        );
        expect(grouped.keys, <DateTime>[DateTime(2026, 12, 8)]);
        expect(grouped[DateTime(2026, 12, 8)]!.entryCount, 2);
        expect(grouped[DateTime(2026, 12, 8)]!.wordCount, 300);

        DiaryWithTags makeDiary(String id, DateTime createdAt) => DiaryWithTags(
          diary: Diary(
            id: id.hashCode,
            diaryId: id,
            title: id,
            content: '[]',
            contentText: '',
            metadata: '{}',
            isPinned: false,
            isArchived: false,
            isDeleted: false,
            createdAt: createdAt,
            updatedAt: createdAt,
          ),
          tags: const <Tag>[],
        );

        final agenda = CalendarDayAgenda.build(
          diaries: <DiaryWithTags>[
            makeDiary('overnight', overnight),
            makeDiary('night', night),
          ],
          diaryBoundary: cutoff4,
        );
        final ids = agenda.timed
            .map((item) => (item as CalendarAgendaDiary).diary.diary.diaryId)
            .toList();
        expect(ids, <String>['night', 'overnight']);
      },
    );
  });

  group('Explore on-this-day with shifted boundary', () {
    test('matches overnight entry on its logical month-day', () {
      const controller = ExplorePageController();
      final overviews = <ExploreDiaryOverview>[
        ExploreDiaryOverview(
          diaryId: 'overnight-last-year',
          title: '深夜记录',
          contentText: '睡前写下',
          metadata: '{}',
          createdAt: DateTime(2025, 12, 9, 1, 30),
          updatedAt: DateTime(2025, 12, 9, 1, 30),
          tags: const <Tag>[],
        ),
      ];

      final onDec8 = controller.pickOnThisDayList(
        overviews,
        now: DateTime(2026, 12, 8, 22, 0),
        l10n: zh,
        match: ExploreOnThisDayMatch.sameDay,
        boundary: cutoff4,
      );
      expect(onDec8.map((e) => e.diaryId), <String>['overnight-last-year']);

      final onDec9 = controller.pickOnThisDayList(
        overviews,
        now: DateTime(2026, 12, 9, 10, 0),
        l10n: zh,
        match: ExploreOnThisDayMatch.sameDay,
        boundary: cutoff4,
      );
      expect(onDec9, isEmpty);
    });
  });

  group('Smart notebook date rules in SQLite with shifted boundary', () {
    late AppDatabase db;
    final titles = <String, String>{};

    setUp(() {
      titles.clear();
      db = AppDatabase.forTesting(NativeDatabase.memory());
    });
    tearDown(() => db.close());

    Future<void> addDiary(String title, DateTime createdAt) async {
      final id = await db.createDiary(
        title: title,
        contentDocJson: jsonEncode(<Object?>[
          <String, Object?>{'insert': '$title\n'},
        ]),
        contentText: title,
        metadataJson: '{}',
        createdAtOverride: createdAt,
      );
      titles[id] = title;
    }

    Future<Set<String>> query(
      List<NotebookRule> rules, {
      required DateTime now,
      required DayBoundary boundary,
    }) async {
      final ids = await db.getActiveDiaryIds(
        scope: DiarySmartScope(
          notebookId: 'smart',
          predicate: compileNotebookRules(
            NotebookRuleSet(rules: rules),
            now: now,
            boundary: boundary,
          ),
        ),
      );
      return <String>{for (final id in ids) titles[id]!};
    }

    test(
      'handles between, thisYear, monthEveryYear and dayEveryYear across cutoff',
      () async {
        // 2026-01-01 02:00 在 04:00 分界下属于 2025-12-31。
        await addDiary('ny-overnight', DateTime(2026, 1, 1, 2, 0));
        // 2026-01-01 04:00 属于 2026-01-01。
        await addDiary('ny-morning', DateTime(2026, 1, 1, 4, 0));
        // 2025-12-09 01:30 属于 2025-12-08。
        await addDiary('dec8-overnight', DateTime(2025, 12, 9, 1, 30));

        final now = DateTime(2026, 12, 9, 1, 0); // 逻辑今天 2026-12-08

        expect(
          await query(
            const <NotebookRule>[NotebookDateRule.thisYear()],
            now: now,
            boundary: cutoff4,
          ),
          <String>{'ny-morning'},
        );
        expect(
          await query(
            <NotebookRule>[
              NotebookDateRule.between(
                DateTime(2025, 12, 31),
                DateTime(2025, 12, 31),
              ),
            ],
            now: now,
            boundary: cutoff4,
          ),
          <String>{'ny-overnight'},
        );
        expect(
          await query(
            <NotebookRule>[NotebookDateRule.monthEveryYear(12)],
            now: now,
            boundary: cutoff4,
          ),
          <String>{'ny-overnight', 'dec8-overnight'},
        );
        expect(
          await query(
            const <NotebookRule>[NotebookDateRule.dayEveryYear()],
            now: now,
            boundary: cutoff4,
          ),
          <String>{'dec8-overnight'},
        );
      },
    );
  });

  group('Todos focus and habits with shifted boundary', () {
    test(
      'attributes overnight focus session to previous logical day and streak',
      () {
        final rows = <TodoFocusRow>[
          TodoFocusRow(
            id: 1,
            sessionId: 's1',
            todoId: null,
            startedAt: DateTime(2026, 12, 7, 21, 0),
            endedAt: DateTime(2026, 12, 7, 21, 25),
            plannedSeconds: 1500,
            focusedSeconds: 1500,
            outcome: TodoFocusOutcome.completed.name,
            metadata: '{}',
          ),
          TodoFocusRow(
            id: 2,
            sessionId: 's2',
            todoId: null,
            startedAt: DateTime(2026, 12, 9, 1, 30),
            endedAt: DateTime(2026, 12, 9, 1, 55),
            plannedSeconds: 1500,
            focusedSeconds: 1500,
            outcome: TodoFocusOutcome.completed.name,
            metadata: '{}',
          ),
        ];
        final summary = TodoFocusToday.build(
          rows,
          DateTime(2026, 12, 8),
          boundary: cutoff4,
        );
        expect(summary.sessions, 1);
        expect(summary.seconds, 1500);
        expect(summary.streakDays, 2);
      },
    );

    test('records extended minute for overnight habit goal completion', () {
      final habitRow = TodoRow(
        id: 1,
        todoId: 'h1',
        title: '喝水',
        note: '',
        priority: 0,
        reminders: '[]',
        steps: '[]',
        sortOrder: 0,
        metadata: '{}',
        createdAt: DateTime(2026, 12, 1),
        updatedAt: DateTime(2026, 12, 1),
        habit: TodoHabit(
          kind: TodoHabitKind.check,
          goal: 1,
          mode: TodoHabitGoalMode.atLeast,
          period: TodoHabitPeriod.day,
        ).encode(),
      );
      final checkin = TodoCheckinRow(
        id: 1,
        checkinId: 'c1',
        todoId: 'h1',
        day: '2026-12-08',
        value: 1,
        kind: 'log',
        metadata: '{}',
        createdAt: DateTime(2026, 12, 9, 1, 30),
      );
      final index = TodoHabitCalendarIndex.build(
        habits: <TodoRow>[habitRow],
        checkins: <TodoCheckinRow>[checkin],
        boundary: cutoff4,
      );
      final moments = index.momentsOn(DateTime(2026, 12, 8));
      expect(moments.length, 1);
      expect(moments.first.minute, 25 * 60 + 30);
    });
  });

  group('Home widget snapshot and redraw plan with shifted boundaries', () {
    test(
      'serializes active day start hours and schedules cutoff redraws',
      () async {
        final now = DateTime(2026, 12, 9, 1, 30);
        final snapshot = await HomeWidgetSnapshotBuilder(FakeHomeWidgetData())
            .build(
              HomeWidgetSnapshotInput(
                now: now,
                l10n: zh,
                settings: HomeWidgetSettings.empty,
                installed: const <InstalledHomeWidget>[
                  InstalledHomeWidget(widgetId: 1, kind: HomeWidgetKind.today),
                  InstalledHomeWidget(widgetId: 2, kind: HomeWidgetKind.todos),
                ],
                kinds: const <HomeWidgetKind>{
                  HomeWidgetKind.today,
                  HomeWidgetKind.todos,
                },
                features: const AppFeatures(todos: true),
                appSeed: const Color(
                  SettingsService.defaultThemeSeedColorValue,
                ),
                appLocked: false,
                diaryDayBoundary: cutoff4,
                todoDayBoundary: DayBoundary.midnight,
              ),
            );
        expect(snapshot['diaryDayStartHour'], 4);
        expect(snapshot.containsKey('todoDayStartHour'), isFalse);

        // 日记小组件在 04:00:05 重画；待办保持 00:00:05；今日速览兼顾两个分界。
        final todayRedraws = homeWidgetRedrawTimes(
          HomeWidgetKind.today,
          now,
          diaryBoundary: cutoff4,
          todoBoundary: DayBoundary.midnight,
        );
        expect(todayRedraws.first, DateTime(2026, 12, 9, 4, 0, 5));

        final todoRedraws = homeWidgetRedrawTimes(
          HomeWidgetKind.todos,
          now,
          diaryBoundary: cutoff4,
          todoBoundary: DayBoundary.midnight,
        );
        expect(todoRedraws.first, DateTime(2026, 12, 10, 0, 0, 5));

        final glanceRedraws = homeWidgetRedrawTimes(
          HomeWidgetKind.glance,
          now,
          diaryBoundary: cutoff4,
          todoBoundary: DayBoundary.midnight,
        );
        expect(glanceRedraws.take(2).toList(), <DateTime>[
          DateTime(2026, 12, 9, 4, 0, 5),
          DateTime(2026, 12, 10, 0, 0, 5),
        ]);
      },
    );
  });
}
