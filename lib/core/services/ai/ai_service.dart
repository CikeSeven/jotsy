import 'dart:async';

import '../app_diagnostics.dart';
import '../http_cancel_token.dart';
import 'ai_client.dart';
import 'ai_failure.dart';
import 'ai_http.dart';
import 'ai_models.dart';
import 'ai_provider_config.dart';
import 'ai_provider_store.dart';

typedef AiClientFactory =
    AiChatClient Function(AiProviderConfig config, AiHttp http);

/// AI 请求的编排出口：界面与各功能的控制器只经它发请求。
///
/// 职责：
/// - 解析任务该用哪个服务商与模型（[resolve]，规则见
///   [AiLocalConfig.resolveTask]）；
/// - 补上模型级的设置（最大输出、思考过程），模型标明不支持图片时去掉图片；
///   去掉的图片一律换成 [AiRequest.imageOmittedText] 说明（按连续的一组），
///   不悄悄丢掉：模型知道这里有图只是没收到；
/// - 降级重试：图片与思考默认都发（现在的主流模型几乎都支持）。首块之前
///   收到 400（请求被拒）时，先去掉图片再试，仍被拒且带了思考参数（Claude、
///   Gemini、OpenAI Responses 才会发）时再去掉思考试一次；被拒过的模型记在
///   本服务的内存里，之后的请求直接不带（服务商配置变了会重建本服务）。
///   “不认图片”只在**去掉图片后的那次真的开始返回**时才记住：去图后仍被
///   拒，说明 400 另有原因（思考参数、工具），图片是无辜的，记下来会让这个
///   模型在本次运行里再也收不到图片；这次请求仍不带图继续降级；
/// - 工具：去掉图片与思考后仍被拒、且请求带着工具时，把这个模型记为不支持
///   工具并照常抛出错误——不悄悄去掉工具重发（那会变成另一种回答），由
///   AI 助手据 [supportsTools] 改走检索问答；
/// - 失败重试：只在**首块之前**、且错误可重试（网络、超时、429、5xx）时
///   按服务商的次数退避重试；首块之后再失败就交给调用方（已经显示了一半
///   的内容，不能悄悄重来）；
/// - 记账：每次请求结束（成功、失败或停止）都把用量记进本机账本，记账失败
///   不影响结果；
/// - 停止：调用方持有 [HttpCancelToken]，取消后连接被强制关闭，流以
///   [AiFailureKind.cancelled] 结束。
class AiService {
  AiService({
    required this._store,
    AiHttp? http,
    AiClientFactory? clientFactory,
    Duration Function(int attempt, AiFailureKind kind)? backoff,
  }) : _http = http ?? AiHttp(),
       _clientFactory = clientFactory ?? _defaultClientFactory,
       _backoff = backoff ?? _defaultBackoff;

  final AiProviderStore _store;
  final AiHttp _http;
  final AiClientFactory _clientFactory;
  final Duration Function(int attempt, AiFailureKind kind) _backoff;

  /// 拒收过图片 / 关闭思考 / 思考强度 / 思考参数的模型（`服务商 id + 模型 id`）。
  final Set<String> _rejectsImages = <String>{};
  final Set<String> _rejectsThinkingOff = <String>{};
  final Set<String> _rejectsEffort = <String>{};
  final Set<String> _rejectsReasoning = <String>{};
  final Set<String> _rejectsTools = <String>{};

  static String _modelKey(AiResolvedModel target) =>
      '${target.provider.id}\u0000${target.model.id}';

  /// 这种协议会不会因为“思考”而在请求里多带参数（OpenAI Chat 兼容接口
  /// 只是读返回里的思考字段，请求不变，去掉也没用）。
  static bool _sendsReasoningParams(AiProtocol protocol) =>
      protocol != AiProtocol.openAi;

  static AiChatClient _defaultClientFactory(
    AiProviderConfig config,
    AiHttp http,
  ) => AiChatClient.forProvider(config, http: http);

  static Duration _defaultBackoff(int attempt, AiFailureKind kind) {
    final base = kind == AiFailureKind.rateLimited ? 2 : 1;
    return Duration(seconds: base << (attempt - 1));
  }

  AiLocalConfig get config => _store.config;

  /// 任务实际使用的模型；[override] 有效时优先（对话页当场切换的模型）。
  AiResolvedModel? resolve(AiTaskKind task, {AiModelRef? override}) {
    return config.resolveRef(override) ?? config.resolveTask(task);
  }

  /// 这个模型能不能带工具请求：模型设置里没关掉，且本次运行里没被服务端
  /// 拒过。
  bool supportsTools(AiResolvedModel target) =>
      target.model.tools && !_rejectsTools.contains(_modelKey(target));

  /// 这个模型现在收不收图片：模型设置里标明接受图片，且本次运行里没被服务端
  /// 拒过。智能体据此决定这一轮给不给“查看图片”工具、附图发不发。
  bool acceptsImages(AiResolvedModel target) =>
      target.model.supportsVision &&
      !_rejectsImages.contains(_modelKey(target));

  /// 解析任务的模型，没有可用模型时抛 [AiFailureKind.notConfigured]。
  AiResolvedModel require(AiTaskKind task, {AiModelRef? override}) {
    final model = resolve(task, override: override);
    if (model == null) {
      throw const AiException(AiFailureKind.notConfigured);
    }
    return model;
  }

  /// 流式生成。[request] 里的模型名会被换成 [target] 的模型。
  Stream<AiChunk> stream(
    AiResolvedModel target,
    AiRequest request, {
    HttpCancelToken? cancelToken,
  }) async* {
    if (request.hasTools && !supportsTools(target)) {
      throw const AiException(
        AiFailureKind.badRequest,
        detail: 'This model does not accept tools.',
      );
    }
    final client = _clientFactory(target.provider, _http);
    final key = _modelKey(target);
    var effective = prepareRequest(target, request);
    if (_rejectsImages.contains(key)) effective = _withoutImages(effective);
    if (effective.thinking == AiThinkingLevel.off &&
        _rejectsThinkingOff.contains(key)) {
      effective = effective.withThinking(null);
    } else if (effective.thinking != null &&
        effective.thinking != AiThinkingLevel.off &&
        _rejectsEffort.contains(key)) {
      effective = effective.withThinking(null);
    }
    if (_rejectsReasoning.contains(key)) {
      effective = effective.copyWith(reasoning: false);
    }
    final trace = AppDiagnostics.active?.begin(
      DiagnosticOperation.aiGenerate,
      kind: target.provider.protocol,
    );
    var usage = const AiUsage();
    var started = false;
    var failed = false;
    var attempt = 0;
    // 只有降级后的那次请求真的开始返回才把对应能力记为不支持；若去掉某项
    // 之后仍然 400，说明问题在后面的参数，不能让先去掉的那项背锅。
    var imagesOnTrial = false;
    var thinkingOffOnTrial = false;
    var effortOnTrial = false;
    var reasoningOnTrial = false;
    try {
      while (true) {
        try {
          await for (final chunk in client.stream(
            effective,
            cancelToken: cancelToken,
          )) {
            if (!started) {
              if (imagesOnTrial) _rejectsImages.add(key);
              if (thinkingOffOnTrial) _rejectsThinkingOff.add(key);
              if (effortOnTrial) _rejectsEffort.add(key);
              if (reasoningOnTrial) _rejectsReasoning.add(key);
            }
            started = true;
            if (chunk.usage case final chunkUsage?) {
              usage = usage.merge(chunkUsage);
            }
            yield chunk;
          }
          if (cancelToken?.isCancelled ?? false) {
            throw const AiException(AiFailureKind.cancelled);
          }
          trace?.finish();
          break;
        } on AiException catch (error) {
          trace?.stage(error.kind);
          final cancelled = cancelToken?.isCancelled ?? false;
          // 只有服务端明确拒收（带 HTTP 状态码的 4xx）才按模型能力降级并记住；
          // 本机异常（地址无法解析、请求体编码失败等，statusCode 为 null）绝不能
          // 静默去掉图片或把模型记成不支持图片 / 思考 / 工具。
          if (!started &&
              !cancelled &&
              error.kind == AiFailureKind.badRequest &&
              error.statusCode != null) {
            if (effective.hasImages) {
              imagesOnTrial = true;
              effective = _withoutImages(effective);
              continue;
            }
            // 去掉图片后仍被拒：不是图片的错，不记“不认图片”。
            imagesOnTrial = false;
            // 四种协议都会为强度多带参数（关掉思考也是显式参数）：先只去掉
            // 强度、保留思考本身（模型照常按自己的默认思考）。
            // “关闭思考”与“低/中/高强度”分开记录：部分推理模型（如 o3 /
            // Gemini 2.5 Pro）不允许关掉思考，但支持低/中/高强度。
            if (effective.thinking case final level?) {
              if (level == AiThinkingLevel.off) {
                thinkingOffOnTrial = true;
              } else {
                effortOnTrial = true;
              }
              effective = effective.withThinking(null);
              continue;
            }
            thinkingOffOnTrial = false;
            effortOnTrial = false;
            if (effective.reasoning &&
                _sendsReasoningParams(target.provider.protocol)) {
              reasoningOnTrial = true;
              effective = effective.copyWith(reasoning: false);
              continue;
            }
            reasoningOnTrial = false;
            if (effective.hasTools) _rejectsTools.add(key);
          }
          if (!started &&
              !cancelled &&
              error.kind.retryable &&
              attempt < target.provider.retries) {
            attempt++;
            await _wait(_backoff(attempt, error.kind), cancelToken);
            continue;
          }
          rethrow;
        }
      }
    } on AiException catch (error) {
      trace?.finish(failure: error.kind, status: error.statusCode);
      failed = error.kind != AiFailureKind.cancelled;
      rethrow;
    } catch (error) {
      trace?.finish(error: error);
      failed = true;
      throw mapAiTransportError(error, cancelToken);
    } finally {
      // 消费者中途取消流时不会经过 catch，未结束的请求在此收尾。
      trace?.finish(outcome: AiFailureKind.cancelled);
      unawaited(
        _store
            .recordUsage(
              model: target,
              failed: failed,
              usage: usage.totalTokens > 0 ? usage : null,
            )
            .catchError((Object _) {}),
      );
    }
  }

  /// 一次性拿到完整结果（智能填写、检索计划等短任务）。
  Future<AiCompletion> complete(
    AiResolvedModel target,
    AiRequest request, {
    HttpCancelToken? cancelToken,
  }) async {
    final text = StringBuffer();
    final reasoning = StringBuffer();
    final toolCalls = <AiToolCall>[];
    final replay = <AiReplayPart>[];
    AiUsage? usage;
    AiFinishReason? finish;
    await for (final chunk in stream(
      target,
      request,
      cancelToken: cancelToken,
    )) {
      text.write(chunk.text);
      reasoning.write(chunk.reasoning);
      toolCalls.addAll(chunk.toolCalls);
      replay.addAll(chunk.replay);
      if (chunk.usage case final chunkUsage?) {
        usage = (usage ?? const AiUsage()).merge(chunkUsage);
      }
      finish = chunk.finishReason ?? finish;
    }
    if (finish == AiFinishReason.filtered && text.isEmpty) {
      throw const AiException(AiFailureKind.contentFiltered);
    }
    return AiCompletion(
      text: text.toString(),
      reasoning: reasoning.toString(),
      usage: usage,
      finishReason: finish,
      toolCalls: toolCalls,
      replay: replay,
    );
  }

  /// 拉取服务商的模型列表（编辑页用，不记账）。
  Future<List<AiRemoteModel>> listModels(
    AiProviderConfig provider, {
    HttpCancelToken? cancelToken,
  }) {
    return _clientFactory(provider, _http).listModels(cancelToken: cancelToken);
  }

  /// 测试连接：发一句极短的请求，返回耗时与回复。按正常请求记账。
  Future<AiConnectionTestResult> testConnection(
    AiProviderConfig provider,
    AiModelConfig model, {
    HttpCancelToken? cancelToken,
  }) async {
    final watch = Stopwatch()..start();
    final completion = await complete(
      AiResolvedModel(provider, model),
      AiRequest(
        model: model.id,
        messages: <AiMessage>[AiMessage.text(AiRole.user, 'Reply with: OK')],
        maxOutputTokens: model.reasoning ? null : 256,
      ),
      cancelToken: cancelToken,
    );
    watch.stop();
    return AiConnectionTestResult(
      elapsed: watch.elapsed,
      reply: completion.text.trim(),
      usage: completion.usage,
    );
  }

  /// 补上模型级设置；模型标明不支持图片时把图片去掉（只留文字，避免 400）。
  ///
  /// 思考：模型设置里关了“请求思考”时不发任何思考参数（强度也不发）；
  /// 请求要求关掉思考（[AiThinkingLevel.off]）时不请求思考过程，由客户端
  /// 显式关闭；其余按“请求或模型任一要求就请求思考过程”。
  static AiRequest prepareRequest(AiResolvedModel target, AiRequest request) {
    final model = target.model;
    final thinking = model.reasoning ? request.thinking : null;
    final prepared = AiRequest(
      model: model.id,
      system: request.system,
      messages: request.messages,
      temperature: request.temperature,
      maxOutputTokens: request.maxOutputTokens ?? model.maxOutputTokens,
      reasoning: thinking == AiThinkingLevel.off
          ? false
          : request.reasoning || model.reasoning,
      thinking: thinking,
      tools: request.tools,
      toolChoice: request.toolChoice,
      cacheKey: request.cacheKey,
      imageOmittedText: request.imageOmittedText,
    );
    return model.supportsVision ? prepared : _withoutImages(prepared);
  }

  /// 去掉所有图片（文字、工具调用与结果、回放数据都保留）：每一组连续的
  /// 图片换成一段 [AiRequest.imageOmittedText]，模型知道这里原本有图。
  static AiRequest _withoutImages(AiRequest request) {
    if (!request.hasImages) return request;
    final omitted =
        request.imageOmittedText ?? AiRequest.defaultImageOmittedText;
    return request.copyWith(
      messages: [
        for (final message in request.messages)
          if (!message.hasImages)
            message
          else
            AiMessage(message.role, [
              for (final (index, part) in message.parts.indexed)
                if (part is! AiImagePart)
                  part
                else if (index == 0 || message.parts[index - 1] is! AiImagePart)
                  AiTextPart(omitted),
            ]),
      ],
    );
  }

  static Future<void> _wait(
    Duration delay,
    HttpCancelToken? cancelToken,
  ) async {
    if (cancelToken == null) {
      await Future<void>.delayed(delay);
      return;
    }
    await Future.any<void>(<Future<void>>[
      Future<void>.delayed(delay),
      cancelToken.whenCancelled,
    ]);
    if (cancelToken.isCancelled) {
      throw const AiException(AiFailureKind.cancelled);
    }
  }
}

/// 测试连接的结果。
class AiConnectionTestResult {
  const AiConnectionTestResult({
    required this.elapsed,
    required this.reply,
    this.usage,
  });

  final Duration elapsed;
  final String reply;
  final AiUsage? usage;
}
