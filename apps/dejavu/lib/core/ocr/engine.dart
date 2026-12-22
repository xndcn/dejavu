import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Rect;

import 'package:ai_core/ai_core.dart';
import 'package:avif_native/avif_native.dart';
import 'package:image/image.dart' as im;
import 'package:onnxruntime_v2/onnxruntime_v2.dart';
import 'package:yaml/yaml.dart';

import 'decode.dart';
import 'document.dart';
import 'models.dart';
import 'ort.dart';
import 'timing.dart';

export 'decode.dart';

typedef OcrRunner =
    Future<OcrDocument> Function(
      Directory directory,
      OcrModel model,
      Uint8List bytes,
      bool avif,
      void Function(double) progress,
      LlmCancelToken token,
    );

/// Tunables shared by the OCR engine and diagnostics UI.
class OcrEngineConfig {
  const OcrEngineConfig({
    this.intraOpThreads = 3,
    this.detectionMaxSide = 1600,
    this.detectionMaxPixels = 1500000,
    this.recognitionMinWidth = 320,
    this.maxTextRegions = 1500,
    this.maxImagePixels = 32000000,
    this.maxImageBytes = 48 * 1024 * 1024,
    this.tallImageRatio = 2,
    this.tallImageMinHeight = 2400,
    this.tallBandHeight = 1600,
    this.tallBandOverlap = 112,
  });

  static const defaults = OcrEngineConfig();

  final int intraOpThreads;
  final int detectionMaxSide;
  final int detectionMaxPixels;
  final int recognitionMinWidth;
  final int maxTextRegions;
  final int maxImagePixels;
  final int maxImageBytes;
  final int tallImageRatio;
  final int tallImageMinHeight;
  final int tallBandHeight;
  final int tallBandOverlap;

  OcrEngineConfig copyWith({int? intraOpThreads}) => OcrEngineConfig(
    intraOpThreads: intraOpThreads ?? this.intraOpThreads,
    detectionMaxSide: detectionMaxSide,
    detectionMaxPixels: detectionMaxPixels,
    recognitionMinWidth: recognitionMinWidth,
    maxTextRegions: maxTextRegions,
    maxImagePixels: maxImagePixels,
    maxImageBytes: maxImageBytes,
    tallImageRatio: tallImageRatio,
    tallImageMinHeight: tallImageMinHeight,
    tallBandHeight: tallBandHeight,
    tallBandOverlap: tallBandOverlap,
  );

  String get signature =>
      't$intraOpThreads|s$detectionMaxSide|p$detectionMaxPixels|'
      'r$recognitionMinWidth|m$maxTextRegions|i$maxImagePixels|'
      'b$maxImageBytes|tr$tallImageRatio|th$tallImageMinHeight|'
      'tb$tallBandHeight|to$tallBandOverlap';

  Map<String, Object?> toJson() => <String, Object?>{
    'intraOpThreads': intraOpThreads,
    'detectionMaxSide': detectionMaxSide,
    'detectionMaxPixels': detectionMaxPixels,
    'recognitionMinWidth': recognitionMinWidth,
    'maxTextRegions': maxTextRegions,
    'maxImagePixels': maxImagePixels,
    'maxImageBytes': maxImageBytes,
    'tallImageRatio': tallImageRatio,
    'tallImageMinHeight': tallImageMinHeight,
    'tallBandHeight': tallBandHeight,
    'tallBandOverlap': tallBandOverlap,
  };

  factory OcrEngineConfig.fromJson(Map<String, Object?> json) {
    int readInt(String key, int fallback) =>
        (json[key] as num?)?.toInt() ?? fallback;
    return OcrEngineConfig(
      intraOpThreads: readInt('intraOpThreads', defaults.intraOpThreads),
      detectionMaxSide: readInt('detectionMaxSide', defaults.detectionMaxSide),
      detectionMaxPixels: readInt(
        'detectionMaxPixels',
        defaults.detectionMaxPixels,
      ),
      recognitionMinWidth: readInt(
        'recognitionMinWidth',
        defaults.recognitionMinWidth,
      ),
      maxTextRegions: readInt('maxTextRegions', defaults.maxTextRegions),
      maxImagePixels: readInt('maxImagePixels', defaults.maxImagePixels),
      maxImageBytes: readInt('maxImageBytes', defaults.maxImageBytes),
      tallImageRatio: readInt('tallImageRatio', defaults.tallImageRatio),
      tallImageMinHeight: readInt(
        'tallImageMinHeight',
        defaults.tallImageMinHeight,
      ),
      tallBandHeight: readInt('tallBandHeight', defaults.tallBandHeight),
      tallBandOverlap: readInt('tallBandOverlap', defaults.tallBandOverlap),
    );
  }
}

/// Runs OCR on a persistent worker isolate. Sessions and the ORT environment
/// are reused across images until the model, configuration or worker changes.
///
/// Encoded images are decoded with the platform codec on this isolate because
/// Flutter's image decoder registry is only reachable from the root isolate.
/// The RGBA pixels then travel to the worker via [TransferableTypedData]. If
/// the platform codec rejects the input, the worker falls back to the
/// pure-Dart decoder.
Future<OcrDocument> runOcr(
  Directory directory,
  OcrModel model,
  Uint8List bytes,
  bool avif,
  void Function(double) progress,
  LlmCancelToken token, {
  OcrEngineConfig config = OcrEngineConfig.defaults,
}) async {
  token.check();
  PlatformPixels? pixels;
  var platformDecodeMs = 0.0;
  if (!avif) {
    final watch = Stopwatch()..start();
    pixels = await decodePlatformPixels(bytes);
    platformDecodeMs = watch.elapsedMicroseconds / 1000;
    token.check();
  }
  return _ocrWorker.recognize(
    directory: directory,
    model: model,
    bytes: bytes,
    pixels: pixels,
    platformDecodeMs: platformDecodeMs,
    avif: avif,
    progress: progress,
    token: token,
    config: config,
  );
}

/// Releases the persistent worker and its native sessions. Safe to call more
/// than once; a later [runOcr] starts a fresh worker.
Future<void> shutdownOcrWorker() => _ocrWorker.shutdown();

/// Loads the model sessions and runs one tiny inference while the app is idle
/// so the first real recognition does not pay session creation and ORT memory
/// planning. Best effort: errors are ignored by callers.
Future<void> warmUpOcr(
  Directory directory,
  OcrModel model, {
  OcrEngineConfig config = OcrEngineConfig.defaults,
}) => _ocrWorker.warmUp(directory: directory, model: model, config: config);

final _ocrWorker = _OcrWorkerClient();

class _OcrJob {
  _OcrJob({
    required this.id,
    required this.directory,
    required this.model,
    required this.bytes,
    required this.pixels,
    required this.platformDecodeMs,
    required this.avif,
    required this.progress,
    required this.token,
    required this.config,
  });
  final int id;
  final Directory directory;
  final OcrModel model;
  final Uint8List bytes;
  final PlatformPixels? pixels;
  final double platformDecodeMs;
  final bool avif;
  final void Function(double) progress;
  final LlmCancelToken token;
  final OcrEngineConfig config;
  final completer = Completer<OcrDocument>();
  void Function()? detach;
  bool cancelled = false;
}

class _OcrWorkerClient {
  int _nextId = 1;
  Isolate? _isolate;
  ReceivePort? _events;
  ReceivePort? _errors;
  SendPort? _commands;
  Completer<void>? _ready;
  Future<void>? _starting;
  final _queue = ListQueue<_OcrJob>();
  _OcrJob? _current;
  bool _pumping = false;
  int? _warmId;
  Completer<void>? _warm;

  Future<OcrDocument> recognize({
    required Directory directory,
    required OcrModel model,
    required Uint8List bytes,
    required PlatformPixels? pixels,
    required double platformDecodeMs,
    required bool avif,
    required void Function(double) progress,
    required LlmCancelToken token,
    required OcrEngineConfig config,
  }) {
    token.check();
    final job = _OcrJob(
      id: _nextId++,
      directory: directory,
      model: model,
      bytes: bytes,
      pixels: pixels,
      platformDecodeMs: platformDecodeMs,
      avif: avif,
      progress: progress,
      token: token,
      config: config,
    );
    job.detach = token.addListener(() {
      job.cancelled = true;
      if (identical(_current, job)) {
        _commands?.send({'type': 'cancel', 'id': job.id});
      }
    });
    _queue.addLast(job);
    unawaited(_pump());
    return job.completer.future;
  }

  Future<void> warmUp({
    required Directory directory,
    required OcrModel model,
    required OcrEngineConfig config,
  }) {
    final pending = _warm;
    if (pending != null) return pending.future;
    final completer = _warm = Completer<void>();
    final id = _warmId = _nextId++;
    unawaited(() async {
      try {
        await _ensureStarted();
        _commands!.send(<String, Object?>{
          'type': 'prewarm',
          'id': id,
          'directory': directory.path,
          'model': model.name,
          'config': config.toJson(),
        });
      } catch (error) {
        if (!completer.isCompleted) completer.completeError(error);
      }
    }());
    return completer.future.whenComplete(() {
      if (identical(_warm, completer)) {
        _warm = null;
        _warmId = null;
      }
    });
  }

  Future<void> _ensureStarted() {
    if (_commands != null) return Future<void>.value();
    return _starting ??= _start().whenComplete(() => _starting = null);
  }

  Future<void> _start() async {
    final events = ReceivePort();
    final errors = ReceivePort();
    _events = events;
    _errors = errors;
    final ready = _ready = Completer<void>();
    events.listen(_onEvent);
    errors.listen((dynamic event) {
      final job = _current;
      if (job != null && !job.completer.isCompleted) {
        job.completer.completeError(StateError('OCR 工作线程异常：$event'));
      }
      _resetWorker();
    });
    try {
      _isolate = await Isolate.spawn(
        _ocrWorkerMain,
        events.sendPort,
        onError: errors.sendPort,
        onExit: events.sendPort,
        debugName: 'dejavu-ocr-worker',
      );
      await ready.future.timeout(const Duration(seconds: 15));
    } catch (error) {
      _resetWorker(error: error);
      rethrow;
    }
  }

  void _onEvent(dynamic event) {
    if (event == null) {
      _resetWorker();
      return;
    }
    if (event is! Map) return;
    switch (event['type']) {
      case 'ready':
        _commands = event['port'] as SendPort;
        final ready = _ready;
        if (ready != null && !ready.isCompleted) ready.complete();
      case 'progress':
        final job = _current;
        if (job != null && job.id == event['id']) {
          final value = event['value'];
          if (value is num) job.progress(value.toDouble());
        }
      case 'result':
        final job = _current;
        if (job != null && job.id == event['id']) {
          final doc = event['doc'];
          if (doc is OcrDocument) {
            if (!job.completer.isCompleted) job.completer.complete(doc);
          } else if (!job.completer.isCompleted) {
            job.completer.completeError(
              const FormatException('OCR 工作线程返回无效结果'),
            );
          }
        }
      case 'error':
        final job = _current;
        if (job != null && job.id == event['id']) {
          final message = event['message'] as String? ?? 'OCR 失败';
          final error = switch (event['kind']) {
            'cancel' => const LlmCancelledException() as Object,
            'format' => FormatException(message),
            _ => Exception(message),
          };
          if (!job.completer.isCompleted) job.completer.completeError(error);
        }
      case 'warm':
        final warm = _warm;
        if (warm != null && event['id'] == _warmId && !warm.isCompleted) {
          if (event['ok'] == true) {
            warm.complete();
          } else {
            warm.completeError(
              Exception(event['message'] as String? ?? 'OCR 预热失败'),
            );
          }
        }
      case 'closed':
        _resetWorker();
    }
  }

  void _resetWorker({Object? error}) {
    final job = _current;
    if (job != null && !job.completer.isCompleted) {
      job.completer.completeError(error ?? StateError('OCR 工作线程已退出'));
    }
    final ready = _ready;
    if (ready != null && !ready.isCompleted) {
      ready.completeError(error ?? StateError('OCR 工作线程已退出'));
    }
    final warm = _warm;
    if (warm != null && !warm.isCompleted) {
      warm.completeError(error ?? StateError('OCR 工作线程已退出'));
    }
    final isolate = _isolate;
    _isolate = null;
    _commands = null;
    _ready = null;
    final events = _events;
    _events = null;
    final errors = _errors;
    _errors = null;
    events?.close();
    errors?.close();
    isolate?.kill(priority: Isolate.immediate);
  }

  Future<void> _pump() async {
    if (_pumping) return;
    _pumping = true;
    try {
      while (_queue.isNotEmpty) {
        final job = _queue.removeFirst();
        if (job.cancelled || job.token.isCancelled) {
          job.detach?.call();
          if (!job.completer.isCompleted) {
            job.completer.completeError(const LlmCancelledException());
          }
          continue;
        }
        try {
          await _ensureStarted();
        } catch (error) {
          job.detach?.call();
          if (!job.completer.isCompleted) {
            job.completer.completeError(error);
          }
          continue;
        }
        if (job.cancelled || job.token.isCancelled) {
          job.detach?.call();
          if (!job.completer.isCompleted) {
            job.completer.completeError(const LlmCancelledException());
          }
          continue;
        }
        _current = job;
        final message = <String, Object?>{
          'type': 'run',
          'id': job.id,
          'directory': job.directory.path,
          'model': job.model.name,
          'avif': job.avif,
          'platformDecodeMs': job.platformDecodeMs,
          'config': job.config.toJson(),
        };
        final pixels = job.pixels;
        if (pixels != null) {
          message['rgba'] = TransferableTypedData.fromList([pixels.rgba]);
          message['width'] = pixels.width;
          message['height'] = pixels.height;
        } else {
          message['bytes'] = TransferableTypedData.fromList([job.bytes]);
        }
        _commands!.send(message);
        try {
          await job.completer.future;
        } catch (_) {
          // The caller receives the same error through the returned future.
        }
        if (identical(_current, job)) _current = null;
        job.detach?.call();
      }
    } finally {
      _pumping = false;
    }
  }

  Future<void> shutdown() async {
    final current = _current;
    if (current != null) {
      current.detach?.call();
      if (!current.completer.isCompleted) {
        current.completer.completeError(const LlmCancelledException());
      }
    }
    while (_queue.isNotEmpty) {
      final job = _queue.removeFirst();
      job.detach?.call();
      if (!job.completer.isCompleted) {
        job.completer.completeError(const LlmCancelledException());
      }
    }
    _commands?.send({'type': 'shutdown'});
    _resetWorker();
  }
}

Future<void> _ocrWorkerMain(SendPort events) async {
  final commands = ReceivePort();
  events.send({'type': 'ready', 'port': commands.sendPort});
  final state = _OcrWorkerState(events);
  var currentId = -1;
  var cancelled = false;
  var tail = Future<void>.value();
  commands.listen((dynamic message) {
    if (message is! Map) return;
    switch (message['type']) {
      case 'cancel':
        if (message['id'] == currentId) cancelled = true;
      case 'shutdown':
        tail = tail.then((_) async {
          await state.close();
          commands.close();
          events.send({'type': 'closed'});
        });
      case 'prewarm':
        final warmId = message['id'] as int;
        tail = tail.then((_) async {
          try {
            await state.warmUp(
              directory: message['directory'] as String,
              modelName: message['model'] as String,
              config: OcrEngineConfig.fromJson(
                (message['config'] as Map).cast<String, Object?>(),
              ),
            );
            events.send({'type': 'warm', 'id': warmId, 'ok': true});
          } catch (error) {
            events.send({
              'type': 'warm',
              'id': warmId,
              'ok': false,
              'message': error.toString(),
            });
          }
        });
      case 'run':
        final id = message['id'] as int;
        tail = tail.then((_) async {
          currentId = id;
          cancelled = false;
          try {
            final doc = await state.run(
              id: id,
              directory: message['directory'] as String,
              modelName: message['model'] as String,
              bytes: switch (message['bytes']) {
                final TransferableTypedData data =>
                  data.materialize().asUint8List(),
                _ => Uint8List(0),
              },
              rgba: switch (message['rgba']) {
                final TransferableTypedData data =>
                  data.materialize().asUint8List(),
                _ => null,
              },
              rgbaWidth: message['width'] as int?,
              rgbaHeight: message['height'] as int?,
              platformDecodeMs:
                  (message['platformDecodeMs'] as num?)?.toDouble() ?? 0,
              avif: message['avif'] as bool,
              config: OcrEngineConfig.fromJson(
                (message['config'] as Map).cast<String, Object?>(),
              ),
              isCancelled: () => cancelled,
              onProgress: (value) =>
                  events.send({'type': 'progress', 'id': id, 'value': value}),
            );
            if (cancelled) throw const LlmCancelledException();
            events.send({'type': 'result', 'id': id, 'doc': doc});
          } on LlmCancelledException {
            events.send({
              'type': 'error',
              'id': id,
              'kind': 'cancel',
              'message': '已取消',
            });
          } on FormatException catch (error) {
            events.send({
              'type': 'error',
              'id': id,
              'kind': 'format',
              'message': error.message,
            });
          } catch (error) {
            events.send({
              'type': 'error',
              'id': id,
              'kind': 'other',
              'message': error.toString(),
            });
          } finally {
            currentId = -1;
          }
        });
    }
  });
}

class _OpenSessions {
  const _OpenSessions(this.det, this.rec, this.options);
  final OcrSession det;
  final OcrSession rec;
  final OrtSessionOptions options;
}

class _OcrWorkerState {
  _OcrWorkerState(this.events);
  final SendPort events;
  OcrSession? _det;
  OcrSession? _rec;
  OcrTopK? _topK;
  OrtSessionOptions? _options;
  List<String>? _keys;
  String? _modelKey;
  List<String> _availableProviders = const <String>[];
  Uint8List? _detectMarked;
  Int32List? _detectQueue;
  String? _warmedKey;

  Future<void> close() async {
    await _closeModel();
    _detectMarked = null;
    _detectQueue = null;
    OrtEnv.instance.release();
  }

  Future<void> _closeModel() async {
    final rec = _rec;
    final det = _det;
    final topK = _topK;
    final options = _options;
    _rec = null;
    _det = null;
    _topK = null;
    _options = null;
    _keys = null;
    _modelKey = null;
    _warmedKey = null;
    await topK?.close();
    await rec?.close();
    await det?.close();
    options?.release();
  }

  void _disableTopK(OcrTopK failed) {
    if (identical(_topK, failed)) _topK = null;
    unawaited(failed.close());
  }

  String _stamp(File file) {
    final stat = file.statSync();
    return '${stat.size}:${stat.modified.microsecondsSinceEpoch}';
  }

  String _modelKeyFor(Directory dir, OcrModel model, OcrEngineConfig config) {
    final det = _stamp(File('${dir.path}/det.onnx'));
    final rec = _stamp(File('${dir.path}/rec.onnx'));
    final yml = _stamp(File('${dir.path}/rec.yml'));
    return '${dir.path}|${model.name}|${config.signature}|$det|$rec|$yml';
  }

  List<String> _providers() {
    try {
      return OrtEnv.instance
          .availableProviders()
          .map((provider) => provider.value)
          .toList();
    } catch (_) {
      return const <String>[];
    }
  }

  Future<_OpenSessions> _openSessions(
    Directory dir,
    OcrEngineConfig config,
  ) async {
    final options = OrtSessionOptions()
      ..setIntraOpNumThreads(config.intraOpThreads)
      ..setInterOpNumThreads(1);
    OcrSession? det, rec;
    try {
      det = OcrSession(File('${dir.path}/det.onnx'), options);
      rec = OcrSession(File('${dir.path}/rec.onnx'), options);
      return _OpenSessions(det, rec, options);
    } catch (_) {
      await rec?.close();
      await det?.close();
      options.release();
      rethrow;
    }
  }

  Future<({bool reused, double loadMs})> _ensureModel(
    Directory dir,
    OcrModel model,
    OcrEngineConfig config,
    Future<void> Function() checkCancelled,
  ) async {
    final key = _modelKeyFor(dir, model, config);
    if (_modelKey == key && _det != null && _rec != null) {
      return (reused: true, loadMs: 0.0);
    }
    final clock = Stopwatch()..start();
    await _closeModel();
    final configYaml =
        loadYaml(File('${dir.path}/rec.yml').readAsStringSync()) as YamlMap;
    final dictionary =
        (configYaml['PostProcess'] as YamlMap)['character_dict'] as YamlList;
    final keys = ['', ...dictionary.cast<String>(), ' '];
    if (keys.length != (model == OcrModel.tiny ? 6906 : 18710)) {
      throw const FormatException('字典与模型不匹配');
    }
    await checkCancelled();
    _availableProviders = _providers();
    final opened = await _openSessions(dir, config);
    OcrTopK? topK;
    try {
      topK = OcrTopK(opened.options);
    } catch (_) {
      topK = null;
    }
    _det = opened.det;
    _rec = opened.rec;
    _topK = topK;
    _options = opened.options;
    _keys = keys;
    _modelKey = key;
    await checkCancelled();
    return (reused: false, loadMs: clock.elapsedMicroseconds / 1000);
  }

  Future<void> warmUp({
    required String directory,
    required String modelName,
    required OcrEngineConfig config,
  }) async {
    final model = OcrModel.values.firstWhere(
      (value) => value.name == modelName,
      orElse: () => throw FormatException('未知 OCR 模型：$modelName'),
    );
    await _ensureModel(Directory(directory), model, config, () async {});
    if (_warmedKey == _modelKey) return;
    final det = _det!, rec = _rec!;
    det.runPrepared(
      64,
      64,
      (target) => target.fillRange(0, target.length, 0),
      (_) {},
    );
    void fill(Float32List target) => target.fillRange(0, target.length, 0);
    final topK = _topK;
    if (topK != null) {
      try {
        rec.runPreparedArgmax(320, 48, fill, topK, (_, _) {});
      } catch (_) {
        _disableTopK(topK);
        rec.runPrepared(320, 48, fill, (_) {});
      }
    } else {
      rec.runPrepared(320, 48, fill, (_) {});
    }
    _warmedKey = _modelKey;
  }

  Future<OcrDocument> run({
    required int id,
    required String directory,
    required String modelName,
    required Uint8List bytes,
    required Uint8List? rgba,
    required int? rgbaWidth,
    required int? rgbaHeight,
    required double platformDecodeMs,
    required bool avif,
    required OcrEngineConfig config,
    required bool Function() isCancelled,
    required void Function(double) onProgress,
  }) async {
    final clock = Stopwatch()..start();
    Future<void> checkCancelled() async {
      await Future<void>.delayed(Duration.zero);
      if (isCancelled()) throw const LlmCancelledException();
    }

    Future<void> checkpoint(double value) async {
      onProgress(value);
      await checkCancelled();
    }

    final model = OcrModel.values.firstWhere(
      (value) => value.name == modelName,
      orElse: () => throw FormatException('未知 OCR 模型：$modelName'),
    );
    final dir = Directory(directory);
    final decodeStart = clock.elapsedMicroseconds;
    final OcrImage image;
    if (rgba != null && rgbaWidth != null && rgbaHeight != null) {
      image = OcrImage.fromRgba(rgba, rgbaWidth, rgbaHeight);
    } else {
      final decoded = decodePixels(bytes, avif);
      image = OcrImage.fromImage(decoded);
    }
    final decodeMs =
        platformDecodeMs + (clock.elapsedMicroseconds - decodeStart) / 1000;
    await checkpoint(.05);

    final loaded = await _ensureModel(dir, model, config, checkCancelled);
    if (isCancelled()) throw const LlmCancelledException();

    final det = _det!;
    final rec = _rec!;
    final keys = _keys!;
    final boxes = <Rect>[];
    final h = image.height, w = image.width;
    final bands = h > config.tallImageRatio * w && h > config.tallImageMinHeight
        ? (h / config.tallBandHeight).ceil()
        : 1;
    var detPreprocessMs = 0.0;
    var detModelMs = 0.0;
    var detPostMs = 0.0;
    for (var i = 0; i < bands; i++) {
      final y0 = i * h ~/ bands, y1 = (i + 1) * h ~/ bands;
      final top = math.max(0, y0 - config.tallBandOverlap);
      final bottom = math.min(h, y1 + config.tallBandOverlap);
      final partHeight = bottom - top;
      final ratio = math
          .min(
            config.detectionMaxSide / math.max(w, partHeight),
            math.sqrt(config.detectionMaxPixels / (w * partHeight)),
          )
          .clamp(0.0, 1.0);
      int aligned(int n) => math.max(32, (n * ratio / 32).round() * 32);
      final dw = aligned(w), dh = aligned(partHeight);
      final mapSize = dw * dh;
      if (_detectMarked == null || _detectMarked!.length < mapSize) {
        _detectMarked = Uint8List(mapSize);
        _detectQueue = Int32List(mapSize);
      }
      final detStart = clock.elapsedMicroseconds;
      var preprocessThis = 0.0;
      var postMs = 0.0;
      final found = det.runPrepared(
        dw,
        dh,
        (target) {
          final pStart = clock.elapsedMicroseconds;
          prepareOcrInput(
            image,
            dw,
            dh,
            detector: true,
            srcX: 0,
            srcY: top,
            srcWidth: w,
            srcHeight: partHeight,
            target: target,
          );
          preprocessThis = (clock.elapsedMicroseconds - pStart) / 1000;
        },
        (values) {
          final pStart = clock.elapsedMicroseconds;
          final regions = detectRegions(
            values,
            dw,
            dh,
            model == OcrModel.tiny ? 0.40 : 0.45,
            marked: _detectMarked,
            queue: _detectQueue,
          );
          postMs += (clock.elapsedMicroseconds - pStart) / 1000;
          return regions;
        },
      );
      final totalDet = (clock.elapsedMicroseconds - detStart) / 1000;
      detPreprocessMs += preprocessThis;
      detModelMs += math.max(0, totalDet - postMs - preprocessThis);
      detPostMs += postMs;
      for (final box in found) {
        final region = Rect.fromLTRB(
          (box.left * w / dw).floorToDouble(),
          top + (box.top * partHeight / dh).floorToDouble(),
          (box.right * w / dw).ceilToDouble(),
          top + (box.bottom * partHeight / dh).ceilToDouble(),
        );
        if (region.center.dy >= y0 &&
            region.center.dy < y1 &&
            region.width >= 4 &&
            region.height >= 4) {
          boxes.add(region);
        }
      }
      await checkpoint(.08 + .29 * (i + 1) / bands);
    }
    if (boxes.length > config.maxTextRegions) {
      throw const FormatException('文字区域过多');
    }
    final orderStart = clock.elapsedMicroseconds;
    final ordered = readingOrder(boxes, w);
    final postprocessMs = (clock.elapsedMicroseconds - orderStart) / 1000;
    final lines = <OcrLine>[];
    var recPreprocessMs = 0.0;
    var recModelMs = 0.0;
    var recDecodeMs = 0.0;
    if (ordered.isNotEmpty) {
      for (final (i, box) in ordered.indexed) {
        final sw = (48 * box.width / box.height).round().clamp(8, 2048);
        final padded = math.max(config.recognitionMinWidth, (sw + 7) ~/ 8 * 8);
        final cropX = box.left.toInt().clamp(0, math.max(0, w - 1)).toInt();
        final cropY = box.top.toInt().clamp(0, math.max(0, h - 1)).toInt();
        final cropW = math
            .max(1, math.min(box.width.toInt(), w - cropX))
            .toInt();
        final cropH = math
            .max(1, math.min(box.height.toInt(), h - cropY))
            .toInt();
        final recStart = clock.elapsedMicroseconds;
        var preprocessThis = 0.0;
        var decodeThis = 0.0;
        void fill(Float32List target) {
          final pStart = clock.elapsedMicroseconds;
          prepareOcrInput(
            image,
            sw,
            48,
            padded: padded,
            srcX: cropX,
            srcY: cropY,
            srcWidth: cropW,
            srcHeight: cropH,
            target: target,
          );
          preprocessThis = (clock.elapsedMicroseconds - pStart) / 1000;
        }

        OcrLine? decodeFull() => rec.runPrepared(padded, 48, fill, (values) {
          final dStart = clock.elapsedMicroseconds;
          final decodedLine = decodeLine(values, keys, box, padded / sw);
          decodeThis += (clock.elapsedMicroseconds - dStart) / 1000;
          return decodedLine;
        });
        final topK = _topK;
        OcrLine? line;
        if (topK != null) {
          try {
            line = rec.runPreparedArgmax(padded, 48, fill, topK, (
              values,
              indices,
            ) {
              final dStart = clock.elapsedMicroseconds;
              final decodedLine = decodeLineFromPeaks(
                indices,
                values,
                keys,
                box,
                padded / sw,
              );
              decodeThis += (clock.elapsedMicroseconds - dStart) / 1000;
              return decodedLine;
            });
          } catch (_) {
            _disableTopK(topK);
            line = decodeFull();
          }
        } else {
          line = decodeFull();
        }
        final totalRec = (clock.elapsedMicroseconds - recStart) / 1000;
        recPreprocessMs += preprocessThis;
        recModelMs += math.max(0, totalRec - decodeThis - preprocessThis);
        recDecodeMs += decodeThis;
        if (line != null) lines.add(line);
        if (i % 2 == 0 || i == ordered.length - 1) {
          await checkpoint(.37 + .62 * (i + 1) / ordered.length);
        }
      }
    }
    _warmedKey = _modelKey;
    final timing = OcrRunTiming(
      decodeMs: decodeMs,
      detPreprocessMs: detPreprocessMs,
      detModelMs: detModelMs,
      detPostMs: detPostMs,
      recPreprocessMs: recPreprocessMs,
      recModelMs: recModelMs,
      recDecodeMs: recDecodeMs,
      postprocessMs: postprocessMs,
      modelLoadMs: loaded.loadMs,
      totalMs: platformDecodeMs + clock.elapsedMicroseconds / 1000,
      bands: bands,
      boxes: boxes.length,
      lines: lines.length,
      width: w,
      height: h,
      bytes: bytes.length,
      provider: 'CPU',
      availableProviders: _availableProviders,
      sessionReused: loaded.reused,
    );
    return OcrDocument(width: w, height: h, lines: lines, timing: timing);
  }
}

im.Image decodePixels(Uint8List bytes, bool avif) {
  im.Image? result;
  if (avif) {
    final decoder = AvifDecoder(bytes);
    try {
      final f = decoder.getNextFrame();
      result = im.Image.fromBytes(
        width: f.width,
        height: f.height,
        bytes: f.rgba.buffer,
        bytesOffset: f.rgba.offsetInBytes,
        numChannels: 4,
      );
    } finally {
      decoder.dispose();
    }
  } else {
    result = im.decodeImage(bytes, frame: 0);
  }
  if (result == null) throw const FormatException('无法解码配图');
  if (result.exif.imageIfd.hasOrientation &&
      result.exif.imageIfd.orientation != 1) {
    result = im.bakeOrientation(result);
  }
  if (result.hasAlpha) {
    final white = im.Image(width: result.width, height: result.height);
    im.fill(white, color: im.ColorRgb8(255, 255, 255));
    return im.compositeImage(white, result);
  }
  return result;
}

Float32List _buildLut(double offset, double scale) {
  final lut = Float32List(256);
  for (var i = 0; i < 256; i++) {
    lut[i] = (i / 255 - offset) / scale;
  }
  return lut;
}

final Float32List _detBLut = _buildLut(.485, .229);
final Float32List _detGLut = _buildLut(.456, .224);
final Float32List _detRLut = _buildLut(.406, .225);
final Float32List _recLut = Float32List.fromList([
  for (var i = 0; i < 256; i++) i / 127.5 - 1,
]);

/// PP-OCR's BGR / NCHW input. Resize, crop and normalization are fused into
/// one bilinear pass over tightly packed RGB pixels. Right padding stays zero.
Float32List prepareOcrInput(
  OcrImage src,
  int width,
  int height, {
  int? padded,
  bool detector = false,
  int srcX = 0,
  int srcY = 0,
  int? srcWidth,
  int? srcHeight,
  Float32List? target,
}) {
  if (width <= 0 || height <= 0) throw const FormatException('OCR 输入尺寸无效');
  final pitch = padded ?? width;
  if (pitch < width) throw const FormatException('OCR 输入填充尺寸无效');
  final n = pitch * height;
  final out = target ?? Float32List(3 * n);
  if (out.length < 3 * n) throw const FormatException('OCR 输入缓冲区过小');
  if (target != null && pitch != width) out.fillRange(0, 3 * n, 0);

  final maxX = src.width - 1, maxY = src.height - 1;
  if (maxX < 0 || maxY < 0) throw const FormatException('图片尺寸无效');
  final x0 = srcX.clamp(0, maxX);
  final y0 = srcY.clamp(0, maxY);
  final sw = (srcWidth ?? src.width).clamp(1, src.width - x0);
  final sh = (srcHeight ?? src.height).clamp(1, src.height - y0);
  final dx = sw / width;
  final dy = sh / height;
  final ix = Int32List(width), nx = Int32List(width);
  final kx = Float64List(width);
  for (var x = 0; x < width; x++) {
    final fx = x * dx;
    var i = fx.toInt();
    if (i >= sw) i = sw - 1;
    kx[x] = fx - i;
    ix[x] = (x0 + i) * 3;
    nx[x] = (x0 + (i + 1 < sw ? i + 1 : i)) * 3;
  }
  final bLut = detector ? _detBLut : _recLut;
  final gLut = detector ? _detGLut : _recLut;
  final rLut = detector ? _detRLut : _recLut;
  final rgb = src.rgb;
  final stride = src.width * 3;
  for (var y = 0; y < height; y++) {
    final fy = y * dy;
    var iy = fy.toInt();
    if (iy >= sh) iy = sh - 1;
    final ky = fy - iy;
    final ny = iy + 1 < sh ? iy + 1 : iy;
    final row0 = (y0 + iy) * stride;
    final row1 = (y0 + ny) * stride;
    final dstRow = y * pitch;
    for (var x = 0; x < width; x++) {
      final i0 = row0 + ix[x], n0 = row0 + nx[x];
      final i1 = row1 + ix[x], n1 = row1 + nx[x];
      final k = kx[x];
      final r0 = rgb[i0].toDouble(), r1 = rgb[n0].toDouble();
      final r2 = rgb[i1].toDouble(), r3 = rgb[n1].toDouble();
      final r = (r0 + k * (r1 - r0 + ky * (r0 + r3 - r2 - r1)) + ky * (r2 - r0))
          .toInt();
      final g0 = rgb[i0 + 1].toDouble(), g1 = rgb[n0 + 1].toDouble();
      final g2 = rgb[i1 + 1].toDouble(), g3 = rgb[n1 + 1].toDouble();
      final g = (g0 + k * (g1 - g0 + ky * (g0 + g3 - g2 - g1)) + ky * (g2 - g0))
          .toInt();
      final b0 = rgb[i0 + 2].toDouble(), b1 = rgb[n0 + 2].toDouble();
      final b2 = rgb[i1 + 2].toDouble(), b3 = rgb[n1 + 2].toDouble();
      final b = (b0 + k * (b1 - b0 + ky * (b0 + b3 - b2 - b1)) + ky * (b2 - b0))
          .toInt();
      final p = dstRow + x;
      out[p] = bLut[b];
      out[p + n] = gLut[g];
      out[p + 2 * n] = rLut[r];
    }
  }
  return out;
}

/// DB probability map. Forum screenshots are predominantly axis-aligned.
/// Use 8-connected regions and a rectangular DB unclip to avoid shipping OpenCV.
List<Rect> detectRegions(
  Float32List map,
  int w,
  int h,
  double threshold, {
  Uint8List? marked,
  Int32List? queue,
}) {
  if (map.length != w * h) throw const FormatException('检测输出尺寸错误');
  final boxes = <Rect>[];
  final seen = marked != null && marked.length >= map.length
      ? (marked..fillRange(0, map.length, 0))
      : Uint8List(map.length);
  final q = queue != null && queue.length >= map.length
      ? queue
      : Int32List(map.length);
  for (var seed = 0; seed < map.length; seed++) {
    if (map[seed] < .2 || seen[seed] != 0) continue;
    q[0] = seed;
    seen[seed] = 1;
    var count = 1, left = w, top = h, right = 0, bottom = 0;
    for (var n = 0; n < count; n++) {
      final p = q[n], x = p % w, y = p ~/ w;
      left = math.min(left, x);
      top = math.min(top, y);
      right = math.max(right, x);
      bottom = math.max(bottom, y);
      for (var r = math.max(0, y - 1); r <= math.min(h - 1, y + 1); r++) {
        for (var c = math.max(0, x - 1); c <= math.min(w - 1, x + 1); c++) {
          final j = r * w + c;
          if (seen[j] == 0 && map[j] >= .2) {
            seen[j] = 1;
            q[count++] = j;
          }
        }
      }
    }
    final width = right - left, height = bottom - top;
    if (height < 3 || width < 3 || height > 2 * width) continue;
    var sum = 0.0;
    for (var y = top; y <= bottom; y++) {
      for (var x = left; x <= right; x++) {
        sum += map[y * w + x];
      }
    }
    if (sum / ((width + 1) * (height + 1)) < threshold) continue;
    final d = 1.4 * width * height / (2 * (width + height));
    boxes.add(
      Rect.fromLTRB(
        math.max(0, left - d),
        math.max(0, top - d),
        math.min(w.toDouble(), right + d),
        math.min(h.toDouble(), bottom + d),
      ),
    );
  }
  return boxes;
}

/// Split two sustained columns on a clear gutter. Group near-baseline
/// neighbours within a column so a byline precedes its date.
List<Rect> readingOrder(List<Rect> boxes, int width) {
  final sorted = [...boxes]..sort((a, b) => a.center.dy.compareTo(b.center.dy));
  if (sorted.length >= 10) {
    for (final ratio in [.5, .45, .55, .4, .6]) {
      final x = width * ratio;
      if (sorted.any((r) => r.left < x && r.right > x)) continue;
      final left = sorted.where((r) => r.right <= x).toList();
      final right = sorted.where((r) => r.left >= x).toList();
      if (left.length >= 4 &&
          right.length >= 4 &&
          left.first.top < right.last.top &&
          right.first.top < left.last.top) {
        return [..._rows(left), ..._rows(right)];
      }
    }
  }
  return _rows(sorted);
}

List<Rect> _rows(List<Rect> sorted) {
  final out = <Rect>[], row = <Rect>[];
  for (final r in sorted) {
    if (row.isNotEmpty &&
        (r.center.dy - row.first.center.dy) > .4 * row.first.height) {
      out.addAll(row..sort((a, b) => a.left.compareTo(b.left)));
      row.clear();
    }
    row.add(r);
  }
  return out..addAll(row..sort((a, b) => a.left.compareTo(b.left)));
}

/// CTC greedy decode, retaining the time axis for an estimated hit map.
/// Blanks separate consecutive occurrences of the same character.
OcrLine? decodeLine(
  Float32List probs,
  List<String> keys,
  Rect box,
  double paddingRatio,
) {
  final vocabulary = keys.length;
  if (vocabulary == 0 || probs.length % vocabulary != 0) {
    throw const FormatException('识别输出与字典不匹配');
  }
  final steps = probs.length ~/ vocabulary;
  final text = StringBuffer();
  final edges = <double>[box.left];
  double? lastPeak;
  var glyphCount = 0;
  var prior = 0, score = 0.0;
  for (var t = 0; t < steps; t++) {
    final start = t * vocabulary;
    var best = 0;
    var bestValue = probs[start];
    for (var i = 1; i < vocabulary; i++) {
      final value = probs[start + i];
      if (value > bestValue) {
        bestValue = value;
        best = i;
      }
    }
    if (best != 0 && best != prior) {
      final glyph = keys[best];
      text.write(glyph);
      final peak = math.min(1.0, (t + .5) * paddingRatio / steps);
      for (final _ in glyph.runes) {
        score += bestValue;
        if (lastPeak != null) {
          edges.add(box.left + box.width * (lastPeak + peak) / 2);
        }
        lastPeak = peak;
        glyphCount++;
      }
    }
    prior = best;
  }
  if (glyphCount == 0) return null;
  final confidence = score / glyphCount;
  if (confidence < .45) return null;
  final original = text.toString();
  if (original.trim().isEmpty) return null;
  edges.add(box.right);
  return OcrLine(
    original: original,
    rect: box,
    edges: edges,
    confidence: confidence,
  );
}

/// CTC greedy decode over precomputed per-step argmax values (for example
/// from the in-graph TopK session). Mirrors [decodeLine] exactly.
OcrLine? decodeLineFromPeaks(
  Int64List indices,
  Float32List values,
  List<String> keys,
  Rect box,
  double paddingRatio,
) {
  final steps = indices.length;
  if (steps == 0 || values.length != steps || keys.isEmpty) {
    throw const FormatException('识别输出与字典不匹配');
  }
  final text = StringBuffer();
  final edges = <double>[box.left];
  double? lastPeak;
  var glyphCount = 0;
  var prior = 0, score = 0.0;
  for (var t = 0; t < steps; t++) {
    final best = indices[t].toInt();
    final bestValue = values[t];
    if (best < 0 || best >= keys.length) {
      throw const FormatException('识别输出与字典不匹配');
    }
    if (best != 0 && best != prior) {
      final glyph = keys[best];
      text.write(glyph);
      final peak = math.min(1.0, (t + .5) * paddingRatio / steps);
      for (final _ in glyph.runes) {
        score += bestValue;
        if (lastPeak != null) {
          edges.add(box.left + box.width * (lastPeak + peak) / 2);
        }
        lastPeak = peak;
        glyphCount++;
      }
    }
    prior = best;
  }
  if (glyphCount == 0) return null;
  final confidence = score / glyphCount;
  if (confidence < .45) return null;
  final original = text.toString();
  if (original.trim().isEmpty) return null;
  edges.add(box.right);
  return OcrLine(
    original: original,
    rect: box,
    edges: edges,
    confidence: confidence,
  );
}
