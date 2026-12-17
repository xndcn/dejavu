import 'dart:async';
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

typedef OcrRunner =
    Future<OcrDocument> Function(
      Directory directory,
      OcrModel model,
      Uint8List bytes,
      bool avif,
      void Function(double) progress,
      LlmCancelToken token,
    );

Future<OcrDocument> runOcr(
  Directory directory,
  OcrModel model,
  Uint8List bytes,
  bool avif,
  void Function(double) progress,
  LlmCancelToken token,
) async {
  token.check();
  final events = ReceivePort();
  void Function()? detach;
  events.listen((dynamic e) {
    if (e is SendPort) {
      detach = token.addListener(() => e.send(true));
    }
    if (e is double && !token.isCancelled) progress(e);
  });
  try {
    final result = await _spawn(directory, model, bytes, avif, events.sendPort);
    token.check();
    progress(1);
    return result;
  } finally {
    detach?.call();
    events.close();
  }
}

// Do not capture UI callbacks or subscription state in the isolate closure.
Future<OcrDocument> _spawn(
  Directory dir,
  OcrModel model,
  Uint8List bytes,
  bool avif,
  SendPort events,
) => Isolate.run(() async {
  final cancel = ReceivePort();
  var stopped = false;
  cancel.listen((dynamic _) => stopped = true);
  events.send(cancel.sendPort);
  Future<void> checkpoint(double value) async {
    events.send(value);
    await Future<void>.delayed(Duration.zero);
    if (stopped) throw const LlmCancelledException();
  }

  final options = OrtSessionOptions()
    ..setIntraOpNumThreads(3)
    ..setInterOpNumThreads(1);
  OcrSession? det, rec;
  try {
    final image = decodePixels(bytes, avif);
    await checkpoint(.05);
    final config =
        loadYaml(File('${dir.path}/rec.yml').readAsStringSync()) as YamlMap;
    final dictionary =
        (config['PostProcess'] as YamlMap)['character_dict'] as YamlList;
    final keys = ['', ...dictionary.cast<String>(), ' '];
    if (keys.length != (model == OcrModel.tiny ? 6906 : 18710)) {
      throw const FormatException('字典与模型不匹配');
    }
    det = OcrSession(File('${dir.path}/det.onnx'), options);
    final boxes = <Rect>[];
    final h = image.height, w = image.width;
    // For tall documents keep full width, with context at both boundaries.
    // Assign a detection by its centre, not by the recognised string.
    final bands = h > 2 * w && h > 2400 ? (h / 1600).ceil() : 1;
    for (var i = 0; i < bands; i++) {
      final y0 = i * h ~/ bands, y1 = (i + 1) * h ~/ bands;
      final top = math.max(0, y0 - 112), bottom = math.min(h, y1 + 112);
      final part = bands == 1
          ? image
          : im.copyCrop(image, x: 0, y: top, width: w, height: bottom - top);
      final ratio = math
          .min(
            1600 / math.max(w, part.height),
            math.sqrt(1500000 / (w * part.height)),
          )
          .clamp(0.0, 1.0);
      int aligned(int n) => math.max(32, (n * ratio / 32).round() * 32);
      final dw = aligned(w), dh = aligned(part.height);
      final input = _input(part, dw, dh, detector: true);
      final found = det.run(
        input,
        dw,
        dh,
        (values) =>
            detectRegions(values, dw, dh, model == OcrModel.tiny ? 0.40 : 0.45),
      );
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
    await det.close();
    det = null;
    if (boxes.length > 1500) throw const FormatException('文字区域过多');
    final lines = <OcrLine>[];
    if (boxes.isNotEmpty) {
      rec = OcrSession(File('${dir.path}/rec.onnx'), options);
      for (final (i, box) in readingOrder(boxes, w).indexed) {
        final crop = im.copyCrop(
          image,
          x: box.left.toInt(),
          y: box.top.toInt(),
          width: box.width.toInt(),
          height: box.height.toInt(),
        );
        final sw = (48 * box.width / box.height).round().clamp(8, 2048);
        final padded = math.max(320, (sw + 7) ~/ 8 * 8);
        final input = _input(crop, sw, 48, padded: padded);
        final line = rec.run(
          input,
          padded,
          48,
          (values) => decodeLine(values, keys, box, padded / sw),
        );
        if (line != null) lines.add(line);
        if (i % 2 == 0 || i == boxes.length - 1) {
          await checkpoint(.37 + .62 * (i + 1) / boxes.length);
        }
      }
    }
    return OcrDocument(width: w, height: h, lines: lines);
  } finally {
    cancel.close();
    await rec?.close();
    await det?.close();
    options.release();
    OrtEnv.instance.release();
  }
});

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
  var k = 0;
  for (var y = 0; y < height; y++) {
    for (var i = y * pitch; i < y * pitch + width; i++) {
      final r = rgb[k++], g = rgb[k++], b = rgb[k++];
      input[i] = detector ? (b / 255 - .485) / .229 : b / 127.5 - 1;
      input[i + n] = detector ? (g / 255 - .456) / .224 : g / 127.5 - 1;
      input[i + 2 * n] = detector ? (r / 255 - .406) / .225 : r / 127.5 - 1;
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
