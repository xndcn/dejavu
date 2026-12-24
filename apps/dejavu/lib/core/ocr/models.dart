import 'dart:io';

import 'package:dio/dio.dart';

import '../model_store.dart';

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
}

/// Recognition models, stored and downloaded by the shared [ModelStore].
class OcrModelStore {
  OcrModelStore(Directory root, {Dio? client})
    : _store = ModelStore(root, client: client);
  final ModelStore _store;

  static ModelBundle _bundle(OcrModel model) => ModelBundle(model.name, [
    for (final asset in model.assets)
      ModelFile(
        name: '${asset.role}.${asset.ext}',
        url: asset.url(model),
        mirror: asset.mirror(model),
        bytes: asset.bytes,
        digest: asset.digest,
      ),
  ]);

  void close() => _store.close();
  Directory directory(OcrModel model) => _store.directory(_bundle(model));
  Future<bool> verified(OcrModel model) => _store.verified(_bundle(model));
  Future<void> install(
    OcrModel model,
    CancelToken token,
    void Function(double) onProgress,
  ) => _store.install(_bundle(model), token, onProgress);
  Future<void> remove(OcrModel model) => _store.remove(_bundle(model));
}
