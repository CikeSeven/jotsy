import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'app_platform.dart';

/// 专注计时期间保持手机屏幕常亮的原生通道封装。
///
/// 仅在 Android（`FLAG_KEEP_SCREEN_ON`）与 iOS（`isIdleTimerDisabled`）生效；
/// 桌面端与测试环境静默忽略。
abstract final class ScreenWakeService {
  static const MethodChannel _channel = MethodChannel(
    'com.jotsy.diary/screen_wake',
  );

  static bool _enabled = false;

  /// 开启或关闭屏幕常亮；重复设置同一值时跳过平台调用。
  static Future<void> setKeepScreenOn(bool enabled) async {
    if (_enabled == enabled) return;
    _enabled = enabled;
    if (!AppPlatform.supportsKeepScreenOn || kIsWeb) return;
    if (!Platform.isAndroid && !Platform.isIOS) return;
    try {
      await _channel.invokeMethod<void>('setKeepScreenOn', <String, Object>{
        'enabled': enabled,
      });
    } on MissingPluginException {
      // 单元测试或未注册通道的宿主环境静默忽略。
    } on PlatformException {
      // 平台异常不影响计时流程。
    }
  }
}
