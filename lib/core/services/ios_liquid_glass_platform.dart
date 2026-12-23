import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// 主引擎的液态玻璃能力。启动只等一小段时间，原生回复可以晚于首页挂载。
abstract final class IosLiquidGlassPlatform {
  static const _channel = MethodChannel('com.jotsy.diary/ios_liquid_glass');
  static Future<void>? _initialization;
  static final _available = ValueNotifier<bool?>(null);

  @visibleForTesting
  static bool? debugAvailableOverride;

  static bool get isAvailable =>
      debugAvailableOverride ?? _available.value ?? false;
  static Listenable get availabilityChanges => _available;

  /// 由 main 经 AppPlatform.isIOS 门控。超时只放行首帧，不能丢弃实际探测结果。
  static Future<void> initialize() => _initialization ??= _initialize();

  static Future<void> _initialize() async {
    await _probe().timeout(const Duration(milliseconds: 200), onTimeout: () {});
    if (_available.value != null) return;
    // Scene 启动时通道可能尚未注册，甚至没有回包。只补查一次，不阻塞 runApp。
    unawaited(
      Future<void>.delayed(const Duration(milliseconds: 300), () async {
        if (_available.value == null) await _probe();
      }),
    );
  }

  static Future<void> _probe() async {
    try {
      final result = await _channel.invokeMethod<Object?>('isAvailable');
      // 同一引擎的 SDK 和系统能力不变，明确回复后无需再切换布局。
      if (result is bool) _available.value ??= result;
    } on MissingPluginException {
      // 旧 Runner 未注册通道，保持 Flutter 底栏。
    } on PlatformException {
      // 通道异常不等于系统明确回复不支持。
    }
  }

  /// null 表示未呈现；原生取消返回空字典，不能再走一次 Flutter 选择器。
  static Future<Map<String, Object?>?> presentModal(
    Map<String, Object> request,
  ) async {
    try {
      return await _channel.invokeMapMethod<String, Object?>(
        'presentModal',
        request,
      );
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  static Future<void> dismissModal(int id) async {
    try {
      await _channel.invokeMethod<void>('dismissModal', {'id': id});
    } on MissingPluginException {
      // 旧引擎没有正在呈现的控制器。
    } on PlatformException {
      // 引擎已分离时无需重试，不能关闭其他引擎的弹层。
    }
  }

  @visibleForTesting
  static void debugReset() {
    _initialization = null;
    _available.value = null;
    debugAvailableOverride = null;
  }
}
