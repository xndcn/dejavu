import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:ai_core/ai_core.dart';
import 'package:discuz7_adapter/discuz7_adapter.dart';
import 'package:forum_core/forum_core.dart';
import 'package:talker/talker.dart';

class DebugHub
    implements DiscuzNetworkObserver, AiRunTraceObserver, DiagnosticRecording {
  String _knownSecret = '';
  // Supplied by the composition root when AI settings change; never logged.
  set configuredSecret(String value) => _knownSecret = value;
  @override
  String redactKnownSecrets(String text) => _knownSecret.isEmpty
      ? text
      : text.replaceAll(_knownSecret, DiagnosticText.marker);
  String _scrub(String text) =>
      DiagnosticText.redact(text, secret: _knownSecret);
  final _sensitiveKey = RegExp(
    r'^(?:authorization|proxy-authorization|cookie|set-cookie|(?:x-)?api[_-]?key|cdb_auth|formhash|answer|password|access_token)$',
    caseSensitive: false,
  );
  Object? _scrubFields(Object? data) => switch (data) {
    Map<String, Object?> map => {
      for (final e in map.entries)
        _scrub(e.key): _sensitiveKey.hasMatch(e.key)
            ? DiagnosticText.marker
            : _scrubFields(e.value),
    },
    Iterable<Object?> list => [for (final v in list) _scrubFields(v)],
    String value => _scrub(value),
    _ => data,
  };
  final _talker = Talker(
    settings: TalkerSettings(maxHistoryItems: 200, useConsoleLogs: false),
  );
  final _http = ListQueue<DiscuzHttpTrace>(100);
  final _ai = ListQueue<LlmTraceEvent>(100);
  final _aiRuns = ListQueue<AiRunTrace>(30);
  final _errors = ListQueue<String>(100);
  final _updates = StreamController<void>.broadcast();
  Stream<void> get changes => _updates.stream;
  Iterable<DiscuzHttpTrace> get http => _http.toList().reversed;
  Iterable<LlmTraceEvent> get ai => _ai.toList().reversed;
  Iterable<AiRunTrace> get aiRuns => _aiRuns.toList().reversed;
  Iterable<TalkerData> get events => _talker.history.reversed;
  bool _recording = true;
  @override
  bool get recording => _recording;
  set recording(bool value) {
    _recording = value;
    _updates.add(null);
  }

  /// Looks up a recorded [AiRunTrace] by its exact [runId], or null if evicted.
  AiRunTrace? findRun(String? runId) {
    if (runId == null || runId.isEmpty) return null;
    for (final r in _aiRuns) {
      if (r.runId == runId) return r;
    }
    return null;
  }

  /// Finds the most recent [AiRunTrace] matching [feature] (and optional title
  /// substring, e.g., `#threadId`) for quick context debug shortcuts.
  AiRunTrace? findLatestRun({String? feature, String? titleContains}) {
    for (final r in aiRuns) {
      if (feature != null && r.feature != feature) continue;
      if (titleContains != null &&
          titleContains.isNotEmpty &&
          !r.title.contains(titleContains)) {
        continue;
      }
      return r;
    }
    return null;
  }

  static void _append<T>(Queue<T> queue, T value, int cap) {
    if (queue.length >= cap) queue.removeFirst();
    queue.addLast(value);
  }

  void _upsertRun(AiRunTrace run) {
    final list = _aiRuns.toList();
    final idx = list.indexWhere((r) => r.runId == run.runId);
    if (idx >= 0) {
      list[idx] = run;
      _aiRuns
        ..clear()
        ..addAll(list);
    } else {
      _append(_aiRuns, run, 30);
    }
  }

  AiTraceSpan _scrubSpan(AiTraceSpan s) => AiTraceSpan(
    id: s.id,
    kind: s.kind,
    name: s.name,
    startedAt: s.startedAt,
    durationMs: s.durationMs,
    status: s.status,
    summary: s.summary,
    metrics: s.metrics,
    llmEvent: s.llmEvent,
    inputJson: s.inputJson,
    outputJson: s.outputJson,
    truncated: s.truncated,
    scrub: _scrub,
  );

  AiRunTrace _scrubRun(AiRunTrace run) => AiRunTrace(
    runId: run.runId,
    feature: run.feature,
    title: run.title,
    startedAt: run.startedAt,
    durationMs: run.durationMs,
    status: run.status,
    model: run.model,
    protocol: run.protocol,
    totalPromptTokens: run.totalPromptTokens,
    totalCompletionTokens: run.totalCompletionTokens,
    totalCachedTokens: run.totalCachedTokens,
    llmTurnCount: run.llmTurnCount,
    toolCallCount: run.toolCallCount,
    spans: [for (final s in run.spans) _scrubSpan(s)],
    finalOutputPreview: run.finalOutputPreview,
    errorSummary: run.errorSummary,
    scrub: _scrub,
  );

  @override
  void onRunStart(AiRunTrace run) {
    if (!recording) return;
    final safe = _scrubRun(run);
    _upsertRun(safe);
    log('AI_RUN', 'START ${safe.feature} · ${safe.title} (${safe.model})');
  }

  @override
  void onRunSpan(String runId, AiTraceSpan span) {
    if (!recording) return;
    final current = findRun(runId);
    if (current == null) return;
    final safeSpan = _scrubSpan(span);
    final nextSpans = <AiTraceSpan>[...current.spans, safeSpan];
    var promptTok = current.totalPromptTokens;
    var completionTok = current.totalCompletionTokens;
    var cachedTok = current.totalCachedTokens;
    var llmTurns = current.llmTurnCount;
    var toolCalls = current.toolCallCount;
    var model = current.model;
    var protocol = current.protocol;

    if (span.kind == AiTraceSpanKind.llmTurn && span.llmEvent != null) {
      final ev = span.llmEvent!;
      llmTurns++;
      if (ev.model.isNotEmpty) model = ev.model;
      if (ev.protocol != null && ev.protocol!.isNotEmpty) {
        protocol = ev.protocol;
      }
      if (ev.actualUsage != null) {
        promptTok += ev.actualUsage!.promptTokens;
        completionTok += ev.actualUsage!.completionTokens;
        cachedTok += ev.actualUsage!.cachedTokens ?? 0;
      } else {
        promptTok += ev.estimatedPromptTokens;
        completionTok += const TokenEstimator().estimateText(ev.outputPreview);
      }
    } else if (span.kind == AiTraceSpanKind.toolCall) {
      toolCalls++;
    }

    final elapsedMs = DateTime.now()
        .toUtc()
        .difference(current.startedAt)
        .inMilliseconds
        .clamp(0, 1 << 30);
    _upsertRun(
      current.copyWith(
        durationMs: elapsedMs,
        model: model,
        protocol: protocol,
        totalPromptTokens: promptTok,
        totalCompletionTokens: completionTok,
        totalCachedTokens: cachedTok,
        llmTurnCount: llmTurns,
        toolCallCount: toolCalls,
        spans: nextSpans,
      ),
    );
    _updates.add(null);
  }

  @override
  void onRunFinish(AiRunTrace run) {
    if (!recording) return;
    final safe = _scrubRun(run);
    _upsertRun(safe);
    log(
      'AI_RUN',
      '${safe.status.toUpperCase()} ${safe.feature} · ${safe.durationMs} ms · '
          '${safe.llmTurnCount} LLM · ${safe.toolCallCount} tools · ${safe.totalTokens} tok',
    );
  }

  @override
  void onTrace(Object event) {
    if (!recording) return;
    if (event is DiscuzHttpTrace) {
      _append(_http, event, 100);
      log(
        'HTTP',
        '${event.method} ${event.uri.path} · ${event.statusCode} · ${event.networkDurationMs} ms',
      );
    } else if (event is LlmTraceEvent) {
      _append(_ai, event, 100);
      log(
        'LLM',
        '${event.model} · ${event.operation} · ${event.status} · ${event.totalDurationMs} ms',
      );
    }
  }

  void recordError(Object error, StackTrace? stack) {
    if (!recording) return;
    final safe = DiagnosticText.preview(_scrub(error.toString()));
    final frames = stack == null
        ? null
        : StackTrace.fromString(
            DiagnosticText.preview(_scrub(stack.toString()), maxBytes: 8192),
          );
    _append(_errors, safe, 100);
    _talker.logCustom(TalkerLog(safe, title: 'ERROR', stackTrace: frames));
    _updates.add(null);
  }

  void log(String tag, String message) {
    if (!recording) return;
    _talker.logCustom(
      TalkerLog(DiagnosticText.preview(_scrub(message)), title: _scrub(tag)),
    );
    _updates.add(null);
  }

  void clearAll({String? tag}) {
    if (tag == null || tag == 'HTTP') _http.clear();
    if (tag == null || tag == 'LLM') {
      _ai.clear();
      _aiRuns.clear();
    }
    if (tag == null || tag == 'ERROR') _errors.clear();
    if (tag == null) {
      _talker.cleanHistory();
    } else {
      _talker.history.removeWhere(
        (e) => e.title == tag || (tag == 'LLM' && e.title == 'AI_RUN'),
      );
    }
    _updates.add(null);
  }

  String buildDiagnosticBundle({
    Map<String, Object?> environment = const {},
    List<Map<String, Object?>> tables = const [],
    Map<String, Object?> scheduler = const {},
  }) {
    final data = {
      'environment': environment,
      'tables': tables,
      'scheduler': scheduler,
      'http': [for (final t in http) t.toJson(details: false)],
      'aiRuns': [for (final r in aiRuns) r.toJson(details: false)],
      'ai': [for (final t in ai) t.toJson(details: false)],
      'errors': _errors.toList(),
      'events': [
        for (final e in events)
          {
            'time': e.time.toIso8601String(),
            'tag': e.title,
            'message': e.message,
          },
      ],
    };
    // Re-scrub individual JSON string tokens after serialization to preserve escaping.
    final json = const JsonEncoder.withIndent('  ').convert(_scrubFields(data));
    return json.replaceAllMapped(
      RegExp(r'"(?:[^"\\]|\\.)*"'),
      (m) => jsonEncode(
        DiagnosticText.redact(jsonDecode(m[0]!) as String).replaceAll(
          RegExp(r'sk-|Bearer\s+|cdb_auth=', caseSensitive: false),
          DiagnosticText.marker,
        ),
      ),
    );
  }
}
