// 桌面小组件预览用的示例数据（启动器的小组件列表：Android 15+ 的生成预览与更早系统的
// 预览图）。
//
// 小组件列表谁都能翻，开着应用锁也一样，所以预览一律不用用户自己的日记、待办与纪念日，
// 只用这里按界面语言写好的示例：几篇日记（有照片的、只有文字的）、几项待办、两个纪念日、
// 一年的写作记录与心情、专注记录和一本日记本。快照的构建、配色与文案与真实快照完全同一套
// （`HomeWidgetSnapshotBuilder`），只是数据换成了这里。
//
// 示例照片不是文件：路径写成 `sample:<名字>`，原生按名字画一幅平涂的小风景
// （`WidgetBitmaps.photo`）。

import 'dart:convert';
import 'dart:ui' show Color;

import '../../../core/database/app_database.dart';
import '../../../core/services/app_features.dart';
import '../../../core/services/day_start_settings.dart';
import '../../../core/services/home_widgets/home_widget_content.dart';
import '../../../core/services/home_widgets/home_widget_kind.dart';
import '../../../core/services/home_widgets/home_widget_settings.dart';
import '../../../core/services/settings_service.dart';
import '../../../l10n/app_localizations.dart';
import '../../calendar/models/calendar_display_options.dart';
import '../../notebooks/viewmodels/notebook_view.dart';
import 'home_widget_data_source.dart';
import 'home_widget_snapshot_builder.dart';
import 'home_widget_today_section.dart';

/// 示例照片路径的前缀（原生按名字画示例图）。
const String kHomeWidgetSamplePhotoScheme = 'sample:';

/// 预览用的示例快照：全部种类、默认配置、所有相关功能开启、没有应用锁。
Future<Map<String, Object?>> buildHomeWidgetSampleSnapshot({
  required DateTime now,
  required AppLocalizations l10n,
  required Color appSeed,
  CalendarWeekStart weekStart = CalendarWeekStart.locale,
}) => HomeWidgetSnapshotBuilder(HomeWidgetSampleData(l10n, now)).build(
  HomeWidgetSnapshotInput(
    now: now,
    l10n: l10n,
    appSeed: appSeed,
    features: const AppFeatures(
      todos: true,
      anniversaries: true,
      notebooks: true,
      todoFocus: true,
      mindMaps: true,
      ai: true,
    ),
    appLocked: false,
    settings: HomeWidgetSettings.empty,
    installed: const [],
    kinds: HomeWidgetKind.values.toSet(),
    moodOptions: SettingsService.defaultMoodOptions,
    weekStart: weekStart,
  ),
);

class HomeWidgetSampleData implements HomeWidgetDataSource {
  HomeWidgetSampleData(this.l10n, DateTime now)
    : today = DateTime(now.year, now.month, now.day);

  final AppLocalizations l10n;
  final DateTime today;

  DateTime _day(int offset, [int hour = 20, int minute = 0]) =>
      DateTime(today.year, today.month, today.day + offset, hour, minute);

  late final List<DiaryWithTags> _diaries = <DiaryWithTags>[
    _diary(
      'sample-run',
      _day(0, 7, 20),
      title: l10n.homeWidgetSampleDiaryTitle4,
      text: l10n.homeWidgetSampleDiaryExcerpt4,
      image: 'run',
      mood: '😄',
    ),
    _diary(
      'sample-bread',
      _day(-1, 19),
      title: l10n.homeWidgetSampleDiaryTitle2,
      text: l10n.homeWidgetSampleDiaryExcerpt2,
      mood: '😊',
    ),
    _diary(
      'sample-books',
      _day(-4, 16),
      title: l10n.homeWidgetSampleDiaryTitle3,
      text: l10n.homeWidgetSampleDiaryExcerpt3,
      image: 'books',
      mood: '😌',
    ),
    // 往年的今天：三年前带照片的一篇、五年前只有文字的一篇。
    _diary(
      'sample-sea',
      DateTime(today.year - 3, today.month, today.day, 18, 30),
      title: l10n.homeWidgetSampleDiaryTitle1,
      text: l10n.homeWidgetSampleDiaryExcerpt1,
      image: 'sunset',
      mood: '😊',
    ),
    _diary(
      'sample-start',
      DateTime(today.year - 5, today.month, today.day, 9),
      text: l10n.homeWidgetSampleDiaryExcerpt5,
    ),
  ];

  DiaryWithTags _diary(
    String id,
    DateTime createdAt, {
    String title = '',
    required String text,
    String? image,
    String? mood,
  }) {
    final children = <Object?>[
      <String, Object?>{
        'type': 'paragraph',
        'data': <String, Object?>{
          'delta': <Object?>[
            <String, Object?>{'insert': text},
          ],
        },
      },
      if (image != null)
        <String, Object?>{
          'type': 'image',
          'data': <String, Object?>{
            'url': '$kHomeWidgetSamplePhotoScheme$image',
          },
        },
    ];
    return DiaryWithTags(
      diary: Diary(
        id: id.hashCode,
        diaryId: id,
        title: title,
        content: jsonEncode(<String, Object?>{
          'document': <String, Object?>{'type': 'page', 'children': children},
        }),
        contentText: text,
        metadata: mood == null
            ? '{}'
            : jsonEncode(<String, Object?>{
                'context': <String, Object?>{'moodEmoji': mood},
              }),
        createdAt: createdAt,
        updatedAt: createdAt,
        isArchived: false,
        isPinned: false,
        isDeleted: false,
      ),
      tags: const <Tag>[],
    );
  }

  bool _inRange(DateTime at, DateTime start, DateTime end) =>
      !at.isBefore(start) && at.isBefore(end);

  @override
  Future<List<DiaryWithTags>> diariesCreatedInRanges(
    List<(DateTime, DateTime)> ranges,
  ) async => <DiaryWithTags>[
    for (final row in _diaries)
      if (ranges.any(
        (range) => _inRange(row.diary.createdAt, range.$1, range.$2),
      ))
        row,
  ];

  @override
  Future<List<DiaryWithTags>> recentDiaries(
    RecentDiariesSource source, {
    String? notebookId,
    String? tagName,
    required DateTime now,
    required int limit,
    DayBoundary boundary = DayBoundary.midnight,
  }) async => source == RecentDiariesSource.all
      ? _diaries.take(limit).toList()
      : const <DiaryWithTags>[];

  @override
  Future<List<DiaryWithTags>> photoDiaries({
    String? notebookId,
    required DateTime now,
    required int limit,
    DayBoundary boundary = DayBoundary.midnight,
  }) async => <DiaryWithTags>[
    if (notebookId == null)
      for (final row in _diaries)
        if (row.diary.content.contains('"image"')) row,
  ];

  @override
  String? localImage(String source) =>
      source.startsWith(kHomeWidgetSamplePhotoScheme) ? source : null;

  @override
  Future<Map<String, String>> readableNotebooks() async => <String, String>{
    'sample-nb-travel': l10n.homeWidgetSampleNotebookName,
  };

  @override
  Future<Map<String, String>> writableNotebooks() async => <String, String>{
    'sample-nb-travel': l10n.homeWidgetSampleNotebookName,
  };

  @override
  Future<Set<String>> tagNames() async => const <String>{};

  /// 一年的写作记录：最近 7 天连写，较早时有一段 23 天最长连续记录，其余疏密有致。
  @override
  Future<List<DiaryCalendarMarker>> markersBetween(
    DateTime start,
    DateTime end,
  ) async => <DiaryCalendarMarker>[
    for (var offset = 0; offset < 400; offset++)
      if (offset < 7 ||
          (offset >= 40 && offset < 63) ||
          (offset > 7 && offset % 3 != 1 && offset % 11 != 5))
        if (_day(-offset, 21) case final at when _inRange(at, start, end))
          DiaryCalendarMarker(
            diaryId: 'sample-marker-$offset',
            createdAt: at,
            wordCount: offset == 0 ? 860 : 120 + (offset * 173) % 1400,
          ),
  ];

  @override
  Future<int> wordsOn(
    DateTime day, {
    DayBoundary boundary = DayBoundary.midnight,
  }) async => 860;

  @override
  Future<Map<String, DayMood>> dayMoods() async {
    final map = <String, DayMood>{};
    // 最近两周与今年全年的示例心情（偏积极、五档均衡），供月历、本周与心情年历展示。
    final pattern = <DayMood>[
      DayMood.good,
      DayMood.great,
      DayMood.good,
      DayMood.meh,
      DayMood.great,
      DayMood.good,
      DayMood.bad,
      DayMood.great,
      DayMood.good,
      DayMood.awful,
      DayMood.meh,
      DayMood.great,
    ];
    for (var offset = 0; offset < 365; offset++) {
      final d = _day(-offset);
      if (d.year != today.year && offset > 14) continue;
      if (offset == 0) {
        map[homeWidgetDayKey(d)] = DayMood.good;
      } else if (offset < 7 || (offset * 7 + 3) % 10 < 7) {
        map[homeWidgetDayKey(d)] =
            pattern[(offset * 5 + d.month) % pattern.length];
      }
    }
    return map;
  }

  @override
  Future<List<Anniversary>> anniversaries() async => <Anniversary>[
    _anniversary(1, l10n.homeWidgetSampleAnniversary2, _day(9), 1968, true),
    _anniversary(2, l10n.homeWidgetSampleAnniversary1, _day(-120), 2021, false),
  ];

  Anniversary _anniversary(
    int id,
    String title,
    DateTime day,
    int baseYear,
    bool pinned,
  ) {
    final created = DateTime(2020);
    final base = DateTime(baseYear, day.month, day.day);
    return Anniversary(
      id: id,
      anniversaryId: 'sample-anniversary-$id',
      title: title,
      baseDate: homeWidgetDayKey(base),
      recurrence: AnniversaryRecurrence.solarYearly.name,
      note: '',
      isPinned: pinned,
      metadata: '{}',
      createdAt: created,
      updatedAt: created,
    );
  }

  late final List<TodoRow> _open = <TodoRow>[
    _todo(1, l10n.homeWidgetSampleTodo2, due: -1),
    _todo(2, l10n.homeWidgetSampleTodo1, due: 0, minute: 19 * 60 + 30),
    _todo(3, l10n.homeWidgetSampleTodo3, due: 0),
    _todo(4, l10n.homeWidgetSampleTodo4),
  ];

  late final List<TodoRow> _done = <TodoRow>[
    _todo(
      5,
      l10n.homeWidgetSampleDiaryTitle4,
      due: 0,
      completedAt: _day(0, 8, 15),
    ),
    _todo(6, l10n.homeWidgetSampleFocus1, due: 0, completedAt: _day(0, 11, 30)),
  ];

  TodoRow _todo(
    int id,
    String title, {
    int? due,
    int? minute,
    DateTime? completedAt,
  }) => TodoRow(
    id: id,
    todoId: 'sample-todo-$id',
    title: title,
    note: '',
    priority: 0,
    dueDate: due == null ? null : homeWidgetDayKey(_day(due)),
    dueMinute: minute,
    reminders: '[]',
    steps: '[]',
    completedAt: completedAt,
    sortOrder: id.toDouble(),
    metadata: '{}',
    createdAt: DateTime(2020),
    updatedAt: DateTime(2020),
  );

  @override
  Future<List<TodoRow>> openTodos() async => _open;

  @override
  Future<List<String?>> openTodoDueDates() async => <String?>[
    for (final row in _open) row.dueDate,
  ];

  @override
  Future<List<TodoRow>> completedTodos() async => _done;

  @override
  Future<List<TodoListRow>> todoLists() async => const <TodoListRow>[];

  @override
  Future<List<HomeWidgetFocusSession>> focusSessionsOn(
    DateTime day, {
    DayBoundary boundary = DayBoundary.midnight,
  }) async => <HomeWidgetFocusSession>[
    HomeWidgetFocusSession(
      title: l10n.homeWidgetSampleFocus1,
      focusedSeconds: 25 * 60,
      endedAt: _day(0, 14, 30),
    ),
    HomeWidgetFocusSession(
      title: l10n.homeWidgetSampleFocus2,
      focusedSeconds: 30 * 60,
      endedAt: _day(0, 11, 0),
    ),
    HomeWidgetFocusSession(
      title: '',
      focusedSeconds: 30 * 60,
      endedAt: _day(0, 9, 30),
    ),
  ];

  @override
  Future<Map<String, Set<String>>> writableNotebookChapters() async =>
      const <String, Set<String>>{};

  @override
  Future<List<HomeWidgetNotebookSummary>> writableNotebookDetails() async {
    final row = NotebookRow(
      id: 1,
      notebookId: 'sample-nb-travel',
      name: l10n.homeWidgetSampleNotebookName,
      kind: NotebookKind.manual.name,
      visibility: NotebookVisibility.normal.name,
      payload: NotebookPayload(
        description: l10n.homeWidgetSampleNotebookDesc,
        icon: 'plane',
        goal: NotebookGoal(period: NotebookGoalPeriod.week, target: 3),
      ).encode(),
      sortOrder: 0,
      isPinned: false,
      isClosed: false,
      createdAt: DateTime(2023),
      updatedAt: _day(-1),
    );
    return <HomeWidgetNotebookSummary>[
      HomeWidgetNotebookSummary(
        notebook: NotebookView(row),
        entryCount: 42,
        lastEntryAt: _day(-1, 20),
        entryCreatedAts: <DateTime>[_day(-1, 20), _day(0, 9)],
      ),
    ];
  }

  @override
  Future<List<TodoRow>> todoHabits() async => <TodoRow>[
    _habitRow(
      101,
      'sample-habit-water',
      l10n.homeWidgetSampleHabit1,
      TodoHabit(
        kind: TodoHabitKind.amount,
        goal: 2000,
        unit: 'ml',
        presets: const <double>[250, 500],
        colorKey: 'FF006876',
        iconKey: 'water',
      ),
    ),
    _habitRow(
      102,
      'sample-habit-run',
      l10n.homeWidgetSampleHabit2,
      TodoHabit(
        kind: TodoHabitKind.amount,
        goal: 5,
        unit: 'km',
        presets: const <double>[1, 2],
        colorKey: 'FF8B5023',
        iconKey: 'run',
      ),
    ),
    _habitRow(
      103,
      'sample-habit-words',
      l10n.homeWidgetSampleHabit3,
      TodoHabit(
        kind: TodoHabitKind.amount,
        goal: 50,
        unit: l10n.homeWidgetSampleHabitUnit3,
        presets: const <double>[10, 20],
        colorKey: 'FF3B6939',
        iconKey: 'language',
      ),
    ),
    _habitRow(
      104,
      'sample-habit-sleep',
      l10n.homeWidgetSampleHabit4,
      TodoHabit(kind: TodoHabitKind.check, goal: 1, iconKey: 'sleep'),
    ),
  ];

  TodoRow _habitRow(int id, String todoId, String title, TodoHabit habit) =>
      TodoRow(
        id: id,
        todoId: todoId,
        title: title,
        note: '',
        priority: 0,
        reminders: '[]',
        steps: '[]',
        habit: habit.encode(),
        sortOrder: id.toDouble(),
        metadata: '{}',
        createdAt: _day(-30),
        updatedAt: _day(0),
      );

  @override
  Future<List<TodoCheckinRow>> todoCheckins() async {
    var nextId = 1;
    TodoCheckinRow log(String todoId, int dayOffset, double value) {
      final d = _day(dayOffset, 9);
      return TodoCheckinRow(
        id: nextId++,
        checkinId: 'sample-chk-$nextId',
        todoId: todoId,
        day: homeWidgetDayKey(d),
        value: value,
        kind: TodoCheckinKind.log.name,
        metadata: '{}',
        createdAt: d,
      );
    }

    return <TodoCheckinRow>[
      log('sample-habit-water', -4, 2000),
      log('sample-habit-water', -3, 2000),
      log('sample-habit-water', -2, 2000),
      log('sample-habit-water', 0, 1500),
      log('sample-habit-run', -4, 5),
      log('sample-habit-run', -2, 5),
      log('sample-habit-run', -1, 5),
      log('sample-habit-run', 0, 3.2),
      log('sample-habit-words', -4, 50),
      log('sample-habit-words', -3, 50),
      log('sample-habit-words', -1, 50),
      log('sample-habit-words', 0, 30),
      for (var d = -11; d <= 0; d++) log('sample-habit-sleep', d, 1),
    ];
  }
}
