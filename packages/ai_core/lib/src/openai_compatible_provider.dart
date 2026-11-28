import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:openai_dart/openai_dart.dart' as oai;

import 'llm_provider.dart';
import 'llm_trace.dart';
import 'package:forum_core/forum_core.dart';

/// OpenAI-compatible [LlmProvider] with cooperative stream abort and safe
/// `max_tokens` / `max_completion_tokens` negotiation.
final class OpenAiCompatibleProvider implements LlmProvider {
  OpenAiCompatibleProvider({
    required String apiKey,
    required String baseUrl,
    required String model,
    this.traceObserver,
    this.featureTag,
    this.id = 'openai-compatible',
    Duration timeout = const Duration(minutes: 2),
    http.Client Function()? clientFactory,
  }) : _apiKey = apiKey,
       _baseUrl = baseUrl,
       _model = model,
       _timeout = timeout,
       _clientFactory = clientFactory ?? http.Client.new,
       _allowTokenLimitFallback = !_isOfficialOpenAi(baseUrl),
       _useCompletionTokens = _isOfficialOpenAi(baseUrl) {
    _sharedClient = _createOpenAiClient(httpClient: _clientFactory());
  }

  final LlmTraceObserver? traceObserver;
  final String? featureTag;
  String get _tokenParameter =>
      _useCompletionTokens ? 'max_completion_tokens' : 'max_tokens';
  LlmTraceRecorder? _trace(
    String operation,
    List<LlmMessage> messages,
    LlmOptions? opts,
  ) {
    final observer = traceObserver;
    return observer == null || !captureDiagnostics(observer)
        ? null
        : LlmTraceRecorder(
            observer,
            id,
            opts?.model ?? _model,
            operation,
            featureTag,
            messages,
            opts?.maxTokens == null ? 'default' : _tokenParameter,
            redactSecrets,
          );
  }

  final String _apiKey;
  final String _baseUrl;
  final String _model;
  final Duration _timeout;
  final http.Client Function() _clientFactory;
  final bool _allowTokenLimitFallback;
  late final oai.OpenAIClient _sharedClient;
  bool _useCompletionTokens;
  bool _closed = false;

  @override
  final String id;

  static bool _isOfficialOpenAi(String baseUrl) =>
      Uri.tryParse(baseUrl)?.host.toLowerCase() == 'api.openai.com';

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
    LlmCancelToken? cancelToken,
  ) async {
    final trace = _trace(operation, messages, opts);
    Object? failure;
    try {
      final result = await _chat(messages, opts, cancelToken, trace);
      trace
        ?..add(result.text)
        ..usage = result.usage
        ..reason = result.finishReason;
      return result;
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
    LlmTraceRecorder? trace,
  ) async {
    if (cancelToken?.isCancelled == true) {
      throw const LlmCancelledException();
    }
    var useCompletionTokens = _useCompletionTokens;
    var attemptedFallback = false;

    while (true) {
      final reqHttp = cancelToken == null ? null : _clientFactory();
      final client = reqHttp == null
          ? _sharedClient
          : _createOpenAiClient(httpClient: reqHttp);
      final removeCancel = cancelToken?.addListener(() {
        reqHttp?.close();
      });

      try {
        final response = await client.chat.completions.create(
          _request(messages, opts, useCompletionTokens: useCompletionTokens),
        );
        if (cancelToken?.isCancelled == true) {
          throw const LlmCancelledException();
        }
        return LlmResponse(
          text: response.text ?? '',
          usage: _usage(response.usage),
          finishReason: response.firstChoice?.finishReason?.value,
        );
      } catch (error) {
        if (cancelToken?.isCancelled == true) {
          throw const LlmCancelledException();
        }
        if (!attemptedFallback &&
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
    var useCompletionTokens = _useCompletionTokens;
    var attemptedFallback = false;
    var receivedText = false;

    while (true) {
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
      final removeCancel = cancelToken?.addListener(() {
        reqHttp.close();
        for (final c in activeStreamClients) {
          c.close();
        }
      });

      final finishReasons = <String>[];
      final usages = <LlmUsage>[];
      try {
        await for (final event in client.chat.completions.createStream(
          _request(
            messages,
            opts,
            stream: true,
            useCompletionTokens: useCompletionTokens,
          ),
        )) {
          if (cancelToken?.isCancelled == true) {
            throw const LlmCancelledException();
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
        yield LlmChunk(
          usage: usages.isEmpty ? null : usages.last,
          finishReason: finishReasons.isEmpty ? null : finishReasons.last,
        );
        return;
      } catch (error) {
        if (cancelToken?.isCancelled == true) {
          throw const LlmCancelledException();
        }
        if (!receivedText &&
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
  Future<List<String>> listModels({LlmCancelToken? cancelToken}) async {
    final trace = _trace('listModels', const [], null);
    final httpClient = cancelToken == null ? null : _clientFactory();
    final client = httpClient == null
        ? _sharedClient
        : _createOpenAiClient(httpClient: httpClient);
    final detach = cancelToken?.addListener(() => httpClient?.close());
    Object? failure;
    try {
      if (cancelToken?.isCancelled == true) throw const LlmCancelledException();
      final result = await client.models.list();
      if (cancelToken?.isCancelled == true) throw const LlmCancelledException();
      final models = List<String>.unmodifiable(result.data.map((m) => m.id));
      trace?.add(models.join(', '));
      return models;
    } on oai.NotFoundException {
      return const [];
    } catch (e) {
      final error = cancelToken?.isCancelled == true
          ? const LlmCancelledException()
          : _mapError(e);
      failure = error;
      throw error;
    } finally {
      detach?.call();
      if (httpClient != null) client.close();
      trace?.finish(failure);
    }
  }

  @override
  Future<Duration> testConnection({LlmCancelToken? cancelToken}) async {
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

  oai.ChatCompletionCreateRequest _request(
    List<LlmMessage> messages,
    LlmOptions? opts, {
    bool stream = false,
    required bool useCompletionTokens,
  }) => oai.ChatCompletionCreateRequest(
    model: opts?.model ?? _model,
    messages: messages.map(_message).toList(growable: false),
    maxTokens: useCompletionTokens ? null : opts?.maxTokens,
    maxCompletionTokens: useCompletionTokens ? opts?.maxTokens : null,
    temperature: opts?.temperature,
    streamOptions: stream ? const oai.StreamOptions(includeUsage: true) : null,
  );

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
      return LlmNetworkException(safeMsg, statusCode: status);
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

  bool _isNetwork(Object error) =>
      error is oai.ConnectionException ||
      error is oai.RequestTimeoutException ||
      error is oai.StreamException ||
      error is http.ClientException ||
      error is SocketException ||
      error is TimeoutException ||
      error is IOException;

  String redactSecrets(String raw) =>
      DiagnosticText.redact(raw, secret: _apiKey);
}
