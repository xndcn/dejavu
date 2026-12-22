import 'dart:collection';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:onnxruntime_v2/onnxruntime_v2.dart';

import 'timing.dart';

export 'timing.dart';

/// One completed or failed OCR run. Never stores image pixels or OCR text.
class OcrRunReport {
  const OcrRunReport({
    required this.timestamp,
    required this.source,
    required this.model,
    required this.wallMs,
    required this.timing,
    this.cached = false,
    this.error,
  });

  final DateTime timestamp;
  final String source;
  final String model;
  final int wallMs;
  final OcrRunTiming timing;
  final bool cached;
  final String? error;

  String get provider => timing.provider;
  bool get failed => error != null;

  /// Wall-clock time spent outside the worker's measured stages, such as
  /// reading the image, hashing it, waiting in the queue and archive lookups.
  double get unattributedMs {
    final value = wallMs - timing.totalMs;
    return value < 0 ? 0 : value;
  }

  Map<String, Object?> toJson() => <String, Object?>{
    'time': timestamp.toUtc().toIso8601String(),
    'source': source,
    'model': model,
    'wallMs': wallMs,
    'unattributedMs': unattributedMs,
    'cached': cached,
    'error': ?error,
    'timing': timing.toJson(),
  };
}

/// Bounded in-memory OCR diagnostics ring shared by the debug workbench and
/// the exported diagnostic bundle.
class OcrDiagnosticsLog extends ChangeNotifier {
  static const int maxReports = 30;
  final _reports = ListQueue<OcrRunReport>();
  int runs = 0;
  int cacheHits = 0;
  int errors = 0;

  Iterable<OcrRunReport> get reports => _reports.toList().reversed;
  OcrRunReport? get latest => _reports.lastOrNull;

  void record(OcrRunReport report) {
    runs++;
    if (report.failed) errors++;
    if (_reports.length >= maxReports) _reports.removeFirst();
    _reports.addLast(report);
    notifyListeners();
  }

  void recordCacheHit() {
    cacheHits++;
    notifyListeners();
  }

  void clear() {
    _reports.clear();
    runs = 0;
    cacheHits = 0;
    errors = 0;
    notifyListeners();
  }

  Map<String, Object?> toJson() => <String, Object?>{
    'runs': runs,
    'cacheHits': cacheHits,
    'errors': errors,
    'reports': [for (final report in reports) report.toJson()],
  };
}

/// Inspects ONNX Runtime capabilities in a short-lived isolate so the debug UI
/// never initializes native inference state on the UI isolate.
Future<OcrRuntimeInfo> inspectOcrRuntime() => Isolate.run(() {
  try {
    final providers = OrtEnv.instance
        .availableProviders()
        .map((provider) => provider.value)
        .toList();
    return OcrRuntimeInfo(
      ortVersion: OrtEnv.version,
      availableProviders: providers,
    );
  } catch (error) {
    return OcrRuntimeInfo(
      ortVersion: '',
      availableProviders: const <String>[],
      error: error.toString(),
    );
  }
});
