// MCP 服务的运行期视图状态。
//
// 职责边界：
// - 汇总本地 HTTP 服务的监听状态、实际端口、局域网地址列表、活跃会话数、
//   当前可用工具数量、启动错误信息与近期调用记录；
// - 纯不可变状态快照，由 `McpServerController` 通过 `ValueNotifier` 驱动界面。

import 'package:meta/meta.dart';

import 'mcp_call_record.dart';

enum McpServerStatus { stopped, starting, running, error }

@immutable
class McpServerState {
  const McpServerState({
    this.status = McpServerStatus.stopped,
    this.boundPort,
    this.lanAddresses = const <String>[],
    this.activeSessions = 0,
    this.availableToolCount = 0,
    this.errorMessage,
    this.history = const <McpCallRecord>[],
  });

  static const McpServerState initial = McpServerState();

  final McpServerStatus status;
  final int? boundPort;
  final List<String> lanAddresses;
  final int activeSessions;
  final int availableToolCount;
  final String? errorMessage;

  /// 近期调用记录（最新在前，最多保留 100 条）。
  final List<McpCallRecord> history;

  bool get isRunning => status == McpServerStatus.running;
  bool get isStarting => status == McpServerStatus.starting;
  bool get hasError => status == McpServerStatus.error;

  McpServerState copyWith({
    McpServerStatus? status,
    Object? boundPort = _unset,
    List<String>? lanAddresses,
    int? activeSessions,
    int? availableToolCount,
    Object? errorMessage = _unset,
    List<McpCallRecord>? history,
  }) {
    return McpServerState(
      status: status ?? this.status,
      boundPort: identical(boundPort, _unset)
          ? this.boundPort
          : boundPort as int?,
      lanAddresses: lanAddresses ?? this.lanAddresses,
      activeSessions: activeSessions ?? this.activeSessions,
      availableToolCount: availableToolCount ?? this.availableToolCount,
      errorMessage: identical(errorMessage, _unset)
          ? this.errorMessage
          : errorMessage as String?,
      history: history ?? this.history,
    );
  }
}

const Object _unset = Object();
