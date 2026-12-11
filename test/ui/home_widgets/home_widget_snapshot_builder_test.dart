import 'dart:convert';
import 'dart:io';
import 'dart:ui' show Color, Locale;

import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/services/app_features.dart';
import 'package:node_diary/core/services/day_start_settings.dart';
import 'package:node_diary/core/services/home_widgets/home_widget_content.dart';
import 'package:node_diary/core/services/home_widgets/home_widget_gateway.dart';
import 'package:node_diary/core/services/home_widgets/home_widget_kind.dart';
import 'package:node_diary/core/services/home_widgets/home_widget_settings.dart';
import 'package:node_diary/core/services/home_widgets/home_widget_style.dart';
import 'package:node_diary/l10n/app_localizations_gen.dart';
import 'package:node_diary/ui/home_widgets/viewmodels/home_widget_data_source.dart';
import 'package:node_diary/ui/home_widgets/viewmodels/home_widget_habits_section.dart';
import 'package:node_diary/ui/home_widgets/viewmodels/home_widget_palette.dart';
import 'package:node_diary/ui/home_widgets/viewmodels/home_widget_snapshot_builder.dart';
import 'package:node_diary/ui/home_widgets/viewmodels/home_widget_today_section.dart';
import 'package:node_diary/ui/notebooks/viewmodels/notebook_view.dart';
import 'package:node_diary/ui/todos/models/todo_focus_run.dart';

import '../../support/anniversary_fixtures.dart';
import '../../support/fake_home_widget_data.dart';

/// Kotlin 渲染测试读的快照样例（与 Dart 构建结果逐字一致，见下方测试）。
const String _fixturePath =
    'android/app/src/test/resources/widget_snapshot_fixture.json';

final DateTime _now = DateTime(2026, 11, 15, 14, 30);

HomeWidgetSnapshotInput _input({
  DateTime? now,
  String language = 'zh',
  AppFeatures features = const AppFeatures(todos: true),
  bool aiHubAvailable = false,
  bool appLocked = false,
  HomeWidgetSettings settings = HomeWidgetSettings.empty,
  List<InstalledHomeWidget> installed = const <InstalledHomeWidget>[
    InstalledHomeWidget(widgetId: 1, kind: HomeWidgetKind.today),
  ],
  Set<HomeWidgetKind>? kinds,
  DayBoundary todoDayBoundary = DayBoundary.midnight,
  TodoFocusRun? activeFocusRun,
}) => HomeWidgetSnapshotInput(
  now: now ?? _now,
  l10n: lookupAppLocalizations(Locale(language)),
  appSeed: const Color(0xFF1E6586),
  features: features,
  aiHubAvailable: aiHubAvailable,
  appLocked: appLocked,
  settings: settings,
  installed: installed,
  kinds: kinds ?? installed.map((widget) => widget.kind).toSet(),
  todoDayBoundary: todoDayBoundary,
  activeFocusRun: activeFocusRun,
);

Map<String, Object?> _config(Map<String, Object?> snapshot, int id) =>
    ((snapshot['instances']! as Map)['$id']! as Map).cast<String, Object?>();

void main() {
  group('today section', () {
    test('covers the horizon from today and counts overdue to-dos', () async {
      final snapshot = await HomeWidgetSnapshotBuilder(
        FakeHomeWidgetData(
          words: 1234,
          dueDates: <String?>['2026-11-10', '2026-11-15', '2026-11-17', null],
        ),
      ).build(_input());
      final today = (snapshot['today']! as Map).cast<String, Object?>();
      final days = (today['days']! as Map).cast<String, Object?>();
      expect(days.length, kHomeWidgetDayHorizon);
      expect(days.keys.first, '2026-11-15');
      int todos(String key) => (days[key]! as Map)['todos']! as int;
      // 逾期的一项与今天的一项；后天再多一项；没有截止日的不计。
      expect(todos('2026-11-15'), 2);
      expect(todos('2026-11-16'), 2);
      expect(todos('2026-11-17'), 3);
      expect((today['words']! as Map)['2026-11-15'], 1234);
      expect((today['wordsLabel']! as Map).keys, <String>['2026-11-15']);
    });

    test('skips to-do due dates when to-dos are turned off', () async {
      final snapshot = await HomeWidgetSnapshotBuilder(
        FakeHomeWidgetData(dueDates: <String?>['2026-11-15']),
      ).build(_input(features: const AppFeatures()));
      final days = ((snapshot['today']! as Map)['days']! as Map);
      expect((days['2026-11-15']! as Map)['todos'], 0);
    });

    test('is left out when no widget needs it', () async {
      final snapshot = await HomeWidgetSnapshotBuilder(
        FakeHomeWidgetData(),
      ).build(_input(installed: const <InstalledHomeWidget>[]));
      expect(snapshot.containsKey('today'), isFalse);
    });
  });

  group('native config', () {
    test('drops actions whose feature is off and stale notebooks', () async {
      final settings = HomeWidgetSettings.empty.withInstance(
        4,
        HomeWidgetInstance(
          kind: HomeWidgetKind.quickCapture,
          content: const QuickCaptureContent(
            actions: <QuickCaptureAction>[
              QuickCaptureAction.todo,
              QuickCaptureAction.calendar,
            ],
            notebookId: 'gone',
          ),
        ),
      );
      final snapshot =
          await HomeWidgetSnapshotBuilder(
            FakeHomeWidgetData(notebooks: <String, String>{'nb': 'Travel'}),
          ).build(
            _input(
              features: const AppFeatures(calendar: false),
              settings: settings,
              installed: const <InstalledHomeWidget>[
                InstalledHomeWidget(
                  widgetId: 4,
                  kind: HomeWidgetKind.quickCapture,
                ),
              ],
            ),
          );
      final content = (_config(snapshot, 4)['content']! as Map);
      // 待办与日历都关了：剔完只剩写日记。
      expect(content['actions'], <String>['write']);
      expect(content.containsKey('notebook'), isFalse);
    });

    test(
      'keeps a notebook and valid chapter, and drops stale chapters',
      () async {
        final settings = HomeWidgetSettings.empty.withInstance(
          4,
          HomeWidgetInstance(
            kind: HomeWidgetKind.quickCapture,
            content: const QuickCaptureContent(
              notebookId: 'nb',
              chapterId: 'ch-1',
            ),
          ),
        );
        final withValidChapter =
            await HomeWidgetSnapshotBuilder(
              FakeHomeWidgetData(
                notebooks: <String, String>{'nb': 'Travel'},
                notebookChapters: <String, Set<String>>{
                  'nb': <String>{'ch-1'},
                },
              ),
            ).build(
              _input(
                settings: settings,
                installed: const <InstalledHomeWidget>[
                  InstalledHomeWidget(
                    widgetId: 4,
                    kind: HomeWidgetKind.quickCapture,
                  ),
                ],
              ),
            );
        final validContent = (_config(withValidChapter, 4)['content']! as Map);
        expect(validContent['notebook'], 'nb');
        expect(validContent['chapter'], 'ch-1');

        // 章节已被删除时仅丢弃 chapter，保留 notebook。
        final withStaleChapter =
            await HomeWidgetSnapshotBuilder(
              FakeHomeWidgetData(
                notebooks: <String, String>{'nb': 'Travel'},
                notebookChapters: <String, Set<String>>{
                  'nb': <String>{'ch-other'},
                },
              ),
            ).build(
              _input(
                settings: settings,
                installed: const <InstalledHomeWidget>[
                  InstalledHomeWidget(
                    widgetId: 4,
                    kind: HomeWidgetKind.quickCapture,
                  ),
                ],
              ),
            );
        final staleContent = (_config(withStaleChapter, 4)['content']! as Map);
        expect(staleContent['notebook'], 'nb');
        expect(staleContent.containsKey('chapter'), isFalse);

        // 日记本功能关闭时连带丢弃 notebook 与 chapter。
        final notebooksOff =
            await HomeWidgetSnapshotBuilder(
              FakeHomeWidgetData(
                notebooks: <String, String>{'nb': 'Travel'},
                notebookChapters: <String, Set<String>>{
                  'nb': <String>{'ch-1'},
                },
              ),
            ).build(
              _input(
                features: const AppFeatures(notebooks: false),
                settings: settings,
                installed: const <InstalledHomeWidget>[
                  InstalledHomeWidget(
                    widgetId: 4,
                    kind: HomeWidgetKind.quickCapture,
                  ),
                ],
              ),
            );
        final offContent = (_config(notebooksOff, 4)['content']! as Map);
        expect(offContent.containsKey('notebook'), isFalse);
        expect(offContent.containsKey('chapter'), isFalse);
      },
    );

    test('lunar "follow language" shows only in Chinese', () async {
      Future<bool> lunarFor(String language) async {
        final snapshot = await HomeWidgetSnapshotBuilder(
          FakeHomeWidgetData(),
        ).build(_input(language: language));
        return (_config(snapshot, 1)['content']! as Map)['lunar']! as bool;
      }

      expect(await lunarFor('zh'), isTrue);
      expect(await lunarFor('en'), isFalse);
    });

    test('today taps open the app when the calendar is off', () async {
      final snapshot = await HomeWidgetSnapshotBuilder(
        FakeHomeWidgetData(),
      ).build(_input(features: const AppFeatures(calendar: false)));
      expect((_config(snapshot, 1)['content']! as Map)['tap'], 'app');
    });

    test('an unconfigured widget uses the kind defaults', () async {
      final snapshot = await HomeWidgetSnapshotBuilder(
        FakeHomeWidgetData(),
      ).build(_input());
      expect(_config(snapshot, 1)['kind'], 'today');
      expect((_config(snapshot, 1)['style']! as Map)['palette'], 'app');
    });
  });

  test('exports the app palette plus every chosen seed once', () async {
    const seedStyle = HomeWidgetStyle(
      palette: HomeWidgetPalette.seed,
      seed: 0xFF7A9A5B,
    );
    final settings = HomeWidgetSettings.empty
        .withInstance(
          1,
          HomeWidgetInstance.defaultsFor(
            HomeWidgetKind.today,
          ).copyWith(style: seedStyle),
        )
        .withPending(
          HomeWidgetInstance.defaultsFor(
            HomeWidgetKind.quickCapture,
          ).copyWith(style: seedStyle),
          _now,
        );
    final snapshot = await HomeWidgetSnapshotBuilder(
      FakeHomeWidgetData(),
    ).build(_input(settings: settings));
    final palettes = (snapshot['palettes']! as Map).cast<String, Object?>();
    expect(palettes.keys, unorderedEquals(<String>['app', 'seed:FF7A9A5B']));
    final light = ((palettes['app']! as Map)['light']! as Map);
    expect(light.keys, unorderedEquals(kHomeWidgetPaletteRoles));
  });

  test(
    'marks the snapshot redacted and omits notebooks when app lock is on',
    () async {
      final snapshot = await HomeWidgetSnapshotBuilder(_fixtureData()).build(
        _input(
          appLocked: true,
          installed: const <InstalledHomeWidget>[
            InstalledHomeWidget(widgetId: 1, kind: HomeWidgetKind.today),
            InstalledHomeWidget(widgetId: 2, kind: HomeWidgetKind.notebook),
            InstalledHomeWidget(widgetId: 3, kind: HomeWidgetKind.focus),
            InstalledHomeWidget(widgetId: 4, kind: HomeWidgetKind.yearPixels),
          ],
          features: const AppFeatures(
            todos: true,
            todoFocus: true,
            notebooks: true,
          ),
        ),
      );
      expect(snapshot['redacted'], isTrue);
      expect(snapshot.containsKey('notebooks'), isFalse);
      expect(snapshot.containsKey('focus'), isTrue);
      expect(snapshot.containsKey('yearMoods'), isTrue);
    },
  );

  test('focus section is skipped when todo focus is turned off', () async {
    final snapshot = await HomeWidgetSnapshotBuilder(_fixtureData()).build(
      _input(
        installed: const <InstalledHomeWidget>[
          InstalledHomeWidget(widgetId: 1, kind: HomeWidgetKind.focus),
        ],
        features: const AppFeatures(todos: true, todoFocus: false),
      ),
    );
    expect(snapshot.containsKey('focus'), isFalse);
    expect(_config(snapshot, 1)['disabled'], isTrue);
  });

  test(
    'focus active run encodes running, paused and drops expired runs',
    () async {
      final running = TodoFocusRun(
        phase: TodoFocusPhase.focus,
        todoId: null,
        title: '写设计稿',
        round: 1,
        plannedSeconds: 25 * 60,
        startedAt: _now.subtract(const Duration(minutes: 10)),
      );
      final runningSnap = await HomeWidgetSnapshotBuilder(_fixtureData()).build(
        _input(
          installed: const <InstalledHomeWidget>[
            InstalledHomeWidget(widgetId: 1, kind: HomeWidgetKind.focus),
          ],
          features: const AppFeatures(todos: true, todoFocus: true),
          activeFocusRun: running,
        ),
      );
      final activeMap = ((runningSnap['focus']! as Map)['active']! as Map)
          .cast<String, Object?>();
      expect(activeMap['phase'], 'focus');
      expect(activeMap['title'], '写设计稿');
      expect(activeMap['paused'], isFalse);
      expect(activeMap['endsAtMs'], running.endsAt.millisecondsSinceEpoch);
      expect(activeMap['endsAtLabel'], isNotEmpty);

      final paused = running.pause(_now);
      final pausedSnap = await HomeWidgetSnapshotBuilder(_fixtureData()).build(
        _input(
          installed: const <InstalledHomeWidget>[
            InstalledHomeWidget(widgetId: 1, kind: HomeWidgetKind.focus),
          ],
          features: const AppFeatures(todos: true, todoFocus: true),
          activeFocusRun: paused,
        ),
      );
      final pausedMap = ((pausedSnap['focus']! as Map)['active']! as Map)
          .cast<String, Object?>();
      expect(pausedMap['paused'], isTrue);
      expect(pausedMap.containsKey('endsAtMs'), isFalse);
      expect(pausedMap['remainingMinutes'], 15);

      final expired = TodoFocusRun(
        phase: TodoFocusPhase.focus,
        todoId: null,
        title: '',
        round: 1,
        plannedSeconds: 25 * 60,
        startedAt: _now.subtract(const Duration(minutes: 30)),
      );
      final expiredSnap = await HomeWidgetSnapshotBuilder(_fixtureData()).build(
        _input(
          installed: const <InstalledHomeWidget>[
            InstalledHomeWidget(widgetId: 1, kind: HomeWidgetKind.focus),
          ],
          features: const AppFeatures(todos: true, todoFocus: true),
          activeFocusRun: expired,
        ),
      );
      expect((expiredSnap['focus']! as Map).containsKey('active'), isFalse);
    },
  );

  test(
    'habits section honors atMost, missing presets, rest day and feature guard',
    () async {
      final habitsData = FakeHomeWidgetData(
        habits: <TodoRow>[
          _habitRow(
            'h-atmost',
            '少喝咖啡',
            TodoHabit(
              kind: TodoHabitKind.amount,
              mode: TodoHabitGoalMode.atMost,
              goal: 2,
              unit: '杯',
              presets: const <double>[1],
              iconKey: 'coffee',
            ),
          ),
          _habitRow(
            'h-no-preset',
            '自由阅读',
            TodoHabit(
              kind: TodoHabitKind.duration,
              goal: 30,
              presets: const <double>[],
              iconKey: 'book',
            ),
          ),
          _habitRow(
            'h-rest',
            '冥想',
            TodoHabit(kind: TodoHabitKind.check, goal: 1, iconKey: 'meditate'),
          ),
        ],
        checkins: <TodoCheckinRow>[
          _checkin('h-atmost', '2026-11-15', value: 3),
          _checkin(
            'h-rest',
            '2026-11-15',
            kind: TodoCheckinKind.rest,
            value: 0,
          ),
        ],
      );

      // 应用锁开启时打卡照常显示。
      final snap = await HomeWidgetSnapshotBuilder(habitsData).build(
        _input(
          appLocked: true,
          installed: const <InstalledHomeWidget>[
            InstalledHomeWidget(widgetId: 1, kind: HomeWidgetKind.habits),
          ],
          features: const AppFeatures(todos: true),
        ),
      );
      final habitsMap = (snap['habits']! as Map).cast<String, Object?>();
      final items = (habitsMap['items']! as List).cast<Map<Object?, Object?>>();
      expect(items, hasLength(3));
      expect(items[0]['atLeast'], isFalse);
      expect(items[0]['step'], 1.0);
      // 未配快捷步长时不导出 step，原生退化为打开详情。
      expect(items[1].containsKey('step'), isFalse);
      expect(items[2]['restToday'], isTrue);

      // 关闭待办功能后跳过 habits 并标记禁用。
      final offSnap = await HomeWidgetSnapshotBuilder(habitsData).build(
        _input(
          installed: const <InstalledHomeWidget>[
            InstalledHomeWidget(widgetId: 1, kind: HomeWidgetKind.habits),
          ],
          features: const AppFeatures(todos: false),
        ),
      );
      expect(offSnap.containsKey('habits'), isFalse);
      expect(_config(offSnap, 1)['disabled'], isTrue);
    },
  );

  test(
    'quick shortcut marks disabled with action icon when AI hub is unavailable',
    () async {
      final settings = HomeWidgetSettings.empty.withInstance(
        9,
        const HomeWidgetInstance(
          kind: HomeWidgetKind.quickShortcut,
          content: QuickShortcutContent(action: QuickCaptureAction.ai),
        ),
      );
      // 总开关开着但未配服务商或模块关闭（aiHubAvailable=false）同样禁用。
      final unconfigured = await HomeWidgetSnapshotBuilder(FakeHomeWidgetData())
          .build(
            _input(
              features: const AppFeatures(ai: true),
              aiHubAvailable: false,
              settings: settings,
              installed: const <InstalledHomeWidget>[
                InstalledHomeWidget(
                  widgetId: 9,
                  kind: HomeWidgetKind.quickShortcut,
                ),
              ],
            ),
          );
      expect(_config(unconfigured, 9)['disabled'], isTrue);
      expect(_config(unconfigured, 9)['disabledIcon'], 'ai');

      // 总开关开且服务与模块就绪时启用。
      final ready = await HomeWidgetSnapshotBuilder(FakeHomeWidgetData()).build(
        _input(
          features: const AppFeatures(ai: true),
          aiHubAvailable: true,
          settings: settings,
          installed: const <InstalledHomeWidget>[
            InstalledHomeWidget(
              widgetId: 9,
              kind: HomeWidgetKind.quickShortcut,
            ),
          ],
        ),
      );
      expect(_config(ready, 9)['disabled'], isFalse);
    },
  );

  test(
    'habits snapshot prioritizes configured single-select habit beyond 16 and exports schedule days & ops',
    () async {
      final habits = <TodoRow>[
        for (var i = 1; i <= 18; i++)
          _habitRow(
            'habit-$i',
            '打卡 $i',
            TodoHabit(
              kind: TodoHabitKind.check,
              goal: 1,
              schedule: i == 18
                  ? TodoHabitSchedule.weekdays(const <int>[DateTime.sunday])
                  : const TodoHabitSchedule.daily(),
            ),
          ),
      ];
      final data = FakeHomeWidgetData(
        habits: habits,
        checkins: <TodoCheckinRow>[
          _checkin('habit-18', '2026-11-15', value: 1),
        ],
      );
      final settings = HomeWidgetSettings.empty.withInstance(
        21,
        const HomeWidgetInstance(
          kind: HomeWidgetKind.habits,
          content: HabitsWidgetContent(
            mode: HabitsWidgetMode.single,
            habitId: 'habit-18',
          ),
        ),
      );
      // 2026-11-15 是周日，2026-11-16 是周一。
      final snap = await HomeWidgetSnapshotBuilder(data).build(
        _input(
          settings: settings,
          installed: const <InstalledHomeWidget>[
            InstalledHomeWidget(widgetId: 21, kind: HomeWidgetKind.habits),
          ],
        ),
      );
      final section = (snap['habits']! as Map).cast<String, Object?>();
      expect(section['dueCount'], 18);
      expect(section['doneCount'], 1);
      final items = (section['items']! as List).cast<Map<Object?, Object?>>();
      expect(items, hasLength(kHomeWidgetHabitLimit));
      final picked = items.firstWhere((e) => e['id'] == 'habit-18');
      expect(picked['ops'], contains('chk-habit-18-2026-11-15-1.0'));
      final days = (picked['days']! as Map).cast<String, Object?>();
      expect((days['2026-11-15']! as Map)['scheduled'], isTrue);
      expect((days['2026-11-16']! as Map)['scheduled'], isFalse);
      expect((days['2026-11-16']! as Map)['due'], isFalse);
      final dailyTotals = (section['dailyTotals']! as Map)
          .cast<String, Object?>();
      expect((dailyTotals['2026-11-16']! as Map)['due'], 17);
    },
  );

  test(
    'focus endsAtLabel respects cross-day todo boundary clock style while keeping raw endsAtMs',
    () async {
      final run = TodoFocusRun(
        todoId: null,
        round: 1,
        phase: TodoFocusPhase.focus,
        startedAt: DateTime(2026, 11, 16, 1, 5),
        plannedSeconds: 25 * 60,
        title: '深夜写字',
      );
      final extendedSnap = await HomeWidgetSnapshotBuilder(FakeHomeWidgetData())
          .build(
            _input(
              now: DateTime(2026, 11, 16, 1, 10),
              installed: const <InstalledHomeWidget>[
                InstalledHomeWidget(widgetId: 1, kind: HomeWidgetKind.focus),
              ],
              todoDayBoundary: const DayBoundary(
                startHour: 4,
                timeDisplay: DayStartTimeDisplay.extended24,
              ),
              activeFocusRun: run,
            ),
          );
      final activeExt = ((extendedSnap['focus']! as Map)['active']! as Map)
          .cast<String, Object?>();
      expect(activeExt['endsAtLabel'], '25:30');
      expect(activeExt['endsAtMs'], run.endsAt.millisecondsSinceEpoch);

      final nextDaySnap = await HomeWidgetSnapshotBuilder(FakeHomeWidgetData())
          .build(
            _input(
              now: DateTime(2026, 11, 16, 1, 10),
              installed: const <InstalledHomeWidget>[
                InstalledHomeWidget(widgetId: 1, kind: HomeWidgetKind.focus),
              ],
              todoDayBoundary: const DayBoundary(
                startHour: 4,
                timeDisplay: DayStartTimeDisplay.nextDay,
              ),
              activeFocusRun: run,
            ),
          );
      final activeNext = ((nextDaySnap['focus']! as Map)['active']! as Map)
          .cast<String, Object?>();
      expect(activeNext['endsAtLabel'], '次日 01:30');
      expect(activeNext['endsAtMs'], run.endsAt.millisecondsSinceEpoch);
    },
  );

  test(
    'year moods recent13Weeks spans across the previous year boundary',
    () async {
      final earlyJan = DateTime(2026, 1, 5, 10);
      final data = FakeHomeWidgetData(
        moods: <String, DayMood>{
          '2025-12-20': DayMood.great,
          '2026-01-04': DayMood.good,
        },
      );
      final snap = await HomeWidgetSnapshotBuilder(data).build(
        _input(
          now: earlyJan,
          installed: const <InstalledHomeWidget>[
            InstalledHomeWidget(widgetId: 1, kind: HomeWidgetKind.yearPixels),
          ],
        ),
      );
      final yearMoods = (snap['yearMoods']! as Map).cast<String, Object?>();
      expect((yearMoods['recentStart']! as String).startsWith('2025-'), isTrue);
      expect(yearMoods['recentHappyCount'], 2);
    },
  );

  test('the native render fixture matches the builder output', () async {
    // Kotlin 的渲染测试（WidgetRenderTest.kt）读这份快照；格式一变这里就失败，
    // 用 UPDATE_WIDGET_FIXTURE=1 重新生成。
    final settings = HomeWidgetSettings.empty.withPending(
      HomeWidgetInstance.defaultsFor(HomeWidgetKind.today).copyWith(
        style: const HomeWidgetStyle(
          palette: HomeWidgetPalette.seed,
          seed: 0xFFD98BA0,
        ),
      ),
      _now,
    );
    final snapshot = await HomeWidgetSnapshotBuilder(_fixtureData()).build(
      _input(
        settings: settings,
        installed: const <InstalledHomeWidget>[
          InstalledHomeWidget(widgetId: 1, kind: HomeWidgetKind.today),
          InstalledHomeWidget(widgetId: 2, kind: HomeWidgetKind.quickCapture),
          InstalledHomeWidget(widgetId: 3, kind: HomeWidgetKind.anniversary),
          InstalledHomeWidget(widgetId: 4, kind: HomeWidgetKind.moodCalendar),
          InstalledHomeWidget(widgetId: 5, kind: HomeWidgetKind.todos),
          InstalledHomeWidget(widgetId: 6, kind: HomeWidgetKind.onThisDay),
          InstalledHomeWidget(widgetId: 7, kind: HomeWidgetKind.recentDiaries),
          InstalledHomeWidget(widgetId: 8, kind: HomeWidgetKind.writingStats),
          InstalledHomeWidget(widgetId: 9, kind: HomeWidgetKind.photoMemories),
          InstalledHomeWidget(widgetId: 10, kind: HomeWidgetKind.glance),
          InstalledHomeWidget(widgetId: 11, kind: HomeWidgetKind.week),
          InstalledHomeWidget(widgetId: 12, kind: HomeWidgetKind.yearPixels),
          InstalledHomeWidget(widgetId: 13, kind: HomeWidgetKind.focus),
          InstalledHomeWidget(widgetId: 14, kind: HomeWidgetKind.notebook),
          InstalledHomeWidget(widgetId: 15, kind: HomeWidgetKind.timeProgress),
          InstalledHomeWidget(widgetId: 16, kind: HomeWidgetKind.quickShortcut),
          InstalledHomeWidget(widgetId: 17, kind: HomeWidgetKind.habits),
        ],
        features: const AppFeatures(
          todos: true,
          todoFocus: true,
          anniversaries: true,
          notebooks: true,
          ai: true,
        ),
      ),
    );
    final encoded = '${const JsonEncoder.withIndent('  ').convert(snapshot)}\n';
    final file = File(_fixturePath);
    if (Platform.environment['UPDATE_WIDGET_FIXTURE'] == '1') {
      file.parent.createSync(recursive: true);
      file.writeAsStringSync(encoded);
    }
    expect(file.readAsStringSync(), encoded);
  });
}

/// 渲染夹具的数据：几个纪念日（置顶、每年、不重复的将来与过去）、这个月的
/// 心情与日记、往年今天的日记（有照片的与只有文字的）与最近几篇。照片路径以
/// [kFakeHomeWidgetImagePrefix] 开头，Kotlin 渲染测试换成现画的图片。
FakeHomeWidgetData _fixtureData() => FakeHomeWidgetData(
  words: 1284,
  dueDates: <String?>['2026-11-14', '2026-11-15', '2026-11-15'],
  notebooks: <String, String>{'nb-travel': '旅行'},
  anniversaryRows: <Anniversary>[
    testAnniversary(id: 1, title: '在一起', baseDate: '2021-12-03'),
    testAnniversary(
      id: 2,
      title: '妈妈生日',
      baseDate: '1968-11-15',
      isPinned: true,
    ),
    testAnniversary(
      id: 3,
      title: '考研',
      baseDate: '2026-12-20',
      recurrence: AnniversaryRecurrence.once,
    ),
    testAnniversary(
      id: 4,
      title: '搬进新家',
      baseDate: '2025-03-01',
      recurrence: AnniversaryRecurrence.once,
    ),
  ],
  moods: <String, DayMood>{
    ..._fixtureYearMoods(),
    '2026-11-02': DayMood.great,
    '2026-11-05': DayMood.bad,
    '2026-11-09': DayMood.good,
    '2026-11-12': DayMood.awful,
    '2026-11-13': DayMood.meh,
    '2026-11-15': DayMood.good,
  },
  markers: <DiaryCalendarMarker>[
    for (final day in <int>[1, 2, 3, 6, 9, 10, 14, 15])
      DiaryCalendarMarker(
        diaryId: 'd$day',
        createdAt: DateTime(2026, 11, day, 21),
        wordCount: 300,
      ),
    // 更早的日子（写作统计的热力图）：大约隔两三天写一篇，字数有多有少。
    for (var i = 16; i < 371; i++)
      if (i % 3 != 0 && i % 7 != 2)
        DiaryCalendarMarker(
          diaryId: 'e$i',
          createdAt: DateTime(2026, 11, 15 - i, 20),
          wordCount: (i * 137) % 1900,
        ),
  ],
  open: <TodoRow>[
    _todo('交房租', due: '2026-11-14', priority: 2),
    _todo('给妈妈打电话', due: '2026-11-15', minute: 19 * 60 + 30),
    _todo('跑步 5 公里', due: '2026-11-15', repeat: true, list: 'list-health'),
    _todo('买菜', due: '2026-11-16'),
    _todo('读完《额尔古纳河右岸》', list: 'list-reading'),
    _todo('整理照片'),
  ],
  completed: <TodoRow>[
    _todo('晨间日记', due: '2026-11-15', completedAt: DateTime(2026, 11, 15, 8)),
    _todo('昨天的事', due: '2026-11-14', completedAt: DateTime(2026, 11, 14, 22)),
  ],
  lists: <TodoListRow>[_list('list-health', '健康'), _list('list-reading', '阅读')],
  diaries: [
    fakeWidgetDiary(
      'otd-sea',
      DateTime(2023, 11, 15, 20, 10),
      title: '第一次去海边',
      text: '风很大，浪一层一层地扑过来。我们在礁石上坐到天黑，回去的路上谁都没说话。',
      cover: '/fixture/sea.png',
      mood: '😊',
    ),
    fakeWidgetDiary(
      'otd-start',
      DateTime(2021, 11, 15, 9),
      text: '今天开始写日记。希望能坚持下去，哪怕每天只写一句。',
    ),
    fakeWidgetDiary(
      'recent-run',
      DateTime(2026, 11, 15, 7, 40),
      title: '晨跑',
      text: '五公里，配速比上周快了二十秒。',
      images: <String>['/fixture/run.png'],
      mood: '💪',
    ),
    fakeWidgetDiary(
      'recent-book',
      DateTime(2026, 11, 14, 22),
      title: '读书笔记',
      text: '“我是雨和雪的老熟人了。”',
    ),
    fakeWidgetDiary(
      'recent-market',
      DateTime(2026, 11, 12, 18),
      title: '周末的市集',
      text: '买了一束干花和两罐蜂蜜。',
      cover: '/fixture/market.png',
    ),
    fakeWidgetDiary(
      'recent-rain',
      DateTime(2026, 11, 8, 21),
      text: '下了一整天雨，窝在家里把旧照片整理完了。',
    ),
    fakeWidgetDiary('recent-walk', DateTime(2026, 11, 2, 16), title: '散步'),
  ],
  focusSessions: <HomeWidgetFocusSession>[
    HomeWidgetFocusSession(
      title: '写周报与整理笔记',
      focusedSeconds: 25 * 60,
      endedAt: DateTime(2026, 11, 15, 14, 15),
    ),
    HomeWidgetFocusSession(
      title: '阅读《设计心理学》',
      focusedSeconds: 30 * 60,
      endedAt: DateTime(2026, 11, 15, 11, 0),
    ),
    HomeWidgetFocusSession(
      title: '',
      focusedSeconds: 30 * 60,
      endedAt: DateTime(2026, 11, 15, 9, 20),
    ),
  ],
  notebookDetails: <HomeWidgetNotebookSummary>[
    HomeWidgetNotebookSummary(
      notebook: NotebookView(
        NotebookRow(
          id: 1,
          notebookId: 'nb-travel',
          name: '旅行手账',
          kind: NotebookKind.manual.name,
          visibility: NotebookVisibility.normal.name,
          payload: NotebookPayload(
            description: '记录每一次出发、山海风物与路上的好心情。',
            icon: 'plane',
            goal: NotebookGoal(period: NotebookGoalPeriod.week, target: 3),
          ).encode(),
          sortOrder: 0,
          isPinned: false,
          isClosed: false,
          createdAt: DateTime(2024),
          updatedAt: DateTime(2026, 11, 14),
        ),
      ),
      entryCount: 42,
      lastEntryAt: DateTime(2026, 11, 14, 20),
      entryCreatedAts: <DateTime>[
        DateTime(2026, 11, 12, 18),
        DateTime(2026, 11, 14, 20),
      ],
    ),
  ],
  habits: <TodoRow>[
    _habitRow(
      'habit-water',
      '喝水',
      TodoHabit(
        kind: TodoHabitKind.amount,
        goal: 2000,
        unit: 'ml',
        presets: const <double>[250, 500],
        iconKey: 'water',
        colorKey: 'FF006876',
      ),
    ),
    _habitRow(
      'habit-run',
      '跑步',
      TodoHabit(
        kind: TodoHabitKind.amount,
        goal: 5,
        unit: 'km',
        presets: const <double>[1, 2],
        iconKey: 'run',
        colorKey: 'FF8B5023',
      ),
    ),
    _habitRow(
      'habit-words',
      '背单词',
      TodoHabit(
        kind: TodoHabitKind.amount,
        goal: 50,
        unit: '个',
        presets: const <double>[10, 20],
        iconKey: 'language',
        colorKey: 'FF3B6939',
      ),
    ),
    _habitRow(
      'habit-coffee',
      '少喝咖啡',
      TodoHabit(
        kind: TodoHabitKind.amount,
        mode: TodoHabitGoalMode.atMost,
        goal: 2,
        unit: '杯',
        presets: const <double>[1],
        iconKey: 'coffee',
        colorKey: 'FF794F81',
      ),
    ),
  ],
  checkins: <TodoCheckinRow>[
    for (final day in <String>[
      '2026-11-09',
      '2026-11-10',
      '2026-11-11',
      '2026-11-12',
      '2026-11-13',
      '2026-11-14',
    ])
      _checkin('habit-water', day, value: 2000),
    _checkin('habit-water', '2026-11-15', value: 1500),
    _checkin('habit-run', '2026-11-15', value: 2),
    _checkin('habit-words', '2026-11-15', value: 50),
    _checkin('habit-coffee', '2026-11-15', value: 1),
  ],
);

Map<String, DayMood> _fixtureYearMoods() {
  const palette = <DayMood>[
    DayMood.good,
    DayMood.great,
    DayMood.meh,
    DayMood.good,
    DayMood.great,
    DayMood.bad,
    DayMood.good,
    DayMood.awful,
  ];
  final map = <String, DayMood>{};
  for (var i = 1; i < 319; i++) {
    final day = DateTime(2026, 1, 1 + i);
    if (day.isAfter(DateTime(2026, 11, 1)) &&
        day.isBefore(DateTime(2026, 11, 16))) {
      continue;
    }
    if ((i * 7 + 3) % 10 < 7) {
      map[homeWidgetDayKey(day)] =
          palette[(i * 3 + day.month) % palette.length];
    }
  }
  return map;
}

var _nextTodo = 0;

TodoRow _todo(
  String title, {
  String? due,
  int? minute,
  int priority = 0,
  bool repeat = false,
  String? list,
  DateTime? completedAt,
}) {
  final id = _nextTodo++;
  return TodoRow(
    id: id,
    todoId: 'todo-$id',
    listId: list,
    title: title,
    note: '',
    priority: priority,
    dueDate: due,
    dueMinute: minute,
    reminders: '[]',
    repeat: repeat ? '{"freq":"daily"}' : null,
    steps: '[]',
    completedAt: completedAt,
    sortOrder: 0,
    metadata: '{}',
    createdAt: DateTime(2026),
    updatedAt: DateTime(2026),
  );
}

TodoListRow _list(String id, String name) => TodoListRow(
  id: id.hashCode,
  listId: id,
  name: name,
  colorKey: 'blue',
  iconKey: 'list',
  sortOrder: 0,
  metadata: '{}',
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

TodoRow _habitRow(String id, String title, TodoHabit habit) => TodoRow(
  id: id.hashCode,
  todoId: id,
  title: title,
  note: '',
  priority: 0,
  reminders: '[]',
  steps: '[]',
  habit: habit.encode(),
  sortOrder: 0,
  metadata: '{}',
  createdAt: DateTime(2026, 1, 1),
  updatedAt: DateTime(2026, 11, 15),
);

TodoCheckinRow _checkin(
  String todoId,
  String day, {
  TodoCheckinKind kind = TodoCheckinKind.log,
  double value = 1,
}) => TodoCheckinRow(
  id: '$todoId|$day|$value'.hashCode,
  checkinId: 'chk-$todoId-$day-$value',
  todoId: todoId,
  day: day,
  kind: kind.name,
  value: value,
  metadata: '{}',
  createdAt: DateTime(2026, 11, 15, 9),
);
