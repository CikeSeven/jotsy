import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/services/app_service.dart';
import 'package:node_diary/core/services/settings_service.dart';
import 'package:node_diary/ui/lan_sync/controllers/engine_lan_sync_ui_controller.dart';
import 'package:node_diary/ui/lan_sync/controllers/inert_lan_sync_ui_controller.dart';
import 'package:node_diary/ui/lan_sync/providers/lan_sync_providers.dart';

/// 控制器的装配：不支持局域网同步的平台给不联网的空实现，支持的平台给
/// 包着引擎的真控制器（引擎在后台启动，测试环境里没有数据目录时启动失败、
/// 控制器保持初始状态且不抛出）。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() => debugDefaultTargetPlatformOverride = null);

  test('不支持局域网同步的平台给不联网的空实现', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.fuchsia;
    final container = ProviderContainer();
    addTearDown(container.dispose);
    expect(
      container.read(lanSyncControllerProvider),
      isA<InertLanSyncUiController>(),
    );
  });

  for (final platform in [TargetPlatform.iOS, TargetPlatform.linux]) {
    test('$platform 支持局域网同步：同步给出真控制器，初始状态可读', () {
      debugDefaultTargetPlatformOverride = platform;
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final controller = container.read(lanSyncControllerProvider);
      expect(controller, isA<EngineLanSyncUiController>());
      expect(controller.state.value.peers, isEmpty);
      expect(controller.state.value.local.name, isEmpty);
    });
  }

  test('设置初始化失败时不会从语言监听派生未处理异常', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    final uncaught = <Object>[];
    await runZonedGuarded(
      () async {
        final container = ProviderContainer(
          overrides: [
            settingsServiceProvider.overrideWith(
              (ref) =>
                  Future<SettingsService>.error(StateError('settings broken')),
            ),
          ],
        );
        addTearDown(container.dispose);
        final controller = container.read(lanSyncControllerProvider);
        expect(controller, isA<EngineLanSyncUiController>());
        await Future<void>.delayed(const Duration(milliseconds: 50));
      },
      (Object error, StackTrace _) {
        uncaught.add(error);
      },
    );
    expect(uncaught, isEmpty);
  });
}
