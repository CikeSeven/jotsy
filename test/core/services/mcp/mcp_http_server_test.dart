import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/services/http_cancel_token.dart';
import 'package:node_diary/core/services/mcp/mcp_config.dart';
import 'package:node_diary/core/services/mcp/mcp_config_store.dart';
import 'package:node_diary/core/services/mcp/mcp_http_server.dart';
import 'package:node_diary/core/services/mcp/mcp_protocol.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeBackend implements McpToolBackend {
  final List<String> createdSessions = <String>[];
  final List<String> closedSessions = <String>[];
  Completer<void>? blockNextCall;
  bool lastCallCancelled = false;

  @override
  String get serverVersion => '1.7.0';

  @override
  Future<String?> buildInstructions() async => 'Use Jotsy MCP tools carefully.';

  @override
  Future<List<McpToolDefinition>> listTools(McpSession session) async =>
      const <McpToolDefinition>[
        McpToolDefinition(
          name: 'echo_tool',
          description: 'Echoes text back.',
          inputSchema: <String, Object?>{
            'type': 'object',
            'properties': <String, Object?>{
              'text': <String, Object?>{'type': 'string'},
            },
            'required': <String>['text'],
          },
          annotations: McpToolAnnotations(
            readOnlyHint: true,
            destructiveHint: false,
            idempotentHint: true,
          ),
        ),
        McpToolDefinition(
          name: 'photo_tool',
          description: 'Returns text and image content.',
          inputSchema: <String, Object?>{
            'type': 'object',
            'properties': <String, Object?>{},
          },
        ),
      ];

  @override
  Future<McpToolCallResult> callTool({
    required McpSession session,
    required String name,
    required Map<String, Object?> arguments,
    required HttpCancelToken cancelToken,
  }) async {
    if (blockNextCall case final blocker?) {
      blockNextCall = null;
      await Future.any<void>(<Future<void>>[
        blocker.future,
        cancelToken.whenCancelled,
      ]);
      lastCallCancelled = cancelToken.isCancelled;
      if (cancelToken.isCancelled) {
        return McpToolCallResult.error('cancelled');
      }
    }
    if (name == 'echo_tool') {
      return McpToolCallResult.text(
        jsonEncode(<String, Object?>{
          'echo': arguments['text'],
          'client': session.clientName,
        }),
      );
    }
    if (name == 'photo_tool') {
      return const McpToolCallResult(
        content: <McpContentBlock>[
          McpTextContent('{"attached":["D1#1"]}'),
          McpImageContent(data: 'AQID', mimeType: 'image/jpeg'),
        ],
      );
    }
    return McpToolCallResult.error('Unknown tool `$name`.');
  }

  @override
  void onSessionCreated(McpSession session) {
    if (session.id case final id?) createdSessions.add(id);
  }

  @override
  void onSessionClosed(String sessionId) {
    closedSessions.add(sessionId);
  }
}

void main() {
  group('McpConfig', () {
    test('defaults to safe read-only localhost configuration', () {
      expect(McpConfig.defaults.enabled, isFalse);
      expect(McpConfig.defaults.port, McpConfig.defaultPort);
      expect(McpConfig.defaults.allowLan, isFalse);
      expect(McpConfig.defaults.allowWrites, isFalse);
      expect(McpConfig.defaults.allowDeletes, isFalse);
      expect(McpConfig.defaults.allowImages, isTrue);
    });

    test('decodes tolerantly and ignores invalid fields', () {
      final parsed = McpConfig.decode(
        jsonEncode(<String, Object?>{
          'enabled': true,
          'port': 80,
          'token': 'jotsy_mcp_secret1234',
          'allowLan': 'yes',
          'allowWrites': true,
          'allowDeletes': true,
          'allowImages': false,
        }),
      );
      expect(parsed.enabled, isTrue);
      expect(parsed.port, McpConfig.defaultPort);
      expect(parsed.token, 'jotsy_mcp_secret1234');
      expect(parsed.allowLan, isFalse);
      expect(parsed.allowWrites, isTrue);
      expect(parsed.allowDeletes, isTrue);
      expect(parsed.allowImages, isFalse);
      expect(parsed.maskedToken, 'jotsy_mcp_••••••••1234');
    });

    test('builds standard JSON and Claude Code CLI snippets', () {
      const config = McpConfig(port: 40001, token: 'jotsy_mcp_tok');
      final decoded = jsonDecode(config.standardClientJson()) as Map;
      final server = (decoded['mcpServers'] as Map)['jotsy'] as Map;
      expect(server['type'], 'http');
      expect(server['url'], 'http://127.0.0.1:40001/mcp');
      expect(
        (server['headers'] as Map)['Authorization'],
        'Bearer jotsy_mcp_tok',
      );
      expect(
        config.claudeCodeCommand(),
        contains('http://127.0.0.1:40001/mcp'),
      );
      expect(
        config.claudeCodeCommand(),
        contains('Authorization: Bearer jotsy_mcp_tok'),
      );
    });
  });

  group('McpConfigStore', () {
    test('persists generated token and rotates cleanly', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final store = await McpConfigStore.create();
      addTearDown(store.dispose);

      expect(store.config.hasToken, isFalse);
      final ensured = await store.ensureToken();
      expect(ensured.token, startsWith(McpConfig.tokenPrefix));
      expect(ensured.token.length, greaterThan(40));

      final same = await store.ensureToken();
      expect(same.token, ensured.token);

      final rotated = await store.regenerateToken();
      expect(rotated.token, isNot(ensured.token));
      expect(rotated.token, startsWith(McpConfig.tokenPrefix));
    });
  });

  group('McpHttpServer & McpProtocolHandler', () {
    late _FakeBackend backend;
    late McpProtocolHandler handler;
    late McpHttpServer server;
    late String token;
    late int port;
    late HttpClient client;

    setUp(() async {
      backend = _FakeBackend();
      token = McpConfig.generateToken();
      handler = McpProtocolHandler(backend: backend);
      server = McpHttpServer(
        handler: handler,
        tokenProvider: () => token,
        maxBodyBytes: 1024,
      );
      port = await server.start(port: 0, allowLan: false);
      client = HttpClient();
    });

    tearDown(() async {
      client.close(force: true);
      await server.stop();
    });

    Future<({int status, HttpHeaders headers, String body})> send({
      String method = 'POST',
      String path = '/mcp',
      String? authToken,
      bool omitAuth = false,
      String? sessionId,
      String? origin,
      String? hostOverride,
      Object? jsonBody,
      String? rawBody,
    }) async {
      final request = await client.open(method, '127.0.0.1', port, path);
      if (hostOverride != null) {
        request.headers.set(HttpHeaders.hostHeader, hostOverride);
      }
      if (origin != null) {
        request.headers.set('origin', origin);
      }
      if (!omitAuth) {
        request.headers.set(
          HttpHeaders.authorizationHeader,
          'Bearer ${authToken ?? token}',
        );
      }
      if (sessionId != null) {
        request.headers.set('Mcp-Session-Id', sessionId);
      }
      if (jsonBody != null || rawBody != null) {
        request.headers.contentType = ContentType.json;
        request.write(rawBody ?? jsonEncode(jsonBody));
      }
      final response = await request.close();
      final body = await utf8.decodeStream(response);
      return (
        status: response.statusCode,
        headers: response.headers,
        body: body,
      );
    }

    test(
      'enforces bearer token, host/origin DNS rebinding guards, and body limit',
      () async {
        // 缺令牌 / 错令牌 -> 401。
        final noAuth = await send(
          omitAuth: true,
          jsonBody: {'jsonrpc': '2.0', 'id': 1, 'method': 'ping'},
        );
        expect(noAuth.status, HttpStatus.unauthorized);
        expect(
          noAuth.headers.value(HttpHeaders.wwwAuthenticateHeader),
          contains('Bearer'),
        );

        final badAuth = await send(
          authToken: 'wrong-token',
          jsonBody: {'jsonrpc': '2.0', 'id': 1, 'method': 'ping'},
        );
        expect(badAuth.status, HttpStatus.unauthorized);

        // 非回环 Host / 跨站 Origin -> 403。
        final badHost = await send(
          hostOverride: 'evil.example:38472',
          jsonBody: {'jsonrpc': '2.0', 'id': 1, 'method': 'ping'},
        );
        expect(badHost.status, HttpStatus.forbidden);

        final badOrigin = await send(
          origin: 'https://evil.example',
          jsonBody: {'jsonrpc': '2.0', 'id': 1, 'method': 'ping'},
        );
        expect(badOrigin.status, HttpStatus.forbidden);

        // 合法回环 Origin 的 OPTIONS 预检 -> 204 + CORS 头。
        final preflight = await send(
          method: 'OPTIONS',
          origin: 'http://localhost:5173',
          omitAuth: true,
        );
        expect(preflight.status, HttpStatus.noContent);
        expect(
          preflight.headers.value('access-control-allow-origin'),
          'http://localhost:5173',
        );

        // GET -> 405；错误路径 -> 404；超大请求体 -> 413。
        final getResp = await send(method: 'GET');
        expect(getResp.status, HttpStatus.methodNotAllowed);

        final wrongPath = await send(
          path: '/other',
          jsonBody: {'jsonrpc': '2.0', 'id': 1, 'method': 'ping'},
        );
        expect(wrongPath.status, HttpStatus.notFound);

        final oversized = await send(rawBody: 'a' * 2048);
        expect(oversized.status, HttpStatus.requestEntityTooLarge);
      },
    );

    test('runs full MCP Streamable HTTP session lifecycle', () async {
      // 1. initialize
      final init = await send(
        jsonBody: <String, Object?>{
          'jsonrpc': '2.0',
          'id': 1,
          'method': 'initialize',
          'params': <String, Object?>{
            'protocolVersion': '2025-03-26',
            'clientInfo': <String, Object?>{'name': 'Cursor', 'version': '1.0'},
          },
        },
      );
      expect(init.status, HttpStatus.ok);
      final sessionId = init.headers.value('mcp-session-id');
      expect(sessionId, isNotNull);
      expect(backend.createdSessions, [sessionId]);
      final initJson = jsonDecode(init.body) as Map;
      final initResult = initJson['result'] as Map;
      expect(initResult['protocolVersion'], '2025-03-26');
      expect((initResult['serverInfo'] as Map)['name'], 'jotsy');
      expect(initResult['instructions'], contains('Jotsy'));

      // 2. notifications/initialized -> 202 Accepted
      final notified = await send(
        sessionId: sessionId,
        jsonBody: const <String, Object?>{
          'jsonrpc': '2.0',
          'method': 'notifications/initialized',
        },
      );
      expect(notified.status, HttpStatus.accepted);
      expect(notified.body, isEmpty);

      // 3. tools/list
      final listed = await send(
        sessionId: sessionId,
        jsonBody: const <String, Object?>{
          'jsonrpc': '2.0',
          'id': 2,
          'method': 'tools/list',
        },
      );
      expect(listed.status, HttpStatus.ok);
      final tools =
          ((jsonDecode(listed.body) as Map)['result'] as Map)['tools'] as List;
      expect(tools.map((t) => (t as Map)['name']), ['echo_tool', 'photo_tool']);
      expect(
        ((tools.first as Map)['annotations'] as Map)['readOnlyHint'],
        isTrue,
      );

      // 4. tools/call (text + image)
      final called = await send(
        sessionId: sessionId,
        jsonBody: const <String, Object?>{
          'jsonrpc': '2.0',
          'id': 3,
          'method': 'tools/call',
          'params': <String, Object?>{
            'name': 'echo_tool',
            'arguments': <String, Object?>{'text': 'hello'},
          },
        },
      );
      final callResult = (jsonDecode(called.body) as Map)['result'] as Map;
      final textBlock =
          ((callResult['content'] as List).first as Map)['text'] as String;
      expect(jsonDecode(textBlock), {'echo': 'hello', 'client': 'Cursor'});

      final photo = await send(
        sessionId: sessionId,
        jsonBody: const <String, Object?>{
          'jsonrpc': '2.0',
          'id': 4,
          'method': 'tools/call',
          'params': <String, Object?>{'name': 'photo_tool'},
        },
      );
      final photoContent =
          ((jsonDecode(photo.body) as Map)['result'] as Map)['content'] as List;
      expect(photoContent, hasLength(2));
      expect((photoContent[1] as Map)['type'], 'image');
      expect((photoContent[1] as Map)['mimeType'], 'image/jpeg');
      expect((photoContent[1] as Map)['data'], 'AQID');

      // 5. JSON-RPC batch
      final batch = await send(
        sessionId: sessionId,
        jsonBody: const <Object?>[
          <String, Object?>{'jsonrpc': '2.0', 'id': 'b1', 'method': 'ping'},
          <String, Object?>{
            'jsonrpc': '2.0',
            'method': 'notifications/initialized',
          },
          <String, Object?>{
            'jsonrpc': '2.0',
            'id': 'b2',
            'method': 'unknown_method',
          },
        ],
      );
      expect(batch.status, HttpStatus.ok);
      final batchList = jsonDecode(batch.body) as List;
      expect(batchList, hasLength(2));
      expect((batchList[0] as Map)['id'], 'b1');
      expect(
        ((batchList[1] as Map)['error'] as Map)['code'],
        JsonRpcErrorCode.methodNotFound,
      );

      // 6. DELETE /mcp terminates session; subsequent use returns 404.
      final deleted = await send(method: 'DELETE', sessionId: sessionId);
      expect(deleted.status, HttpStatus.noContent);
      expect(backend.closedSessions, [sessionId]);

      final afterDelete = await send(
        sessionId: sessionId,
        jsonBody: const <String, Object?>{
          'jsonrpc': '2.0',
          'id': 9,
          'method': 'ping',
        },
      );
      expect(afterDelete.status, HttpStatus.notFound);
    });

    test(
      'supports stateless requests, parse errors, and notifications/cancelled',
      () async {
        // 无 Mcp-Session-Id 的兼容调用仍可工作。
        final stateless = await send(
          jsonBody: const <String, Object?>{
            'jsonrpc': '2.0',
            'id': 1,
            'method': 'ping',
          },
        );
        expect(stateless.status, HttpStatus.ok);

        // 畸形 JSON 返回 -32700。
        final malformed = await send(rawBody: '{not json');
        expect(malformed.status, HttpStatus.ok);
        expect(
          ((jsonDecode(malformed.body) as Map)['error'] as Map)['code'],
          JsonRpcErrorCode.parseError,
        );

        // notifications/cancelled 取消进行中的工具调用。
        final init = await send(
          jsonBody: const <String, Object?>{
            'jsonrpc': '2.0',
            'id': 10,
            'method': 'initialize',
            'params': <String, Object?>{'protocolVersion': '2025-06-18'},
          },
        );
        final sid = init.headers.value('mcp-session-id')!;
        backend.blockNextCall = Completer<void>();
        final pendingCall = send(
          sessionId: sid,
          jsonBody: const <String, Object?>{
            'jsonrpc': '2.0',
            'id': 99,
            'method': 'tools/call',
            'params': <String, Object?>{
              'name': 'echo_tool',
              'arguments': <String, Object?>{'text': 'slow'},
            },
          },
        );
        await Future<void>.delayed(const Duration(milliseconds: 30));
        final cancel = await send(
          sessionId: sid,
          jsonBody: const <String, Object?>{
            'jsonrpc': '2.0',
            'method': 'notifications/cancelled',
            'params': <String, Object?>{'requestId': 99},
          },
        );
        expect(cancel.status, HttpStatus.accepted);
        final callRes = await pendingCall;
        expect(backend.lastCallCancelled, isTrue);
        expect(
          ((jsonDecode(callRes.body) as Map)['result'] as Map)['isError'],
          isTrue,
        );
      },
    );
  });
}
