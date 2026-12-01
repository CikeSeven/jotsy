import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/app_service.dart';
import '../../../core/services/local_backup_service.dart';

/// 本地自动备份调度器（各位置是否到期由纯函数 `isLocalAutoBackupDue` 判定；
/// 这里只负责触发时机与进程内并发/迁移停稳）。
///
/// 触发时机：
/// - 冷启动后 [launchDelay]（10 秒）：补上上次切后台被系统回收时未跑完的备份；
/// - 切入后台（`paused` / `hidden`）后 [backgroundDelay]（3 秒）：等待编辑页
///   自动保存先写进数据库，再静默备份最新修改；
/// - 前台每 [foregroundInterval]（15 分钟）巡检一次：桌面窗口长开或开启“变动时”
///   备份时及时响应（未到期的位置直接跳过，不触盘）。
///
/// 全程静默：不弹窗、不弹提示条，结果记录到本机状态并在本地备份页展示。
class LocalBackupAutoScheduler with WidgetsBindingObserver {
  LocalBackupAutoScheduler(this._run);

  static const Duration launchDelay = Duration(seconds: 10);
  static const Duration backgroundDelay = Duration(seconds: 3);
  static const Duration foregroundInterval = Duration(minutes: 15);

  final Future<void> Function() _run;
  Timer? _timer;
  Timer? _periodic;
  bool _started = false;
  bool _disposed = false;
  Future<void>? _activeRound;

  static final Set<LocalBackupAutoScheduler> _instances =
      <LocalBackupAutoScheduler>{};
  static final Set<Future<void>> _activeRounds = <Future<void>>{};

  bool get isDisposed => _disposed;

  /// 停止进程内所有本地自动备份调度器的新一轮调度。
  static void stopAll() {
    for (final scheduler in _instances.toList(growable: false)) {
      scheduler.dispose();
    }
  }

  /// 停止新一轮调度并等待进程内正在执行的整轮本地自动备份结束（桌面端迁移
  /// 数据根目录前调用，与 `CloudBackupAutoScheduler.stopAllAndWaitForIdle` 齐平）。
  static Future<void> stopAllAndWaitForIdle() async {
    stopAll();
    while (_activeRounds.isNotEmpty) {
      await Future.wait<void>(_activeRounds.toList(growable: false));
    }
  }

  void start() {
    if (_started || _disposed) return;
    _started = true;
    _instances.add(this);
    WidgetsBinding.instance.addObserver(this);
    _schedule(launchDelay);
    _startPeriodic();
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _instances.remove(this);
    _timer?.cancel();
    _periodic?.cancel();
    _timer = null;
    _periodic = null;
    if (_started) WidgetsBinding.instance.removeObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_disposed) return;
    switch (state) {
      case AppLifecycleState.paused || AppLifecycleState.hidden:
        _periodic?.cancel();
        _periodic = null;
        _schedule(backgroundDelay);
      case AppLifecycleState.resumed:
        _timer?.cancel();
        _timer = null;
        _startPeriodic();
      case AppLifecycleState.inactive || AppLifecycleState.detached:
        break;
    }
  }

  @visibleForTesting
  void triggerNow() => _trigger();

  void _startPeriodic() {
    if (_disposed) return;
    _periodic?.cancel();
    _periodic = Timer.periodic(foregroundInterval, (_) => _trigger());
  }

  void _schedule(Duration delay) {
    if (_disposed) return;
    _timer?.cancel();
    _timer = Timer(delay, () {
      _timer = null;
      _trigger();
    });
  }

  void _trigger() {
    if (_disposed || _activeRound != null) return;
    final Future<void> round = _run().then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    _activeRound = round;
    _activeRounds.add(round);
    unawaited(
      round.whenComplete(() {
        if (identical(_activeRound, round)) _activeRound = null;
        _activeRounds.remove(round);
      }),
    );
  }
}

/// 跑一轮本地自动备份：逐个开启自动备份的目录调用 [LocalBackupService.runAutoBackup]。
/// 任何异常静默吞掉，绝不干扰主界面交互。
Future<void> runLocalAutoBackups(
  WidgetRef ref, {
  bool Function()? shouldContinue,
}) async {
  try {
    final service = await ref.read(localBackupServiceProvider.future);
    for (final target in service.targets.targets) {
      if (shouldContinue != null && !shouldContinue()) break;
      if (!target.options.autoBackup) continue;
      await service.runAutoBackup(target.id);
    }
  } on Object catch (error) {
    debugPrint('local auto backup round failed: $error');
  }
}
