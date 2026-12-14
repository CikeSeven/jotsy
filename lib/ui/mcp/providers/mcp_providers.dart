// MCP 服务的 Riverpod Provider 集合。
//
// 职责边界：
// - `mcpConfigStoreProvider`：本机配置与访问令牌存储（不进备份、不同步）；
// - `mcpConfigProvider`：同步配置快照，供设置页监听刷新；
// - `mcpFeatureEnabledProvider`：功能开关（`AppFeatures.mcp`）与平台门控合并结果；
// - `mcpServerControllerProvider`：全局唯一服务控制器，在 `NodeDiaryApp` 常驻监听，
//   功能关闭或开关未开时不监听端口、零网络开销。

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/app_platform.dart';
import '../../../core/services/mcp/mcp_config.dart';
import '../../../core/services/mcp/mcp_config_store.dart';
import '../../settings/providers/app_features_provider.dart';
import '../controllers/mcp_server_controller.dart';

final mcpConfigStoreProvider = FutureProvider<McpConfigStore>((Ref ref) async {
  final store = await McpConfigStore.create();
  ref.onDispose(store.dispose);
  return store;
});

final mcpConfigProvider = NotifierProvider<McpConfigNotifier, McpConfig>(
  McpConfigNotifier.new,
);

class McpConfigNotifier extends Notifier<McpConfig> {
  @override
  McpConfig build() {
    final store = ref.watch(mcpConfigStoreProvider).asData?.value;
    if (store == null) return McpConfig.defaults;
    final notifier = store.configNotifier;
    void listener() => state = notifier.value;
    notifier.addListener(listener);
    ref.onDispose(() => notifier.removeListener(listener));
    return notifier.value;
  }
}

/// 功能管理里的 MCP 服务开关且本平台支持（决定设置首页入口与服务运行资格）。
final mcpFeatureEnabledProvider = Provider<bool>(
  (Ref ref) =>
      AppPlatform.supportsMcp &&
      ref.watch(appFeaturesProvider.select((f) => f.mcp)),
);

/// 应用级唯一的 MCP 服务控制器。
final mcpServerControllerProvider = Provider<McpServerController>((Ref ref) {
  final controller = McpServerController(
    container: ref.container,
    storeFuture: ref.read(mcpConfigStoreProvider.future),
  );
  ref.onDispose(controller.dispose);
  return controller;
});
