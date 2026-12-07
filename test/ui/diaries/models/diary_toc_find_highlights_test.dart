import 'package:appflowy_editor/appflowy_editor.dart' as af;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/diary_blocks/diary_blocks_schema.dart';
import 'package:node_diary/ui/diaries/models/diary_find_query.dart';
import 'package:node_diary/ui/diaries/models/diary_find_rail_layout.dart';
import 'package:node_diary/ui/diaries/models/diary_toc.dart';
import 'package:node_diary/ui/diaries/models/diary_toc_find_highlights.dart';

af.Node _heading(int level, String text) => af.Node(
  type: kDiaryBlockHeading,
  attributes: <String, Object?>{
    kDiaryBlockLevelKey: level,
    kDiaryBlockDeltaKey: <Map<String, Object?>>[
      if (text.isNotEmpty) <String, Object?>{'insert': text},
    ],
  },
);

af.Node _paragraph(String text) => af.Node(
  type: kDiaryBlockParagraph,
  attributes: <String, Object?>{
    kDiaryBlockDeltaKey: <Map<String, Object?>>[
      if (text.isNotEmpty) <String, Object?>{'insert': text},
    ],
  },
);

af.Node _image() => af.Node(
  type: kDiaryBlockImage,
  attributes: <String, Object?>{'url': 'media/pic.png'},
);

af.Node _collapsedToggle(String title, List<af.Node> children) => af.Node(
  type: kDiaryBlockToggleList,
  attributes: <String, Object?>{
    kDiaryToggleCollapsedKey: true,
    kDiaryBlockDeltaKey: <Map<String, Object?>>[
      <String, Object?>{'insert': title},
    ],
  },
  children: children,
);

af.Document _doc(List<af.Node> children) =>
    af.Document(root: af.pageNode(children: children));

void main() {
  group('DiaryTocFindTracker', () {
    test(
      'maps leading, heading, paragraph, and toggle matches to sections',
      () {
        final doc = _doc(<af.Node>[
          _paragraph('文首提到咖啡一次'),
          _heading(1, '第一章 咖啡馆'),
          _paragraph('喝了第二杯咖啡'),
          _heading(2, '第二章 散步'),
          _paragraph('这段没有命中'),
          _heading(3, '第三章 折叠笔记'),
          _collapsedToggle('折叠里也有咖啡', <af.Node>[_paragraph('深层咖啡记录')]),
        ]);
        final headings = extractDiaryTocHeadings(doc);
        final pattern = compileDiaryFindPattern(
          const DiaryFindQuery(text: '咖啡'),
        )!;
        final found = findDiaryMatches(doc.root, pattern);
        expect(found.matches, hasLength(5));

        final tracker = DiaryTocFindTracker();
        final summary = tracker.compute(
          root: doc.root,
          headings: headings,
          matches: found.matches,
          currentIndex: 0,
        );

        expect(summary.active, isTrue);
        expect(summary.totalMatches, 5);
        expect(summary.leadingMatchCount, 1);
        expect(summary.leadingFirstMatchIndex, 0);
        expect(summary.hasLeadingMatches, isTrue);
        expect(summary.isCurrentLeading, isTrue);
        expect(summary.currentSectionIndex, -1);

        expect(summary.sectionMatchCounts, <int>[2, 0, 2]);
        expect(summary.sectionFirstMatchIndices, <int>[1, -1, 3]);
        expect(summary.matchFractions, hasLength(5));
        for (var i = 1; i < summary.matchFractions.length; i += 1) {
          expect(
            summary.matchFractions[i],
            greaterThanOrEqualTo(summary.matchFractions[i - 1]),
          );
        }

        // 仅切换当前项命中 O(1) 缓存快路径并同步 currentSectionIndex。
        final next = tracker.compute(
          root: doc.root,
          headings: headings,
          matches: found.matches,
          currentIndex: 3,
        );
        expect(next.currentMatchIndex, 3);
        expect(next.currentSectionIndex, 2);
        expect(next.isCurrentHeading(2), isTrue);
        expect(next.isCurrentLeading, isFalse);
        expect(identical(next.matchFractions, summary.matchFractions), isTrue);
        expect(
          identical(next.sectionMatchCounts, summary.sectionMatchCounts),
          isTrue,
        );
      },
    );

    test(
      'tolerates a detached heading during edit debounce without stalling later headings',
      () {
        final h1 = _heading(1, '第一节');
        final detached = _heading(2, '已删节');
        final h2 = _heading(1, '第三节');
        final doc = _doc(<af.Node>[
          h1,
          _paragraph('alpha'),
          h2,
          _paragraph('alpha'),
        ]);
        final staleHeadings = <DiaryTocHeading>[
          DiaryTocHeading(
            node: h1,
            title: '第一节',
            rawLevel: 1,
            level: 0,
            index: 0,
          ),
          DiaryTocHeading(
            node: detached,
            title: '已删节',
            rawLevel: 2,
            level: 1,
            index: 1,
          ),
          DiaryTocHeading(
            node: h2,
            title: '第三节',
            rawLevel: 1,
            level: 0,
            index: 2,
          ),
        ];
        final pattern = compileDiaryFindPattern(
          const DiaryFindQuery(text: 'alpha'),
        )!;
        final found = findDiaryMatches(doc.root, pattern);

        final summary = DiaryTocFindTracker().compute(
          root: doc.root,
          headings: staleHeadings,
          matches: found.matches,
          currentIndex: 1,
        );

        expect(summary.sectionMatchCounts, <int>[1, 0, 1]);
        expect(summary.sectionFirstMatchIndices, <int>[0, -1, 1]);
        expect(summary.currentSectionIndex, 2);
      },
    );

    test(
      'distributes fractions smoothly inside a single huge block and across media',
      () {
        final hugeText = 'key${'a' * 600}key${'b' * 600}key';
        final doc = _doc(<af.Node>[
          _paragraph(hugeText),
          _image(),
          _image(),
          _paragraph('tail key'),
        ]);
        final pattern = compileDiaryFindPattern(
          const DiaryFindQuery(text: 'key'),
        )!;
        final found = findDiaryMatches(doc.root, pattern);
        expect(found.matches, hasLength(4));

        final summary = DiaryTocFindTracker().compute(
          root: doc.root,
          headings: const <DiaryTocHeading>[],
          matches: found.matches,
          currentIndex: 2,
        );

        expect(summary.currentSectionIndex, isNull);
        expect(summary.matchFractions[0], lessThan(0.05));
        expect(summary.matchFractions[1], greaterThan(0.2));
        expect(summary.matchFractions[1], lessThan(0.6));
        expect(
          summary.matchFractions[2],
          greaterThan(summary.matchFractions[1]),
        );
        expect(summary.matchFractions[3], greaterThan(0.9));
      },
    );

    test(
      'tickHighlightForRange aggregates collapsed subheadings and binary searches nearest fraction',
      () {
        const summary = DiaryTocFindSummary(
          active: true,
          totalMatches: 4,
          truncated: false,
          currentMatchIndex: 2,
          leadingMatchCount: 0,
          leadingFirstMatchIndex: -1,
          sectionMatchCounts: <int>[0, 2, 0, 1, 1],
          sectionFirstMatchIndices: <int>[-1, 0, -1, 2, 3],
          currentSectionIndex: 3,
          matchFractions: <double>[0.1, 0.25, 0.65, 0.92],
        );

        // 刻度 0 覆盖标题 [0, 2)（包含被折叠掉的 H3 标题 1）。
        final range0 = summary.tickHighlightForRange(0, 2);
        expect(range0.hasMatch, isTrue);
        expect(range0.isCurrent, isFalse);

        // 刻度 1 覆盖标题 [2, 5)（包含当前匹配所在的标题 3）。
        final range1 = summary.tickHighlightForRange(2, 5);
        expect(range1.hasMatch, isTrue);
        expect(range1.isCurrent, isTrue);

        expect(summary.nearestMatchIndexForFraction(0.0), 0);
        expect(summary.nearestMatchIndexForFraction(0.17), 0);
        expect(summary.nearestMatchIndexForFraction(0.20), 1);
        expect(summary.nearestMatchIndexForFraction(0.60), 2);
        expect(summary.nearestMatchIndexForFraction(0.99), 3);
      },
    );
  });

  group('computeFindRailBands', () {
    test(
      'clusters dense matches into bounded pixel buckets and skips current match',
      () {
        final fractions = List<double>.generate(
          1000,
          (i) => i / 999,
          growable: false,
        );
        final bands = computeFindRailBands(
          matchFractions: fractions,
          trackHeight: 300,
          excludeMatchIndex: 500,
          minStep: 3.0,
        );

        expect(bands.length, lessThanOrEqualTo(100));
        final totalClustered = bands.fold<int>(0, (sum, b) => sum + b.count);
        expect(totalClustered, 999);
        for (final band in bands) {
          expect(band.centerY, inInclusiveRange(0.0, 300.0));
        }
      },
    );
  });

  group('DiaryFindRailLayout', () {
    test(
      'adapts hit width for preview vs edit, places outside wide column, and hides on tiny height',
      () {
        final narrowPreview = DiaryFindRailLayout.compute(
          viewportSize: const Size(390, 844),
          topCover: 100,
          bottomAvoid: 140,
          contentMaxWidth: null,
          editing: false,
        );
        expect(narrowPreview.visible, isTrue);
        expect(narrowPreview.placedOutsideColumn, isFalse);
        expect(narrowPreview.hitRect.width, 26.0);

        final narrowEdit = DiaryFindRailLayout.compute(
          viewportSize: const Size(390, 540),
          topCover: 100,
          bottomAvoid: 160,
          contentMaxWidth: null,
          editing: true,
        );
        expect(narrowEdit.visible, isTrue);
        expect(narrowEdit.hitRect.width, 16.0);

        final wide = DiaryFindRailLayout.compute(
          viewportSize: const Size(1280, 840),
          topCover: 80,
          bottomAvoid: 140,
          contentMaxWidth: 720,
          editing: false,
        );
        expect(wide.visible, isTrue);
        expect(wide.placedOutsideColumn, isTrue);
        expect(wide.hitRect.width, 36.0);
        expect(wide.railBoxLeft, greaterThan(1000));

        final tiny = DiaryFindRailLayout.compute(
          viewportSize: const Size(390, 260),
          topCover: 100,
          bottomAvoid: 140,
          contentMaxWidth: null,
          editing: true,
        );
        expect(tiny.visible, isFalse);
      },
    );
  });
}
