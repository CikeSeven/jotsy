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
import 'package:node_diary/core/services/todo_reminders/todo_digest_planner.dart';
import 'package:node_diary/core/services/todo_reminders/todo_habit_reminder_planner.dart';
import 'package:node_diary/l10n/app_localizations_gen.dart';
import 'package:node_diary/ui/calendar/providers/calendar_diary_providers.dart';
import 'package:node_diary/ui/calendar/viewmodels/calendar_day_agenda.dart';
import 'package:node_diary/ui/calendar/viewmodels/calendar_day_summary.dart';
import 'package:node_diary/ui/diaries/controllers/diary_day_photos_controller.dart';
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

    test(
      'keeps backdated logical day intact across DST spring-forward gap',
      () {
        // 在 America/New_York 时区下 2026-03-08 02:30 会跳到 03:30，跨越 03:00 分界；
        // 无论运行环境是否在 DST 时区，结果都必须严格落回目标逻辑日 2026-03-07。
        const cutoff3 = DayBoundary(startHour: 3);
        final resolved = resolvePublishAt(
          DateTime(2026, 3, 7),
          now: DateTime(2026, 3, 10, 2, 30),
          boundary: cutoff3,
        );
        expect(cutoff3.dayOf(resolved), DateTime(2026, 3, 7));
        expect(resolved.isAfter(DateTime(2026, 3, 10, 2, 30)), isFalse);
      },
    );
  });

  group(
    'DiaryDayPhotosController distinguishes midnight timestamps and logical days',
    () {
      test(
        'shifts real 00:00 timestamp to previous logical day while preserving logical day input',
        () {
          final nowOvernight = DateTime(2026, 12, 9, 1, 0); // 逻辑今天 12-08

          // 编辑页中显式设在 12-09 00:00 的真实发表时间：归属 12-08，不隐藏入口。
          expect(
            DiaryDayPhotosController.diaryDay(
              DateTime(2026, 12, 9, 0, 0),
              now: nowOvernight,
              boundary: cutoff4,
            ),
            DateTime(2026, 12, 8),
          );

          // 日历入口传入的逻辑日 12-08（isLogicalDay: true）：直接视为 12-08。
          expect(
            DiaryDayPhotosController.diaryDay(
              DateTime(2026, 12, 8),
              now: nowOvernight,
              boundary: cutoff4,
              isLogicalDay: true,
            ),
            DateTime(2026, 12, 8),
          );

          // 日历入口传入的未来逻辑日 12-09：返回 null。
          expect(
            DiaryDayPhotosController.diaryDay(
              DateTime(2026, 12, 9),
              now: nowOvernight,
              boundary: cutoff4,
              isLogicalDay: true,
            ),
            isNull,
          );

          // 日历入口补写逻辑日 12-07：判定为补写日 12-07。
          expect(
            DiaryDayPhotosController.backfillDay(
              DateTime(2026, 12, 7),
              now: nowOvernight,
              boundary: cutoff4,
              isLogicalDay: true,
            ),
            DateTime(2026, 12, 7),
          );
        },
      );
    },
  );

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

  group('Calendar grouping, capsules, on-this-day and agenda sorting', () {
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

    test(
      'preserves pure-date locked time capsule on unlock day across DB queries and grouping',
      () async {
        final db = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(db.close);

        final now = DateTime(2026, 12, 8, 20, 0);
        // 纯日期胶囊：预定 2026-12-09 00:00 解封。
        final dec9CapsuleId = await db.createDiary(
          title: 'dec9-capsule',
          contentDocJson: '[]',
          contentText: 'capsule',
          metadataJson: jsonEncode(<String, Object?>{
            'capsule': <String, Object?>{'precision': 'date'},
          }),
          createdAtOverride: DateTime(2026, 12, 9),
          capsuleLockedAt: now,
          capsuleUnlockAt: DateTime(2026, 12, 9),
        );
        // 普通凌晨日记：2026-12-09 01:30，应归 2026-12-08。
        final dec8OvernightId = await db.createDiary(
          title: 'dec8-overnight',
          contentDocJson: '[]',
          contentText: 'night',
          metadataJson: '{}',
          createdAtOverride: DateTime(2026, 12, 9, 1, 30),
        );
        // 跨月纯日期胶囊：预定 2027-01-01 00:00 解封，应归 2027-01 而非 2026-12。
        final jan1CapsuleId = await db.createDiary(
          title: 'jan1-capsule',
          contentDocJson: '[]',
          contentText: 'new year',
          metadataJson: jsonEncode(<String, Object?>{
            'capsule': <String, Object?>{'precision': 'date'},
          }),
          createdAtOverride: DateTime(2027, 1, 1),
          capsuleLockedAt: now,
          capsuleUnlockAt: DateTime(2027, 1, 1),
        );

        final dec8Rows = await db
            .watchDiariesCreatedOnDay(DateTime(2026, 12, 8), boundary: cutoff4)
            .first;
        expect(dec8Rows.map((e) => e.diary.diaryId), <String>[dec8OvernightId]);

        final dec9Rows = await db
            .watchDiariesCreatedOnDay(DateTime(2026, 12, 9), boundary: cutoff4)
            .first;
        expect(dec9Rows.map((e) => e.diary.diaryId), <String>[dec9CapsuleId]);

        final decMarkers = await db
            .watchDiaryMarkersByMonth(DateTime(2026, 12), boundary: cutoff4)
            .first;
        expect(
          decMarkers.map((m) => m.diaryId),
          unorderedEquals(<String>[dec8OvernightId, dec9CapsuleId]),
        );
        final decGrouped = CalendarDaySummary.groupByDay(
          decMarkers,
          now: now,
          moodOptions: SettingsService.defaultMoodOptions,
          boundary: cutoff4,
        );
        expect(decGrouped[DateTime(2026, 12, 8)]!.entryCount, 1);
        expect(decGrouped[DateTime(2026, 12, 8)]!.hasLockedCapsule, isFalse);
        expect(decGrouped[DateTime(2026, 12, 9)]!.entryCount, 0);
        expect(decGrouped[DateTime(2026, 12, 9)]!.hasLockedCapsule, isTrue);

        final janMarkers = await db
            .watchDiaryMarkersByMonth(DateTime(2027, 1), boundary: cutoff4)
            .first;
        expect(janMarkers.map((m) => m.diaryId), <String>[jan1CapsuleId]);
      },
    );

    test(
      'calendarOnThisDayRanges does not double-shift logicalToday on Jan 1',
      () {
        // 逻辑今天是 2026-01-01，选往年 2024-01-01 时不应再偏移回 2025。
        final ranges = calendarOnThisDayRanges(
          DateTime(2024, 1, 1),
          logicalToday: DateTime(2026, 1, 1),
          boundary: cutoff4,
        );
        expect(
          ranges,
          contains((DateTime(2026, 1, 1, 4), DateTime(2026, 1, 2, 4))),
        );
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

  group(
    'Todos focus, habits and overnight reminders with shifted boundary',
    () {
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

      test(
        'schedules overnight habit reminder inside the matching logical day',
        () {
          // 2026-12-06 周日，2026-12-07 周一。打卡仅安排在周一，提醒设在 01:00。
          final mondayOnlyHabit = TodoRow(
            id: 1,
            todoId: 'h-mon',
            title: '周一复盘',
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
              schedule: TodoHabitSchedule.weekdays(const <int>{
                DateTime.monday,
              }),
              reminders: TodoHabitReminders(fixedMinutes: const <int>[60]),
            ).encode(),
          );
          final planned = planTodoHabitReminders(
            habits: <TodoRow>[mondayOnlyHabit],
            checkins: const <TodoCheckinRow>[],
            now: DateTime(2026, 12, 6, 10, 0),
            boundary: cutoff4,
          );
          expect(planned.length, 1);
          // 触发时刻落在周二凌晨 01:00（逻辑周一），通知“记一笔”写进 2026-12-07。
          expect(planned.first.reminder.occurrence, DateTime(2026, 12, 7));
          expect(planned.first.reminder.fireAt, DateTime(2026, 12, 8, 1, 0));
          expect(
            cutoff4.dayOf(planned.first.reminder.fireAt),
            DateTime(2026, 12, 7),
          );

          // 每日打卡若逻辑周日已达标，周一凌晨 00:30 不应再排周一 01:00 的通知。
          final dailyHabit = TodoRow(
            id: 2,
            todoId: 'h-daily',
            title: '睡前拉伸',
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
              reminders: TodoHabitReminders(fixedMinutes: const <int>[60]),
            ).encode(),
          );
          final sundayDone = TodoCheckinRow(
            id: 1,
            checkinId: 'c-sun',
            todoId: 'h-daily',
            day: '2026-12-06',
            value: 1,
            kind: 'log',
            metadata: '{}',
            createdAt: DateTime(2026, 12, 6, 22, 0),
          );
          final dailyPlanned = planTodoHabitReminders(
            habits: <TodoRow>[dailyHabit],
            checkins: <TodoCheckinRow>[sundayDone],
            now: DateTime(2026, 12, 7, 0, 30), // 逻辑周日
            boundary: cutoff4,
          );
          expect(
            dailyPlanned.first.reminder.fireAt,
            DateTime(2026, 12, 8, 1, 0),
          );
          expect(dailyPlanned.first.reminder.occurrence, DateTime(2026, 12, 7));
        },
      );

      test('computes overnight todo digest against fireAt logical day', () {
        TodoRow task(String id, String title, String dueDate) => TodoRow(
          id: id.hashCode,
          todoId: id,
          title: title,
          note: '',
          priority: 0,
          dueDate: dueDate,
          reminders: '[]',
          steps: '[]',
          sortOrder: 0,
          metadata: '{}',
          createdAt: DateTime(2026, 12, 1),
          updatedAt: DateTime(2026, 12, 1),
        );

        final digests = planTodoDigests(
          todos: <TodoRow>[
            task('t1', '周一事项', '2026-12-07'),
            task('t2', '周二事项', '2026-12-08'),
          ],
          now: DateTime(2026, 12, 7, 10, 0),
          minute: 60, // 01:00
          days: 2,
          boundary: cutoff4,
        );
        expect(digests.length, 2);
        // 周二凌晨 01:00 触发时仍处于逻辑周一，只统计周一到期件数，不提前报周二。
        expect(digests[0].fireAt, DateTime(2026, 12, 8, 1, 0));
        expect(digests[0].day, DateTime(2026, 12, 7));
        expect(digests[0].count, 1);
        expect(digests[0].overdue, 0);
        expect(digests[0].titles, <String>['周一事项']);

        // 周三凌晨 01:00 触发时处于逻辑周二，统计两件（其中周一那件逾期）。
        expect(digests[1].fireAt, DateTime(2026, 12, 9, 1, 0));
        expect(digests[1].day, DateTime(2026, 12, 8));
        expect(digests[1].count, 2);
        expect(digests[1].overdue, 1);
      });
    },
  );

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
