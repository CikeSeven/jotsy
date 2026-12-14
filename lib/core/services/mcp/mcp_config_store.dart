// MCP 服务的本机配置存储。
//
// 职责边界：
// - 使用单个本机偏好键 `app.mcp.config` 保存 [McpConfig]（含访问令牌）；
// - 与 `SettingsService` 分离，不进备份白名单（`BackupSettings.capture`），
//   也不参与局域网同步，避免访问令牌与监听配置泄露到备份文件或其他设备；
// - 写入串行化、先落盘再更新 `ValueNotifier`，写入失败时界面保持旧值。

import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'mcp_config.dart';

class McpConfigStore {
  McpConfigStore._(this._prefs, McpConfig initial, {this.random})
    : configNotifier = ValueNotifier<McpConfig>(initial);

  static const String keyConfig = 'app.mcp.config';

  final SharedPreferences _prefs;
  final Random? random;
  final ValueNotifier<McpConfig> configNotifier;
  Future<void> _pending = Future<void>.value();

  static Future<McpConfigStore> create({Random? random}) async {
    final prefs = await SharedPreferences.getInstance();
    final initial = McpConfig.decode(prefs.getString(keyConfig));
    return McpConfigStore._(prefs, initial, random: random);
  }

  McpConfig get config => configNotifier.value;

  /// 在最新配置上执行一次修改并落盘。
  Future<McpConfig> update(McpConfig Function(McpConfig current) change) {
    return _serialized(() async {
      final next = change(config);
      if (next == config) return next;
      final ok = await _prefs.setString(keyConfig, next.encode());
      if (!ok) throw StateError('failed to persist MCP config');
      configNotifier.value = next;
      return next;
    });
  }

  /// 确保已存在访问令牌；为空时生成一枚新令牌并持久化。
  Future<McpConfig> ensureToken() {
    return update((current) {
      if (current.hasToken) return current;
      return current.copyWith(token: McpConfig.generateToken(random));
    });
  }

  /// 重新生成访问令牌并立即落盘。
  Future<McpConfig> regenerateToken() {
    return update(
      (current) => current.copyWith(token: McpConfig.generateToken(random)),
    );
  }

  void dispose() {
    configNotifier.dispose();
  }

  Future<T> _serialized<T>(Future<T> Function() action) {
    final run = _pending.then((_) => action());
    _pending = run.then<void>((_) {}, onError: (Object _) {});
    return run;
  }
}
