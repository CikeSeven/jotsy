import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/services/home_widgets/home_widget_content.dart';
import 'package:node_diary/core/services/home_widgets/home_widget_kind.dart';
import 'package:node_diary/core/services/home_widgets/home_widget_launch.dart';
import 'package:node_diary/core/services/home_widgets/home_widget_settings.dart';
import 'package:node_diary/core/services/home_widgets/home_widget_style.dart';

void main() {
  group('HomeWidgetSettings.decode', () {
    test('empty, broken or non-object raw text gives empty settings', () {
      for (final raw in <String?>[null, '', '  ', '{', '[1]', '"x"']) {
        final settings = HomeWidgetSettings.decode(raw);
        expect(settings.instances, isEmpty, reason: '$raw');
        expect(settings.pending, isEmpty, reason: '$raw');
      }
    });

    test('drops instances of unknown kinds and keeps the rest', () {
      final settings = HomeWidgetSettings.decode(
        jsonEncode(<String, Object?>{
          'instances': <String, Object?>{
            '7': <String, Object?>{'kind': 'today'},
            '8': <String, Object?>{'kind': 'from_the_future'},
            'not-a-number': <String, Object?>{'kind': 'today'},
          },
        }),
      );
      expect(settings.instances.keys, <int>[7]);
      expect(settings.instances[7]!.kind, HomeWidgetKind.today);
    });

    test('a bad style field only resets that field', () {
      final settings = HomeWidgetSettings.decode(
        jsonEncode(<String, Object?>{
          'instances': <String, Object?>{
            '1': <String, Object?>{
              'kind': 'today',
              'style': <String, Object?>{
                'background': 'vivid',
                'opacity': 'very',
                'textScale': 9,
                'radius': 12,
              },
            },
          },
        }),
      );
      final style = settings.instances[1]!.style;
      expect(style.background, HomeWidgetBackground.vivid);
      expect(style.opacity, 1);
      expect(style.textScale, HomeWidgetStyle.maxTextScale);
      expect(style.cornerRadius, 12);
    });

    test('round-trips through encode', () {
      final original = HomeWidgetSettings.empty
          .withInstance(
            3,
            HomeWidgetInstance.defaultsFor(
              HomeWidgetKind.quickCapture,
            ).copyWith(
              style: const HomeWidgetStyle(
                palette: HomeWidgetPalette.seed,
                seed: 0xFF2E9488,
                cornerRadius: 24,
              ),
              content: const QuickCaptureContent(
                actions: <QuickCaptureAction>[QuickCaptureAction.search],
                notebookId: 'nb-1',
                chapterId: 'ch-1',
              ),
            ),
          )
          .withPending(
            HomeWidgetInstance.defaultsFor(HomeWidgetKind.today),
            DateTime(2026, 11, 15, 9),
          );
      final decoded = HomeWidgetSettings.decode(original.encode());
      expect(decoded.instances, original.instances);
      expect(decoded.pending.single.instance.kind, HomeWidgetKind.today);
      expect(decoded.pending.single.requestedAt, DateTime(2026, 11, 15, 9));
    });
  });

  group('HomeWidgetSettings.reconcile', () {
    final now = DateTime(2026, 11, 15, 12);
    final designed = HomeWidgetInstance.defaultsFor(
      HomeWidgetKind.today,
    ).copyWith(style: const HomeWidgetStyle(accent: HomeWidgetAccent.tertiary));

    test('nothing to change returns null', () {
      final settings = HomeWidgetSettings.empty.withInstance(
        1,
        HomeWidgetInstance.defaultsFor(HomeWidgetKind.today),
      );
      expect(settings.reconcile({1: HomeWidgetKind.today}, now), isNull);
    });

    test('forgets widgets that left the home screen', () {
      final settings = HomeWidgetSettings.empty
          .withInstance(1, HomeWidgetInstance.defaultsFor(HomeWidgetKind.today))
          .withInstance(
            2,
            HomeWidgetInstance.defaultsFor(HomeWidgetKind.quickCapture),
          );
      final next = settings.reconcile({2: HomeWidgetKind.quickCapture}, now)!;
      expect(next.instances.keys, <int>[2]);
    });

    test('a new widget of the same kind claims the pending design', () {
      final settings = HomeWidgetSettings.empty.withPending(
        designed,
        now.subtract(const Duration(minutes: 2)),
      );
      final next = settings.reconcile(<int, HomeWidgetKind>{
        5: HomeWidgetKind.quickCapture,
        9: HomeWidgetKind.today,
      }, now)!;
      expect(next.instances[9], designed);
      expect(next.instances.containsKey(5), isFalse);
      expect(next.pending, isEmpty);
    });

    test('an expired pending design is dropped, not claimed', () {
      final settings = HomeWidgetSettings.empty.withPending(
        designed,
        now.subtract(
          HomeWidgetSettings.pendingLifetime + const Duration(minutes: 1),
        ),
      );
      final next = settings.reconcile({9: HomeWidgetKind.today}, now)!;
      expect(next.instances, isEmpty);
      expect(next.pending, isEmpty);
    });

    test('designing the same kind again replaces the pending design', () {
      final first = HomeWidgetSettings.empty.withPending(
        HomeWidgetInstance.defaultsFor(HomeWidgetKind.today),
        now,
      );
      final second = first.withPending(designed, now);
      expect(second.pending.single.instance, designed);
    });
  });

  group('content parsing', () {
    test(
      'quick capture drops unknown and repeated actions, keeps at most 5',
      () {
        final content =
            HomeWidgetContent.fromJson(
                  HomeWidgetKind.quickCapture,
                  <String, Object?>{
                    'actions': <Object?>[
                      'todo',
                      'todo',
                      'teleport',
                      'write',
                      'camera',
                      'voice',
                      'search',
                      'calendar',
                    ],
                    'notebook': '',
                  },
                )
                as QuickCaptureContent;
        expect(content.actions, <QuickCaptureAction>[
          QuickCaptureAction.todo,
          QuickCaptureAction.write,
          QuickCaptureAction.camera,
          QuickCaptureAction.voice,
          QuickCaptureAction.search,
        ]);
        expect(content.notebookId, isNull);
      },
    );

    test('quick capture with no valid action falls back to the defaults', () {
      final content =
          HomeWidgetContent.fromJson(
                HomeWidgetKind.quickCapture,
                <String, Object?>{
                  'actions': <Object?>['nope'],
                },
              )
              as QuickCaptureContent;
      expect(content.actions, QuickCaptureContent.defaults.actions);
    });

    test(
      'quick capture keeps a valid chapter and clears it when notebook changes',
      () {
        final parsed =
            HomeWidgetContent.fromJson(
                  HomeWidgetKind.quickCapture,
                  <String, Object?>{'notebook': 'nb-1', 'chapter': 'ch-1'},
                )
                as QuickCaptureContent;
        expect(parsed.notebookId, 'nb-1');
        expect(parsed.chapterId, 'ch-1');
        expect(
          HomeWidgetContent.fromJson(
            HomeWidgetKind.quickCapture,
            parsed.toJson(),
          ),
          parsed,
        );

        // 缺少日记本时孤立的章节被丢弃。
        final orphan =
            HomeWidgetContent.fromJson(
                  HomeWidgetKind.quickCapture,
                  <String, Object?>{'chapter': 'ch-1'},
                )
                as QuickCaptureContent;
        expect(orphan.notebookId, isNull);
        expect(orphan.chapterId, isNull);

        // 切换或清空日记本会自动清空章节；重选同一本则保留。
        expect(parsed.copyWith(notebookId: () => 'nb-2').chapterId, isNull);
        expect(parsed.copyWith(notebookId: () => null).chapterId, isNull);
        expect(parsed.copyWith(notebookId: () => 'nb-1').chapterId, 'ch-1');
        expect(
          parsed
              .copyWith(notebookId: () => 'nb-2', chapterId: () => 'ch-2')
              .chapterId,
          'ch-2',
        );
      },
    );

    test('today content keeps valid fields and resets broken ones', () {
      final content =
          HomeWidgetContent.fromJson(HomeWidgetKind.today, <String, Object?>{
                'lunar': 'never',
                'holiday': 42,
                'yearProgress': true,
                'tap': 'write',
              })
              as TodayContent;
      expect(content.lunar, HomeWidgetAlmanacMode.never);
      expect(content.holiday, TodayContent.defaults.holiday);
      expect(content.showYearProgress, isTrue);
      expect(content.tapAction, TodayTapAction.write);
    });

    test('on this day keeps a known match and resets broken fields', () {
      final content =
          HomeWidgetContent.fromJson(
                HomeWidgetKind.onThisDay,
                <String, Object?>{
                  'match': 'sameMonth',
                  'photo': 'yes',
                  'excerpt': false,
                },
              )
              as OnThisDayContent;
      expect(content.match, OnThisDayMatch.sameMonth);
      expect(content.showPhoto, OnThisDayContent.defaults.showPhoto);
      expect(content.showExcerpt, isFalse);
      expect(
        HomeWidgetContent.fromJson(HomeWidgetKind.onThisDay, content.toJson()),
        content,
      );
    });

    test('writing stats and photo memories reset broken fields', () {
      final stats =
          HomeWidgetContent.fromJson(
                HomeWidgetKind.writingStats,
                <String, Object?>{
                  'basis': 'words',
                  'heatmap': 'no',
                  'goal': 999,
                },
              )
              as WritingStatsContent;
      expect(stats.basis, WritingHeatBasis.words);
      expect(stats.showHeatmap, WritingStatsContent.defaults.showHeatmap);
      expect(stats.monthlyGoal, WritingStatsContent.maxMonthlyGoal);
      final photos =
          HomeWidgetContent.fromJson(
                HomeWidgetKind.photoMemories,
                <String, Object?>{
                  'source': 'notebook',
                  'notebook': 'nb',
                  'date': false,
                  'shape': 'clover4',
                },
              )
              as PhotoMemoriesContent;
      expect(photos.source, PhotoMemorySource.notebook);
      expect(photos.notebookId, 'nb');
      expect(photos.showDate, isFalse);
      expect(photos.shape, PhotoMemoryShape.clover4);
      expect(
        HomeWidgetContent.fromJson(
          HomeWidgetKind.photoMemories,
          photos.toJson(),
        ),
        photos,
      );
      final badShape =
          HomeWidgetContent.fromJson(
                HomeWidgetKind.photoMemories,
                <String, Object?>{'shape': 'octagon'},
              )
              as PhotoMemoriesContent;
      expect(badShape.shape, PhotoMemoriesContent.defaults.shape);
    });

    test('new widget kinds round-trip and reset broken fields', () {
      final glance =
          HomeWidgetContent.fromJson(HomeWidgetKind.glance, <String, Object?>{
                'lunar': 'always',
                'streak': false,
                'todos': 'bad',
                'mood': false,
                'anniversary': false,
                'onThisDay': false,
              })
              as GlanceContent;
      expect(glance.lunar, HomeWidgetAlmanacMode.always);
      expect(glance.showStreak, isFalse);
      expect(glance.showTodos, GlanceContent.defaults.showTodos);
      expect(glance.showMood, isFalse);
      expect(glance.showAnniversary, isFalse);
      expect(glance.showOnThisDay, isFalse);
      expect(
        HomeWidgetContent.fromJson(HomeWidgetKind.glance, glance.toJson()),
        glance,
      );

      final week =
          HomeWidgetContent.fromJson(HomeWidgetKind.week, <String, Object?>{
                'moods': false,
                'words': 1,
              })
              as WeekContent;
      expect(week.showMoods, isFalse);
      expect(week.showWords, WeekContent.defaults.showWords);
      expect(
        HomeWidgetContent.fromJson(HomeWidgetKind.week, week.toJson()),
        week,
      );

      final yearPixels =
          HomeWidgetContent.fromJson(
                HomeWidgetKind.yearPixels,
                <String, Object?>{'legend': false, 'summary': false},
              )
              as YearPixelsContent;
      expect(yearPixels.showLegend, isFalse);
      expect(yearPixels.showSummary, isFalse);
      expect(
        HomeWidgetContent.fromJson(
          HomeWidgetKind.yearPixels,
          yearPixels.toJson(),
        ),
        yearPixels,
      );

      final focus =
          HomeWidgetContent.fromJson(HomeWidgetKind.focus, <String, Object?>{
                'goalMinutes': 5,
                'sessions': false,
              })
              as FocusContent;
      expect(focus.dailyGoalMinutes, FocusContent.minDailyGoalMinutes);
      expect(focus.showSessions, isFalse);
      expect(
        HomeWidgetContent.fromJson(HomeWidgetKind.focus, focus.toJson()),
        focus,
      );

      final notebook =
          HomeWidgetContent.fromJson(HomeWidgetKind.notebook, <String, Object?>{
                'notebook': 'nb-travel',
                'goal': false,
                'desc': false,
                'smallTap': 'open',
              })
              as NotebookWidgetContent;
      expect(notebook.notebookId, 'nb-travel');
      expect(notebook.showGoal, isFalse);
      expect(notebook.showDescription, isFalse);
      expect(notebook.smallTapAction, NotebookSmallTapAction.open);
      expect(
        HomeWidgetContent.fromJson(HomeWidgetKind.notebook, notebook.toJson()),
        notebook,
      );

      final shortcut =
          HomeWidgetContent.fromJson(
                HomeWidgetKind.quickShortcut,
                <String, Object?>{
                  'action': 'mindMap',
                  'notebook': 'nb-travel',
                  'chapter': 'ch-1',
                  'status': false,
                },
              )
              as QuickShortcutContent;
      expect(shortcut.action, QuickCaptureAction.mindMap);
      expect(shortcut.notebookId, 'nb-travel');
      expect(shortcut.chapterId, 'ch-1');
      expect(shortcut.showStatus, isFalse);
      expect(
        HomeWidgetContent.fromJson(
          HomeWidgetKind.quickShortcut,
          shortcut.toJson(),
        ),
        shortcut,
      );
      final brokenShortcut =
          HomeWidgetContent.fromJson(
                HomeWidgetKind.quickShortcut,
                <String, Object?>{'action': 'warp', 'chapter': 'ch-1'},
              )
              as QuickShortcutContent;
      expect(brokenShortcut.action, QuickShortcutContent.defaults.action);
      expect(brokenShortcut.chapterId, isNull);

      final habits =
          HomeWidgetContent.fromJson(HomeWidgetKind.habits, <String, Object?>{
                'mode': 'single',
                'habit': 'h-water',
                'tap': 'open',
              })
              as HabitsWidgetContent;
      expect(habits.mode, HabitsWidgetMode.single);
      expect(habits.habitId, 'h-water');
      expect(habits.tapAction, HabitsTapAction.open);
      expect(
        HomeWidgetContent.fromJson(HomeWidgetKind.habits, habits.toJson()),
        habits,
      );
      expect(
        HomeWidgetContent.fromJson(HomeWidgetKind.habits, <String, Object?>{
          'mode': 'all',
          'tap': 'jump',
        }),
        HabitsWidgetContent.defaults,
      );

      final metricStats =
          HomeWidgetContent.fromJson(
                HomeWidgetKind.writingStats,
                <String, Object?>{'metric': 'totalWords'},
              )
              as WritingStatsContent;
      expect(metricStats.primaryMetric, WritingStatsMetric.totalWords);
      expect(
        HomeWidgetContent.fromJson(
          HomeWidgetKind.writingStats,
          metricStats.toJson(),
        ),
        metricStats,
      );
      expect(
        (HomeWidgetContent.fromJson(
                  HomeWidgetKind.writingStats,
                  <String, Object?>{'metric': 'unknownMetric'},
                )
                as WritingStatsContent)
            .primaryMetric,
        WritingStatsMetric.streak,
      );

      final timeProgress =
          HomeWidgetContent.fromJson(
                HomeWidgetKind.timeProgress,
                <String, Object?>{'period': 'month'},
              )
              as TimeProgressContent;
      expect(timeProgress.period, TimeProgressPeriod.month);
      expect(
        HomeWidgetContent.fromJson(
          HomeWidgetKind.timeProgress,
          timeProgress.toJson(),
        ),
        timeProgress,
      );
      expect(
        HomeWidgetContent.fromJson(
          HomeWidgetKind.timeProgress,
          <String, Object?>{'period': 'decade'},
        ),
        TimeProgressContent.defaults,
      );
    });

    test('recent entries keep the source and drop empty ids', () {
      final content =
          HomeWidgetContent.fromJson(
                HomeWidgetKind.recentDiaries,
                <String, Object?>{
                  'source': 'tag',
                  'tag': '旅行',
                  'notebook': '',
                  'photos': false,
                },
              )
              as RecentDiariesContent;
      expect(content.source, RecentDiariesSource.tag);
      expect(content.tagName, '旅行');
      expect(content.notebookId, isNull);
      expect(content.showPhotos, isFalse);
      expect(content.showExcerpt, isTrue);
      expect(
        HomeWidgetContent.fromJson(
          HomeWidgetKind.recentDiaries,
          <String, Object?>{'source': 'everything'},
        ),
        RecentDiariesContent.defaults,
      );
    });
  });

  group('HomeWidgetStyle', () {
    test('seed palette key is the ARGB in hex', () {
      const style = HomeWidgetStyle(
        palette: HomeWidgetPalette.seed,
        seed: 0xFF2E9488,
      );
      expect(style.paletteKey, 'seed:FF2E9488');
      expect(style.toNative()['palette'], 'seed:FF2E9488');
    });

    test('seed palette without a seed falls back to the app palette', () {
      const style = HomeWidgetStyle(palette: HomeWidgetPalette.seed);
      expect(style.paletteKey, 'app');
    });

    test('opacity is clamped to the minimum', () {
      final style = HomeWidgetStyle.fromJson(<String, Object?>{'opacity': 0});
      expect(style.opacity, HomeWidgetStyle.minOpacity);
    });

    test('system corners are sent to native as -1', () {
      expect(HomeWidgetStyle.defaults.toNative()['radius'], -1);
    });
  });

  group('HomeWidgetLaunch.parse', () {
    test('ignores links that are not widget links', () {
      expect(HomeWidgetLaunch.parse(null), isNull);
      expect(HomeWidgetLaunch.parse(Uri.parse('https://widget/write')), isNull);
      expect(HomeWidgetLaunch.parse(Uri.parse('jotsy://other/write')), isNull);
    });

    test('write carries the notebook and optional chapter', () {
      final launch = HomeWidgetLaunch.parse(
        Uri.parse('jotsy://widget/write?notebook=nb-1'),
      );
      expect(launch, isA<HomeWidgetWriteLaunch>());
      final writeLaunch = launch! as HomeWidgetWriteLaunch;
      expect(writeLaunch.notebookId, 'nb-1');
      expect(writeLaunch.chapterId, isNull);
      expect(writeLaunch.capture, isNull);

      final withChapter =
          HomeWidgetLaunch.parse(
                Uri.parse(
                  'jotsy://widget/write?notebook=nb-1&chapter=ch-2&with=camera',
                ),
              )!
              as HomeWidgetWriteLaunch;
      expect(withChapter.notebookId, 'nb-1');
      expect(withChapter.chapterId, 'ch-2');
      expect(withChapter.capture, HomeWidgetCapture.camera);

      // 没有日记本时丢弃章节参数。
      final orphanChapter =
          HomeWidgetLaunch.parse(
                Uri.parse('jotsy://widget/write?chapter=ch-2'),
              )!
              as HomeWidgetWriteLaunch;
      expect(orphanChapter.notebookId, isNull);
      expect(orphanChapter.chapterId, isNull);
    });

    test('write can start with the camera, recording or mind map', () {
      HomeWidgetCapture? capture(String query) =>
          (HomeWidgetLaunch.parse(Uri.parse('jotsy://widget/write?$query'))!
                  as HomeWidgetWriteLaunch)
              .capture;
      expect(capture('with=camera'), HomeWidgetCapture.camera);
      expect(capture('with=voice&notebook=nb'), HomeWidgetCapture.voice);
      expect(capture('with=mind_map&notebook=nb'), HomeWidgetCapture.mindMap);
      expect(capture('with=video'), isNull);
    });

    test('browse, habits, habit detail and ai parse their targets', () {
      expect(
        HomeWidgetLaunch.parse(Uri.parse('jotsy://widget/browse')),
        isA<HomeWidgetBrowseDiariesLaunch>(),
      );
      expect(
        HomeWidgetLaunch.parse(Uri.parse('jotsy://widget/habits')),
        isA<HomeWidgetHabitsLaunch>(),
      );
      final habit =
          HomeWidgetLaunch.parse(Uri.parse('jotsy://widget/habit?id=h-1'))!
              as HomeWidgetHabitDetailLaunch;
      expect(habit.todoId, 'h-1');
      expect(
        HomeWidgetLaunch.parse(Uri.parse('jotsy://widget/habit')),
        isA<HomeWidgetHabitsLaunch>(),
      );
      expect(
        HomeWidgetLaunch.parse(Uri.parse('jotsy://widget/ai')),
        isA<HomeWidgetAiLaunch>(),
      );
    });

    test('explore opens the explore tab', () {
      expect(
        HomeWidgetLaunch.parse(Uri.parse('jotsy://widget/explore')),
        isA<HomeWidgetExploreLaunch>(),
      );
    });

    test('todos, focus and notebook parse their targets', () {
      expect(
        HomeWidgetLaunch.parse(Uri.parse('jotsy://widget/todos')),
        isA<HomeWidgetTodosLaunch>(),
      );
      final focusOpen =
          HomeWidgetLaunch.parse(Uri.parse('jotsy://widget/focus'))!
              as HomeWidgetFocusLaunch;
      expect(focusOpen.start, isFalse);
      final focusStart =
          HomeWidgetLaunch.parse(Uri.parse('jotsy://widget/focus?start=1'))!
              as HomeWidgetFocusLaunch;
      expect(focusStart.start, isTrue);
      final notebook =
          HomeWidgetLaunch.parse(
                Uri.parse('jotsy://widget/notebook?id=nb-travel'),
              )!
              as HomeWidgetNotebookLaunch;
      expect(notebook.notebookId, 'nb-travel');
      expect(
        HomeWidgetLaunch.parse(Uri.parse('jotsy://widget/notebook')),
        isA<HomeWidgetOpenAppLaunch>(),
      );
    });

    test('diary needs an id', () {
      final launch =
          HomeWidgetLaunch.parse(Uri.parse('jotsy://widget/diary?id=d-1'))!
              as HomeWidgetDiaryLaunch;
      expect(launch.diaryId, 'd-1');
      expect(
        HomeWidgetLaunch.parse(Uri.parse('jotsy://widget/diary')),
        isA<HomeWidgetOpenAppLaunch>(),
      );
    });

    test('calendar rejects impossible dates', () {
      final good =
          HomeWidgetLaunch.parse(
                Uri.parse('jotsy://widget/calendar?day=2026-11-15'),
              )!
              as HomeWidgetCalendarLaunch;
      expect(good.day, DateTime(2026, 11, 15));
      final bad =
          HomeWidgetLaunch.parse(
                Uri.parse('jotsy://widget/calendar?day=2026-02-31'),
              )!
              as HomeWidgetCalendarLaunch;
      expect(bad.day, isNull);
    });

    test('configure needs an id and keeps a known kind', () {
      final launch =
          HomeWidgetLaunch.parse(
                Uri.parse('jotsy://widget/configure?id=12&kind=today'),
              )!
              as HomeWidgetConfigureLaunch;
      expect(launch.widgetId, 12);
      expect(launch.kind, HomeWidgetKind.today);
      expect(
        HomeWidgetLaunch.parse(Uri.parse('jotsy://widget/configure?id=x')),
        isA<HomeWidgetOpenAppLaunch>(),
      );
    });

    test('unknown targets just open the app', () {
      expect(
        HomeWidgetLaunch.parse(Uri.parse('jotsy://widget/somewhere')),
        isA<HomeWidgetOpenAppLaunch>(),
      );
    });
  });

  test('every kind maps back from its Android receiver class name', () {
    for (final kind in HomeWidgetKind.values) {
      expect(
        HomeWidgetKind.byAndroidClassName(kind.qualifiedAndroidName),
        kind,
      );
      expect(HomeWidgetKind.byId(kind.id), kind);
    }
    expect(HomeWidgetKind.byAndroidClassName('com.other.Widget'), isNull);
  });

  test(
    'pending pin excludes pre-existing uncustomized instances on reconcile',
    () {
      final now = DateTime(2026, 11, 15, 10);
      const voice = HomeWidgetInstance(
        kind: HomeWidgetKind.quickShortcut,
        content: QuickShortcutContent(action: QuickCaptureAction.voice),
      );
      final staged = HomeWidgetSettings.empty.withPending(
        voice,
        now,
        existingIds: const <int>{10},
      );
      // 持久化往返保留 existingIds。
      final roundTrip = HomeWidgetSettings.decode(staged.encode());
      expect(roundTrip.pending.single.existingIds, const <int>{10});

      // 请求前已存在的 #10 不得抢先领走待领取配置。
      expect(
        roundTrip.reconcile(const <int, HomeWidgetKind>{
          10: HomeWidgetKind.quickShortcut,
        }, now.add(const Duration(seconds: 5))),
        isNull,
      );

      // 手动或系统新添加的 #11 正常领走，#10 保持默认。
      final claimed = roundTrip.reconcile(const <int, HomeWidgetKind>{
        10: HomeWidgetKind.quickShortcut,
        11: HomeWidgetKind.quickShortcut,
      }, now.add(const Duration(seconds: 10)))!;
      expect(claimed.instances.containsKey(10), isFalse);
      expect(claimed.instances[11], voice);
      expect(claimed.pending, isEmpty);
    },
  );

  test('every kind qualifiedAndroidName matches AndroidManifest receivers', () {
    final manifest = File(
      'android/app/src/main/AndroidManifest.xml',
    ).readAsStringSync();
    final declared = <String>{
      for (final match in RegExp(
        r'android:name="(\.[A-Za-z0-9_.]+WidgetReceiver)"',
      ).allMatches(manifest))
        'com.jotsy.diary${match.group(1)!}',
    };
    expect(
      HomeWidgetKind.values.map((kind) => kind.qualifiedAndroidName).toSet(),
      equals(declared),
    );
  });
}
