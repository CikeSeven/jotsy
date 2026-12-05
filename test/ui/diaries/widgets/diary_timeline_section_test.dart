import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/database/diary_blocks/diary_blocks_codec.dart';
import 'package:node_diary/core/services/app_service.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/diaries/controllers/diary_timeline_controller.dart';
import 'package:node_diary/ui/diaries/models/diary_card_style/diary_card_style.dart';
import 'package:node_diary/ui/diaries/models/diary_card_style/diary_timeline_behavior.dart';
import 'package:node_diary/ui/diaries/models/diary_mood_palette.dart';
import 'package:node_diary/ui/diaries/viewmodels/diary_card_resolved_style.dart';
import 'package:node_diary/ui/diaries/viewmodels/diary_timeline_rows.dart';
import 'package:node_diary/ui/diaries/viewmodels/diary_timeline_stats.dart';
import 'package:node_diary/ui/diaries/widgets/diary_timeline/timeline_comments_block.dart';
import 'package:node_diary/ui/diaries/widgets/diary_timeline/timeline_date_anchor.dart';
import 'package:node_diary/ui/diaries/widgets/diary_timeline/timeline_floating_pills.dart';
import 'package:node_diary/ui/diaries/widgets/diary_timeline/timeline_jump_sheet.dart';
import 'package:node_diary/ui/diaries/widgets/diary_timeline/timeline_media_widgets.dart';
import 'package:node_diary/ui/diaries/widgets/diary_timeline/timeline_post_card.dart';
import 'package:node_diary/ui/home/widgets/home_hint_visibility_scope.dart';

import '../../../support/expressive_test_theme.dart';

DiaryWithTags _buildDiary({
  required int id,
  required String title,
  required String body,
  required DateTime at,
  String? contentJson,
  String? mood,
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
      isPinned: false,
      metadata: jsonEncode(<String, Object?>{'mood': ?mood}),
    ),
    tags: const <Tag>[Tag(id: 1, name: 'Morning', color: 0xFF2E9488)],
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
            final cardStyle = DiaryCardStyle(
              timeline: DiaryTimelineStyle(
                material: material,
                commentCount: 2,
                commentStyle: commentStyle,
              ),
            );
            await tester.pumpWidget(
              _wrapApp(
                brightness: brightness,
                disableAnimations: true,
                child: Builder(
                  builder: (BuildContext context) {
                    final resolved = DiaryCardResolvedStyle.resolve(
                      style: cardStyle,
                      mode: DiaryCardMode.timeline,
                      theme: Theme.of(context),
                      screenWidth: 400,
                      textScale: 1,
                      moodPalette: palette,
                    );
                    return SingleChildScrollView(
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
                            style: cardStyle.timeline,
                            showDayChips: true,
                          ),
                          TimelinePostCard(
                            row: row,
                            cardStyle: cardStyle,
                            behavior: const DiaryTimelineBehavior(),
                            resolvedStyle: resolved,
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
                    );
                  },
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
      const cardStyle = DiaryCardStyle();

      await tester.pumpWidget(
        _wrapApp(
          database: db,
          disableAnimations: true,
          child: Builder(
            builder: (BuildContext context) {
              final resolved = DiaryCardResolvedStyle.resolve(
                style: cardStyle,
                mode: DiaryCardMode.timeline,
                theme: Theme.of(context),
                screenWidth: 400,
                textScale: 1,
                moodPalette: palette,
              );
              return TimelinePostCard(
                row: TimelinePostRow(
                  item: item,
                  groupDate: DateTime(2026, 12, 5),
                  isToday: true,
                  isLatestPost: true,
                  connectTop: true,
                  connectBottom: false,
                  postIndex: 0,
                ),
                cardStyle: cardStyle,
                behavior: const DiaryTimelineBehavior(),
                resolvedStyle: resolved,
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
              );
            },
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
    },
  );
}
