import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/database/diary_blocks/diary_blocks_codec.dart';
import 'package:node_diary/core/services/app_service.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/diaries/controllers/diary_timeline_controller.dart';
import 'package:node_diary/ui/diaries/models/diary_card_style/diary_card_style.dart';
import 'package:node_diary/ui/diaries/models/diary_card_style/diary_timeline_behavior.dart';
import 'package:node_diary/ui/diaries/models/diary_mood_palette.dart';
import 'package:node_diary/ui/diaries/viewmodels/diary_timeline_post_content.dart';
import 'package:node_diary/ui/diaries/viewmodels/diary_timeline_rows.dart';
import 'package:node_diary/ui/diaries/viewmodels/diary_timeline_stats.dart';
import 'package:node_diary/ui/diaries/widgets/diary_item_tag_row.dart';
import 'package:node_diary/ui/diaries/widgets/diary_timeline/timeline_comments_block.dart';
import 'package:node_diary/ui/diaries/widgets/diary_timeline/timeline_date_anchor.dart';
import 'package:node_diary/ui/diaries/widgets/diary_timeline/timeline_floating_pills.dart';
import 'package:node_diary/ui/diaries/widgets/diary_timeline/timeline_jump_sheet.dart';
import 'package:node_diary/ui/diaries/widgets/diary_timeline/timeline_media_widgets.dart';
import 'package:node_diary/ui/diaries/widgets/diary_timeline/timeline_post_card.dart';
import 'package:node_diary/ui/home/widgets/home_hint_visibility_scope.dart';
import 'package:node_diary/ui/notebooks/models/notebook_icon.dart';
import 'package:node_diary/ui/notebooks/widgets/notebook_cover_parts.dart';
import 'package:node_diary/ui/widgets/qweather_icon.dart';

import '../../../support/expressive_test_theme.dart';

DiaryWithTags _buildDiary({
  required int id,
  required String title,
  required String body,
  required DateTime at,
  String? contentJson,
  String? mood,
  String? weather,
  String? weatherIconCode,
  bool isPinned = false,
  List<DiaryNotebookRef> notebooks = const <DiaryNotebookRef>[],
}) {
  return DiaryWithTags(
    diary: Diary(
      id: id,
      diaryId: 'tl_$id',
      title: title,
      content: contentJson ?? encodeDiaryBlocks(diaryBlocksFromPlainText(body)),
      contentText: body,
      cover: null,
      createdAt: at,
      updatedAt: at,
      isArchived: false,
      isDeleted: false,
      isPinned: isPinned,
      metadata: jsonEncode(<String, Object?>{
        'mood': ?mood,
        if (weather != null || weatherIconCode != null)
          'context': <String, Object?>{
            'weather': ?weather,
            'weatherIconCode': ?weatherIconCode,
          },
      }),
    ),
    tags: const <Tag>[Tag(id: 1, name: 'Morning', color: 0xFF2E9488)],
    notebooks: notebooks,
  );
}

Widget _wrapApp({
  required Widget child,
  Brightness brightness = Brightness.light,
  bool disableAnimations = false,
  AppDatabase? database,
}) {
  final hintController = HomeHintVisibilityController();
  final app = MaterialApp(
    theme: expressiveTestTheme(brightness),
    locale: const Locale('en'),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    builder: disableAnimations
        ? (BuildContext context, Widget? child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: child!,
          )
        : null,
    home: HomeHintVisibilityScope(
      controller: hintController,
      child: Scaffold(body: child),
    ),
  );
  return ProviderScope(
    overrides: [
      if (database != null) appDatabaseProvider.overrideWithValue(database),
    ],
    child: app,
  );
}

void main() {
  for (final brightness in Brightness.values) {
    testWidgets(
      'TimelinePostCard renders bubble, card, and flat surfaces in $brightness',
      (WidgetTester tester) async {
        final now = DateTime(2026, 12, 5, 20, 0);
        final palette = DiaryMoodPalette.defaults;
        final item = _buildDiary(
          id: 1,
          title: 'Autumn walk',
          body: 'Leaves along the riverbank were glowing gold at dusk.',
          at: DateTime(2026, 12, 5, 17, 30),
          mood: '😊',
        );
        final row = TimelinePostRow(
          item: item,
          groupDate: DateTime(2026, 12, 5),
          isToday: true,
          isLatestPost: true,
          connectTop: true,
          connectBottom: true,
          postIndex: 0,
        );
        final comments = <TimelineCommentPreviewData>[
          TimelineCommentPreviewData(
            content: 'First reflection',
            createdAt: DateTime(2026, 12, 5, 18, 0),
          ),
          TimelineCommentPreviewData(
            content: 'Second reflection',
            createdAt: DateTime(2026, 12, 5, 19, 0),
          ),
        ];

        for (final material in TimelineCardMaterial.values) {
          for (final commentStyle in TimelineCommentStyle.values) {
            final timelineStyle = DiaryTimelineStyle(
              material: material,
              commentCount: 2,
              commentStyle: commentStyle,
            );
            await tester.pumpWidget(
              _wrapApp(
                brightness: brightness,
                disableAnimations: true,
                child: SingleChildScrollView(
                  child: Column(
                    children: <Widget>[
                      TimelineDateAnchorWidget(
                        row: TimelineDateAnchorRow(
                          date: DateTime(2026, 12, 5),
                          isToday: true,
                          entryCount: 1,
                          wordCount: 10,
                          streakDays: 4,
                          isFirstAnchor: true,
                        ),
                        style: timelineStyle,
                        showDayChips: true,
                      ),
                      TimelinePostCard(
                        row: row,
                        timelineStyle: timelineStyle,
                        behavior: const DiaryTimelineBehavior(),
                        moodPalette: palette,
                        now: now,
                        isSelectionMode: false,
                        isSelected: false,
                        isReadingActive: false,
                        swipeArchiveEnabled: false,
                        commentsEnabled: true,
                        commentCount: comments.length,
                        overrideComments: comments,
                        onTap: (_, _) {},
                        onLongPress: (_) {},
                      ),
                    ],
                  ),
                ),
              ),
            );
            await tester.pump();
            expect(find.text('Autumn walk'), findsOneWidget);
            expect(find.text('First reflection'), findsOneWidget);
            expect(tester.takeException(), isNull);
          }
        }
      },
    );
  }

  testWidgets(
    'toggling inline checklist inside TimelinePostCard updates database',
    (WidgetTester tester) async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);

      final docJson = jsonEncode(<String, Object?>{
        'document': <String, Object?>{
          'type': 'page',
          'children': <Object?>[
            <String, Object?>{
              'type': 'todo_list',
              'data': <String, Object?>{
                'checked': false,
                'delta': <Object?>[
                  <String, Object?>{'insert': 'Pack umbrella'},
                ],
              },
            },
          ],
        },
      });
      final created = await tester.runAsync(() async {
        final diaryId = await db.createDiary(
          title: 'Checklist post',
          contentDocJson: docJson,
          contentText: 'Pack umbrella',
          metadataJson: '{}',
          createdAtOverride: DateTime(2026, 12, 5, 9, 0),
        );
        return db.getDiaryWithTagsByDiaryId(diaryId);
      });
      expect(created, isNotNull);

      final item = created!;
      final palette = DiaryMoodPalette.defaults;

      await tester.pumpWidget(
        _wrapApp(
          database: db,
          disableAnimations: true,
          child: TimelinePostCard(
            row: TimelinePostRow(
              item: item,
              groupDate: DateTime(2026, 12, 5),
              isToday: true,
              isLatestPost: true,
              connectTop: true,
              connectBottom: false,
              postIndex: 0,
            ),
            timelineStyle: DiaryTimelineStyle.defaults,
            behavior: const DiaryTimelineBehavior(),
            moodPalette: palette,
            now: DateTime(2026, 12, 5, 12, 0),
            isSelectionMode: false,
            isSelected: false,
            isReadingActive: false,
            swipeArchiveEnabled: false,
            commentsEnabled: false,
            commentCount: 0,
            overrideComments: const <TimelineCommentPreviewData>[],
            onTap: (_, _) {},
            onLongPress: (_) {},
          ),
        ),
      );
      await tester.pump();

      final checklistItem = find.descendant(
        of: find.byType(TimelineChecklistSection),
        matching: find.text('Pack umbrella'),
      );
      expect(checklistItem, findsOneWidget);
      await tester.tap(checklistItem);
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );

      final reloaded = await tester.runAsync(
        () => db.getDiaryWithTagsByDiaryId(item.diary.diaryId),
      );
      expect(reloaded, isNotNull);
      expect(reloaded!.diary.content, contains('"checked":true'));
    },
  );

  testWidgets(
    'rapidly toggling multiple checklist items in the same second updates UI and persists every change',
    (WidgetTester tester) async {
      DiaryTimelinePostContent.clearCache();
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);

      final docJson = encodeDiaryBlocks(<String, Object?>{
        'document': <String, Object?>{
          'type': 'page',
          'children': <Object?>[
            <String, Object?>{
              'type': 'todo_list',
              'data': <String, Object?>{
                'checked': false,
                'delta': <Object?>[
                  <String, Object?>{'insert': 'Buy milk'},
                ],
              },
            },
            <String, Object?>{
              'type': 'todo_list',
              'data': <String, Object?>{
                'checked': false,
                'delta': <Object?>[
                  <String, Object?>{'insert': 'Walk dog'},
                ],
              },
            },
          ],
        },
      });
      final created = await tester.runAsync(() async {
        final diaryId = await db.createDiary(
          title: 'Rapid checklist',
          contentDocJson: docJson,
          contentText: 'Buy milk\nWalk dog',
          metadataJson: '{}',
          createdAtOverride: DateTime(2026, 12, 5, 9, 0),
        );
        return db.getDiaryWithTagsByDiaryId(diaryId);
      });
      final item = created!;
      final palette = DiaryMoodPalette.defaults;

      await tester.pumpWidget(
        _wrapApp(
          database: db,
          disableAnimations: true,
          child: TimelinePostCard(
            row: TimelinePostRow(
              item: item,
              groupDate: DateTime(2026, 12, 5),
              isToday: true,
              isLatestPost: true,
              connectTop: true,
              connectBottom: false,
              postIndex: 0,
            ),
            timelineStyle: DiaryTimelineStyle.defaults,
            behavior: const DiaryTimelineBehavior(),
            moodPalette: palette,
            now: DateTime(2026, 12, 5, 12, 0),
            isSelectionMode: false,
            isSelected: false,
            isReadingActive: false,
            swipeArchiveEnabled: false,
            commentsEnabled: false,
            commentCount: 0,
            overrideComments: const <TimelineCommentPreviewData>[],
            onTap: (_, _) {},
            onLongPress: (_) {},
          ),
        ),
      );
      await tester.pump();

      final milk = find.descendant(
        of: find.byType(TimelineChecklistSection),
        matching: find.text('Buy milk'),
      );
      final dog = find.descendant(
        of: find.byType(TimelineChecklistSection),
        matching: find.text('Walk dog'),
      );

      // 同一秒内快速连点：勾选第 1 项 → 勾选第 2 项 → 取消第 1 项。
      await tester.tap(milk);
      await tester.pump();
      await tester.tap(dog);
      await tester.pump();
      await tester.tap(milk);
      await tester.pump();

      // 乐观状态应立即反映最终勾选（只剩 Walk dog 勾选）。
      final section = tester.widget<TimelineChecklistSection>(
        find.byType(TimelineChecklistSection),
      );
      expect(section.items[0].checked, isFalse);
      expect(section.items[1].checked, isTrue);

      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 120)),
      );
      final reloaded = await tester.runAsync(
        () => db.getDiaryWithTagsByDiaryId(item.diary.diaryId),
      );
      expect(reloaded, isNotNull);

      // 即使 updatedAt 仍停在同一秒，DiaryTimelinePostContent.of 也必须解析出最新正文。
      final sameSecondDiary = reloaded!.diary.copyWith(
        updatedAt: item.diary.updatedAt,
      );
      final parsed = DiaryTimelinePostContent.of(sameSecondDiary);
      expect(parsed.checklistItems, hasLength(2));
      expect(parsed.checklistItems[0].checked, isFalse);
      expect(parsed.checklistItems[1].checked, isTrue);
    },
  );

  testWidgets(
    'Jump Sheet selects date and controller shows nearest-day notice and return ticket',
    (WidgetTester tester) async {
      final controller = DiaryTimelineController();
      addTearDown(controller.dispose);
      final scrollController = ScrollController();
      addTearDown(scrollController.dispose);

      final index = TimelineJumpIndex.fromOverviews(<ExploreDiaryOverview>[
        ExploreDiaryOverview(
          diaryId: 'a',
          title: 'Nov 10',
          contentText: 'body',
          createdAt: DateTime(2026, 11, 10, 9, 0),
          updatedAt: DateTime(2026, 11, 10, 9, 0),
          metadata: '{}',
          cover: null,
          tags: const <Tag>[],
        ),
        ExploreDiaryOverview(
          diaryId: 'b',
          title: 'Dec 5',
          contentText: 'body',
          createdAt: DateTime(2026, 12, 5, 9, 0),
          updatedAt: DateTime(2026, 12, 5, 9, 0),
          metadata: '{}',
          cover: null,
          tags: const <Tag>[],
        ),
      ]);

      DateTime? picked;
      await tester.pumpWidget(
        _wrapApp(
          disableAnimations: true,
          child: Builder(
            builder: (BuildContext context) {
              return Stack(
                children: <Widget>[
                  ListView.builder(
                    controller: scrollController,
                    itemCount: 30,
                    itemBuilder: (_, int i) =>
                        SizedBox(height: 80, child: Text('Row $i')),
                  ),
                  AnimatedBuilder(
                    animation: controller,
                    builder: (BuildContext context, _) {
                      return TimelineFloatingPills(
                        showReturnTicket: controller.hasReturnTicket,
                        returnOriginDate: controller.returnOriginDate,
                        showBackToToday: false,
                        onReturnToOrigin: () => controller.returnToOrigin(
                          context,
                          scrollController,
                        ),
                        onBackToToday: () {},
                      );
                    },
                  ),
                  Positioned(
                    bottom: 16,
                    left: 16,
                    child: Row(
                      children: <Widget>[
                        ElevatedButton(
                          onPressed: () {
                            showTimelineJumpSheet(
                              context,
                              index: index,
                              currentDate: DateTime(2026, 12, 5),
                              firstWeekday: DateTime.monday,
                              showOpenInCalendar: true,
                              onSelectDate: (DateTime d) => picked = d,
                              onOpenInCalendar: (_) {},
                            );
                          },
                          child: const Text('OpenJump'),
                        ),
                        const SizedBox(width: 8),
                        ElevatedButton(
                          onPressed: () {
                            controller.jumpToDate(
                              context: context,
                              targetDate: DateTime(2026, 11, 11),
                              index: index,
                              scrollController: scrollController,
                              recordReturnTicket: true,
                              onEnsureLoaded: (_) async {},
                            );
                          },
                          child: const Text('JumpEmpty'),
                        ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('OpenJump'));
      await tester.pumpAndSettle();
      final l10n = AppLocalizations.of(
        tester.element(find.byType(Scaffold).first),
      );
      expect(find.text(l10n.timelineJumpTitle), findsOneWidget);
      final earliestChip = find.text(l10n.timelineJumpQuickEarliest);
      await tester.scrollUntilVisible(
        earliestChip,
        150,
        scrollable: find
            .byWidgetPredicate(
              (Widget w) =>
                  w is Scrollable && w.axisDirection == AxisDirection.right,
            )
            .first,
      );
      await tester.pumpAndSettle();
      expect(earliestChip, findsOneWidget);
      await tester.tap(earliestChip);
      await tester.pumpAndSettle();
      expect(picked, DateTime(2026, 11, 10));

      await tester.tap(find.text('JumpEmpty'));
      await tester.pumpAndSettle();
      expect(controller.hasReturnTicket, isTrue);
      expect(find.byType(SnackBar), findsOneWidget);

      // 8 秒后返回票自动收起，并再推进 1 秒让提示条关闭后的 260ms 恢复计时器
      // 全部结算，不留下任何挂起定时器。
      await tester.pump(const Duration(seconds: 9));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 1));
      expect(controller.hasReturnTicket, isFalse);
    },
  );

  testWidgets(
    'TimelineFloatingPills flips Back-to-Today arrow downward when reversed',
    (WidgetTester tester) async {
      await tester.pumpWidget(
        _wrapApp(
          disableAnimations: true,
          child: TimelineFloatingPills(
            showReturnTicket: false,
            returnOriginDate: null,
            showBackToToday: true,
            backToTodayPointsDown: true,
            onReturnToOrigin: () {},
            onBackToToday: () {},
          ),
        ),
      );
      await tester.pump();
      final icon = tester.widget<FaIcon>(find.byType(FaIcon).first);
      expect(icon.icon, FontAwesomeIcons.arrowDown.data);
    },
  );

  for (final brightness in Brightness.values) {
    testWidgets(
      'TimelinePostCard notebook badge follows notebook accent color and icon in $brightness',
      (WidgetTester tester) async {
        const seedColor = 0xFFE53935;
        final now = DateTime(2026, 12, 5, 22, 54);
        final item = _buildDiary(
          id: 101,
          title: 'Reading notes',
          body: 'Notes from today.',
          at: now,
          weather: 'Fog 4°C',
          weatherIconCode: '501',
          notebooks: const <DiaryNotebookRef>[
            DiaryNotebookRef(
              id: 'nb_red',
              name: 'Reading',
              icon: 'plane',
              color: seedColor,
            ),
          ],
        );
        final row = TimelinePostRow(
          item: item,
          groupDate: DateTime(2026, 12, 5),
          isToday: true,
          isLatestPost: true,
          connectTop: false,
          connectBottom: false,
          postIndex: 0,
        );

        await tester.pumpWidget(
          _wrapApp(
            brightness: brightness,
            disableAnimations: true,
            child: SizedBox(
              width: 380,
              child: TimelinePostCard(
                row: row,
                timelineStyle: DiaryTimelineStyle.defaults,
                behavior: const DiaryTimelineBehavior(),
                moodPalette: DiaryMoodPalette.defaults,
                now: now,
                isSelectionMode: false,
                isSelected: false,
                isReadingActive: false,
                swipeArchiveEnabled: false,
                commentsEnabled: false,
                commentCount: 0,
                overrideComments: const <TimelineCommentPreviewData>[],
                onTap: (_, _) {},
                onLongPress: (_) {},
              ),
            ),
          ),
        );
        await tester.pump();

        final chipFinder = find.byType(DiaryNotebookChip);
        expect(chipFinder, findsOneWidget);

        final scheme = Theme.of(tester.element(chipFinder)).colorScheme;
        final expectedAccent = notebookAccentColors(seedColor, scheme);

        final container = tester.widget<Container>(
          find.descendant(of: chipFinder, matching: find.byType(Container)),
        );
        final decoration = container.decoration! as BoxDecoration;
        expect(decoration.color, expectedAccent.container);

        final icon = tester.widget<FaIcon>(
          find.descendant(of: chipFinder, matching: find.byType(FaIcon)),
        );
        expect(icon.icon, NotebookIcon.plane.data.data);
        expect(icon.color, expectedAccent.onContainer);

        final label = tester.widget<Text>(
          find.descendant(of: chipFinder, matching: find.text('Reading')),
        );
        expect(label.style?.color, expectedAccent.onContainer);

        // 带天气时日记本胶囊仍应紧贴卡片内容右缘，不再被 Flexible + Spacer 推离右缘。
        final cardRight = tester.getRect(find.byType(TimelinePostCard)).right;
        final chipRight = tester.getRect(chipFinder).right;
        expect(cardRight - chipRight, lessThan(24));
      },
    );

    testWidgets(
      'TimelinePostCard notebook badge falls back to theme accent and default icon when unset in $brightness',
      (WidgetTester tester) async {
        final now = DateTime(2026, 12, 5, 22, 54);
        final item = _buildDiary(
          id: 102,
          title: 'Daily log',
          body: 'Simple day.',
          at: now,
          notebooks: const <DiaryNotebookRef>[
            DiaryNotebookRef(
              id: 'nb_default',
              name: 'Daily',
              icon: 'nonexistent_icon',
            ),
          ],
        );
        final row = TimelinePostRow(
          item: item,
          groupDate: DateTime(2026, 12, 5),
          isToday: true,
          isLatestPost: true,
          connectTop: false,
          connectBottom: false,
          postIndex: 0,
        );

        await tester.pumpWidget(
          _wrapApp(
            brightness: brightness,
            disableAnimations: true,
            child: TimelinePostCard(
              row: row,
              timelineStyle: DiaryTimelineStyle.defaults,
              behavior: const DiaryTimelineBehavior(),
              moodPalette: DiaryMoodPalette.defaults,
              now: now,
              isSelectionMode: false,
              isSelected: false,
              isReadingActive: false,
              swipeArchiveEnabled: false,
              commentsEnabled: false,
              commentCount: 0,
              overrideComments: const <TimelineCommentPreviewData>[],
              onTap: (_, _) {},
              onLongPress: (_) {},
            ),
          ),
        );
        await tester.pump();

        final chipFinder = find.byType(DiaryNotebookChip);
        expect(chipFinder, findsOneWidget);

        final scheme = Theme.of(tester.element(chipFinder)).colorScheme;
        final container = tester.widget<Container>(
          find.descendant(of: chipFinder, matching: find.byType(Container)),
        );
        final decoration = container.decoration! as BoxDecoration;
        expect(decoration.color, scheme.primaryContainer);

        final icon = tester.widget<FaIcon>(
          find.descendant(of: chipFinder, matching: find.byType(FaIcon)),
        );
        expect(icon.icon, NotebookIcon.fallback.data.data);
        expect(icon.color, scheme.onPrimaryContainer);
      },
    );
  }

  testWidgets(
    'TimelinePostCard hides notebook badge when showNotebook is false and ellipsizes long names without overflow',
    (WidgetTester tester) async {
      final now = DateTime(2026, 12, 5, 22, 54);
      final item = _buildDiary(
        id: 103,
        title: 'Narrow card boundary test',
        body: 'Body text.',
        at: now,
        weather: 'Partly cloudy with heavy afternoon rain 18°C',
        weatherIconCode: '305',
        isPinned: true,
        notebooks: const <DiaryNotebookRef>[
          DiaryNotebookRef(
            id: 'nb_long',
            name: 'A very long notebook name that must ellipsize cleanly',
            icon: 'bookOpen',
            color: 0xFF2E7D32,
          ),
        ],
      );
      final row = TimelinePostRow(
        item: item,
        groupDate: DateTime(2026, 12, 5),
        isToday: true,
        isLatestPost: true,
        connectTop: false,
        connectBottom: false,
        postIndex: 0,
      );

      // 极窄卡片 + 带日期时间戳 + 长天气 + 置顶 + 超长日记本名：无溢出且不超出卡片右缘。
      await tester.pumpWidget(
        _wrapApp(
          disableAnimations: true,
          child: SizedBox(
            width: 260,
            child: TimelinePostCard(
              row: row,
              timelineStyle: const DiaryTimelineStyle(
                anchor: TimelineAnchorStyle.none,
              ),
              behavior: const DiaryTimelineBehavior(),
              moodPalette: DiaryMoodPalette.defaults,
              now: now,
              isSelectionMode: false,
              isSelected: false,
              isReadingActive: false,
              swipeArchiveEnabled: false,
              commentsEnabled: false,
              commentCount: 0,
              overrideComments: const <TimelineCommentPreviewData>[],
              onTap: (_, _) {},
              onLongPress: (_) {},
            ),
          ),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);

      final chipFinder = find.byType(DiaryNotebookChip);
      expect(chipFinder, findsOneWidget);
      final cardRect = tester.getRect(find.byType(TimelinePostCard));
      final chipRect = tester.getRect(chipFinder);
      expect(chipRect.right, lessThanOrEqualTo(cardRect.right + 0.01));

      // 关闭 showNotebook 时隐藏胶囊。
      await tester.pumpWidget(
        _wrapApp(
          disableAnimations: true,
          child: SizedBox(
            width: 260,
            child: TimelinePostCard(
              row: row,
              timelineStyle: const DiaryTimelineStyle(showNotebook: false),
              behavior: const DiaryTimelineBehavior(),
              moodPalette: DiaryMoodPalette.defaults,
              now: now,
              isSelectionMode: false,
              isSelected: false,
              isReadingActive: false,
              swipeArchiveEnabled: false,
              commentsEnabled: false,
              commentCount: 0,
              overrideComments: const <TimelineCommentPreviewData>[],
              onTap: (_, _) {},
              onLongPress: (_) {},
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.byType(DiaryNotebookChip), findsNothing);
    },
  );

  testWidgets(
    'formatTimelinePostTime returns empty or date-only without separator for TimelineTimeFormat.none',
    (WidgetTester tester) async {
      late AppLocalizations l10n;
      await tester.pumpWidget(
        _wrapApp(
          child: Builder(
            builder: (BuildContext context) {
              l10n = context.l10n;
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      final at = DateTime(2026, 12, 5, 21, 40);
      final now = DateTime(2026, 12, 5, 22, 0);

      expect(
        formatTimelinePostTime(
          l10n,
          'en',
          at,
          now,
          TimelineTimeFormat.none,
          includeDate: false,
        ),
        isEmpty,
      );

      final dateOnlyEn = formatTimelinePostTime(
        l10n,
        'en',
        at,
        now,
        TimelineTimeFormat.none,
        includeDate: true,
      );
      expect(dateOnlyEn, 'Dec 5');
      expect(dateOnlyEn, isNot(contains('·')));

      final withClockEn = formatTimelinePostTime(
        l10n,
        'en',
        at,
        now,
        TimelineTimeFormat.clock,
        includeDate: true,
      );
      expect(withClockEn, contains('Dec 5 · '));
    },
  );

  testWidgets(
    'TimelinePostCard collapses empty meta row and avoids leading indentation when timeFmt is none',
    (WidgetTester tester) async {
      final at = DateTime(2026, 12, 5, 21, 40);
      final now = DateTime(2026, 12, 5, 22, 0);

      TimelinePostRow makeRow(DiaryWithTags item) => TimelinePostRow(
        item: item,
        groupDate: DateTime(2026, 12, 5),
        isToday: true,
        isLatestPost: true,
        connectTop: false,
        connectBottom: false,
        postIndex: 0,
      );

      Widget buildCard({
        required DiaryWithTags item,
        required DiaryTimelineStyle style,
      }) {
        return _wrapApp(
          disableAnimations: true,
          child: SizedBox(
            width: 340,
            child: TimelinePostCard(
              row: makeRow(item),
              timelineStyle: style,
              behavior: const DiaryTimelineBehavior(),
              moodPalette: DiaryMoodPalette.defaults,
              now: now,
              isSelectionMode: false,
              isSelected: false,
              isReadingActive: false,
              swipeArchiveEnabled: false,
              commentsEnabled: false,
              commentCount: 0,
              overrideComments: const <TimelineCommentPreviewData>[],
              onTap: (_, _) {},
              onLongPress: (_) {},
            ),
          ),
        );
      }

      // 1. 仅标题正文、无天气/置顶/日记本：关闭卡片时间时整行元信息省略，标题位置上移。
      final plainItem = _buildDiary(
        id: 201,
        title: 'Quiet evening',
        body: 'Just reading.',
        at: at,
      );
      await tester.pumpWidget(
        buildCard(
          item: plainItem,
          style: const DiaryTimelineStyle(
            node: TimelineNodeStyle.time,
            timeFmt: TimelineTimeFormat.clock,
          ),
        ),
      );
      await tester.pump();
      // 左侧时刻节点与卡片元信息行各显示一次 21:40。
      expect(find.text('21:40'), findsNWidgets(2));
      final titleTopWithMeta = tester.getTopLeft(find.text('Quiet evening')).dy;

      await tester.pumpWidget(
        buildCard(
          item: plainItem,
          style: const DiaryTimelineStyle(
            node: TimelineNodeStyle.time,
            timeFmt: TimelineTimeFormat.none,
          ),
        ),
      );
      await tester.pump();
      // 仅保留左侧时刻节点，卡片不再重复显示时间，标题向上消除元信息行与 5dp 间距。
      expect(find.text('21:40'), findsOneWidget);
      final titleTopWithoutMeta = tester
          .getTopLeft(find.text('Quiet evening'))
          .dy;
      expect(titleTopWithoutMeta, lessThan(titleTopWithMeta - 10));

      // 2. 日期锚关闭 + 时间写法关闭：卡片只保留日期，无多余分隔符。
      await tester.pumpWidget(
        buildCard(
          item: plainItem,
          style: const DiaryTimelineStyle(
            node: TimelineNodeStyle.time,
            anchor: TimelineAnchorStyle.none,
            timeFmt: TimelineTimeFormat.none,
          ),
        ),
      );
      await tester.pump();
      expect(find.text('Dec 5'), findsOneWidget);
      expect(find.textContaining('·'), findsNothing);

      // 3. 时间隐藏 + 有天气：天气图标与标题左对齐，不留 8dp 缩进。
      final weatherItem = _buildDiary(
        id: 202,
        title: 'Breezy walk',
        body: 'Clear sky.',
        at: at,
        weather: '14°C',
        weatherIconCode: '100',
      );
      await tester.pumpWidget(
        buildCard(
          item: weatherItem,
          style: const DiaryTimelineStyle(timeFmt: TimelineTimeFormat.none),
        ),
      );
      await tester.pump();
      final titleLeftWeather = tester.getTopLeft(find.text('Breezy walk')).dx;
      final weatherLeft = tester.getTopLeft(find.byType(QWeatherIcon)).dx;
      expect(weatherLeft, moreOrLessEquals(titleLeftWeather, epsilon: 0.5));

      // 4. 时间隐藏 + 无天气 + 置顶：图钉图标与标题左对齐，不留 7dp 缩进。
      final pinnedItem = _buildDiary(
        id: 203,
        title: 'Pinned note',
        body: 'Remember this.',
        at: at,
        isPinned: true,
      );
      await tester.pumpWidget(
        buildCard(
          item: pinnedItem,
          style: const DiaryTimelineStyle(timeFmt: TimelineTimeFormat.none),
        ),
      );
      await tester.pump();
      final titleLeftPinned = tester.getTopLeft(find.text('Pinned note')).dx;
      final pinLeft = tester
          .getTopLeft(find.byIcon(FontAwesomeIcons.thumbtack.data))
          .dx;
      expect(pinLeft, moreOrLessEquals(titleLeftPinned, epsilon: 0.5));

      // 5. 时间隐藏 + 仅日记本胶囊：胶囊仍紧贴卡片右缘且无溢出。
      final notebookOnlyItem = _buildDiary(
        id: 204,
        title: 'Journal entry',
        body: 'Notebook aligned right.',
        at: at,
        notebooks: const <DiaryNotebookRef>[
          DiaryNotebookRef(id: 'nb_1', name: 'Daily', color: 0xFF3E8AA8),
        ],
      );
      await tester.pumpWidget(
        buildCard(
          item: notebookOnlyItem,
          style: const DiaryTimelineStyle(timeFmt: TimelineTimeFormat.none),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
      final chipFinder = find.byType(DiaryNotebookChip);
      expect(chipFinder, findsOneWidget);
      final titleRect = tester.getRect(find.text('Journal entry'));
      final chipRect = tester.getRect(chipFinder);
      expect(chipRect.right, moreOrLessEquals(titleRect.right, epsilon: 0.5));
    },
  );
}
