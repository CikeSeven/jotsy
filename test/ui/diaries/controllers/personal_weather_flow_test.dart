import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/services/personal_weather_service.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/diaries/controllers/personal_weather_flow.dart';

class _Weather extends PersonalWeatherService {
  int calls = 0;
  @override
  Future<PersonalWeather> fetch(double latitude, double longitude) async {
    calls++;
    return PersonalWeather.fromJson({
      'current': {'temperature_2m': 12, 'weather_code': 71, 'is_day': 1},
    });
  }
}

void main() {
  for (final brightness in Brightness.values) {
    testWidgets(
      '$brightness: only an explicit, current request sends coordinates, once',
      (tester) async {
        final service = _Weather();
        var current = true;
        String? output;
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(brightness: brightness),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('zh'),
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  child: const Text('query'),
                  onPressed: () async {
                    final value = await requestPersonalWeather(
                      context,
                      latitude: 52.5,
                      longitude: 13.4,
                      stillCurrent: () => current,
                      service: service,
                    );
                    output = value?.displayText;
                  },
                ),
              ),
            ),
          ),
        );
        final l10n = tester.element(find.text('query')).l10n;
        Future<void> run(String choice) async {
          await tester.tap(find.text('query'));
          await tester.pumpAndSettle();
          expect(find.text(l10n.weatherOncePurpose), findsOneWidget);
          await tester.tap(find.text(choice));
          await tester.pumpAndSettle();
        }

        await run(l10n.commonCancel);
        expect(service.calls, 0);
        current = false;
        await run(l10n.weatherOnceAllow);
        expect(service.calls, 0);
        current = true;
        await run(l10n.weatherOnceAllow);
        expect(service.calls, 1);
        expect(output, '雪 12℃');
        await run(l10n.commonCancel);
        expect(service.calls, 1);
      },
    );
  }
}
