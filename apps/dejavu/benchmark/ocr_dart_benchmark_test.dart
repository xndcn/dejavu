// Dart-side OCR fixed-overhead benchmark.
//
// Run from apps/dejavu:
//   flutter test benchmark/ocr_dart_benchmark_test.dart
// Optional: --dart-define=OCR_BENCH_ITERATIONS=30
import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:dejavu/core/ocr/archive.dart';
import 'package:dejavu/core/ocr/engine.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as im;

const _iterations = int.fromEnvironment(
  'OCR_BENCH_ITERATIONS',
  defaultValue: 15,
);

double _percentile(List<double> sorted, double fraction) {
  if (sorted.length == 1) return sorted.first;
  final position = (sorted.length - 1) * fraction;
  final lower = position.floor();
  final upper = position.ceil();
  final weight = position - lower;
  return sorted[lower] * (1 - weight) + sorted[upper] * weight;
}

Future<void> _measure(
  String name,
  FutureOr<void> Function() body, {
  int warmup = 3,
}) async {
  for (var i = 0; i < warmup; i++) {
    await body();
  }
  final samples = <double>[];
  for (var i = 0; i < _iterations; i++) {
    final watch = Stopwatch()..start();
    await body();
    samples.add(watch.elapsedMicroseconds / 1000);
  }
  final sorted = [...samples]..sort();
  // Keep the result visible to the optimizer and make regressions readable.
  // ignore: avoid_print
  print(
    'OCR BENCH ${jsonEncode({'stage': name, 'p50Ms': _percentile(sorted, .5), 'p95Ms': _percentile(sorted, .95), 'minMs': sorted.first, 'maxMs': sorted.last, 'runs': _iterations})}',
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Dart-side OCR fixed overhead benchmark', () async {
    final sample = Uint8List.sublistView(
      await rootBundle.load('assets/images/ocr_sample.png'),
    );
    final source = decodePixels(sample, false);
    final ocrSource = OcrImage.fromImage(source);
    final width = source.width;
    final height = source.height;

    final large = im.encodeJpg(
      im.copyResize(
        source,
        width: width * 2,
        height: height * 2,
        interpolation: im.Interpolation.linear,
      ),
      quality: 85,
    );
    final largeImage = decodePixels(large, false);

    await _measure('decodePngSample', () {
      final decoded = decodePixels(sample, false);
      if (decoded.width != width) throw StateError('decode mismatch');
    });
    await _measure('decodeJpeg2x', () {
      final decoded = decodePixels(large, false);
      if (decoded.width != width * 2) throw StateError('decode mismatch');
    });
    final platformPng = await decodePlatformPixels(sample);
    final platformJpeg = await decodePlatformPixels(large);
    if (platformPng == null || platformJpeg == null) {
      throw StateError('platform decode unavailable');
    }
    await _measure('decodePngPlatform', () async {
      final decoded = await decodePlatformPixels(sample);
      if (decoded == null || decoded.width != width) {
        throw StateError('platform decode mismatch');
      }
    });
    await _measure('decodeJpeg2xPlatform', () async {
      final decoded = await decodePlatformPixels(large);
      if (decoded == null || decoded.width != width * 2) {
        throw StateError('platform decode mismatch');
      }
    });
    await _measure('rgbaToOcrImage', () {
      final image = OcrImage.fromRgba(
        platformPng.rgba,
        platformPng.width,
        platformPng.height,
      );
      if (image.rgb.length != width * height * 3) {
        throw StateError('rgba conversion mismatch');
      }
    });
    await _measure('rgbaToOcrImage2x', () {
      final image = OcrImage.fromRgba(
        platformJpeg.rgba,
        platformJpeg.width,
        platformJpeg.height,
      );
      if (image.rgb.length != width * height * 12) {
        throw StateError('rgba conversion mismatch');
      }
    });

    final ratio = math
        .min(
          1600 / math.max(width, height),
          math.sqrt(1500000 / (width * height)),
        )
        .clamp(0.0, 1.0);
    int aligned(int n) => math.max(32, (n * ratio / 32).round() * 32);
    final dw = aligned(width), dh = aligned(height);
    await _measure('detPreprocess', () {
      final input = prepareOcrInput(ocrSource, dw, dh, detector: true);
      if (input.length != dw * dh * 3) throw StateError('input mismatch');
    });

    final boxes = <({int x, int y, int width, int height})>[];
    for (var row = 0; row < 6; row++) {
      for (var col = 0; col < 4; col++) {
        final x = 40 + col * 250;
        final y = 30 + row * 70;
        if (x + 200 <= width && y + 40 <= height) {
          boxes.add((x: x, y: y, width: 200, height: 40));
        }
      }
    }
    await _measure('recPreprocess24', () {
      var checksum = 0;
      for (final box in boxes) {
        final sw = (48 * box.width / box.height).round().clamp(8, 2048);
        final padded = math.max(320, (sw + 7) ~/ 8 * 8);
        final input = prepareOcrInput(
          ocrSource,
          sw,
          48,
          padded: padded,
          srcX: box.x,
          srcY: box.y,
          srcWidth: box.width,
          srcHeight: box.height,
        );
        checksum += input.length;
      }
      if (checksum == 0) throw StateError('empty input');
    });

    final maskW = dw, maskH = dh;
    final mask = Float32List(maskW * maskH);
    for (var i = 0; i < 24; i++) {
      final left = 40 + (i % 4) * 250;
      final top = 30 + (i ~/ 4) * 70;
      for (var y = top; y < math.min(maskH, top + 28); y++) {
        mask.fillRange(
          y * maskW + left,
          y * maskW + math.min(maskW, left + 180),
          .9,
        );
      }
    }
    final marked = Uint8List(maskW * maskH);
    final queue = Int32List(maskW * maskH);
    await _measure('detPostprocess', () {
      final regions = detectRegions(
        mask,
        maskW,
        maskH,
        .45,
        marked: marked,
        queue: queue,
      );
      if (regions.isEmpty) throw StateError('no regions');
    });

    for (final (label, vocab, lines) in [
      ('tiny', 6906, 10),
      ('small', 18710, 10),
      ('small', 18710, 30),
    ]) {
      final keys = ['', ...List<String>.generate(vocab - 2, (i) => '字'), ' '];
      const steps = 80;
      final probs = Float32List(steps * vocab);
      for (var t = 0; t < steps; t++) {
        probs[t * vocab] = .01;
        final peak = 2 + (t * 7) % (vocab - 3);
        probs[t * vocab + peak] = .95;
      }
      const rect = Rect.fromLTRB(10, 10, 210, 50);
      await _measure('ctcDecode_${label}_${lines}lines', () {
        for (var i = 0; i < lines; i++) {
          final line = decodeLine(probs, keys, rect, 1);
          if (line == null) throw StateError('empty decode');
        }
      });
    }

    for (final (label, vocab, lines) in [('small', 18710, 30)]) {
      final keys = ['', ...List<String>.generate(vocab - 2, (i) => '字'), ' '];
      const steps = 80;
      final indices = Int64List(steps);
      final values = Float32List(steps);
      for (var t = 0; t < steps; t++) {
        indices[t] = 2 + (t * 7) % (vocab - 3);
        values[t] = .95;
      }
      const rect = Rect.fromLTRB(10, 10, 210, 50);
      await _measure('ctcDecodePeaks_${label}_${lines}lines', () {
        for (var i = 0; i < lines; i++) {
          final line = decodeLineFromPeaks(indices, values, keys, rect, 1);
          if (line == null) throw StateError('empty peak decode');
        }
      });
    }

    final digestWorker = ImageDigestWorker();
    await digestWorker.digest(sample);
    await _measure('digestWorker', () async {
      final digest = await digestWorker.digest(sample);
      if (digest.length != 64) throw StateError('digest mismatch');
    });
    await digestWorker.close();

    // Avoid an unused warning while keeping the large decoded image alive.
    if (largeImage.height == 0) throw StateError('unreachable');
  }, timeout: const Timeout(Duration(minutes: 3)));
}
