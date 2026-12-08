import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/ui/diaries/models/diary_card_style/diary_card_style.dart';
import 'package:node_diary/ui/diaries/models/diary_card_style/diary_card_style_code.dart';
import 'package:node_diary/ui/diaries/models/diary_card_style/diary_card_style_presets.dart';
import 'package:node_diary/ui/diaries/models/diary_card_style/diary_card_style_settings.dart';
import 'package:node_diary/ui/diaries/models/diary_card_style/diary_timeline_behavior.dart';
import 'package:node_diary/ui/diaries/models/diary_card_style/diary_timeline_presets.dart';

/// 41 项时间线外观字段全部偏离默认值，用于验证完整往返与稀疏编码。
const _everyTimelineStyle = DiaryTimelineStyle(
  material: TimelineCardMaterial.flat,
  radius: 10,
  tint: TimelineCardTint.mood,
  density: TimelineDensity.compact,
  glass: true,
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
      const style = DiaryTimelineStyle();
      expect(style, DiaryTimelineStyle.defaults);
      expect(style.toJson(), isEmpty);
      expect(DiaryTimelineStyle.fromJson(const <String, Object?>{}), style);
      expect(DiaryTimelineStyle.fromJson(null), style);
    });

    test('round-trips all 41 non-default appearance fields', () {
      final json = _everyTimelineStyle.toJson();
      expect(json.length, 41);
      final encoded = jsonEncode(json);
      final decoded = DiaryTimelineStyle.fromJson(
        jsonDecode(encoded) as Map<String, Object?>,
      );
      expect(decoded, _everyTimelineStyle);
      expect(decoded.hashCode, _everyTimelineStyle.hashCode);
    });

    test('supports -1 (all) sentinel and clamps out-of-range values', () {
      final parsedAll = DiaryTimelineStyle.fromJson(<String, Object?>{
        'lines': DiaryTimelineStyle.allValue,
        'commentCount': DiaryTimelineStyle.allValue,
        'commentLines': DiaryTimelineStyle.allValue,
        'radius': 999,
      });
      expect(parsedAll.lines, DiaryTimelineStyle.allValue);
      expect(parsedAll.commentCount, DiaryTimelineStyle.allValue);
      expect(parsedAll.commentLines, DiaryTimelineStyle.allValue);
      expect(parsedAll.radius, DiaryCardStyleLimits.cornerRadius.max);

      final outOfRange = DiaryTimelineStyle.fromJson(<String, Object?>{
        'material': 'unknown_value',
        'node': 12345,
        'radius': -10,
        'lines': 1,
        'imgMax': 99,
        'tagMax': -5,
        'commentCount': 99,
        'commentLines': 0,
        'showWeather': 'not_a_bool',
        'glass': 'not_a_bool',
      });
      expect(outOfRange.material, TimelineCardMaterial.bubble);
      expect(outOfRange.node, TimelineNodeStyle.face);
      expect(outOfRange.radius, DiaryCardStyleLimits.cornerRadius.min);
      expect(outOfRange.lines, 2);
      expect(outOfRange.imgMax, 9);
      expect(outOfRange.tagMax, 1);
      expect(outOfRange.commentCount, 10);
      expect(outOfRange.commentLines, 1);
      expect(outOfRange.showWeather, isTrue);
      expect(outOfRange.glass, isFalse);
    });

    test(
      'TimelineTimeFormat.none round-trips via json and style code while unknown value falls back to clock',
      () {
        const style = DiaryTimelineStyle(
          node: TimelineNodeStyle.time,
          anchor: TimelineAnchorStyle.none,
          timeFmt: TimelineTimeFormat.none,
        );
        final json = style.toJson();
        expect(json['timeFmt'], 'none');
        expect(DiaryTimelineStyle.fromJson(json), style);

        final code = DiaryTimelineStyleCode.encode(style);
        expect(DiaryTimelineStyleCode.decode(code).style, style);

        final fallback = DiaryTimelineStyle.fromJson(<String, Object?>{
          'timeFmt': 'legacy_or_unknown',
        });
        expect(fallback.timeFmt, TimelineTimeFormat.clock);
      },
    );

    test('all 9 independent timeline presets are distinct and matchable', () {
      expect(DiaryTimelinePresets.styles.length, 9);
      for (final id in DiaryCardPresetId.values) {
        final preset = DiaryTimelinePresets.styleOf(id);
        expect(DiaryTimelinePresets.match(preset), id);
      }

      expect(
        DiaryTimelinePresets.styleOf(DiaryCardPresetId.classic),
        DiaryTimelineStyle.defaults,
      );

      final compact = DiaryTimelinePresets.styleOf(DiaryCardPresetId.compact);
      expect(compact.density, TimelineDensity.compact);
      expect(compact.node, TimelineNodeStyle.dot);
      expect(compact.nodeSize, TimelineNodeSize.s);
      expect(compact.lines, 3);
      expect(compact.commentCount, 0);

      final magazine = DiaryTimelinePresets.styleOf(DiaryCardPresetId.magazine);
      expect(magazine.material, TimelineCardMaterial.card);
      expect(magazine.radius, 28);
      expect(magazine.density, TimelineDensity.relaxed);
      expect(magazine.imgLayout, TimelineImageLayout.hero);
      expect(magazine.lines, 8);

      final minimal = DiaryTimelinePresets.styleOf(DiaryCardPresetId.minimal);
      expect(minimal.material, TimelineCardMaterial.flat);
      expect(minimal.rail, TimelineRailStyle.dashed);
      expect(minimal.node, TimelineNodeStyle.dot);
      expect(minimal.showTags, isFalse);
      expect(minimal.commentCount, 0);
      expect(minimal.monthCard, TimelineMonthCardStyle.stats);

      final gallery = DiaryTimelinePresets.styleOf(DiaryCardPresetId.gallery);
      expect(gallery.imgLayout, TimelineImageLayout.hero);
      expect(gallery.node, TimelineNodeStyle.thumb);
      expect(gallery.nodeSize, TimelineNodeSize.l);

      final sticky = DiaryTimelinePresets.styleOf(DiaryCardPresetId.sticky);
      expect(sticky.material, TimelineCardMaterial.card);
      expect(sticky.radius, 12);
      expect(sticky.tint, TimelineCardTint.mood);
      expect(sticky.node, TimelineNodeStyle.emoji);

      final journal = DiaryTimelinePresets.styleOf(DiaryCardPresetId.journal);
      expect(journal.rail, TimelineRailStyle.dashed);
      expect(journal.anchor, TimelineAnchorStyle.label);
      expect(journal.node, TimelineNodeStyle.emoji);
      expect(journal.commentStyle, TimelineCommentStyle.thread);
      expect(journal.commentCount, 3);
      expect(journal.lunar, isTrue);

      final mood = DiaryTimelinePresets.styleOf(DiaryCardPresetId.mood);
      expect(mood.tint, TimelineCardTint.mood);
      expect(mood.nodeSize, TimelineNodeSize.l);

      final glass = DiaryTimelinePresets.styleOf(DiaryCardPresetId.glass);
      expect(glass.glass, isTrue);
    });
  });

  group('DiaryTimelineBehavior & Independent DiaryCardStyleSettings', () {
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
      'timeline and list/waterfall settings are strictly isolated and backward-compatible',
      () {
        final listMagazine = DiaryCardPresets.styleOf(
          DiaryCardPresetId.magazine,
        );
        final initial = DiaryCardStyleSettings(
          current: listMagazine,
          timelineStyle: _everyTimelineStyle,
          timelineBehavior: _everyTimelineBehavior,
        );
        final raw = initial.encode();
        final restored = DiaryCardStyleSettings.decode(raw);
        expect(restored.current, listMagazine);
        expect(restored.timelineStyle, _everyTimelineStyle);
        expect(restored.timelineBehavior, _everyTimelineBehavior);

        // 列表样式码与时间线样式码各自独立、互不混淆。
        final tlCode = DiaryTimelineStyleCode.encode(_everyTimelineStyle);
        expect(tlCode, startsWith('jotsy-timeline:v1:'));
        final decodedTl = DiaryTimelineStyleCode.decode(tlCode);
        expect(decodedTl.style, _everyTimelineStyle);
        expect(DiaryCardStyleCode.decode(tlCode).style, isNull);

        // 改时间线预设与我的样式，不影响列表 / 瀑布流或行为。
        final tlGlass = DiaryTimelinePresets.styleOf(DiaryCardPresetId.glass);
        final afterTlChange = restored
            .withTimelineStyle(tlGlass)
            .addSavedTimeline('我的时间线', tlGlass);
        expect(afterTlChange.current, listMagazine);
        expect(afterTlChange.saved, isEmpty);
        expect(afterTlChange.timelineStyle, tlGlass);
        expect(afterTlChange.savedTimeline.length, 1);
        expect(afterTlChange.timelineBehavior, _everyTimelineBehavior);

        // 改列表 / 瀑布流样式，不影响时间线。
        final listMinimal = DiaryCardPresets.styleOf(DiaryCardPresetId.minimal);
        final afterListChange = afterTlChange.withCurrent(listMinimal);
        expect(afterListChange.current, listMinimal);
        expect(afterListChange.timelineStyle, tlGlass);
        expect(afterListChange.savedTimeline.length, 1);
        expect(afterListChange.timelineBehavior, _everyTimelineBehavior);

        // 向后兼容旧存档（曾把 timeline 放在 current.timeline 下）。
        final legacyJson = jsonEncode(<String, Object>{
          'v': 1,
          'current': <String, Object>{
            'timeline': <String, Object>{'material': 'flat', 'lunar': true},
          },
        });
        final migrated = DiaryCardStyleSettings.decode(legacyJson);
        expect(migrated.timelineStyle.material, TimelineCardMaterial.flat);
        expect(migrated.timelineStyle.lunar, isTrue);
      },
    );
  });
}
