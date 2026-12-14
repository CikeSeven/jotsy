import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/services/ios_liquid_glass_platform.dart';
import 'package:node_diary/core/services/settings_service.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/home/models/home_bar_style/home_bar_behavior.dart';
import 'package:node_diary/ui/home/models/home_bar_style/home_bar_settings.dart';
import 'package:node_diary/ui/home/models/home_bar_style/home_bar_style.dart';
import 'package:node_diary/ui/home/widgets/home_bar/home_floating_bar.dart';
import 'package:node_diary/ui/settings/pages/appearance_page.dart';
import 'package:node_diary/ui/settings/sections/settings_ios_liquid_glass_tile.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/home_bar_style_page_harness.dart';

void main() {
  tearDown(IosLiquidGlassPlatform.debugReset);

  for (final supported in [true, false]) {
    testWidgets(
      'appearance reacts to a late channel registration but not an unsupported SDK ($supported)',
      (tester) async {
        const channel = MethodChannel('com.jotsy.diary/ios_liquid_glass');
        var calls = 0;
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          channel,
          (call) async {
            if (++calls == 1 && supported) throw MissingPluginException();
            return supported;
          },
        );
        SharedPreferences.setMockInitialValues({});
        final settings = await SettingsService.create();
        final startup = IosLiquidGlassPlatform.initialize();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 201));
        await startup;
        await tester.pumpWidget(
          homeBarStyleApp(settings, const AppearancePage()),
        );
        await tester.pump();
        expect(find.byType(SettingsIosLiquidGlassTile), findsNothing);
        await tester.pump(const Duration(seconds: 1));
        await tester.pumpAndSettle();
        expect(calls, supported ? 2 : 1);
        expect(
          find.byType(SettingsIosLiquidGlassTile),
          supported ? findsOneWidget : findsNothing,
        );
      },
      variant: TargetPlatformVariant.only(TargetPlatform.iOS),
    );
  }

  for (final platform in TargetPlatform.values) {
    testWidgets('unsupported devices omit the Liquid Glass preference', (
      tester,
    ) async {
      IosLiquidGlassPlatform.debugAvailableOverride =
          platform != TargetPlatform.iOS;
      SharedPreferences.setMockInitialValues({});
      final settings = await SettingsService.create();
      await tester.pumpWidget(
        homeBarStyleApp(settings, const AppearancePage()),
      );
      await tester.pumpAndSettle();
      expect(find.byType(SettingsIosLiquidGlassTile), findsNothing);
    }, variant: TargetPlatformVariant.only(platform));
  }

  for (final brightness in Brightness.values) {
    testWidgets(
      'the appearance switch and bar editor share the preference in $brightness',
      (tester) async {
        IosLiquidGlassPlatform.debugAvailableOverride = true;
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(400, 990);
        addTearDown(tester.view.reset);
        const custom = HomeBarStyle(
          roundness: 0.45,
          itemWidth: 80,
          itemIconSize: 24,
          itemLabelSize: 13,
        );
        final initial = const HomeBarSettings(
          current: custom,
          behavior: HomeBarBehavior(indicatorFollowsSwipe: true),
        ).addSaved('My bar', custom);
        SharedPreferences.setMockInitialValues({
          'app.settings.home_bar_style': initial.encode()!,
        });
        final settings = await SettingsService.create();
        await tester.pumpWidget(
          homeBarStyleApp(
            settings,
            const AppearancePage(),
            brightness: brightness,
          ),
        );
        await tester.pumpAndSettle();
        final l10n = tester.element(find.byType(AppearancePage)).l10n;
        final toggle = find.widgetWithText(
          SwitchListTile,
          l10n.settingsIosLiquidGlass,
        );
        expect(tester.widget<SwitchListTile>(toggle).value, isTrue);
        final entry = find.text(l10n.homeBarStyleTitle);
        await tester.scrollUntilVisible(
          entry,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(
          find.text(
            l10n.homeBarStyleEntrySubtitle(l10n.settingsIosLiquidGlass),
          ),
          findsOneWidget,
        );
        await tester.tap(entry);
        await tester.pumpAndSettle();
        expect(find.byType(HomeFloatingBar), findsNothing);
        expect(find.text(l10n.commonReset), findsNothing);
        expect(find.text(l10n.homeBarStyleTabPresets), findsNothing);
        expect(find.text(l10n.homeBarStyleTopBarGlass), findsOneWidget);
        expect(find.text(l10n.homeBarStyleOpacity), findsOneWidget);
        expect(find.text(l10n.homeBarStyleTopBarHairline), findsOneWidget);
        expect(find.text(l10n.homeBarStyleLabels), findsOneWidget);
        for (final hidden in [
          l10n.homeBarStyleShapeGroup,
          l10n.homeBarStyleRoundness,
          l10n.homeBarStyleItemWidth,
          l10n.homeBarStyleItemInset,
          l10n.homeBarStyleIconSize,
          l10n.homeBarStyleLabelSize,
          l10n.homeBarStyleLabelGap,
        ]) {
          expect(find.text(hidden), findsNothing);
        }
        await tapHomeBarOption(
          tester,
          inHomeBarOptions(l10n.homeBarStyleFabInline),
        );
        final expected = initial.withCurrent(
          custom.copyWith(fabPlacement: HomeBarFabPlacement.inline),
        );
        expect(storedHomeBarSettings(settings), expected);
        await openHomeBarStyleTab(tester, l10n.homeBarStyleTabBehavior);
        expect(find.text(l10n.homeBarStyleInitialTab), findsOneWidget);
        expect(find.byType(SliverReorderableList), findsOneWidget);
        await scrollToHomeBarOption(
          tester,
          find.text(l10n.homeBarStyleHideOnScroll),
        );
        expect(find.text(l10n.homeBarStyleIndicatorFollows), findsNothing);
        expect(find.text(l10n.homeBarStyleBehaviorFooter), findsNothing);
        expect(find.text(l10n.homeBarStyleSettingsEntry), findsOneWidget);
        expect(find.text(l10n.homeBarStyleHideOnScroll), findsOneWidget);
        await openHomeBarStyleTab(tester, l10n.homeBarStyleTabAppearance);
        await tester.ensureVisible(toggle);
        await tester.pumpAndSettle();
        await tester.tap(toggle);
        await tester.pumpAndSettle();
        expect(settings.iosLiquidGlassEnabledNotifier.value, isFalse);
        expect(find.byType(HomeFloatingBar), findsOneWidget);
        expect(find.byType(UiKitView), findsNothing);
        expect(find.text(l10n.homeBarStyleTabPresets), findsOneWidget);
        await openHomeBarStyleTab(tester, l10n.homeBarStyleTabAppearance);
        await scrollToHomeBarOption(
          tester,
          find.text(l10n.homeBarStyleRoundness),
        );
        await openHomeBarStyleTab(tester, l10n.homeBarStyleTabBehavior);
        final follows = find.widgetWithText(
          SwitchListTile,
          l10n.homeBarStyleIndicatorFollows,
        );
        await scrollToHomeBarOption(tester, follows);
        expect(tester.widget<SwitchListTile>(follows).value, isTrue);
        await tester.tap(find.byTooltip(l10n.commonBack));
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          toggle,
          -200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        expect(tester.widget<SwitchListTile>(toggle).value, isFalse);
        await tester.tap(toggle);
        await tester.pumpAndSettle();
        expect(settings.iosLiquidGlassEnabledNotifier.value, isTrue);
        expect(storedHomeBarSettings(settings), expected);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.iOS),
    );
  }
}
