import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/services/app_platform.dart';
import 'package:node_diary/core/services/app_service.dart';
import 'package:node_diary/core/services/location_resolver_service.dart';
import 'package:node_diary/core/services/settings_service.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/diaries/controllers/diary_meta_actions.dart';
import 'package:node_diary/ui/diaries/models/diary_create_prefs.dart';
import 'package:node_diary/ui/diaries/providers/diary_create_prefs_provider.dart';
import 'package:node_diary/ui/diaries/viewmodels/diary_meta_draft_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../support/fake_diary_context_services.dart';

class _PendingLocation extends FakeLocationResolverService {
  final answer = Completer<ResolvedLocation>();

  @override
  Future<ResolvedLocation> resolveCurrentLocation() {
    calls++;
    return answer.future;
  }
}

void main() {
  late SettingsService settings;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    settings = await SettingsService.create();
  });

  for (final brightness in Brightness.values) {
    testWidgets(
      '$brightness iOS: late location cannot replace edits, history never switches weather services silently',
      (tester) async {
        final location = _PendingLocation();
        final draft = DiaryMetaDraftController();
        DiaryMetaActions? actions;
        late BuildContext panel;
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              settingsServiceProvider.overrideWith((_) async => settings),
              locationResolverServiceProvider.overrideWith(
                (_) async => location,
              ),
              weatherServiceProvider.overrideWith((_) async => null),
            ],
            child: MaterialApp(
              locale: const Locale('zh'),
              theme: ThemeData(brightness: brightness),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: Scaffold(
                body: Consumer(
                  builder: (context, ref, _) {
                    panel = context;
                    actions ??= DiaryMetaActions(
                      ref,
                      draft: draft,
                      autoWeatherAfterLocate: true,
                    );
                    return const SizedBox.shrink();
                  },
                ),
              ),
            ),
          ),
        );
        final controller = actions!;
        final l10n = panel.l10n;
        final locating = controller.resolveLocation(panel);
        await tester.pumpAndSettle();
        expect(location.calls, 1);
        draft.locationText.text = '手填地点';
        location.answer.complete(location.result);
        await tester.pumpAndSettle();
        await locating;
        expect(draft.value.location, '手填地点');
        expect(draft.value.locationLatitude, isNull);
        expect(controller.locating.value, isFalse);

        final place = DiaryPlaceUsage(
          label: '旧地点',
          uses: 1,
          lastUsedAt: DateTime(2025),
          latitude: 52.5,
          longitude: 13.4,
        );
        final selecting = controller.selectPlace(panel, place);
        await tester.pumpAndSettle();
        expect(find.text(l10n.weatherOnceTitle), findsNothing);
        expect(controller.weatherLoading.value, isFalse);
        await selecting;
        expect(draft.value.location, place.label);
        expect(draft.value.weather, isNull);
        final querying = controller.resolveWeather(panel);
        await tester.pumpAndSettle();
        if (AppPlatform.supportsPersonalWeather) {
          expect(find.text(l10n.weatherOncePurpose), findsOneWidget);
          await tester.tap(find.text(l10n.commonCancel));
        } else {
          expect(find.text(l10n.autoT0205), findsOneWidget);
          await tester.pump(const Duration(seconds: 5));
        }
        await tester.pumpAndSettle();
        await querying;
        expect(controller.weatherLoading.value, isFalse);
        expect(draft.value.weather, isNull);
        await tester.runAsync(
          () => saveDiaryCreatePrefs(
            settings,
            const DiaryCreatePrefs(autoLocation: false),
          ),
        );
        await tester.pumpAndSettle();
        await controller.resolveLocation(panel);
        expect(location.calls, 1);
        expect(draft.value.location, place.label);
        await tester.pumpWidget(const SizedBox.shrink());
        controller.dispose();
        draft.dispose();
      },
      variant: TargetPlatformVariant.only(TargetPlatform.iOS),
    );
  }
}
