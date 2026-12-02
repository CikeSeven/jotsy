import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'app_platform.dart';

/// 桌面端窗口全屏控制的原生通道封装。
///
/// 输入：目标全屏状态；输出：无；副作用：经 [channel] 通知桌面端原生 runner
/// （Windows `FlutterWindow`、Linux `MyApplication`、macOS `MainFlutterWindow`）
/// 进入或退出全屏，从而在专注纯净模式等沉浸场景中隐藏系统标题栏与窗口边框。
///
/// 全屏期间的窗口几何保护由各平台 runner 自行负责（不覆写 `window_state.json`
/// 或 `NSWindow.frameAutosaveName` 里的普通态尺寸与位置）；移动端、Web 与未注册
/// 通道的测试环境静默忽略，绝不抛出异常打断计时流程。
abstract final class DesktopWindowService {
  @visibleForTesting
  static const MethodChannel channel = MethodChannel(
    'com.jotsy.diary/desktop_window',
  );

  static bool _fullScreen = false;
  static int _generation = 0;

  /// 测试中覆盖运行时宿主平台判定；生产环境走 `Platform.isWindows/isLinux/isMacOS`。
  @visibleForTesting
  static bool? debugIsDesktopHostOverride;

  static bool get _isDesktopHost =>
      debugIsDesktopHostOverride ??
      (!kIsWeb && (Platform.isWindows || Platform.isLinux || Platform.isMacOS));

  /// 当前已请求的桌面全屏状态（只反映本服务记录的期望值）。
  static bool get isFullScreen => _fullScreen;

  /// 切换桌面端全屏状态；与上次已请求的状态相同时跳过平台调用。
  static Future<void> setFullScreen(bool enabled) async {
    if (!AppPlatform.supportsDesktopFullScreen || kIsWeb) return;
    if (_fullScreen == enabled) return;
    if (!_isDesktopHost) return;
    final previous = _fullScreen;
    final generation = ++_generation;
    _fullScreen = enabled;
    try {
      await channel.invokeMethod<void>('setFullScreen', <String, Object>{
        'enabled': enabled,
      });
    } on MissingPluginException {
      // 单元测试或未注册通道的宿主环境静默忽略。
    } on PlatformException {
      // 仅当期间没有更新的请求时回滚缓存，避免乱序覆盖后续目标状态。
      if (generation == _generation) {
        _fullScreen = previous;
      }
    }
  }

  /// 测试之间恢复初始状态。
  @visibleForTesting
  static void debugReset() {
    _fullScreen = false;
    _generation = 0;
    debugIsDesktopHostOverride = null;
  }
}
