import 'package:appflowy_editor/appflowy_editor.dart' as af;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/diary_blocks/diary_blocks_schema.dart';
import 'package:node_diary/core/services/settings_service.dart';
import 'package:node_diary/ui/diaries/models/diary_preview_style/diary_preview_behavior.dart';
import 'package:node_diary/ui/diaries/models/diary_preview_style/diary_preview_presets.dart';
import 'package:node_diary/ui/diaries/models/diary_preview_style/diary_preview_settings.dart';
import 'package:node_diary/ui/diaries/models/diary_toc.dart';
import 'package:shared_preferences/shared_preferences.dart';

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
  TestWidgetsFlutterBinding.ensureInitialized();

  group('extractDiaryTocHeadings', () {
    test(
      'skips blank headings and normalizes levels from min level present',
      () {
        final doc = _doc(<af.Node>[
          _heading(2, '   '),
          _heading(2, '出发之前'),
          _paragraph('正文一段'),
          _heading(3, '鸭川的\n傍晚'),
          _heading(5, '更深一级'),
          _heading(6, '最深一级'),
          _heading(4, ''),
        ]);

        final headings = extractDiaryTocHeadings(doc);
        expect(headings, hasLength(4));
        expect(headings.map((h) => h.title).toList(), <String>[
          '出发之前',
          '鸭川的 傍晚',
          '更深一级',
          '最深一级',
        ]);
        // 最高级是 H2：H2→0、H3→1、H5/H6→2（最多三级）。
        expect(headings.map((h) => h.level).toList(), <int>[0, 1, 2, 2]);
        expect(headings.map((h) => h.rawLevel).toList(), <int>[2, 3, 5, 6]);
        expect(headings.map((h) => h.index).toList(), <int>[0, 1, 2, 3]);
      },
    );

    test(
      'includes headings nested inside collapsed toggle_list in pre-order',
      () {
        final doc = _doc(<af.Node>[
          _heading(1, '外层一'),
          _collapsedToggle('折叠块', <af.Node>[
            _heading(2, '折叠内标题'),
            _collapsedToggle('内层折叠', <af.Node>[_heading(3, '深层标题')]),
          ]),
          _heading(1, '外层二'),
        ]);

        final headings = extractDiaryTocHeadings(doc);
        expect(headings.map((h) => h.title).toList(), <String>[
          '外层一',
          '折叠内标题',
          '深层标题',
          '外层二',
        ]);
        expect(headings.map((h) => h.level).toList(), <int>[0, 1, 2, 0]);
      },
    );
  });

  group('DiaryTocLayout three form factors', () {
    List<DiaryTocHeading> makeHeadings(int count) {
      final doc = _doc(<af.Node>[
        for (var i = 0; i < count; i += 1)
          _heading((i % 3) + 1, '第 ${i + 1} 节标题'),
      ]);
      return extractDiaryTocHeadings(doc);
    }

    test('hides when fewer than 2 headings regardless of screen width', () {
      final one = makeHeadings(1);
      final compact = DiaryTocLayout.compute(
        headings: one,
        viewportSize: const Size(390, 844),
        topCover: 100,
        bottomAvoid: 72,
        bottomCardMargin: 16,
        contentMaxWidth: null,
        embedded: false,
        sidebarPinned: true,
        longEnoughForRail: true,
        editing: false,
        textScale: 1,
        isDesktop: false,
      );
      final wide = DiaryTocLayout.compute(
        headings: one,
        viewportSize: const Size(1280, 800),
        topCover: 56,
        bottomAvoid: 72,
        bottomCardMargin: 16,
        contentMaxWidth: 720,
        embedded: false,
        sidebarPinned: true,
        longEnoughForRail: true,
        editing: false,
        textScale: 1,
        isDesktop: true,
      );
      expect(compact.mode, DiaryTocMode.hidden);
      expect(wide.mode, DiaryTocMode.hidden);
    });

    test(
      'compact mobile uses edge rail when > 1.5 screens and narrows hit rect in edit mode',
      () {
        final headings = makeHeadings(9);
        final shortDoc = DiaryTocLayout.compute(
          headings: headings,
          viewportSize: const Size(390, 844),
          topCover: 104,
          bottomAvoid: 72,
          bottomCardMargin: 16,
          contentMaxWidth: null,
          embedded: false,
          sidebarPinned: true,
          longEnoughForRail: false,
          editing: false,
          textScale: 1,
          isDesktop: false,
        );
        expect(shortDoc.mode, DiaryTocMode.hidden);

        final preview = DiaryTocLayout.compute(
          headings: headings,
          viewportSize: const Size(390, 844),
          topCover: 104,
          bottomAvoid: 72,
          bottomCardMargin: 16,
          contentMaxWidth: null,
          embedded: false,
          sidebarPinned: true,
          longEnoughForRail: true,
          editing: false,
          textScale: 1,
          isDesktop: false,
        );
        expect(preview.mode, DiaryTocMode.rail);
        expect(preview.placedOutsideColumn, isFalse);
        expect(preview.railRightEdge, closeTo(387, 0.01));
        expect(preview.hitRect.width, closeTo(26, 0.01));
        expect(preview.cardWidth, closeTo(256, 0.01));
        expect(preview.cardLeft, closeTo(390 - 8 - 256, 0.01));
        expect(preview.pitch, closeTo(10, 0.01));
        expect(preview.ticks.first.restWidth, 9.0);
        expect(preview.ticks[1].restWidth, 6.0);
        expect(preview.ticks[2].restWidth, 4.0);

        final editing = DiaryTocLayout.compute(
          headings: headings,
          viewportSize: const Size(390, 844),
          topCover: 104,
          bottomAvoid: 72,
          bottomCardMargin: 16,
          contentMaxWidth: null,
          embedded: false,
          sidebarPinned: true,
          longEnoughForRail: true,
          editing: true,
          textScale: 1,
          isDesktop: false,
        );
        expect(editing.hitRect.width, closeTo(16, 0.01));
      },
    );

    test(
      'medium & dual-pane right column place rail 20dp outside column and never pin sidebar',
      () {
        final headings = makeHeadings(6);
        final medium = DiaryTocLayout.compute(
          headings: headings,
          viewportSize: const Size(960, 900),
          topCover: 64,
          bottomAvoid: 72,
          bottomCardMargin: 16,
          contentMaxWidth: 720,
          embedded: false,
          sidebarPinned: true,
          longEnoughForRail: true,
          editing: false,
          textScale: 1,
          isDesktop: true,
        );
        expect(medium.mode, DiaryTocMode.rail);
        expect(medium.canPinSidebar, isFalse);
        expect(medium.placedOutsideColumn, isTrue);
        // columnRight = (960 + 720) / 2 = 840 → railBoxLeft = 860
        expect(medium.railBoxLeft, closeTo(860, 0.01));
        expect(medium.hitRect.width, closeTo(36, 0.01));

        final embeddedWide = DiaryTocLayout.compute(
          headings: headings,
          viewportSize: const Size(1280, 800),
          topCover: 0,
          bottomAvoid: 72,
          bottomCardMargin: 16,
          contentMaxWidth: 720,
          embedded: true,
          sidebarPinned: true,
          longEnoughForRail: true,
          editing: false,
          textScale: 1,
          isDesktop: true,
        );
        expect(embeddedWide.canPinSidebar, isFalse);
        expect(embeddedWide.mode, DiaryTocMode.rail);
      },
    );

    test(
      'expanded window with rightSpace >= 232 pins sidebar even when <= 1.5 screens',
      () {
        final headings = makeHeadings(4);
        final pinned = DiaryTocLayout.compute(
          headings: headings,
          viewportSize: const Size(1280, 800),
          topCover: 56,
          bottomAvoid: 72,
          bottomCardMargin: 16,
          contentMaxWidth: 720,
          embedded: false,
          sidebarPinned: true,
          longEnoughForRail: false,
          editing: false,
          textScale: 1,
          isDesktop: true,
        );
        expect(pinned.canPinSidebar, isTrue);
        expect(pinned.mode, DiaryTocMode.sidebar);
        expect(pinned.sidebarWidth, 204);
        expect(pinned.sidebarLeft, closeTo(1040, 0.01));
        expect(pinned.sidebarTop, closeTo(92, 0.01));

        final unpinned = DiaryTocLayout.compute(
          headings: headings,
          viewportSize: const Size(1280, 800),
          topCover: 56,
          bottomAvoid: 72,
          bottomCardMargin: 16,
          contentMaxWidth: 720,
          embedded: false,
          sidebarPinned: false,
          longEnoughForRail: false,
          editing: false,
          textScale: 1,
          isDesktop: true,
        );
        expect(unpinned.canPinSidebar, isTrue);
        expect(unpinned.mode, DiaryTocMode.rail);
        expect(unpinned.placedOutsideColumn, isTrue);
      },
    );

    test(
      'compresses pitch, filters level 2, and downsamples extreme 200-heading diaries cleanly',
      () {
        final many = makeHeadings(200);
        final layout = DiaryTocLayout.compute(
          headings: many,
          viewportSize: const Size(390, 844),
          topCover: 104,
          bottomAvoid: 72,
          bottomCardMargin: 16,
          contentMaxWidth: null,
          embedded: false,
          sidebarPinned: false,
          longEnoughForRail: true,
          editing: false,
          textScale: 1,
          isDesktop: false,
        );
        final maxAllowedRailH = (844 - 72 - 104) * 0.42;
        expect(layout.pitch, greaterThanOrEqualTo(DiaryTocLayout.minPitch));
        expect(layout.railHeight, lessThanOrEqualTo(maxAllowedRailH + 0.5));
        expect(layout.ticks.first.headingIndex, 0);
        expect(layout.ticks.last.headingIndex, greaterThanOrEqualTo(198));
        expect(layout.cardScrollable, isTrue);

        for (var i = 0; i < many.length; i += 1) {
          final tickIdx = layout.tickIndexForHeading(i);
          expect(tickIdx, inInclusiveRange(0, layout.ticks.length - 1));
        }

        // 超高卡片打开时自动将目标行滚到可视区中部。
        final placement = layout.placementForHeading(120);
        expect(placement.initialScrollOffset, greaterThan(0));
      },
    );
  });

  group('activeHeadingIndexForOffsets', () {
    test(
      'binary-searches threshold accurately including top and bottom edges',
      () {
        const tops = <double>[200, 600, 1200, 1800, 2600];
        expect(activeHeadingIndexForOffsets(tops, 150, atBottom: false), -1);
        expect(activeHeadingIndexForOffsets(tops, 200, atBottom: false), 0);
        expect(activeHeadingIndexForOffsets(tops, 1199.9, atBottom: false), 1);
        expect(activeHeadingIndexForOffsets(tops, 1200, atBottom: false), 2);
        expect(activeHeadingIndexForOffsets(tops, 300, atBottom: true), 4);
        expect(
          activeHeadingIndexForOffsets(const <double>[], 300, atBottom: false),
          -1,
        );
      },
    );
  });

  group('Settings persistence & backup isolation', () {
    test(
      'DiaryPreviewBehavior.headingToc defaults true and survives presets',
      () {
        expect(DiaryPreviewBehavior.defaults.headingToc, isTrue);
        expect(
          DiaryPreviewBehavior.defaults.toJson().containsKey('headingToc'),
          isFalse,
        );

        final off = DiaryPreviewBehavior.defaults.copyWith(headingToc: false);
        expect(DiaryPreviewBehavior.fromJson(off.toJson()).headingToc, isFalse);

        final settings = DiaryPreviewSettings.defaults.withBehavior(off);
        final encoded = settings.encode();
        final decoded = DiaryPreviewSettings.decode(encoded);
        expect(decoded.behavior.headingToc, isFalse);

        // 套用内置外观预设不得改动阅读行为（headingToc）。
        final preset = DiaryPreviewPresets.styles.values.first;
        final afterPreset = decoded.withCurrent(preset);
        expect(afterPreset.behavior.headingToc, isFalse);
      },
    );

    test(
      'SettingsService diaryTocSidebarPinned is local-only and excluded from backup',
      () async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        final settings = await SettingsService.create();
        expect(settings.isDiaryTocSidebarPinned, isTrue);

        final snapshot = settings.captureBackupSnapshot();
        await settings.setDiaryTocSidebarPinned(false);
        expect(settings.isDiaryTocSidebarPinned, isFalse);

        // 备份回滚不得触碰本机偏好（不随备份、不同步）。
        await snapshot.restore();
        expect(settings.isDiaryTocSidebarPinned, isFalse);
      },
    );
  });
}
