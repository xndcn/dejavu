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
        data.value
            .cast<Float>()
            .asTypedList(width * height * 3)
            .setAll(0, pixels);
        OrtStatus.checkOrtStatus(
          _run(_sessionPtr, nullptr, _names!, input, 1, _names! + 1, 1, output),
        );
        final info = arena<_Shape>();
        OrtStatus.checkOrtStatus(_getShape(output.value, info));
        try {
          final count = arena<Size>();
          OrtStatus.checkOrtStatus(_getShapeCount(info.value, count));
          OrtStatus.checkOrtStatus(_tensorData(output.value, data));
          return read(data.value.cast<Float>().asTypedList(count.value));
        } finally {
          _releaseShape(info.value);
        }
      } finally {
        if (output.value != nullptr) _releaseValue(output.value);
        _releaseValue(input.value);
      }
    });
  }
}
