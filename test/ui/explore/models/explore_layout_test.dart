import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/services/app_features.dart';
import 'package:node_diary/ui/explore/controllers/explore_period_picker.dart';
import 'package:node_diary/ui/explore/models/explore_appearance.dart';
import 'package:node_diary/ui/explore/models/explore_layout.dart';
import 'package:node_diary/ui/explore/models/explore_layout_code.dart';
import 'package:node_diary/ui/explore/models/explore_module_config.dart';
import 'package:node_diary/ui/explore/models/explore_module_id.dart';
import 'package:node_diary/ui/explore/models/explore_module_options.dart';
import 'package:node_diary/ui/explore/models/explore_module_spec.dart';
import 'package:node_diary/ui/explore/models/explore_period.dart';
import 'package:node_diary/ui/explore/models/explore_presets.dart';
import 'package:node_diary/ui/explore/models/explore_settings.dart';

void main() {
  group('ExploreLayout', () {
    test(
      'every module is registered once and the defaults hold all of them',
      () {
        expect(
          ExploreModuleSpec.all.map((spec) => spec.id).toSet(),
          ExploreModuleId.values.toSet(),
        );
        expect(ExploreModuleSpec.all, hasLength(ExploreModuleId.values.length));
        expect(
          ExploreLayout.defaults.modules.map((config) => config.id),
          ExploreModuleSpec.all.map((spec) => spec.id),
        );
        for (final spec in ExploreModuleSpec.all) {
          final keys = spec.options.map((option) => option.key).toList();
          expect(keys.toSet(), hasLength(keys.length), reason: '${spec.id}');
        }
      },
    );

    test('round trips through json and keeps the default equal', () {
      final layout = ExploreLayout.defaults
          .withModule(
            ExploreLayout.defaults
                .module(ExploreModuleId.heatmap)
                .copyWith(visible: false, span: ExploreModuleSpan.half)
                .withOption(ExploreOptions.heatmapBasis, 'words'),
          )
          .moveModule(5, 0)
          .copyWith(
            showPeriodBar: false,
            appearance: const ExploreAppearance(
              density: ExploreDensity.compact,
              radius: 16,
            ),
          );
      final decoded = ExploreLayout.fromJson(
        jsonDecode(jsonEncode(layout.toJson())),
      );
      expect(decoded, layout);
      expect(decoded.isDefault, isFalse);
      expect(
        ExploreLayout.fromJson(
          jsonDecode(jsonEncode(ExploreLayout.defaults.toJson())),
        ),
        ExploreLayout.defaults,
      );
    });

    test('keeps unknown modules in place and appends missing known ones', () {
      final layout = ExploreLayout.fromJson(<String, dynamic>{
        'm': <Object>[
          <String, Object>{'id': 'tags', 'on': false},
          <String, Object>{'id': 'futureCard', 'on': true, 'x': 1},
          <String, Object>{'id': 'tags', 'on': true},
          'garbage',
          <String, Object>{'id': 'greeting'},
        ],
      });
      expect(layout.entries[0], isA<ExploreModuleConfig>());
      expect((layout.entries[0] as ExploreModuleConfig).visible, isFalse);
      expect(layout.entries[1], isA<ExploreUnknownModule>());
      expect(layout.entries[2], isA<ExploreModuleConfig>());
      expect(
        layout.modules.map((config) => config.id),
        hasLength(ExploreModuleId.values.length),
      );
      // 移动已知卡片时，认不出的卡片停在原位。
      final moved = layout.moveModule(0, 1);
      expect(moved.entries[1], isA<ExploreUnknownModule>());
      expect(
        (moved.entries[0] as ExploreModuleConfig).id,
        ExploreModuleId.greeting,
      );
      final encoded = jsonEncode(moved.toJson());
      expect(encoded, contains('"futureCard"'));
      expect(encoded, contains('"x":1'));
    });

    test('bad option values fall back alone and unknown keys survive', () {
      final layout = ExploreLayout.fromJson(<String, dynamic>{
        'm': <Object>[
          <String, Object>{
            'id': 'heatmap',
            'span': 'bogus',
            'o': <String, Object>{
              'basis': 'nonsense',
              'span': 'weeks52',
              'legend': 'yes',
              'futureKey': <int>[1, 2],
            },
          },
          <String, Object>{
            'id': 'overview',
            'o': <String, Object>{
              'metrics': <Object>['words', 'words', 'bogus', 3, 'entries'],
              'columns': 4,
            },
          },
        ],
      });
      final heatmap = layout.module(ExploreModuleId.heatmap);
      expect(heatmap.span, ExploreModuleSpan.auto);
      expect(
        heatmap.choice(ExploreOptions.heatmapBasis),
        ExploreHeatBasis.entries,
      );
      expect(
        heatmap.choice(ExploreOptions.heatmapSpan),
        ExploreHeatmapSpan.weeks52,
      );
      expect(heatmap.toggle(ExploreOptions.heatmapLegend), isTrue);
      expect(heatmap.options['futureKey'], <int>[1, 2]);
      final overview = layout.module(ExploreModuleId.overview);
      expect(overview.multi(ExploreOptions.overviewMetrics), <ExploreMetric>[
        ExploreMetric.words,
        ExploreMetric.entries,
      ]);
      expect(overview.count(ExploreOptions.overviewColumns), 0);
    });

    test('options equal to the default are not stored', () {
      final config = ExploreLayout.defaults
          .module(ExploreModuleId.tags)
          .withOption(ExploreOptions.tagsCount, 10);
      expect(config.options, <String, Object>{'count': 10});
      final back = config.withOption(ExploreOptions.tagsCount, 20);
      expect(back.options, isEmpty);
      expect(back.isInitial, isTrue);
      expect(config.withOption(ExploreOptions.tagsCount, 7), config);
    });

    test('feature-bound modules follow the feature switches', () {
      const off = AppFeatures(
        notebooks: false,
        anniversaries: true,
        timeCapsules: false,
      );
      expect(
        ExploreModuleSpec.of(ExploreModuleId.notebooks).isAvailable(off),
        isFalse,
      );
      expect(
        ExploreModuleSpec.of(ExploreModuleId.capsules).isAvailable(off),
        isFalse,
      );
      expect(
        ExploreModuleSpec.of(ExploreModuleId.anniversaries).isAvailable(off),
        isTrue,
      );
      expect(
        ExploreModuleSpec.of(
          ExploreModuleId.anniversaries,
        ).isAvailable(off.copyWith(calendar: false)),
        isFalse,
      );
      // 留言默认关闭：默认开关下留言卡片不可用，打开后可用。
      final comments = ExploreModuleSpec.of(ExploreModuleId.comments);
      expect(comments.isAvailable(AppFeatures.defaults), isFalse);
      expect(comments.isAvailable(off.copyWith(comments: true)), isTrue);
      // AI 默认关闭：AI 洞察卡片同理。
      final ai = ExploreModuleSpec.of(ExploreModuleId.aiInsight);
      expect(ai.isAvailable(AppFeatures.defaults), isFalse);
      expect(ai.isAvailable(off.copyWith(ai: true)), isTrue);
      final achievements = ExploreModuleSpec.of(ExploreModuleId.achievements);
      expect(achievements.isAvailable(off.copyWith(todos: false)), isFalse);
      expect(achievements.isAvailable(off.copyWith(todos: true)), isTrue);
    });

    test('layouts saved before the comments card append it, shown', () {
      final layout = ExploreLayout.fromJson(<String, Object>{
        'm': <Object>[
          <String, Object>{'id': 'greeting', 'on': true},
          <String, Object>{'id': 'drafts', 'on': true},
        ],
      });
      // 留言之后又登记了 AI 洞察与成就：都按登记顺序补在末尾。
      expect(
        layout.modules.reversed.take(3).map((m) => m.id).toList(),
        <ExploreModuleId>[
          ExploreModuleId.achievements,
          ExploreModuleId.aiInsight,
          ExploreModuleId.comments,
        ],
      );
      expect(layout.module(ExploreModuleId.achievements).visible, isTrue);
      final last = layout.module(ExploreModuleId.comments);
      expect(last.visible, isTrue);
      expect(last.count(ExploreOptions.commentsCount), 3);
      expect(
        last.withOption(ExploreOptions.commentsCount, 8).toJson(),
        <String, Object>{
          'id': 'comments',
          'on': true,
          'o': <String, Object>{'count': 8},
        },
      );
    });
  });

  group('ExplorePreset', () {
    test('presets are valid, distinct and keep the appearance', () {
      const look = ExploreAppearance(radius: 12);
      final current = ExploreLayout.defaults.copyWith(appearance: look);
      final seen = <String>{};
      for (final preset in ExplorePreset.values) {
        final applied = preset.applyTo(current);
        expect(applied.appearance, look);
        expect(
          applied.modules.map((config) => config.id).toSet(),
          ExploreModuleId.values.toSet(),
        );
        expect(ExplorePreset.matching(applied), preset);
        expect(seen.add(jsonEncode(applied.toJson())), isTrue);
      }
      expect(
        ExplorePreset.matching(ExploreLayout.defaults),
        ExplorePreset.balanced,
      );
    });
  });

  group('ExploreSettings', () {
    test('defaults encode to null and saved layouts round trip', () async {
      expect(ExploreSettings.defaults.encode(), isNull);
      final settings = ExploreSettings.defaults
          .addSaved(
            'Mine',
            ExplorePreset.dataLover.applyTo(ExploreLayout.defaults),
          )
          .withBehavior(const ExploreBehavior(period: ExplorePeriod.week));
      final decoded = ExploreSettings.decode(settings.encode());
      expect(decoded, settings);
      expect(decoded.saved.single.name, 'Mine');
      expect(ExploreSettings.decode('{oops'), ExploreSettings.defaults);
      expect(ExploreSettings.decode('[]'), ExploreSettings.defaults);
    });

    test('layout codes round trip and reject other schemes', () {
      final layout = ExplorePreset.memories.applyTo(ExploreLayout.defaults);
      final code = ExploreLayoutCode.format.encode(layout, name: 'Memories');
      expect(code, startsWith('jotsy-explore:v1:'));
      final result = ExploreLayoutCode.format.decode('see $code !');
      expect(result.status, StyleCodeStatus.ok);
      expect(result.style, layout);
      expect(result.name, 'Memories');
      expect(
        ExploreLayoutCode.format.decode('jotsy-bars:v1:e30').status,
        StyleCodeStatus.invalid,
      );
    });
  });

  group('explorePeriodRange', () {
    final now = DateTime(2026, 10, 28, 15); // 周三

    test('weeks follow the first weekday', () {
      expect(
        explorePeriodRange(
          ExplorePeriod.week,
          now,
          firstWeekday: DateTime.monday,
        ),
        ExploreDateRange(DateTime(2026, 10, 26), DateTime(2026, 11, 2)),
      );
      expect(
        explorePeriodRange(
          ExplorePeriod.week,
          now,
          firstWeekday: DateTime.sunday,
        ),
        ExploreDateRange(DateTime(2026, 10, 25), DateTime(2026, 11, 1)),
      );
    });

    test('months, years and previous ranges', () {
      final month = explorePeriodRange(
        ExplorePeriod.month,
        now,
        firstWeekday: DateTime.monday,
      )!;
      expect(month, ExploreDateRange(DateTime(2026, 10), DateTime(2026, 11)));
      expect(
        explorePreviousRange(ExplorePeriod.month, month),
        ExploreDateRange(DateTime(2026, 9), DateTime(2026, 10)),
      );
      final year = explorePeriodRange(
        ExplorePeriod.year,
        now,
        firstWeekday: DateTime.monday,
      )!;
      expect(year, ExploreDateRange(DateTime(2026), DateTime(2027)));
      expect(
        explorePreviousRange(ExplorePeriod.year, year).start,
        DateTime(2025),
      );
      expect(
        explorePeriodRange(ExplorePeriod.all, now, firstWeekday: 1),
        isNull,
      );
      expect(month.contains(DateTime(2026, 10, 31, 23, 59)), isTrue);
      expect(month.contains(DateTime(2026, 11)), isFalse);
    });

    test(
      'custom date ranges normalize endpoints, count days and parse safely',
      () {
        final single = ExploreDateRange.inclusive(
          DateTime(2026, 10, 15, 22, 30),
          DateTime(2026, 10, 15, 8, 0),
        );
        expect(
          single,
          ExploreDateRange(DateTime(2026, 10, 15), DateTime(2026, 10, 16)),
        );
        expect(single.lastDay, DateTime(2026, 10, 15));
        expect(single.dayCount, 1);

        // 起止倒置时自动交换。
        final swapped = ExploreDateRange.inclusive(
          DateTime(2026, 10, 20),
          DateTime(2026, 10, 10),
        );
        expect(swapped.start, DateTime(2026, 10, 10));
        expect(swapped.lastDay, DateTime(2026, 10, 20));
        expect(swapped.dayCount, 11);

        expect(
          explorePeriodRange(
            ExplorePeriod.custom,
            now,
            firstWeekday: DateTime.monday,
            customRange: swapped,
          ),
          swapped,
        );
        expect(
          explorePeriodRange(
            ExplorePeriod.custom,
            now,
            firstWeekday: DateTime.monday,
          ),
          isNull,
        );
        expect(
          explorePreviousRange(ExplorePeriod.custom, swapped),
          ExploreDateRange(DateTime(2026, 9, 29), DateTime(2026, 10, 10)),
        );

        // 合法与非法 ISO 日期解析。
        expect(
          ExploreDateRange.tryParseInclusive('2026-03-15', '2026-03-01'),
          ExploreDateRange.inclusive(
            DateTime(2026, 3, 1),
            DateTime(2026, 3, 15),
          ),
        );
        expect(
          ExploreDateRange.tryParseInclusive('2026-02-30', '2026-03-01'),
          isNull,
        );
        expect(
          ExploreDateRange.tryParseInclusive('2026-3-1', '2026-03-15'),
          isNull,
        );
        expect(
          ExploreDateRange.tryParseInclusive('1899-12-31', '2026-03-01'),
          isNull,
        );
        expect(
          ExploreDateRange.tryParseInclusive('2026-03-01', '2101-01-01'),
          isNull,
        );
        expect(ExploreDateRange.tryParseInclusive(123, '2026-03-01'), isNull);
      },
    );

    test(
      'ExploreBehavior persists custom range and recovers from malformed JSON',
      () {
        final range = ExploreDateRange.inclusive(
          DateTime(2026, 1, 5),
          DateTime(2026, 2, 10),
        );
        final settings = ExploreSettings.defaults.withBehavior(
          ExploreBehavior.defaults.withCustomRange(range),
        );
        final raw = settings.encode();
        expect(raw, isNotNull);
        expect(raw, contains('"period":"custom"'));
        expect(raw, contains('"customStart":"2026-01-05"'));
        expect(raw, contains('"customEnd":"2026-02-10"'));
        expect(ExploreSettings.decode(raw), settings);

        // 切回默认“全部”时清空自定义范围，整个设置回到默认并删键（编码为 null）。
        final backToAll = settings.withBehavior(
          settings.behavior.withPeriod(ExplorePeriod.all),
        );
        expect(backToAll.behavior.customRange, isNull);
        expect(backToAll.encode(), isNull);

        // 缺失或非法自定义日期时退回默认“全部”。
        expect(
          ExploreBehavior.fromJson(<String, Object>{'period': 'custom'}),
          ExploreBehavior.defaults,
        );
        expect(
          ExploreBehavior.fromJson(<String, Object>{
            'period': 'custom',
            'customStart': '2026-02-30',
            'customEnd': '2026-03-01',
          }),
          ExploreBehavior.defaults,
        );
        // 非 custom 忽略残留的自定义字段。
        expect(
          ExploreBehavior.fromJson(<String, Object>{
            'period': 'month',
            'customStart': '2026-01-01',
            'customEnd': '2026-01-31',
          }),
          const ExploreBehavior(period: ExplorePeriod.month),
        );
      },
    );

    test('exploreInitialDateRange picks sensible defaults for each period', () {
      final existing = ExploreDateRange.inclusive(
        DateTime(2025, 5, 1),
        DateTime(2025, 5, 10),
      );
      expect(
        exploreInitialDateRange(
          period: ExplorePeriod.custom,
          customRange: existing,
          today: now,
          firstWeekday: DateTime.monday,
        ),
        DateTimeRange(start: DateTime(2025, 5, 1), end: DateTime(2025, 5, 10)),
      );
      expect(
        exploreInitialDateRange(
          period: ExplorePeriod.week,
          customRange: null,
          today: now,
          firstWeekday: DateTime.monday,
        ),
        DateTimeRange(
          start: DateTime(2026, 10, 26),
          end: DateTime(2026, 10, 28),
        ),
      );
      expect(
        exploreInitialDateRange(
          period: ExplorePeriod.all,
          customRange: null,
          today: now,
          firstWeekday: DateTime.monday,
        ),
        DateTimeRange(
          start: DateTime(2026, 10, 1),
          end: DateTime(2026, 10, 28),
        ),
      );
    });
  });
}
