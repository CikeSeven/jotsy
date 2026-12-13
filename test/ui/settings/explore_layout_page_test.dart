import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/services/app_service.dart';
import 'package:node_diary/core/services/settings_service.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/l10n/app_localizations_gen_en.dart';
import 'package:node_diary/ui/app_surface/services/app_background_image_cache.dart';
import 'package:node_diary/ui/explore/models/explore_module_id.dart';
import 'package:node_diary/ui/explore/models/explore_period.dart';
import 'package:node_diary/ui/explore/models/explore_settings.dart';
import 'package:node_diary/ui/explore/sections/explore_content_view.dart';
import 'package:node_diary/ui/explore/widgets/explore_date_range_dialog.dart';
import 'package:node_diary/ui/settings/pages/appearance_page.dart';
import 'package:node_diary/ui/settings/pages/explore_layout_page.dart';
import 'package:node_diary/ui/settings/sections/explore_layout/explore_layout_cards_tab.dart';
import 'package:node_diary/ui/settings/sections/explore_layout/explore_layout_range_tab.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/explore_page_harness.dart';
import '../../support/expressive_test_theme.dart';

void main() {
  final l10n = AppLocalizationsEn();

  testWidgets('focusing a card opens the cards tab with its options', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final service = await SettingsService.create();
    final settings = await pumpExploreHarness(
      tester,
      ExploreLayoutPage(
        settingsService: service,
        focus: ExploreModuleId.heatmap,
      ),
      size: const Size(1200, 1600),
    );
    expect(settings, isNotNull);
    // 预览是真实卡片。
    expect(find.byType(ExploreContentView), findsOneWidget);
    // 停在“卡片”页，热力图的选项已展开（并滚到可见处）。
    expect(find.text(l10n.exploreLayoutSpan), findsOneWidget);
    expect(find.text(l10n.exploreOptBasis), findsOneWidget);

    await tester.tap(
      find.descendant(
        of: find.byType(ExploreLayoutCardsTab),
        matching: find.text(l10n.exploreValWords),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      ExploreSettings.decode(
        service.exploreLayoutRaw,
      ).current.module(ExploreModuleId.heatmap).options['basis'],
      'words',
    );
  });

  for (final explore in <bool>[true, false]) {
    testWidgets('appearance settings list the explore entry only when the '
        'explore tab is on ($explore)', (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'app.settings.app_features': '{"explore":$explore}',
      });
      final settings = await SettingsService.create();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsServiceProvider.overrideWith((ref) async => settings),
            appBackgroundImageCacheProvider.overrideWith(
              (ref) => AppBackgroundImageCache(loader: (_) async => null),
            ),
          ],
          child: MaterialApp(
            theme: expressiveTestTheme(Brightness.light),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const AppearancePage(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text(l10n.settingsExploreLayout),
        explore ? findsOneWidget : findsNothing,
      );
    });
  }

  testWidgets('range tab lets users pick and clear a custom date range', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final service = await SettingsService.create();
    await pumpExploreHarness(
      tester,
      ExploreLayoutPage(settingsService: service),
      size: const Size(1200, 1200),
    );
    await tester.tap(find.text(l10n.exploreLayoutTabRange));
    await tester.pumpAndSettle();
    final rangeTab = find.byType(ExploreLayoutRangeTab);
    expect(rangeTab, findsOneWidget);

    // 点按“范围”标签页里的自定义日期按钮并直接保存默认预选区间。
    await tester.tap(
      find.descendant(
        of: rangeTab,
        matching: find.byKey(
          const ValueKey<String>('explore_period_custom_button'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(ExploreDateRangeDialog), findsOneWidget);
    await tester.tap(
      find.byKey(const ValueKey<String>('explore_date_range_confirm')),
    );
    await tester.pumpAndSettle();

    final decoded = ExploreSettings.decode(service.exploreLayoutRaw);
    expect(decoded.behavior.period, ExplorePeriod.custom);
    expect(decoded.behavior.customRange, isNotNull);
    expect(
      find.descendant(
        of: rangeTab,
        matching: find.byKey(
          const ValueKey<String>('explore_period_custom_banner'),
        ),
      ),
      findsOneWidget,
    );

    // 清除后恢复默认“全部”。
    await tester.tap(
      find.descendant(
        of: rangeTab,
        matching: find.byKey(
          const ValueKey<String>('explore_period_custom_clear'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(service.exploreLayoutRaw, isNull);
  });
}
