import 'dart:convert';

import 'package:forum_core/forum_core.dart';
import 'llm_provider.dart';
import 'token_estimator.dart';

/// Structured representation of a single redacted message in an LLM turn.
/// Bounded per message so individual truncation never corrupts JSON framing.
final class LlmTraceMessage {
  LlmTraceMessage._({
    required this.role,
    this.name,
    this.toolCallId,
    required this.content,
    required this.truncated,
    required this.estimatedTokens,
  });

  factory LlmTraceMessage({
    required String role,
    required String content,
    String? name,
    String? toolCallId,
    bool? truncated,
    int? estimatedTokens,
    int maxBytes = 24576,
    String Function(String)? scrub,
  }) {
    final scrubbed = scrub == null ? content : scrub(content);
    final scrubbedName = name == null
        ? null
        : DiagnosticText.preview(
            scrub == null ? name : scrub(name),
            maxBytes: 256,
          );
    final scrubbedToolCallId = toolCallId == null
        ? null
        : DiagnosticText.preview(
            scrub == null ? toolCallId : scrub(toolCallId),
            maxBytes: 256,
          );
    return LlmTraceMessage._(
      role: role,
      name: scrubbedName,
      toolCallId: scrubbedToolCallId,
      content: _boundedPreview(scrubbed, maxBytes: maxBytes),
      truncated: truncated ?? _exceedsBytes(scrubbed, maxBytes: maxBytes),
      estimatedTokens:
          estimatedTokens ?? const TokenEstimator().estimateText(scrubbed),
    );
  }

  final String role;
  final String? name;
  final String? toolCallId;
  final String content;
  final bool truncated;
  final int estimatedTokens;

  Map<String, Object?> toJson() => <String, Object?>{
    'role': role,
    if (name != null && name!.isNotEmpty) 'name': name,
    if (toolCallId != null && toolCallId!.isNotEmpty) 'toolCallId': toolCallId,
    'content': content,
    if (truncated) 'truncated': true,
    'estimatedTokens': estimatedTokens,
  };

  factory LlmTraceMessage.fromJson(Map<String, dynamic> json) =>
      LlmTraceMessage(
        role: json['role']?.toString() ?? 'user',
        name: json['name'] as String?,
        toolCallId: json['toolCallId'] as String?,
        content: json['content']?.toString() ?? '',
        truncated: json['truncated'] == true,
        estimatedTokens: (json['estimatedTokens'] as num?)?.toInt(),
      );
}

/// Structured tool call emitted by the model during a single LLM turn.
final class LlmTraceToolCall {
  LlmTraceToolCall({
    required this.id,
    required String name,
    required String arguments,
    String Function(String)? scrub,
    int maxBytes = 16384,
  }) : name = DiagnosticText.preview(
         scrub == null ? name : scrub(name),
         maxBytes: 256,
       ),
       arguments = _boundedPreview(
         scrub == null ? arguments : scrub(arguments),
         maxBytes: maxBytes,
       );

  final String id;
  final String name;
  final String arguments;

  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'name': name,
    'arguments': arguments,
  };

  factory LlmTraceToolCall.fromJson(Map<String, dynamic> json) =>
      LlmTraceToolCall(
        id: json['id']?.toString() ?? '',
        name: json['name']?.toString() ?? '',
        arguments: json['arguments']?.toString() ?? '{}',
      );
}

/// Kind of span recorded inside an [AiRunTrace].
enum AiTraceSpanKind { stage, llmTurn, toolCall }

/// A single ordered execution node inside an [AiRunTrace].
final class AiTraceSpan {
  AiTraceSpan({
    required this.id,
    required this.kind,
    required String name,
    required this.startedAt,
    this.durationMs = 0,
    this.status = 'ok',
    String? summary,
    Map<String, Object?> metrics = const <String, Object?>{},
    this.llmEvent,
    String? inputJson,
    String? outputJson,
    this.truncated = false,
    String Function(String)? scrub,
    int maxPayloadBytes = 32768,
  }) : name = DiagnosticText.preview(
         scrub == null ? name : scrub(name),
         maxBytes: 256,
       ),
       summary = summary == null
           ? null
           : DiagnosticText.preview(
               scrub == null ? summary : scrub(summary),
               maxBytes: 2048,
             ),
       metrics = metrics.isEmpty
           ? const <String, Object?>{}
           : Map<String, Object?>.unmodifiable(
               _scrubStructuredMap(metrics, scrub),
             ),
       inputJson = inputJson == null
           ? null
           : _boundedPreview(
               scrub == null ? inputJson : scrub(inputJson),
               maxBytes: maxPayloadBytes,
             ),
       outputJson = outputJson == null
           ? null
           : _boundedPreview(
               scrub == null ? outputJson : scrub(outputJson),
               maxBytes: maxPayloadBytes,
             );

  final String id;
  final AiTraceSpanKind kind;
  final String name;
  final DateTime startedAt;
  final int durationMs;

  /// One of `'running'`, `'ok'`, `'completed'`, `'failed'`, `'skipped'`, `'cancelled'`, `'error'`.
  final String status;
  final String? summary;
  final Map<String, Object?> metrics;
  final LlmTraceEvent? llmEvent;
  final String? inputJson;
  final String? outputJson;
  final bool truncated;

  Map<String, Object?> toJson({bool details = true}) => <String, Object?>{
    'id': id,
    'kind': kind.name,
    'name': name,
    'startedAt': startedAt.toIso8601String(),
    'durationMs': durationMs,
    'status': status,
    if (summary != null && summary!.isNotEmpty) 'summary': summary,
    if (metrics.isNotEmpty) 'metrics': metrics,
    if (truncated) 'truncated': true,
    if (llmEvent != null) 'llmEvent': llmEvent!.toJson(details: details),
    if (details && inputJson != null) 'input': inputJson,
    if (details && outputJson != null) 'output': outputJson,
  };
}

/// Complete end-to-end trace of an AI run (aggregating local stages, multi-turn
/// LLM calls, and tool executions under a shared [runId]).
final class AiRunTrace {
  AiRunTrace({
    required this.runId,
    required String feature,
    required String title,
    required this.startedAt,
    this.durationMs = 0,
    this.status = 'running',
    String model = '',
    String? protocol,
    this.totalPromptTokens = 0,
    this.totalCompletionTokens = 0,
    this.totalCachedTokens = 0,
    this.llmTurnCount = 0,
    this.toolCallCount = 0,
    List<AiTraceSpan> spans = const <AiTraceSpan>[],
    String finalOutputPreview = '',
    String? errorSummary,
    String Function(String)? scrub,
  }) : feature = DiagnosticText.preview(
         scrub == null ? feature : scrub(feature),
         maxBytes: 128,
       ),
       title = DiagnosticText.preview(
         scrub == null ? title : scrub(title),
         maxBytes: 512,
       ),
       model = DiagnosticText.preview(
         scrub == null ? model : scrub(model),
         maxBytes: 256,
       ),
       protocol = protocol == null
           ? null
           : DiagnosticText.preview(
               scrub == null ? protocol : scrub(protocol),
               maxBytes: 128,
             ),
       spans = List<AiTraceSpan>.unmodifiable(spans),
       finalOutputPreview = DiagnosticText.preview(
         scrub == null ? finalOutputPreview : scrub(finalOutputPreview),
         maxBytes: 32768,
       ),
       errorSummary = errorSummary == null
           ? null
           : DiagnosticText.preview(
               scrub == null ? errorSummary : scrub(errorSummary),
               maxBytes: 4096,
             );

  final String runId;
  final String feature;
  final String title;
  final DateTime startedAt;
  final int durationMs;

  /// One of `'running'`, `'completed'`, `'cancelled'`, `'error'`.
  final String status;
  final String model;
  final String? protocol;
  final int totalPromptTokens;
  final int totalCompletionTokens;
  final int totalCachedTokens;
  final int llmTurnCount;
  final int toolCallCount;
  final List<AiTraceSpan> spans;
  final String finalOutputPreview;
  final String? errorSummary;

  int get totalTokens => totalPromptTokens + totalCompletionTokens;

  AiRunTrace copyWith({
    String? title,
    int? durationMs,
    String? status,
    String? model,
    String? protocol,
    int? totalPromptTokens,
    int? totalCompletionTokens,
    int? totalCachedTokens,
    int? llmTurnCount,
    int? toolCallCount,
    List<AiTraceSpan>? spans,
    String? finalOutputPreview,
    String? errorSummary,
  }) => AiRunTrace(
    runId: runId,
    feature: feature,
    title: title ?? this.title,
    startedAt: startedAt,
    durationMs: durationMs ?? this.durationMs,
    status: status ?? this.status,
    model: model ?? this.model,
    protocol: protocol ?? this.protocol,
    totalPromptTokens: totalPromptTokens ?? this.totalPromptTokens,
    totalCompletionTokens: totalCompletionTokens ?? this.totalCompletionTokens,
    totalCachedTokens: totalCachedTokens ?? this.totalCachedTokens,
    llmTurnCount: llmTurnCount ?? this.llmTurnCount,
    toolCallCount: toolCallCount ?? this.toolCallCount,
    spans: spans ?? this.spans,
    finalOutputPreview: finalOutputPreview ?? this.finalOutputPreview,
    errorSummary: errorSummary ?? this.errorSummary,
  );

  Map<String, Object?> toJson({bool details = true}) => <String, Object?>{
    'runId': runId,
    'feature': feature,
    'title': title,
    'startedAt': startedAt.toIso8601String(),
    'durationMs': durationMs,
    'status': status,
    'model': model,
    if (protocol != null && protocol!.isNotEmpty) 'protocol': protocol,
    'totalPromptTokens': totalPromptTokens,
    'totalCompletionTokens': totalCompletionTokens,
    if (totalCachedTokens > 0) 'totalCachedTokens': totalCachedTokens,
    'llmTurnCount': llmTurnCount,
    'toolCallCount': toolCallCount,
    if (errorSummary != null && errorSummary!.isNotEmpty)
      'errorSummary': errorSummary,
    if (details && finalOutputPreview.isNotEmpty)
      'finalOutputPreview': finalOutputPreview,
    'spans': [for (final s in spans) s.toJson(details: details)],
  };
}

/// Observer receiving individual LLM trace events.
abstract interface class LlmTraceObserver {
  void onTrace(LlmTraceEvent event);
}

/// Optional extended observer interface for structured run-level tracing
/// (start, ordered stage/LLM/tool spans, and finish). Existing [LlmTraceObserver]
/// implementations remain 100% backwards-compatible.
abstract interface class AiRunTraceObserver implements LlmTraceObserver {
  void onRunStart(AiRunTrace run);
  void onRunSpan(String runId, AiTraceSpan span);
  void onRunFinish(AiRunTrace run);
}

/// Helper to create unique run IDs across pure Dart packages.
String generateAiRunId({String prefix = 'run'}) {
  final ts = DateTime.now().toUtc().microsecondsSinceEpoch;
  return '${prefix}_${ts}_${++_runIdSeq}';
}

int _runIdSeq = 0;

/// Mutable run-level trace builder that emits live updates to an
/// [AiRunTraceObserver] (when the provider's observer implements it).
class AiRunTraceController {
  AiRunTraceController({
    required this.observer,
    required this.runId,
    required this.feature,
    required this.title,
    this.model = '',
    this.protocol,
    this.scrub,
  }) : startedAt = DateTime.now().toUtc() {
    _watch.start();
    if (_runObserver != null && captureDiagnostics(observer)) {
      _runObserver!.onRunStart(snapshot);
    }
  }

  final LlmTraceObserver? observer;
  final String runId;
  final String feature;
  final String title;
  String model;
  String? protocol;
  final String Function(String)? scrub;
  final DateTime startedAt;
  final Stopwatch _watch = Stopwatch();
  final List<AiTraceSpan> _spans = <AiTraceSpan>[];

  int _totalPromptTokens = 0;
  int _totalCompletionTokens = 0;
  int _totalCachedTokens = 0;
  int _llmTurnCount = 0;
  int _toolCallCount = 0;
  String _status = 'running';
  String _finalOutputPreview = '';
  String? _errorSummary;
  int _spanSeq = 0;
  bool _finished = false;

  AiRunTraceObserver? get _runObserver =>
      observer is AiRunTraceObserver ? observer as AiRunTraceObserver : null;

  bool get isFinished => _finished;

  AiRunTrace get snapshot => AiRunTrace(
    runId: runId,
    feature: feature,
    title: title,
    startedAt: startedAt,
    durationMs: _watch.elapsedMilliseconds,
    status: _status,
    model: model,
    protocol: protocol,
    totalPromptTokens: _totalPromptTokens,
    totalCompletionTokens: _totalCompletionTokens,
    totalCachedTokens: _totalCachedTokens,
    llmTurnCount: _llmTurnCount,
    toolCallCount: _toolCallCount,
    spans: _spans,
    finalOutputPreview: _finalOutputPreview,
    errorSummary: _errorSummary,
    scrub: scrub,
  );

  void recordStage({
    required String name,
    required int durationMs,
    String status = 'ok',
    String? summary,
    Map<String, Object?> metrics = const <String, Object?>{},
    DateTime? startedAt,
  }) {
    final span = AiTraceSpan(
      id: '$runId:stage:${++_spanSeq}',
      kind: AiTraceSpanKind.stage,
      name: name,
      startedAt: startedAt ?? DateTime.now().toUtc(),
      durationMs: durationMs,
      status: status,
      summary: summary,
      metrics: metrics,
      scrub: scrub,
    );
    _addSpan(span);
  }

  void recordToolCall({
    required String toolName,
    required Object? input,
    required Object? output,
    required int durationMs,
    required String status,
    String? summary,
    DateTime? startedAt,
  }) {
    _toolCallCount++;
    final rawIn = _encodeSafeJson(input);
    final rawOut = _encodeSafeJson(output);
    final scrubbedIn = scrub == null ? rawIn : scrub!(rawIn);
    final scrubbedOut = scrub == null ? rawOut : scrub!(rawOut);
    final truncated =
        _exceedsBytes(scrubbedIn, maxBytes: 32768) ||
        _exceedsBytes(scrubbedOut, maxBytes: 32768);
    final span = AiTraceSpan(
      id: '$runId:tool:${++_spanSeq}',
      kind: AiTraceSpanKind.toolCall,
      name: toolName,
      startedAt: startedAt ?? DateTime.now().toUtc(),
      durationMs: durationMs,
      status: status,
      summary: summary,
      inputJson: scrubbedIn,
      outputJson: scrubbedOut,
      truncated: truncated,
      scrub: scrub,
    );
    _addSpan(span);
  }

  void recordLlmTurn(LlmTraceEvent event) {
    _llmTurnCount++;
    if (event.model.isNotEmpty) model = event.model;
    if (event.protocol != null && event.protocol!.isNotEmpty) {
      protocol = event.protocol;
    }
    final u = event.actualUsage;
    if (u != null) {
      _totalPromptTokens += u.promptTokens;
      _totalCompletionTokens += u.completionTokens;
      _totalCachedTokens += u.cachedTokens ?? 0;
    } else {
      _totalPromptTokens += event.estimatedPromptTokens;
      _totalCompletionTokens += const TokenEstimator().estimateText(
        event.outputPreview,
      );
    }
    final label = event.stageLabel != null && event.stageLabel!.isNotEmpty
        ? '${event.stageLabel} · Turn ${event.turnIndex ?? _llmTurnCount}'
        : 'LLM Turn ${event.turnIndex ?? _llmTurnCount}';
    final span = AiTraceSpan(
      id: '$runId:llm:${++_spanSeq}',
      kind: AiTraceSpanKind.llmTurn,
      name: label,
      startedAt: event.timestamp,
      durationMs: event.totalDurationMs,
      status: event.status,
      summary: _summarizeLlmTurn(event),
      llmEvent: event,
      scrub: scrub,
    );
    _addSpan(span);
  }

  void _addSpan(AiTraceSpan span) {
    _spans.add(span);
    if (_runObserver != null && captureDiagnostics(observer)) {
      _runObserver!.onRunSpan(runId, span);
    }
  }

  void finish({
    required String status,
    String? finalOutputPreview,
    Object? error,
  }) {
    if (_finished) return;
    _finished = true;
    _watch.stop();
    _status = status;
    if (finalOutputPreview != null) {
      final safe = scrub == null
          ? finalOutputPreview
          : scrub!(finalOutputPreview);
      _finalOutputPreview = DiagnosticText.preview(safe, maxBytes: 32768);
    }
    if (error != null) {
      final raw = error.toString();
      _errorSummary = DiagnosticText.preview(
        scrub == null ? raw : scrub!(raw),
        maxBytes: 4096,
      );
    }
    if (_runObserver != null && captureDiagnostics(observer)) {
      _runObserver!.onRunFinish(snapshot);
    }
  }

  static String _summarizeLlmTurn(LlmTraceEvent e) {
    final parts = <String>[
      if (e.ttftMs != null) 'TTFT ${e.ttftMs}ms',
      '${e.totalDurationMs}ms',
      if (e.toolCalls.isNotEmpty)
        '调工具 ${e.toolCalls.map((c) => c.name).join(', ')}'
      else if (e.toolCallsCount > 0)
        '${e.toolCallsCount} 次工具请求',
      if (e.reasoningPreview != null && e.reasoningPreview!.isNotEmpty) '含思考链',
      if (e.actualUsage != null)
        '${e.actualUsage!.promptTokens}→${e.actualUsage!.completionTokens} tok',
    ];
    return parts.join(' · ');
  }

  static String _encodeSafeJson(Object? value) {
    if (value == null) return 'null';
    if (value is String) return value;
    try {
      return const JsonEncoder.withIndent('  ').convert(value);
    } catch (_) {
      return value.toString();
    }
  }
}

final class LlmTraceEvent {
  LlmTraceEvent({
    required this.id,
    required this.timestamp,
    required String providerId,
    required String model,
    required this.operation,
    String? feature,
    required this.status,
    this.ttftMs,
    required this.totalDurationMs,
    required this.chunkCount,
    required this.tokensPerSecond,
    required this.estimatedPromptTokens,
    this.actualUsage,
    String? finishReason,
    required String parameterNegotiation,
    required String redactedMessages,
    required String outputPreview,
    this.errorType,
    String? errorMessage,
    this.toolCallsCount = 0,
    this.turnIndex,
    String? runId,
    String? stageLabel,
    String? protocol,
    String? reasoningPreview,
    List<LlmTraceToolCall> toolCalls = const <LlmTraceToolCall>[],
    List<LlmTraceMessage> structuredMessages = const <LlmTraceMessage>[],
  }) : redactedMessages = DiagnosticText.preview(redactedMessages),
       outputPreview = DiagnosticText.preview(outputPreview),
       model = DiagnosticText.preview(model),
       providerId = DiagnosticText.preview(providerId),
       parameterNegotiation = DiagnosticText.preview(parameterNegotiation),
       errorMessage = errorMessage == null
           ? null
           : DiagnosticText.preview(errorMessage),
       finishReason = finishReason == null
           ? null
           : DiagnosticText.preview(finishReason),
       feature = feature == null ? null : DiagnosticText.preview(feature),
       runId = runId == null ? null : DiagnosticText.preview(runId),
       stageLabel = stageLabel == null
           ? null
           : DiagnosticText.preview(stageLabel),
       protocol = protocol == null ? null : DiagnosticText.preview(protocol),
       reasoningPreview = reasoningPreview == null || reasoningPreview.isEmpty
           ? null
           : DiagnosticText.preview(reasoningPreview, maxBytes: 32768),
       toolCalls = List<LlmTraceToolCall>.unmodifiable(toolCalls),
       structuredMessages = List<LlmTraceMessage>.unmodifiable(
         structuredMessages,
       );

  final String id,
      providerId,
      model,
      operation,
      status,
      parameterNegotiation,
      redactedMessages,
      outputPreview;
  final DateTime timestamp;
  final String? feature,
      finishReason,
      errorType,
      errorMessage,
      runId,
      stageLabel,
      protocol,
      reasoningPreview;
  final int? ttftMs;
  final int totalDurationMs, chunkCount, estimatedPromptTokens, toolCallsCount;
  final int? turnIndex;
  final double tokensPerSecond;
  final LlmUsage? actualUsage;
  final List<LlmTraceToolCall> toolCalls;
  final List<LlmTraceMessage> structuredMessages;

  bool get isStream => operation == 'stream' || operation == 'genkitStream';

  Map<String, Object?> toJson({bool details = true}) => {
    'id': id,
    if (runId != null && runId!.isNotEmpty) 'runId': runId,
    if (stageLabel != null && stageLabel!.isNotEmpty) 'stageLabel': stageLabel,
    if (protocol != null && protocol!.isNotEmpty) 'protocol': protocol,
    'time': timestamp.toIso8601String(),
    'provider': providerId,
    'model': model,
    'operation': operation,
    'feature': feature,
    'status': status,
    'ttftMs': ttftMs,
    'totalMs': totalDurationMs,
    'chunks': chunkCount,
    if (toolCallsCount > 0) 'toolCallsCount': toolCallsCount,
    if (toolCalls.isNotEmpty)
      'toolCalls': [for (final tc in toolCalls) tc.toJson()],
    if (turnIndex != null) 'turn': turnIndex,
    'tokensPerSecond': tokensPerSecond,
    'estimatedPromptTokens': estimatedPromptTokens,
    'promptTokens': actualUsage?.promptTokens,
    'completionTokens': actualUsage?.completionTokens,
    if (actualUsage?.cachedTokens != null)
      'cachedTokens': actualUsage!.cachedTokens,
    'finishReason': finishReason,
    'negotiation': parameterNegotiation,
    'errorType': errorType,
    'error': errorMessage,
    if (details) ...{
      if (reasoningPreview != null && reasoningPreview!.isNotEmpty)
        'reasoning': reasoningPreview,
      if (structuredMessages.isNotEmpty)
        'structuredMessages': [for (final m in structuredMessages) m.toJson()],
      'messages': redactedMessages,
      'output': outputPreview,
    },
  };
}

/// Per-call state. A provider may have multiple concurrent streams.
class LlmTraceRecorder {
  LlmTraceRecorder(
    this.observer,
    this.providerId,
    this.model,
    this.operation,
    this.feature,
    this.messages,
    this.negotiation,
    this.scrub, {
    this.runId,
    this.stageLabel,
    this.protocol,
    List<LlmTraceMessage>? structuredMessages,
    this.onFinished,
  }) : _explicitStructuredMessages = structuredMessages;

  final LlmTraceObserver observer;
  final String providerId, model, operation;
  final String? feature;
  final List<LlmMessage> messages;
  final List<LlmTraceMessage>? _explicitStructuredMessages;
  final String Function(String) scrub;
  final void Function(LlmTraceEvent event)? onFinished;
  String negotiation;
  String? runId;
  String? stageLabel;
  String? protocol;
  final timestamp = DateTime.now().toUtc();
  final watch = Stopwatch()..start();
  final _output = StringBuffer();
  final _reasoning = StringBuffer();
  final List<LlmTraceToolCall> _toolCalls = <LlmTraceToolCall>[];
  int chunks = 0;
  int toolCallsCount = 0;
  int? turnIndex;
  int? first;
  LlmUsage? usage;
  String? reason;
  static int _next = 0;

  void resetAttempt() {
    _output.clear();
    _reasoning.clear();
    _toolCalls.clear();
    chunks = 0;
    toolCallsCount = 0;
    first = null;
    usage = null;
    reason = null;
  }

  void add(String text) {
    if (text.isEmpty) return;
    first ??= watch.elapsedMilliseconds;
    chunks++;

    // Retain bounded input to the final scrubber even for long-lived streams.
    final space = 65536 - _output.length;
    if (space > 0) {
      _output.write(text.substring(0, text.length.clamp(0, space)));
    }
  }

  bool get hasReasoning => _reasoning.isNotEmpty;

  void addReasoning(String text) {
    if (text.isEmpty) return;
    final space = 32768 - _reasoning.length;
    if (space > 0) {
      _reasoning.write(text.substring(0, text.length.clamp(0, space)));
    }
  }

  void addToolCall({
    required String id,
    required String name,
    required String arguments,
  }) {
    _toolCalls.add(
      LlmTraceToolCall(id: id, name: name, arguments: arguments, scrub: scrub),
    );
    if (toolCallsCount < _toolCalls.length) {
      toolCallsCount = _toolCalls.length;
    }
  }

  void finish(Object? error) {
    final duration = watch.elapsedMilliseconds;
    final count =
        usage?.completionTokens ??
        const TokenEstimator().estimateText(_output.toString());
    final structured =
        _explicitStructuredMessages ??
        <LlmTraceMessage>[
          for (final m in messages)
            LlmTraceMessage(
              role: m.role.name,
              content: m.content,
              scrub: scrub,
            ),
        ];
    final event = LlmTraceEvent(
      id: (++_next).toString(),
      timestamp: timestamp,
      providerId: scrub(providerId),
      model: scrub(model),
      operation: operation,
      feature: feature == null ? null : scrub(feature!),
      status: error == null
          ? 'completed'
          : error is LlmCancelledException
          ? 'cancelled'
          : 'error',
      ttftMs: (operation == 'stream' || operation == 'genkitStream')
          ? first
          : null,
      totalDurationMs: duration,
      chunkCount: chunks,
      toolCallsCount: toolCallsCount > _toolCalls.length
          ? toolCallsCount
          : _toolCalls.length,
      toolCalls: _toolCalls,
      turnIndex: turnIndex,
      runId: runId == null ? null : scrub(runId!),
      stageLabel: stageLabel == null ? null : scrub(stageLabel!),
      protocol: protocol == null ? null : scrub(protocol!),
      reasoningPreview: _reasoning.isEmpty
          ? null
          : DiagnosticText.preview(
              scrub(_reasoning.toString()),
              maxBytes: 32768,
            ),
      tokensPerSecond: duration == 0 ? 0 : 1000 * count / duration,
      estimatedPromptTokens: const TokenEstimator().estimateMessages(messages),
      actualUsage: usage,
      finishReason: reason == null ? null : scrub(reason!),
      parameterNegotiation: scrub(negotiation),
      structuredMessages: structured,
      redactedMessages: DiagnosticText.preview(
        jsonEncode([
          for (final m in structured)
            <String, Object?>{
              'role': m.role,
              if (m.name != null) 'name': m.name,
              if (m.toolCallId != null) 'toolCallId': m.toolCallId,
              'content': m.content,
              if (m.truncated) 'truncated': true,
            },
        ]),
      ),
      outputPreview: DiagnosticText.preview(scrub(_output.toString())),
      errorType: error?.runtimeType.toString(),
      errorMessage: error == null
          ? null
          : DiagnosticText.preview(scrub(error.toString())),
    );
    observer.onTrace(event);
    onFinished?.call(event);
  }
}

bool _exceedsBytes(String input, {required int maxBytes}) {
  final safe = DiagnosticText.redact(input);
  if (safe.length * 3 <= maxBytes) return false;
  return utf8.encode(safe).length > maxBytes;
}

String _boundedPreview(String input, {required int maxBytes}) =>
    DiagnosticText.preview(input, maxBytes: maxBytes);

Map<String, Object?> _scrubStructuredMap(
  Map<String, Object?> source,
  String Function(String)? scrub,
) => <String, Object?>{
  for (final e in source.entries)
    DiagnosticText.preview(scrub == null ? e.key : scrub(e.key), maxBytes: 128):
        _scrubStructuredValue(e.value, scrub),
};

Object? _scrubStructuredValue(Object? value, String Function(String)? scrub) =>
    switch (value) {
      String s => DiagnosticText.preview(
        scrub == null ? s : scrub(s),
        maxBytes: 1024,
      ),
      Map<String, Object?> m => _scrubStructuredMap(m, scrub),
      Iterable<Object?> list => <Object?>[
        for (final v in list) _scrubStructuredValue(v, scrub),
      ],
      _ => value,
    };
