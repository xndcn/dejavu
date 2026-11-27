import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:openai_dart/openai_dart.dart' as oai;

import 'llm_provider.dart';

/// OpenAI-compatible [LlmProvider] with cooperative stream abort and safe
/// `max_tokens` / `max_completion_tokens` negotiation.
final class OpenAiCompatibleProvider implements LlmProvider {
  OpenAiCompatibleProvider({
    required String apiKey,
    required String baseUrl,
    required String model,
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
    if (cancelToken?.isCancelled == true) {
      throw const LlmCancelledException();
    }
    try {
      final result = await _sharedClient.models.list();
      return List<String>.unmodifiable(result.data.map((m) => m.id));
    } on oai.NotFoundException {
      return const <String>[];
    } catch (error) {
      throw _mapError(error);
    }
  }

  @override
  Future<Duration> testConnection({LlmCancelToken? cancelToken}) async {
    final watch = Stopwatch()..start();
    // Reserve 256 tokens so reasoning models do not fail a 1-token probe.
    await chat(
      const <LlmMessage>[LlmMessage.user('Reply with OK.')],
      opts: const LlmOptions(maxTokens: 256),
      cancelToken: cancelToken,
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

  String redactSecrets(String raw) {
    final withoutKey = _apiKey.isEmpty
        ? raw
        : raw.replaceAll(_apiKey, '[REDACTED]');
    final withoutFragments = withoutKey.replaceAll(
      RegExp(r'\bsk-[A-Za-z0-9_*….-]+', caseSensitive: false),
      '[REDACTED]',
    );
    return withoutFragments.replaceAllMapped(
      RegExp(r'Bearer\s+\S+', caseSensitive: false),
      (_) => 'Bearer [REDACTED]',
    );
  }
}
