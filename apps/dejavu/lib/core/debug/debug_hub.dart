import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:ai_core/ai_core.dart';
import 'package:discuz7_adapter/discuz7_adapter.dart';
import 'package:forum_core/forum_core.dart';
import 'package:talker/talker.dart';

class DebugHub
    implements DiscuzNetworkObserver, LlmTraceObserver, DiagnosticRecording {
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
  final _ai = ListQueue<LlmTraceEvent>(30);
  final _errors = ListQueue<String>(100);
  final _updates = StreamController<void>.broadcast();
  Stream<void> get changes => _updates.stream;
  Iterable<DiscuzHttpTrace> get http => _http.toList().reversed;
  Iterable<LlmTraceEvent> get ai => _ai.toList().reversed;
  Iterable<TalkerData> get events => _talker.history.reversed;
  bool _recording = true;
  @override
  bool get recording => _recording;
  set recording(bool value) {
    _recording = value;
    _updates.add(null);
  }

  static void _append<T>(Queue<T> queue, T value, int cap) {
    if (queue.length >= cap) queue.removeFirst();
    queue.addLast(value);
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
      _append(_ai, event, 30);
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
    if (tag == null || tag == 'LLM') _ai.clear();
    if (tag == null || tag == 'ERROR') _errors.clear();
    if (tag == null) {
      _talker.cleanHistory();
    } else {
      _talker.history.removeWhere((e) => e.title == tag);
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
