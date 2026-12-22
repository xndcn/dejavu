import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:onnxruntime_v2/onnxruntime_v2.dart';
// The public tensor getter boxes every float and copies it into nested lists.
// Restrict the pinned plugin's generated C types to this adapter.
// ignore: implementation_imports
import 'package:onnxruntime_v2/src/bindings/onnxruntime_bindings_generated.dart'
    as c;

typedef _Value = Pointer<c.OrtValue>;
typedef _Shape = Pointer<c.OrtTensorTypeAndShapeInfo>;

typedef _CreateTensorFn =
    c.OrtStatusPtr Function(
      Pointer<c.OrtAllocator> allocator,
      Pointer<Int64> shape,
      int shapeLength,
      int type,
      Pointer<_Value> value,
    );
typedef _TensorDataFn = c.OrtStatusPtr Function(_Value, Pointer<Pointer<Void>>);
typedef _ReleaseValueFn = void Function(_Value);
typedef _RunFn =
    c.OrtStatusPtr Function(
      Pointer<c.OrtSession> session,
      Pointer<c.OrtRunOptions> options,
      Pointer<Pointer<Char>> inputNames,
      Pointer<_Value> inputs,
      int inputCount,
      Pointer<Pointer<Char>> outputNames,
      int outputCount,
      Pointer<_Value> outputs,
    );
typedef _ShapeFn = c.OrtStatusPtr Function(_Value, Pointer<_Shape>);
typedef _ShapeCountFn = c.OrtStatusPtr Function(_Shape, Pointer<Size>);
typedef _ReleaseShapeFn = void Function(_Shape);

/// One float input and one float output. All native views are consumed within
/// the callback, before the tensor is released. Never cross an isolate boundary.
///
/// The C API entry points, tensor names and name array are bound once per
/// session. Recognition runs this path once per text line, so per-call FFI
/// lookups and UTF-8 allocations were measurable overhead.
class OcrSession {
  OcrSession(File file, OrtSessionOptions options)
    : _session = OrtSession.fromFile(file, options) {
    final api = OrtEnv.instance.ortApiPtr.ref;
    _sessionPtr = Pointer<c.OrtSession>.fromAddress(_session.address);
    _createTensor = api.CreateTensorAsOrtValue.asFunction<_CreateTensorFn>();
    _tensorData = api.GetTensorMutableData.asFunction<_TensorDataFn>();
    _releaseValue = api.ReleaseValue.asFunction<_ReleaseValueFn>();
    _run = api.Run.asFunction<_RunFn>();
    _getShape = api.GetTensorTypeAndShape.asFunction<_ShapeFn>();
    _getShapeCount = api.GetTensorShapeElementCount.asFunction<_ShapeCountFn>();
    _releaseShape =
        api.ReleaseTensorTypeAndShapeInfo.asFunction<_ReleaseShapeFn>();
    _inputName = _session.inputNames.single
        .toNativeUtf8(allocator: malloc)
        .cast<Char>();
    _outputName = _session.outputNames.single
        .toNativeUtf8(allocator: malloc)
        .cast<Char>();
    _names = calloc<Pointer<Char>>(2);
    _names![0] = _inputName!;
    _names![1] = _outputName!;
  }

  final OrtSession _session;
  late final Pointer<c.OrtSession> _sessionPtr;
  late final _CreateTensorFn _createTensor;
  late final _TensorDataFn _tensorData;
  late final _ReleaseValueFn _releaseValue;
  late final _RunFn _run;
  late final _ShapeFn _getShape;
  late final _ShapeCountFn _getShapeCount;
  late final _ReleaseShapeFn _releaseShape;
  Pointer<Char>? _inputName;
  Pointer<Char>? _outputName;
  Pointer<Pointer<Char>>? _names;
  bool _closed = false;

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    await _session.release();
    if (_names case final names?) {
      calloc.free(names);
      _names = null;
    }
    if (_inputName case final name?) {
      malloc.free(name);
      _inputName = null;
    }
    if (_outputName case final name?) {
      malloc.free(name);
      _outputName = null;
    }
  }

  T run<T>(
    Float32List pixels,
    int width,
    int height,
    T Function(Float32List) read,
  ) => runPrepared(width, height, (target) => target.setAll(0, pixels), read);

  /// Fills the ORT input tensor in place, avoiding a Dart-side input buffer
  /// and the extra copy in [run]. The target view is only valid during [fill].
  T runPrepared<T>(
    int width,
    int height,
    void Function(Float32List target) fill,
    T Function(Float32List) read,
  ) => _runTensor(width, height, fill, (output, arena) {
    final info = arena<_Shape>();
    OrtStatus.checkOrtStatus(_getShape(output, info));
    try {
      final count = arena<Size>();
      OrtStatus.checkOrtStatus(_getShapeCount(info.value, count));
      final data = arena<Pointer<Void>>();
      OrtStatus.checkOrtStatus(_tensorData(output, data));
      return read(data.value.cast<Float>().asTypedList(count.value));
    } finally {
      _releaseShape(info.value);
    }
  });

  /// Runs [topK] over the raw recognition output before exposing it to Dart,
  /// so CTC decoding reads only one index and confidence per time step instead
  /// of scanning the whole vocabulary.
  T runPreparedArgmax<T>(
    int width,
    int height,
    void Function(Float32List target) fill,
    OcrTopK topK,
    T Function(Float32List values, Int64List indices) read,
  ) => _runTensor(width, height, fill, (output, _) => topK.run(output, read));

  T _runTensor<T>(
    int width,
    int height,
    void Function(Float32List target) fill,
    T Function(Pointer<c.OrtValue> output, Arena arena) read,
  ) {
    return using((arena) {
      final dims = arena<Int64>(4)
        ..asTypedList(4).setAll(0, [1, 3, height, width]);
      final input = arena<_Value>(), output = arena<_Value>();
      final data = arena<Pointer<Void>>();
      OrtStatus.checkOrtStatus(
        _createTensor(
          OrtAllocator.instance.ptr,
          dims,
          4,
          ONNXTensorElementDataType.float.value,
          input,
        ),
      );
      try {
        OrtStatus.checkOrtStatus(_tensorData(input.value, data));
        fill(data.value.cast<Float>().asTypedList(width * height * 3));
        OrtStatus.checkOrtStatus(
          _run(_sessionPtr, nullptr, _names!, input, 1, _names! + 1, 1, output),
        );
        return read(output.value, arena);
      } finally {
        if (output.value != nullptr) _releaseValue(output.value);
        _releaseValue(input.value);
      }
    });
  }
}

/// A tiny ONNX graph (TopK k=1 over the last axis) run on the recognition
/// output tensor. It returns [steps] values and indices without copying or
/// scanning the full vocabulary in Dart.
class OcrTopK {
  OcrTopK(OrtSessionOptions options)
    : _session = OrtSession.fromBuffer(_modelBytes, options) {
    final api = OrtEnv.instance.ortApiPtr.ref;
    _sessionPtr = Pointer<c.OrtSession>.fromAddress(_session.address);
    _run = api.Run.asFunction<_RunFn>();
    _tensorData = api.GetTensorMutableData.asFunction<_TensorDataFn>();
    _releaseValue = api.ReleaseValue.asFunction<_ReleaseValueFn>();
    _getShape = api.GetTensorTypeAndShape.asFunction<_ShapeFn>();
    _getShapeCount = api.GetTensorShapeElementCount.asFunction<_ShapeCountFn>();
    _releaseShape =
        api.ReleaseTensorTypeAndShapeInfo.asFunction<_ReleaseShapeFn>();
    _inputName = 'X'.toNativeUtf8(allocator: malloc).cast<Char>();
    _valuesName = 'Values'.toNativeUtf8(allocator: malloc).cast<Char>();
    _indicesName = 'Indices'.toNativeUtf8(allocator: malloc).cast<Char>();
    _inputNames = calloc<Pointer<Char>>(1);
    _inputNames![0] = _inputName!;
    _outputNames = calloc<Pointer<Char>>(2);
    _outputNames![0] = _valuesName!;
    _outputNames![1] = _indicesName!;
  }

  static final Uint8List _modelBytes = base64Decode(
    'CAg64wEKUgoBWAoBSxIGVmFsdWVzEgdJbmRpY2VzIgRUb3BLKhQKBGF4aXMY////////////'
    'AaABAioOCgdsYXJnZXN0GAGgAQIqDQoGc29ydGVkGAGgAQISCGN0Y190b3BrKgoIARAHOgEB'
    'QgFLWiYKAVgSIQofCAESGwoHEgViYXRjaAoHEgVzdGVwcwoHEgV2b2NhYmImCgZWYWx1ZXMS'
    'HAoaCAESFgoHEgViYXRjaAoHEgVzdGVwcwoCCAFiJwoHSW5kaWNlcxIcChoIBxIWCgcSBWJh'
    'dGNoCgcSBXN0ZXBzCgIIAUIECgAQDQ==',
  );

  final OrtSession _session;
  late final Pointer<c.OrtSession> _sessionPtr;
  late final _RunFn _run;
  late final _TensorDataFn _tensorData;
  late final _ReleaseValueFn _releaseValue;
  late final _ShapeFn _getShape;
  late final _ShapeCountFn _getShapeCount;
  late final _ReleaseShapeFn _releaseShape;
  Pointer<Char>? _inputName;
  Pointer<Char>? _valuesName;
  Pointer<Char>? _indicesName;
  Pointer<Pointer<Char>>? _inputNames;
  Pointer<Pointer<Char>>? _outputNames;
  bool _closed = false;

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    await _session.release();
    for (final name in [_inputName, _valuesName, _indicesName]) {
      if (name != null) malloc.free(name);
    }
    _inputName = _valuesName = _indicesName = null;
    if (_inputNames case final names?) {
      calloc.free(names);
      _inputNames = null;
    }
    if (_outputNames case final names?) {
      calloc.free(names);
      _outputNames = null;
    }
  }

  T run<T>(
    Pointer<c.OrtValue> input,
    T Function(Float32List values, Int64List indices) read,
  ) {
    return using((arena) {
      final inputs = arena<_Value>()..value = input;
      final outputs = arena<_Value>(2);
      outputs[0] = nullptr;
      outputs[1] = nullptr;
      try {
        OrtStatus.checkOrtStatus(
          _run(
            _sessionPtr,
            nullptr,
            _inputNames!,
            inputs,
            1,
            _outputNames!,
            2,
            outputs,
          ),
        );
        final values = _readFloat(outputs[0], arena);
        final indices = _readInt64(outputs[1], arena);
        if (values.count != indices.count) {
          throw const FormatException('TopK 输出长度不一致');
        }
        return read(
          values.data.asTypedList(values.count),
          indices.data.asTypedList(indices.count),
        );
      } finally {
        if (outputs[0] != nullptr) _releaseValue(outputs[0]);
        if (outputs[1] != nullptr) _releaseValue(outputs[1]);
      }
    });
  }

  /// Runs TopK on an in-memory [steps] x [vocab] float tensor. Used by the
  /// model-level regression test and available for offline diagnostics.
  T runFloats<T>(
    Float32List input,
    int steps,
    int vocab,
    T Function(Float32List values, Int64List indices) read,
  ) {
    return using((arena) {
      final dims = arena<Int64>(3)..asTypedList(3).setAll(0, [1, steps, vocab]);
      final value = arena<_Value>();
      final createTensor = OrtEnv.instance.ortApiPtr.ref.CreateTensorAsOrtValue
          .asFunction<_CreateTensorFn>();
      OrtStatus.checkOrtStatus(
        createTensor(
          OrtAllocator.instance.ptr,
          dims,
          3,
          ONNXTensorElementDataType.float.value,
          value,
        ),
      );
      try {
        final data = arena<Pointer<Void>>();
        OrtStatus.checkOrtStatus(_tensorData(value.value, data));
        data.value.cast<Float>().asTypedList(input.length).setAll(0, input);
        return run(value.value, read);
      } finally {
        _releaseValue(value.value);
      }
    });
  }

  ({Pointer<Float> data, int count}) _readFloat(
    Pointer<c.OrtValue> value,
    Arena arena,
  ) {
    final info = arena<_Shape>();
    OrtStatus.checkOrtStatus(_getShape(value, info));
    try {
      final count = arena<Size>();
      OrtStatus.checkOrtStatus(_getShapeCount(info.value, count));
      final data = arena<Pointer<Void>>();
      OrtStatus.checkOrtStatus(_tensorData(value, data));
      return (data: data.value.cast<Float>(), count: count.value);
    } finally {
      _releaseShape(info.value);
    }
  }

  ({Pointer<Int64> data, int count}) _readInt64(
    Pointer<c.OrtValue> value,
    Arena arena,
  ) {
    final info = arena<_Shape>();
    OrtStatus.checkOrtStatus(_getShape(value, info));
    try {
      final count = arena<Size>();
      OrtStatus.checkOrtStatus(_getShapeCount(info.value, count));
      final data = arena<Pointer<Void>>();
      OrtStatus.checkOrtStatus(_tensorData(value, data));
      return (data: data.value.cast<Int64>(), count: count.value);
    } finally {
      _releaseShape(info.value);
    }
  }
}
