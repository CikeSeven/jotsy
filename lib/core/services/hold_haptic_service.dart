import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'app_platform.dart';

/// 长按确认按钮时的“连续递进小震动”触觉反馈原生通道封装。
///
/// 输入：剩余长按时长与当前起始进度（0–1）；输出：原生是否已接管本次反馈；
/// 副作用：经 [channel] 通知 Android（`HoldHapticChannel`，优先 `PRIMITIVE_TICK`
/// 微震颗粒组合，否则短脉宽 + 零振幅停顿波形）或 iOS（`CoreHaptics` 多段瞬态微震）
/// 播放由轻到清晰、由疏到密的连续小震动，在松手 / 取消时立即刹停，并在长按满额
/// 一刻触发干脆的确认落点震动。
///
/// 桌面端、Web 静默跳过；当宿主平台未提供原生连续马达能力（如旧版 iOS 或
/// 未注册通道的环境）时返回 `false`，交由 [HoldHapticSession] 退回递进式
/// `HapticFeedback` 节拍。
abstract final class HoldHapticService {
  @visibleForTesting
  static const MethodChannel channel = MethodChannel(
    'com.jotsy.diary/hold_haptics',
  );

  /// 测试中覆盖运行时移动端宿主判定；生产环境走 `Platform.isAndroid/isIOS`。
  @visibleForTesting
  static bool? debugIsMobileHostOverride;

  /// 当前运行宿主是否具备原生持续震动通道（生产环境为 Android / iOS 真机）。
  static bool get isNativeChannelAvailable =>
      AppPlatform.supportsHoldHaptics &&
      !kIsWeb &&
      (debugIsMobileHostOverride ?? (Platform.isAndroid || Platform.isIOS));

  /// 启动持续渐强震动。
  ///
  /// 返回 `true` 表示原生侧已接管（包括设备无马达或用户关闭系统触觉而主动保持
  /// 静音的情形），调用方无需再启用 Dart 侧回退脉冲；返回 `false` 表示原生侧
  /// 不支持连续震动，应使用 Dart 侧递进回退。
  static Future<bool> startHold({
    required Duration duration,
    double startProgress = 0.0,
  }) async {
    if (!AppPlatform.supportsHoldHaptics || kIsWeb) return true;
    if (!isNativeChannelAvailable) return false;
    final durationMs = duration.inMilliseconds;
    if (durationMs <= 0) return true;
    try {
      final handled = await channel.invokeMethod<bool>(
        'startHold',
        <String, Object>{
          'durationMs': durationMs,
          'startProgress': startProgress.clamp(0.0, 1.0),
        },
      );
      return handled ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// 立即中止当前正在播放的持续震动（松手、手势取消、禁用或页面销毁时调用）。
  static Future<void> cancelHold() async {
    if (!isNativeChannelAvailable) return;
    try {
      await channel.invokeMethod<void>('cancelHold');
    } on MissingPluginException {
      // 单元测试或未注册通道的环境静默忽略。
    } on PlatformException {
      // 平台异常不打断交互流程。
    }
  }

  /// 长按进度走满时播放干脆的确认落点震动。
  ///
  /// 返回 `true` 表示原生侧已接管（含系统关闭触觉时的静音）；返回 `false`
  /// 时调用方应回退到 Flutter `HapticFeedback`。
  static Future<bool> completeHold() async {
    if (!AppPlatform.supportsHoldHaptics || kIsWeb) return true;
    if (!isNativeChannelAvailable) return false;
    try {
      final handled = await channel.invokeMethod<bool>('completeHold');
      return handled ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// 测试之间恢复初始状态。
  @visibleForTesting
  static void debugReset() {
    debugIsMobileHostOverride = null;
  }
}

/// Dart 侧递进式触觉回退的脉冲力度档位。
enum HoldHapticPulse { selection, light, medium }

/// Dart 侧递进式触觉回退的单个进度节点。
@immutable
class HoldHapticMilestone {
  const HoldHapticMilestone(this.progress, this.pulse);

  final double progress;
  final HoldHapticPulse pulse;
}

enum _HoldHapticPhase { idle, starting, native, fallback }

/// 单个长按确认控件持有的触觉会话控制器。
///
/// 职责：
/// - 将长按生命周期（按下 / 进度推进 / 提前松手或取消 / 满额完成）统一映射到
///   原生连续渐强震动或 Dart 递进脉冲回退；
/// - 经递增令牌防止快速按下又立刻松手时的异步乱序，确保松手后不会残留震动；
/// - 中途松手回弹期间再次按住时，按当前环进度 [startProgress] 衔接力度与节点，
///   不重放已经越过的早期节点。
class HoldHapticSession {
  /// 原生连续震动不可用时沿 0–1 长按进度触发的递进式触觉节点。
  ///
  /// - 开头留约 8%（700ms 下约 56ms）静默缓冲，避免误触轻点突兀震动；
  /// - 间距由疏到密（约 91ms → 42ms）、力度由轻到重（selection → light → medium），
  ///   让手指随圆环推进清晰感受到蓄力临近阈值；
  /// - 91% 后留约 63ms 空隙，使 100% 完成时的落点震动干脆可辨。
  @visibleForTesting
  static const List<HoldHapticMilestone> fallbackMilestones =
      <HoldHapticMilestone>[
        HoldHapticMilestone(0.08, HoldHapticPulse.selection),
        HoldHapticMilestone(0.21, HoldHapticPulse.selection),
        HoldHapticMilestone(0.33, HoldHapticPulse.selection),
        HoldHapticMilestone(0.44, HoldHapticPulse.light),
        HoldHapticMilestone(0.54, HoldHapticPulse.light),
        HoldHapticMilestone(0.63, HoldHapticPulse.light),
        HoldHapticMilestone(0.71, HoldHapticPulse.light),
        HoldHapticMilestone(0.78, HoldHapticPulse.medium),
        HoldHapticMilestone(0.85, HoldHapticPulse.medium),
        HoldHapticMilestone(0.91, HoldHapticPulse.medium),
      ];

  int _token = 0;
  _HoldHapticPhase _phase = _HoldHapticPhase.idle;
  int _nextMilestone = 0;
  double _lastProgress = 0.0;

  /// 开始一次长按触觉会话。
  void start({required Duration totalDuration, double startProgress = 0.0}) {
    if (!AppPlatform.supportsHoldHaptics) return;
    final clamped = startProgress.clamp(0.0, 1.0);
    final remainingMs = (totalDuration.inMilliseconds * (1.0 - clamped))
        .round();
    if (remainingMs <= 0) {
      cancel();
      return;
    }

    final token = ++_token;
    _lastProgress = clamped;
    _nextMilestone = _firstMilestoneAfter(clamped);

    if (!HoldHapticService.isNativeChannelAvailable) {
      _phase = _HoldHapticPhase.fallback;
      return;
    }

    _phase = _HoldHapticPhase.starting;
    unawaited(
      HoldHapticService.startHold(
        duration: Duration(milliseconds: remainingMs),
        startProgress: clamped,
      ).then((bool handled) {
        // 若等待期间已松手、完成或开始了新一轮长按，忽略过期结果。
        if (token != _token) return;
        if (handled) {
          _phase = _HoldHapticPhase.native;
        } else {
          _phase = _HoldHapticPhase.fallback;
          _emitFallbackForProgress(_lastProgress);
        }
      }),
    );
  }

  /// 长按动画每帧推进时同步进度；原生接管时不额外触发脉冲。
  void updateProgress(double progress) {
    if (_phase == _HoldHapticPhase.idle || _phase == _HoldHapticPhase.native) {
      return;
    }
    final clamped = progress.clamp(0.0, 1.0);
    _lastProgress = clamped;
    if (_phase == _HoldHapticPhase.fallback) {
      _emitFallbackForProgress(clamped);
    }
  }

  /// 提前松手、手势取消、控件禁用或销毁时立即停止震动。
  void cancel() {
    if (_phase == _HoldHapticPhase.idle) return;
    // 即使尚处于 starting（startHold 通道尚未返回），也按通道 FIFO 顺序
    // 立即下发 cancelHold，保证原生侧一定能及时刹停。
    final needsNativeCancel =
        _phase == _HoldHapticPhase.starting ||
        _phase == _HoldHapticPhase.native;
    _token++;
    _phase = _HoldHapticPhase.idle;
    if (needsNativeCancel) {
      unawaited(HoldHapticService.cancelHold());
    }
  }

  /// 长按进度达到 100% 时触发干脆的确认落点震动并结束会话。
  void complete() {
    if (!AppPlatform.supportsHoldHaptics) return;
    final useNative =
        _phase == _HoldHapticPhase.starting ||
        _phase == _HoldHapticPhase.native;
    _token++;
    _phase = _HoldHapticPhase.idle;
    if (useNative) {
      unawaited(
        HoldHapticService.completeHold().then((bool handled) {
          if (!handled) {
            unawaited(HapticFeedback.heavyImpact());
          }
        }),
      );
      return;
    }
    unawaited(HapticFeedback.heavyImpact());
  }

  int _firstMilestoneAfter(double progress) {
    for (var i = 0; i < fallbackMilestones.length; i++) {
      if (fallbackMilestones[i].progress > progress) {
        return i;
      }
    }
    return fallbackMilestones.length;
  }

  void _emitFallbackForProgress(double progress) {
    HoldHapticPulse? latest;
    while (_nextMilestone < fallbackMilestones.length &&
        progress >= fallbackMilestones[_nextMilestone].progress) {
      // 若因掉帧一次跨越多个节点，只触发最新且最强的那一拍，避免多拍挤在同一帧。
      latest = fallbackMilestones[_nextMilestone].pulse;
      _nextMilestone++;
    }
    if (latest == null) return;
    switch (latest) {
      case HoldHapticPulse.selection:
        unawaited(HapticFeedback.selectionClick());
      case HoldHapticPulse.light:
        unawaited(HapticFeedback.lightImpact());
      case HoldHapticPulse.medium:
        unawaited(HapticFeedback.mediumImpact());
    }
  }
}
