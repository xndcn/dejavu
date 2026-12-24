import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';

/// One file of an on-device model, pinned by size and SHA-256.
class ModelFile {
  const ModelFile({
    required this.name,
    required this.url,
    required this.mirror,
    required this.bytes,
    required this.digest,
  });
  final String name, url, mirror, digest;
  final int bytes;
  File inside(Directory dir) => File('${dir.path}/$name');
  Future<bool> valid(File file) async {
    if (!await file.exists() || await file.length() != bytes) return false;
    final expected = digest;
    return Isolate.run(
      () async =>
          (await sha256.bind(file.openRead()).first).toString() == expected,
    );
  }
}

/// Files that are only useful together. [name] is the directory name.
class ModelBundle {
  const ModelBundle(this.name, this.files);
  final String name;
  final List<ModelFile> files;
  int get bytes => files.fold(0, (sum, file) => sum + file.bytes);
}

/// Downloads, verifies and removes model bundles below [root].
///
/// Use an independent client. Model hosts must never receive forum cookies,
/// forum referers or credentials configured for a language model.
class ModelStore {
  ModelStore(this.root, {Dio? client})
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
  Directory directory(ModelBundle bundle) =>
      Directory('${root.path}/${bundle.name}');

  /// Checks presence and size only. Contents were verified before the bundle
  /// was moved into place, and hashing at every launch would be wasted work.
  Future<bool> present(ModelBundle bundle) async {
    final dir = directory(bundle);
    for (final entry in bundle.files) {
      final file = entry.inside(dir);
      if (!await file.exists() || await file.length() != entry.bytes) {
        return false;
      }
    }
    return true;
  }

  Future<bool> verified(ModelBundle bundle) async {
    final dir = directory(bundle);
    for (final entry in bundle.files) {
      if (!await entry.valid(entry.inside(dir))) return false;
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
    ModelBundle bundle,
    CancelToken token,
    void Function(double) onProgress,
  ) async {
    final dir = directory(bundle);
    final stage = Directory('${dir.path}.download');
    await stage.create(recursive: true);
    try {
      var done = 0;
      for (final entry in bundle.files) {
        if (token.isCancelled) return;
        final f = entry.inside(stage);
        if (!await entry.valid(f)) {
          void report(int n) => onProgress((done + n) / bundle.bytes);
          try {
            try {
              await _fetch(entry.url, f, entry.bytes, token, report);
            } on Exception catch (e) {
              // A streamed response can still fail after the headers arrived.
              // Only retry transport errors, never disk or integrity errors.
              final interrupted =
                  e is DioException ||
                  e is SocketException ||
                  e is HttpException ||
                  e is TlsException;
              if (token.isCancelled || !interrupted) rethrow;
              await _fetch(entry.mirror, f, entry.bytes, token, report);
            }
            if (!await entry.valid(f)) {
              throw const FormatException('模型文件未通过校验');
            }
          } on Exception {
            // Do not strand an inaccessible partial file after cancellation.
            if (await f.exists()) await f.delete();
            if (token.isCancelled) return;
            rethrow;
          }
        }
        done += entry.bytes;
        onProgress(done / bundle.bytes);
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

  Future<void> remove(ModelBundle bundle) async {
    final dir = directory(bundle);
    for (final d in [dir, Directory('${dir.path}.download')]) {
      if (await d.exists()) await d.delete(recursive: true);
    }
  }
}
