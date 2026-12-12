import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// 冷启动时向主引擎查询一次原生底栏支持情况，供首帧同步决定使用哪种底栏。
abstract final class IosLiquidGlassPlatform {
  static const _channel = MethodChannel('com.jotsy.diary/ios_liquid_glass');
  static Future<void>? _initialization;
  static bool _available = false;

  @visibleForTesting
  static bool? debugAvailableOverride;

  static bool get isAvailable => debugAvailableOverride ?? _available;

  static Future<void> initialize() => _initialization ??=
      !kIsWeb && Platform.isIOS ? _probe() : Future<void>.value();

  static Future<void> _probe() async {
    try {
      _available =
          await _channel
              .invokeMethod<Object?>('isAvailable')
              .timeout(const Duration(milliseconds: 200)) ==
          true;
    } on TimeoutException {
      // 通道尚未就绪时仍按 Flutter 底栏启动，迟到的结果不切换首帧布局。
    } on MissingPluginException {
      // 未注册通道的旧 Runner。
    } on PlatformException {
      // 原生探测失败时继续启动。
    }
  }
}
