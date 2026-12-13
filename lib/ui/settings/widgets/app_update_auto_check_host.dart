import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/app_lock_layer.dart';
import '../../../l10n/app_localizations.dart';
import '../controllers/app_update_auto_check.dart';
import '../controllers/app_update_controller.dart';
import 'app_update_available_sheet.dart';

/// 首页挂载的自动检查更新宿主（不占布局空间，与 `TodoMilestoneCelebrationHost`
/// 同层）：
///
/// 1. 持有 [AppUpdateAutoChecker]，按冷启动、回到前台、前台定时与失败退避
///    静默触发检查；切到后台时取消挂起中的静默请求；
/// 2. 监听 `hasPendingAutoPrompt`、首页是否为当前路由（`ModalRoute.isCurrent`）
///    以及是否处于锁屏遮罩下（[AppLockLayer.isLockedOf]）：
///    - 检查完成时用户正在日记详情、编辑页、菜单或应用锁遮罩下时，先暂存待提示
///      状态而不丢弃；
///    - 待用户回到首页且锁屏揭开后，自动在帧末弹出仅能通过按钮关闭的更新面板；
///    - 同一版本每个进程只提示一次（若期间用户已在软件更新页查看或操作过，
///      待提示状态会被清除，退回首页不重复弹窗）。
class AppUpdateAutoCheckHost extends ConsumerStatefulWidget {
  const AppUpdateAutoCheckHost({super.key});

  @override
  ConsumerState<AppUpdateAutoCheckHost> createState() =>
      _AppUpdateAutoCheckHostState();
}

class _AppUpdateAutoCheckHostState
    extends ConsumerState<AppUpdateAutoCheckHost> {
  late final AppUpdateAutoChecker _checker;
  bool _showing = false;

  @override
  void initState() {
    super.initState();
    _checker = AppUpdateAutoChecker(
      ({required bool coldStart}) {
        if (!mounted) {
          return Future<AppUpdateAutoCheckOutcome>.value(
            AppUpdateAutoCheckOutcome.cancelled,
          );
        }
        return performAutoUpdateCheck(
          ref,
          languageCode: context.l10n.isZh ? 'zh' : 'en',
          coldStart: coldStart,
        );
      },
      onBackground: () {
        if (mounted) {
          ref.read(appUpdateControllerProvider.notifier).cancelSilentCheck();
        }
      },
    )..start();
  }

  @override
  void dispose() {
    _checker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final hasPending = ref.watch(
      appUpdateControllerProvider.select((state) => state.hasPendingAutoPrompt),
    );
    final isCurrent = ModalRoute.of(context)?.isCurrent ?? true;
    final isLocked = AppLockLayer.isLockedOf(context);
    if (hasPending && isCurrent && !isLocked && !_showing) {
      _showing = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_show()));
    }
    return const SizedBox.shrink();
  }

  Future<void> _show() async {
    if (!mounted ||
        !(ModalRoute.of(context)?.isCurrent ?? true) ||
        AppLockLayer.isLockedOf(context)) {
      _showing = false;
      return;
    }
    final controller = ref.read(appUpdateControllerProvider.notifier);
    final state = ref.read(appUpdateControllerProvider);
    final release = state.release;
    final installed = state.installed;
    if (!state.hasPendingAutoPrompt || release == null || installed == null) {
      _showing = false;
      return;
    }
    controller.markPrompted(release);
    final desktop = state.desktopTarget != null;
    try {
      final action = await showAppUpdateAvailableSheet(
        context,
        release: release,
        installed: installed.version,
        asset: desktop ? state.desktopAsset : state.asset,
        desktop: desktop,
      );
      if (!mounted) {
        return;
      }
      await handleAppUpdatePromptAction(
        context,
        controller,
        action: action,
        desktop: desktop,
      );
    } finally {
      _showing = false;
    }
  }
}
