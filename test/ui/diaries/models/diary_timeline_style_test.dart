import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/ui/diaries/models/diary_card_style/diary_card_style.dart';
import 'package:node_diary/ui/diaries/models/diary_card_style/diary_card_style_code.dart';
import 'package:node_diary/ui/diaries/models/diary_card_style/diary_card_style_presets.dart';
import 'package:node_diary/ui/diaries/models/diary_card_style/diary_card_style_settings.dart';
import 'package:node_diary/ui/diaries/models/diary_card_style/diary_timeline_behavior.dart';

/// 40 项时间线外观字段全部偏离默认值，用于验证完整往返与稀疏编码。
const _everyTimelineStyle = DiaryTimelineStyle(
  material: TimelineCardMaterial.flat,
  radius: 10,
  tint: TimelineCardTint.mood,
  density: TimelineDensity.compact,
  rail: TimelineRailStyle.dashed,
  todayRail: false,
  node: TimelineNodeStyle.time,
  nodeSize: TimelineNodeSize.l,
  halo: false,
  anchor: TimelineAnchorStyle.label,
  group: TimelineGroupBy.week,
  weekday: false,
  lunar: true,
  dayStats: false,
  monthCard: TimelineMonthCardStyle.stats,
  timeFmt: TimelineTimeFormat.relative,
  untitled: TimelineUntitledMode.first,
  lines: 8,
  expand: TimelineExpandMode.open,
  imgLayout: TimelineImageLayout.strip,
  imgMax: 6,
  mediaPlay: false,
  showWeather: false,
  showLocation: false,
  showNotebook: false,
  showTags: false,
  showEnergy: true,
  showWords: true,
  showLinks: false,
  tagMax: 2,
  commentCount: 5,
  commentPick: TimelineCommentPick.ends,
  commentOrder: TimelineCommentOrder.desc,
  commentMore: TimelineCommentMore.expand,
  commentStyle: TimelineCommentStyle.bubble,
  commentLines: 4,
  commentTime: TimelineCommentTime.date,
  commentMood: false,
  commentImages: false,
  commentQuote: false,
);

/// 17 项时间线行为字段全部偏离默认值。
const _everyTimelineBehavior = DiaryTimelineBehavior(
  composer: false,
  drafts: false,
  pinned: false,
  pinnedMax: 6,
  onThisDay: false,
  onThisDayRange: TimelineOtdRange.week,
  weeklyRecap: true,
  todos: TimelineTodosMode.list,
  dayChips: false,
  capsule: TimelineCapsuleMode.lock,
  anchorTap: TimelineAnchorTap.calendar,
  anchorDial: false,
  sticky: false,
  swipe: TimelineSwipeAction.none,
  entrance: TimelineEntranceStyle.fade,
  backToday: false,
  jumpBack: false,
);

void main() {
  group('DiaryTimelineStyle', () {
    test('defaults serialize to empty sparse json map', () {
      const style = DiaryCardStyle();
      expect(style.timeline, DiaryTimelineStyle.defaults);
      expect(style.toJson(), isEmpty);
      expect(DiaryCardStyle.fromJson(const <String, Object?>{}), style);
      expect(DiaryCardStyle.fromJson(null), style);
    });

    test('round-trips all 40 non-default appearance fields', () {
      const style = DiaryCardStyle(timeline: _everyTimelineStyle);
      final json = style.toJson();
      final timelineJson = json['timeline'] as Map<String, Object?>;
      expect(timelineJson.length, 40);
      final encoded = jsonEncode(json);
      final decoded = DiaryCardStyle.fromJson(
        jsonDecode(encoded) as Map<String, Object?>,
      );
      expect(decoded.timeline, _everyTimelineStyle);
      expect(decoded.timeline.hashCode, _everyTimelineStyle.hashCode);
    });

    test('supports -1 (all) sentinel and clamps out-of-range values', () {
      final parsedAll = DiaryCardStyle.fromJson(<String, Object?>{
        'timeline': <String, Object?>{
          'lines': DiaryTimelineStyle.allValue,
          'commentCount': DiaryTimelineStyle.allValue,
          'commentLines': DiaryTimelineStyle.allValue,
          'radius': 999,
        },
      }).timeline;
      expect(parsedAll.lines, DiaryTimelineStyle.allValue);
      expect(parsedAll.commentCount, DiaryTimelineStyle.allValue);
      expect(parsedAll.commentLines, DiaryTimelineStyle.allValue);
      expect(parsedAll.radius, DiaryCardStyleLimits.cornerRadius.max);

      final outOfRange = DiaryCardStyle.fromJson(<String, Object?>{
        'timeline': <String, Object?>{
          'material': 'unknown_value',
          'node': 12345,
          'radius': -10,
          'lines': 1,
          'imgMax': 99,
          'tagMax': -5,
          'commentCount': 99,
          'commentLines': 0,
          'showWeather': 'not_a_bool',
        },
      }).timeline;
      expect(outOfRange.material, TimelineCardMaterial.bubble);
      expect(outOfRange.node, TimelineNodeStyle.face);
      expect(outOfRange.radius, DiaryCardStyleLimits.cornerRadius.min);
      expect(outOfRange.lines, 2);
      expect(outOfRange.imgMax, 9);
      expect(outOfRange.tagMax, 1);
      expect(outOfRange.commentCount, 10);
      expect(outOfRange.commentLines, 1);
      expect(outOfRange.showWeather, isTrue);
    });

    test('all 9 built-in presets define exact timeline overrides', () {
      expect(DiaryCardPresets.styles.length, 9);
      DiaryTimelineStyle presetTimeline(DiaryCardPresetId id) =>
          DiaryCardPresets.styleOf(id).timeline;

      expect(
        presetTimeline(DiaryCardPresetId.classic),
        DiaryTimelineStyle.defaults,
      );

      final compact = presetTimeline(DiaryCardPresetId.compact);
      expect(compact.density, TimelineDensity.compact);
      expect(compact.node, TimelineNodeStyle.dot);
      expect(compact.nodeSize, TimelineNodeSize.s);
      expect(compact.lines, 3);
      expect(compact.commentCount, 0);

      final magazine = presetTimeline(DiaryCardPresetId.magazine);
      expect(magazine.material, TimelineCardMaterial.card);
      expect(magazine.radius, 28);
      expect(magazine.density, TimelineDensity.relaxed);
      expect(magazine.imgLayout, TimelineImageLayout.hero);
      expect(magazine.lines, 8);

      final minimal = presetTimeline(DiaryCardPresetId.minimal);
      expect(minimal.material, TimelineCardMaterial.flat);
      expect(minimal.rail, TimelineRailStyle.dashed);
      expect(minimal.node, TimelineNodeStyle.dot);
      expect(minimal.showTags, isFalse);
      expect(minimal.commentCount, 0);
      expect(minimal.monthCard, TimelineMonthCardStyle.stats);

      final gallery = presetTimeline(DiaryCardPresetId.gallery);
      expect(gallery.imgLayout, TimelineImageLayout.hero);
      expect(gallery.node, TimelineNodeStyle.thumb);
      expect(gallery.nodeSize, TimelineNodeSize.l);

      final sticky = presetTimeline(DiaryCardPresetId.sticky);
      expect(sticky.material, TimelineCardMaterial.card);
      expect(sticky.radius, 12);
      expect(sticky.tint, TimelineCardTint.mood);
      expect(sticky.node, TimelineNodeStyle.emoji);

      final journal = presetTimeline(DiaryCardPresetId.journal);
      expect(journal.rail, TimelineRailStyle.dashed);
      expect(journal.anchor, TimelineAnchorStyle.label);
      expect(journal.node, TimelineNodeStyle.emoji);
      expect(journal.commentStyle, TimelineCommentStyle.thread);
      expect(journal.commentCount, 3);
      expect(journal.lunar, isTrue);

      final mood = presetTimeline(DiaryCardPresetId.mood);
      expect(mood.tint, TimelineCardTint.mood);
      expect(mood.nodeSize, TimelineNodeSize.l);

      expect(
        DiaryCardPresets.styleOf(DiaryCardPresetId.glass).surface.material,
        DiaryCardMaterial.glass,
      );
    });
  });

  group('DiaryTimelineBehavior & DiaryCardStyleSettings', () {
    test(
      'defaults serialize to empty sparse json and round-trip all 17 fields',
      () {
        const defaults = DiaryTimelineBehavior();
        expect(defaults.toJson(), isEmpty);
        expect(
          DiaryTimelineBehavior.fromJson(const <String, Object?>{}),
          defaults,
        );

        final json = _everyTimelineBehavior.toJson();
        expect(json.length, 17);
        final decoded = DiaryTimelineBehavior.fromJson(
          jsonDecode(jsonEncode(json)) as Map<String, Object?>,
        );
        expect(decoded, _everyTimelineBehavior);
        expect(decoded.hashCode, _everyTimelineBehavior.hashCode);
      },
    );

    test(
      'fault-tolerant behavior parsing clamps pinnedMax and ignores bad input',
      () {
        final parsed = DiaryTimelineBehavior.fromJson(<String, Object?>{
          'pinnedMax': 99,
          'todos': 'bad_enum',
          'entrance': 42,
          'composer': 'yes',
        });
        expect(parsed.pinnedMax, 12);
        expect(parsed.todos, TimelineTodosMode.fold);
        expect(parsed.entrance, TimelineEntranceStyle.grow);
        expect(parsed.composer, isTrue);

        final lowPinned = DiaryTimelineBehavior.fromJson(<String, Object?>{
          'pinnedMax': 0,
        });
        expect(lowPinned.pinnedMax, 1);
      },
    );

    test(
      'settings round-trip preserves timelineBehavior and style code never overwrites it',
      () {
        const initial = DiaryCardStyleSettings(
          current: DiaryCardStyle(timeline: _everyTimelineStyle),
          timelineBehavior: _everyTimelineBehavior,
        );
        final raw = initial.encode();
        final restored = DiaryCardStyleSettings.decode(raw);
        expect(restored.current.timeline, _everyTimelineStyle);
        expect(restored.timelineBehavior, _everyTimelineBehavior);

        // 样式码只含外观，不含行为。
        final code = DiaryCardStyleCode.encode(initial.current);
        final decodedStyle = DiaryCardStyleCode.decode(code);
        expect(decodedStyle.style, isNotNull);
        expect(decodedStyle.style!.timeline, _everyTimelineStyle);

        // 应用预设时，timelineBehavior 保持原样。
        final magazine = DiaryCardPresets.styleOf(DiaryCardPresetId.magazine);
        final afterPreset = restored.withCurrent(magazine);
        expect(afterPreset.current.timeline, magazine.timeline);
        expect(afterPreset.timelineBehavior, _everyTimelineBehavior);
      },
    );
  });
}
