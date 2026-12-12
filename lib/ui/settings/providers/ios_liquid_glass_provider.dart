import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/app_platform.dart';
import '../../../core/services/app_service.dart';

/// 所有已适配的原生组件共用的生效状态。首页启动前设置已就绪，首帧直接
/// 读取本机偏好，避免关闭后冷启动仍短暂创建平台视图。
final iosLiquidGlassEnabledProvider = Provider<bool>((ref) {
  if (!AppPlatform.supportsIosLiquidGlass) return false;
  final settings = ref.watch(settingsServiceProvider).asData?.value;
  if (settings == null) return false;
  final enabled = settings.iosLiquidGlassEnabledNotifier;
  void onChange() => ref.invalidateSelf();
  enabled.addListener(onChange);
  ref.onDispose(() => enabled.removeListener(onChange));
  return enabled.value;
});
