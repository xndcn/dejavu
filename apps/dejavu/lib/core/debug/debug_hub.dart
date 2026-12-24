import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:ai_core/ai_core.dart';
import 'package:discuz7_adapter/discuz7_adapter.dart';
import 'package:forum_core/forum_core.dart';
import 'package:talker/talker.dart';

import '../build_info.dart';
import 'image_trace.dart';

/// Lightweight ambient location snapshot captured whenever the user navigates
/// or scrolls between threads/floors, automatically attached to errors.
final class DiagnosticViewContext {
  const DiagnosticViewContext({
    this.route = '/',
    this.threadId,
    this.page,
    this.totalPages,
    this.postId,
    this.floor,
    this.boardId,
  });

  final String route;
  final String? threadId;
  final int? page;
  final int? totalPages;
  final String? postId;
  final int? floor;
  final String? boardId;

  DiagnosticViewContext copyWith({
    String? route,
    String? threadId,
    bool clearThread = false,
    int? page,
    int? totalPages,
    String? postId,
    int? floor,
    String? boardId,
  }) {
    if (clearThread) {
      return DiagnosticViewContext(
        route: route ?? this.route,
        boardId: boardId ?? this.boardId,
      );
    }
    return DiagnosticViewContext(
      route: route ?? this.route,
      threadId: threadId ?? this.threadId,
      page: page ?? this.page,
      totalPages: totalPages ?? this.totalPages,
      postId: postId ?? this.postId,
      floor: floor ?? this.floor,
      boardId: boardId ?? this.boardId,
    );
  }

  String get summaryLabel {
    final buf = StringBuffer(route);
    if (threadId != null && threadId!.isNotEmpty) {
      buf.write(' · tid=$threadId');
      if (page != null) {
        buf.write(totalPages != null ? ' · P$page/$totalPages' : ' · P$page');
      }
      if (floor != null) {
        buf.write(' · #$floor');
      }
      if (postId != null && postId!.isNotEmpty) {
        buf.write(' (pid=$postId)');
      }
    }
    return buf.toString();
  }

  Map<String, Object?> toJson() => <String, Object?>{
    'route': route,
    if (threadId != null) 'threadId': threadId,
    if (page != null) 'page': page,
    if (totalPages != null) 'totalPages': totalPages,
    if (postId != null) 'postId': postId,
    if (floor != null) 'floor': floor,
    if (boardId != null) 'boardId': boardId,
  };
}

/// Structured, scrubbed error record stored in memory and persisted into
/// `crash_ring.jsonl` so crashes survive restarts and remain symbolizable.
final class DiagnosticErrorRecord {
  const DiagnosticErrorRecord({
    required this.id,
    required this.timestamp,
    required this.source,
    required this.summary,
    required this.buildId,
    required this.symbolTag,
    this.stackTrace,
    this.route,
    this.threadId,
    this.page,
    this.postId,
    this.floor,
    this.fromPreviousSession = false,
  });

  final String id;
  final DateTime timestamp;
  final String source;
  final String summary;
  final String buildId;
  final String symbolTag;
  final String? stackTrace;
  final String? route;
  final String? threadId;
  final int? page;
  final String? postId;
  final int? floor;
  final bool fromPreviousSession;

  String get shortLocation {
    if (threadId != null && threadId!.isNotEmpty) {
      final parts = <String>[
        '#$threadId',
        if (page != null) 'P$page',
        if (floor != null) '#$floor楼',
      ];
      return parts.join(' · ');
    }
    return route ?? '/';
  }

  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'time': timestamp.toUtc().toIso8601String(),
    'source': source,
    'summary': summary,
    'buildId': buildId,
    'symbolTag': symbolTag,
    if (stackTrace != null && stackTrace!.isNotEmpty) 'stackTrace': stackTrace,
    if (route != null) 'route': route,
    if (threadId != null) 'threadId': threadId,
    if (page != null) 'page': page,
    if (postId != null) 'postId': postId,
    if (floor != null) 'floor': floor,
  };

  static DiagnosticErrorRecord? tryFromJson(
    Map<String, Object?> map, {
    bool fromPreviousSession = false,
  }) {
    final summary = map['summary'];
    final timeRaw = map['time'];
    if (summary is! String || timeRaw is! String) return null;
    final parsedTime = DateTime.tryParse(timeRaw);
    if (parsedTime == null) return null;
    return DiagnosticErrorRecord(
      id: (map['id'] as String?) ?? '${parsedTime.microsecondsSinceEpoch}',
      timestamp: parsedTime.toUtc(),
      source: (map['source'] as String?) ?? 'unknown',
      summary: summary,
      buildId: (map['buildId'] as String?) ?? AppBuildInfo.compactLabel(),
      symbolTag: (map['symbolTag'] as String?) ?? AppBuildInfo.symbolTag,
      stackTrace: map['stackTrace'] as String?,
      route: map['route'] as String?,
      threadId: map['threadId'] as String?,
      page: (map['page'] as num?)?.toInt(),
      postId: map['postId'] as String?,
      floor: (map['floor'] as num?)?.toInt(),
      fromPreviousSession: fromPreviousSession,
    );
  }
}

class DebugHub
    implements DiscuzNetworkObserver, AiRunTraceObserver, DiagnosticRecording {
  DebugHub({File? crashRingFile}) : _crashRingFile = crashRingFile;

  static const int maxPersistedCrashes = 20;
  static const int _maxPersistedRecordBytes = 16384;

  final File? _crashRingFile;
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
  final images = ImageTraceLog();
  final _ai = ListQueue<LlmTraceEvent>(100);
  final _aiRuns = ListQueue<AiRunTrace>(30);
  final _errors = ListQueue<DiagnosticErrorRecord>(100);
  final _previousSessionCrashes = <DiagnosticErrorRecord>[];
  bool _previousSessionBannerDismissed = false;
  DiagnosticViewContext _activeContext = const DiagnosticViewContext();
  int _errorSeq = 0;
  final _updates = StreamController<void>.broadcast();
  Stream<void> get changes => _updates.stream;
  Iterable<DiscuzHttpTrace> get http => _http.toList().reversed;
  Iterable<LlmTraceEvent> get ai => _ai.toList().reversed;
  Iterable<AiRunTrace> get aiRuns => _aiRuns.toList().reversed;
  Iterable<DiagnosticErrorRecord> get errorRecords => _errors.toList().reversed;
  Iterable<TalkerData> get events => _talker.history.reversed;
  DiagnosticViewContext get activeContext => _activeContext;

  /// Most recent crash persisted from a prior session, until dismissed or cleared.
  DiagnosticErrorRecord? get pendingPreviousSessionCrash =>
      _previousSessionBannerDismissed || _previousSessionCrashes.isEmpty
      ? null
      : _previousSessionCrashes.last;

  bool _recording = true;
  @override
  bool get recording => _recording;
  set recording(bool value) {
    _recording = value;
    images.recording = value;
    _updates.add(null);
  }

  /// Updates the ambient route/thread/floor context attached to future errors.
  void updateActiveContext(DiagnosticViewContext next) {
    _activeContext = next;
  }

  /// Loads persisted crash records from `crash_ring.jsonl` (prior sessions).
  Future<void> loadPersistedCrashes() async {
    final file = _crashRingFile;
    if (file == null) return;
    try {
      if (!await file.exists()) return;
      final lines = await file.readAsLines();
      final loaded = <DiagnosticErrorRecord>[];
      for (final raw in lines) {
        final line = raw.trim();
        if (line.isEmpty) continue;
        try {
          final decoded = jsonDecode(line);
          if (decoded is Map<String, Object?>) {
            final rec = DiagnosticErrorRecord.tryFromJson(
              decoded,
              fromPreviousSession: true,
            );
            if (rec != null) loaded.add(rec);
          }
        } catch (_) {
          // Skip corrupted lines without breaking startup.
        }
      }
      if (loaded.isEmpty) return;
      final bounded = loaded.length > maxPersistedCrashes
          ? loaded.sublist(loaded.length - maxPersistedCrashes)
          : loaded;
      _previousSessionCrashes
        ..clear()
        ..addAll(bounded);
      _previousSessionBannerDismissed = false;
      for (final rec in bounded) {
        _append(_errors, rec, 100);
      }
      _updates.add(null);
    } catch (_) {
      // Startup must never fail due to diagnostic ring I/O.
    }
  }

  /// Dismisses the cold-start recovery banner and marks prior-session crashes
  /// acknowledged so the banner does not reappear on subsequent launches.
  Future<void> acknowledgePreviousSessionCrashes() async {
    _previousSessionBannerDismissed = true;
    _previousSessionCrashes.clear();
    final file = _crashRingFile;
    if (file != null) {
      try {
        if (await file.exists()) {
          await file.writeAsString('', flush: true);
        }
      } catch (_) {}
    }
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

  DiagnosticErrorRecord? recordError(
    Object error,
    StackTrace? stack, {
    String source = 'runtime',
    String? route,
    String? threadId,
    int? page,
    String? postId,
    int? floor,
    bool persist = true,
  }) {
    if (!recording) return null;
    final safe = DiagnosticText.preview(
      _scrub(error.toString()),
      maxBytes: 2048,
    );
    final safeStack = stack == null
        ? null
        : DiagnosticText.preview(_scrub(stack.toString()), maxBytes: 8192);
    final frames = safeStack == null ? null : StackTrace.fromString(safeStack);
    final ctx = _activeContext;
    final now = DateTime.now().toUtc();
    final record = DiagnosticErrorRecord(
      id: '${now.microsecondsSinceEpoch}-${++_errorSeq}',
      timestamp: now,
      source: _scrub(source),
      summary: safe,
      buildId: AppBuildInfo.compactLabel(),
      symbolTag: AppBuildInfo.symbolTag,
      stackTrace: safeStack,
      route: route ?? ctx.route,
      threadId: threadId ?? ctx.threadId,
      page: page ?? ctx.page,
      postId: postId ?? ctx.postId,
      floor: floor ?? ctx.floor,
    );
    _append(_errors, record, 100);
    _talker.logCustom(TalkerLog(safe, title: 'ERROR', stackTrace: frames));
    if (persist) {
      _persistErrorToRing(record);
    }
    _updates.add(null);
    return record;
  }

  void _persistErrorToRing(DiagnosticErrorRecord record) {
    final file = _crashRingFile;
    if (file == null) return;
    try {
      final parent = file.parent;
      if (!parent.existsSync()) {
        parent.createSync(recursive: true);
      }
      final encoded = _scrubJsonLine(record.toJson());
      final line = utf8.encode(encoded).length > _maxPersistedRecordBytes
          ? _scrubJsonLine(
              DiagnosticErrorRecord(
                id: record.id,
                timestamp: record.timestamp,
                source: record.source,
                summary: DiagnosticText.preview(record.summary, maxBytes: 1024),
                buildId: record.buildId,
                symbolTag: record.symbolTag,
                stackTrace: record.stackTrace == null
                    ? null
                    : DiagnosticText.preview(
                        record.stackTrace!,
                        maxBytes: 4096,
                      ),
                route: record.route,
                threadId: record.threadId,
                page: record.page,
                postId: record.postId,
                floor: record.floor,
              ).toJson(),
            )
          : encoded;
      final existing = file.existsSync()
          ? file.readAsLinesSync().where((l) => l.trim().isNotEmpty).toList()
          : <String>[];
      existing.add(line);
      final bounded = existing.length > maxPersistedCrashes
          ? existing.sublist(existing.length - maxPersistedCrashes)
          : existing;
      file.writeAsStringSync('${bounded.join('\n')}\n', flush: true);
    } catch (_) {
      // Persistence failure must never cascade into another crash.
    }
  }

  String _scrubJsonLine(Map<String, Object?> data) {
    final json = jsonEncode(_scrubFields(data));
    return _rescrubJsonStrings(json);
  }

  String _rescrubJsonStrings(String json) {
    return json.replaceAllMapped(
      RegExp(r'"(?:[^"\\]|\\.)*"'),
      (m) => jsonEncode(
        DiagnosticText.redact(
          jsonDecode(m[0]!) as String,
          secret: _knownSecret,
        ).replaceAll(
          RegExp(r'sk-|Bearer\s+|cdb_auth=', caseSensitive: false),
          DiagnosticText.marker,
        ),
      ),
    );
  }

  void log(String tag, String message) {
    if (!recording) return;
    _talker.logCustom(
      TalkerLog(DiagnosticText.preview(_scrub(message)), title: _scrub(tag)),
    );
    _updates.add(null);
  }

  void clearAll({String? tag}) {
    if (tag == null || tag == 'HTTP') {
      _http.clear();
      images.clear();
    }
    if (tag == null || tag == 'LLM') {
      _ai.clear();
      _aiRuns.clear();
    }
    if (tag == null || tag == 'ERROR') {
      _errors.clear();
      _previousSessionCrashes.clear();
      _previousSessionBannerDismissed = true;
      final file = _crashRingFile;
      if (file != null) {
        try {
          if (file.existsSync()) file.writeAsStringSync('', flush: true);
        } catch (_) {}
      }
    }
    if (tag == null) {
      _talker.cleanHistory();
    } else {
      _talker.history.removeWhere(
        (e) => e.title == tag || (tag == 'LLM' && e.title == 'AI_RUN'),
      );
    }
    _updates.add(null);
  }

  /// Escapes nested triple backticks so pasting into Markdown/BBCode never breaks formatting.
  static String escapeCodeFences(String text) =>
      text.replaceAll('```', r'\`\`\`');

  /// Builds a concise, scrubbed text feedback card suitable for pasting into
  /// forum replies, IM chats, or issue trackers.
  String buildCompactFeedbackText({
    required String symptom,
    String note = '',
    String? themeLabel,
    double? bodyFontSize,
    String? viewportSummary,
    double? textScale,
    DiagnosticViewContext? viewContext,
    DiagnosticErrorRecord? primaryError,
    String? irSummaryLine,
  }) {
    final err = primaryError ?? errorRecords.firstOrNull;
    final ctx =
        viewContext ??
        ((_activeContext.threadId == null && err?.threadId != null)
            ? DiagnosticViewContext(
                route: err!.route ?? _activeContext.route,
                threadId: err.threadId,
                page: err.page,
                postId: err.postId,
                floor: err.floor,
              )
            : _activeContext);
    final buf = StringBuffer()
      ..writeln('[Dejavu 反馈 · ${_scrub(symptom)}]')
      ..writeln(
        '版本: ${AppBuildInfo.compactLabel()} (${AppBuildInfo.symbolTag})',
      );
    final uiParts = <String>[
      if (themeLabel != null && themeLabel.isNotEmpty) themeLabel,
      if (bodyFontSize != null) '${bodyFontSize.toStringAsFixed(1)}px',
      if (viewportSummary != null && viewportSummary.isNotEmpty)
        viewportSummary,
      if (textScale != null) 'scale ${textScale.toStringAsFixed(2)}x',
    ];
    if (uiParts.isNotEmpty) {
      buf.writeln('界面: ${uiParts.join(' · ')}');
    }
    buf.writeln('现场: ${_scrub(ctx.summaryLabel)}');
    if (symptom == '图片/视频异常') {
      final rows = images.recent
          .where(
            (t) =>
                ctx.threadId == null || t.threadId?.toString() == ctx.threadId,
          )
          .toList();
      if (rows.isNotEmpty) {
        final issues = rows.where((t) => t.abnormal || t.slow);
        buf.writeln('配图 ${rows.length} 次 · 异常或慢请求 ${issues.length}');
        for (final t in (issues.isEmpty ? rows : issues).take(3)) {
          buf.writeln(t.summary);
        }
      }
    }
    final cleanNote = _scrub(note.trim());
    if (cleanNote.isNotEmpty) {
      buf.writeln('说明: $cleanNote');
    }
    if (irSummaryLine != null && irSummaryLine.isNotEmpty) {
      buf.writeln('IR骨架: ${_scrub(irSummaryLine)}');
    }
    if (err != null) {
      buf.writeln('最近异常 (${err.source} · ${err.timestamp.toIso8601String()}):');
      buf.writeln('  ${_scrub(err.summary)}');
      if (err.stackTrace != null && err.stackTrace!.isNotEmpty) {
        final topFrames = err.stackTrace!
            .split('\n')
            .where((l) => l.trim().isNotEmpty)
            .take(10)
            .map((l) => '  ${_scrub(l)}');
        for (final frame in topFrames) {
          buf.writeln(frame);
        }
      }
    } else {
      buf.writeln('最近异常: 无');
    }
    return escapeCodeFences(_scrub(buf.toString().trimRight()));
  }

  String buildDiagnosticBundle({
    Map<String, Object?> environment = const {},
    List<Map<String, Object?>> tables = const [],
    Map<String, Object?> scheduler = const {},
    Map<String, Object?>? feedback,
    Map<String, Object?>? irSkeleton,
    Map<String, Object?>? ocr,
    Map<String, Object?>? semantic,
  }) {
    final data = <String, Object?>{
      'build': AppBuildInfo.toJson(),
      'activeContext': _activeContext.toJson(),
      'feedback': ?feedback,
      'irSkeleton': ?irSkeleton,
      'ocr': ?ocr,
      'semantic': ?semantic,
      'environment': environment,
      'tables': tables,
      'scheduler': scheduler,
      'http': [for (final t in http) t.toJson(details: false)],
      'images': [for (final t in images.recent) t.toJson()],
      'aiRuns': [for (final r in aiRuns) r.toJson(details: false)],
      'ai': [for (final t in ai) t.toJson(details: false)],
      'errors': [for (final e in _errors) e.toJson()],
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
    return _rescrubJsonStrings(json);
  }
}
