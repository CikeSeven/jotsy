part of 'qweather_weather_service.dart';

/// 和风天气配置。
class QWeatherConfig {
  const QWeatherConfig({required this.apiKey, this.credentialId, this.apiHost});

  final String apiKey;
  final String? credentialId;
  final String? apiHost;

  String? get resolvedHost {
    final normalizedHost = _normalize(apiHost);
    if (normalizedHost != null) {
      return normalizedHost;
    }
    final normalizedCredentialId = _normalize(credentialId);
    if (normalizedCredentialId == null) {
      return null;
    }
    // 兼容仅提供 Credential ID 的场景，优先尝试常见 Host 形式。
    return '${normalizedCredentialId.toLowerCase()}.qweatherapi.com';
  }

  // Host 只接受和风域名，不把凭据和坐标交给误填的 URL、用户信息或
  // 其他服务。保留旧版和风接口及带区域子域名的项目专属 Host。
  static final _hostPattern = RegExp(
    r'^(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+(?:qweatherapi|qweather)\.com$',
    caseSensitive: false,
  );

  bool get isValid =>
      _normalize(apiKey) != null && _hostPattern.hasMatch(resolvedHost ?? '');

  static String? _normalize(String? value) {
    final normalized = value?.trim();
    if (normalized == null || normalized.isEmpty) {
      return null;
    }
    return normalized;
  }
}

/// 实时天气结果。
class QWeatherNow {
  const QWeatherNow({
    required this.weatherText,
    required this.temperatureCelsius,
    this.iconCode,
  });

  // 实时天气会直接写入日记；不能把数组、对象或非有限温度转成展示文案。
  // 图标不是必填项，异常时仍可按天气文字匹配已有图标。
  factory QWeatherNow._fromJson(Object? raw) {
    if (raw is! Map || raw['text'] is! String) throw const FormatException();
    final text = (raw['text'] as String).trim();
    final temp = raw['temp'];
    final celsius = temp is num || temp is String ? temp.toString().trim() : '';
    final value = double.tryParse(celsius);
    if (text.isEmpty ||
        value == null ||
        !value.isFinite ||
        value < -100 ||
        value > 70) {
      throw const FormatException();
    }
    final icon = raw['icon'];
    final code = icon is String || icon is int ? icon.toString().trim() : '';
    return QWeatherNow(
      weatherText: text,
      temperatureCelsius: celsius,
      iconCode: RegExp(r'^\d{3}$').hasMatch(code) ? code : null,
    );
  }

  final String weatherText;
  final String temperatureCelsius;
  final String? iconCode;

  String get displayText => '$weatherText $temperatureCelsius℃';
}

enum QWeatherErrorType {
  missingConfig,
  invalidHost,
  network,
  apiError,
  parseError,
}

class QWeatherException implements Exception {
  const QWeatherException({
    required this.type,
    required this.message,
    this.cause,
  });

  final QWeatherErrorType type;
  final String message;
  final Object? cause;

  String get userMessage => message;
}
