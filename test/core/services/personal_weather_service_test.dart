import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/services/personal_weather_service.dart';

void main() {
  test(
    'one lookup exposes only one-decimal coordinates and current conditions',
    () {
      final uri = PersonalWeatherService.requestUri(52.512345, -13.45678);
      expect(uri.scheme, 'https');
      expect(uri.host, 'api.open-meteo.com');
      expect(uri.queryParameters, {
        'latitude': '52.5',
        'longitude': '-13.5',
        'current': 'temperature_2m,weather_code,is_day',
        'forecast_days': '1',
      });
      expect(
        () => PersonalWeatherService.requestUri(91, 0),
        throwsFormatException,
      );
      expect(
        () => PersonalWeatherService.requestUri(0, double.nan),
        throwsFormatException,
      );
    },
  );

  test(
    'day/night codes map to existing diary icons without losing a negative sign',
    () {
      for (final (day, code, label, icon) in [
        (0, 0, 'clear', '150'),
        (1, 61, 'rain', '399'),
        (1, 95, 'storm', '302'),
      ]) {
        final result = PersonalWeather.fromJson({
          'current': {
            'temperature_2m': -3.6,
            'weather_code': code,
            'is_day': day,
          },
        });
        expect(result.temperature, '-4');
        expect(result.condition, label);
        expect(result.icon, icon);
      }
    },
  );

  test('a broken response never fills in fabricated weather', () {
    for (final row in [
      null,
      {},
      {'temperature_2m': 500, 'weather_code': 0, 'is_day': 0},
      {'temperature_2m': 0, 'weather_code': 999, 'is_day': 0},
    ]) {
      expect(
        () => PersonalWeather.fromJson({'current': row}),
        throwsFormatException,
      );
    }
  });
}
