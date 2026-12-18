import 'dart:async';
import 'package:forum_core/forum_core.dart';

enum LlmRole { system, user, assistant }

/// Wire protocol mode for OpenAI-compatible endpoints.
/// - [auto]: prefers `/v1/responses` first (unified reasoning + tools), falls
///   back to `/v1/chat/completions` when the gateway does not support
///   `/v1/responses`, and finally applies `reasoning_effort: 'none'` on Chat
///   Completions if tools conflict with default reasoning. Negotiated results
///   are cached per `(baseUrl, model)`.
/// - [chatCompletions]: always uses `/v1/chat/completions` (still auto-retries
///   once with `reasoning_effort: 'none'` when `reasoningEffort == auto` and
///   tools trigger the reasoning-effort conflict).
/// - [responses]: always uses `/v1/responses`.
enum LlmApiMode { auto, chatCompletions, responses }

/// Concrete wire protocol negotiated & verified for a `(baseUrl, model)` pair.
enum LlmResolvedProtocol {
  responses('Responses API'),
  chatCompletions('Chat Completions'),
  chatReasoningNone('Chat Completions（推理已关闭）');

  const LlmResolvedProtocol(this.displayLabel);
  final String displayLabel;
}

/// Reasoning effort preference for reasoning-capable models.
/// - [auto]: omit `reasoning_effort` / `reasoning` so the endpoint uses its
///   model default and third-party non-reasoning gateways never reject unknown
///   parameters.
/// - [none], [low], [medium], [high]: explicitly request the chosen effort.
enum LlmReasoningEffort {
  auto('默认', '遵循模型出厂默认，兼容所有非推理端点', '模型自定'),
  none('极速', '关闭深度思考，秒级响应省 Token', '最快'),
  low('轻思', '轻度推理，适合常规摘要与快速核对', '较快'),
  medium('均衡', '质量与耗时平衡，适合多楼层脉络与追问', '适中'),
  high('深度', '深度推理与交叉验证，适合争议剖析与跨帖专题', '较慢');

  const LlmReasoningEffort(this.shortLabel, this.description, this.speedHint);

  final String shortLabel;
  final String description;
  final String speedHint;

  /// Non-empty compact receipt tag when an explicit effort level is requested;
  /// returns `null` for [LlmReasoningEffort.auto].
  String? get explicitReceiptTag =>
      this == LlmReasoningEffort.auto ? null : '思考：$shortLabel';
}

final class LlmMessage {
  const LlmMessage({required this.role, required this.content});

  const LlmMessage.system(this.content) : role = LlmRole.system;
  const LlmMessage.user(this.content) : role = LlmRole.user;
  const LlmMessage.assistant(this.content) : role = LlmRole.assistant;

  final LlmRole role;
  final String content;
}

enum LlmStructuredOutputSupport { jsonSchema, jsonObject, promptOnly }

final class LlmResponseFormat {
  const LlmResponseFormat.text()
    : support = LlmStructuredOutputSupport.promptOnly,
      name = null,
      schema = null,
      strict = false;
  const LlmResponseFormat.jsonObject()
    : support = LlmStructuredOutputSupport.jsonObject,
      name = null,
      schema = null,
      strict = false;
  const LlmResponseFormat.jsonSchema({
    required String this.name,
    required Map<String, Object?> this.schema,
    this.strict = true,
  }) : support = LlmStructuredOutputSupport.jsonSchema;

  final LlmStructuredOutputSupport support;
  final String? name;
  final Map<String, Object?>? schema;
  final bool strict;
}

/// A vision turn exposes at most one local, batched operation. The model may
/// answer immediately. Only actual tool calls can trigger a host operation.
typedef VisionTool = ({
  String name,
  String description,
  Map<String, Object?> schema,
});

final class VisionCall {
  const VisionCall({
    required this.id,
    required this.name,
    required this.arguments,
    this.protocol,
    this.reasoningItems = const [],
    this.reasoningContent,
  });
  final String id, name, arguments;
  final LlmResolvedProtocol? protocol;
  // Request-local continuation only. Never persisted with the image reading.
  final List<Map<String, dynamic>> reasoningItems;
  final String? reasoningContent;
}

/// Pixels belong to the tool result that produced them, never the user's
/// original attachments. Labels travel with the pixels across wire protocols.
typedef VisionRegion = ({String label, LlmImageAttachment image});
typedef VisionExchange = ({
  VisionCall call,
  String output,
  List<VisionRegion> regions,
});

final class LlmOptions {
  const LlmOptions({
    this.model,
    this.maxTokens,
    this.responseFormat,
    this.reasoningEffort,
    this.temperature,
    this.runId,
    this.stageLabel,
    this.onTraceEvent,
    this.visionTool,
    this.visionHistory = const [],
  });

  final String? model;
  final int? maxTokens;
  final LlmResponseFormat? responseFormat;
  final LlmReasoningEffort? reasoningEffort;
  final double? temperature;
  final String? runId;
  final String? stageLabel;
  final void Function(Object event)? onTraceEvent;
  final VisionTool? visionTool;
  final List<VisionExchange> visionHistory;
}

final class LlmUsage {
  const LlmUsage({
    required this.promptTokens,
    required this.completionTokens,
    this.cachedTokens,
  });

  final int promptTokens;
  final int completionTokens;
  final int? cachedTokens;

  int get totalTokens => promptTokens + completionTokens;

  LlmUsage operator +(LlmUsage other) => LlmUsage(
    promptTokens: promptTokens + other.promptTokens,
    completionTokens: completionTokens + other.completionTokens,
    cachedTokens: (cachedTokens == null && other.cachedTokens == null)
        ? null
        : (cachedTokens ?? 0) + (other.cachedTokens ?? 0),
  );
}

final class LlmResponse {
  const LlmResponse({
    required this.text,
    this.usage,
    this.finishReason,
    this.visionCalls = const [],
  });
  final List<VisionCall> visionCalls;

  final String text;
  final LlmUsage? usage;
  final String? finishReason;
}

final class LlmChunk {
  const LlmChunk({this.text = '', this.usage, this.finishReason});

  final String text;
  final LlmUsage? usage;
  final String? finishReason;
}

/// Cooperative cancellation token enabling instant stream & request abort.
class LlmCancelToken implements ForumCancellation {
  final _forumCalls = <LlmCancelToken>{};

  /// Skip in-flight forum tools without cancelling synthesis or later turns.
  void skipForumSync() {
    for (final child in _forumCalls.toList()) {
      child.cancel();
    }
  }

  void Function() attachForumCall(LlmCancelToken child) {
    _forumCalls.add(child);
    final detach = addListener(child.cancel);
    return () {
      detach();
      _forumCalls.remove(child);
    };
  }

  final _visualCalls = <LlmCancelToken>{};
  void skipImages() {
    for (final token in _visualCalls.toList()) {
      token.cancel();
    }
  }

  void Function() attachImageCall(LlmCancelToken child) {
    _visualCalls.add(child);
    final detach = addListener(child.cancel);
    return () {
      detach();
      _visualCalls.remove(child);
    };
  }

  bool _cancelled = false;
  final List<void Function()> _listeners = <void Function()>[];

  @override
  bool get isCancelled => _cancelled;

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    for (final listener in List<void Function()>.of(_listeners)) {
      listener();
    }
    _listeners.clear();
  }

  @override
  void Function() addListener(void Function() listener) {
    if (_cancelled) {
      listener();
      return () {};
    }
    _listeners.add(listener);
    return () => _listeners.remove(listener);
  }
}

sealed class LlmException implements Exception {
  const LlmException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => '$runtimeType: $message';
}

final class LlmAuthException extends LlmException {
  const LlmAuthException(super.message, {super.statusCode});
}

final class LlmRateLimitException extends LlmException {
  const LlmRateLimitException(super.message, {super.statusCode});
}

final class LlmContextOverflow extends LlmException {
  const LlmContextOverflow(super.message, {super.statusCode});
}

final class LlmNetworkException extends LlmException {
  const LlmNetworkException(
    super.message, {
    super.statusCode,
    this.transient = true,
  });

  final bool transient;
}

/// Shared across the turns of one run. Only opt in if the consumer can
/// discard the interrupted attempt's streamed deltas before replaying it.
final class LlmStreamRecovery {
  LlmStreamRecovery({
    required this.token,
    required this.onRetry,
    this.pendingResume,
  });

  final LlmCancelToken token;
  final void Function(int attempt, bool waitingForResume) onRetry;
  final Future<void>? Function()? pendingResume;
  int _retries = 0;

  Future<T> run<T>(Future<T> Function() attempt) async {
    while (true) {
      if (token.isCancelled) throw const LlmCancelledException();
      try {
        return await attempt();
      } on LlmNetworkException catch (e) {
        if (token.isCancelled) throw const LlmCancelledException();
        if (!e.transient || e.statusCode != null || _retries >= 2) rethrow;
        // Give short drops a chance to recover while locked. Reserve the
        // final attempt for resume when background networking stays blocked.
        final resume = ++_retries == 2 ? pendingResume?.call() : null;
        onRetry(_retries, resume != null);
        final ready = Completer<void>();
        void wake() {
          if (!ready.isCompleted) ready.complete();
        }

        final detach = token.addListener(wake);
        final timer = Timer(
          resume != null
              ? const Duration(minutes: 2)
              : Duration(seconds: _retries == 1 ? 1 : 3),
          wake,
        );
        try {
          await Future.any<void>([ready.future, ?resume]);
          if (resume != null && !token.isCancelled) onRetry(_retries, false);
        } finally {
          timer.cancel();
          detach();
        }
      }
    }
  }
}

final class LlmCancelledException extends LlmException {
  const LlmCancelledException([super.message = '已取消生成']);
}

final class LlmBudgetExceededException extends LlmException {
  const LlmBudgetExceededException(super.message);
}

final class LlmOutputLimitException extends LlmException {
  LlmOutputLimitException(this.limit, {this.partialSummary = ''})
    : super('本次输出达到 $limit Token 上限，结果未保存。');

  LlmOutputLimitException.unspecified()
    : limit = 0,
      partialSummary = '',
      super('模型返回的内容已达到输出上限，结果未保存。');

  LlmOutputLimitException.followups(this.limit)
    : partialSummary = '',
      super('推荐问题达到专用的 $limit Token 上限，已保留上一批问题。');

  final int limit;
  final String partialSummary;
}

final class LlmOtherException extends LlmException {
  const LlmOtherException(super.message, {super.statusCode});
}

/// Presets provide base URL and conservative default context window (never hardcode models).
final class LlmEndpointPreset {
  const LlmEndpointPreset({
    required this.id,
    required this.label,
    required this.baseUrl,
    required this.defaultContextWindow,
  });

  final String id;
  final String label;
  final String baseUrl;
  final int defaultContextWindow;

  static const List<LlmEndpointPreset> all = <LlmEndpointPreset>[
    LlmEndpointPreset(
      id: 'openai',
      label: 'OpenAI',
      baseUrl: 'https://api.openai.com/v1',
      defaultContextWindow: 128000,
    ),
    LlmEndpointPreset(
      id: 'deepseek',
      label: 'DeepSeek',
      baseUrl: 'https://api.deepseek.com/v1',
      defaultContextWindow: 128000,
    ),
    LlmEndpointPreset(
      id: 'qwen',
      label: '通义千问（兼容模式）',
      baseUrl: 'https://dashscope.aliyuncs.com/compatible-mode/v1',
      defaultContextWindow: 128000,
    ),
    LlmEndpointPreset(
      id: 'openrouter',
      label: 'OpenRouter',
      baseUrl: 'https://openrouter.ai/api/v1',
      defaultContextWindow: 128000,
    ),
    LlmEndpointPreset(
      id: 'ollama',
      label: 'Ollama（本地）',
      baseUrl: 'http://localhost:11434/v1',
      defaultContextWindow: 8000,
    ),
    LlmEndpointPreset(
      id: 'custom',
      label: '自定义 OpenAI 兼容',
      baseUrl: '',
      defaultContextWindow: 128000,
    ),
  ];
}

abstract interface class LlmProvider {
  String get id;

  Future<LlmResponse> chat(
    List<LlmMessage> messages, {
    LlmOptions? opts,
    LlmCancelToken? cancelToken,
  });

  Stream<LlmChunk> stream(
    List<LlmMessage> messages, {
    LlmOptions? opts,
    LlmCancelToken? cancelToken,
  });

  Future<List<String>> listModels({LlmCancelToken? cancelToken});

  Future<Duration> testConnection({LlmCancelToken? cancelToken});

  void close();
}

enum LlmImageDetail { auto, low, high }

final class LlmImageAttachment {
  const LlmImageAttachment({
    required this.mimeType,
    required this.base64Data,
    this.detail = LlmImageDetail.auto,
    this.width = 0,
    this.height = 0,
  });
  final String mimeType, base64Data;
  final int width, height;
  final LlmImageDetail detail;
  String get traceLabel =>
      '[$mimeType · $width×$height · ${(base64Data.length * 3 / 4096).ceil()}KB]';
}

final class LlmVisionUnsupportedException extends LlmException {
  const LlmVisionUnsupportedException()
    : super('当前主模型仅支持文本，请更换支持图片的主模型或在引擎连接中测试连接后重试。', statusCode: 400);
}

/// Only this isolated vision entry point accepts binary content.
abstract interface class LlmVisionProvider {
  bool get visionSupported;
  Future<LlmResponse> inspectImages({
    required String system,
    required String question,
    required List<LlmImageAttachment> images,
    LlmOptions? opts,
    LlmCancelToken? cancelToken,
  });
}
