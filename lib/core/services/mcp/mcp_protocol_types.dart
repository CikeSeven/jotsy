// MCP（Model Context Protocol）协议数据类型、接口与响应封装（纯 Dart）。
//
// 职责边界：
// - 定义 MCP 工具描述、注解、内容块（文本 / 图片）、调用结果、会话对象、
//   后端接口 [McpToolBackend] 及协议处理结果 [McpHandleOutcome]；
// - 与具体分发逻辑（`mcp_protocol.dart`）和 HTTP 传输层（`mcp_http_server.dart`）解耦。

import 'dart:convert';

import 'package:meta/meta.dart';

import '../http_cancel_token.dart';

/// 支持的 MCP 协议版本（按最新到最旧排列）。
const List<String> kSupportedMcpProtocolVersions = <String>[
  '2025-06-18',
  '2025-03-26',
  '2024-11-05',
];

const String kLatestMcpProtocolVersion = '2025-06-18';

/// JSON-RPC 2.0 标准错误码。
abstract final class JsonRpcErrorCode {
  static const int parseError = -32700;
  static const int invalidRequest = -32600;
  static const int methodNotFound = -32601;
  static const int invalidParams = -32602;
  static const int internalError = -32603;
}

/// MCP 工具注解（MCP 2025-03-26+ `ToolAnnotations`）。
@immutable
class McpToolAnnotations {
  const McpToolAnnotations({
    required this.readOnlyHint,
    required this.destructiveHint,
    required this.idempotentHint,
    this.openWorldHint = false,
  });

  final bool readOnlyHint;
  final bool destructiveHint;
  final bool idempotentHint;
  final bool openWorldHint;

  Map<String, Object?> toJson() => <String, Object?>{
    'readOnlyHint': readOnlyHint,
    'destructiveHint': destructiveHint,
    'idempotentHint': idempotentHint,
    'openWorldHint': openWorldHint,
  };
}

/// 向 MCP 客户端暴露的工具定义（由内置 `AiTool` 直接映射）。
@immutable
class McpToolDefinition {
  const McpToolDefinition({
    required this.name,
    required this.description,
    required this.inputSchema,
    this.annotations,
  });

  final String name;
  final String description;
  final Map<String, Object?> inputSchema;
  final McpToolAnnotations? annotations;

  Map<String, Object?> toJson() => <String, Object?>{
    'name': name,
    'description': description,
    'inputSchema': inputSchema,
    if (annotations != null) 'annotations': annotations!.toJson(),
  };
}

/// MCP 工具调用返回的内容块。
sealed class McpContentBlock {
  const McpContentBlock();

  Map<String, Object?> toJson();
}

@immutable
class McpTextContent extends McpContentBlock {
  const McpTextContent(this.text);

  final String text;

  @override
  Map<String, Object?> toJson() => <String, Object?>{
    'type': 'text',
    'text': text,
  };
}

@immutable
class McpImageContent extends McpContentBlock {
  const McpImageContent({required this.data, required this.mimeType});

  /// Base64 编码的图片字节。
  final String data;
  final String mimeType;

  @override
  Map<String, Object?> toJson() => <String, Object?>{
    'type': 'image',
    'data': data,
    'mimeType': mimeType,
  };
}

/// 单次 `tools/call` 的结果。
@immutable
class McpToolCallResult {
  const McpToolCallResult({required this.content, this.isError = false});

  factory McpToolCallResult.text(String text, {bool isError = false}) =>
      McpToolCallResult(
        content: <McpContentBlock>[McpTextContent(text)],
        isError: isError,
      );

  factory McpToolCallResult.error(String message) => McpToolCallResult.text(
    jsonEncode(<String, Object?>{'error': message}),
    isError: true,
  );

  final List<McpContentBlock> content;
  final bool isError;

  Map<String, Object?> toJson() => <String, Object?>{
    'content': [for (final block in content) block.toJson()],
    if (isError) 'isError': true,
  };
}

/// 一个 MCP 客户端会话。
class McpSession {
  McpSession({
    required this.id,
    required this.protocolVersion,
    required this.createdAt,
    this.clientName,
    this.clientVersion,
  }) : lastActiveAt = createdAt;

  /// 无状态兼容请求使用的临时会话（不进会话表）。
  McpSession.ephemeral({required this.protocolVersion, required DateTime now})
    : id = null,
      clientName = null,
      clientVersion = null,
      createdAt = now,
      lastActiveAt = now;

  /// 会话 ID；临时无状态会话为 null。
  final String? id;
  final String protocolVersion;
  final String? clientName;
  final String? clientVersion;
  final DateTime createdAt;
  DateTime lastActiveAt;

  bool get isStateful => id != null;
}

/// MCP 后端接口：由应用层实现，桥接到 Jotsy 的内置 AI 工具注册表。
abstract interface class McpToolBackend {
  /// 应用版本号（填进 `serverInfo.version`）。
  String get serverVersion;

  /// 返回给客户端的 `initialize.instructions`（含工具规范与使用指南目录）。
  Future<String?> buildInstructions();

  /// 返回当前可用的工具列表（顺序稳定）。
  Future<List<McpToolDefinition>> listTools(McpSession session);

  /// 执行一次工具调用。
  Future<McpToolCallResult> callTool({
    required McpSession session,
    required String name,
    required Map<String, Object?> arguments,
    required HttpCancelToken cancelToken,
  });

  /// 新建有状态会话时回调（用于初始化会话级引用簿等）。
  void onSessionCreated(McpSession session) {}

  /// 会话关闭、过期或清空时回调（用于释放会话状态）。
  void onSessionClosed(String sessionId) {}
}

/// 协议处理器的返回结果（交由 HTTP 传输层决定状态码与响应头）。
@immutable
class McpHandleOutcome {
  const McpHandleOutcome._({
    required this.statusCode,
    this.body,
    this.sessionId,
    this.protocolVersion,
  });

  /// 正常返回 JSON-RPC 响应（对象或数组）。
  factory McpHandleOutcome.json(
    Object body, {
    String? sessionId,
    String? protocolVersion,
  }) => McpHandleOutcome._(
    statusCode: 200,
    body: body,
    sessionId: sessionId,
    protocolVersion: protocolVersion,
  );

  /// 仅含通知或响应，无返回体。
  factory McpHandleOutcome.accepted({
    String? sessionId,
    String? protocolVersion,
  }) => McpHandleOutcome._(
    statusCode: 202,
    sessionId: sessionId,
    protocolVersion: protocolVersion,
  );

  /// 客户端带了未知或已过期的 `Mcp-Session-Id`（规范要求 HTTP 404）。
  factory McpHandleOutcome.sessionNotFound() => McpHandleOutcome._(
    statusCode: 404,
    body: mcpJsonRpcError(
      null,
      JsonRpcErrorCode.invalidRequest,
      'Unknown or expired MCP session. Re-initialize to start a new session.',
    ),
  );

  final int statusCode;
  final Object? body;
  final String? sessionId;
  final String? protocolVersion;
}

Map<String, Object?> mcpJsonRpcResult(Object? id, Object? result) =>
    <String, Object?>{'jsonrpc': '2.0', 'id': id, 'result': result};

Map<String, Object?> mcpJsonRpcError(
  Object? id,
  int code,
  String message, {
  Object? data,
}) => <String, Object?>{
  'jsonrpc': '2.0',
  'id': id,
  'error': <String, Object?>{
    'code': code,
    'message': message,
    if (data != null) 'data': data,
  },
};
