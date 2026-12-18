import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'qweather_weather_service.dart';

/// 仅供个人非商业构建在缺少和风配置时逐次授权的查询。请求不带日记、
/// 设备标识或已有服务的密钥，不跟随重定向、不记录请求地址、不缓存坐标。
class PersonalWeatherService {
  const PersonalWeatherService();

  static Uri requestUri(double latitude, double longitude) {
    if (!latitude.isFinite ||
        !longitude.isFinite ||
        latitude.abs() > 90 ||
        longitude.abs() > 180) {
      throw const FormatException('Invalid location');
    }
    return Uri.https('api.open-meteo.com', '/v1/forecast', {
      'latitude': latitude.toStringAsFixed(1),
      'longitude': longitude.toStringAsFixed(1),
      'current': 'temperature_2m,weather_code,is_day',
      'forecast_days': '1',
    });
  }

  Future<PersonalWeather> fetch(double latitude, double longitude) async {
    final client = HttpClient();
    try {
      final uri = requestUri(latitude, longitude);
      return await _read(client, uri).timeout(const Duration(seconds: 10));
    } on FormatException {
      throw const QWeatherException(
        type: QWeatherErrorType.parseError,
        message: 'Invalid weather response.',
      );
    } on TimeoutException {
      throw const QWeatherException(
        type: QWeatherErrorType.network,
        message: 'Weather request timed out.',
      );
    } on IOException {
      throw const QWeatherException(
        type: QWeatherErrorType.network,
        message: 'Weather request failed.',
      );
    } finally {
      client.close(force: true);
    }
  }

  Future<PersonalWeather> _read(HttpClient client, Uri uri) async {
    final request = await client.getUrl(uri);
    request.followRedirects = false;
    final response = await request.close();
    if (response.statusCode != HttpStatus.ok) {
      throw const QWeatherException(
        type: QWeatherErrorType.apiError,
        message: 'Weather service unavailable.',
      );
    }
    final bytes = <int>[];
    await for (final chunk in response) {
      if (bytes.length + chunk.length > 32768) throw const FormatException();
      bytes.addAll(chunk);
    }
    return PersonalWeather.fromJson(jsonDecode(utf8.decode(bytes)));
  }
}

/// 按 WMO 现象码映射到已有图标。只存与历史日记一致的本地化天气和摄氏温度。
class PersonalWeather {
  const PersonalWeather._(this.condition, this.icon, this.temperature);
  final String condition;
  final String icon;
  final String temperature;

  factory PersonalWeather.fromJson(Object? raw) {
    if (raw
        case {
          'current': {
            'weather_code': int code,
            'temperature_2m': num temp,
            'is_day': int day,
          },
        }
        when temp.isFinite &&
            temp >= -100 &&
            temp <= 70 &&
            (day == 0 || day == 1)) {
      final (condition, icon) = switch (code) {
        0 => ('clear', day == 1 ? '100' : '150'),
        1 || 2 => ('cloudy', day == 1 ? '101' : '151'),
        3 => ('overcast', '104'),
        45 || 48 => ('fog', '501'),
        51 || 53 || 55 => ('drizzle', '309'),
        56 || 57 || 66 || 67 => ('freezing', '313'),
        61 || 63 || 65 => ('rain', '399'),
        71 || 73 || 75 || 77 || 85 || 86 => ('snow', '499'),
        80 || 81 || 82 => ('showers', day == 1 ? '300' : '350'),
        95 || 96 || 99 => ('storm', '302'),
        _ => throw const FormatException(),
      };
      return PersonalWeather._(condition, icon, temp.round().toString());
    }
    throw const FormatException();
  }
}
