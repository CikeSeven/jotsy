import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/app_platform.dart';
import '../../../core/services/app_service.dart';
import '../../../core/services/lan_sync/lan_sync_platform_bridge.dart';
import '../../../core/services/lan_sync/lan_sync_service_config.dart';
import '../../../core/services/settings_service.dart';
import '../../diaries/controllers/diary_open_flow.dart';
import '../../diaries/pages/edit_diary_page.dart';
import '../controllers/engine_lan_sync_ui_controller.dart';
import '../controllers/inert_lan_sync_ui_controller.dart';
import '../models/lan_sync_ui_controller.dart';
import 'lan_sync_engine_assembly.dart';

/// 局域网同步界面的控制器（应用生命周期内一份）。
///
/// - 支持局域网同步的平台（`AppPlatform.supportsLanSync`）：
///   [EngineLanSyncUiController] 包着真正的同步引擎（装配见
///   lan_sync_engine_assembly.dart）。provider 同步返回控制器，引擎在后台
///   启动（等设置服务、解析目录、读身份），启动完成之前的行为见控制器文件
///   头注释。应用根组件在启动时就读取它（`NodeDiaryApp`），自动同步与对方的
///   手动同步不依赖用户打开同步页；引擎自己决定什么时候碰网络（没有已配对
///   设备时只在同步页打开期间，docs/lan_sync.md §9）。
/// - 应用前后台：这里挂一个 [AppLifecycleListener]，resumed → 前台，
///   paused / hidden / detached → 后台（[lanSyncForegroundOf]），与控制器
///   同生共死；初值取当前的生命周期（未知时按前台）。
/// - 其他平台（iOS）：不联网的 [InertLanSyncUiController]。
///
/// 测试经 `overrideWithValue` 换成可驱动的假控制器。
final lanSyncControllerProvider = Provider<LanSyncUiController>((Ref ref) {
  if (!AppPlatform.supportsLanSync) {
    final controller = InertLanSyncUiController();
    ref.onDispose(controller.dispose);
    return controller;
  }
  final database = ref.watch(appDatabaseProvider);
  final settings = ref.watch(settingsServiceProvider.future);
  // 与界面导入 / 删除字体用同一个实例：补写指纹与导入经它的同一个队列串行。
  final fonts = ref.watch(diaryFontStorageServiceProvider);
  final binding = WidgetsBinding.instance;
  final platformBridge = LanSyncPlatformBridge.instance;
  var wasWindowHidden = platformBridge.windowHidden.value;
  final controller = EngineLanSyncUiController(
    createService: () async => createAppLanSyncService(
      database: database,
      settings: await settings,
      fonts: fonts,
    ),
    platform: currentLanSyncPlatform(),
    platformBridge: platformBridge,
    lifecycle:
        resolveLanSyncLifecycle(
          binding.lifecycleState,
          windowHidden: wasWindowHidden,
          wasWindowHidden: false,
        ) ??
        LanSyncAppLifecycle.foreground,
  );
  void syncLifecycle(AppLifecycleState? state) {
    final hidden = platformBridge.windowHidden.value;
    final next = resolveLanSyncLifecycle(
      state,
      windowHidden: hidden,
      wasWindowHidden: wasWindowHidden,
    );
    wasWindowHidden = hidden;
    if (next != null) controller.setLifecycle(next);
  }

  final lifecycle = AppLifecycleListener(
    binding: binding,
    onStateChange: syncLifecycle,
  );
  void onWindowHiddenChanged() => syncLifecycle(binding.lifecycleState);
  platformBridge.windowHidden.addListener(onWindowHiddenChanged);
  var disposed = false;
  SettingsService? resolvedSettings;
  void onLocaleChanged() => controller.refreshServiceNotice();
  unawaited(
    settings.then(
      (SettingsService service) {
        if (disposed) return;
        resolvedSettings = service;
        service.localeNotifier.addListener(onLocaleChanged);
      },
      onError: (Object _, StackTrace _) {
        // 设置初始化失败由控制器自身的 _boot 兜底记录，避免从 settings Future 派生未处理异常。
      },
    ),
  );
  ref.onDispose(() {
    disposed = true;
    resolvedSettings?.localeNotifier.removeListener(onLocaleChanged);
    platformBridge.windowHidden.removeListener(onWindowHiddenChanged);
    lifecycle.dispose();
    unawaited(controller.dispose());
  });
  return controller;
});

/// 从同步界面打开一篇日记（完成摘要里的冲突副本）。
typedef LanSyncOpenDiary =
    Future<void> Function(BuildContext context, WidgetRef ref, String diaryId);

/// 打开日记的入口：一律经 `openDiaryPage`（AGENTS.md §6）。做成 provider 只为
/// 测试能换成记录调用的桩，不必真的推入预览页、打开数据库。
final lanSyncOpenDiaryProvider = Provider<LanSyncOpenDiary>(
  (Ref ref) =>
      (BuildContext context, WidgetRef ref, String diaryId) =>
          openDiaryPage(context, ref, diaryId: diaryId),
);

/// 从同步界面打开一份草稿（完成摘要里的草稿冲突副本）。
typedef LanSyncOpenDraft =
    Future<void> Function(BuildContext context, WidgetRef ref, String draftId);

/// 打开草稿的入口：推入新建模式的编辑页续写这份草稿。做成 provider 只为
/// 测试能换成记录调用的桩。
final lanSyncOpenDraftProvider = Provider<LanSyncOpenDraft>(
  (Ref ref) => (BuildContext context, WidgetRef ref, String draftId) async {
    await Navigator.of(context).push<Object?>(
      MaterialPageRoute<Object?>(
        builder: (_) => EditDiaryPage(
          entryMode: EditDiaryEntryMode.create,
          createDraftId: draftId,
        ),
      ),
    );
  },
);
