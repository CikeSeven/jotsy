import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/services/app_service.dart';
import 'package:node_diary/core/services/location_resolver_service.dart';
import 'package:node_diary/core/services/settings_service.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/diaries/controllers/diary_meta_actions.dart';
import 'package:node_diary/ui/diaries/models/diary_create_prefs.dart';
import 'package:node_diary/ui/diaries/providers/diary_create_prefs_provider.dart';
import 'package:node_diary/ui/diaries/providers/diary_place_history_provider.dart';
import 'package:node_diary/ui/diaries/viewmodels/diary_meta_draft_controller.dart';
import 'package:node_diary/ui/diaries/widgets/publish_panel/publish_context_fields.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/services/location_test_support.dart';
import '../../../support/expressive_test_theme.dart';
import '../../../support/fake_diary_context_services.dart';

void main() {
  const channel = MethodChannel('com.jotsy.diary/location_geocoder');
  late SettingsService settings;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    settings = await SettingsService.create();
    await saveDiaryCreatePrefs(
      settings,
      const DiaryCreatePrefs(autoLocation: false),
    );
  });
  for (final brightness in Brightness.values) {
    testWidgets('iOS ${brightness.name} 关闭自动查询时选历史地点不取天气，开启后按设备坐标补天气', (
      tester,
    ) async {
      final previous = GeolocatorPlatform.instance;
      final device = FakeLocationPlatform();
      GeolocatorPlatform.instance = device;
      LocationResolverService.debugClearCache();
      final messenger = tester.binding.defaultBinaryMessenger;
      var geocodes = 0;
      messenger.setMockMethodCallHandler(channel, (_) async {
        geocodes++;
        return {'locality': '南京市', 'subLocality': '鼓楼区'};
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(channel, null);
        GeolocatorPlatform.instance = previous;
        LocationResolverService.debugClearCache();
      });
      final place = DiaryPlaceUsage(
        label: '旧地点',
        uses: 1,
        lastUsedAt: DateTime(2025),
        latitude: 40,
        longitude: 116,
      );
      final draft = DiaryMetaDraftController();
      final weather = FakeWeatherService();
      final progress = ValueNotifier(1.0);
      DiaryMetaActions? actions;
      var weatherReads = 0;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsServiceProvider.overrideWith((_) async => settings),
            diaryPlaceHistoryProvider.overrideWith(
              (_) => Stream.value([place]),
            ),
            weatherServiceProvider.overrideWith((_) async {
              weatherReads++;
              return weather;
            }),
          ],
          child: MaterialApp(
            theme: expressiveTestTheme(brightness),
            locale: const Locale('zh'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: Consumer(
                builder: (context, ref, _) {
                  actions ??= DiaryMetaActions(
                    ref,
                    draft: draft,
                    autoWeatherAfterLocate: true,
                  );
                  return PublishContextFields(
                    draft: draft,
                    actions: actions!,
                    busy: false,
                    onOpenPlaces: () {},
                    panelProgress: progress,
                  );
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final l10n = tester.element(find.byType(PublishContextFields)).l10n;
      expect(find.byTooltip(l10n.autoT0169), findsNothing);
      expect(find.byTooltip(l10n.autoT0171), findsNothing);
      await tester.tap(find.text(place.label));
      await tester.pumpAndSettle();
      expect(draft.value.locationLatitude, 40);
      expect(weatherReads, 0);
      expect(geocodes, 0);
      expect(device.appleSettings, isEmpty);

      await tester.runAsync(
        () => saveDiaryCreatePrefs(settings, DiaryCreatePrefs.defaults),
      );
      await tester.pumpAndSettle();
      expect(find.byTooltip(l10n.autoT0171), findsOneWidget);
      expect(weatherReads, 0);
      await tester.tap(find.byTooltip(l10n.autoT0169));
      // 插件流取消及天气图标加载涉及真实异步，不能只推进测试时钟。
      for (var i = 0; i < 8; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
        if (!actions!.locating.value && !actions!.weatherLoading.value) break;
      }
      expect(device.appleSettings, hasLength(1));
      expect(actions!.locating.value, isFalse);
      expect(geocodes, 1);
      expect(actions!.weatherLoading.value, isFalse);
      expect(draft.value.location, '南京市 · 鼓楼区');
      expect(weather.requests, [(31.2304, 121.4737)]);
      expect(draft.value.weather, weather.result.displayText);
      await tester.pumpWidget(const SizedBox.shrink());
      actions?.dispose();
      draft.dispose();
      progress.dispose();
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
  }
}
