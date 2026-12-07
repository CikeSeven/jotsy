import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/database/diary_blocks/diary_blocks_codec.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/diaries/models/diary_card_style/diary_card_style.dart';
import 'package:node_diary/ui/diaries/models/diary_card_style/diary_timeline_behavior.dart';
import 'package:node_diary/ui/diaries/models/diary_mood_palette.dart';
import 'package:node_diary/ui/diaries/viewmodels/diary_timeline_rows.dart';
import 'package:node_diary/ui/diaries/widgets/diary_timeline/timeline_comments_block.dart';
import 'package:node_diary/ui/diaries/widgets/diary_timeline/timeline_post_card.dart';
import 'package:node_diary/ui/diaries/widgets/diary_timeline/timeline_tags_row.dart';
import 'package:node_diary/ui/home/widgets/home_hint_visibility_scope.dart';

import '../../../support/expressive_test_theme.dart';

const _tagsHostKey = Key('timeline-tags-host');

void main() {
  for (final brightness in Brightness.values) {
    testWidgets(
      'TimelinePostCard lays out multiple tags and +N inline on the same row in $brightness',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(420, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        const tags = <Tag>[
          Tag(id: 1, name: 'Run', color: 0xFF2E9488),
          Tag(id: 2, name: 'Walk', color: 0xFF3E8AA8),
          Tag(id: 3, name: 'Tea', color: 0xFF5B4B9A),
          Tag(id: 4, name: 'Read', color: 0xFFC8643B),
          Tag(id: 5, name: 'Film', color: 0xFF8E5572),
        ];

        Tag? tappedTag;
        await tester.pumpWidget(
          _wrapTimelineCard(
            brightness: brightness,
            tags: tags,
            timelineStyle: const DiaryTimelineStyle(showTags: true, tagMax: 3),
            onTapTag: (Tag tag) => tappedTag = tag,
          ),
        );
        await tester.pump();

        expect(tester.takeException(), isNull);
        expect(_tagLabel('Run'), findsOneWidget);
        expect(_tagLabel('Walk'), findsOneWidget);
        expect(_tagLabel('Tea'), findsOneWidget);
        expect(_tagLabel('Read'), findsNothing);
        expect(_tagLabel('Film'), findsNothing);
        expect(find.text('+2'), findsOneWidget);

        final rowRect = tester.getRect(find.byType(TimelineTagsRow));
        final runRect = tester.getRect(_tagLabel('Run'));
        final walkRect = tester.getRect(_tagLabel('Walk'));
        final teaRect = tester.getRect(_tagLabel('Tea'));
        final overflowRect = tester.getRect(find.text('+2'));

        // 所有可见标签与 +N 必须在同一行横向依次排列，而不是一行一个占满整行。
        expect(walkRect.center.dy, closeTo(runRect.center.dy, 1.0));
        expect(teaRect.center.dy, closeTo(runRect.center.dy, 1.0));
        expect(overflowRect.center.dy, closeTo(runRect.center.dy, 1.0));
        expect(walkRect.left, greaterThan(runRect.right));
        expect(teaRect.left, greaterThan(walkRect.right));
        expect(overflowRect.left, greaterThan(teaRect.right));
        expect(runRect.width, lessThan(rowRect.width * 0.4));
        expect(overflowRect.width, lessThan(rowRect.width * 0.25));

        // 核对彩色 # 前缀使用标签自身的颜色。
        final walkText = tester.widget<RichText>(_tagLabel('Walk'));
        final rootSpan = walkText.text as TextSpan;
        final innerSpan = rootSpan.children!.first as TextSpan;
        final hashSpan = innerSpan.children!.first as TextSpan;
        expect(hashSpan.style?.color, const Color(0xFF3E8AA8));

        // 点击单个标签触发对应标签回调。
        await tester.tap(_tagLabel('Walk'));
        await tester.pump();
        expect(tappedTag?.id, 2);
      },
    );
  }

  testWidgets(
    'TimelineTagsRow wraps long tags cleanly and ellipsizes an overly long tag without overflow',
    (WidgetTester tester) async {
      const longTags = <Tag>[
        Tag(id: 1, name: 'Morning commute', color: 0xFF2E9488),
        Tag(id: 2, name: 'Coffee shop notes', color: 0xFF3E8AA8),
        Tag(
          id: 3,
          name: 'An extraordinarily long tag name for narrow timeline card',
          color: 0xFF5B4B9A,
        ),
      ];

      await tester.pumpWidget(
        _wrapWidget(
          const SizedBox(
            key: _tagsHostKey,
            width: 170,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[TimelineTagsRow(tags: longTags, maxTags: 3)],
            ),
          ),
        ),
      );
      await tester.pump();

      expect(tester.takeException(), isNull);
      final hostRect = tester.getRect(find.byKey(_tagsHostKey));
      final firstRect = tester.getRect(_tagLabel('Morning commute'));
      final secondRect = tester.getRect(_tagLabel('Coffee shop notes'));
      final thirdRect = tester.getRect(_tagLabel('An extraordinarily long'));

      expect(secondRect.top, greaterThan(firstRect.top));
      expect(thirdRect.top, greaterThan(secondRect.top));
      for (final rect in <Rect>[firstRect, secondRect, thirdRect]) {
        expect(rect.left, greaterThanOrEqualTo(hostRect.left - 0.01));
        expect(rect.right, lessThanOrEqualTo(hostRect.right + 0.01));
      }
    },
  );

  testWidgets(
    'TimelinePostCard forwards tag tap to card selection when selection mode is active',
    (WidgetTester tester) async {
      const tags = <Tag>[
        Tag(id: 1, name: 'Morning', color: 0xFF2E9488),
        Tag(id: 2, name: 'Evening', color: 0xFF5B4B9A),
      ];

      var cardTapped = false;
      Tag? tappedTag;
      await tester.pumpWidget(
        _wrapTimelineCard(
          tags: tags,
          isSelectionMode: true,
          onTapCard: () => cardTapped = true,
          onTapTag: (Tag tag) => tappedTag = tag,
        ),
      );
      await tester.pump();

      await tester.tap(_tagLabel('Morning'));
      await tester.pump();

      expect(tappedTag, isNull);
      expect(cardTapped, isTrue);
    },
  );

  testWidgets('TimelineTagsRow hides when tags are empty or maxTags <= 0', (
    WidgetTester tester,
  ) async {
    const tags = <Tag>[Tag(id: 1, name: 'Hidden', color: 0xFF2E9488)];

    await tester.pumpWidget(
      _wrapWidget(const TimelineTagsRow(tags: tags, maxTags: 0)),
    );
    expect(_tagLabel('Hidden'), findsNothing);
    expect(find.byType(Wrap), findsNothing);

    await tester.pumpWidget(
      _wrapWidget(const TimelineTagsRow(tags: tags, maxTags: -2)),
    );
    expect(_tagLabel('Hidden'), findsNothing);
    expect(find.byType(Wrap), findsNothing);

    await tester.pumpWidget(
      _wrapWidget(const TimelineTagsRow(tags: <Tag>[], maxTags: 3)),
    );
    expect(find.byType(Wrap), findsNothing);
  });

  testWidgets(
    'TimelineTagsRow scales cleanly under large system text scaling without clipping',
    (WidgetTester tester) async {
      const tags = <Tag>[
        Tag(id: 1, name: 'Sun', color: 0xFFE58A2F),
        Tag(id: 2, name: 'Rain', color: 0xFF3E8AA8),
        Tag(id: 3, name: 'Wind', color: 0xFF2E9488),
      ];

      await tester.pumpWidget(
        _wrapWidget(
          const MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(1.5)),
            child: SizedBox(
              width: 320,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[TimelineTagsRow(tags: tags, maxTags: 2)],
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(tester.takeException(), isNull);
      final sunRect = tester.getRect(_tagLabel('Sun'));
      final rainRect = tester.getRect(_tagLabel('Rain'));
      final overflowRect = tester.getRect(find.text('+1'));

      expect(rainRect.center.dy, closeTo(sunRect.center.dy, 1.0));
      expect(overflowRect.center.dy, closeTo(sunRect.center.dy, 1.0));
      expect(rainRect.left, greaterThan(sunRect.right));
      expect(overflowRect.left, greaterThan(rainRect.right));
    },
  );
}

Widget _wrapWidget(Widget child, {Brightness brightness = Brightness.light}) {
  return MaterialApp(
    theme: expressiveTestTheme(brightness),
    home: Scaffold(body: child),
  );
}

Widget _wrapTimelineCard({
  required List<Tag> tags,
  Brightness brightness = Brightness.light,
  DiaryTimelineStyle timelineStyle = DiaryTimelineStyle.defaults,
  bool isSelectionMode = false,
  VoidCallback? onTapCard,
  ValueChanged<Tag>? onTapTag,
}) {
  final at = DateTime(2026, 12, 5, 17, 30);
  final item = DiaryWithTags(
    diary: Diary(
      id: 1,
      diaryId: 'tl_tags_1',
      title: 'Evening walk',
      content: encodeDiaryBlocks(
        diaryBlocksFromPlainText('Quiet breeze by the canal.'),
      ),
      contentText: 'Quiet breeze by the canal.',
      cover: null,
      createdAt: at,
      updatedAt: at,
      isArchived: false,
      isDeleted: false,
      isPinned: false,
      metadata: jsonEncode(const <String, Object?>{'mood': '😊'}),
    ),
    tags: tags,
  );
  final row = TimelinePostRow(
    item: item,
    groupDate: DateTime(2026, 12, 5),
    isToday: true,
    isLatestPost: true,
    connectTop: true,
    connectBottom: false,
    postIndex: 0,
  );
  final hintController = HomeHintVisibilityController();

  return ProviderScope(
    child: MaterialApp(
      theme: expressiveTestTheme(brightness),
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      builder: (BuildContext context, Widget? child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: true),
        child: child!,
      ),
      home: HomeHintVisibilityScope(
        controller: hintController,
        child: Scaffold(
          body: SingleChildScrollView(
            child: TimelinePostCard(
              row: row,
              timelineStyle: timelineStyle,
              behavior: const DiaryTimelineBehavior(),
              moodPalette: DiaryMoodPalette.defaults,
              now: DateTime(2026, 12, 5, 20, 0),
              isSelectionMode: isSelectionMode,
              isSelected: false,
              isReadingActive: false,
              swipeArchiveEnabled: false,
              commentsEnabled: false,
              commentCount: 0,
              overrideComments: const <TimelineCommentPreviewData>[],
              onTap: (_, _) => onTapCard?.call(),
              onLongPress: (_) {},
              onTapTag: onTapTag,
            ),
          ),
        ),
      ),
    ),
  );
}

Finder _tagLabel(String name) => find.textContaining(name, findRichText: true);
