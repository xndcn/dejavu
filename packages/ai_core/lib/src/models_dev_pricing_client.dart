import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

import 'llm_provider.dart';
import 'model_pricing.dart';
import 'progress.dart';

/// A user-initiated refresh. Never send credentials, model IDs or forum data.
final class ModelsDevPricingClient {
  const ModelsDevPricingClient({
    this.client,
    this.primaryTimeout = const Duration(seconds: 8),
    this.mirrorTimeout = const Duration(seconds: 12),
  });
  final http.Client? client;
  final Duration primaryTimeout, mirrorTimeout;
  static final _primary = Uri.https('models.dev', '/api.json');
  static const _registry = 'registry.npmmirror.com';
  static const _package = '@opencode-ai/models';
  static const _mb = 1024 * 1024;

  Future<ModelsDevCatalog> fetch({
    LlmCancelToken? cancelToken,
    ProgressCallback? onProgress,
  }) async {
    final token = cancelToken ?? LlmCancelToken();
    final transport = client ?? http.Client();
    void stage(String title, int step, int count) {
      _check(token);
      onProgress?.call(
        AiStageProgress(
          title: title,
          stepIndex: step,
          totalSteps: count,
          fraction: (step - 1) / count,
        ),
      );
    }

    try {
      try {
        stage('获取价格目录', 1, 2);
        final bytes = await _get(
          transport,
          _primary,
          token,
          primaryTimeout,
          24 * _mb,
        );
        stage('解析价格目录', 2, 2);
        final catalog = await cancellablePricingRequest(
          token,
          () => _parsePrimary(bytes),
        );
        if (catalog.entries.isNotEmpty) return catalog;
      } on LlmCancelledException {
        rethrow;
      } on Exception {
        // Timeouts, HTTP failures and unusable responses can use the SDK copy.
      }
      stage('查询国内镜像版本', 1, 3);
      final metadata = await _get(
        transport,
        Uri.https(_registry, '/$_package/latest'),
        token,
        mirrorTimeout,
        128 * 1024,
      );
      final release = _release(metadata);
      stage('从国内镜像下载目录', 2, 3);
      final url = Uri.https(
        _registry,
        '/$_package/-/models-${release.version}.tgz',
      );
      final archive = await _get(
        transport,
        url,
        token,
        mirrorTimeout,
        6 * _mb,
        allowCdn: true,
      );
      stage('校验并解析镜像', 3, 3);
      return await cancellablePricingRequest(
        token,
        () => _parsePackage(archive, release),
      );
    } on LlmCancelledException {
      rethrow;
    } catch (_) {
      _check(token);
      throw const LlmOtherException('价格目录更新失败，请稍后重试');
    } finally {
      if (client == null) transport.close();
    }
  }

  static void _check(LlmCancelToken token) {
    if (token.isCancelled) throw const LlmCancelledException();
  }

  static Future<Uint8List> _get(
    http.Client client,
    Uri url,
    LlmCancelToken token,
    Duration timeout,
    int limit, {
    bool allowCdn = false,
  }) async {
    final stop = Completer<void>();
    void abort() {
      if (!stop.isCompleted) stop.complete();
    }

    Future<Uint8List> read() async {
      var target = url;
      for (var hop = 0; hop < 3; hop++) {
        _check(token);
        final request = http.AbortableRequest(
          'GET',
          target,
          abortTrigger: stop.future,
        )..followRedirects = false;
        final response = await client.send(request);
        if (allowCdn &&
            const {301, 302, 303, 307, 308}.contains(response.statusCode)) {
          await response.stream.listen(null).cancel();
          final next = target.resolve(response.headers['location'] ?? '');
          if (next.scheme != 'https' ||
              next.port != 443 ||
              next.userInfo.isNotEmpty ||
              !{_registry, 'cdn.npmmirror.com'}.contains(next.host) ||
              next == target) {
            throw const FormatException();
          }
          target = next;
          continue;
        }
        if (response.statusCode != 200 ||
            (response.contentLength ?? 0) > limit) {
          await response.stream.listen(null).cancel();
          throw const FormatException();
        }
        return _bounded(response.stream, limit);
      }
      throw const FormatException();
    }

    try {
      return await cancellablePricingRequest(
        token,
        () => read().timeout(timeout),
        abort: abort,
      );
    } finally {
      abort();
    }
  }

  static Future<Uint8List> _bounded(Stream<List<int>> stream, int max) async {
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in stream) {
      if (bytes.length + chunk.length > max) throw const FormatException();
      bytes.add(chunk);
    }
    return bytes.takeBytes();
  }

  static Future<ModelsDevCatalog> _parsePrimary(Uint8List bytes) =>
      Isolate.run(() {
        final data = jsonDecode(utf8.decode(bytes));
        if (data is! Map<String, dynamic>) throw const FormatException();
        return ModelsDevCatalog.fromJson(data);
      });

  static _Release _release(Uint8List bytes) {
    if (jsonDecode(utf8.decode(bytes)) case {
      'name': _package,
      'version': final String version,
      'dist': {'integrity': final String integrity},
    }) {
      if (RegExp(r'^\d+\.\d+\.\d+$').hasMatch(version) &&
          RegExp(r'^sha512-[A-Za-z0-9+/]{86}==$').hasMatch(integrity)) {
        return (version: version, integrity: integrity);
      }
    }
    throw const FormatException();
  }

  static Future<ModelsDevCatalog> _parsePackage(
    Uint8List bytes,
    _Release release,
  ) => Isolate.run(() async {
    if ('sha512-${base64Encode(sha512.convert(bytes).bytes)}' !=
        release.integrity) {
      throw const FormatException();
    }
    final tar = await _bounded(
      gzip.decoder.bind(Stream.value(bytes)),
      32 * _mb,
    );
    final files = TarDecoder().decodeBytes(tar, verify: true);
    String read(String name) {
      final file = files.singleWhere((entry) => entry.name == 'package/$name');
      if (!file.isFile || file.isSymbolicLink || file.isHardLink) {
        throw const FormatException();
      }
      return utf8.decode(file.content);
    }

    final manifest = jsonDecode(read('package.json')) as Map<String, dynamic>;
    if (manifest['name'] != _package ||
        manifest['version'] != release.version) {
      throw const FormatException();
    }
    // The SDK generator emits one JSON string literal. Decode only that
    // literal and its JSON contents. No JavaScript is evaluated or installed.
    final source = read('dist/snapshot.js');
    const marker = 'JSON.parse(';
    final start = source.indexOf(marker);
    final end = source.indexOf('\n', start + marker.length);
    if (start < 0 || end < 0) throw const FormatException();
    final line = source.substring(start + marker.length, end).trimRight();
    final close = line.endsWith(');') ? 2 : 1;
    if (!line.endsWith(')') && !line.endsWith(');')) {
      throw const FormatException();
    }
    final payload =
        jsonDecode(line.substring(0, line.length - close)) as String;
    final data = jsonDecode(payload) as Map<String, dynamic>;
    final generated = RegExp(
      r'export const generatedAt = "([^"]+)"',
    ).firstMatch(source);
    final time = DateTime.parse(generated![1]!).millisecondsSinceEpoch;
    final catalog = ModelsDevCatalog.fromJson(
      data['providers'] as Map<String, dynamic>,
      snapshotAtMs: time,
    );
    if (catalog.entries.isEmpty) throw const FormatException();
    return catalog;
  });
}

typedef _Release = ({String version, String integrity});
