// MCP 工具执行器：将 MCP 协议的 `tools/list` / `tools/call` 直接桥接到 Jotsy
// 内置 AI 工具注册表（`lib/ui/ai/tools/ai_tool_registry.dart`）。
//
// 职责边界：
// - 工具清单、参数 schema、参数校验与转换、隐私过滤、字数与图片预算、`[Dn]` /
//   `[Mn]` 会话引用、以及 `EditingSessionRegistry` 写冲突保护均与内置 AI 完全同源；
// - 写 / 删类工具受 MCP 独立开关（`allowWrites` / `allowDeletes`）门控，并在本类内
//   串行执行，避免外部客户端并发调用多个写工具时互相碰撞编辑锁；
// - 每次调用结果经 [onCallRecorded] 上报给控制器，用于调用历史展示与一键撤销。

import 'dart:async';
import 'dart:convert';
import 'dart:ui' show Locale;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/ai/agent/ai_tool_result.dart';
import '../../../core/services/ai/agent/ai_tool_schema.dart';
import '../../../core/services/app_service.dart';
import '../../../core/services/editing_session_registry.dart';
import '../../../core/services/http_cancel_token.dart';
import '../../../core/services/mcp/mcp_config.dart';
import '../../../core/services/mcp/mcp_protocol.dart';
import '../../../l10n/app_localizations.dart';
import '../../ai/models/ai_guide.dart';
import '../../ai/models/ai_tool_subject.dart';
import '../../ai/providers/ai_guide_provider.dart';
import '../../ai/providers/ai_providers.dart';
import '../../ai/tools/ai_tool.dart';
import '../../ai/tools/ai_tool_registry.dart';
import '../../ai/viewmodels/ai_agent_image_slots.dart';
import '../../ai/viewmodels/ai_memory_refs.dart';
import '../../ai/viewmodels/ai_prompt_builder.dart';
import '../../settings/providers/app_features_provider.dart';
import '../models/mcp_call_record.dart';

/// MCP 权限是否放行该效果等级的工具。
bool mcpPermitsEffect(AiToolEffect effect, McpConfig config) =>
    switch (effect) {
      AiToolEffect.read || AiToolEffect.navigate => true,
      AiToolEffect.write => config.allowWrites,
      AiToolEffect.destructive => config.allowDeletes,
    };

/// 按当前运行环境与 MCP 配置过滤出可用的内置 AI 工具列表（顺序与 `aiTools` 一致）。
List<AiTool> mcpAvailableTools(AiToolEnv env, McpConfig config) => <AiTool>[
  for (final tool in aiTools)
    if (tool.isAvailable(env) && mcpPermitsEffect(tool.effect, config)) tool,
];

/// 将一个内置 [AiTool] 转为标准 MCP 工具定义（含 ToolAnnotations）。
McpToolDefinition mcpToolDefinitionOf(AiTool tool) {
  final isReadOnly =
      tool.effect == AiToolEffect.read || tool.effect == AiToolEffect.navigate;
  return McpToolDefinition(
    name: tool.name,
    description: tool.description,
    inputSchema: tool.spec.parameters,
    annotations: McpToolAnnotations(
      readOnlyHint: isReadOnly,
      destructiveHint: tool.effect == AiToolEffect.destructive,
      idempotentHint: isReadOnly,
      openWorldHint: false,
    ),
  );
}

class _SessionBooks {
  final AiCitationBook citations = AiCitationBook();
  final AiMemoryRefBook memoryRefs = AiMemoryRefBook();
}

/// 实现 [McpToolBackend]，把全部内置 AI 工具暴露给 MCP 客户端。
class McpToolExecutor implements McpToolBackend {
  McpToolExecutor({
    required this.container,
    required this.configProvider,
    this.onCallRecorded,
    this.guideLoader,
    DateTime Function()? clock,
    this.serverVersion = '1.0.0',
  }) : _clock = clock ?? DateTime.now;

  final ProviderContainer container;
  final McpConfig Function() configProvider;
  final void Function(McpCallRecord record)? onCallRecorded;

  /// 允许测试注入自定义使用指南加载器；为空时读取应用内置 `rootBundle`。
  final Future<AiGuideCatalog> Function(String language)? guideLoader;
  final DateTime Function() _clock;

  @override
  String serverVersion;

  final Map<String, _SessionBooks> _sessionBooks = <String, _SessionBooks>{};
  final Map<String, AiGuideCatalog> _guideCache = <String, AiGuideCatalog>{};
  Future<void> _writeQueue = Future<void>.value();
  int _recordSeq = 0;

  void setServerVersion(String version) {
    if (version.trim().isNotEmpty) serverVersion = version.trim();
  }

  /// 依据当前功能开关、AI 隐私偏好与 MCP 配置构造统一的 [AiToolEnv]。
  AiToolEnv currentEnv() {
    final config = configProvider();
    final features = container.read(appFeaturesProvider);
    final prefs = container.read(aiPreferencesProvider);
    return AiToolEnv(
      features: features,
      prefs: prefs,
      vision: config.allowImages,
    );
  }

  /// 当前 MCP 开放的工具列表（供设置页展示与 `tools/list` 共用）。
  List<AiTool> currentAvailableTools() =>
      mcpAvailableTools(currentEnv(), configProvider());

  @override
  void onSessionCreated(McpSession session) {
    if (session.id case final sid?) {
      _sessionBooks[sid] = _SessionBooks();
    }
  }

  @override
  void onSessionClosed(String sessionId) {
    _sessionBooks.remove(sessionId);
  }

  @override
  Future<String?> buildInstructions() async {
    final locale = await _currentLocale();
    final prefs = container.read(aiPreferencesProvider);
    final kit = AiPromptKit.resolve(prefs: prefs, appLocale: locale);
    final guide = await _loadGuide(aiGuideLanguage(kit.l10n.localeName));
    final buffer = StringBuffer()
      ..writeln(
        'You are connected to Jotsy, a personal diary, notebook, to-do, habit, '
        'calendar, and template app running locally on the user\'s device.',
      )
      ..writeln(
        'These MCP tools are the exact same built-in tool suite used by '
        'Jotsy\'s own AI assistant:',
      )
      ..writeln(
        '- Call `get_app_context` first when working with relative dates, mood '
        'options, or checking which features are turned on.',
      )
      ..writeln(
        '- Diary references like `D1` returned by `search_diaries` and memory '
        'references like `M1` returned by `recall_memories` remain valid '
        'within the same MCP session; real IDs always work too.',
      )
      ..writeln(
        '- Private notebooks, trashed entries, sealed time capsules, and '
        'user-excluded notebooks/tags are strictly withheld by Jotsy.',
      )
      ..writeln(
        '- Write and delete tools are gated by user permissions in Jotsy '
        '(Settings → MCP Server). Every mutation is recorded in Jotsy with '
        'one-click undo.',
      );
    if (guide.articles.isNotEmpty) {
      buffer
        ..writeln()
        ..writeln(
          'User guide articles (call `read_guide` with article ids when '
          'explaining how to use Jotsy or where a setting lives):',
        )
        ..writeln(guide.index);
    }
    return buffer.toString().trim();
  }

  @override
  Future<List<McpToolDefinition>> listTools(McpSession session) async {
    return <McpToolDefinition>[
      for (final tool in currentAvailableTools()) mcpToolDefinitionOf(tool),
    ];
  }

  @override
  Future<McpToolCallResult> callTool({
    required McpSession session,
    required String name,
    required Map<String, Object?> arguments,
    required HttpCancelToken cancelToken,
  }) async {
    final startedAt = _clock();
    final tool = aiToolByName(name);
    if (tool == null) {
      return McpToolCallResult.error('Unknown tool `$name`.');
    }

    final locale = await _currentLocale();
    final l10n = _lookupL10n(locale);
    final config = configProvider();
    final env = currentEnv();

    if (!tool.isAvailable(env)) {
      final msg =
          'Tool `$name` is currently unavailable because its app feature or '
          'capability is turned off.';
      _emitRecord(
        tool: tool,
        rawArgs: arguments,
        l10n: l10n,
        startedAt: startedAt,
        clientName: session.clientName,
        status: McpCallStatus.failed,
        error: msg,
      );
      return McpToolCallResult.error(msg);
    }
    if (!mcpPermitsEffect(tool.effect, config)) {
      final msg = tool.effect == AiToolEffect.destructive
          ? 'Tool `$name` requires delete permission. Enable "Allow deleting '
                'data" in Jotsy Settings → MCP Server.'
          : 'Tool `$name` requires write permission. Enable "Allow modifying '
                'data" in Jotsy Settings → MCP Server.';
      _emitRecord(
        tool: tool,
        rawArgs: arguments,
        l10n: l10n,
        startedAt: startedAt,
        clientName: session.clientName,
        status: McpCallStatus.failed,
        error: msg,
      );
      return McpToolCallResult.error(msg);
    }

    final books = session.id != null
        ? _sessionBooks.putIfAbsent(session.id!, _SessionBooks.new)
        : _SessionBooks();
    final Map<String, Object?> validatedArgs;
    try {
      validatedArgs = books.citations.resolveDiaryArgs(
        tool.schema.validate(arguments),
        tool.diaryIdArgs,
      );
    } on AiToolArgumentError catch (error) {
      _emitRecord(
        tool: tool,
        rawArgs: arguments,
        l10n: l10n,
        startedAt: startedAt,
        clientName: session.clientName,
        status: McpCallStatus.failed,
        error: error.message,
      );
      return McpToolCallResult.error(error.message);
    }

    final kit = AiPromptKit.resolve(prefs: env.prefs, appLocale: locale);
    final guide = await _loadGuide(aiGuideLanguage(kit.l10n.localeName));
    final context = AiToolContext(
      container: container,
      l10n: l10n,
      kit: kit,
      env: env,
      citations: books.citations,
      memoryRefs: books.memoryRefs,
      // 每次 MCP 调用单独分配字数与图片预算，避免长连接会话把额度耗尽后永久卡死。
      allowance: AiWordAllowance(env.prefs.privacy.contextBudget),
      imageBudget: AiImageBudget(),
      token: cancelToken,
      guide: guide,
      now: _clock(),
    );

    final changes = aiToolChangesData(tool);
    if (changes) {
      return _runSerializedWrite(
        () => _executeTool(
          tool: tool,
          rawArgs: arguments,
          validatedArgs: validatedArgs,
          context: context,
          l10n: l10n,
          startedAt: startedAt,
          clientName: session.clientName,
          changes: true,
        ),
      );
    }
    return _executeTool(
      tool: tool,
      rawArgs: arguments,
      validatedArgs: validatedArgs,
      context: context,
      l10n: l10n,
      startedAt: startedAt,
      clientName: session.clientName,
      changes: false,
    );
  }

  Future<McpToolCallResult> _executeTool({
    required AiTool tool,
    required Map<String, Object?> rawArgs,
    required Map<String, Object?> validatedArgs,
    required AiToolContext context,
    required AppLocalizations l10n,
    required DateTime startedAt,
    required String? clientName,
    required bool changes,
  }) async {
    if (context.token.isCancelled) {
      const msg = 'The tool call was cancelled.';
      _emitRecord(
        tool: tool,
        rawArgs: rawArgs,
        l10n: l10n,
        startedAt: startedAt,
        clientName: clientName,
        status: McpCallStatus.failed,
        error: msg,
      );
      return McpToolCallResult.error(msg);
    }

    final registry = EditingSessionRegistry.instance;
    if (changes && registry.isEditing) {
      final msg =
          'Another page is editing data (${registry.activeEditorLabels.join(', ')}). '
          'Ask the user to close it, then try again.';
      _emitRecord(
        tool: tool,
        rawArgs: rawArgs,
        l10n: l10n,
        startedAt: startedAt,
        clientName: clientName,
        status: McpCallStatus.failed,
        summary: l10n.aiToolBlockedByEditor,
        error: msg,
      );
      return McpToolCallResult.error(msg);
    }

    final lease = changes ? registry.beginEditing('mcp-server') : null;
    try {
      final outcome = await tool.run(context, validatedArgs);
      if (context.token.isCancelled) {
        const msg = 'The tool call was cancelled.';
        _emitRecord(
          tool: tool,
          rawArgs: rawArgs,
          l10n: l10n,
          startedAt: startedAt,
          clientName: clientName,
          status: McpCallStatus.failed,
          error: msg,
        );
        return McpToolCallResult.error(msg);
      }
      final contentText = aiToolResultText(outcome.data);
      final blocks = <McpContentBlock>[
        McpTextContent(contentText),
        for (final image in outcome.images)
          McpImageContent(
            data: base64Encode(image.part.bytes),
            mimeType: image.part.mimeType,
          ),
      ];
      _emitRecord(
        tool: tool,
        rawArgs: rawArgs,
        l10n: l10n,
        startedAt: startedAt,
        clientName: clientName,
        status: McpCallStatus.succeeded,
        summary: outcome.summary,
        subjects: outcome.subjects,
        undo: outcome.undo,
        navigation: outcome.navigation,
      );
      return McpToolCallResult(content: blocks);
    } on AiToolFailure catch (failure) {
      _emitRecord(
        tool: tool,
        rawArgs: rawArgs,
        l10n: l10n,
        startedAt: startedAt,
        clientName: clientName,
        status: McpCallStatus.failed,
        summary: failure.summary,
        error: failure.message,
      );
      return McpToolCallResult.error(failure.message);
    } catch (error) {
      final msg = 'The tool failed: $error';
      _emitRecord(
        tool: tool,
        rawArgs: rawArgs,
        l10n: l10n,
        startedAt: startedAt,
        clientName: clientName,
        status: McpCallStatus.failed,
        error: msg,
      );
      return McpToolCallResult.error(msg);
    } finally {
      lease?.end();
    }
  }

  /// 串行化全部写 / 删类工具调用：外部客户端常在同一轮并行发出多次写入，
  /// 串行排队避免互相碰撞 [EditingSessionRegistry] 或写库竞态。
  Future<T> _runSerializedWrite<T>(Future<T> Function() action) {
    final run = _writeQueue.then((_) => action());
    _writeQueue = run.then<void>((_) {}, onError: (Object _) {});
    return run;
  }

  void _emitRecord({
    required AiTool tool,
    required Map<String, Object?> rawArgs,
    required AppLocalizations l10n,
    required DateTime startedAt,
    required String? clientName,
    required McpCallStatus status,
    String? summary,
    String? error,
    List<AiToolSubject> subjects = const <AiToolSubject>[],
    Map<String, Object?>? undo,
    AiToolNavigation? navigation,
  }) {
    final callback = onCallRecorded;
    if (callback == null) return;
    final endedAt = _clock();
    final elapsed = endedAt.difference(startedAt).inMilliseconds;
    final label = subjects.isEmpty
        ? tool.label(l10n, rawArgs)
        : tool.labelWith(l10n, rawArgs, subjects);
    callback(
      McpCallRecord(
        id: 'mcp_${++_recordSeq}_${endedAt.microsecondsSinceEpoch}',
        toolName: tool.name,
        group: tool.group,
        effect: tool.effect,
        label: label,
        status: status,
        calledAt: endedAt,
        durationMs: elapsed < 0 ? 0 : elapsed,
        clientName: clientName,
        summary: summary,
        error: error,
        subjects: subjects
            .take(AiToolSubject.maxStored)
            .toList(growable: false),
        undo: undo,
        navigation: navigation,
      ),
    );
  }

  Future<Locale> _currentLocale() async {
    try {
      final settings = await container.read(settingsServiceProvider.future);
      return settings.localeNotifier.value;
    } catch (_) {
      return const Locale('en');
    }
  }

  AppLocalizations _lookupL10n(Locale locale) {
    final effective = AppLocalizations.delegate.isSupported(locale)
        ? locale
        : const Locale('en');
    return lookupAppLocalizations(effective);
  }

  Future<AiGuideCatalog> _loadGuide(String language) async {
    final cached = _guideCache[language];
    if (cached != null) return cached;
    try {
      final loaded = guideLoader != null
          ? await guideLoader!(language)
          : await loadAiGuideCatalog(rootBundle, language);
      _guideCache[language] = loaded;
      return loaded;
    } catch (_) {
      return AiGuideCatalog.empty;
    }
  }
}
