import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/services/app_features.dart';
import 'package:node_diary/core/services/app_service.dart';
import 'package:node_diary/core/services/editing_session_registry.dart';
import 'package:node_diary/core/services/http_cancel_token.dart';
import 'package:node_diary/core/services/mcp/mcp_config.dart';
import 'package:node_diary/core/services/mcp/mcp_http_server.dart';
import 'package:node_diary/core/services/mcp/mcp_protocol.dart';
import 'package:node_diary/core/services/settings_service.dart';
import 'package:node_diary/ui/ai/models/ai_guide.dart';
import 'package:node_diary/ui/ai/models/ai_preferences.dart';
import 'package:node_diary/ui/ai/models/ai_privacy_options.dart';
import 'package:node_diary/ui/ai/providers/ai_providers.dart';
import 'package:node_diary/ui/ai/tools/ai_tool_registry.dart';
import 'package:node_diary/ui/mcp/controllers/mcp_tool_executor.dart';
import 'package:node_diary/ui/mcp/models/mcp_call_record.dart';
import 'package:node_diary/ui/settings/providers/app_features_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;
  late SettingsService settings;
  late ProviderContainer container;

  setUpAll(() async {
    await initializeDateFormatting('zh');
    await initializeDateFormatting('en');
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    settings = await SettingsService.create();
    await settings.setAppLocaleCode('zh');
    db = AppDatabase.forTesting(NativeDatabase.memory());
    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        settingsServiceProvider.overrideWith((ref) async => settings),
      ],
    );
    await container.read(settingsServiceProvider.future);
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  McpSession statefulSession([String id = 'sess-1']) => McpSession(
    id: id,
    protocolVersion: kLatestMcpProtocolVersion,
    createdAt: DateTime(2026, 11, 8, 10),
    clientName: 'Claude',
  );

  Map<String, Object?> decodeText(McpToolCallResult result) {
    final text = (result.content.first as McpTextContent).text;
    return (jsonDecode(text) as Map).cast<String, Object?>();
  }

  test(
    'exposes exact same built-in tool registry gated by features and MCP permissions, independent of AppFeatures.ai',
    () async {
      // 内置 AI 助手关闭，仅打开 MCP。
      await saveAppFeatures(
        settings,
        AppFeatures.defaults.copyWith(ai: false, mcp: true, todos: true),
      );
      var config = const McpConfig(
        enabled: true,
        token: 'jotsy_mcp_test',
        allowWrites: false,
        allowDeletes: false,
        allowImages: true,
      );
      final executor = McpToolExecutor(
        container: container,
        configProvider: () => config,
        guideLoader: (_) async => AiGuideCatalog.empty,
      );
      final session = statefulSession();

      // 默认只读：只暴露只读与前往类工具，不含写与删。
      final readOnlyDefs = await executor.listTools(session);
      final readOnlyNames = readOnlyDefs.map((t) => t.name).toList();
      expect(
        readOnlyNames,
        containsAll([
          'get_app_context',
          'search_diaries',
          'read_diaries',
          'list_todos',
          'view_images',
          'open_page',
        ]),
      );
      expect(readOnlyNames, isNot(contains('create_diary')));
      expect(readOnlyNames, isNot(contains('trash_diaries')));
      expect(readOnlyNames, isNot(contains('delete_todos')));
      expect(readOnlyDefs.every((t) => t.annotations!.readOnlyHint), isTrue);

      // 开放写入：出现写工具，仍不出现删除类工具。
      config = config.copyWith(allowWrites: true);
      final writeDefs = await executor.listTools(session);
      final writeNames = writeDefs.map((t) => t.name).toList();
      expect(
        writeNames,
        containsAll(['create_diary', 'edit_diary', 'create_todo']),
      );
      expect(writeNames, isNot(contains('trash_diaries')));
      expect(writeNames, isNot(contains('delete_todos')));

      // 开放删除：全套非记忆内置工具与 aiTools 顺序一致。
      config = config.copyWith(allowDeletes: true);
      final allDefs = await executor.listTools(session);
      final env = executor.currentEnv();
      final expectedOrder = [
        for (final tool in aiTools)
          if (tool.isAvailable(env)) tool.name,
      ];
      expect(allDefs.map((t) => t.name).toList(), expectedOrder);
      expect(
        allDefs
            .firstWhere((t) => t.name == 'trash_diaries')
            .annotations!
            .destructiveHint,
        isTrue,
      );

      // 关掉看图开关：隐藏 view_images。
      config = config.copyWith(allowImages: false);
      final noVision = await executor.listTools(session);
      expect(noVision.map((t) => t.name), isNot(contains('view_images')));
    },
  );

  test(
    'enforces privacy boundaries, session D-refs, write/delete gates, editor lock, and undo records',
    () async {
      await saveAppFeatures(
        settings,
        AppFeatures.defaults.copyWith(ai: false, mcp: true),
      );
      final publicId = await db.createDiary(
        title: '海边散步',
        contentDocJson: '',
        contentText: '傍晚微风很舒服',
        metadataJson: '{}',
        createdAtOverride: DateTime(2026, 11, 1, 18),
      );
      final privateId = await db.createDiary(
        title: '私密日记',
        contentDocJson: '',
        contentText: '海边秘密',
        metadataJson: '{}',
        createdAtOverride: DateTime(2026, 11, 2, 18),
      );
      final hiddenNb = await db.createNotebook(
        name: '秘密本',
        visibility: NotebookVisibility.hidden,
      );
      await db.addDiariesToNotebook(hiddenNb, [privateId]);

      final excludedTag = await db.createTag(name: '隐私标签', color: 0xFF000000);
      final excludedDiaryId = await db.createDiary(
        title: '排除日记',
        contentDocJson: '',
        contentText: '海边排除',
        metadataJson: '{}',
        tagIds: [excludedTag],
        createdAtOverride: DateTime(2026, 11, 3, 18),
      );
      await saveAiPreferences(
        settings,
        const AiPreferences(
          privacy: AiPrivacyOptions(excludedTagNames: {'隐私标签'}),
        ),
      );

      var config = const McpConfig(enabled: true, token: 'tok');
      final recorded = <McpCallRecord>[];
      final executor = McpToolExecutor(
        container: container,
        configProvider: () => config,
        onCallRecorded: recorded.add,
        guideLoader: (_) async => AiGuideCatalog(const <AiGuideArticle>[
          AiGuideArticle(
            id: 'mcp',
            title: 'MCP 服务',
            summary: '本地 MCP 说明',
            body: '通过设置打开 MCP 服务。',
          ),
        ]),
      );
      final session = statefulSession();
      executor.onSessionCreated(session);

      // 1. 搜索只能搜到公开日记，私密与排除标签一律屏蔽。
      final search = await executor.callTool(
        session: session,
        name: 'search_diaries',
        arguments: const {'query': '海边'},
        cancelToken: HttpCancelToken(),
      );
      expect(search.isError, isFalse);
      final diaries = (decodeText(search)['diaries']! as List).cast<Map>();
      expect(diaries.map((d) => d['id']), [publicId]);
      expect(diaries.single['ref'], 'D1');

      // 2. 同一会话用 D1 直接读取公开日记，同时尝试读私密与排除日记都被拒绝。
      final read = await executor.callTool(
        session: session,
        name: 'read_diaries',
        arguments: {
          'ids': ['D1', privateId, excludedDiaryId],
        },
        cancelToken: HttpCancelToken(),
      );
      expect(read.isError, isFalse);
      final readList = (decodeText(read)['diaries']! as List).cast<Map>();
      expect(readList[0]['text'], contains('傍晚微风'));
      expect(readList[1]['error'], contains('private'));
      expect(readList[2]['error'], contains('private'));

      // 3. 写权限关闭时直接调用 create_diary 返回错误。
      final deniedWrite = await executor.callTool(
        session: session,
        name: 'create_diary',
        arguments: const {'title': '新日记', 'body': '正文'},
        cancelToken: HttpCancelToken(),
      );
      expect(deniedWrite.isError, isTrue);
      expect(decodeText(deniedWrite)['error'], contains('write permission'));

      // 4. 打开写权限：编辑页占用时拒绝写入，释放后写入成功并带撤销载荷。
      config = config.copyWith(allowWrites: true);
      final activeEditor = EditingSessionRegistry.instance.beginEditing(
        'edit-page',
      );
      final blocked = await executor.callTool(
        session: session,
        name: 'create_diary',
        arguments: const {'title': '冲突日记', 'body': '不应写入'},
        cancelToken: HttpCancelToken(),
      );
      activeEditor.end();
      expect(blocked.isError, isTrue);
      expect(decodeText(blocked)['error'], contains('editing'));

      final created = await executor.callTool(
        session: session,
        name: 'create_diary',
        arguments: const {'title': 'MCP 新建', 'body': '来自外部客户端'},
        cancelToken: HttpCancelToken(),
      );
      expect(created.isError, isFalse);
      final createdId = decodeText(created)['id'] as String;
      final createdRecord = recorded.last;
      expect(createdRecord.canUndo, isTrue);
      expect(createdRecord.clientName, 'Claude');

      // 5. 并发 3 个写入请求经串行队列全部成功。
      final concurrent = await Future.wait(<Future<McpToolCallResult>>[
        for (var i = 1; i <= 3; i++)
          executor.callTool(
            session: session,
            name: 'create_diary',
            arguments: {'title': '并发 $i', 'body': '内容 $i'},
            cancelToken: HttpCancelToken(),
          ),
      ]);
      expect(concurrent.every((r) => !r.isError), isTrue);

      // 6. 删权限未开时拒绝 trash_diaries，打开后成功。
      final deniedDelete = await executor.callTool(
        session: session,
        name: 'trash_diaries',
        arguments: {
          'ids': [createdId],
        },
        cancelToken: HttpCancelToken(),
      );
      expect(deniedDelete.isError, isTrue);
      expect(decodeText(deniedDelete)['error'], contains('delete permission'));

      config = config.copyWith(allowDeletes: true);
      final trashed = await executor.callTool(
        session: session,
        name: 'trash_diaries',
        arguments: {
          'ids': [createdId],
        },
        cancelToken: HttpCancelToken(),
      );
      expect(trashed.isError, isFalse);
      expect(
        (await db.getDiariesByDiaryIds([createdId]))[createdId]?.deletedAt,
        isNotNull,
      );

      // 7. 通过工具的 undo 恢复刚刚的删除。
      await aiToolByName('trash_diaries')!.undo(container, recorded.last.undo!);
      expect(
        (await db.getDiariesByDiaryIds([createdId]))[createdId]?.deletedAt,
        isNull,
      );

      // 8. read_guide 可读指南，instructions 带指南目录。
      final guideCall = await executor.callTool(
        session: session,
        name: 'read_guide',
        arguments: const {
          'ids': ['mcp'],
        },
        cancelToken: HttpCancelToken(),
      );
      expect(guideCall.isError, isFalse);
      expect(jsonEncode(decodeText(guideCall)), contains('MCP 服务'));
      final instructions = await executor.buildInstructions();
      expect(instructions, contains('- mcp: MCP 服务'));
    },
  );

  test(
    'end-to-end HTTP MCP call creates and searches diaries through McpHttpServer',
    () async {
      await saveAppFeatures(
        settings,
        AppFeatures.defaults.copyWith(ai: false, mcp: true),
      );
      const config = McpConfig(
        enabled: true,
        token: 'jotsy_mcp_e2e_token',
        allowWrites: true,
      );
      final executor = McpToolExecutor(
        container: container,
        configProvider: () => config,
        guideLoader: (_) async => AiGuideCatalog.empty,
      );
      final handler = McpProtocolHandler(backend: executor);
      final server = McpHttpServer(
        handler: handler,
        tokenProvider: () => config.token,
      );
      final port = await server.start(port: 0, allowLan: false);
      // 绕过 TestWidgetsFlutterBinding 注入的假 HttpOverrides，直连本机回环测试服务端。
      final client = HttpOverrides.runWithHttpOverrides(
        () => HttpClient(),
        _RealHttpOverrides(),
      );
      addTearDown(() async {
        client.close(force: true);
        await server.stop();
      });

      Future<({Map<String, Object?> json, String? sessionId})> post(
        Map<String, Object?> payload, {
        String? sessionId,
      }) async {
        final req = await client.post('127.0.0.1', port, '/mcp');
        req.headers.set(
          HttpHeaders.authorizationHeader,
          'Bearer ${config.token}',
        );
        req.headers.contentType = ContentType.json;
        if (sessionId != null) req.headers.set('Mcp-Session-Id', sessionId);
        req.write(jsonEncode(payload));
        final res = await req.close();
        expect(res.statusCode, HttpStatus.ok);
        final body = await utf8.decodeStream(res);
        return (
          json: (jsonDecode(body) as Map).cast<String, Object?>(),
          sessionId: res.headers.value('mcp-session-id'),
        );
      }

      final init = await post(const {
        'jsonrpc': '2.0',
        'id': 1,
        'method': 'initialize',
        'params': {
          'protocolVersion': '2025-06-18',
          'clientInfo': {'name': 'E2E'},
        },
      });
      final sid = init.sessionId!;

      final created = await post(const {
        'jsonrpc': '2.0',
        'id': 2,
        'method': 'tools/call',
        'params': {
          'name': 'create_diary',
          'arguments': {'title': '端到端日记', 'body': '通过 HTTP MCP 写入'},
        },
      }, sessionId: sid);
      final createText =
          (((created.json['result'] as Map)['content'] as List).first
                  as Map)['text']
              as String;
      final createdId = (jsonDecode(createText) as Map)['id'] as String;

      final searched = await post(const {
        'jsonrpc': '2.0',
        'id': 3,
        'method': 'tools/call',
        'params': {
          'name': 'search_diaries',
          'arguments': {'query': 'HTTP MCP'},
        },
      }, sessionId: sid);
      final searchText =
          (((searched.json['result'] as Map)['content'] as List).first
                  as Map)['text']
              as String;
      final diaries = ((jsonDecode(searchText) as Map)['diaries'] as List)
          .cast<Map>();
      expect(diaries.map((d) => d['id']), [createdId]);
    },
  );
}

class _RealHttpOverrides extends HttpOverrides {}
