import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/l10n/app_localizations_gen_en.dart';
import 'package:node_diary/ui/explore/models/explore_module_id.dart';
import 'package:node_diary/ui/explore/models/explore_period.dart';
import 'package:node_diary/ui/explore/models/explore_settings.dart';
import 'package:node_diary/ui/explore/pages/explore_page.dart';
import 'package:node_diary/ui/explore/sections/explore_greeting_card.dart';
import 'package:node_diary/ui/explore/sections/explore_linked_cards.dart';
import 'package:node_diary/ui/explore/sections/explore_overview_card.dart';
import 'package:node_diary/ui/explore/sections/explore_period_bar.dart';
import 'package:node_diary/ui/explore/viewmodels/explore_labels.dart';
import 'package:node_diary/ui/explore/widgets/explore_date_range_dialog.dart';
import 'package:node_diary/ui/settings/pages/explore_layout_page.dart';

import '../../../support/explore_page_harness.dart';

void main() {
  final l10n = AppLocalizationsEn();
  final now = DateTime(2026, 10, 28, 15);
  Widget page() => Scaffold(body: ExplorePage(now: now));

  ExploreDiaryOverview diary(String id, DateTime created, String text) =>
      ExploreDiaryOverview(
        diaryId: id,
        title: id,
        contentText: text,
        metadata: '{}',
        createdAt: created,
        updatedAt: created,
        tags: const <Tag>[],
      );

  testWidgets('feature switches decide which linked cards appear', (
    tester,
  ) async {
    const layout =
        '{"v":1,"current":{"m":[{"id":"notebooks","on":true},'
        '{"id":"anniversaries","on":true},{"id":"capsules","on":true}]}}';
    await pumpExploreHarness(
      tester,
      page(),
      prefs: <String, Object>{
        'app.settings.explore_layout': layout,
        'app.settings.app_features':
            '{"anniversaries":true,"timeCapsules":false,"notebooks":true}',
      },
    );
    expect(find.byType(ExploreAnniversariesCard), findsOneWidget);
    expect(find.byType(ExploreNotebooksCard), findsOneWidget);
    expect(find.byType(ExploreCapsulesCard), findsNothing);

    await pumpExploreHarness(
      tester,
      page(),
      prefs: <String, Object>{
        'app.settings.explore_layout': layout,
        'app.settings.app_features':
            '{"anniversaries":false,"timeCapsules":true,"notebooks":false}',
      },
    );
    expect(find.byType(ExploreAnniversariesCard), findsNothing);
    expect(find.byType(ExploreNotebooksCard), findsNothing);
    expect(find.byType(ExploreCapsulesCard), findsOneWidget);
  });

  testWidgets('drafts card shows only while there are drafts', (tester) async {
    await pumpExploreHarness(tester, page(), draftCount: 0);
    expect(find.byType(ExploreDraftsCard), findsNothing);
    await pumpExploreHarness(tester, page(), draftCount: 2);
    expect(find.byType(ExploreDraftsCard), findsOneWidget);
    expect(find.text(l10n.exploreDraftsCount(0)), findsOneWidget);
  });

  testWidgets('long press hides a card and undo brings it back', (
    tester,
  ) async {
    final settings = await pumpExploreHarness(tester, page());
    expect(find.byType(ExploreGreetingCard), findsOneWidget);

    await tester.longPress(find.byType(ExploreGreetingCard));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10n.exploreModuleMenuHide));
    await tester.pumpAndSettle();
    expect(find.byType(ExploreGreetingCard), findsNothing);
    expect(
      ExploreSettings.decode(
        settings.exploreLayoutRaw,
      ).current.module(ExploreModuleId.greeting).visible,
      isFalse,
    );

    await tester.tap(find.text(l10n.commonUndo));
    await tester.pumpAndSettle();
    expect(find.byType(ExploreGreetingCard), findsOneWidget);
  });

  testWidgets('the range bar switches the dashboard and is remembered', (
    tester,
  ) async {
    final settings = await pumpExploreHarness(
      tester,
      page(),
      diaries: <ExploreDiaryOverview>[
        diary('a', DateTime(2026, 10, 27, 9), 'one two'),
        diary('b', DateTime(2026, 9, 1, 9), 'three'),
      ],
    );
    final overview = find.byType(ExploreOverviewCard);
    expect(
      find.descendant(of: overview, matching: find.text(l10n.explorePeriodAll)),
      findsOneWidget,
    );

    await tester.tap(
      find.descendant(
        of: find.byType(ExplorePeriodBar),
        matching: find.text(l10n.explorePeriodMonth),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: overview,
        matching: find.text(l10n.explorePeriodMonth),
      ),
      findsOneWidget,
    );
    expect(
      ExploreSettings.decode(settings.exploreLayoutRaw).behavior.period,
      ExplorePeriod.month,
    );
  });

  testWidgets('hiding every card shows a hint that opens the customizer', (
    tester,
  ) async {
    await pumpExploreHarness(
      tester,
      page(),
      prefs: <String, Object>{
        'app.settings.explore_layout':
            '{"v":1,"current":{"bar":false,"m":['
            '${ExploreModuleId.values.map((id) => '{"id":"${id.name}","on":false}').join(',')}'
            ']}}',
      },
    );
    expect(find.text(l10n.exploreNoModules), findsOneWidget);
    expect(find.byType(ExplorePeriodBar), findsNothing);
    await tester.tap(find.text(l10n.exploreCustomize).last);
    await tester.pumpAndSettle();
    expect(find.byType(ExploreLayoutPage), findsOneWidget);
  });

  testWidgets(
    'custom date range button picks, edits, cancels and clears a custom range',
    (tester) async {
      final settings = await pumpExploreHarness(
        tester,
        page(),
        size: const Size(400, 900),
        diaries: <ExploreDiaryOverview>[
          diary('early', DateTime(2026, 10, 5, 9), 'one'),
          diary('mid', DateTime(2026, 10, 15, 9), 'two words here'),
          diary('late', DateTime(2026, 10, 27, 9), 'three'),
        ],
      );
      final overview = find.byType(ExploreOverviewCard);
      final customButton = find.byKey(
        const ValueKey<String>('explore_period_custom_button'),
      );
      expect(customButton, findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('explore_period_custom_banner')),
        findsNothing,
      );

      // 1. 打开后取消：保留原范围“全部”且不写入设置。
      await tester.tap(customButton);
      await tester.pumpAndSettle();
      expect(find.byType(ExploreDateRangeDialog), findsOneWidget);
      await tester.tap(
        find.byKey(const ValueKey<String>('explore_date_range_cancel')),
      );
      await tester.pumpAndSettle();
      expect(find.byType(ExploreDateRangeDialog), findsNothing);
      expect(settings.exploreLayoutRaw, isNull);
      expect(
        find.descendant(
          of: overview,
          matching: find.text(l10n.explorePeriodAll),
        ),
        findsOneWidget,
      );

      // 2. 选择 10 月 10 日 – 10 月 20 日并保存：看板过滤为 1 篇并持久化。
      await tester.tap(customButton);
      await tester.pumpAndSettle();
      final picker = find.byType(ExploreDateRangeDialog);
      await tester.tap(
        find.descendant(of: picker, matching: find.text('10')).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(of: picker, matching: find.text('20')).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('explore_date_range_confirm')),
      );
      await tester.pumpAndSettle();

      final expectedRange = ExploreDateRange.inclusive(
        DateTime(2026, 10, 10),
        DateTime(2026, 10, 20),
      );
      final decoded = ExploreSettings.decode(settings.exploreLayoutRaw);
      expect(decoded.behavior.period, ExplorePeriod.custom);
      expect(decoded.behavior.customRange, expectedRange);
      expect(
        find.byKey(const ValueKey<String>('explore_period_custom_banner')),
        findsOneWidget,
      );
      expect(
        find.text(
          ExploreLabels.customRangeSummary(l10n, expectedRange, now: now),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: overview,
          matching: find.text(
            ExploreLabels.customRange(l10n, expectedRange, now: now),
          ),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: overview, matching: find.text('1')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: overview, matching: find.text('3')),
        findsOneWidget,
      );

      // 3. 点按摘要条改为单天（10 月 15 日）：文案只写单天且含 1 day。
      await tester.tap(
        find.byKey(const ValueKey<String>('explore_period_custom_banner')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(of: picker, matching: find.text('15')).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(of: picker, matching: find.text('15')).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('explore_date_range_confirm')),
      );
      await tester.pumpAndSettle();

      final singleDay = ExploreDateRange.inclusive(
        DateTime(2026, 10, 15),
        DateTime(2026, 10, 15),
      );
      expect(
        ExploreSettings.decode(settings.exploreLayoutRaw).behavior.customRange,
        singleDay,
      );
      expect(
        find.text(ExploreLabels.customRangeSummary(l10n, singleDay, now: now)),
        findsOneWidget,
      );

      // 4. 点按清除按钮回到“全部”，设置恢复默认并删键。
      await tester.tap(
        find.byKey(const ValueKey<String>('explore_period_custom_clear')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('explore_period_custom_banner')),
        findsNothing,
      );
      expect(
        find.descendant(
          of: overview,
          matching: find.text(l10n.explorePeriodAll),
        ),
        findsOneWidget,
      );
      expect(settings.exploreLayoutRaw, isNull);
    },
  );

  testWidgets(
    'manual input mode auto-splits year/month and validates invalid ranges',
    (tester) async {
      final settings = await pumpExploreHarness(
        tester,
        page(),
        size: const Size(400, 900),
        locale: const Locale('zh'),
        diaries: <ExploreDiaryOverview>[
          diary('in', DateTime(2026, 3, 15, 9), 'hello'),
          diary('out', DateTime(2026, 10, 15, 9), 'world'),
        ],
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('explore_period_custom_button')),
      );
      await tester.pumpAndSettle();

      // 切到手动输入模式。
      await tester.tap(
        find.byKey(const ValueKey<String>('explore_date_range_mode_toggle')),
      );
      await tester.pumpAndSettle();
      final startField = find.byKey(
        const ValueKey<String>('explore_date_range_start_field'),
      );
      final endField = find.byKey(
        const ValueKey<String>('explore_date_range_end_field'),
      );
      expect(startField, findsOneWidget);
      expect(endField, findsOneWidget);

      // 清空开始日期，输入 2026 后自动补 '/' 并继续输入月份。
      await tester.tap(
        find.byKey(const ValueKey<String>('explore_date_range_start_clear')),
      );
      await tester.pumpAndSettle();
      await tester.enterText(startField, '2026');
      await tester.pump();
      expect(tester.widget<TextField>(startField).controller?.text, '2026/');
      await tester.enterText(startField, '2026/03');
      await tester.pump();
      expect(tester.widget<TextField>(startField).controller?.text, '2026/03/');

      // 输入非法日期 2026/02/30，点确定被拦截并保持对话框打开。
      await tester.enterText(startField, '20260230');
      await tester.pump();
      expect(
        tester.widget<TextField>(startField).controller?.text,
        '2026/02/30',
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('explore_date_range_confirm')),
      );
      await tester.pumpAndSettle();
      expect(find.byType(ExploreDateRangeDialog), findsOneWidget);
      expect(settings.exploreLayoutRaw, isNull);

      // 输入倒置起止日期，同样被拦截。
      await tester.enterText(startField, '20260401');
      await tester.enterText(endField, '20260301');
      await tester.pump();
      await tester.tap(
        find.byKey(const ValueKey<String>('explore_date_range_confirm')),
      );
      await tester.pumpAndSettle();
      expect(find.byType(ExploreDateRangeDialog), findsOneWidget);

      // 输入合法起止日期 2026/03/01 – 2026/03/31 并确认。
      await tester.enterText(startField, '20260301');
      await tester.enterText(endField, '20260331');
      await tester.pump();
      expect(
        tester.widget<TextField>(startField).controller?.text,
        '2026/03/01',
      );
      expect(tester.widget<TextField>(endField).controller?.text, '2026/03/31');
      await tester.tap(
        find.byKey(const ValueKey<String>('explore_date_range_confirm')),
      );
      await tester.pumpAndSettle();

      expect(find.byType(ExploreDateRangeDialog), findsNothing);
      final decoded = ExploreSettings.decode(settings.exploreLayoutRaw);
      expect(decoded.behavior.period, ExplorePeriod.custom);
      expect(
        decoded.behavior.customRange,
        ExploreDateRange.inclusive(DateTime(2026, 3, 1), DateTime(2026, 3, 31)),
      );
    },
  );

  for (final brightness in Brightness.values) {
    testWidgets(
      'cross-year custom range fits cleanly on a narrow 360dp screen (${brightness.name})',
      (tester) async {
        final range = ExploreDateRange.inclusive(
          DateTime(2025, 12, 1),
          DateTime(2026, 1, 15),
        );
        await pumpExploreHarness(
          tester,
          page(),
          size: const Size(360, 900),
          brightness: brightness,
          prefs: <String, Object>{
            'app.settings.explore_layout': ExploreSettings.defaults
                .withBehavior(ExploreBehavior.defaults.withCustomRange(range))
                .encode()!,
          },
          diaries: <ExploreDiaryOverview>[
            diary('in', DateTime(2025, 12, 20, 9), 'hello'),
            diary('out', DateTime(2026, 5, 1, 9), 'world'),
          ],
        );
        expect(tester.takeException(), isNull);
        expect(
          find.text(ExploreLabels.customRangeSummary(l10n, range, now: now)),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byType(ExploreOverviewCard),
            matching: find.text(
              ExploreLabels.customRange(l10n, range, now: now),
            ),
          ),
          findsOneWidget,
        );
      },
    );
  }
}
