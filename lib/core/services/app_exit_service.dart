// 用户拒绝协议时请求退出应用的服务封装。
//
// 平台差异：
// - Android：经原生通道 `com.jotsy.diary/app_lifecycle` 结束任务；
// - 桌面（Linux / Windows / macOS）：调用 `ServicesBinding.instance.exitApplication`
//   优雅关闭窗口；
// - 其他平台（如 iOS 平台规范不允许应用自杀）静默忽略。

import 'dart:ui';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app_platform.dart';

const MethodChannel _appLifecycleChannel = MethodChannel(
  'com.jotsy.diary/app_lifecycle',
);

/// 供引导页在用户确认拒绝协议后请求退出应用；测试可通过 provider override 替换。
final appExitActionProvider = Provider<Future<void> Function()>(
  (Ref ref) => requestAppExit,
);

/// 请求退出应用。通道不可用时安全忽略，避免抛出未捕获异常。
Future<void> requestAppExit() async {
  if (AppPlatform.isAndroid) {
    try {
      await _appLifecycleChannel.invokeMethod<void>('exitApp');
    } on MissingPluginException {
      // 测试环境未注册原生通道时忽略。
    } on PlatformException {
      // 原生关闭失败时忽略。
    }
    return;
  }
  if (AppPlatform.isDesktop) {
    try {
      await ServicesBinding.instance.exitApplication(AppExitType.cancelable);
    } catch (_) {
      // 测试环境或宿主未实现退出时忽略。
    }
  }
}
