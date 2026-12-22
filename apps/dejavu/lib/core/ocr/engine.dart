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

import 'document.dart';
import 'models.dart';
import 'ort.dart';
import 'timing.dart';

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
Future<OcrDocument> runOcr(
  Directory directory,
  OcrModel model,
  Uint8List bytes,
  bool avif,
  void Function(double) progress,
  LlmCancelToken token, {
  OcrEngineConfig config = OcrEngineConfig.defaults,
}) => _ocrWorker.recognize(
  directory: directory,
  model: model,
  bytes: bytes,
  avif: avif,
  progress: progress,
  token: token,
  config: config,
);

/// Releases the persistent worker and its native sessions. Safe to call more
/// than once; a later [runOcr] starts a fresh worker.
Future<void> shutdownOcrWorker() => _ocrWorker.shutdown();

final _ocrWorker = _OcrWorkerClient();

class _OcrJob {
  _OcrJob({
    required this.id,
    required this.directory,
    required this.model,
    required this.bytes,
    required this.avif,
    required this.progress,
    required this.token,
    required this.config,
  });
  final int id;
  final Directory directory;
  final OcrModel model;
  final Uint8List bytes;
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
  final _queue = ListQueue<_OcrJob>();
  _OcrJob? _current;
  bool _pumping = false;

  Future<OcrDocument> recognize({
    required Directory directory,
    required OcrModel model,
    required Uint8List bytes,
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

  Future<void> _ensureStarted() async {
    if (_commands != null) return;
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
        _commands!.send(<String, Object?>{
          'type': 'run',
          'id': job.id,
          'directory': job.directory.path,
          'model': job.model.name,
          'bytes': job.bytes,
          'avif': job.avif,
          'config': job.config.toJson(),
        });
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
              bytes: message['bytes'] as Uint8List,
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
  OrtSessionOptions? _options;
  List<String>? _keys;
  String? _modelKey;
  List<String> _availableProviders = const <String>[];

  Future<void> close() async {
    await _closeModel();
    OrtEnv.instance.release();
  }

  Future<void> _closeModel() async {
    final rec = _rec;
    final det = _det;
    final options = _options;
    _rec = null;
    _det = null;
    _options = null;
    _keys = null;
    _modelKey = null;
    await rec?.close();
    await det?.close();
    options?.release();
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
    _det = opened.det;
    _rec = opened.rec;
    _options = opened.options;
    _keys = keys;
    _modelKey = key;
    await checkCancelled();
    return (reused: false, loadMs: clock.elapsedMicroseconds / 1000);
  }

  Future<OcrDocument> run({
    required int id,
    required String directory,
    required String modelName,
    required Uint8List bytes,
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
    final image = decodePixels(bytes, avif);
    final decodeMs = clock.elapsedMicroseconds / 1000;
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
      final start = clock.elapsedMicroseconds;
      final part = bands == 1
          ? image
          : im.copyCrop(image, x: 0, y: top, width: w, height: bottom - top);
      final ratio = math
          .min(
            config.detectionMaxSide / math.max(w, part.height),
            math.sqrt(config.detectionMaxPixels / (w * part.height)),
          )
          .clamp(0.0, 1.0);
      int aligned(int n) => math.max(32, (n * ratio / 32).round() * 32);
      final dw = aligned(w), dh = aligned(part.height);
      final input = _input(part, dw, dh, detector: true);
      detPreprocessMs += (clock.elapsedMicroseconds - start) / 1000;
      final detStart = clock.elapsedMicroseconds;
      var postMs = 0.0;
      final found = det.run(input, dw, dh, (values) {
        final pStart = clock.elapsedMicroseconds;
        final regions = detectRegions(
          values,
          dw,
          dh,
          model == OcrModel.tiny ? 0.40 : 0.45,
        );
        postMs += (clock.elapsedMicroseconds - pStart) / 1000;
        return regions;
      });
      final totalDet = (clock.elapsedMicroseconds - detStart) / 1000;
      detModelMs += math.max(0, totalDet - postMs);
      detPostMs += postMs;
      for (final box in found) {
        final region = Rect.fromLTRB(
          (box.left * w / dw).floorToDouble(),
          top + (box.top * part.height / dh).floorToDouble(),
          (box.right * w / dw).ceilToDouble(),
          top + (box.bottom * part.height / dh).ceilToDouble(),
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
        final cropStart = clock.elapsedMicroseconds;
        final crop = im.copyCrop(
          image,
          x: box.left.toInt(),
          y: box.top.toInt(),
          width: box.width.toInt(),
          height: box.height.toInt(),
        );
        final sw = (48 * box.width / box.height).round().clamp(8, 2048);
        final padded = math.max(config.recognitionMinWidth, (sw + 7) ~/ 8 * 8);
        final input = _input(crop, sw, 48, padded: padded);
        recPreprocessMs += (clock.elapsedMicroseconds - cropStart) / 1000;
        final recStart = clock.elapsedMicroseconds;
        var decodeThis = 0.0;
        final line = rec.run(input, padded, 48, (values) {
          final dStart = clock.elapsedMicroseconds;
          final decoded = decodeLine(values, keys, box, padded / sw);
          decodeThis += (clock.elapsedMicroseconds - dStart) / 1000;
          return decoded;
        });
        final totalRec = (clock.elapsedMicroseconds - recStart) / 1000;
        recModelMs += math.max(0, totalRec - decodeThis);
        recDecodeMs += decodeThis;
        if (line != null) lines.add(line);
        if (i % 2 == 0 || i == ordered.length - 1) {
          await checkpoint(.37 + .62 * (i + 1) / ordered.length);
        }
      }
    }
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
      totalMs: clock.elapsedMicroseconds / 1000,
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

/// PP-OCR's BGR / NCHW input. Right padding stays zero after normalization.
Float32List _input(
  im.Image src,
  int width,
  int height, {
  int? padded,
  bool detector = false,
}) {
  final resized = im.copyResize(
    src,
    width: width,
    height: height,
    interpolation: im.Interpolation.linear,
  );
  final rgb = resized.getBytes(order: im.ChannelOrder.rgb);
  final pitch = padded ?? width;
  final n = pitch * height;
  final input = Float32List(3 * n);
  final bLut = Float32List(256);
  final gLut = Float32List(256);
  final rLut = Float32List(256);
  for (var i = 0; i < 256; i++) {
    if (detector) {
      bLut[i] = (i / 255 - .485) / .229;
      gLut[i] = (i / 255 - .456) / .224;
      rLut[i] = (i / 255 - .406) / .225;
    } else {
      bLut[i] = i / 127.5 - 1;
      gLut[i] = i / 127.5 - 1;
      rLut[i] = i / 127.5 - 1;
    }
  }
  var k = 0;
  for (var y = 0; y < height; y++) {
    for (var i = y * pitch; i < y * pitch + width; i++) {
      final r = rgb[k++], g = rgb[k++], b = rgb[k++];
      input[i] = bLut[b];
      input[i + n] = gLut[g];
      input[i + 2 * n] = rLut[r];
    }
  }
  return input;
}

/// DB probability map. Forum screenshots are predominantly axis-aligned.
/// Use 8-connected regions and a rectangular DB unclip to avoid shipping OpenCV.
List<Rect> detectRegions(Float32List map, int w, int h, double threshold) {
  if (map.length != w * h) throw const FormatException('检测输出尺寸错误');
  final boxes = <Rect>[];
  final marked = Uint8List(map.length);
  final q = Int32List(map.length);
  for (var seed = 0; seed < map.length; seed++) {
    if (map[seed] < .2 || marked[seed] != 0) continue;
    q[0] = seed;
    marked[seed] = 1;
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
          if (marked[j] == 0 && map[j] >= .2) {
            marked[j] = 1;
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
  if (probs.length % keys.length != 0) {
    throw const FormatException('识别输出与字典不匹配');
  }
  final steps = probs.length ~/ keys.length;
  final peaks = <double>[];
  final text = StringBuffer();
  var prior = 0, score = 0.0;
  for (var t = 0; t < steps; t++) {
    final start = t * keys.length;
    var best = 0;
    for (var i = 1; i < keys.length; i++) {
      if (probs[start + i] > probs[start + best]) best = i;
    }
    if (best != 0 && best != prior) {
      final glyph = keys[best];
      text.write(glyph);
      for (final _ in glyph.runes) {
        score += probs[start + best];
        peaks.add(math.min(1.0, (t + .5) * paddingRatio / steps));
      }
    }
    prior = best;
  }
  if (peaks.isEmpty ||
      score / peaks.length < .45 ||
      text.toString().trim().isEmpty) {
    return null;
  }
  final edges = [
    box.left,
    for (var i = 1; i < peaks.length; i++)
      box.left + box.width * (peaks[i - 1] + peaks[i]) / 2,
    box.right,
  ];
  return OcrLine(
    original: text.toString(),
    rect: box,
    edges: edges,
    confidence: score / peaks.length,
  );
}
