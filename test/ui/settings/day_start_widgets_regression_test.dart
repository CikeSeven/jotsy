import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/services/app_features.dart';
import 'package:node_diary/core/services/app_service.dart';
import 'package:node_diary/core/services/day_start_settings.dart';
import 'package:node_diary/core/services/settings_service.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/calendar/pages/calendar_page.dart';
import 'package:node_diary/ui/calendar/widgets/calendar_on_this_day_strip.dart';
import 'package:node_diary/ui/settings/providers/day_start_settings_provider.dart';
import 'package:node_diary/ui/todos/models/todo_focus_settings.dart';
import 'package:node_diary/ui/todos/viewmodels/todo_focus_palette.dart';
import 'package:node_diary/ui/todos/widgets/todo_focus_task_card.dart';
import 'package:node_diary/ui/widgets/day_boundary_scope.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/expressive_test_theme.dart';

void main() {
  const cutoff4 = DayBoundary(
    startHour: 4,
    timeDisplay: DayStartTimeDisplay.extended24,
  );

  testWidgets(
    'focus timeline paints session near extended track end without throwing and aligns tick ratios',
    (WidgetTester tester) async {
      final theme = expressiveTestTheme(Brightness.light);
      final colors = TodoFocusColors.resolve(
        scheme: theme.colorScheme,
        isBreak: false,
        breakTertiary: false,
        paused: false,
        dialStyle: TodoFocusDialStyle.ticks,
      );
      final lateSession = TodoFocusRow(
        id: 1,
        sessionId: 'late',
        todoId: null,
        startedAt: DateTime(2026, 12, 9, 3, 50),
        endedAt: DateTime(2026, 12, 9, 4, 0),
        plannedSeconds: 600,
        focusedSeconds: 600,
        outcome: TodoFocusOutcome.completed.name,
        metadata: '{}',
      );

      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          theme: theme,
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 332, // 扣除卡片左右内边距后轨道约 300px
                child: TodoFocusIdleCards(
                  settings: TodoFocusSettings.defaults,
                  colors: colors,
                  currentRound: 1,
                  selectedTodo: null,
                  selectedTodoListName: null,
                  selectedTodoFocusSeconds: 0,
                  todaySessions: <TodoFocusRow>[lateSession],
                  now: DateTime(2026, 12, 9, 3, 55),
                  boundary: cutoff4,
                  onPickTodo: () {},
                  onOpenRhythm: () {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // 校验 12:00 / 18:00 刻度按轨道时间比例定位（6/22 与 12/22），而非等距 1/3、2/3。
      final startEdge = tester.getTopLeft(find.text('6:00')).dx;
      final endEdge = tester.getTopRight(find.text('28:00')).dx;
      final trackWidth = endEdge - startEdge;
      final noonCenter = tester.getCenter(find.text('12:00')).dx;
      final duskCenter = tester.getCenter(find.text('18:00')).dx;
      expect((noonCenter - startEdge) / trackWidth, closeTo(6 / 22, 0.02));
      expect((duskCenter - startEdge) / trackWidth, closeTo(12 / 22, 0.02));
    },
  );

  testWidgets(
    'CalendarOnThisDayStrip computes relative year and label from logical year',
    (WidgetTester tester) async {
      final diary = DiaryWithTags(
        diary: Diary(
          id: 1,
          diaryId: 'cross-year',
          title: '跨年夜日记',
          content: '[]',
          contentText: '新年快乐',
          metadata: '{}',
          isPinned: false,
          isArchived: false,
          isDeleted: false,
          // 墙钟 2026-01-01 01:00，在 04:00 分界下逻辑日期为 2025-12-31。
          createdAt: DateTime(2026, 1, 1, 1, 0),
          updatedAt: DateTime(2026, 1, 1, 1, 0),
        ),
        tags: const <Tag>[],
      );

      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          theme: expressiveTestTheme(Brightness.light),
          home: DiaryDayBoundaryScope(
            boundary: cutoff4,
            child: Scaffold(
              body: CalendarOnThisDayStrip(
                selectedDay: DateTime(2026, 12, 31),
                diaries: <DiaryWithTags>[diary],
                onOpenDiary: (_, _, _) {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('1 年前'), findsOneWidget);
      expect(find.textContaining('2025'), findsOneWidget);
      expect(find.textContaining('2026'), findsNothing);
    },
  );

  testWidgets(
    'CalendarPage hides date-only capsule entry when calendar day midnight has already passed',
    (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final settings = await SettingsService.create();
      await settings.setDayStartSettingsRaw(
        const DayStartSettings(hour: 4).encode(),
      );
      await settings.setAppFeaturesRaw(
        const AppFeatures(timeCapsules: true).encode(),
      );
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);

      // 物理时间 2026-12-09 01:00，在 04:00 分界下逻辑今天为 2026-12-08。
      DateTime fixedOvernightNow() => DateTime(2026, 12, 9, 1, 0);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            settingsServiceProvider.overrideWith((ref) async => settings),
            diaryNowProvider.overrideWithValue(fixedOvernightNow),
          ],
          child: MaterialApp(
            locale: const Locale('zh'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            theme: expressiveTestTheme(Brightness.light),
            home: const CalendarPage(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final l10n = lookupAppLocalizations(const Locale('zh'));

      // 选中 2026-12-09：逻辑上是未来，但 12-09 00:00 已过，不应提供“写时间胶囊”。
      await tester.tap(find.text('9').first);
      await tester.pumpAndSettle();
      expect(find.text(l10n.autoT0211), findsOneWidget);
      expect(find.text(l10n.calendarFutureCapsuleAction), findsNothing);

      // 选中 2026-12-10：12-10 00:00 仍在真实未来，应提供“写时间胶囊”。
      await tester.tap(find.text('10').first);
      await tester.pumpAndSettle();
      expect(find.text(l10n.calendarFutureCapsuleAction), findsOneWidget);

      // 卸载以取消页面持有的 provider 与翻天计时器。
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
  );
}
