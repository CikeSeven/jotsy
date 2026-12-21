import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/services/app_service.dart';
import 'package:node_diary/core/services/app_update_service.dart';
import 'package:node_diary/core/services/ios_liquid_glass_platform.dart';
import 'package:node_diary/core/services/settings_service.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/settings/models/settings_search_engine.dart';
import 'package:node_diary/ui/settings/models/settings_search_entry.dart';
import 'package:node_diary/ui/settings/models/settings_spotlight_ids.dart';
import 'package:node_diary/ui/settings/pages/app_update_page.dart';
import 'package:node_diary/ui/settings/pages/appearance_page.dart';
import 'package:node_diary/ui/settings/pages/settings_search_page.dart';
import 'package:node_diary/ui/settings/providers/settings_search_provider.dart';
import 'package:node_diary/ui/settings/widgets/settings_spotlight.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/expressive_test_theme.dart';
import '../../support/fake_app_update_service.dart';

void main() {
  final zh = lookupAppLocalizations(const Locale('zh'));
  final nativeResult = find.byKey(
    const ValueKey('settings_search_result_appearance_ios_liquid_glass'),
  );
  const apple = TargetPlatformVariant({
    TargetPlatform.iOS,
    TargetPlatform.macOS,
  });
  tearDown(IosLiquidGlassPlatform.debugReset);

  Future<SettingsService> pumpSearch(
    WidgetTester tester,
    String query,
    Brightness brightness,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(400, 860);
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final settings = await SettingsService.create();
    await settings.setIosLiquidGlassEnabled(false);
    final service = FakeAppUpdateService()
      ..outcome = AppUpdateCheckOutcome(fakeRelease(), AppUpdateSource.direct);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsServiceProvider.overrideWith((ref) async => settings),
          appUpdateServiceProvider.overrideWithValue(service),
        ],
        child: MaterialApp(
          theme: expressiveTestTheme(brightness),
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: SettingsSearchPage(initialQuery: query),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return settings;
  }

  for (final brightness in Brightness.values) {
    testWidgets(
      'late iOS support reveals the disabled switch and spotlights it in $brightness',
      (tester) async {
        final reply = Completer<bool>();
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          const MethodChannel('com.jotsy.diary/ios_liquid_glass'),
          (call) async => call.method == 'isAvailable' ? reply.future : null,
        );
        final startup = IosLiquidGlassPlatform.initialize();
        await tester.pump(const Duration(milliseconds: 201));
        await startup;
        final settings = await pumpSearch(
          tester,
          zh.settingsIosLiquidGlass,
          brightness,
        );
        expect(nativeResult, findsNothing);
        reply.complete(true);
        await tester.pumpAndSettle();
        expect(nativeResult, findsOneWidget);
        await tester.tap(nativeResult);
        await tester.pumpAndSettle();
        expect(find.byType(AppearancePage), findsOneWidget);
        final scope = tester.widget<SettingsSpotlightScope>(
          find.byType(SettingsSpotlightScope),
        );
        expect(scope.targetId, SettingsSpotlightIds.appearanceIosLiquidGlass);
        final toggle = find.widgetWithText(
          SwitchListTile,
          zh.settingsIosLiquidGlass,
        );
        final target = find.ancestor(
          of: toggle,
          matching: find.byType(SettingsSpotlightTarget),
        );
        expect(
          tester.widget<SettingsSpotlightTarget>(target).id,
          scope.targetId,
        );
        expect(tester.widget<SwitchListTile>(toggle).value, isFalse);
        await tester.tap(toggle);
        await tester.pumpAndSettle();
        expect(settings.iosLiquidGlassEnabledNotifier.value, isTrue);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.iOS),
    );

    testWidgets('Apple search opens manual update checks in $brightness', (
      tester,
    ) async {
      await pumpSearch(tester, zh.appUpdateAutoCheck, brightness);
      final update = find.byKey(
        const ValueKey('settings_search_result_app_update'),
      );
      expect(update, findsNothing);
      await tester.enterText(find.byType(TextField), zh.appUpdateSource);
      await tester.pumpAndSettle();
      expect(update, findsNothing);
      await tester.enterText(find.byType(TextField), zh.appUpdateActionCheck);
      await tester.pumpAndSettle();
      await tester.tap(update);
      await tester.pumpAndSettle();
      expect(find.byType(AppUpdatePage), findsOneWidget);
      expect(find.text(zh.appUpdateActionCheck), findsOneWidget);
      expect(find.text(zh.appUpdateAutoCheck), findsNothing);
      expect(find.text(zh.appUpdateSource), findsNothing);
    }, variant: apple);
  }

  testWidgets('unsupported iOS keeps only the ordinary glass material', (
    tester,
  ) async {
    IosLiquidGlassPlatform.debugAvailableOverride = false;
    await pumpSearch(tester, zh.appSurfaceTabGlass, Brightness.light);
    expect(nativeResult, findsNothing);
    expect(
      find.byKey(
        const ValueKey('settings_search_result_appearance_surface_glass'),
      ),
      findsOneWidget,
    );
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets(
    'localized catalog separates native glass, material and package features',
    (tester) async {
      IosLiquidGlassPlatform.debugAvailableOverride = true;
      await pumpSearch(tester, zh.appUpdateTitle, Brightness.light);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(SettingsSearchPage)),
        listen: false,
      );
      final platform = debugDefaultTargetPlatformOverride;
      final packages =
          platform != TargetPlatform.iOS && platform != TargetPlatform.macOS;
      for (final locale in AppLocalizations.supportedLocales) {
        final l10n = lookupAppLocalizations(locale);
        final entries = container.read(settingsSearchCatalogProvider(l10n));
        Iterable<SettingsSearchEntry> matches(String query) =>
            SettingsSearchEngine.search(
              entries: entries,
              query: query,
            ).map((match) => match.entry);
        final native = matches(l10n.settingsIosLiquidGlass);
        if (platform == TargetPlatform.iOS) {
          expect(native.first.title, l10n.settingsIosLiquidGlass);
          expect(
            native.first.destination.kind,
            SettingsSearchDestinationKind.appearance,
          );
          expect(
            native.first.destination.spotlightId,
            SettingsSpotlightIds.appearanceIosLiquidGlass,
          );
        } else {
          expect(native, isEmpty);
        }
        final material = matches(l10n.appSurfaceTabGlass).first.destination;
        expect(material.kind, SettingsSearchDestinationKind.appSurface);
        expect(material.initialTabIndex, 1);
        for (final query in [
          l10n.appUpdateActionCheck,
          l10n.aboutCheckUpdate,
        ]) {
          expect(
            matches(query).first.destination.kind,
            SettingsSearchDestinationKind.appUpdate,
          );
        }
        for (final query in [l10n.appUpdateAutoCheck, l10n.appUpdateSource]) {
          expect(
            matches(query).any((entry) => entry.id == 'app_update'),
            packages,
            reason: '$locale: $query',
          );
        }
      }
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.iOS,
      TargetPlatform.macOS,
      TargetPlatform.android,
      TargetPlatform.linux,
      TargetPlatform.windows,
    }),
  );
}
