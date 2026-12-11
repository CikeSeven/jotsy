import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/services/app_features.dart';
import 'package:node_diary/core/services/home_widgets/home_widget_gateway.dart';
import 'package:node_diary/core/services/home_widgets/home_widget_kind.dart';
import 'package:node_diary/core/services/home_widgets/home_widget_settings.dart';
import 'package:node_diary/core/services/home_widgets/home_widget_style.dart';
import 'package:node_diary/core/services/settings_service.dart';
import 'package:node_diary/ui/home_widgets/controllers/home_widget_actions.dart';
import 'package:node_diary/ui/home_widgets/controllers/home_widget_sync_controller.dart';
import 'package:node_diary/ui/home_widgets/controllers/home_widget_refresh_plan.dart';
import 'package:node_diary/ui/home_widgets/viewmodels/home_widget_data_source.dart';
import 'package:node_diary/ui/home_widgets/viewmodels/home_widget_snapshot_builder.dart';
import 'package:node_diary/ui/home_widgets/viewmodels/home_widget_today_section.dart';
import 'package:node_diary/ui/todos/controllers/todo_focus_controller.dart';
import 'package:node_diary/ui/todos/models/todo_focus_run.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/fake_home_widget_gateway.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase database;
  late SettingsService settings;
  late FakeHomeWidgetGateway gateway;
  final now = DateTime(2026, 11, 15, 9, 30);

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    database = AppDatabase.forTesting(NativeDatabase.memory());
    settings = await SettingsService.create();
    gateway = FakeHomeWidgetGateway();
  });

  tearDown(() => database.close());

  HomeWidgetSyncController controller({bool previewing = false}) {
    final created = HomeWidgetSyncController(
      gateway: gateway,
      settingsService: settings,
      database: database,
      builder: HomeWidgetSnapshotBuilder(
        DatabaseHomeWidgetDataSource(database),
      ),
      readFeatures: () => AppFeatures.defaults,
      readSettings: () =>
          HomeWidgetSettings.decode(settings.homeWidgetsRawNotifier.value),
      previewing: () => previewing,
      onInstalledChanged: () {},
      now: () => now,
    );
    addTearDown(created.dispose);
    return created;
  }

  test('does nothing while no widget is on the home screen', () async {
    await controller().syncNow();
    expect(gateway.snapshots, isEmpty);
    expect(gateway.refreshed, isEmpty);
    expect(gateway.scheduled, isEmpty);
  });

  test(
    'writes the snapshot, redraws the kinds on the home screen and schedules midnights',
    () async {
      gateway.installedWidgets = const <InstalledHomeWidget>[
        InstalledHomeWidget(widgetId: 3, kind: HomeWidgetKind.today),
      ];
      await controller().syncNow();
      expect(gateway.snapshots, hasLength(1));
      expect(gateway.lastSnapshot!['builtAt'], now.millisecondsSinceEpoch);
      expect(gateway.refreshed, <HomeWidgetKind>[HomeWidgetKind.today]);
      final times = gateway.scheduled[HomeWidgetKind.today]!;
      expect(times, hasLength(kHomeWidgetDayHorizon));
      expect(times.first, DateTime(2026, 11, 16, 0, 0, 5));
    },
  );

  test('an unchanged snapshot is neither written nor redrawn again', () async {
    gateway.installedWidgets = const <InstalledHomeWidget>[
      InstalledHomeWidget(widgetId: 3, kind: HomeWidgetKind.today),
    ];
    final sync = controller();
    await sync.syncNow();
    await sync.syncNow();
    expect(gateway.snapshots, hasLength(1));
    expect(gateway.refreshed, hasLength(1));
  });

  test('publishes the launcher previews once, even with no widget', () async {
    final sync = controller();
    await sync.syncNow();
    await sync.syncNow();
    expect(gateway.publishedPreviews, hasLength(1));
    final (sample, key) = gateway.publishedPreviews.single;
    // 预览只画示例数据，与用户的日记无关。
    expect(sample, contains('sample-sea'));
    expect(key, endsWith('|v$kHomeWidgetSnapshotVersion'));
    expect(gateway.snapshots, isEmpty);
  });

  test('rate-limited previews wait before trying again', () async {
    gateway.previewOutcome = HomeWidgetPreviewPublish.pending;
    final sync = controller();
    await sync.syncNow();
    await sync.syncNow();
    expect(gateway.publishedPreviews, hasLength(1));
  });

  test('only the kinds whose data changed are redrawn', () async {
    gateway.installedWidgets = const <InstalledHomeWidget>[
      InstalledHomeWidget(widgetId: 3, kind: HomeWidgetKind.today),
      InstalledHomeWidget(widgetId: 4, kind: HomeWidgetKind.moodCalendar),
    ];
    final sync = controller();
    await sync.syncNow();
    expect(gateway.refreshed.toSet(), <HomeWidgetKind>{
      HomeWidgetKind.today,
      HomeWidgetKind.moodCalendar,
    });
    gateway.refreshed.clear();
    // 三周前的心情只在心情月历里（今日只带最近两周），今日不必重画。
    await database.setDayMood(DateTime(2026, 10, 25), DayMood.great);
    await sync.syncNow();
    expect(gateway.refreshed, <HomeWidgetKind>[HomeWidgetKind.moodCalendar]);
  });

  test('a widget placed from the studio takes the pending design', () async {
    const style = HomeWidgetStyle(
      background: HomeWidgetBackground.vivid,
      accent: HomeWidgetAccent.tertiary,
    );
    await settings.setHomeWidgetsRaw(
      HomeWidgetSettings.empty
          .withPending(
            HomeWidgetInstance.defaultsFor(
              HomeWidgetKind.today,
            ).copyWith(style: style),
            now.subtract(const Duration(minutes: 1)),
          )
          .encode(),
    );
    gateway.installedWidgets = const <InstalledHomeWidget>[
      InstalledHomeWidget(widgetId: 7, kind: HomeWidgetKind.today),
    ];
    await controller().syncNow();
    final stored = HomeWidgetSettings.decode(
      settings.homeWidgetsRawNotifier.value,
    );
    expect(stored.instances[7]!.style, style);
    expect(stored.pending, isEmpty);
    final instance = (gateway.lastSnapshot!['instances']! as Map)['7']! as Map;
    expect((instance['style']! as Map)['background'], 'vivid');
  });

  test(
    'while previewing every kind has data even with nothing installed',
    () async {
      await controller(previewing: true).syncNow();
      expect(gateway.lastSnapshot!.containsKey('today'), isTrue);
      expect(gateway.refreshed, isEmpty);
    },
  );

  test('today counts the words written today', () async {
    gateway.installedWidgets = const <InstalledHomeWidget>[
      InstalledHomeWidget(widgetId: 3, kind: HomeWidgetKind.today),
    ];
    await database.createDiary(
      title: '',
      contentDocJson: '[{"insert":"今天去海边走了走\\n"}]',
      contentText: '今天去海边走了走',
      metadataJson: '{}',
      createdAtOverride: DateTime(2026, 11, 15, 8),
    );
    await controller().syncNow();
    final words =
        ((gateway.lastSnapshot!['today']! as Map)['words']!
            as Map)['2026-11-15'];
    expect(words, 8);
  });

  test(
    'a tap on the home screen reaches the database through the main isolate',
    () async {
      controller().start();
      expect(gateway.backgroundCallback, equals(homeWidgetBackgroundCallback));
      await homeWidgetBackgroundCallback(
        Uri.parse('jotsy://widget-action/mood?day=2026-11-15&mood=good'),
      );
      final rows = await database.watchDayMoods().firstWhere(
        (List<DayMoodRow> list) => list.isNotEmpty,
      );
      expect(rows.single.day, '2026-11-15');
      expect(rows.single.mood, 'good');
    },
  );

  test('quick capture also redraws when the greeting changes', () {
    final times = homeWidgetRedrawTimes(HomeWidgetKind.quickCapture, now);
    expect(times, contains(DateTime(2026, 11, 15, 11, 0, 5)));
    expect(times, isNot(contains(DateTime(2026, 11, 15, 5, 0, 5))));
    expect(times, contains(DateTime(2026, 11, 16, 0, 0, 5)));
    expect(times, orderedEquals(List<DateTime>.of(times)..sort()));
    expect(
      homeWidgetRedrawTimes(HomeWidgetKind.today, now),
      hasLength(kHomeWidgetDayHorizon),
    );
    final progressTimes = homeWidgetRedrawTimes(
      HomeWidgetKind.timeProgress,
      now,
    );
    expect(progressTimes, contains(DateTime(2026, 11, 15, 10, 0, 5)));
    expect(progressTimes, contains(DateTime(2026, 11, 16, 0, 0, 5)));

    // 进行中的专注会把结束时刻 +3s 排进专注与单键快捷的定时重画清单。
    final endsAt = DateTime(2026, 11, 15, 9, 55);
    final focusTimes = homeWidgetRedrawTimes(
      HomeWidgetKind.focus,
      now,
      activeFocusEndsAt: endsAt,
    );
    expect(focusTimes, contains(endsAt.add(const Duration(seconds: 3))));
    final shortcutTimes = homeWidgetRedrawTimes(
      HomeWidgetKind.quickShortcut,
      now,
      activeFocusEndsAt: endsAt,
    );
    expect(shortcutTimes, contains(endsAt.add(const Duration(seconds: 3))));
  });

  test(
    'readStoredActiveFocusRun reloads latest SharedPreferences state',
    () async {
      final prefs = await SharedPreferences.getInstance();
      expect(await readStoredActiveFocusRun(prefs), isNull);

      // 模拟另一个 isolate（主应用）向磁盘写入最新专注状态后，复用旧 prefs 实例重新读取。
      final run = TodoFocusRun(
        todoId: null,
        round: 1,
        phase: TodoFocusPhase.focus,
        startedAt: DateTime(2026, 11, 15, 9, 30),
        plannedSeconds: 25 * 60,
        title: '专注写作',
      );
      SharedPreferences.setMockInitialValues(<String, Object>{
        TodoFocusController.storageKey: jsonEncode(<String, Object?>{
          'run': run.toJson(),
        }),
      });
      final reloaded = await readStoredActiveFocusRun(prefs);
      expect(reloaded, isNotNull);
      expect(reloaded!.title, '专注写作');
      expect(reloaded.plannedSeconds, 25 * 60);
    },
  );
}
