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

/// One float input and one float output. All native views are consumed within
/// the callback, before the tensor is released. Never cross an isolate boundary.
class OcrSession {
  OcrSession(File file, OrtSessionOptions options)
    : _session = OrtSession.fromFile(file, options);
  final OrtSession _session;
  Future<void> close() => _session.release();

  T run<T>(
    Float32List pixels,
    int width,
    int height,
    T Function(Float32List) read,
  ) {
    final api = OrtEnv.instance.ortApiPtr.ref;
    return using((arena) {
      final dims = arena<Int64>(4)
        ..asTypedList(4).setAll(0, [1, 3, height, width]);
      final input = arena<_Value>(), output = arena<_Value>();
      final names = arena<Pointer<Char>>(2);
      names[0] = _session.inputNames.single
          .toNativeUtf8(allocator: arena)
          .cast();
      names[1] = _session.outputNames.single
          .toNativeUtf8(allocator: arena)
          .cast();
      final data = arena<Pointer<Void>>();
      final check = OrtStatus.checkOrtStatus;
      final tensorData =
          api.GetTensorMutableData.asFunction<
            c.OrtStatusPtr Function(_Value, Pointer<Pointer<Void>>)
          >();
      final free = api.ReleaseValue.asFunction<void Function(_Value)>();
      check(
        api.CreateTensorAsOrtValue.asFunction<
          c.OrtStatusPtr Function(
            Pointer<c.OrtAllocator>,
            Pointer<Int64>,
            int,
            int,
            Pointer<_Value>,
          )
        >()(
          OrtAllocator.instance.ptr,
          dims,
          4,
          ONNXTensorElementDataType.float.value,
          input,
        ),
      );
      try {
        check(tensorData(input.value, data));
        data.value
            .cast<Float>()
            .asTypedList(width * height * 3)
            .setAll(0, pixels);
        check(
          api.Run.asFunction<
            c.OrtStatusPtr Function(
              Pointer<c.OrtSession>,
              Pointer<c.OrtRunOptions>,
              Pointer<Pointer<Char>>,
              Pointer<_Value>,
              int,
              Pointer<Pointer<Char>>,
              int,
              Pointer<_Value>,
            )
          >()(
            Pointer.fromAddress(_session.address),
            nullptr,
            names,
            input,
            1,
            names + 1,
            1,
            output,
          ),
        );
        final info = arena<_Shape>();
        check(
          api.GetTensorTypeAndShape.asFunction<
            c.OrtStatusPtr Function(_Value, Pointer<_Shape>)
          >()(output.value, info),
        );
        try {
          final count = arena<Size>();
          check(
            api.GetTensorShapeElementCount.asFunction<
              c.OrtStatusPtr Function(_Shape, Pointer<Size>)
            >()(info.value, count),
          );
          check(tensorData(output.value, data));
          return read(data.value.cast<Float>().asTypedList(count.value));
        } finally {
          api.ReleaseTensorTypeAndShapeInfo.asFunction<void Function(_Shape)>()(
            info.value,
          );
        }
      } finally {
        if (output.value != nullptr) free(output.value);
        free(input.value);
      }
    });
  }
}
