import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:node_diary/core/services/app_features.dart';
import 'package:node_diary/core/services/http_cancel_token.dart';
import 'package:node_diary/core/services/mcp/mcp_config_store.dart';
import 'package:node_diary/core/services/mcp/mcp_http_server.dart';
import 'package:node_diary/core/services/mcp/mcp_protocol.dart';
import 'package:node_diary/ui/ai/models/ai_guide.dart';
import 'package:node_diary/ui/mcp/controllers/mcp_server_controller.dart';
import 'package:node_diary/ui/mcp/models/mcp_server_state.dart';
import 'package:node_diary/ui/mcp/pages/mcp_settings_page.dart';
import 'package:node_diary/ui/mcp/providers/mcp_providers.dart';
import 'package:node_diary/ui/settings/providers/app_features_provider.dart';

import '../../support/diary_drafts_harness.dart';
import '../../support/expressive_test_theme.dart';

class _FakeMcpHttpServer extends McpHttpServer {
  _FakeMcpHttpServer({
    required super.handler,
    required super.tokenProvider,
    this.failStart = false,
  });

  bool failStart;
  bool _running = false;
  int? _port;
  bool _allowLan = false;

  @override
  bool get isRunning => _running;

  @override
  int? get boundPort => _port;

  @override
  bool get allowLan => _allowLan;

  @override
  Future<int> start({
    required int port,
    required bool allowLan,
    InternetAddress? bindAddressOverride,
  }) async {
    if (failStart) {
      throw const SocketException('Address already in use');
    }
    _running = true;
    _port = port;
    _allowLan = allowLan;
    return port;
  }

  @override
  Future<void> stop() async {
    _running = false;
    _port = null;
    handler.clearSessions();
  }
}

void main() {
  Future<
    ({
      DiaryDraftsHarness harness,
      McpConfigStore store,
      McpServerController controller,
      _FakeMcpHttpServer fakeServer,
    })
  >
  pumpPage(
    WidgetTester tester, {
    ThemeMode themeMode = ThemeMode.light,
    bool failStart = false,
  }) async {
    final h = await DiaryDraftsHarness.create(tester);
    await saveAppFeatures(
      h.settings,
      AppFeatures.defaults.copyWith(mcp: true, ai: false),
    );
    final store = await McpConfigStore.create();
    addTearDown(store.dispose);
    late _FakeMcpHttpServer fakeServer;
    late McpServerController controller;
    await h.pump(
      Theme(
        data: expressiveTestTheme(
          themeMode == ThemeMode.dark ? Brightness.dark : Brightness.light,
        ),
        child: const McpSettingsPage(),
      ),
      overrides: [
        mcpConfigStoreProvider.overrideWith((ref) async => store),
        mcpServerControllerProvider.overrideWith((ref) {
          controller = McpServerController(
            container: ref.container,
            storeFuture: Future<McpConfigStore>.value(store),
            guideLoader: (_) async => AiGuideCatalog.empty,
            appVersionLoader: () async => '1.7.0',
            lanAddressesLoader: () async => const <String>['192.168.1.42'],
            serverFactory: (handler, tokenProvider) {
              fakeServer = _FakeMcpHttpServer(
                handler: handler,
                tokenProvider: tokenProvider,
                failStart: failStart,
              );
              return fakeServer;
            },
          );
          ref.onDispose(controller.dispose);
          return controller;
        }),
      ],
    );
    await tester.pumpAndSettle();
    return (
      harness: h,
      store: store,
      controller: controller,
      fakeServer: fakeServer,
    );
  }

  testWidgets(
    'renders cleanly in light and dark themes, toggles server, permissions, tools sheet, client config, port, and token',
    (tester) async {
      for (final mode in [ThemeMode.light, ThemeMode.dark]) {
        final ctx = await pumpPage(tester, themeMode: mode);
        final h = ctx.harness;
        final l10n = h.l10n;

        expect(tester.takeException(), isNull);
        expect(ctx.store.config.hasToken, isTrue);
        expect(find.text(l10n.mcpSettingsTitle), findsOneWidget);
        expect(find.text(l10n.mcpStatusStopped), findsOneWidget);

        // 打开总开关启动服务。
        await tester.tap(find.byType(Switch).first);
        await tester.pumpAndSettle();
        expect(ctx.controller.state.value.status, McpServerStatus.running);
        expect(find.text(l10n.mcpStatusRunning), findsOneWidget);

        if (mode == ThemeMode.light) {
          // 打开客户端配置面板并切换 JSON / Claude Code 命令。
          await tester.tap(find.text(l10n.mcpCopyClientConfig));
          await tester.pumpAndSettle();
          expect(find.text(l10n.mcpClientConfigTitle), findsOneWidget);
          expect(find.textContaining('"mcpServers"'), findsOneWidget);
          await tester.tap(find.text(l10n.mcpClientConfigCliTab));
          await tester.pumpAndSettle();
          expect(find.textContaining('claude mcp add'), findsOneWidget);
          Navigator.of(
            tester.element(find.text(l10n.mcpClientConfigTitle)),
          ).pop();
          await tester.pumpAndSettle();

          // 打开可用工具面板。
          final countBefore = ctx.controller.state.value.availableToolCount;
          await tester.tap(find.text(l10n.mcpViewTools(countBefore)));
          await tester.pumpAndSettle();
          expect(
            find.text(l10n.mcpToolsSheetTitle(countBefore)),
            findsOneWidget,
          );
          expect(find.text('search_diaries'), findsOneWidget);
          Navigator.of(
            tester.element(find.text(l10n.mcpToolsSheetTitle(countBefore))),
          ).pop();
          await tester.pumpAndSettle();

          // 打开“允许修改数据”后可用工具数上升。
          final allowWritesTile = find.widgetWithText(
            SwitchListTile,
            l10n.mcpAllowWritesTitle,
          );
          await Scrollable.ensureVisible(
            tester.element(allowWritesTile),
            alignment: 0.5,
          );
          await tester.pumpAndSettle();
          await tester.tap(allowWritesTile);
          await tester.pumpAndSettle();
          expect(ctx.store.config.allowWrites, isTrue);
          expect(
            ctx.controller.state.value.availableToolCount,
            greaterThan(countBefore),
          );

          // 修改端口：非法端口报错，合法端口生效。
          final portRow = find.text(l10n.mcpPortTitle);
          await Scrollable.ensureVisible(
            tester.element(portRow),
            alignment: 0.5,
          );
          await tester.pumpAndSettle();
          await tester.tap(portRow);
          await tester.pumpAndSettle();
          await tester.enterText(find.byType(TextField), '80');
          await tester.tap(find.text(l10n.commonConfirm));
          await tester.pumpAndSettle();
          expect(find.text(l10n.mcpPortInvalid), findsOneWidget);
          await tester.enterText(find.byType(TextField), '41234');
          await tester.tap(find.text(l10n.commonConfirm));
          await tester.pumpAndSettle();
          expect(ctx.store.config.port, 41234);

          // 重新生成令牌需确认并替换旧令牌。
          final oldToken = ctx.store.config.token;
          await tester.tap(find.byIcon(FontAwesomeIcons.arrowsRotate.data));
          await tester.pumpAndSettle();
          expect(
            find.text(l10n.mcpTokenRegenerateConfirmTitle),
            findsOneWidget,
          );
          await tester.tap(find.text(l10n.mcpTokenRegenerate));
          await tester.pumpAndSettle();
          expect(ctx.store.config.token, isNot(oldToken));
        }

        await h.unmount();
      }
    },
  );

  testWidgets('records MCP write calls and lets the user undo them in-place', (
    tester,
  ) async {
    final ctx = await pumpPage(tester);
    final h = ctx.harness;
    final l10n = h.l10n;

    await ctx.controller.setAllowWrites(true);
    await tester.pumpAndSettle();

    final session = McpSession(
      id: 'ui-sess',
      protocolVersion: kLatestMcpProtocolVersion,
      createdAt: DateTime(2026, 11, 8, 12),
      clientName: 'Cursor',
    );
    final res = await ctx.controller.executor.callTool(
      session: session,
      name: 'create_diary',
      arguments: const <String, Object?>{'title': '待撤销的日记', 'body': '外部写入内容'},
      cancelToken: HttpCancelToken(),
    );
    expect(res.isError, isFalse);
    await h.settle();
    await tester.pumpAndSettle();

    final undoButton = find.text(l10n.mcpActivityUndo);
    await tester.scrollUntilVisible(
      undoButton,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(undoButton, findsOneWidget);

    await tester.tap(undoButton);
    await h.settle();
    await tester.pumpAndSettle();

    expect(find.text(l10n.mcpActivityUndone), findsOneWidget);
    final createdId =
        ctx.controller.state.value.history.first.subjects.first.id;
    final remaining = await h.database.getActiveDiariesByIds([createdId]);
    expect(remaining, isEmpty);
    await h.unmount();
  });

  testWidgets('shows startup error banner and recovers on Retry', (
    tester,
  ) async {
    final ctx = await pumpPage(tester, failStart: true);
    final h = ctx.harness;
    final l10n = h.l10n;

    await tester.tap(find.byType(Switch).first);
    await tester.pumpAndSettle();
    expect(find.text(l10n.mcpStatusError), findsOneWidget);
    expect(find.textContaining('Address already in use'), findsOneWidget);

    ctx.fakeServer.failStart = false;
    await tester.tap(find.text(l10n.mcpRetryStart));
    await tester.pumpAndSettle();
    expect(find.text(l10n.mcpStatusRunning), findsOneWidget);
    await h.unmount();
  });
}
