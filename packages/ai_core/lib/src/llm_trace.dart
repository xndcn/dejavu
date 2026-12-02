import 'dart:convert';

import 'package:forum_core/forum_core.dart';
import 'llm_provider.dart';
import 'token_estimator.dart';

abstract interface class LlmTraceObserver {
  void onTrace(LlmTraceEvent event);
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
       feature = feature == null ? null : DiagnosticText.preview(feature);
  final String id,
      providerId,
      model,
      operation,
      status,
      parameterNegotiation,
      redactedMessages,
      outputPreview;
  final DateTime timestamp;
  final String? feature, finishReason, errorType, errorMessage;
  final int? ttftMs;
  final int totalDurationMs, chunkCount, estimatedPromptTokens, toolCallsCount;
  final int? turnIndex;
  final double tokensPerSecond;
  final LlmUsage? actualUsage;
  bool get isStream => operation == 'stream' || operation == 'genkitStream';
  Map<String, Object?> toJson({bool details = true}) => {
    'id': id,
    'time': timestamp.toIso8601String(),
    'provider': providerId,
    'model': model,
    'operation': operation,
    'feature': feature,
    'status': status,
    'ttftMs': ttftMs,
    'totalMs': totalDurationMs,
    'chunks': chunkCount,
    if (toolCallsCount > 0) 'toolCalls': toolCallsCount,
    if (turnIndex != null) 'turn': turnIndex,
    'tokensPerSecond': tokensPerSecond,
    'estimatedPromptTokens': estimatedPromptTokens,
    'promptTokens': actualUsage?.promptTokens,
    'completionTokens': actualUsage?.completionTokens,
    'finishReason': finishReason,
    'negotiation': parameterNegotiation,
    'errorType': errorType,
    'error': errorMessage,
    if (details) ...{'messages': redactedMessages, 'output': outputPreview},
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
    this.scrub,
  );
  final LlmTraceObserver observer;
  final String providerId, model, operation;
  final String? feature;
  final List<LlmMessage> messages;
  final String Function(String) scrub;
  String negotiation;
  final timestamp = DateTime.now().toUtc();
  final watch = Stopwatch()..start();
  final _output = StringBuffer();
  int chunks = 0;
  int toolCallsCount = 0;
  int? turnIndex;
  int? first;
  LlmUsage? usage;
  String? reason;
  static int _next = 0;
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

  void finish(Object? error) {
    final duration = watch.elapsedMilliseconds;
    final count =
        usage?.completionTokens ??
        const TokenEstimator().estimateText(_output.toString());
    observer.onTrace(
      LlmTraceEvent(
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
        toolCallsCount: toolCallsCount,
        turnIndex: turnIndex,
        tokensPerSecond: duration == 0 ? 0 : 1000 * count / duration,
        estimatedPromptTokens: const TokenEstimator().estimateMessages(
          messages,
        ),
        actualUsage: usage,
        finishReason: reason == null ? null : scrub(reason!),
        parameterNegotiation: negotiation,
        redactedMessages: DiagnosticText.preview(
          jsonEncode([
            for (final m in messages)
              {'role': m.role.name, 'content': scrub(m.content)},
          ]),
        ),
        outputPreview: DiagnosticText.preview(scrub(_output.toString())),
        errorType: error?.runtimeType.toString(),
        errorMessage: error == null
            ? null
            : DiagnosticText.preview(scrub(error.toString())),
      ),
    );
  }
}
