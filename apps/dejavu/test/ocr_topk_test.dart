import 'dart:typed_data';

import 'package:dejavu/core/ocr/ort.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onnxruntime_v2/onnxruntime_v2.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('embedded TopK model returns argmax indices and values', () async {
    try {
      OrtEnv.version;
    } catch (_) {
      markTestSkipped('ONNX Runtime native library is not available');
      return;
    }
    final options = OcrSessionOptions(intraOpThreads: 1);
    expect(options.configEntry(OcrSessionOptions.disableKleidiAi), '1');
    final topK = OcrTopK(options);
    addTearDown(() async {
      await topK.close();
      options.release();
    });
    final input = Float32List.fromList([.1, .2, .7, .0, .9, .05, .03, .02]);
    final result = topK.runFloats(input, 2, 4, (values, indices) {
      expect(indices, [2, 0]);
      expect(values[0], closeTo(.7, 1e-6));
      expect(values[1], closeTo(.9, 1e-6));
      return true;
    });
    expect(result, isTrue);
  });
}
