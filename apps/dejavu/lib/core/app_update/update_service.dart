import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:path/path.dart' as p;

import 'release.dart';

class VerificationFailure implements Exception {
  const VerificationFailure(this.reason);
  final String reason;
}

typedef DownloadProgress = ({
  int receivedBytes,
  int totalBytes,
  double bytesPerSecond,
});
typedef VerifiedApk = ({File file, String sha256});

Future<String> _fileHash(String path) => Isolate.run(
  () async => (await sha256.bind(File(path).openRead()).single).toString(),
);

class UpdateService {
  UpdateService({
    required this.dio,
    required this.cacheDir,
    required this.currentVersion,
  });
  final Dio dio;
  final Future<Directory> Function() cacheDir;
  final String currentVersion;

  static const latestUrl =
      'https://api.github.com/repos/xndcn/dejavu/releases/latest';

  Future<({AppRelease? release, String? etag})> latest({
    AppRelease? cached,
    String? etag,
  }) async {
    final response = await dio.get<Map<String, dynamic>>(
      latestUrl,
      options: Options(
        followRedirects: false,
        validateStatus: (code) => code == 200 || code == 304,
        headers: {
          'Accept': 'application/vnd.github+json',
          'User-Agent': 'Dejavu/$currentVersion',
          if (cached != null && etag != null) 'If-None-Match': etag,
        },
      ),
    );
    if (response.statusCode == 304) {
      if (cached == null || etag == null) throw const FormatException();
      return (release: cached, etag: response.headers.value('etag') ?? etag);
    }
    final data = response.data;
    if (data == null || data['tag_name'] is! String) {
      throw const FormatException();
    }
    final release = AppRelease.parse(data);
    return (
      release: release,
      etag: release == null ? null : response.headers.value('etag'),
    );
  }

  Future<Directory> _directory() async =>
      Directory(p.join((await cacheDir()).path, 'updates'));

  Stream<File> _files() async* {
    final dir = await _directory();
    if (!await dir.exists()) return;
    await for (final entry in dir.list(followLinks: false)) {
      if (entry is File &&
          (entry.path.endsWith('.apk') || entry.path.endsWith('.part'))) {
        yield entry;
      }
    }
  }

  Future<int> inspectUpdateCacheBytes() async {
    var total = 0;
    await for (final file in _files()) {
      total += await file.length();
    }
    return total;
  }

  Future<void> clearUpdateCache() async {
    await for (final file in _files()) {
      await file.delete();
    }
  }

  Future<String> _expected(
    AppRelease release,
    ReleaseAsset apk,
    CancelToken cancel,
  ) async {
    if (apk.digest case final digest?) return digest;
    final sums = release.assets
        .where((a) => a.name == 'SHA256SUMS')
        .firstOrNull;
    if (sums != null && sums.size <= 1024 * 1024) {
      try {
        final response = await dio.get<String>(
          sums.url.toString(),
          options: Options(responseType: ResponseType.plain),
          cancelToken: cancel,
        );
        final digest = checksumFor(response.data ?? '', apk.name);
        if (digest != null) return digest;
      } on DioException {
        if (cancel.isCancelled) rethrow;
      }
    }
    throw const VerificationFailure('无法获取官方 SHA-256 摘要，已阻止安装。');
  }

  Future<VerifiedApk> download({
    required AppRelease release,
    required ReleaseAsset apk,
    required CancelToken cancel,
    required void Function(DownloadProgress) onProgress,
    required void Function(String) onVerifying,
  }) async {
    final dir = await (await _directory()).create(recursive: true);
    final target = File(p.join(dir.path, apk.name));
    final partial = File('${target.path}.part');
    if (await target.exists()) await target.delete();
    try {
      final expected = await _expected(release, apk, cancel);
      final response = await dio.get<ResponseBody>(
        apk.url.toString(),
        options: Options(responseType: ResponseType.stream),
        cancelToken: cancel,
      );
      final timer = Stopwatch()..start();
      var received = 0;
      var last = -150;
      const incomplete = VerificationFailure('安装包下载不完整，已自动删除临时文件。');
      final output = await partial.open(mode: FileMode.write);
      try {
        await for (final bytes in response.data!.stream) {
          received += bytes.length;
          if (received > apk.size) {
            throw const VerificationFailure('安装包长度异常，已自动删除损坏文件。');
          }
          await output.writeFrom(bytes);
          final ms = timer.elapsedMilliseconds;
          if (ms - last >= 150 || received == apk.size) {
            last = ms;
            onProgress((
              receivedBytes: received,
              totalBytes: apk.size,
              bytesPerSecond:
                  received * 1000000 / (timer.elapsedMicroseconds + 1),
            ));
          }
        }
      } on Exception catch (error) {
        // A short HTTP body can terminate normally or signal an error.
        if (cancel.isCancelled) throw cancel.cancelError!;
        if (received < apk.size &&
            (error is HttpException ||
                error is SocketException ||
                error is DioException)) {
          throw incomplete;
        }
        rethrow;
      } finally {
        await output.close();
      }
      if (cancel.isCancelled) throw cancel.cancelError!;
      if (received != apk.size) throw incomplete;
      onVerifying(expected);
      if (await _fileHash(partial.path) != expected) {
        throw const VerificationFailure('SHA-256 不匹配，已自动删除损坏文件。');
      }
      if (cancel.isCancelled) throw cancel.cancelError!;
      return (file: await partial.rename(target.path), sha256: expected);
    } finally {
      if (await partial.exists()) await partial.delete();
    }
  }
}
