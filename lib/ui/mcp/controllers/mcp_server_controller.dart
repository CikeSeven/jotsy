// MCP 服务端控制器：管理服务启停、配置热更新、局域网地址探测与调用历史。
//
// 职责边界：
// - 监听 `AppFeatures.mcp`、`McpConfigStore` 与 `AiPreferences`：
//   - 功能开启且 `config.enabled == true` 且平台支持时自动启动本地 HTTP 服务；
//   - 功能关闭或服务关闭时立即停服，不残留监听端口；
//   - 端口或局域网绑定变更时串行重启；重置令牌时热切令牌并清空旧会话；
// - 维护运行期状态快照（[state]）和最近 100 条调用记录；
// - 支持通过构造参数替换服务器工厂（用于测试而不监听真实端口）。

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../../core/services/app_platform.dart';
import '../../../core/services/mcp/mcp_config.dart';
import '../../../core/services/mcp/mcp_config_store.dart';
import '../../../core/services/mcp/mcp_http_server.dart';
import '../../../core/services/mcp/mcp_protocol.dart';
import '../../ai/models/ai_guide.dart';
import '../../ai/providers/ai_providers.dart';
import '../../ai/tools/ai_tool.dart';
import '../../settings/providers/app_features_provider.dart';
import '../models/mcp_call_record.dart';
import '../models/mcp_server_state.dart';
import 'mcp_tool_executor.dart';

typedef McpServerFactory =
    McpHttpServer Function(
      McpProtocolHandler handler,
      String Function() tokenProvider,
    );

class McpServerController {
  McpServerController({
    required this.container,
    Future<McpConfigStore>? storeFuture,
    McpServerFactory? serverFactory,
    Future<AiGuideCatalog> Function(String language)? guideLoader,
    Future<List<String>> Function()? lanAddressesLoader,
    Future<String> Function()? appVersionLoader,
    DateTime Function()? clock,
  }) : _ownsStore = storeFuture == null,
       _storeFuture = storeFuture ?? McpConfigStore.create(),
       _serverFactory = serverFactory ?? _defaultServerFactory,
       _lanAddressesLoader = lanAddressesLoader ?? _listLocalLanAddresses,
       _appVersionLoader = appVersionLoader ?? _loadAppVersion,
       state = ValueNotifier<McpServerState>(McpServerState.initial) {
    _executor = McpToolExecutor(
      container: container,
      configProvider: () => _config,
      onCallRecorded: _recordCall,
      guideLoader: guideLoader,
      clock: clock,
    );
    _handler = McpProtocolHandler(
      backend: _executor,
      clock: clock,
      onSessionsChanged: _handleSessionsChanged,
    );
    _server = _serverFactory(_handler, () => _config.token);

    _featuresSub = container.listen(
      appFeaturesProvider,
      (_, _) => _onEnvironmentChanged(),
      fireImmediately: false,
    );
    _aiPrefsSub = container.listen(
      aiPreferencesProvider,
      (_, _) => _refreshToolCount(),
      fireImmediately: false,
    );

    unawaited(_init());
  }

  static const int maxHistoryLength = 100;

  final ProviderContainer container;
  final bool _ownsStore;
  final Future<McpConfigStore> _storeFuture;
  final McpServerFactory _serverFactory;
  final Future<List<String>> Function() _lanAddressesLoader;
  final Future<String> Function()? _appVersionLoader;
  final ValueNotifier<McpServerState> state;

  late final McpToolExecutor _executor;
  late final McpProtocolHandler _handler;
  late final McpHttpServer _server;

  ProviderSubscription<Object?>? _featuresSub;
  ProviderSubscription<Object?>? _aiPrefsSub;

  McpConfigStore? _store;
  McpConfig _config = McpConfig.defaults;
  Future<void> _syncQueue = Future<void>.value();
  bool _disposed = false;

  McpConfig get config => _config;
  McpToolExecutor get executor => _executor;

  /// 当前 MCP 开放的全部工具（按 `aiTools` 顺序）。
  List<AiTool> get availableTools => _executor.currentAvailableTools();

  Future<void> _init() async {
    try {
      final version = await _appVersionLoader?.call();
      if (_disposed) return;
      if (version != null && version.isNotEmpty) {
        _executor.setServerVersion(version);
      }
    } catch (_) {}

    try {
      final store = await _storeFuture;
      if (_disposed) {
        if (_ownsStore) store.dispose();
        return;
      }
      _bindStore(store);
      _refreshToolCount();
      await _enqueueSync();
    } catch (error) {
      if (_disposed) return;
      _setState(
        state.value.copyWith(
          status: McpServerStatus.error,
          errorMessage: '$error',
        ),
      );
    }
  }

  void _bindStore(McpConfigStore store) {
    if (identical(_store, store)) return;
    _store = store;
    _config = store.config;
    store.configNotifier.addListener(_onStoreConfigChanged);
  }

  /// 确保已生成访问令牌（打开 MCP 设置页时调用，便于直接复制配置）。
  Future<void> ensureToken() async {
    final store = await _waitForStore();
    if (store == null || _disposed) return;
    await store.ensureToken();
  }

  Future<void> setEnabled(bool enabled) async {
    final store = await _waitForStore();
    if (store == null || _disposed) return;
    if (enabled && !store.config.hasToken) {
      await store.ensureToken();
    }
    await store.update((c) => c.copyWith(enabled: enabled));
    await _enqueueSync();
  }

  Future<void> setPort(int port) async {
    if (!McpConfig.isValidPort(port)) return;
    final store = await _waitForStore();
    if (store == null || _disposed) return;
    await store.update((c) => c.copyWith(port: port));
    await _enqueueSync();
  }

  Future<void> setAllowLan(bool allowLan) async {
    final store = await _waitForStore();
    if (store == null || _disposed) return;
    await store.update((c) => c.copyWith(allowLan: allowLan));
    await _enqueueSync();
  }

  Future<void> setAllowWrites(bool allowWrites) async {
    final store = await _waitForStore();
    if (store == null || _disposed) return;
    await store.update((c) => c.copyWith(allowWrites: allowWrites));
    _refreshToolCount();
  }

  Future<void> setAllowDeletes(bool allowDeletes) async {
    final store = await _waitForStore();
    if (store == null || _disposed) return;
    await store.update((c) => c.copyWith(allowDeletes: allowDeletes));
    _refreshToolCount();
  }

  Future<void> setAllowImages(bool allowImages) async {
    final store = await _waitForStore();
    if (store == null || _disposed) return;
    await store.update((c) => c.copyWith(allowImages: allowImages));
    _refreshToolCount();
  }

  /// 重新生成令牌并立即断开全部旧会话。
  Future<void> regenerateToken() async {
    final store = await _waitForStore();
    if (store == null || _disposed) return;
    await store.regenerateToken();
    _handler.clearSessions();
  }

  /// 手动重试启动（如端口冲突释放后）。
  Future<void> restart() => _enqueueSync(forceRestart: true);

  /// 标记一条调用记录已被撤销。
  void markCallUndone(String recordId) {
    if (_disposed) return;
    final current = state.value.history;
    final next = <McpCallRecord>[
      for (final item in current)
        item.id == recordId
            ? item.copyWith(status: McpCallStatus.undone)
            : item,
    ];
    _setState(state.value.copyWith(history: next));
  }

  /// 清空内存中的调用历史。
  void clearHistory() {
    if (_disposed) return;
    _setState(state.value.copyWith(history: const <McpCallRecord>[]));
  }

  void _onStoreConfigChanged() {
    final store = _store;
    if (store == null || _disposed) return;
    _config = store.config;
    _refreshToolCount();
    unawaited(_enqueueSync());
  }

  void _onEnvironmentChanged() {
    if (_disposed) return;
    _refreshToolCount();
    unawaited(_enqueueSync());
  }

  void _refreshToolCount() {
    if (_disposed) return;
    final count = _executor.currentAvailableTools().length;
    if (count != state.value.availableToolCount) {
      _setState(state.value.copyWith(availableToolCount: count));
    }
  }

  void _handleSessionsChanged(int count) {
    if (_disposed) return;
    _setState(state.value.copyWith(activeSessions: count));
  }

  void _recordCall(McpCallRecord record) {
    if (_disposed) return;
    final next = <McpCallRecord>[
      record,
      ...state.value.history.take(maxHistoryLength - 1),
    ];
    _setState(state.value.copyWith(history: next));
  }

  Future<void> _enqueueSync({bool forceRestart = false}) {
    final run = _syncQueue.then((_) => _syncServer(forceRestart: forceRestart));
    _syncQueue = run.then<void>((_) {}, onError: (Object _) {});
    return run;
  }

  Future<void> _syncServer({required bool forceRestart}) async {
    if (_disposed) return;
    final featureEnabled =
        AppPlatform.supportsMcp && container.read(appFeaturesProvider).mcp;
    final shouldRun = featureEnabled && _config.enabled;

    if (!shouldRun) {
      if (_server.isRunning || state.value.status != McpServerStatus.stopped) {
        await _server.stop();
        if (_disposed) return;
        _setState(
          state.value.copyWith(
            status: McpServerStatus.stopped,
            boundPort: null,
            lanAddresses: const <String>[],
            activeSessions: 0,
            errorMessage: null,
            availableToolCount: _executor.currentAvailableTools().length,
          ),
        );
      }
      return;
    }

    // 首次开启时确保令牌存在，否则所有请求都会因无令牌被拒。
    if (!_config.hasToken && _store != null) {
      _config = await _store!.ensureToken();
      if (_disposed) return;
    }

    final alreadyMatches =
        !forceRestart &&
        _server.isRunning &&
        _server.boundPort == _config.port &&
        _server.allowLan == _config.allowLan;
    if (alreadyMatches) {
      _refreshToolCount();
      return;
    }

    _setState(
      state.value.copyWith(
        status: McpServerStatus.starting,
        errorMessage: null,
      ),
    );
    try {
      final boundPort = await _server.start(
        port: _config.port,
        allowLan: _config.allowLan,
      );
      if (_disposed) {
        await _server.stop();
        return;
      }
      final lanIps = _config.allowLan
          ? await _safeLoadLanAddresses()
          : const <String>[];
      if (_disposed) return;
      _setState(
        state.value.copyWith(
          status: McpServerStatus.running,
          boundPort: boundPort,
          lanAddresses: lanIps,
          activeSessions: _handler.activeSessionCount,
          errorMessage: null,
          availableToolCount: _executor.currentAvailableTools().length,
        ),
      );
    } catch (error) {
      if (_disposed) return;
      await _server.stop();
      if (_disposed) return;
      _setState(
        state.value.copyWith(
          status: McpServerStatus.error,
          boundPort: null,
          lanAddresses: const <String>[],
          activeSessions: 0,
          errorMessage: '$error',
          availableToolCount: _executor.currentAvailableTools().length,
        ),
      );
    }
  }

  Future<List<String>> _safeLoadLanAddresses() async {
    try {
      return await _lanAddressesLoader();
    } catch (_) {
      return const <String>[];
    }
  }

  Future<McpConfigStore?> _waitForStore() async {
    if (_store != null) return _store;
    final store = await _storeFuture;
    if (_disposed) {
      if (_ownsStore) store.dispose();
      return null;
    }
    _bindStore(store);
    return store;
  }

  void _setState(McpServerState next) {
    if (!_disposed) state.value = next;
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _featuresSub?.close();
    _aiPrefsSub?.close();
    final store = _store;
    store?.configNotifier.removeListener(_onStoreConfigChanged);
    if (_ownsStore) store?.dispose();
    unawaited(_server.stop());
    state.dispose();
  }

  static McpHttpServer _defaultServerFactory(
    McpProtocolHandler handler,
    String Function() tokenProvider,
  ) => McpHttpServer(handler: handler, tokenProvider: tokenProvider);

  static Future<String> _loadAppVersion() async {
    final info = await PackageInfo.fromPlatform();
    return info.version;
  }

  static Future<List<String>> _listLocalLanAddresses() async {
    final interfaces = await NetworkInterface.list(
      type: InternetAddressType.IPv4,
      includeLoopback: false,
      includeLinkLocal: false,
    );
    final result = <String>[];
    for (final iface in interfaces) {
      for (final addr in iface.addresses) {
        final ip = addr.address;
        if (!ip.startsWith('169.254.') && !result.contains(ip)) {
          result.add(ip);
        }
      }
    }
    return result;
  }
}
