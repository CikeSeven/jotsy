import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/app_update_preferences.dart';
import '../pages/app_update_page.dart';
import '../widgets/app_update_available_sheet.dart';
import '../widgets/external_link.dart';
import 'app_update_controller.dart';

/// 自动检查更新的触发与重试调度：冷启动、回到前台、前台定时与失败退避。
///
/// 由首页的 `AppUpdateAutoCheckHost` 创建并销毁；只负责“什么时候试一次”，
/// 是否真的请求（开关、平台、距上次成功检查是否满间隔）由
/// [AppUpdateController.autoCheck] 判断。
///
/// - 冷启动：延迟 [launchDelay]，避开启动揭幕与首屏数据加载；首次冷启动带
///   `coldStart: true`，不受上次进程的检查间隔阻挡。若因网络失败或启动后立即
///   切后台被取消而未完成，重试或下次回到前台仍按冷启动补查一次；
/// - 回到前台：延迟 [resumeDelay]，让恢复后的首帧、网络唤醒与应用锁验证
///   先完成；
/// - 前台定时：每 [foregroundInterval] 试一次，照顾桌面或长期停留在前台的
///   场景；
/// - 失败重试：静默网络失败时按 [retryDelays] 有限次退避重试，避免刚连网
///   或偶发超时后整次会话再也不查；
/// - 进入后台时取消尚未触发的计时与进行中的静默网络检查（经 [onBackground]），
///   避免后台挂起连接回来后堵住新一轮检查；销毁时一并取消。
/// 这些都是非动画计时。
class AppUpdateAutoChecker with WidgetsBindingObserver {
  AppUpdateAutoChecker(this._run, {this.onBackground});

  static const Duration launchDelay = Duration(seconds: 2);
  static const Duration resumeDelay = Duration(seconds: 2);
  static const List<Duration> retryDelays = <Duration>[
    Duration(seconds: 15),
    Duration(seconds: 45),
  ];
  static const Duration foregroundInterval =
      AppUpdatePreferences.autoCheckInterval;

  final Future<AppUpdateAutoCheckOutcome> Function({required bool coldStart})
  _run;
  final VoidCallback? onBackground;

  Timer? _timer;
  Timer? _periodic;
  bool _started = false;
  bool _disposed = false;
  bool _inForeground = true;
  bool _running = false;
  bool _rerunRequested = false;

  /// 本次进程是否还欠一次冷启动首次检查：成功（或无需检查）后置 false。
  bool _pendingColdStart = true;
  int _retryIndex = 0;

  void start() {
    if (_started || _disposed) {
      return;
    }
    _started = true;
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    _inForeground =
        lifecycle != AppLifecycleState.paused &&
        lifecycle != AppLifecycleState.hidden;
    WidgetsBinding.instance.addObserver(this);
    if (_inForeground) {
      _schedule(launchDelay);
      _startPeriodic();
    }
  }

  void dispose() {
    if (_disposed) {
      return;
    }
    _disposed = true;
    _timer?.cancel();
    _periodic?.cancel();
    _timer = null;
    _periodic = null;
    if (_started) {
      WidgetsBinding.instance.removeObserver(this);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_disposed) {
      return;
    }
    switch (state) {
      case AppLifecycleState.resumed:
        _inForeground = true;
        _retryIndex = 0;
        _startPeriodic();
        _schedule(resumeDelay);
      case AppLifecycleState.paused || AppLifecycleState.hidden:
        _inForeground = false;
        _rerunRequested = false;
        _timer?.cancel();
        _periodic?.cancel();
        _timer = null;
        _periodic = null;
        onBackground?.call();
      case AppLifecycleState.inactive || AppLifecycleState.detached:
        break;
    }
  }

  void _startPeriodic() {
    if (_disposed || !_inForeground) {
      return;
    }
    _periodic?.cancel();
    _periodic = Timer.periodic(foregroundInterval, (_) => _trigger());
  }

  void _schedule(Duration delay) {
    if (_disposed || !_inForeground) {
      return;
    }
    _timer?.cancel();
    _timer = Timer(delay, () {
      _timer = null;
      _trigger();
    });
  }

  void _trigger() {
    if (_disposed || !_inForeground) {
      return;
    }
    if (_running) {
      _rerunRequested = true;
      return;
    }
    unawaited(_execute());
  }

  Future<void> _execute() async {
    _running = true;
    final coldStart = _pendingColdStart;
    AppUpdateAutoCheckOutcome outcome;
    try {
      outcome = await _run(coldStart: coldStart);
    } catch (_) {
      outcome = AppUpdateAutoCheckOutcome.failed;
    } finally {
      _running = false;
    }
    if (_disposed) {
      return;
    }
    switch (outcome) {
      case AppUpdateAutoCheckOutcome.settled:
        _pendingColdStart = false;
        _retryIndex = 0;
      case AppUpdateAutoCheckOutcome.failed:
        if (_inForeground &&
            _timer == null &&
            _retryIndex < retryDelays.length) {
          _schedule(retryDelays[_retryIndex++]);
        }
      case AppUpdateAutoCheckOutcome.cancelled:
        break;
    }
    if (_rerunRequested && _inForeground && !_disposed && _timer == null) {
      _rerunRequested = false;
      _schedule(resumeDelay);
    }
  }
}

/// 发起一次静默自动检查并返回网络执行结果；检查发现新版本后由
/// [AppUpdateController] 置位 `pendingAutoPrompt`，交给首页的
/// `AppUpdateAutoCheckHost` 在适当时机弹出提示面板。
Future<AppUpdateAutoCheckOutcome> performAutoUpdateCheck(
  WidgetRef ref, {
  required String languageCode,
  bool coldStart = false,
}) async {
  final controller = ref.read(appUpdateControllerProvider.notifier);
  await controller.autoCheck(languageCode: languageCode, coldStart: coldStart);
  return controller.lastAutoCheckOutcome;
}

/// 处理用户在自动更新提示面板中选择的操作。
Future<void> handleAppUpdatePromptAction(
  BuildContext context,
  AppUpdateController controller, {
  required AppUpdatePromptAction action,
  required bool desktop,
}) async {
  switch (action) {
    case AppUpdatePromptAction.update when desktop:
      await openExternalLink(
        context,
        controller.desktopDownloadUri().toString(),
      );
    case AppUpdatePromptAction.update:
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (BuildContext context) =>
              const AppUpdatePage(startDownload: true),
        ),
      );
    case AppUpdatePromptAction.skip:
      await controller.skipCurrentVersion();
    case AppUpdatePromptAction.later:
      break;
  }
}
