/// Stage timings collected inside the OCR worker isolate.
///
/// All durations are milliseconds. Values are diagnostics only and are never
/// persisted into the OCR archive.
class OcrRunTiming {
  const OcrRunTiming({
    this.decodeMs = 0,
    this.detPreprocessMs = 0,
    this.detModelMs = 0,
    this.detPostMs = 0,
    this.recPreprocessMs = 0,
    this.recModelMs = 0,
    this.recDecodeMs = 0,
    this.postprocessMs = 0,
    this.modelLoadMs = 0,
    this.totalMs = 0,
    this.bands = 1,
    this.boxes = 0,
    this.lines = 0,
    this.width = 0,
    this.height = 0,
    this.bytes = 0,
    this.provider = 'CPU',
    this.availableProviders = const <String>[],
    this.sessionReused = false,
  });

  final double decodeMs;
  final double detPreprocessMs;
  final double detModelMs;
  final double detPostMs;
  final double recPreprocessMs;
  final double recModelMs;
  final double recDecodeMs;
  final double postprocessMs;
  final double modelLoadMs;
  final double totalMs;
  final int bands;
  final int boxes;
  final int lines;
  final int width;
  final int height;
  final int bytes;
  final String provider;
  final List<String> availableProviders;
  final bool sessionReused;

  double get detectionMs => detPreprocessMs + detModelMs + detPostMs;
  double get recognitionMs => recPreprocessMs + recModelMs + recDecodeMs;

  Map<String, Object?> toJson() => <String, Object?>{
    'decodeMs': decodeMs,
    'detPreprocessMs': detPreprocessMs,
    'detModelMs': detModelMs,
    'detPostMs': detPostMs,
    'recPreprocessMs': recPreprocessMs,
    'recModelMs': recModelMs,
    'recDecodeMs': recDecodeMs,
    'postprocessMs': postprocessMs,
    'modelLoadMs': modelLoadMs,
    'totalMs': totalMs,
    'bands': bands,
    'boxes': boxes,
    'lines': lines,
    'width': width,
    'height': height,
    'bytes': bytes,
    'provider': provider,
    'availableProviders': availableProviders,
    'sessionReused': sessionReused,
  };
}

/// Runtime capabilities reported by ONNX Runtime on this device.
class OcrRuntimeInfo {
  const OcrRuntimeInfo({
    required this.ortVersion,
    required this.availableProviders,
    this.error,
  });

  final String ortVersion;
  final List<String> availableProviders;
  final String? error;

  Map<String, Object?> toJson() => <String, Object?>{
    'ortVersion': ortVersion,
    'availableProviders': availableProviders,
    'error': ?error,
  };
}
