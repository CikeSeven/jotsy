import 'dart:convert';

import '../http_cancel_token.dart';
import 'ai_client.dart';
import 'ai_failure.dart';
import 'ai_models.dart';
import 'ai_tool_call_assembler.dart';

/// Anthropic Messages API（Claude，以及提供同格式接口的转发服务）。
///
/// - 路径：`{base}/v1/messages`、`{base}/v1/models`（地址已以 `/v1` 结尾时
///   不再重复）；
/// - 鉴权：`x-api-key` + `anthropic-version`。版本默认 `2023-06-01`，兼容
///   面最广（不少国内服务的 Claude 兼容接口只认这个），需要时在自定义请求头
///   里改写；
/// - `max_tokens` 必填：模型配置没写时取 [defaultMaxTokens]，所有在售模型
///   都接受这个值；
/// - 采样参数：较新的 Claude 模型会拒绝 `temperature`，Anthropic 预设默认
///   不发（服务商的“发送温度”开关）；
/// - 思考：只在用户为模型打开“思考过程”时发送
///   `thinking: {type: adaptive, display: summarized}`，旧模型不认这个写法，
///   默认不发。
class AnthropicChatClient extends AiChatClient {
  AnthropicChatClient(super.config, super.http);

  static const String defaultApiVersion = '2023-06-01';
  static const int defaultMaxTokens = 8192;

  String get _apiRoot => baseUrl.endsWith('/v1') ? baseUrl : '$baseUrl/v1';

  Map<String, String> get _headers => withCustomHeaders(<String, String>{
    if (config.apiKey.trim().isNotEmpty) 'x-api-key': config.apiKey.trim(),
    'anthropic-version': defaultApiVersion,
  });

  Map<String, Object?> buildBody(AiRequest request, {required bool stream}) {
    final cache = request.cacheKey != null;
    final messages = [
      for (final message in request.messages) _message(message),
    ];
    if (cache) _markLastUserMessage(messages);
    final hasSystem = request.system?.trim().isNotEmpty ?? false;
    return withExtraBody(<String, Object?>{
      'model': request.model,
      'max_tokens': request.maxOutputTokens ?? defaultMaxTokens,
      if (hasSystem)
        'system': cache
            ? [
                <String, Object?>{
                  'type': 'text',
                  'text': request.system,
                  'cache_control': _ephemeral,
                },
              ]
            : request.system,
      'messages': messages,
      if (stream) 'stream': true,
      // 开着思考时 Claude 不接受温度。
      if (config.sendTemperature &&
          request.temperature != null &&
          !request.reasoning)
        'temperature': request.temperature,
      // 关掉思考要显式写 disabled：新模型不写时默认就是 adaptive。
      if (request.thinking == AiThinkingLevel.off)
        'thinking': <String, Object?>{'type': 'disabled'}
      else if (request.reasoning)
        'thinking': <String, Object?>{
          'type': 'adaptive',
          'display': 'summarized',
        },
      // 强度在 output_config 里（写进 thinking 会被拒）。
      if (request.thinking case final level? when level != AiThinkingLevel.off)
        'output_config': <String, Object?>{'effort': level.name},
      if (request.hasTools)
        'tools': [
          for (var i = 0; i < request.tools.length; i++)
            <String, Object?>{
              'name': request.tools[i].name,
              'description': request.tools[i].description,
              'input_schema': request.tools[i].parameters,
              if (cache && i == request.tools.length - 1)
                'cache_control': _ephemeral,
            },
        ],
      if (request.hasTools && request.toolChoice == AiToolChoice.none)
        'tool_choice': <String, Object?>{'type': 'none'},
    });
  }

  static const Map<String, Object?> _ephemeral = <String, Object?>{
    'type': 'ephemeral',
  };

  /// 提示缓存的第三个断点（前两个在系统提示词与最后一个工具上）：最后一条
  /// 用户消息（问题或工具结果）的最后一块。Anthropic 只缓存打了断点的前缀，
  /// 下一步 / 下一轮的请求以这里为前缀继续，就能读到这次写下的缓存。
  static void _markLastUserMessage(List<Map<String, Object?>> messages) {
    for (var i = messages.length - 1; i >= 0; i--) {
      final message = messages[i];
      if (message['role'] != 'user') continue;
      final content = message['content'];
      final blocks = content is String
          ? <Map<String, Object?>>[
              if (content.isNotEmpty)
                <String, Object?>{'type': 'text', 'text': content},
            ]
          : [
              for (final block in content! as List)
                <String, Object?>{...block as Map<String, Object?>},
            ];
      // Anthropic 拒绝给空文字块加 cache_control：找最后一个非空块。
      for (var j = blocks.length - 1; j >= 0; j--) {
        final block = blocks[j];
        if (block['type'] == 'text' &&
            ((block['text'] as String?)?.isEmpty ?? true)) {
          continue;
        }
        block['cache_control'] = _ephemeral;
        messages[i] = <String, Object?>{...message, 'content': blocks};
        return;
      }
      return;
    }
  }

  Map<String, Object?> _message(AiMessage message) {
    final user = message.role == AiRole.user;
    final role = user ? 'user' : 'assistant';
    final replay = message.replayFor(AiProtocol.anthropic).toList();
    final plain =
        !message.hasImages &&
        replay.isEmpty &&
        message.toolCalls.isEmpty &&
        message.toolResults.isEmpty;
    if (plain) {
      return <String, Object?>{'role': role, 'content': message.text};
    }
    final images = message.parts.whereType<AiImagePart>();
    final texts = message.parts.whereType<AiTextPart>();
    return <String, Object?>{
      'role': role,
      'content': [
        // 开着思考带工具时，同一步的思考块（含签名）必须原样放在最前。
        for (final part in replay)
          if (jsonMap(part.data['block']) case final block?) block,
        // 同一步的全部结果放进同一条消息，且排在其他内容之前。
        for (final result in message.toolResults)
          <String, Object?>{
            'type': 'tool_result',
            'tool_use_id': result.callId,
            'content': result.content,
            if (result.isError) 'is_error': true,
          },
        // 图片放在文字之前，模型理解得更好。
        for (final image in images)
          <String, Object?>{
            'type': 'image',
            'source': <String, Object?>{
              'type': 'base64',
              'media_type': image.mimeType,
              'data': base64Encode(image.bytes),
            },
          },
        for (final text in texts)
          if (text.text.isNotEmpty)
            <String, Object?>{'type': 'text', 'text': text.text},
        for (final call in message.toolCalls)
          <String, Object?>{
            'type': 'tool_use',
            'id': call.id,
            'name': call.name,
            'input': call.arguments ?? const <String, Object?>{},
          },
      ],
    };
  }

  @override
  Stream<AiChunk> stream(
    AiRequest request, {
    HttpCancelToken? cancelToken,
  }) async* {
    final response = await postJson(
      parseUri('$_apiRoot/messages'),
      buildBody(request, stream: config.stream),
      headers: _headers,
      cancelToken: cancelToken,
    );
    if (!response.isEventStream) {
      yield parseMessage(await response.readJsonObject());
      return;
    }
    final state = AnthropicStreamState();
    yield* parseEventStream(
      response,
      (event, data) => <AiChunk>[state.add(event, data)],
    );
    final end = state.finish();
    if (!end.isEmpty) yield end;
  }

  static AiChunk parseMessage(Map<String, Object?> data) {
    if (jsonString(data['type']) == 'error') throw _streamError(data);
    final text = StringBuffer();
    final reasoning = StringBuffer();
    final state = AnthropicStreamState();
    final blocks = jsonList(data['content']);
    for (var index = 0; index < blocks.length; index++) {
      final map = jsonMap(blocks[index]);
      if (map == null) continue;
      switch (jsonString(map['type'])) {
        case 'text':
          text.write(jsonString(map['text']) ?? '');
        case 'thinking':
          reasoning.write(jsonString(map['thinking']) ?? '');
      }
      state.addBlock(index, map);
    }
    final finish = _finish(jsonString(data['stop_reason']));
    final end = state.finish(finish: finish);
    return AiChunk(
      text: text.toString(),
      reasoning: reasoning.toString(),
      usage: _usage(data['usage']),
      finishReason: end.finishReason ?? finish,
      toolCalls: end.toolCalls,
      replay: end.replay,
    );
  }

  static AiException _streamError(Map<String, Object?> data) {
    final error = jsonMap(data['error']);
    final status = switch (jsonString(error?['type'])) {
      'authentication_error' => 401,
      'permission_error' => 403,
      'not_found_error' => 404,
      'request_too_large' => 413,
      'rate_limit_error' => 429,
      'overloaded_error' => 529,
      'api_error' => 500,
      _ => 400,
    };
    return AiException.fromResponse(status, jsonEncode(data));
  }

  static AiUsage? _usage(Object? raw) {
    final usage = jsonMap(raw);
    if (usage == null) return null;
    // 命中缓存的输入单独计数，合起来才是这次读入的全部。
    final input =
        jsonInt(usage['input_tokens']) +
        jsonInt(usage['cache_read_input_tokens']) +
        jsonInt(usage['cache_creation_input_tokens']);
    final output = jsonInt(usage['output_tokens']);
    if (input == 0 && output == 0) return null;
    return AiUsage(
      inputTokens: input,
      outputTokens: output,
      cachedInputTokens: jsonInt(usage['cache_read_input_tokens']),
    );
  }

  static AiFinishReason? _finish(String? raw) => switch (raw) {
    null => null,
    'end_turn' || 'stop_sequence' => AiFinishReason.stop,
    'tool_use' => AiFinishReason.toolCalls,
    'max_tokens' => AiFinishReason.length,
    'refusal' => AiFinishReason.filtered,
    _ => AiFinishReason.other,
  };

  @override
  Future<List<AiRemoteModel>> listModels({HttpCancelToken? cancelToken}) async {
    final json = await getJson(
      parseUri('$_apiRoot/models?limit=1000'),
      headers: _headers,
      cancelToken: cancelToken,
    );
    final models = <AiRemoteModel>[];
    for (final item in jsonList(json['data'])) {
      final map = jsonMap(item);
      final id = jsonString(map?['id']);
      if (map == null || id == null || id.isEmpty) continue;
      final context = jsonInt(map['max_input_tokens']);
      final output = jsonInt(map['max_tokens']);
      models.add(
        AiRemoteModel(
          id: id,
          displayName: jsonString(map['display_name']),
          contextWindow: context > 0 ? context : null,
          maxOutputTokens: output > 0 ? output : null,
          supportsVision: id.startsWith('claude') ? true : null,
        ),
      );
    }
    return models;
  }
}

/// Messages API 一次流式响应的状态。内容块按下标区分：
/// - `text` / `thinking` 的增量直接吐出；
/// - `thinking` 块的正文与 `signature_delta` 攒成整块、`redacted_thinking`
///   原样保留，作为回放数据（开着思考带工具时下一步必须原样带回）；
/// - `tool_use` 块：块开始报告调用开始（个别转发服务在这里就给出完整
///   `input`），`input_json_delta` 追加参数片段。
class AnthropicStreamState {
  final AiToolCallAssembler _calls = AiToolCallAssembler();
  final Map<int, Map<String, Object?>> _thinking =
      <int, Map<String, Object?>>{};
  AiFinishReason? _finish;

  AiChunk add(String? event, Map<String, Object?> data) {
    final type = jsonString(data['type']) ?? event;
    switch (type) {
      case 'error':
        throw AnthropicChatClient._streamError(data);
      case 'message_start':
        final message = jsonMap(data['message']);
        return AiChunk(usage: AnthropicChatClient._usage(message?['usage']));
      case 'content_block_start':
        final block = jsonMap(data['content_block']);
        final index = jsonInt(data['index']);
        if (block == null) break;
        final blockType = jsonString(block['type']);
        return AiChunk(
          text: blockType == 'text' ? jsonString(block['text']) ?? '' : '',
          reasoning: blockType == 'thinking'
              ? jsonString(block['thinking']) ?? ''
              : '',
          toolCallStarted: addBlock(index, block),
        );
      case 'content_block_delta':
        final index = jsonInt(data['index']);
        final delta = jsonMap(data['delta']);
        switch (jsonString(delta?['type'])) {
          case 'text_delta':
            return AiChunk(text: jsonString(delta?['text']) ?? '');
          case 'thinking_delta':
            final text = jsonString(delta?['thinking']) ?? '';
            _appendThinking(index, 'thinking', text);
            return AiChunk(reasoning: text);
          case 'signature_delta':
            _appendThinking(
              index,
              'signature',
              jsonString(delta?['signature']),
            );
          case 'input_json_delta':
            _calls.add(index, arguments: jsonString(delta?['partial_json']));
        }
      case 'message_delta':
        final delta = jsonMap(data['delta']);
        final finish = AnthropicChatClient._finish(
          jsonString(delta?['stop_reason']),
        );
        _finish = finish ?? _finish;
        return AiChunk(
          usage: AnthropicChatClient._usage(data['usage']),
          finishReason: finish,
        );
    }
    return const AiChunk();
  }

  /// 一个内容块开始（或一次性响应里的完整块）。
  AiToolCallStart? addBlock(int index, Map<String, Object?> block) {
    switch (jsonString(block['type'])) {
      case 'tool_use':
        return _calls.add(
          index,
          id: jsonString(block['id']),
          name: jsonString(block['name']),
          arguments: encodeAiToolArguments(block['input']),
        );
      case 'thinking':
        _thinking[index] = <String, Object?>{
          'type': 'thinking',
          'thinking': jsonString(block['thinking']) ?? '',
          'signature': jsonString(block['signature']) ?? '',
        };
      case 'redacted_thinking':
        _thinking[index] = <String, Object?>{...block};
    }
    return null;
  }

  void _appendThinking(int index, String key, String? value) {
    if (value == null || value.isEmpty) return;
    final block = _thinking.putIfAbsent(
      index,
      () => <String, Object?>{
        'type': 'thinking',
        'thinking': '',
        'signature': '',
      },
    );
    block[key] = '${block[key] ?? ''}$value';
  }

  /// 流结束：完整的工具调用，以及（有调用时）按顺序的思考块。
  AiChunk finish({AiFinishReason? finish}) {
    final ended = finish ?? _finish;
    final calls = _calls.finish();
    final order = _thinking.keys.toList()..sort();
    return AiChunk(
      toolCalls: calls,
      replay: calls.isEmpty
          ? const <AiReplayPart>[]
          : [
              for (final index in order)
                // 没有签名的思考块（个别转发服务不给）发回去会被拒，丢掉。
                if (_thinking[index]!['type'] != 'thinking' ||
                    (_thinking[index]!['signature'] as String? ?? '')
                        .isNotEmpty)
                  AiReplayPart(AiProtocol.anthropic, <String, Object?>{
                    'block': _thinking[index],
                  }),
            ],
      finishReason: calls.isNotEmpty && (ended?.isComplete ?? false)
          ? AiFinishReason.toolCalls
          : null,
    );
  }
}
