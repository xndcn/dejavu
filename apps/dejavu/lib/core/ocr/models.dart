import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';

enum OcrModel {
  tiny('Tiny', [
    ModelAsset(
      'det',
      'onnx',
      '2ba1506c0380b8f0b03dd142459aac66d4421f6c',
      1780590,
      '193bab7a04fca699a6c82e6abb5b81bdb28177f0abd4062552b04908dafb19f8',
    ),
    ModelAsset(
      'rec',
      'onnx',
      '2612ab37152ae0a677521bae4e1e3d4fb4cf7c30',
      4462639,
      '9ef676d6ed3c88256a2d92c640c44f25b0c40947e111b14b8be8f594091563e6',
    ),
    ModelAsset(
      'rec',
      'yml',
      '2612ab37152ae0a677521bae4e1e3d4fb4cf7c30',
      55571,
      '66170210bad538e83fff3c4a3867e547d6bf20b50d64b20347c4b913f3034ea1',
    ),
  ]),
  small('Small', [
    ModelAsset(
      'det',
      'onnx',
      '28fe5895c24fd108c19eb3e8479f4ab385fbfc62',
      9880512,
      'd73e0058b7a8086bbd57f3d10b8bcd4ff95363f67e06e2762b5e814fe9c9410e',
    ),
    ModelAsset(
      'rec',
      'onnx',
      'b8f84f0b80c529de40b4fbb3544b84fa7233a513',
      21159378,
      '5435fd747c9e0efe15a96d0b378d5bd157e9492ed8fd80edf08f30d02fa24634',
    ),
    ModelAsset(
      'rec',
      'yml',
      'b8f84f0b80c529de40b4fbb3544b84fa7233a513',
      150579,
      'ab078671bb49f06228eadccd34f1bb501e157f7a047095ffb943ba81512c77d1',
    ),
  ]);

  const OcrModel(this.label, this.assets);
  final String label;
  final List<ModelAsset> assets;
  // Bump when preprocessing or weights change.
  String get archiveId => 'pp-ocrv6-$name-v1';
  int get bytes => assets.fold(0, (n, a) => n + a.bytes);
}

class ModelAsset {
  const ModelAsset(this.role, this.ext, this.revision, this.bytes, this.digest);
  final String role, ext, revision, digest;
  final int bytes;
  String url(OcrModel model) =>
      'https://huggingface.co/PaddlePaddle/PP-OCRv6_${model.name}_${role}_onnx/resolve/$revision/inference.$ext';
  String mirror(OcrModel model) =>
      'https://modelscope.cn/models/PaddlePaddle/PP-OCRv6_${model.name}_${role}_onnx/resolve/master/inference.$ext';
  File file(Directory dir) => File('${dir.path}/$role.$ext');
  Future<bool> valid(File file) async {
    if (!await file.exists() || await file.length() != bytes) return false;
    return Isolate.run(
      () async =>
          (await sha256.bind(file.openRead()).first).toString() == digest,
    );
  }
}

/// Use an independent client. Model hosts must never receive forum cookies,
/// forum referers or credentials configured for a language model.
class OcrModelStore {
  OcrModelStore(this.root, {Dio? client})
    : _client =
          client ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 20),
              receiveTimeout: const Duration(seconds: 60),
            ),
          );
  final Directory root;
  final Dio _client;
  void close() => _client.close(force: true);
  Directory directory(OcrModel model) =>
      Directory('${root.path}/${model.name}');
  Future<bool> verified(OcrModel model) async {
    final dir = directory(model);
    for (final a in model.assets) {
      if (!await a.valid(a.file(dir))) return false;
    }
    return true;
  }

  Future<void> _fetch(
    String url,
    File file,
    int expected,
    CancelToken token,
    void Function(int) report,
  ) async {
    final response = await _client.get<ResponseBody>(
      url,
      options: Options(
        responseType: ResponseType.stream,
        receiveDataWhenStatusError: false,
      ),
      cancelToken: token,
    );
    var received = 0;
    final sink = file.openWrite();
    try {
      await sink.addStream(
        response.data!.stream.map((chunk) {
          received += chunk.length;
          if (received > expected) throw const FormatException('模型体积异常');
          report(received);
          return chunk;
        }),
      );
    } finally {
      await sink.close();
    }
    if (received < expected) throw const HttpException('模型下载中断');
  }

  Future<void> install(
    OcrModel model,
    CancelToken token,
    void Function(double) onProgress,
  ) async {
    final dir = directory(model);
    final stage = Directory('${dir.path}.download');
    await stage.create(recursive: true);
    try {
      var done = 0;
      for (final a in model.assets) {
        if (token.isCancelled) return;
        final f = a.file(stage);
        if (!await a.valid(f)) {
          void report(int n) => onProgress((done + n) / model.bytes);
          try {
            try {
              await _fetch(a.url(model), f, a.bytes, token, report);
            } on Exception catch (e) {
              // A streamed response can still fail after the headers arrived.
              // Only retry transport errors, never disk or integrity errors.
              final interrupted =
                  e is DioException ||
                  e is SocketException ||
                  e is HttpException ||
                  e is TlsException;
              if (token.isCancelled || !interrupted) rethrow;
              await _fetch(a.mirror(model), f, a.bytes, token, report);
            }
            if (!await a.valid(f)) throw const FormatException('模型文件未通过校验');
          } on Exception {
            // Do not strand an inaccessible partial file after cancellation.
            if (await f.exists()) await f.delete();
            if (token.isCancelled) return;
            rethrow;
          }
        }
        done += a.bytes;
        onProgress(done / model.bytes);
      }
      if (token.isCancelled) return;
      if (await dir.exists()) await dir.delete(recursive: true);
      await stage.rename(dir.path);
    } finally {
      if (token.isCancelled && await stage.exists()) {
        await stage.delete(recursive: true);
      }
    }
  }

  Future<void> remove(OcrModel model) async {
    final dir = directory(model);
    for (final d in [dir, Directory('${dir.path}.download')]) {
      if (await d.exists()) await d.delete(recursive: true);
    }
  }
}
