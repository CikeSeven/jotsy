// MCP（Model Context Protocol）JSON-RPC 2.0 分发与会话管理（纯 Dart）。
//
// 职责边界：
// - 接收来自 Streamable HTTP 层的原始 JSON 字符串与会话/版本头；
// - 负责 JSON-RPC 2.0 单条/批处理分发、`initialize` 协商、会话生命周期（LRU
//   上限与闲置过期）以及 `notifications/cancelled` 取消在途工具调用；
// - 协议类型定义在 `mcp_protocol_types.dart` 并由本文件统一 re-export。

import 'dart:convert';
import 'dart:math';

import '../http_cancel_token.dart';
import 'mcp_protocol_types.dart';

export 'mcp_protocol_types.dart';

/// MCP JSON-RPC 2.0 协议分发与会话管理器。
class McpProtocolHandler {
  McpProtocolHandler({
    required this.backend,
    this.maxSessions = 32,
    this.sessionTtl = const Duration(hours: 6),
    DateTime Function()? clock,
    Random? random,
    this.onSessionsChanged,
  }) : _clock = clock ?? DateTime.now,
       _random = random ?? Random.secure();

  final McpToolBackend backend;
  final int maxSessions;
  final Duration sessionTtl;
  final DateTime Function() _clock;
  final Random _random;
  final void Function(int activeSessionCount)? onSessionsChanged;

  final Map<String, McpSession> _sessions = <String, McpSession>{};
  final Map<String, Map<Object, HttpCancelToken>> _activeRequests =
      <String, Map<Object, HttpCancelToken>>{};

  int get activeSessionCount {
    _evictExpired();
    return _sessions.length;
  }

  /// 处理收到的原始 UTF-8 JSON 请求体。
  Future<McpHandleOutcome> handleRawJson(
    String rawBody, {
    String? sessionIdHeader,
    String? protocolVersionHeader,
  }) async {
    final Object? decoded;
    try {
      decoded = jsonDecode(rawBody);
    } on FormatException {
      return McpHandleOutcome.json(
        mcpJsonRpcError(
          null,
          JsonRpcErrorCode.parseError,
          'Parse error: invalid JSON.',
        ),
      );
    }

    if (decoded is List) {
      if (decoded.isEmpty) {
        return McpHandleOutcome.json(
          mcpJsonRpcError(
            null,
            JsonRpcErrorCode.invalidRequest,
            'Invalid Request: empty batch.',
          ),
        );
      }
      return _handleBatch(
        decoded,
        sessionIdHeader: sessionIdHeader,
        protocolVersionHeader: protocolVersionHeader,
      );
    }
    if (decoded is Map) {
      return _handleSingleEnvelope(
        decoded.cast<String, Object?>(),
        sessionIdHeader: sessionIdHeader,
        protocolVersionHeader: protocolVersionHeader,
      );
    }
    return McpHandleOutcome.json(
      mcpJsonRpcError(
        null,
        JsonRpcErrorCode.invalidRequest,
        'Invalid Request: expected a JSON-RPC object or batch array.',
      ),
    );
  }

  /// 主动终止一个会话（对应 HTTP `DELETE /mcp`）。返回是否命中已有会话。
  bool deleteSession(String? sessionId) {
    if (sessionId == null || sessionId.isEmpty) return false;
    final removed = _sessions.remove(sessionId);
    _cancelSessionRequests(sessionId);
    if (removed == null) return false;
    backend.onSessionClosed(sessionId);
    onSessionsChanged?.call(_sessions.length);
    return true;
  }

  /// 清空全部会话并取消在途请求（重置令牌或停服时调用）。
  void clearSessions() {
    final ids = _sessions.keys.toList(growable: false);
    _sessions.clear();
    for (final id in ids) {
      _cancelSessionRequests(id);
      backend.onSessionClosed(id);
    }
    _activeRequests.clear();
    onSessionsChanged?.call(0);
  }

  Future<McpHandleOutcome> _handleSingleEnvelope(
    Map<String, Object?> message, {
    required String? sessionIdHeader,
    required String? protocolVersionHeader,
  }) async {
    final method = message['method'];
    final isInitialize = method == 'initialize';
    final hasSessionHeader =
        sessionIdHeader != null && sessionIdHeader.trim().isNotEmpty;

    McpSession? session;
    if (!isInitialize) {
      if (hasSessionHeader) {
        session = _lookupSession(sessionIdHeader.trim());
        if (session == null) {
          return McpHandleOutcome.sessionNotFound();
        }
      } else {
        session = McpSession.ephemeral(
          protocolVersion: _negotiateVersion(protocolVersionHeader),
          now: _clock(),
        );
      }
    }

    final result = await _dispatchMessage(
      message,
      session: session,
      protocolVersionHeader: protocolVersionHeader,
    );
    final effectiveSession = result.session ?? session;
    final sessionId = effectiveSession?.id;
    final protocolVersion =
        effectiveSession?.protocolVersion ??
        _negotiateVersion(protocolVersionHeader);
    if (result.response == null) {
      return McpHandleOutcome.accepted(
        sessionId: sessionId,
        protocolVersion: protocolVersion,
      );
    }
    return McpHandleOutcome.json(
      result.response!,
      sessionId: sessionId,
      protocolVersion: protocolVersion,
    );
  }

  Future<McpHandleOutcome> _handleBatch(
    List<Object?> batch, {
    required String? sessionIdHeader,
    required String? protocolVersionHeader,
  }) async {
    final hasSessionHeader =
        sessionIdHeader != null && sessionIdHeader.trim().isNotEmpty;
    McpSession? sharedSession;
    if (hasSessionHeader) {
      sharedSession = _lookupSession(sessionIdHeader.trim());
      // 若整批里没有任何 initialize，且带了未知会话 ID，则按规范返回 404。
      final containsInit = batch.any(
        (item) => item is Map && item['method'] == 'initialize',
      );
      if (sharedSession == null && !containsInit) {
        return McpHandleOutcome.sessionNotFound();
      }
    }

    final responses = <Map<String, Object?>>[];
    McpSession? latestSession = sharedSession;
    for (final item in batch) {
      if (item is! Map) {
        responses.add(
          mcpJsonRpcError(
            null,
            JsonRpcErrorCode.invalidRequest,
            'Invalid Request: batch element must be an object.',
          ),
        );
        continue;
      }
      final message = item.cast<String, Object?>();
      final effective = message['method'] == 'initialize'
          ? null
          : (latestSession ??
                McpSession.ephemeral(
                  protocolVersion: _negotiateVersion(protocolVersionHeader),
                  now: _clock(),
                ));
      final dispatched = await _dispatchMessage(
        message,
        session: effective,
        protocolVersionHeader: protocolVersionHeader,
      );
      if (dispatched.session != null && dispatched.session!.isStateful) {
        latestSession = dispatched.session;
      }
      if (dispatched.response != null) {
        responses.add(dispatched.response!);
      }
    }

    final protocolVersion =
        latestSession?.protocolVersion ??
        _negotiateVersion(protocolVersionHeader);
    if (responses.isEmpty) {
      return McpHandleOutcome.accepted(
        sessionId: latestSession?.id,
        protocolVersion: protocolVersion,
      );
    }
    return McpHandleOutcome.json(
      responses,
      sessionId: latestSession?.id,
      protocolVersion: protocolVersion,
    );
  }

  Future<({Map<String, Object?>? response, McpSession? session})>
  _dispatchMessage(
    Map<String, Object?> message, {
    required McpSession? session,
    required String? protocolVersionHeader,
  }) async {
    final jsonrpc = message['jsonrpc'];
    final hasId = message.containsKey('id');
    final id = message['id'];
    if (jsonrpc != '2.0') {
      return (
        response: mcpJsonRpcError(
          hasId ? id : null,
          JsonRpcErrorCode.invalidRequest,
          'Invalid Request: `jsonrpc` must be "2.0".',
        ),
        session: session,
      );
    }
    if (hasId && id != null && id is! String && id is! num) {
      return (
        response: mcpJsonRpcError(
          null,
          JsonRpcErrorCode.invalidRequest,
          'Invalid Request: `id` must be a string, number, or null.',
        ),
        session: session,
      );
    }
    // 客户端对服务端请求的响应（无 method，有 result 或 error）：静默接收。
    final method = message['method'];
    if (method == null) {
      if (message.containsKey('result') || message.containsKey('error')) {
        return (response: null, session: session);
      }
      return (
        response: mcpJsonRpcError(
          hasId ? id : null,
          JsonRpcErrorCode.invalidRequest,
          'Invalid Request: missing `method`.',
        ),
        session: session,
      );
    }
    if (method is! String || method.isEmpty) {
      return (
        response: mcpJsonRpcError(
          hasId ? id : null,
          JsonRpcErrorCode.invalidRequest,
          'Invalid Request: `method` must be a non-empty string.',
        ),
        session: session,
      );
    }
    final rawParams = message['params'];
    if (rawParams != null && rawParams is! Map) {
      if (!hasId) return (response: null, session: session);
      return (
        response: mcpJsonRpcError(
          id,
          JsonRpcErrorCode.invalidParams,
          'Invalid params: `params` must be an object.',
        ),
        session: session,
      );
    }
    final params =
        (rawParams as Map?)?.cast<String, Object?>() ??
        const <String, Object?>{};

    // 通知类消息（无 id）：按 JSON-RPC 2.0 规定不返回响应体。
    if (!hasId) {
      if (method == 'notifications/cancelled') {
        _handleCancelNotification(session, params);
      }
      return (response: null, session: session);
    }

    switch (method) {
      case 'initialize':
        return _handleInitialize(id, params);
      case 'ping':
        return (
          response: mcpJsonRpcResult(id, const <String, Object?>{}),
          session: session,
        );
      case 'tools/list':
        final active =
            session ??
            McpSession.ephemeral(
              protocolVersion: _negotiateVersion(protocolVersionHeader),
              now: _clock(),
            );
        final tools = await backend.listTools(active);
        return (
          response: mcpJsonRpcResult(id, <String, Object?>{
            'tools': [for (final tool in tools) tool.toJson()],
          }),
          session: active,
        );
      case 'tools/call':
        final active =
            session ??
            McpSession.ephemeral(
              protocolVersion: _negotiateVersion(protocolVersionHeader),
              now: _clock(),
            );
        return (
          response: await _handleToolsCall(id, active, params),
          session: active,
        );
      default:
        return (
          response: mcpJsonRpcError(
            id,
            JsonRpcErrorCode.methodNotFound,
            'Method not found: `$method`.',
          ),
          session: session,
        );
    }
  }

  Future<({Map<String, Object?> response, McpSession session})>
  _handleInitialize(Object? id, Map<String, Object?> params) async {
    final requestedVersion = params['protocolVersion'] as String?;
    final negotiated = _negotiateVersion(requestedVersion);
    final clientInfo = params['clientInfo'];
    String? clientName;
    String? clientVersion;
    if (clientInfo is Map) {
      final rawName = clientInfo['name'];
      final rawVersion = clientInfo['version'];
      if (rawName is String && rawName.trim().isNotEmpty) {
        clientName = rawName.trim();
      }
      if (rawVersion is String && rawVersion.trim().isNotEmpty) {
        clientVersion = rawVersion.trim();
      }
    }
    final session = _createSession(
      protocolVersion: negotiated,
      clientName: clientName,
      clientVersion: clientVersion,
    );
    final instructions = await backend.buildInstructions();
    return (
      response: mcpJsonRpcResult(id, <String, Object?>{
        'protocolVersion': negotiated,
        'capabilities': const <String, Object?>{
          'tools': <String, Object?>{'listChanged': false},
        },
        'serverInfo': <String, Object?>{
          'name': 'jotsy',
          'title': 'Jotsy',
          'version': backend.serverVersion,
        },
        if (instructions != null && instructions.trim().isNotEmpty)
          'instructions': instructions,
      }),
      session: session,
    );
  }

  Future<Map<String, Object?>> _handleToolsCall(
    Object? id,
    McpSession session,
    Map<String, Object?> params,
  ) async {
    final name = params['name'];
    if (name is! String || name.trim().isEmpty) {
      return mcpJsonRpcError(
        id,
        JsonRpcErrorCode.invalidParams,
        'Invalid params: `name` must be a non-empty string.',
      );
    }
    final rawArgs = params['arguments'];
    if (rawArgs != null && rawArgs is! Map) {
      return mcpJsonRpcError(
        id,
        JsonRpcErrorCode.invalidParams,
        'Invalid params: `arguments` must be an object.',
      );
    }
    final arguments =
        (rawArgs as Map?)?.cast<String, Object?>() ?? const <String, Object?>{};
    final cancelToken = HttpCancelToken();
    final requestKey = id;
    if (session.id case final sid? when requestKey != null) {
      _activeRequests.putIfAbsent(
        sid,
        () => <Object, HttpCancelToken>{},
      )[requestKey] = cancelToken;
    }
    try {
      final outcome = await backend.callTool(
        session: session,
        name: name.trim(),
        arguments: arguments,
        cancelToken: cancelToken,
      );
      return mcpJsonRpcResult(id, outcome.toJson());
    } catch (error) {
      return mcpJsonRpcResult(
        id,
        McpToolCallResult.error('Tool execution failed: $error').toJson(),
      );
    } finally {
      if (session.id case final sid? when requestKey != null) {
        final map = _activeRequests[sid];
        map?.remove(requestKey);
        if (map != null && map.isEmpty) _activeRequests.remove(sid);
      }
    }
  }

  void _handleCancelNotification(
    McpSession? session,
    Map<String, Object?> params,
  ) {
    final sid = session?.id;
    final requestId = params['requestId'];
    if (sid == null || requestId == null) return;
    _activeRequests[sid]?[requestId]?.cancel();
  }

  McpSession _createSession({
    required String protocolVersion,
    String? clientName,
    String? clientVersion,
  }) {
    _evictExpired();
    while (_sessions.length >= maxSessions && _sessions.isNotEmpty) {
      String? oldestId;
      DateTime? oldestTime;
      for (final entry in _sessions.entries) {
        if (oldestTime == null ||
            entry.value.lastActiveAt.isBefore(oldestTime)) {
          oldestTime = entry.value.lastActiveAt;
          oldestId = entry.key;
        }
      }
      if (oldestId == null) break;
      _sessions.remove(oldestId);
      _cancelSessionRequests(oldestId);
      backend.onSessionClosed(oldestId);
    }
    final bytes = List<int>.generate(16, (_) => _random.nextInt(256));
    final id = base64UrlEncode(bytes).replaceAll('=', '');
    final session = McpSession(
      id: id,
      protocolVersion: protocolVersion,
      createdAt: _clock(),
      clientName: clientName,
      clientVersion: clientVersion,
    );
    _sessions[id] = session;
    backend.onSessionCreated(session);
    onSessionsChanged?.call(_sessions.length);
    return session;
  }

  McpSession? _lookupSession(String sessionId) {
    _evictExpired();
    final session = _sessions[sessionId];
    if (session == null) return null;
    session.lastActiveAt = _clock();
    return session;
  }

  void _evictExpired() {
    if (_sessions.isEmpty) return;
    final now = _clock();
    final expired = <String>[
      for (final entry in _sessions.entries)
        if (now.difference(entry.value.lastActiveAt) > sessionTtl) entry.key,
    ];
    if (expired.isEmpty) return;
    for (final id in expired) {
      _sessions.remove(id);
      _cancelSessionRequests(id);
      backend.onSessionClosed(id);
    }
    onSessionsChanged?.call(_sessions.length);
  }

  void _cancelSessionRequests(String sessionId) {
    final active = _activeRequests.remove(sessionId);
    if (active == null) return;
    for (final token in active.values) {
      token.cancel();
    }
  }

  String _negotiateVersion(String? requested) {
    if (requested != null &&
        kSupportedMcpProtocolVersions.contains(requested.trim())) {
      return requested.trim();
    }
    return kLatestMcpProtocolVersion;
  }
}
