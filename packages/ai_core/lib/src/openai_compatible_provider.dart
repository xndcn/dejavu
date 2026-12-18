import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:forum_core/forum_core.dart';
import 'package:genkit/genkit.dart' as gk_core show Model;
import 'package:genkit/lite.dart' as gk;
import 'package:http/http.dart' as http;
import 'package:openai_dart/openai_dart.dart' as oai;

import 'citations.dart';
import 'llm_provider.dart';
import 'model_pricing.dart';
import 'llm_trace.dart';
import 'step_ledger.dart';
import 'structured_schemas.dart';
import 'web_search_policy.dart';

/// HTTP client wrapper that can decorate outgoing Chat Completions JSON bodies
/// (e.g. injecting DeepSeek `reasoning_content` replay on multi-turn tool calls
/// and vendor Tier 1 native web search fields) and inspect raw responses for
/// vendor-specific search citations.
class ChatBodyDecoratingClient extends http.BaseClient {
  ChatBodyDecoratingClient(
    this._inner, {
    this.onMutateRequestBody,
    this.onInspectResponseJson,
  });

  final http.Client _inner;
  final void Function(Map<String, dynamic> body)? onMutateRequestBody;
  final void Function(Map<String, dynamic> payload)? onInspectResponseJson;
  final List<StreamSubscription<List<int>>> _activeSubs =
      <StreamSubscription<List<int>>>[];
  final List<StreamController<List<int>>> _activeControllers =
      <StreamController<List<int>>>[];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    var outgoing = request;
    final isChatCompletions =
        request.method.toUpperCase() == 'POST' &&
        request.url.path.endsWith('/chat/completions');
    if (isChatCompletions &&
        onMutateRequestBody != null &&
        request is http.Request) {
      try {
        final decoded = jsonDecode(request.body);
        if (decoded is Map<String, dynamic>) {
          final originalJson = jsonEncode(decoded);
          onMutateRequestBody!(decoded);
          final mutatedJson = jsonEncode(decoded);
          if (mutatedJson != originalJson) {
            final next = request is http.AbortableRequest
                ? http.AbortableRequest(
                    request.method,
                    request.url,
                    abortTrigger: request.abortTrigger,
                  )
                : http.Request(request.method, request.url);
            next
              ..headers.addAll(request.headers)
              ..followRedirects = request.followRedirects
              ..maxRedirects = request.maxRedirects
              ..persistentConnection = request.persistentConnection
              ..body = mutatedJson;
            next.headers.remove('content-length');
            outgoing = next;
          }
        }
      } catch (_) {
        // Non-JSON payload passes through untouched.
      }
    }

    final response = await _inner.send(outgoing);
    if (!isChatCompletions || onInspectResponseJson == null) {
      return response;
    }

    final contentType = (response.headers['content-type'] ?? '').toLowerCase();
    if (contentType.contains('text/event-stream')) {
      final controller = StreamController<List<int>>();
      final lineBuffer = StringBuffer();
      late final StreamSubscription<List<int>> sub;
      sub = response.stream.listen(
        (chunk) {
          controller.add(chunk);
          try {
            final text = utf8.decode(chunk, allowMalformed: true);
            lineBuffer.write(text);
            final raw = lineBuffer.toString();
            final lines = raw.split('\n');
            lineBuffer
              ..clear()
              ..write(lines.removeLast());
            for (final line in lines) {
              final trimmed = line.trim();
              if (!trimmed.startsWith('data:')) continue;
              final data = trimmed.substring(5).trim();
              if (data.isEmpty || data == '[DONE]') continue;
              final parsed = jsonDecode(data);
              if (parsed is Map<String, dynamic>) {
                onInspectResponseJson!(parsed);
              }
            }
          } catch (_) {}
        },
        onError: controller.addError,
        onDone: () {
          unawaited(controller.close());
        },
        cancelOnError: false,
      );
      controller.onCancel = () => sub.cancel();
      _activeSubs.add(sub);
      _activeControllers.add(controller);
      return http.StreamedResponse(
        controller.stream,
        response.statusCode,
        contentLength: response.contentLength,
        request: response.request,
        headers: response.headers,
        isRedirect: response.isRedirect,
        persistentConnection: response.persistentConnection,
        reasonPhrase: response.reasonPhrase,
      );
    }

    if (contentType.contains('application/json') &&
        response.statusCode >= 200 &&
        response.statusCode < 300) {
      final bytes = await response.stream.toBytes();
      try {
        final parsed = jsonDecode(utf8.decode(bytes, allowMalformed: true));
        if (parsed is Map<String, dynamic>) {
          onInspectResponseJson!(parsed);
        }
      } catch (_) {}
      return http.StreamedResponse(
        Stream<List<int>>.value(bytes),
        response.statusCode,
        contentLength: bytes.length,
        request: response.request,
        headers: response.headers,
        isRedirect: response.isRedirect,
        persistentConnection: response.persistentConnection,
        reasonPhrase: response.reasonPhrase,
      );
    }

    return response;
  }

  @override
  void close() {
    for (final s in List<StreamSubscription<List<int>>>.of(_activeSubs)) {
      unawaited(s.cancel());
    }
    _activeSubs.clear();
    for (final c in List<StreamController<List<int>>>.of(_activeControllers)) {
      if (!c.isClosed) {
        c.addError(const LlmCancelledException());
        unawaited(c.close());
      }
    }
    _activeControllers.clear();
    _inner.close();
  }
}

/// Optional interface implemented by providers that expose a Genkit [gk_model.Model]
/// adapter for multi-turn tool calling & middleware orchestration.
abstract interface class GenkitCapableProvider implements LlmProvider {
  String get baseUrl;
  String get defaultModel;
  AiWebSearchConfig get webSearchConfig;
  LlmTraceObserver? get traceObserver => null;

  /// Whether Tier 1 native web search can be used for [modelName] without
  /// tripping known incompatible wire protocols (e.g. OpenAI Chat Completions
  /// rejecting `web_search_options` on general models).
  bool supportsNativeWebSearchFor({
    required AiWebSearchConfig config,
    required String modelName,
    required bool webSearchEnabled,
  }) => shouldUseNativeWebSearch(
    config: config,
    baseUrl: baseUrl,
    webSearchEnabled: webSearchEnabled,
  );

  gk_core.Model<Map<String, dynamic>> createGenkitModel({
    String? modelOverride,
    AiCitationCollector? citationCollector,
    AiStepLedgerController? ledgerController,
    bool enableNativeWebSearch = false,
    LlmCancelToken? cancelToken,
    String? featureTag,
    String? runId,
    String? stageLabel,
    void Function(LlmTraceEvent event)? onTraceEvent,
  });
}

/// OpenAI-compatible [LlmProvider] with cooperative stream abort, safe
/// `max_tokens` / `max_completion_tokens` negotiation, full Tool Calling,
/// DeepSeek `reasoning_content` replay, Tier 1 native web search pass-through,
/// and Genkit [gk_model.Model] adapter support.
final class OpenAiCompatibleProvider
    implements GenkitCapableProvider, LlmVisionProvider {
  final void Function(String baseUrl, String model, bool supported)?
  onVisionNegotiated;
  static final _unsupportedUntil = <String, DateTime>{};
  String get _visionKey => negotiationKey(_baseUrl, _model);
  @override
  bool get visionSupported =>
      _unsupportedUntil[_visionKey]?.isAfter(DateTime.now()) != true;
  @override
  Future<LlmResponse> inspectImages({
    required String system,
    required String question,
    required List<LlmImageAttachment> images,
    LlmOptions? opts,
    LlmCancelToken? cancelToken,
  }) {
    if (cancelToken?.isCancelled == true) throw const LlmCancelledException();
    if (!visionSupported) throw const LlmVisionUnsupportedException();
    if (images.isEmpty ||
        images.any(
          (i) => !const {'image/jpeg', 'image/png'}.contains(i.mimeType),
        ) ||
        opts?.model != null && opts!.model != _model) {
      throw ArgumentError('请使用当前主模型与 JPEG 或 PNG 图片');
    }
    return _observedChat(
      'inspectImages',
      [LlmMessage.system(system), LlmMessage.user(question)],
      opts,
      cancelToken,
      images: images,
    );
  }

  OpenAiCompatibleProvider({
    required String apiKey,
    required String baseUrl,
    required String model,
    this.traceObserver,
    this.featureTag,
    this.id = 'openai-compatible',
    this.webSearchConfig = const AiWebSearchConfig(),
    this.apiMode = LlmApiMode.auto,
    this.reasoningEffort = LlmReasoningEffort.auto,
    LlmResolvedProtocol? initialResolvedProtocol,
    this.onProtocolNegotiated,
    this.onVisionNegotiated,
    DateTime? visionUnsupportedUntil,
    Duration timeout = const Duration(minutes: 2),
    http.Client Function()? clientFactory,
  }) : _apiKey = apiKey,
       _baseUrl = baseUrl,
       _model = model,
       _timeout = timeout,
       _clientFactory = clientFactory ?? http.Client.new,
       _allowTokenLimitFallback = !_isOfficialOpenAi(baseUrl),
       _useCompletionTokens = _isOfficialOpenAi(baseUrl),
       _initialResolvedProtocol = initialResolvedProtocol {
    final key = negotiationKey(baseUrl, model);
    if (visionUnsupportedUntil != null &&
        visionUnsupportedUntil.isAfter(DateTime.now())) {
      _unsupportedUntil[key] = visionUnsupportedUntil;
    }
    if (initialResolvedProtocol != null &&
        !_negotiatedProtocols.containsKey(key)) {
      _negotiatedProtocols[key] = initialResolvedProtocol;
    }
    final cached = _negotiatedProtocols[key] ?? initialResolvedProtocol;
    _resolvedProtocol = switch (apiMode) {
      LlmApiMode.auto => cached,
      LlmApiMode.responses => LlmResolvedProtocol.responses,
      LlmApiMode.chatCompletions =>
        cached == LlmResolvedProtocol.chatReasoningNone
            ? LlmResolvedProtocol.chatReasoningNone
            : LlmResolvedProtocol.chatCompletions,
    };
    _sharedClient = _createOpenAiClient(httpClient: _clientFactory());
  }

  static final Map<String, LlmResolvedProtocol> _negotiatedProtocols =
      <String, LlmResolvedProtocol>{};

  static final _formats = <(String, bool), LlmStructuredOutputSupport>{};

  LlmResponseFormat _resolveFormat(
    String model,
    bool tools,
    LlmResponseFormat? requested,
  ) {
    if (requested == null ||
        requested.support == LlmStructuredOutputSupport.promptOnly) {
      return const LlmResponseFormat.text();
    }
    return switch (_formats[(negotiationKey(_baseUrl, model), tools)]) {
      LlmStructuredOutputSupport.promptOnly => const LlmResponseFormat.text(),
      LlmStructuredOutputSupport.jsonObject =>
        const LlmResponseFormat.jsonObject(),
      _ => requested,
    };
  }

  bool _rejectsFormat(
    Object error,
    String model,
    bool tools,
    LlmResponseFormat format,
  ) {
    if (format.support == LlmStructuredOutputSupport.promptOnly ||
        error is! oai.ApiException ||
        (error.statusCode != 400 && error.statusCode != 422) ||
        _blockedRetry(error)) {
      return false;
    }
    // A 422 can echo the *entire* request. Match the actual diagnostic,
    // never the input schema or the strict flag on a function definition.
    final field = RegExp(
      r'\b(response_format|json_schema|json_object|strict|grammar|text[., ]+format)\b',
    );
    final rejected = RegExp(
      r'unsupported|not support|doesn.t support|unknown|unrecognized|unrecognised|not (allowed|permitted|available|implemented)|extra_forbidden|only supports|不支持|不允许',
    );
    bool rejects(Object? param, Object? detail) {
      final path = param?.toString().toLowerCase() ?? '';
      if (path.isNotEmpty &&
          (!field.hasMatch(path) || RegExp(r'\btools\b').hasMatch(path))) {
        return false;
      }
      final diagnostic = '$path $detail'.toLowerCase();
      return field.hasMatch(diagnostic) && rejected.hasMatch(diagnostic);
    }

    final details = error.body?['detail'];
    final refused = details is List
        ? details.whereType<Map<String, dynamic>>().any(
            (d) => rejects(d['loc'], '${d['type']} ${d['msg']}'),
          )
        : rejects(
            error.param,
            '${error.code} ${error.message} ${details is String ? details : ''}',
          );
    if (!refused) return false;
    if (_formats.length >= 128) _formats.clear();
    _formats[(
      negotiationKey(_baseUrl, model),
      tools,
    )] = format.support == LlmStructuredOutputSupport.jsonSchema
        ? LlmStructuredOutputSupport.jsonObject
        : LlmStructuredOutputSupport.promptOnly;
    return true;
  }

  bool _blockedRetry(oai.ApiException error) {
    final message = '${error.code} ${error.message} ${error.body}'
        .toLowerCase();
    return _hasOverflowKeyword(message) ||
        RegExp(
          r'insufficient|balance|quota|billing|payment|credit|rate.limit|timeout|timed out|余额|额度|超时|限流',
        ).hasMatch(message);
  }

  static Map<String, Object?> _schema(LlmResponseFormat format) => format.strict
      ? normalizeStrictJsonSchema(format.schema!)
      : format.schema!;

  static oai.ResponseFormat? _chatFormat(LlmResponseFormat format) =>
      switch (format.support) {
        LlmStructuredOutputSupport.jsonSchema => oai.ResponseFormat.jsonSchema(
          name: format.name!,
          schema: _schema(format),
          strict: format.strict,
        ),
        LlmStructuredOutputSupport.jsonObject =>
          oai.ResponseFormat.jsonObject(),
        LlmStructuredOutputSupport.promptOnly => null,
      };

  static oai.TextConfig? _responseText(LlmResponseFormat format) =>
      switch (format.support) {
        LlmStructuredOutputSupport.jsonSchema => oai.TextConfig(
          format: oai.JsonSchemaFormat(
            name: format.name!,
            schema: _schema(format),
            strict: format.strict,
          ),
        ),
        LlmStructuredOutputSupport.jsonObject => const oai.TextConfig(
          format: oai.JsonObjectFormat(),
        ),
        LlmStructuredOutputSupport.promptOnly => null,
      };

  /// Normalized cache key for `(baseUrl, model)` protocol negotiation.
  static String negotiationKey(String baseUrl, String model) {
    final normalizedUrl = baseUrl.trim().toLowerCase().replaceAll(
      RegExp(r'/+$'),
      '',
    );
    return '$normalizedUrl|${model.trim().toLowerCase()}';
  }

  /// Clears cached endpoint wire-protocol negotiations (primarily for tests).
  static void clearNegotiatedCapabilities() {
    _negotiatedProtocols.clear();
    _formats.clear();
    _unsupportedUntil.clear();
  }

  /// The wire protocol resolved for [defaultModel] (from explicit [apiMode],
  /// persisted/in-memory cache, or live probe / fallback).
  LlmResolvedProtocol? get resolvedProtocol => _resolvedProtocol;

  /// True when [LlmApiMode.auto] probed `/v1/responses` on this provider
  /// instance and fell back to `/v1/chat/completions`.
  bool get didAutoFallback => _didAutoFallback;

  LlmResolvedProtocol? _resolvedProtocolFor(String modelName) {
    final key = negotiationKey(_baseUrl, modelName);
    return _negotiatedProtocols[key] ??
        (modelName == _model ? _resolvedProtocol : null);
  }

  bool _shouldStartWithResponses(String modelName) => switch (apiMode) {
    LlmApiMode.responses => true,
    LlmApiMode.chatCompletions => false,
    LlmApiMode.auto => switch (_resolvedProtocolFor(modelName)) {
      LlmResolvedProtocol.chatCompletions ||
      LlmResolvedProtocol.chatReasoningNone => false,
      LlmResolvedProtocol.responses || null => true,
    },
  };

  bool _shouldForceChatReasoningNone(String modelName) =>
      apiMode != LlmApiMode.responses &&
      _resolvedProtocolFor(modelName) == LlmResolvedProtocol.chatReasoningNone;

  void _rememberNegotiatedProtocol(
    String modelName,
    LlmResolvedProtocol protocol, {
    bool fellBackFromResponses = false,
  }) {
    if (_negotiatedProtocols.length > 64) _negotiatedProtocols.clear();
    final key = negotiationKey(_baseUrl, modelName);
    final previous = _negotiatedProtocols[key];
    _negotiatedProtocols[key] = protocol;
    if (modelName == _model) {
      _resolvedProtocol = protocol;
      if (fellBackFromResponses) _didAutoFallback = true;
    }
    final alreadyPersisted = _persistedProtocols[key] == protocol;
    final needsPersist =
        previous != protocol ||
        (modelName == _model &&
            _initialResolvedProtocol != protocol &&
            !alreadyPersisted);
    if (needsPersist) {
      _persistedProtocols[key] = protocol;
      onProtocolNegotiated?.call(_baseUrl, modelName, protocol);
    }
  }

  @override
  final LlmTraceObserver? traceObserver;
  final String? featureTag;
  final LlmApiMode apiMode;
  final LlmReasoningEffort reasoningEffort;
  final void Function(
    String baseUrl,
    String model,
    LlmResolvedProtocol protocol,
  )?
  onProtocolNegotiated;

  @override
  final AiWebSearchConfig webSearchConfig;

  @override
  String get baseUrl => _baseUrl;

  @override
  String get defaultModel => _model;

  String get _tokenParameter =>
      _useCompletionTokens ? 'max_completion_tokens' : 'max_tokens';

  LlmTraceRecorder? _trace(
    String operation,
    List<LlmMessage> messages,
    LlmOptions? opts, {
    String? featureOverride,
    String? runId,
    String? stageLabel,
    String? protocol,
    List<LlmTraceMessage>? structuredMessages,
    void Function(LlmTraceEvent event)? onFinished,
  }) {
    final observer = traceObserver;
    return observer == null || !captureDiagnostics(observer)
        ? null
        : LlmTraceRecorder(
            observer,
            id,
            opts?.model ?? _model,
            operation,
            featureOverride ?? featureTag,
            messages,
            opts?.maxTokens == null ? 'default' : _tokenParameter,
            redactSecrets,
            runId: runId ?? opts?.runId,
            stageLabel: stageLabel ?? opts?.stageLabel,
            protocol: protocol,
            structuredMessages: structuredMessages,
            onFinished:
                onFinished ??
                (opts?.onTraceEvent == null
                    ? null
                    : (ev) => opts!.onTraceEvent!(ev)),
          );
  }

  final String _apiKey;
  final String _baseUrl;
  final String _model;
  final Duration _timeout;
  final http.Client Function() _clientFactory;
  final bool _allowTokenLimitFallback;
  final LlmResolvedProtocol? _initialResolvedProtocol;
  final Map<String, LlmResolvedProtocol> _persistedProtocols =
      <String, LlmResolvedProtocol>{};
  late final oai.OpenAIClient _sharedClient;
  bool _useCompletionTokens;
  LlmResolvedProtocol? _resolvedProtocol;
  bool _didAutoFallback = false;
  bool _closed = false;

  static oai.ReasoningEffort? _toOaiReasoningEffort(
    LlmReasoningEffort effort,
  ) => switch (effort) {
    LlmReasoningEffort.auto => null,
    LlmReasoningEffort.none => oai.ReasoningEffort.none,
    LlmReasoningEffort.low => oai.ReasoningEffort.low,
    LlmReasoningEffort.medium => oai.ReasoningEffort.medium,
    LlmReasoningEffort.high => oai.ReasoningEffort.high,
  };

  static bool isToolsReasoningEffortConflict(Object error) {
    if (error is! oai.ApiException || error.statusCode != 400) return false;
    final msg = error.message.toLowerCase();
    return (msg.contains('function tools') || msg.contains('tools')) &&
        msg.contains('reasoning_effort') &&
        (msg.contains('/v1/responses') ||
            msg.contains('responses') ||
            msg.contains('none'));
  }

  bool _shouldFallbackFromResponses(Object error) {
    if (error is LlmCancelledException ||
        error is oai.AuthenticationException ||
        error is oai.RateLimitException ||
        error is oai.ConnectionException ||
        error is oai.RequestTimeoutException ||
        error is SocketException ||
        error is TimeoutException ||
        _isOverflow(error)) {
      return false;
    }
    if (error is oai.ApiException) {
      if (_blockedRetry(error)) return false;
      final code = error.statusCode;
      return code == 400 ||
          code == 404 ||
          code == 405 ||
          code == 422 ||
          code == 501;
    }
    if (error is FormatException || error is TypeError) {
      return true;
    }
    if (error is oai.StreamException) {
      if (error.cause is FormatException || error.cause is TypeError) {
        return true;
      }
      final msg = error.message.toLowerCase();
      return msg.contains('parse') ||
          msg.contains('format') ||
          msg.contains('json') ||
          msg.contains('unknown') ||
          msg.contains('type') ||
          msg.contains('null');
    }
    return false;
  }

  // A vision model may reject an option (e.g. reasoning_effort) or an
  // individual file. Only a rejection of image input itself lasts 14 days.
  static bool _explicitlyRejectsImages(String message) {
    final text = message.replaceAll(RegExp(r'''[\s_'"`-]+'''), ' ');
    if (RegExp(
      r'format|mime|dimension|size|file type|encoding|base64|resolution|'
      r'reasoning|temperature|detail|image count|格式|大小|尺寸|分辨率|数量',
    ).hasMatch(text)) {
      return false;
    }
    const input =
        r'(?:image(?: url| input)?s?|input image|vision|multimodal)\b';
    const rejects =
        r'(?:not support(?:ed)?|unsupported|doesn.t support|not capable of)'
        r'\s+(?:the |an |this |processing |receiving )?';
    const rejected =
        r'\s+(?:(?:is|are) )?(?:not supported|unsupported|not enabled|not allowed)';
    return RegExp(
      '$rejects$input|$input$rejected'
      r'|only supports? text(?: inputs?)?\b|text only model'
      r'|不支持(?:输入|处理)?(?:图片|图像|视觉|多模态)|仅支持文本',
    ).hasMatch(text);
  }

  static bool _isReasoningEffortUnsupported(Object error) {
    if (error is! oai.ApiException || error.statusCode != 400) return false;
    final msg = error.message.toLowerCase();
    return msg.contains('reasoning_effort') ||
        msg.contains("unsupported parameter: 'reasoning'") ||
        msg.contains('unsupported parameter: "reasoning"');
  }

  @override
  final String id;

  static bool _isOfficialOpenAi(String baseUrl) =>
      Uri.tryParse(baseUrl)?.host.toLowerCase() == 'api.openai.com';

  static bool _isDeepSeekEndpoint(String baseUrl) {
    final host = Uri.tryParse(baseUrl)?.host.toLowerCase() ?? '';
    return host.contains('deepseek');
  }

  oai.OpenAIClient _createOpenAiClient({
    required http.Client httpClient,
    http.Client Function()? streamClientFactory,
  }) {
    return oai.OpenAIClient(
      config: oai.OpenAIConfig(
        authProvider: oai.ApiKeyProvider(_apiKey),
        baseUrl: _baseUrl,
        timeout: _timeout,
        retryPolicy: const oai.RetryPolicy(maxRetries: 0),
      ),
      httpClient: httpClient,
      streamClientFactory: streamClientFactory,
    );
  }

  @override
  bool supportsNativeWebSearchFor({
    required AiWebSearchConfig config,
    required String modelName,
    required bool webSearchEnabled,
  }) {
    if (!shouldUseNativeWebSearch(
      config: config,
      baseUrl: _baseUrl,
      webSearchEnabled: webSearchEnabled,
    )) {
      return false;
    }
    final vendor = detectNativeWebSearchVendor(_baseUrl);
    if (vendor == NativeWebSearchVendor.openai &&
        !_shouldStartWithResponses(modelName)) {
      // OpenAI's Chat Completions `web_search_options` only works on dedicated
      // `*-search-preview` models; standard/reasoning models reject it with 400.
      return modelName.toLowerCase().contains('search-preview');
    }
    return true;
  }

  @override
  gk_core.Model<Map<String, dynamic>> createGenkitModel({
    String? modelOverride,
    AiCitationCollector? citationCollector,
    AiStepLedgerController? ledgerController,
    bool enableNativeWebSearch = false,
    LlmCancelToken? cancelToken,
    String? featureTag,
    String? runId,
    String? stageLabel,
    void Function(LlmTraceEvent event)? onTraceEvent,
  }) {
    final targetModel = (modelOverride != null && modelOverride.isNotEmpty)
        ? modelOverride
        : _model;
    return gk_core.Model<Map<String, dynamic>>(
      name: '$id/$targetModel',
      fn: (request, ctx) => _executeGenkitModelCall(
        request,
        ctx,
        defaultModelName: targetModel,
        citationCollector: citationCollector,
        ledgerController: ledgerController,
        enableNativeWebSearch: enableNativeWebSearch,
        externalCancel: cancelToken,
        featureOverride: featureTag,
        runId: runId,
        stageLabel: stageLabel,
        onTraceEvent: onTraceEvent,
      ),
    );
  }

  Future<gk.ModelResponse> _executeGenkitModelCall(
    gk.ModelRequest request,
    dynamic ctx, {
    required String defaultModelName,
    AiCitationCollector? citationCollector,
    AiStepLedgerController? ledgerController,
    required bool enableNativeWebSearch,
    LlmCancelToken? externalCancel,
    String? featureOverride,
    String? runId,
    String? stageLabel,
    void Function(LlmTraceEvent event)? onTraceEvent,
  }) async {
    final gk.CancellationToken? genkitCancel =
        ctx.cancel as gk.CancellationToken?;
    final streaming = ctx.streamingRequested as bool;
    final void Function(gk.ModelResponseChunk) sendChunk =
        ctx.sendChunk as void Function(gk.ModelResponseChunk);

    final mergedCancel = LlmCancelToken();
    final detachExternal = externalCancel?.addListener(mergedCancel.cancel);
    final detachGenkit = genkitCancel?.onCancel(mergedCancel.cancel);

    final config = request.config ?? const <String, dynamic>{};
    final modelName = (config['model'] as String?) ?? defaultModelName;
    final output = request.output;
    final requested = output?.format != 'json'
        ? null
        : output!.schema == null
        ? const LlmResponseFormat.jsonObject()
        : LlmResponseFormat.jsonSchema(
            name: config['schemaName'] as String? ?? 'output',
            schema: output.schema!,
            strict: output.constrained ?? true,
          );
    final maxTokens = (config['maxOutputTokens'] as num?)?.toInt();
    final temperature = (config['temperature'] as num?)?.toDouble();
    final turnIndex = (config['turnIndex'] as num?)?.toInt();
    final effectiveRunId = (config['runId'] as String?) ?? runId;
    final effectiveStageLabel = (config['stageLabel'] as String?) ?? stageLabel;

    final traceMessages = _toTraceMessages(request.messages);
    final structuredTraceMessages = _toStructuredTraceMessages(
      request.messages,
    );
    final trace = _trace(
      streaming ? 'genkitStream' : 'genkitChat',
      traceMessages,
      LlmOptions(
        model: modelName,
        maxTokens: maxTokens,
        temperature: temperature,
      ),
      featureOverride: featureOverride,
      runId: effectiveRunId,
      stageLabel: effectiveStageLabel,
      structuredMessages: structuredTraceMessages,
      onFinished: onTraceEvent,
    );
    trace?.turnIndex = turnIndex;

    final nativeVendor = enableNativeWebSearch
        ? detectNativeWebSearchVendor(_baseUrl)
        : NativeWebSearchVendor.none;
    var activeNativeVendor = nativeVendor;

    // Collect reasoning_content keyed by assistant message index for DeepSeek replay.
    final reasoningReplayByMsgIndex = <int, String>{};
    final oaiMessages = _convertGenkitMessages(
      request.messages,
      reasoningReplayByMsgIndex: reasoningReplayByMsgIndex,
    );
    final oaiTools = _convertGenkitTools(request.tools);
    final oaiToolChoice = _convertGenkitToolChoice(
      request.toolChoice,
      hasTools: oaiTools != null && oaiTools.isNotEmpty,
    );
    final shouldReplayReasoning =
        _isDeepSeekEndpoint(_baseUrl) || reasoningReplayByMsgIndex.isNotEmpty;

    Object? failure;
    try {
      if (mergedCancel.isCancelled) {
        throw const LlmCancelledException();
      }
      var useCompletionTokens = _useCompletionTokens;
      var useResponsesApi = _shouldStartWithResponses(modelName);
      var effectiveReasoning = _toOaiReasoningEffort(reasoningEffort);
      if (!useResponsesApi &&
          _shouldForceChatReasoningNone(modelName) &&
          effectiveReasoning == null &&
          oaiTools != null &&
          oaiTools.isNotEmpty) {
        effectiveReasoning = oai.ReasoningEffort.none;
      }
      var attemptedTokenFallback = false;
      var attemptedNativeSearchFallback = false;
      var attemptedResponsesFallback = false;
      var attemptedResponsesUpgrade = false;
      var attemptedReasoningNoneFallback = false;
      var attemptedOmitReasoningFallback = false;
      var attemptedOmitTemperatureFallback = false;
      var effectiveTemperature = temperature;
      while (true) {
        final hasTools =
            oaiTools?.isNotEmpty == true ||
            activeNativeVendor != NativeWebSearchVendor.none;
        final format = _resolveFormat(modelName, hasTools, requested);
        trace?.resetAttempt();
        trace?.protocol = useResponsesApi ? 'responses' : 'chatCompletions';
        final activeClients = <http.Client>[];

        http.Client buildDecoratedClient() {
          final raw = _clientFactory();
          final needsDecoration =
              !useResponsesApi &&
              ((shouldReplayReasoning &&
                      reasoningReplayByMsgIndex.isNotEmpty) ||
                  activeNativeVendor != NativeWebSearchVendor.none ||
                  citationCollector != null);
          final client = needsDecoration
              ? ChatBodyDecoratingClient(
                  raw,
                  onMutateRequestBody: (body) {
                    if (shouldReplayReasoning &&
                        reasoningReplayByMsgIndex.isNotEmpty &&
                        body['messages'] is List) {
                      final msgs = body['messages'] as List;
                      for (final entry in reasoningReplayByMsgIndex.entries) {
                        if (entry.key < msgs.length && msgs[entry.key] is Map) {
                          (msgs[entry.key] as Map)['reasoning_content'] =
                              entry.value;
                        }
                      }
                    }
                    if (activeNativeVendor != NativeWebSearchVendor.none) {
                      decorateNativeWebSearchBody(body, activeNativeVendor);
                    }
                  },
                  onInspectResponseJson: citationCollector == null
                      ? null
                      : (payload) => extractNativeWebCitations(
                          payload,
                          citationCollector,
                        ),
                )
              : raw;
          activeClients.add(client);
          return client;
        }

        final reqHttp = buildDecoratedClient();
        final client = _createOpenAiClient(
          httpClient: reqHttp,
          streamClientFactory: buildDecoratedClient,
        );
        final abortCompleter = Completer<void>();
        final removeCancel = mergedCancel.addListener(() {
          if (!abortCompleter.isCompleted) abortCompleter.complete();
          for (final c in List<http.Client>.of(activeClients)) {
            c.close();
          }
        });

        var receivedAnyOutput = false;
        try {
          if (useResponsesApi) {
            final res = await _executeResponsesGenkitCall(
              client: client,
              request: request,
              format: format,
              modelName: modelName,
              maxTokens: maxTokens,
              temperature: effectiveTemperature,
              reasoningEffort: effectiveReasoning,
              enableNativeWebSearch:
                  activeNativeVendor != NativeWebSearchVendor.none,
              streaming: streaming,
              abortTrigger: abortCompleter.future,
              mergedCancel: mergedCancel,
              sendChunk: sendChunk,
              onOutputStarted: () => receivedAnyOutput = true,
              citationCollector: citationCollector,
              ledgerController: ledgerController,
              trace: trace,
            );
            if (apiMode == LlmApiMode.auto) {
              _rememberNegotiatedProtocol(
                modelName,
                LlmResolvedProtocol.responses,
              );
            }
            return res;
          }

          final chatReq = oai.ChatCompletionCreateRequest(
            model: modelName,
            messages: oaiMessages,
            responseFormat: _chatFormat(format),
            maxTokens: useCompletionTokens ? null : maxTokens,
            maxCompletionTokens: useCompletionTokens ? maxTokens : null,
            temperature: effectiveTemperature,
            reasoningEffort: effectiveReasoning,
            tools: oaiTools,
            toolChoice: oaiToolChoice,
            streamOptions: streaming
                ? const oai.StreamOptions(includeUsage: true)
                : null,
          );

          if (streaming) {
            final textBuf = StringBuffer();
            final reasoningBuf = StringBuffer();
            final toolAccum = <int, _StreamingToolCall>{};
            LlmUsage? usage;
            String? finishReason;

            final stream = client.chat.completions.createStream(
              chatReq,
              abortTrigger: abortCompleter.future,
            );
            final iter = StreamIterator<oai.ChatStreamEvent>(stream);
            final cancelCompleter = Completer<bool>();
            final detachRace = mergedCancel.addListener(() {
              if (!cancelCompleter.isCompleted) cancelCompleter.complete(false);
            });
            try {
              while (true) {
                if (mergedCancel.isCancelled) {
                  throw const LlmCancelledException();
                }
                final moveFuture = iter.moveNext();
                // Attach an error handler so if cancel wins the race and
                // closing the HTTP client later fails moveFuture, it never
                // becomes an unhandled async error.
                unawaited(moveFuture.catchError((Object _) => false));
                final hasNext = await Future.any<bool>(<Future<bool>>[
                  moveFuture,
                  cancelCompleter.future,
                ]);
                if (mergedCancel.isCancelled) {
                  throw const LlmCancelledException();
                }
                if (!hasNext) break;
                final event = iter.current;
                final choice = event.firstChoice;
                final delta = choice?.delta;
                if (delta != null) {
                  final reasoning = delta.reasoningContent;
                  if (reasoning != null && reasoning.isNotEmpty) {
                    reasoningBuf.write(reasoning);
                    trace?.addReasoning(reasoning);
                  }
                  final text = delta.content;
                  if (text != null && text.isNotEmpty) {
                    receivedAnyOutput = true;
                    textBuf.write(text);
                    trace?.add(text);
                    sendChunk(
                      gk.ModelResponseChunk(
                        role: gk.Role.model,
                        content: <gk.Part>[gk.TextPart(text: text)],
                      ),
                    );
                  }
                  final toolDeltas = delta.toolCalls;
                  if (toolDeltas != null && toolDeltas.isNotEmpty) {
                    receivedAnyOutput = true;
                    for (final td in toolDeltas) {
                      final slot = toolAccum.putIfAbsent(
                        td.index,
                        () => _StreamingToolCall(td.index),
                      );
                      if (td.id != null && td.id!.isNotEmpty) slot.id = td.id!;
                      if (td.function?.name != null &&
                          td.function!.name!.isNotEmpty) {
                        slot.name = td.function!.name!;
                      }
                      if (td.function?.arguments != null) {
                        slot.argsBuffer.write(td.function!.arguments!);
                      }
                    }
                  }
                }
                if (choice?.finishReason != null) {
                  finishReason = choice!.finishReason!.value;
                }
                final u = _usage(event.usage);
                if (u != null) usage = u;
              }
            } catch (error) {
              // Usage can trail the final choice. A disconnect in that gap
              // must not cause a completed turn to be generated twice.
              if (config['requireStreamEnd'] != true ||
                  finishReason == null ||
                  !_isTransientTransport(error)) {
                rethrow;
              }
            } finally {
              detachRace();
              unawaited(iter.cancel().catchError((Object _) {}));
            }

            if (mergedCancel.isCancelled) {
              throw const LlmCancelledException();
            }

            if (config['requireStreamEnd'] == true && finishReason == null) {
              throw const LlmNetworkException('模型连接在返回结束标记前断开');
            }
            final parts = <gk.Part>[];
            final reasoningText = reasoningBuf.toString();
            if (reasoningText.isNotEmpty) {
              parts.add(gk.ReasoningPart(reasoning: reasoningText));
              if (trace != null && !trace.hasReasoning) {
                trace.addReasoning(reasoningText);
              }
            }
            final fullText = textBuf.toString();
            if (fullText.isNotEmpty) {
              parts.add(gk.TextPart(text: fullText));
            }
            final sortedCalls = toolAccum.values.toList()
              ..sort((a, b) => a.index.compareTo(b.index));
            for (final tc in sortedCalls) {
              final callId = tc.id.isNotEmpty ? tc.id : 'call_${tc.index}';
              final rawArgs = tc.argsBuffer.toString();
              trace?.addToolCall(id: callId, name: tc.name, arguments: rawArgs);
              parts.add(
                gk.ToolRequestPart(
                  toolRequest: gk.ToolRequest(
                    ref: callId,
                    name: tc.name,
                    input: _decodeToolArguments(rawArgs),
                  ),
                ),
              );
            }
            trace
              ?..protocol = 'chatCompletions'
              ..toolCallsCount = sortedCalls.length
              ..usage = usage
              ..reason = finishReason;

            if (attemptedReasoningNoneFallback &&
                effectiveReasoning == oai.ReasoningEffort.none) {
              _rememberNegotiatedProtocol(
                modelName,
                LlmResolvedProtocol.chatReasoningNone,
                fellBackFromResponses: attemptedResponsesFallback,
              );
            } else if (attemptedResponsesFallback &&
                apiMode == LlmApiMode.auto) {
              _rememberNegotiatedProtocol(
                modelName,
                LlmResolvedProtocol.chatCompletions,
                fellBackFromResponses: true,
              );
            }

            return gk.ModelResponse(
              message: gk.Message(role: gk.Role.model, content: parts),
              finishReason: _mapFinishReason(finishReason),
              usage: _toGenkitUsage(usage),
              custom: <String, dynamic>{
                'rawFinishReason': ?finishReason,
                if (activeNativeVendor != NativeWebSearchVendor.none)
                  'nativeWebSearchVendor': activeNativeVendor.name,
              },
            );
          } else {
            final response = await client.chat.completions.create(chatReq);
            if (mergedCancel.isCancelled) {
              throw const LlmCancelledException();
            }
            final first = response.firstChoice;
            final msg = first?.message;
            final parts = <gk.Part>[];
            final reasoning = msg?.reasoningContent;
            if (reasoning != null && reasoning.isNotEmpty) {
              parts.add(gk.ReasoningPart(reasoning: reasoning));
              trace?.addReasoning(reasoning);
            }
            final content = msg?.content;
            if (content != null && content.isNotEmpty) {
              parts.add(gk.TextPart(text: content));
              trace?.add(content);
            }
            final toolCalls = msg?.toolCalls ?? const <oai.ToolCall>[];
            for (final tc in toolCalls) {
              trace?.addToolCall(
                id: tc.id,
                name: tc.function.name,
                arguments: tc.function.arguments,
              );
              parts.add(
                gk.ToolRequestPart(
                  toolRequest: gk.ToolRequest(
                    ref: tc.id,
                    name: tc.function.name,
                    input: _decodeToolArguments(tc.function.arguments),
                  ),
                ),
              );
            }
            final usage = _usage(response.usage);
            final finishReason = first?.finishReason?.value;
            trace
              ?..protocol = 'chatCompletions'
              ..toolCallsCount = toolCalls.length
              ..usage = usage
              ..reason = finishReason;

            if (attemptedReasoningNoneFallback &&
                effectiveReasoning == oai.ReasoningEffort.none) {
              _rememberNegotiatedProtocol(
                modelName,
                LlmResolvedProtocol.chatReasoningNone,
                fellBackFromResponses: attemptedResponsesFallback,
              );
            } else if (attemptedResponsesFallback &&
                apiMode == LlmApiMode.auto) {
              _rememberNegotiatedProtocol(
                modelName,
                LlmResolvedProtocol.chatCompletions,
                fellBackFromResponses: true,
              );
            }

            return gk.ModelResponse(
              message: gk.Message(role: gk.Role.model, content: parts),
              finishReason: _mapFinishReason(finishReason),
              usage: _toGenkitUsage(usage),
              custom: <String, dynamic>{
                'rawFinishReason': ?finishReason,
                if (activeNativeVendor != NativeWebSearchVendor.none)
                  'nativeWebSearchVendor': activeNativeVendor.name,
              },
            );
          }
        } catch (error) {
          if (mergedCancel.isCancelled) {
            throw const LlmCancelledException();
          }
          if (!receivedAnyOutput &&
              _rejectsFormat(error, modelName, hasTools, format)) {
            trace?.negotiation = 'fallback: unsupported ${format.support.name}';
            continue;
          }
          if (!receivedAnyOutput &&
              !attemptedOmitReasoningFallback &&
              effectiveReasoning != null &&
              _isReasoningEffortUnsupported(error) &&
              !isToolsReasoningEffortConflict(error)) {
            trace?.negotiation = 'fallback: omit unsupported reasoning_effort';
            attemptedOmitReasoningFallback = true;
            effectiveReasoning = null;
            continue;
          }
          if (!receivedAnyOutput &&
              !attemptedOmitTemperatureFallback &&
              effectiveTemperature != null &&
              _isTemperatureUnsupported(error)) {
            trace?.negotiation = 'fallback: omit unsupported temperature';
            attemptedOmitTemperatureFallback = true;
            effectiveTemperature = null;
            continue;
          }
          if (!receivedAnyOutput &&
              !attemptedNativeSearchFallback &&
              activeNativeVendor != NativeWebSearchVendor.none &&
              _isNativeSearchUnsupported(error)) {
            attemptedNativeSearchFallback = true;
            activeNativeVendor = NativeWebSearchVendor.none;
            continue;
          }
          if (!receivedAnyOutput &&
              useResponsesApi &&
              apiMode == LlmApiMode.auto &&
              !attemptedResponsesFallback &&
              _shouldFallbackFromResponses(error)) {
            if (attemptedResponsesUpgrade &&
                !attemptedReasoningNoneFallback &&
                effectiveReasoning != oai.ReasoningEffort.none) {
              trace?.negotiation =
                  'fallback: /v1/responses unsupported -> chat/completions (reasoning_effort=none)';
              useResponsesApi = false;
              attemptedResponsesFallback = true;
              attemptedReasoningNoneFallback = true;
              effectiveReasoning = oai.ReasoningEffort.none;
              continue;
            }
            trace?.negotiation =
                'fallback: /v1/responses -> /v1/chat/completions';
            useResponsesApi = false;
            attemptedResponsesFallback = true;
            continue;
          }
          if (!receivedAnyOutput &&
              !useResponsesApi &&
              isToolsReasoningEffortConflict(error)) {
            if (apiMode == LlmApiMode.auto &&
                !attemptedResponsesFallback &&
                !attemptedResponsesUpgrade) {
              trace?.negotiation =
                  'fallback: chat/completions -> /v1/responses (tools + reasoning)';
              attemptedResponsesUpgrade = true;
              useResponsesApi = true;
              continue;
            }
            if (!attemptedReasoningNoneFallback &&
                effectiveReasoning != oai.ReasoningEffort.none) {
              trace?.negotiation =
                  'fallback: reasoning_effort -> none (tools on chat/completions)';
              attemptedReasoningNoneFallback = true;
              effectiveReasoning = oai.ReasoningEffort.none;
              continue;
            }
          }
          if (!receivedAnyOutput &&
              !useResponsesApi &&
              !attemptedTokenFallback &&
              maxTokens != null &&
              _canUseAlternateTokenLimit(error, useCompletionTokens)) {
            trace?.negotiation =
                'fallback: ${useCompletionTokens ? 'max_completion_tokens' : 'max_tokens'} -> $_tokenParameter';
            attemptedTokenFallback = true;
            useCompletionTokens = !useCompletionTokens;
            continue;
          }
          throw _mapError(error);
        } finally {
          removeCancel();
          for (final c in activeClients) {
            c.close();
          }
          client.close();
        }
      }
    } catch (e) {
      failure = e;
      rethrow;
    } finally {
      detachExternal?.call();
      detachGenkit?.call();
      trace?.finish(failure);
    }
  }

  static bool _isNativeSearchUnsupported(Object error) {
    if (error is! oai.ApiException || error.statusCode != 400) return false;
    final msg = error.message.toLowerCase();
    return msg.contains('web_search_options') ||
        msg.contains('enable_search') ||
        msg.contains('search_options') ||
        msg.contains('plugins') ||
        msg.contains('web search');
  }

  Future<gk.ModelResponse> _executeResponsesGenkitCall({
    required oai.OpenAIClient client,
    required gk.ModelRequest request,
    required LlmResponseFormat format,
    required String modelName,
    required int? maxTokens,
    required double? temperature,
    required oai.ReasoningEffort? reasoningEffort,
    required bool enableNativeWebSearch,
    required bool streaming,
    required Future<void> abortTrigger,
    required LlmCancelToken mergedCancel,
    required void Function(gk.ModelResponseChunk) sendChunk,
    required void Function() onOutputStarted,
    AiCitationCollector? citationCollector,
    AiStepLedgerController? ledgerController,
    LlmTraceRecorder? trace,
  }) async {
    final (:instructions, :inputItems) = _convertGenkitMessagesToResponses(
      request.messages,
    );
    final tools = _convertGenkitToolsToResponseTools(
      request.tools,
      includeWebSearch: enableNativeWebSearch,
    );
    final toolChoice = _convertGenkitToolChoiceToResponse(
      request.toolChoice,
      hasTools: tools != null && tools.isNotEmpty,
    );
    final effectiveTemp =
        reasoningEffort != null && reasoningEffort != oai.ReasoningEffort.none
        ? null
        : temperature;
    final clampedMaxOut = maxTokens == null
        ? null
        : (maxTokens < 16 ? 16 : maxTokens);

    final req = oai.CreateResponseRequest(
      model: modelName,
      instructions: instructions,
      text: _responseText(format),
      input: oai.ResponseInput.fromOutputItems(inputItems),
      maxOutputTokens: clampedMaxOut,
      temperature: effectiveTemp,
      reasoning: reasoningEffort == null
          ? null
          : oai.ReasoningConfig(effort: reasoningEffort),
      tools: tools,
      toolChoice: toolChoice,
      include: enableNativeWebSearch
          ? const <oai.Include>[oai.Include.webSearchActionSources]
          : null,
      store: false,
    );

    if (streaming) {
      final textBuf = StringBuffer();
      final reasoningBuf = StringBuffer();
      final functionCalls = <oai.FunctionCallOutputItemResponse>[];
      final reasoningItems = <oai.ReasoningItem>[];
      final webSearchStepIds = <String, String>{};
      final webSearchStartMs = <String, int>{};
      final webSearchCalls = <oai.WebSearchCallOutputItem>[];
      final watch = Stopwatch()..start();
      LlmUsage? usage;
      String? finishReason;
      oai.Response? finalResponse;

      void ensureWebSearchStarted(String itemId, {String? detail}) {
        if (ledgerController == null) return;
        final existing = webSearchStepIds[itemId];
        if (existing != null) {
          if (detail != null) {
            ledgerController.updateStep(existing, detail: detail);
          }
          return;
        }
        webSearchStartMs[itemId] = watch.elapsedMilliseconds;
        webSearchStepIds[itemId] = ledgerController.startStep(
          phase: AiRunPhase.tooling,
          toolName: 'web_search',
          title: '正在原生联网查证',
          detail: detail ?? 'OpenAI Responses 原生检索中',
          canSkip: false,
        );
      }

      void finishWebSearchItem(oai.WebSearchCallOutputItem item) {
        webSearchCalls.add(item);
        if (ledgerController == null) return;
        ensureWebSearchStarted(item.id);
        final stepId = webSearchStepIds[item.id]!;
        final started = webSearchStartMs[item.id] ?? 0;
        final elapsed = (watch.elapsedMilliseconds - started).clamp(0, 600000);
        final meta = _describeNativeWebSearchItem(item);
        ledgerController.updateStep(
          stepId,
          status: item.status == oai.WebSearchCallStatus.failed
              ? AiStepStatus.failed
              : AiStepStatus.done,
          title: meta.title,
          detail: meta.detail,
          durationMs: elapsed,
          artifacts: meta.artifacts,
          canSkip: false,
        );
      }

      final stream = client.responses.createStream(
        req,
        abortTrigger: abortTrigger,
      );
      final iter = StreamIterator<oai.ResponseStreamEvent>(stream);
      final cancelCompleter = Completer<bool>();
      final detachRace = mergedCancel.addListener(() {
        if (!cancelCompleter.isCompleted) cancelCompleter.complete(false);
      });
      try {
        while (true) {
          if (mergedCancel.isCancelled) {
            throw const LlmCancelledException();
          }
          final moveFuture = iter.moveNext();
          unawaited(moveFuture.catchError((Object _) => false));
          final hasNext = await Future.any<bool>(<Future<bool>>[
            moveFuture,
            cancelCompleter.future,
          ]);
          if (mergedCancel.isCancelled) {
            throw const LlmCancelledException();
          }
          if (!hasNext) break;
          final event = iter.current;
          switch (event) {
            case oai.OutputTextDeltaEvent(:final delta):
              if (delta.isNotEmpty) {
                onOutputStarted();
                textBuf.write(delta);
                trace?.add(delta);
                sendChunk(
                  gk.ModelResponseChunk(
                    role: gk.Role.model,
                    content: <gk.Part>[gk.TextPart(text: delta)],
                  ),
                );
              }
            case oai.ReasoningTextDeltaEvent(:final delta):
              if (delta.isNotEmpty) reasoningBuf.write(delta);
            case oai.ReasoningSummaryTextDeltaEvent(:final delta):
              if (delta.isNotEmpty) reasoningBuf.write(delta);
            case oai.ResponseWebSearchCallInProgressEvent(:final itemId):
              ensureWebSearchStarted(itemId, detail: '准备原生联网检索');
            case oai.ResponseWebSearchCallSearchingEvent(:final itemId):
              ensureWebSearchStarted(itemId, detail: '正在检索网页来源');
            case oai.ResponseWebSearchCallCompletedEvent(:final itemId):
              final stepId = webSearchStepIds[itemId];
              if (stepId != null && ledgerController != null) {
                ledgerController.updateStep(stepId, detail: '正在整理检索来源');
              }
            case oai.OutputTextAnnotationAddedEvent(:final annotation):
              if (citationCollector != null && annotation is oai.UrlCitation) {
                citationCollector.registerWeb(
                  url: annotation.url,
                  title: annotation.title,
                  meta: '原生联网引用',
                );
              }
            case oai.OutputItemDoneEvent(:final item):
              if (item is oai.FunctionCallOutputItemResponse) {
                onOutputStarted();
                functionCalls.add(item);
              } else if (item is oai.ReasoningItem) {
                reasoningItems.add(item);
              } else if (item is oai.WebSearchCallOutputItem) {
                finishWebSearchItem(item);
              } else if (item is oai.MessageOutputItem &&
                  citationCollector != null) {
                _extractMessageItemAnnotations(item, citationCollector);
              }
            case oai.ResponseCompletedEvent(:final response):
              finalResponse = response;
              usage = _responseUsage(response.usage) ?? usage;
              finishReason = _responsesFinishReason(response);
            case oai.ResponseIncompleteEvent(:final response):
              finalResponse = response;
              usage = _responseUsage(response.usage) ?? usage;
              finishReason = _responsesFinishReason(response);
            case oai.ResponseFailedEvent(:final response):
              final errMsg = response.error?.message ?? '模型响应失败';
              throw LlmOtherException(redactSecrets(errMsg));
            case oai.ErrorEvent(:final message):
              throw LlmOtherException(redactSecrets(message));
            default:
              break;
          }
          if (finalResponse != null &&
              request.config?['requireStreamEnd'] == true) {
            break;
          }
        }
      } finally {
        detachRace();
        unawaited(iter.cancel().catchError((Object _) {}));
      }

      if (mergedCancel.isCancelled) {
        throw const LlmCancelledException();
      }

      if (finalResponse == null &&
          request.config?['requireStreamEnd'] == true) {
        throw const LlmNetworkException('模型连接在返回结束标记前断开');
      }
      if (finalResponse != null) {
        if (functionCalls.isEmpty) {
          functionCalls.addAll(finalResponse.functionCalls);
        }
        if (reasoningItems.isEmpty) {
          reasoningItems.addAll(finalResponse.reasoningItems);
        }
        if (webSearchCalls.isEmpty) {
          for (final ws in finalResponse.webSearchCalls) {
            finishWebSearchItem(ws);
          }
        }
        if (textBuf.isEmpty && finalResponse.outputText.isNotEmpty) {
          textBuf.write(finalResponse.outputText);
          trace?.add(finalResponse.outputText);
        }
        if (citationCollector != null) {
          for (final item in finalResponse.output) {
            if (item is oai.MessageOutputItem) {
              _extractMessageItemAnnotations(item, citationCollector);
            }
          }
        }
      }

      final parts = _buildGenkitPartsFromResponses(
        text: textBuf.toString(),
        reasoningText: reasoningBuf.toString(),
        reasoningItems: reasoningItems,
        functionCalls: functionCalls,
      );
      final combinedReasoning = _collectResponsesReasoningText(
        reasoningBuf.toString(),
        reasoningItems,
      );
      if (combinedReasoning.isNotEmpty) {
        trace?.addReasoning(combinedReasoning);
      }
      for (final fc in functionCalls) {
        trace?.addToolCall(
          id: fc.callId,
          name: fc.name,
          arguments: fc.arguments,
        );
      }
      for (final ws in webSearchCalls) {
        trace?.addToolCall(
          id: ws.id,
          name: 'web_search',
          arguments: jsonEncode(ws.toJson()),
        );
      }
      trace
        ?..protocol = 'responses'
        ..toolCallsCount = functionCalls.length + webSearchCalls.length
        ..usage = usage
        ..reason = finishReason;

      return gk.ModelResponse(
        message: gk.Message(role: gk.Role.model, content: parts),
        finishReason: _mapFinishReason(finishReason),
        usage: _toGenkitUsage(usage),
        custom: <String, dynamic>{
          'rawFinishReason': ?finishReason,
          'wireProtocol': 'responses',
          if (webSearchCalls.isNotEmpty)
            'nativeWebSearchCount': webSearchCalls.length,
        },
      );
    }

    final response = await client.responses.create(
      req,
      abortTrigger: abortTrigger,
    );
    if (mergedCancel.isCancelled) {
      throw const LlmCancelledException();
    }
    if (response.status == oai.ResponseStatus.failed) {
      throw LlmOtherException(
        redactSecrets(response.error?.message ?? '模型响应失败'),
      );
    }
    final text = response.outputText;
    if (text.isNotEmpty) {
      onOutputStarted();
      trace?.add(text);
    }
    final webSearchCalls = response.webSearchCalls;
    if (ledgerController != null) {
      for (final ws in webSearchCalls) {
        final meta = _describeNativeWebSearchItem(ws);
        final stepId = ledgerController.startStep(
          phase: AiRunPhase.tooling,
          toolName: 'web_search',
          title: meta.title,
          detail: meta.detail,
        );
        ledgerController.updateStep(
          stepId,
          status: ws.status == oai.WebSearchCallStatus.failed
              ? AiStepStatus.failed
              : AiStepStatus.done,
          detail: meta.detail,
          artifacts: meta.artifacts,
          canSkip: false,
        );
      }
    }
    if (citationCollector != null) {
      for (final item in response.output) {
        if (item is oai.MessageOutputItem) {
          _extractMessageItemAnnotations(item, citationCollector);
        }
      }
    }
    final functionCalls = response.functionCalls;
    final reasoningItems = response.reasoningItems;
    final usage = _responseUsage(response.usage);
    final finishReason = _responsesFinishReason(response);
    final parts = _buildGenkitPartsFromResponses(
      text: text,
      reasoningText: '',
      reasoningItems: reasoningItems,
      functionCalls: functionCalls,
    );
    final combinedReasoning = _collectResponsesReasoningText(
      '',
      reasoningItems,
    );
    if (combinedReasoning.isNotEmpty) {
      trace?.addReasoning(combinedReasoning);
    }
    for (final fc in functionCalls) {
      trace?.addToolCall(id: fc.callId, name: fc.name, arguments: fc.arguments);
    }
    for (final ws in webSearchCalls) {
      trace?.addToolCall(
        id: ws.id,
        name: 'web_search',
        arguments: jsonEncode(ws.toJson()),
      );
    }
    trace
      ?..protocol = 'responses'
      ..toolCallsCount = functionCalls.length + webSearchCalls.length
      ..usage = usage
      ..reason = finishReason;

    return gk.ModelResponse(
      message: gk.Message(role: gk.Role.model, content: parts),
      finishReason: _mapFinishReason(finishReason),
      usage: _toGenkitUsage(usage),
      custom: <String, dynamic>{
        'rawFinishReason': ?finishReason,
        'wireProtocol': 'responses',
        if (webSearchCalls.isNotEmpty)
          'nativeWebSearchCount': webSearchCalls.length,
      },
    );
  }

  static ({String title, String detail, List<String> artifacts})
  _describeNativeWebSearchItem(oai.WebSearchCallOutputItem item) {
    final action = item.action;
    if (action is oai.WebSearchActionSearch) {
      final queries = <String>[
        ...?action.queries,
        if ((action.queries == null || action.queries!.isEmpty) &&
            action.query != null &&
            action.query!.trim().isNotEmpty)
          action.query!.trim(),
      ].where((q) => q.trim().isNotEmpty).toList();
      final leadQuery = queries.isNotEmpty ? queries.first : '';
      final sources = action.sources ?? const <oai.WebSearchActionSource>[];
      final domains = <String>[];
      for (final s in sources) {
        final d = extractWebDomain(s.url);
        if (d.isNotEmpty && !domains.contains(d) && domains.length < 4) {
          domains.add(d);
        }
      }
      final title = leadQuery.isNotEmpty
          ? '原生联网检索「${_clipInline(leadQuery, 28)}」'
          : '原生联网检索';
      final detailParts = <String>[
        if (queries.length > 1) '共 ${queries.length} 条查询',
        if (sources.isNotEmpty) '查阅 ${sources.length} 个来源' else '检索完成',
      ];
      return (
        title: title,
        detail: detailParts.join(' · '),
        artifacts: domains,
      );
    }
    if (action is oai.WebSearchActionOpenPage) {
      final url = action.url?.trim() ?? '';
      final domain = url.isNotEmpty ? extractWebDomain(url) : '';
      return (
        title: domain.isNotEmpty ? '原生联网直读 $domain' : '原生联网打开网页',
        detail: url.isNotEmpty ? _clipInline(url, 60) : '已读取目标页面',
        artifacts: domain.isNotEmpty ? <String>[domain] : const <String>[],
      );
    }
    if (action is oai.WebSearchActionFind) {
      final pattern = action.pattern.trim();
      return (
        title: pattern.isNotEmpty
            ? '页内查找「${_clipInline(pattern, 24)}」'
            : '页内查找',
        detail: '已在网页中定位关键片段',
        artifacts: const <String>[],
      );
    }
    return (
      title: '原生联网查证',
      detail: item.status == oai.WebSearchCallStatus.failed
          ? '原生联网调用受限'
          : '检索完成',
      artifacts: const <String>[],
    );
  }

  static String _clipInline(String value, int maxRunes) {
    final clean = value.replaceAll(RegExp(r'\s+'), ' ').trim();
    final runes = clean.runes.toList();
    if (runes.length <= maxRunes) return clean;
    return '${String.fromCharCodes(runes.take(maxRunes))}…';
  }

  static List<gk.Part> _buildGenkitPartsFromResponses({
    required String text,
    required String reasoningText,
    required List<oai.ReasoningItem> reasoningItems,
    required List<oai.FunctionCallOutputItemResponse> functionCalls,
  }) {
    final parts = <gk.Part>[];
    if (reasoningItems.isNotEmpty) {
      for (final ri in reasoningItems) {
        final summaryText = ri.summary.map((s) => s.text).join('\n');
        parts.add(
          gk.ReasoningPart(
            reasoning: summaryText.isNotEmpty ? summaryText : reasoningText,
            custom: <String, dynamic>{'responseReasoningItem': ri.toJson()},
          ),
        );
      }
    } else if (reasoningText.isNotEmpty) {
      parts.add(gk.ReasoningPart(reasoning: reasoningText));
    }
    if (text.isNotEmpty) {
      parts.add(gk.TextPart(text: text));
    }
    for (final fc in functionCalls) {
      parts.add(
        gk.ToolRequestPart(
          toolRequest: gk.ToolRequest(
            ref: fc.callId,
            name: fc.name,
            input: _decodeToolArguments(fc.arguments),
          ),
        ),
      );
    }
    return parts;
  }

  static void _extractMessageItemAnnotations(
    oai.MessageOutputItem item,
    AiCitationCollector collector,
  ) {
    for (final content in item.content) {
      if (content is oai.OutputTextContent && content.annotations != null) {
        for (final ann in content.annotations!) {
          if (ann is oai.UrlCitation) {
            collector.registerWeb(
              url: ann.url,
              title: ann.title,
              meta: '原生联网引用',
            );
          }
        }
      }
    }
  }

  static ({String? instructions, List<Map<String, dynamic>> inputItems})
  _convertGenkitMessagesToResponses(List<gk.Message> messages) {
    final sysParts = <String>[];
    final items = <Map<String, dynamic>>[];

    for (final msg in messages) {
      switch (msg.role.value) {
        case 'system':
          final t = msg.text.trim();
          if (t.isNotEmpty) sysParts.add(t);
        case 'user':
          items.add(oai.MessageItem.userText(msg.text).toJson());
        case 'model':
          final textBuf = StringBuffer();
          for (final part in msg.content) {
            if (part.isReasoning) {
              final rawItem = part.custom?['responseReasoningItem'];
              if (rawItem is Map<String, dynamic>) {
                items.add(rawItem);
              }
            } else if (part.isText) {
              textBuf.write(part.text ?? '');
            } else if (part.isToolRequest) {
              if (textBuf.isNotEmpty) {
                items.add(
                  oai.MessageItem.assistantText(textBuf.toString()).toJson(),
                );
                textBuf.clear();
              }
              final tr = part.toolRequest!;
              items.add(
                oai.FunctionCallItem(
                  callId: tr.ref ?? 'call_${items.length}',
                  name: tr.name,
                  arguments: jsonEncode(tr.input ?? const <String, Object?>{}),
                ).toJson(),
              );
            }
          }
          if (textBuf.isNotEmpty) {
            items.add(
              oai.MessageItem.assistantText(textBuf.toString()).toJson(),
            );
          }
        case 'tool':
          for (final part in msg.content) {
            if (!part.isToolResponse) continue;
            final resp = part.toolResponse!;
            final output = resp.output is String
                ? resp.output as String
                : jsonEncode(resp.output);
            items.add(
              oai.FunctionCallOutputItem.string(
                callId: resp.ref ?? 'call_0',
                output: output,
              ).toJson(),
            );
          }
      }
    }
    return (
      instructions: sysParts.isEmpty ? null : sysParts.join('\n\n'),
      inputItems: items,
    );
  }

  static List<oai.ResponseTool>? _convertGenkitToolsToResponseTools(
    List<gk.ToolDefinition>? tools, {
    required bool includeWebSearch,
  }) {
    final out = <oai.ResponseTool>[
      if (tools != null)
        for (final t in tools)
          oai.ResponseTool.function(
            name: t.name,
            description: t.description,
            parameters:
                t.inputSchema ??
                const <String, dynamic>{
                  'type': 'object',
                  'properties': <String, dynamic>{},
                },
          ),
      if (includeWebSearch)
        oai.ResponseTool.webSearch(
          userLocation: const oai.ApproximateLocation(country: 'CN'),
        ),
    ];
    return out.isEmpty ? null : out;
  }

  static oai.ResponseToolChoice? _convertGenkitToolChoiceToResponse(
    gk.ToolChoice? choice, {
    required bool hasTools,
  }) {
    if (!hasTools || choice == null) return null;
    return switch (choice.value) {
      'auto' => const oai.ResponseToolChoiceAuto(),
      'required' => const oai.ResponseToolChoiceRequired(),
      'none' => const oai.ResponseToolChoiceNone(),
      _ => const oai.ResponseToolChoiceAuto(),
    };
  }

  static LlmUsage? _responseUsage(oai.ResponseUsage? usage) => usage == null
      ? null
      : LlmUsage(
          promptTokens: usage.inputTokens,
          completionTokens: usage.outputTokens,
          cachedTokens: usage.inputTokensDetails?.cachedTokens,
        );

  static String? _responsesFinishReason(oai.Response response) {
    if (response.status == oai.ResponseStatus.incomplete &&
        response.incompleteDetails?.reason == 'max_output_tokens') {
      return 'length';
    }
    if (response.hasToolCalls) return 'tool_calls';
    return 'stop';
  }

  static bool isToolsUnsupportedError(Object error) {
    final text = (error is LlmException ? error.message : error.toString())
        .toLowerCase();
    final is400 =
        (error is LlmException && error.statusCode == 400) ||
        (error is oai.ApiException && error.statusCode == 400);
    if (!is400 && !text.contains('400')) return false;
    return text.contains('does not support tools') ||
        text.contains('tools is not supported') ||
        text.contains('tool_choice') ||
        text.contains('function calling is not supported') ||
        text.contains("unsupported parameter: 'tools'") ||
        text.contains('unsupported parameter: "tools"') ||
        text.contains('tools are not supported') ||
        text.contains('不支持工具调用') ||
        text.contains('不支持 tools');
  }

  static String _collectResponsesReasoningText(
    String streamedReasoning,
    List<oai.ReasoningItem> reasoningItems,
  ) {
    if (streamedReasoning.trim().isNotEmpty) return streamedReasoning;
    final summaries = <String>[
      for (final ri in reasoningItems)
        for (final s in ri.summary)
          if (s.text.trim().isNotEmpty) s.text.trim(),
    ];
    return summaries.join('\n');
  }

  List<LlmTraceMessage> _toStructuredTraceMessages(List<gk.Message> messages) {
    final out = <LlmTraceMessage>[];
    for (final m in messages) {
      switch (m.role.value) {
        case 'tool':
          for (final p in m.content) {
            if (!p.isToolResponse) continue;
            final resp = p.toolResponse!;
            final content = resp.output is String
                ? resp.output as String
                : jsonEncode(resp.output);
            out.add(
              LlmTraceMessage(
                role: 'tool',
                name: resp.name,
                toolCallId: resp.ref,
                content: content,
                scrub: redactSecrets,
              ),
            );
          }
        case 'model':
          final buf = StringBuffer();
          for (final p in m.content) {
            if (p.isText && (p.text?.isNotEmpty ?? false)) {
              if (buf.isNotEmpty) buf.writeln();
              buf.write(p.text);
            } else if (p.isToolRequest && p.toolRequest != null) {
              if (buf.isNotEmpty) buf.writeln();
              final tr = p.toolRequest!;
              buf.write(
                '[tool_call:${tr.name}] ${jsonEncode(tr.input ?? const <String, Object?>{})}',
              );
            }
          }
          out.add(
            LlmTraceMessage(
              role: 'assistant',
              content: buf.toString(),
              scrub: redactSecrets,
            ),
          );
        case 'system':
          out.add(
            LlmTraceMessage(
              role: 'system',
              content: m.text,
              scrub: redactSecrets,
            ),
          );
        default:
          out.add(
            LlmTraceMessage(
              role: 'user',
              content: m.text,
              scrub: redactSecrets,
            ),
          );
      }
    }
    return out;
  }

  List<LlmMessage> _toTraceMessages(List<gk.Message> messages) {
    return [
      for (final m in messages)
        LlmMessage(
          role: switch (m.role.value) {
            'system' => LlmRole.system,
            'model' => LlmRole.assistant,
            _ => LlmRole.user,
          },
          content: m.content
              .map((p) {
                if (p.isText) return p.text ?? '';
                if (p.isToolRequest) {
                  return '[tool_call:${p.toolRequest?.name}]';
                }
                if (p.isToolResponse) {
                  return '[tool_result:${p.toolResponse?.name}] ${jsonEncode(p.toolResponse?.output)}';
                }
                return '';
              })
              .where((s) => s.isNotEmpty)
              .join('\n'),
        ),
    ];
  }

  List<oai.ChatMessage> _convertGenkitMessages(
    List<gk.Message> messages, {
    required Map<int, String> reasoningReplayByMsgIndex,
  }) {
    final out = <oai.ChatMessage>[];
    for (final msg in messages) {
      switch (msg.role.value) {
        case 'system':
          out.add(oai.ChatMessage.system(msg.text));
        case 'user':
          out.add(oai.ChatMessage.user(msg.text));
        case 'model':
          final textBuf = StringBuffer();
          final reasoningBuf = StringBuffer();
          final toolCalls = <oai.ToolCall>[];
          for (final part in msg.content) {
            if (part.isText) {
              textBuf.write(part.text ?? '');
            } else if (part.isReasoning) {
              reasoningBuf.write(part.reasoningPart?.reasoning ?? '');
            } else if (part.isToolRequest) {
              final tr = part.toolRequest!;
              toolCalls.add(
                oai.ToolCall.functionCall(
                  id: tr.ref ?? 'call_${toolCalls.length}',
                  call: oai.FunctionCall(
                    name: tr.name,
                    arguments: jsonEncode(
                      tr.input ?? const <String, Object?>{},
                    ),
                  ),
                ),
              );
            }
          }
          final contentStr = textBuf.toString();
          final reasoningStr = reasoningBuf.toString();
          if (reasoningStr.isNotEmpty) {
            reasoningReplayByMsgIndex[out.length] = reasoningStr;
          }
          out.add(
            oai.AssistantMessage(
              content: contentStr.isEmpty && toolCalls.isNotEmpty
                  ? null
                  : contentStr,
              toolCalls: toolCalls.isEmpty ? null : toolCalls,
              reasoningContent: reasoningStr.isEmpty ? null : reasoningStr,
            ),
          );
        case 'tool':
          for (final part in msg.content) {
            if (!part.isToolResponse) continue;
            final resp = part.toolResponse!;
            final content = resp.output is String
                ? resp.output as String
                : jsonEncode(resp.output);
            out.add(
              oai.ChatMessage.tool(
                toolCallId: resp.ref ?? 'call_0',
                content: content,
              ),
            );
          }
      }
    }
    return out;
  }

  List<oai.Tool>? _convertGenkitTools(List<gk.ToolDefinition>? tools) {
    if (tools == null || tools.isEmpty) return null;
    return [
      for (final t in tools)
        oai.Tool.function(
          name: t.name,
          description: t.description,
          parameters:
              t.inputSchema ??
              const <String, dynamic>{
                'type': 'object',
                'properties': <String, dynamic>{},
              },
        ),
    ];
  }

  oai.ToolChoice? _convertGenkitToolChoice(
    gk.ToolChoice? choice, {
    required bool hasTools,
  }) {
    if (!hasTools || choice == null) return null;
    return switch (choice.value) {
      'auto' => oai.ToolChoice.auto(),
      'required' => oai.ToolChoice.required(),
      'none' => oai.ToolChoice.none(),
      _ => oai.ToolChoice.auto(),
    };
  }

  static Map<String, dynamic> _decodeToolArguments(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return <String, dynamic>{};
    try {
      final decoded = jsonDecode(trimmed);
      if (decoded is Map) return decoded.cast<String, dynamic>();
      return <String, dynamic>{'input': decoded};
    } catch (_) {
      return <String, dynamic>{};
    }
  }

  static gk.FinishReason _mapFinishReason(String? reason) => switch (reason) {
    'stop' || 'tool_calls' || 'function_call' => gk.FinishReason.stop,
    'length' => gk.FinishReason.length,
    'content_filter' => gk.FinishReason.blocked,
    _ => gk.FinishReason.stop,
  };

  static gk.GenerationUsage? _toGenkitUsage(LlmUsage? usage) {
    if (usage == null) return null;
    return gk.GenerationUsage(
      inputTokens: usage.promptTokens,
      outputTokens: usage.completionTokens,
      totalTokens: usage.totalTokens,
      cachedContentTokens: usage.cachedTokens,
    );
  }

  @override
  Future<LlmResponse> chat(
    List<LlmMessage> messages, {
    LlmOptions? opts,
    LlmCancelToken? cancelToken,
  }) async {
    return _observedChat('chat', messages, opts, cancelToken);
  }

  Future<LlmResponse> _observedChat(
    String operation,
    List<LlmMessage> messages,
    LlmOptions? opts,
    LlmCancelToken? cancelToken, {
    List<LlmImageAttachment> images = const [],
  }) async {
    final trace = _trace(
      operation,
      images.isEmpty
          ? messages
          : [
              messages.first,
              LlmMessage.user(
                [
                  messages.last.content,
                  ...images.map((i) => i.traceLabel),
                  for (final e
                      in opts?.visionHistory ?? const <VisionExchange>[])
                    for (final r in e.regions) r.image.traceLabel,
                ].join('\n'),
              ),
            ],
      opts,
    );
    Object? failure;
    try {
      final result = await _chat(
        messages,
        opts,
        cancelToken,
        trace,
        images: images,
      );
      final safe = images.isEmpty
          ? result
          : LlmResponse(
              text: redactSecrets(result.text),
              visionCalls: result.visionCalls,
              usage: result.usage,
              finishReason: result.finishReason,
            );
      for (final call in safe.visionCalls) {
        trace?.addToolCall(
          id: call.id,
          name: call.name,
          arguments: call.arguments,
        );
      }
      trace
        ?..add(safe.text)
        ..usage = result.usage
        ..reason = result.finishReason;
      return safe;
    } catch (e) {
      failure = e;
      rethrow;
    } finally {
      trace?.finish(failure);
    }
  }

  Future<LlmResponse> _chat(
    List<LlmMessage> messages,
    LlmOptions? opts,
    LlmCancelToken? cancelToken,
    LlmTraceRecorder? trace, {
    List<LlmImageAttachment> images = const [],
  }) async {
    if (cancelToken?.isCancelled == true) {
      throw const LlmCancelledException();
    }
    final modelName = opts?.model ?? _model;
    var useCompletionTokens = _useCompletionTokens;
    final history = images.isEmpty
        ? const <VisionExchange>[]
        : opts?.visionHistory ?? const <VisionExchange>[];
    var tool = images.isEmpty ? null : opts?.visionTool;
    final protocol = history.firstOrNull?.call.protocol;
    var useResponses = protocol == null
        ? _shouldStartWithResponses(modelName)
        : protocol == LlmResolvedProtocol.responses;
    var effectiveReasoning = images.isEmpty
        ? _toOaiReasoningEffort(opts?.reasoningEffort ?? reasoningEffort)
        : oai.ReasoningEffort.none;
    var attemptedFallback = false;
    var attemptedResponsesFallback = false;
    var attemptedOmitReasoning = false;
    var attemptedOmitTemperature = false;
    var effectiveTemperature = opts?.temperature;
    while (true) {
      final format = _resolveFormat(
        modelName,
        tool != null,
        opts?.responseFormat,
      );
      trace?.resetAttempt();
      final reqHttp = cancelToken == null ? null : _clientFactory();
      final client = reqHttp == null
          ? _sharedClient
          : _createOpenAiClient(httpClient: reqHttp);
      final abortCompleter = Completer<void>();
      final removeCancel = cancelToken?.addListener(() {
        if (!abortCompleter.isCompleted) abortCompleter.complete();
        reqHttp?.close();
      });

      try {
        if (useResponses) {
          final response = await client.responses.create(
            _simpleResponseRequest(
              messages,
              opts,
              format: format,
              reasoningEffort: effectiveReasoning,
              temperatureOverride: effectiveTemperature,
              omitTemperature: attemptedOmitTemperature,
              images: images,
              tool: tool,
              history: history,
            ),
            abortTrigger: abortCompleter.future,
          );
          if (cancelToken?.isCancelled == true) {
            throw const LlmCancelledException();
          }
          if (response.status == oai.ResponseStatus.failed) {
            throw LlmOtherException(
              redactSecrets(response.error?.message ?? '模型响应失败'),
            );
          }
          if (apiMode == LlmApiMode.auto) {
            _rememberNegotiatedProtocol(
              modelName,
              LlmResolvedProtocol.responses,
            );
          }
          final respReasoning = _collectResponsesReasoningText(
            '',
            response.reasoningItems,
          );
          if (respReasoning.isNotEmpty) {
            trace?.addReasoning(respReasoning);
          }
          if (images.isNotEmpty &&
              tool == null &&
              response.functionCalls.isNotEmpty) {
            throw const LlmOtherException('本轮读图未开放工具');
          }
          trace?.protocol = 'responses';
          return LlmResponse(
            text: response.outputText,
            visionCalls: [
              if (images.isNotEmpty)
                for (final call in response.functionCalls)
                  VisionCall(
                    id: call.callId,
                    name: call.name,
                    arguments: call.arguments,
                    protocol: LlmResolvedProtocol.responses,
                    reasoningItems: [
                      for (final item in response.reasoningItems) item.toJson(),
                    ],
                  ),
            ],
            usage: _responseUsage(response.usage),
            finishReason: _responsesFinishReason(response),
          );
        }

        final response = await client.chat.completions.create(
          _request(
            messages,
            opts,
            format: format,
            useCompletionTokens: useCompletionTokens,
            reasoningEffort: effectiveReasoning,
            temperatureOverride: effectiveTemperature,
            omitTemperature: attemptedOmitTemperature,
            images: images,
            tool: tool,
            history: history,
          ),
        );
        if (cancelToken?.isCancelled == true) {
          throw const LlmCancelledException();
        }
        if (attemptedResponsesFallback && apiMode == LlmApiMode.auto) {
          _rememberNegotiatedProtocol(
            modelName,
            LlmResolvedProtocol.chatCompletions,
            fellBackFromResponses: true,
          );
        }
        final chatReasoning = response.firstChoice?.message.reasoningContent;
        if (chatReasoning != null && chatReasoning.isNotEmpty) {
          trace?.addReasoning(chatReasoning);
        }
        if (images.isNotEmpty &&
            tool == null &&
            (response.firstChoice?.message.toolCalls?.isNotEmpty ?? false)) {
          throw const LlmOtherException('本轮读图未开放工具');
        }
        trace?.protocol = 'chatCompletions';
        return LlmResponse(
          text: response.text ?? '',
          visionCalls: [
            if (images.isNotEmpty)
              for (final call
                  in response.firstChoice?.message.toolCalls ??
                      const <oai.ToolCall>[])
                VisionCall(
                  id: call.id,
                  name: call.function.name,
                  arguments: call.function.arguments,
                  protocol: LlmResolvedProtocol.chatCompletions,
                  reasoningContent: chatReasoning,
                ),
          ],
          usage: _usage(response.usage),
          finishReason: response.firstChoice?.finishReason?.value,
        );
      } catch (error) {
        if (cancelToken?.isCancelled == true) {
          throw const LlmCancelledException();
        }
        if (_rejectsFormat(error, modelName, tool != null, format)) {
          trace?.negotiation = 'fallback: unsupported ${format.support.name}';
          continue;
        }
        if (images.isNotEmpty &&
            error is oai.ApiException &&
            error.statusCode == 400) {
          final msg = '${error.code} ${error.message}'.toLowerCase();
          if (tool != null &&
              !_blockedRetry(error) &&
              isToolsUnsupportedError(error)) {
            // Keep ordinary vision on endpoints without function calling. No
            // instructions embedded in assistant text are ever executed.
            trace?.negotiation = 'fallback: vision without function calling';
            tool = null;
            continue;
          }
          if (_explicitlyRejectsImages(msg)) {
            _unsupportedUntil[_visionKey] = DateTime.now().add(
              const Duration(days: 14),
            );
            onVisionNegotiated?.call(_baseUrl, _model, false);
            throw const LlmVisionUnsupportedException();
          }
        }
        if (opts?.reasoningEffort != LlmReasoningEffort.none &&
            !attemptedOmitReasoning &&
            effectiveReasoning != null &&
            _isReasoningEffortUnsupported(error)) {
          trace?.negotiation = 'fallback: omit unsupported reasoning_effort';
          attemptedOmitReasoning = true;
          effectiveReasoning = null;
          continue;
        }
        if (!attemptedOmitTemperature &&
            effectiveTemperature != null &&
            _isTemperatureUnsupported(error)) {
          trace?.negotiation = 'fallback: omit unsupported temperature';
          attemptedOmitTemperature = true;
          effectiveTemperature = null;
          continue;
        }
        if (useResponses &&
            history.isEmpty &&
            apiMode == LlmApiMode.auto &&
            !attemptedResponsesFallback &&
            _shouldFallbackFromResponses(error)) {
          trace?.negotiation =
              'fallback: /v1/responses -> /v1/chat/completions';
          useResponses = false;
          attemptedResponsesFallback = true;
          continue;
        }
        if (!useResponses &&
            !attemptedFallback &&
            opts?.maxTokens != null &&
            _canUseAlternateTokenLimit(error, useCompletionTokens)) {
          trace?.negotiation =
              'fallback: ${useCompletionTokens ? 'max_completion_tokens' : 'max_tokens'} -> $_tokenParameter';
          attemptedFallback = true;
          useCompletionTokens = !useCompletionTokens;
          continue;
        }
        if (images.isNotEmpty &&
            error is oai.ApiException &&
            error.statusCode == 429) {
          throw const LlmRateLimitException('模型请求频率超限，请稍后重试。', statusCode: 429);
        }
        if (images.isNotEmpty &&
            error is oai.ApiException &&
            error.statusCode != 401) {
          throw LlmOtherException(
            '图片解析请求失败（HTTP ${error.statusCode}），请重试。',
            statusCode: error.statusCode,
          );
        }
        throw _mapError(error);
      } finally {
        removeCancel?.call();
        if (reqHttp != null) {
          client.close();
        }
      }
    }
  }

  @override
  Stream<LlmChunk> stream(
    List<LlmMessage> messages, {
    LlmOptions? opts,
    LlmCancelToken? cancelToken,
  }) async* {
    final trace = _trace('stream', messages, opts);
    Object? failure;
    var ended = false;
    try {
      await for (final chunk in _stream(messages, opts, cancelToken, trace)) {
        trace
          ?..add(chunk.text)
          ..usage = chunk.usage ?? trace.usage
          ..reason = chunk.finishReason ?? trace.reason;
        yield chunk;
        // Deliver the final usage chunk first. Plain-text consumers have
        // their own partial-summary recovery and must keep that behavior.
        if (chunk.finishReason == 'length' &&
            opts?.responseFormat != null &&
            opts!.responseFormat!.support !=
                LlmStructuredOutputSupport.promptOnly) {
          final limit = opts.maxTokens;
          throw limit == null
              ? LlmOutputLimitException.unspecified()
              : LlmOutputLimitException(limit);
        }
      }
      ended = true;
    } catch (e) {
      failure = e;
      rethrow;
    } finally {
      trace?.finish(failure ?? (ended ? null : const LlmCancelledException()));
    }
  }

  Stream<LlmChunk> _stream(
    List<LlmMessage> messages,
    LlmOptions? opts,
    LlmCancelToken? cancelToken,
    LlmTraceRecorder? trace,
  ) async* {
    if (cancelToken?.isCancelled == true) {
      throw const LlmCancelledException();
    }
    final modelName = opts?.model ?? _model;
    var useCompletionTokens = _useCompletionTokens;
    var useResponses = _shouldStartWithResponses(modelName);
    var effectiveReasoning = _toOaiReasoningEffort(
      opts?.reasoningEffort ?? reasoningEffort,
    );
    var attemptedFallback = false;
    var attemptedResponsesFallback = false;
    var attemptedOmitReasoning = false;
    var attemptedOmitTemperature = false;
    var effectiveTemperature = opts?.temperature;
    var receivedText = false;
    while (true) {
      final format = _resolveFormat(modelName, false, opts?.responseFormat);
      trace?.resetAttempt();
      final activeStreamClients = <http.Client>[];
      final reqHttp = _clientFactory();
      final client = _createOpenAiClient(
        httpClient: reqHttp,
        streamClientFactory: () {
          final streamClient = _clientFactory();
          activeStreamClients.add(streamClient);
          return streamClient;
        },
      );
      final abortCompleter = Completer<void>();
      final removeCancel = cancelToken?.addListener(() {
        if (!abortCompleter.isCompleted) abortCompleter.complete();
        reqHttp.close();
        for (final c in activeStreamClients) {
          c.close();
        }
      });

      final finishReasons = <String>[];
      final usages = <LlmUsage>[];
      try {
        if (useResponses) {
          await for (final event in client.responses.createStream(
            _simpleResponseRequest(
              messages,
              opts,
              format: format,
              reasoningEffort: effectiveReasoning,
              temperatureOverride: effectiveTemperature,
              omitTemperature: attemptedOmitTemperature,
            ),
            abortTrigger: abortCompleter.future,
          )) {
            if (cancelToken?.isCancelled == true) {
              throw const LlmCancelledException();
            }
            switch (event) {
              case oai.OutputTextDeltaEvent(:final delta):
                if (delta.isNotEmpty) {
                  receivedText = true;
                  yield LlmChunk(text: delta);
                }
              case oai.ReasoningTextDeltaEvent(:final delta):
                if (delta.isNotEmpty) trace?.addReasoning(delta);
              case oai.ReasoningSummaryTextDeltaEvent(:final delta):
                if (delta.isNotEmpty) trace?.addReasoning(delta);
              case oai.ResponseCompletedEvent(:final response):
                final u = _responseUsage(response.usage);
                if (u != null) usages.add(u);
                final r = _responsesFinishReason(response);
                if (r != null) finishReasons.add(r);
                if (trace != null && !trace.hasReasoning) {
                  final rText = _collectResponsesReasoningText(
                    '',
                    response.reasoningItems,
                  );
                  if (rText.isNotEmpty) trace.addReasoning(rText);
                }
              case oai.ResponseIncompleteEvent(:final response):
                final u = _responseUsage(response.usage);
                if (u != null) usages.add(u);
                final r = _responsesFinishReason(response);
                if (r != null) finishReasons.add(r);
              case oai.ResponseFailedEvent(:final response):
                throw LlmOtherException(
                  redactSecrets(response.error?.message ?? '模型响应失败'),
                );
              case oai.ErrorEvent(:final message):
                throw LlmOtherException(redactSecrets(message));
              default:
                break;
            }
          }
          if (cancelToken?.isCancelled == true) {
            throw const LlmCancelledException();
          }
          if (apiMode == LlmApiMode.auto) {
            _rememberNegotiatedProtocol(
              modelName,
              LlmResolvedProtocol.responses,
            );
          }
          trace?.protocol = 'responses';
          yield LlmChunk(
            usage: usages.isEmpty ? null : usages.last,
            finishReason: finishReasons.isEmpty ? null : finishReasons.last,
          );
          return;
        }

        await for (final event in client.chat.completions.createStream(
          _request(
            messages,
            opts,
            format: format,
            stream: true,
            useCompletionTokens: useCompletionTokens,
            reasoningEffort: effectiveReasoning,
            temperatureOverride: effectiveTemperature,
            omitTemperature: attemptedOmitTemperature,
          ),
          abortTrigger: abortCompleter.future,
        )) {
          if (cancelToken?.isCancelled == true) {
            throw const LlmCancelledException();
          }
          final reasoningDelta = event.firstChoice?.delta.reasoningContent;
          if (reasoningDelta != null && reasoningDelta.isNotEmpty) {
            trace?.addReasoning(reasoningDelta);
          }
          final delta = event.textDelta;
          if (delta != null && delta.isNotEmpty) {
            receivedText = true;
            yield LlmChunk(text: delta);
          }
          final reason = event.firstChoice?.finishReason?.value;
          if (reason != null) finishReasons.add(reason);
          final eventUsage = _usage(event.usage);
          if (eventUsage != null) usages.add(eventUsage);
        }
        if (cancelToken?.isCancelled == true) {
          throw const LlmCancelledException();
        }
        if (attemptedResponsesFallback && apiMode == LlmApiMode.auto) {
          _rememberNegotiatedProtocol(
            modelName,
            LlmResolvedProtocol.chatCompletions,
            fellBackFromResponses: true,
          );
        }
        trace?.protocol = 'chatCompletions';
        yield LlmChunk(
          usage: usages.isEmpty ? null : usages.last,
          finishReason: finishReasons.isEmpty ? null : finishReasons.last,
        );
        return;
      } catch (error) {
        if (cancelToken?.isCancelled == true) {
          throw const LlmCancelledException();
        }
        if (!receivedText && _rejectsFormat(error, modelName, false, format)) {
          trace?.negotiation = 'fallback: unsupported ${format.support.name}';
          continue;
        }
        if (!receivedText &&
            opts?.reasoningEffort != LlmReasoningEffort.none &&
            !attemptedOmitReasoning &&
            effectiveReasoning != null &&
            _isReasoningEffortUnsupported(error)) {
          trace?.negotiation = 'fallback: omit unsupported reasoning_effort';
          attemptedOmitReasoning = true;
          effectiveReasoning = null;
          continue;
        }
        if (!receivedText &&
            !attemptedOmitTemperature &&
            effectiveTemperature != null &&
            _isTemperatureUnsupported(error)) {
          trace?.negotiation = 'fallback: omit unsupported temperature';
          attemptedOmitTemperature = true;
          effectiveTemperature = null;
          continue;
        }
        if (!receivedText &&
            useResponses &&
            apiMode == LlmApiMode.auto &&
            !attemptedResponsesFallback &&
            _shouldFallbackFromResponses(error)) {
          trace?.negotiation =
              'fallback: /v1/responses -> /v1/chat/completions';
          useResponses = false;
          attemptedResponsesFallback = true;
          continue;
        }
        if (!useResponses &&
            !receivedText &&
            !attemptedFallback &&
            opts?.maxTokens != null &&
            _canUseAlternateTokenLimit(error, useCompletionTokens)) {
          trace?.negotiation =
              'fallback: ${useCompletionTokens ? 'max_completion_tokens' : 'max_tokens'} -> $_tokenParameter';
          attemptedFallback = true;
          useCompletionTokens = !useCompletionTokens;
          continue;
        }
        throw _mapError(error);
      } finally {
        removeCancel?.call();
        for (final c in activeStreamClients) {
          c.close();
        }
        client.close();
      }
    }
  }

  @override
  Future<List<String>> listModels({LlmCancelToken? cancelToken}) async =>
      List.unmodifiable(
        (await listModelsWithMetadata(
          cancelToken: cancelToken,
        )).map((m) => m.id),
      );

  Future<List<DiscoveredModelInfo>> listModelsWithMetadata({
    LlmCancelToken? cancelToken,
  }) async {
    final trace = _trace('listModels', const [], null);
    final client = _clientFactory();
    Object? failure;
    try {
      final base = Uri.parse(_baseUrl);
      final url = base.replace(
        path: "${base.path.replaceFirst(RegExp(r'/+$'), '')}/models",
      );
      final response = await cancellablePricingRequest(
        cancelToken,
        () => client
            .get(
              url,
              headers: {
                if (_apiKey.isNotEmpty) 'Authorization': 'Bearer $_apiKey',
                'Accept': 'application/json',
              },
            )
            .timeout(_timeout),
        abort: client.close,
      );
      final status = response.statusCode;
      if (status == 404) return const [];
      if (status == 401 || status == 403) {
        throw LlmAuthException('模型端点拒绝了 API Key，请检查密钥。', statusCode: status);
      }
      if (status == 429) {
        throw LlmRateLimitException('请求频繁，请稍后再试', statusCode: status);
      }
      if (status != 200) {
        throw LlmOtherException('获取模型列表失败（HTTP $status）', statusCode: status);
      }
      final payload =
          jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
      final models = [
        for (final row in payload['data'] as List<dynamic>)
          if (row is Map<String, dynamic> && row['id'] is String)
            DiscoveredModelInfo.fromJson(row),
      ];
      trace?.add(models.map((m) => m.id).join(', '));
      return List.unmodifiable(models);
    } catch (e) {
      final error = cancelToken?.isCancelled == true
          ? const LlmCancelledException()
          : _mapError(e);
      failure = error;
      throw error;
    } finally {
      client.close();
      trace?.finish(failure);
    }
  }

  @override
  Future<Duration> testConnection({LlmCancelToken? cancelToken}) async {
    _unsupportedUntil.remove(_visionKey);
    onVisionNegotiated?.call(_baseUrl, _model, true);
    if (apiMode == LlmApiMode.auto) {
      final key = negotiationKey(_baseUrl, _model);
      _negotiatedProtocols.remove(key);
      _persistedProtocols.remove(key);
      _resolvedProtocol = null;
      _didAutoFallback = false;
    }
    final watch = Stopwatch()..start();
    // Reserve 256 tokens so reasoning models do not fail a 1-token probe.
    await _observedChat(
      'testConnection',
      const <LlmMessage>[LlmMessage.user('Reply with OK.')],
      const LlmOptions(maxTokens: 256),
      cancelToken,
    );
    watch.stop();
    return watch.elapsed;
  }

  @override
  void close() {
    if (_closed) return;
    _closed = true;
    _sharedClient.close();
  }

  static bool _isTemperatureUnsupported(Object error) {
    if (error is! oai.ApiException || error.statusCode != 400) return false;
    final msg = error.message.toLowerCase();
    if (!msg.contains('temperature')) return false;
    return msg.contains('not supported') ||
        msg.contains('unsupported') ||
        msg.contains('does not support') ||
        msg.contains('only the default');
  }

  static Map<String, Object> _chatImagePart(LlmImageAttachment image) => {
    'type': 'image_url',
    'image_url': {
      'url': 'data:${image.mimeType};base64,${image.base64Data}',
      'detail': image.detail.name,
    },
  };

  static oai.ChatMessage _chatImages(
    String text,
    Iterable<LlmImageAttachment> images,
  ) => oai.ChatMessage.fromJson({
    'role': 'user',
    'content': [
      {'type': 'text', 'text': text},
      for (final image in images) _chatImagePart(image),
    ],
  });

  oai.ChatCompletionCreateRequest _request(
    List<LlmMessage> messages,
    LlmOptions? opts, {
    required LlmResponseFormat format,
    bool stream = false,
    required bool useCompletionTokens,
    oai.ReasoningEffort? reasoningEffort,
    double? temperatureOverride,
    bool omitTemperature = false,
    List<LlmImageAttachment> images = const [],
    VisionTool? tool,
    List<VisionExchange> history = const [],
  }) => oai.ChatCompletionCreateRequest(
    model: opts?.model ?? _model,
    responseFormat: _chatFormat(format),
    tools: tool == null
        ? null
        : [
            oai.Tool.function(
              name: tool.name,
              description: tool.description,
              parameters: tool.schema,
              strict: true,
            ),
          ],
    parallelToolCalls: tool == null ? null : false,
    messages: [
      for (final m in messages)
        if (m.role == LlmRole.user && images.isNotEmpty)
          _chatImages(m.content, images)
        else
          _message(m),
      for (final exchange in history) ...[
        oai.AssistantMessage(
          reasoningContent: exchange.call.reasoningContent,
          toolCalls: [
            oai.ToolCall.functionCall(
              id: exchange.call.id,
              call: oai.FunctionCall(
                name: exchange.call.name,
                arguments: exchange.call.arguments,
              ),
            ),
          ],
        ),
        oai.ChatMessage.tool(
          toolCallId: exchange.call.id,
          content: exchange.output,
        ),
        // Chat tool messages carry only text. Keep each labelled region
        // adjacent to the tool result which supplied it.
        if (exchange.regions.isNotEmpty)
          oai.ChatMessage.fromJson({
            'role': 'user',
            'content': [
              for (final region in exchange.regions) ...[
                {'type': 'text', 'text': region.label},
                _chatImagePart(region.image),
              ],
            ],
          }),
      ],
    ],
    maxTokens: useCompletionTokens ? null : opts?.maxTokens,
    maxCompletionTokens: useCompletionTokens ? opts?.maxTokens : null,
    temperature: omitTemperature
        ? null
        : (temperatureOverride ?? opts?.temperature),
    reasoningEffort: reasoningEffort,
    streamOptions: stream ? const oai.StreamOptions(includeUsage: true) : null,
  );

  oai.CreateResponseRequest _simpleResponseRequest(
    List<LlmMessage> messages,
    LlmOptions? opts, {
    required LlmResponseFormat format,
    oai.ReasoningEffort? reasoningEffort,
    double? temperatureOverride,
    bool omitTemperature = false,
    List<LlmImageAttachment> images = const [],
    VisionTool? tool,
    List<VisionExchange> history = const [],
  }) {
    final sysParts = <String>[];
    final items = <oai.Item>[];
    for (final m in messages) {
      switch (m.role) {
        case LlmRole.system:
          if (m.content.trim().isNotEmpty) sysParts.add(m.content.trim());
        case LlmRole.user:
          items.add(
            images.isEmpty
                ? oai.MessageItem.userText(m.content)
                : oai.Item.fromJson({
                    'type': 'message',
                    'role': 'user',
                    'content': [
                      {'type': 'input_text', 'text': m.content},
                      for (final i in images)
                        {
                          'type': 'input_image',
                          'image_url':
                              'data:${i.mimeType};base64,${i.base64Data}',
                          'detail': i.detail.name,
                        },
                    ],
                  }),
          );
        case LlmRole.assistant:
          items.add(oai.MessageItem.assistantText(m.content));
      }
    }
    for (final exchange in history) {
      final call = exchange.call;
      items.addAll(call.reasoningItems.map(oai.Item.fromJson));
      items.add(
        oai.FunctionCallItem(
          callId: call.id,
          name: call.name,
          arguments: call.arguments,
        ),
      );
      items.add(
        oai.FunctionCallOutputItem(
          callId: call.id,
          output: exchange.regions.isEmpty
              ? oai.FunctionCallOutputString(exchange.output)
              : oai.FunctionCallOutput.fromJson([
                  {'type': 'input_text', 'text': exchange.output},
                  for (final r in exchange.regions) ...[
                    {'type': 'input_text', 'text': r.label},
                    {
                      'type': 'input_image',
                      'image_url':
                          'data:${r.image.mimeType};base64,${r.image.base64Data}',
                      'detail': r.image.detail.name,
                    },
                  ],
                ]),
        ),
      );
    }
    final maxOut = opts?.maxTokens == null
        ? null
        : (opts!.maxTokens! < 16 ? 16 : opts.maxTokens!);
    final requestedTemp = omitTemperature
        ? null
        : (temperatureOverride ?? opts?.temperature);
    final effectiveTemp =
        reasoningEffort != null && reasoningEffort != oai.ReasoningEffort.none
        ? null
        : requestedTemp;
    return oai.CreateResponseRequest(
      model: opts?.model ?? _model,
      text: _responseText(format),
      tools: tool == null
          ? null
          : [
              oai.ResponseTool.function(
                name: tool.name,
                description: tool.description,
                parameters: tool.schema,
                strict: true,
              ),
            ],
      include: tool == null
          ? null
          : const [oai.Include.reasoningEncryptedContent],
      parallelToolCalls: tool == null ? null : false,
      instructions: sysParts.isEmpty ? null : sysParts.join('\n\n'),
      input: oai.ResponseInput.items(items),
      maxOutputTokens: maxOut,
      temperature: effectiveTemp,
      reasoning: reasoningEffort == null
          ? null
          : oai.ReasoningConfig(effort: reasoningEffort),
      store: false,
    );
  }

  bool _canUseAlternateTokenLimit(
    Object error,
    bool attemptedCompletionTokens,
  ) {
    if (!_allowTokenLimitFallback ||
        error is! oai.ApiException ||
        error.statusCode != 400) {
      return false;
    }
    final current = attemptedCompletionTokens
        ? 'max_completion_tokens'
        : 'max_tokens';
    final alternate = attemptedCompletionTokens
        ? 'max_tokens'
        : 'max_completion_tokens';
    final message = error.message.toLowerCase();
    final pattern = RegExp(
      "unsupported parameter:\\s*['\"]${RegExp.escape(current)}['\"]\\s+"
      'is not supported with this model\\.\\s*'
      "use ['\"]${RegExp.escape(alternate)}['\"] instead\\.",
    );
    if (!pattern.hasMatch(message)) return false;
    if (_useCompletionTokens == attemptedCompletionTokens) {
      _useCompletionTokens = !attemptedCompletionTokens;
    }
    return true;
  }

  oai.ChatMessage _message(LlmMessage message) => switch (message.role) {
    LlmRole.system => oai.ChatMessage.system(message.content),
    LlmRole.user => oai.ChatMessage.user(message.content),
    LlmRole.assistant => oai.ChatMessage.assistant(content: message.content),
  };

  LlmUsage? _usage(oai.Usage? usage) => usage == null
      ? null
      : LlmUsage(
          promptTokens: usage.promptTokens,
          completionTokens:
              usage.completionTokens ??
              (usage.totalTokens - usage.promptTokens),
          cachedTokens: usage.promptTokensDetails?.cachedTokens,
        );

  LlmException _mapError(Object error) {
    if (error is LlmException) return error;
    final safeMsg = redactSecrets(
      error is oai.OpenAIException ? error.message : error.toString(),
    );
    final status = error is oai.ApiException ? error.statusCode : null;
    if (error is oai.AuthenticationException || status == 401) {
      return LlmAuthException(
        '模型端点拒绝了 API Key，请在 AI 引擎设置中检查密钥。',
        statusCode: status,
      );
    }
    if (error is oai.RateLimitException) {
      return LlmRateLimitException(safeMsg, statusCode: status);
    }
    if (_isOverflow(error)) {
      return LlmContextOverflow(safeMsg, statusCode: status);
    }
    if (_isNetwork(error)) {
      return LlmNetworkException(
        safeMsg,
        statusCode: status,
        transient: _isTransientTransport(error),
      );
    }
    return LlmOtherException(safeMsg, statusCode: status);
  }

  bool _isOverflow(Object error) {
    if (error is oai.StreamException) {
      return _hasOverflowKeyword(
        '${error.message}\n${error.partialData ?? ''}',
      );
    }
    if (error is! oai.ApiException || error.statusCode != 400) return false;
    return _hasOverflowKeyword('${error.code ?? ''}\n${error.message}');
  }

  bool _hasOverflowKeyword(String value) {
    final text = value.toLowerCase();
    return text.contains('context_length') ||
        text.contains('context_overflow') ||
        text.contains('context length') ||
        text.contains('context window') ||
        text.contains('maximum context') ||
        text.contains('too many tokens') ||
        text.contains('超出上下文') ||
        text.contains('上下文长度');
  }

  bool _isTransientTransport(Object error) =>
      error is http.ClientException ||
      error is SocketException ||
      error is TimeoutException ||
      error is oai.RequestTimeoutException ||
      (error is oai.ConnectionException && error.cause is! TlsException);

  bool _isNetwork(Object error) =>
      error is oai.ConnectionException ||
      error is oai.RequestTimeoutException ||
      error is oai.StreamException ||
      error is http.ClientException ||
      error is SocketException ||
      error is TimeoutException ||
      error is IOException;

  String redactSecrets(String raw) => DiagnosticText.redact(
    raw.replaceAll(
      RegExp(
        r'data:image/[^;\s]+;base64,[A-Za-z0-9+/=]+',
        caseSensitive: false,
      ),
      '[图片]',
    ),
    secret: _apiKey,
  );
}

class _StreamingToolCall {
  _StreamingToolCall(this.index);

  final int index;
  String id = '';
  String name = '';
  final StringBuffer argsBuffer = StringBuffer();
}
