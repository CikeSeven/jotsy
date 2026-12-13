// MCP Streamable HTTP 本地服务端（基于 `dart:io` `HttpServer`）。
//
// 职责边界：
// - 在本机回环地址（默认 `127.0.0.1`）或可选局域网地址（`0.0.0.0`）上监听
//   `/mcp` 端点，承载 MCP Streamable HTTP 协议；
// - 强制执行三重安全校验：Host/Origin DNS Rebinding 防护、常量时间 Bearer
//   Token 鉴权、以及请求体大小上限（2 MiB）；
// - `POST /mcp` 转发给 [McpProtocolHandler] 并返回 JSON-RPC 2.0 响应；
//   `DELETE /mcp` 终止会话；`GET /mcp` 按规范返回 405（本服务无服务端主动推送）。

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'mcp_config.dart';
import 'mcp_protocol.dart';

class McpHttpServer {
  McpHttpServer({
    required this.handler,
    required this.tokenProvider,
    this.maxBodyBytes = 2 * 1024 * 1024,
  });

  final McpProtocolHandler handler;

  /// 动态读取最新访问令牌，便于用户在运行期重置令牌而不必重建监听套接字。
  final String Function() tokenProvider;

  /// 请求体大小上限（默认 2 MiB）。
  final int maxBodyBytes;

  HttpServer? _server;
  bool _allowLan = false;
  int? _boundPort;

  bool get isRunning => _server != null;
  int? get boundPort => _boundPort;
  bool get allowLan => _allowLan;

  /// 启动监听；若已在运行则先关闭旧监听。
  Future<int> start({
    required int port,
    required bool allowLan,
    InternetAddress? bindAddressOverride,
  }) async {
    await stop();
    final address =
        bindAddressOverride ??
        (allowLan ? InternetAddress.anyIPv4 : InternetAddress.loopbackIPv4);
    final server = await HttpServer.bind(address, port);
    _server = server;
    _allowLan = allowLan;
    _boundPort = server.port;
    server.listen(
      (HttpRequest request) => unawaited(_handleRequest(request)),
      onError: (Object _) {},
    );
    return server.port;
  }

  /// 停止监听并释放会话状态。
  Future<void> stop() async {
    final server = _server;
    _server = null;
    _boundPort = null;
    handler.clearSessions();
    if (server != null) {
      await server.close(force: true);
    }
  }

  Future<void> _handleRequest(HttpRequest request) async {
    final response = request.response;
    try {
      final path = request.uri.path;
      if (path != McpConfig.endpointPath &&
          path != '${McpConfig.endpointPath}/') {
        await _writeJson(response, HttpStatus.notFound, const <String, Object?>{
          'error': 'Not found. Use ${McpConfig.endpointPath}.',
        });
        return;
      }

      // 1. Host 头校验：仅本机模式禁止非回环 Host（防 DNS Rebinding）。
      final hostHeader = request.headers.value(HttpHeaders.hostHeader);
      if (!_allowLan &&
          hostHeader != null &&
          !_isLoopbackHost(_stripPort(hostHeader))) {
        await _writeJson(
          response,
          HttpStatus.forbidden,
          const <String, Object?>{'error': 'Forbidden host.'},
        );
        return;
      }

      // 2. Origin 头校验：存在 Origin 时只放行本机或（开启局域网时的）私有网段来源。
      final origin = request.headers.value('origin');
      if (origin != null && !_isAllowedOrigin(origin, allowLan: _allowLan)) {
        await _writeJson(
          response,
          HttpStatus.forbidden,
          const <String, Object?>{'error': 'Forbidden origin.'},
        );
        return;
      }
      if (origin != null) {
        _setCorsHeaders(response, origin);
      }

      if (request.method == 'OPTIONS') {
        response.statusCode = HttpStatus.noContent;
        await response.close();
        return;
      }

      // 3. Bearer Token 常量时间校验（令牌为空一律拒绝）。
      final expectedToken = tokenProvider().trim();
      final suppliedToken = _extractBearerToken(
        request.headers.value(HttpHeaders.authorizationHeader),
      );
      if (expectedToken.isEmpty ||
          suppliedToken == null ||
          !_constantTimeEquals(expectedToken, suppliedToken)) {
        response.headers.set(
          HttpHeaders.wwwAuthenticateHeader,
          'Bearer realm="Jotsy MCP"',
        );
        await _writeJson(
          response,
          HttpStatus.unauthorized,
          const <String, Object?>{'error': 'Invalid or missing bearer token.'},
        );
        return;
      }

      switch (request.method) {
        case 'POST':
          await _handlePost(request, response);
          return;
        case 'DELETE':
          final sessionId = request.headers.value('mcp-session-id')?.trim();
          final deleted = handler.deleteSession(sessionId);
          response.statusCode = deleted
              ? HttpStatus.noContent
              : HttpStatus.notFound;
          await response.close();
          return;
        case 'GET':
          response.headers.set(
            HttpHeaders.allowHeader,
            'POST, DELETE, OPTIONS',
          );
          await _writeJson(
            response,
            HttpStatus.methodNotAllowed,
            const <String, Object?>{
              'error': 'Server-initiated SSE stream is not enabled; use POST.',
            },
          );
          return;
        default:
          response.headers.set(
            HttpHeaders.allowHeader,
            'POST, DELETE, OPTIONS',
          );
          await _writeJson(
            response,
            HttpStatus.methodNotAllowed,
            const <String, Object?>{'error': 'Method not allowed.'},
          );
          return;
      }
    } catch (_) {
      try {
        response.statusCode = HttpStatus.internalServerError;
        await response.close();
      } catch (_) {}
    }
  }

  Future<void> _handlePost(HttpRequest request, HttpResponse response) async {
    final String bodyText;
    try {
      bodyText = await _readBodyLimited(request, maxBodyBytes);
    } on _PayloadTooLargeException {
      await _writeJson(
        response,
        HttpStatus.requestEntityTooLarge,
        const <String, Object?>{'error': 'Request payload too large.'},
      );
      return;
    } on FormatException {
      await _writeJson(response, HttpStatus.badRequest, const <String, Object?>{
        'error': 'Request body must be valid UTF-8.',
      });
      return;
    }

    final outcome = await handler.handleRawJson(
      bodyText,
      sessionIdHeader: request.headers.value('mcp-session-id'),
      protocolVersionHeader: request.headers.value('mcp-protocol-version'),
    );
    if (outcome.sessionId case final sid?) {
      response.headers.set('Mcp-Session-Id', sid);
    }
    if (outcome.protocolVersion case final version?) {
      response.headers.set('MCP-Protocol-Version', version);
    }
    if (outcome.body == null) {
      response.statusCode = outcome.statusCode;
      await response.close();
      return;
    }
    await _writeJson(response, outcome.statusCode, outcome.body!);
  }

  static void _setCorsHeaders(HttpResponse response, String origin) {
    response.headers
      ..set('Access-Control-Allow-Origin', origin)
      ..set('Vary', 'Origin')
      ..set('Access-Control-Allow-Methods', 'POST, DELETE, OPTIONS')
      ..set(
        'Access-Control-Allow-Headers',
        'Authorization, Content-Type, Accept, Mcp-Session-Id, MCP-Protocol-Version',
      )
      ..set(
        'Access-Control-Expose-Headers',
        'Mcp-Session-Id, MCP-Protocol-Version',
      );
  }

  static Future<void> _writeJson(
    HttpResponse response,
    int statusCode,
    Object body,
  ) async {
    final encoded = utf8.encode(jsonEncode(body));
    response
      ..statusCode = statusCode
      ..headers.contentType = ContentType(
        'application',
        'json',
        charset: 'utf-8',
      )
      ..headers.contentLength = encoded.length
      ..add(encoded);
    await response.close();
  }

  static Future<String> _readBodyLimited(
    HttpRequest request,
    int maxBytes,
  ) async {
    final declared = request.contentLength;
    if (declared > maxBytes) {
      throw const _PayloadTooLargeException();
    }
    final builder = BytesBuilder(copy: false);
    var total = 0;
    await for (final chunk in request) {
      total += chunk.length;
      if (total > maxBytes) {
        throw const _PayloadTooLargeException();
      }
      builder.add(chunk);
    }
    return utf8.decode(builder.takeBytes());
  }

  static String? _extractBearerToken(String? header) {
    if (header == null) return null;
    final trimmed = header.trim();
    if (trimmed.length < 8) return null;
    final prefix = trimmed.substring(0, 7).toLowerCase();
    if (prefix != 'bearer ') return null;
    final token = trimmed.substring(7).trim();
    return token.isEmpty ? null : token;
  }

  /// 常量时间字节比较，避免通过响应时延推测 Bearer Token。
  static bool _constantTimeEquals(String a, String b) {
    final bytesA = utf8.encode(a);
    final bytesB = utf8.encode(b);
    var diff = bytesA.length ^ bytesB.length;
    final len = bytesA.length < bytesB.length ? bytesA.length : bytesB.length;
    for (var i = 0; i < len; i++) {
      diff |= bytesA[i] ^ bytesB[i];
    }
    return diff == 0;
  }

  static String _stripPort(String hostHeader) {
    final trimmed = hostHeader.trim().toLowerCase();
    if (trimmed.startsWith('[')) {
      final close = trimmed.indexOf(']');
      return close > 1 ? trimmed.substring(1, close) : trimmed;
    }
    final colon = trimmed.lastIndexOf(':');
    return colon > 0 ? trimmed.substring(0, colon) : trimmed;
  }

  static bool _isLoopbackHost(String host) =>
      host == 'localhost' || host == '127.0.0.1' || host == '::1';

  static bool _isAllowedOrigin(String rawOrigin, {required bool allowLan}) {
    final uri = Uri.tryParse(rawOrigin);
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) return false;
    final scheme = uri.scheme.toLowerCase();
    if (scheme != 'http' && scheme != 'https') return false;
    final host = uri.host.toLowerCase();
    if (_isLoopbackHost(host)) return true;
    if (!allowLan) return false;
    if (host.endsWith('.local')) return true;
    return _isPrivateIpv4(host);
  }

  static bool _isPrivateIpv4(String host) {
    final parts = host.split('.');
    if (parts.length != 4) return false;
    final octets = <int>[];
    for (final part in parts) {
      final value = int.tryParse(part);
      if (value == null || value < 0 || value > 255) return false;
      octets.add(value);
    }
    final a = octets[0];
    final b = octets[1];
    if (a == 10) return true;
    if (a == 172 && b >= 16 && b <= 31) return true;
    if (a == 192 && b == 168) return true;
    if (a == 169 && b == 254) return true;
    return false;
  }
}

class _PayloadTooLargeException implements Exception {
  const _PayloadTooLargeException();
}
