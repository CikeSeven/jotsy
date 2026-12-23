import 'package:flutter/services.dart';

import 'app_platform.dart';

/// 手机端构建配置只从原生通道读取。高德仅用于 Android；iOS 用系统地址
/// 服务，和风天气单独配置，缺失时仍可定位和手填天气。
class AMapConfigChannel {
  const AMapConfigChannel._();

  static const MethodChannel _channel = MethodChannel('com.jotsy.diary/config');

  static Future<String?> getAmapWebApiKey() async {
    if (!AppPlatform.isAndroid) return null;
    return _getChannelString('getAmapWebApiKey');
  }

  static Future<String?> getQWeatherCredentialId() async {
    return _getChannelString('getQWeatherCredentialId');
  }

  static Future<String?> getQWeatherApiKey() async {
    return _getChannelString('getQWeatherApiKey');
  }

  static Future<String?> getQWeatherApiHost() async {
    return _getChannelString('getQWeatherApiHost');
  }

  static Future<String?> _getChannelString(String method) async {
    if (!AppPlatform.supportsAutoLocation) return null;
    try {
      final raw = await _channel.invokeMethod<Object?>(method);
      if (raw is! String) return null;
      final value = raw.trim();
      // 未展开的 Xcode 变量不是有效配置，不能作为凭据发给服务端。
      if (value.isEmpty || value.contains(r'$(') || value.contains(r'${')) {
        return null;
      }
      return value;
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }
}
