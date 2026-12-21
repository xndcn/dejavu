import 'dart:io';

import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';
import 'package:dio_cookie_manager/dio_cookie_manager.dart';

import 'timed_http_adapter.dart';
import 'transport_routes.dart';

/// Fixed desktop browser User-Agent shared across login, lists, threads, and future WebView.
const String kDiscuzDesktopUserAgent =
    'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 '
    '(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';

typedef HttpClientFactory = Dio Function(CookieJar cookieJar, Uri baseUri);

/// Default [Dio] factory disabling auto-decompression so `onReceiveProgress`
/// reports exact compressed network transfer bytes matching `Content-Length`.
Dio createDefaultDiscuzDio(
  CookieJar cookieJar,
  Uri baseUri, {
  TransportRoutes? routes,
}) {
  final dio = Dio(
    BaseOptions(
      baseUrl: baseUri.toString(),
      connectTimeout: const Duration(seconds: 10),
      sendTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 20),
      responseType: ResponseType.bytes,
      followRedirects: true,
      maxRedirects: 5,
      validateStatus: (_) => true,
      headers: <String, Object>{
        HttpHeaders.userAgentHeader: kDiscuzDesktopUserAgent,
        HttpHeaders.acceptEncodingHeader: 'gzip',
      },
    ),
  );
  dio.httpClientAdapter = TimedHttpAdapter(
    routes: routes,
    client: () {
      final client = HttpClient();
      client.autoUncompress = false;
      return client;
    },
  );
  dio.interceptors.add(_DiscuzCookieManager(cookieJar));
  return dio;
}

/// Probes authenticate with the current jar. Ignore Set-Cookie on their
/// responses, including redirects, so inspection cannot mutate the session.
final class _DiscuzCookieManager extends CookieManager {
  _DiscuzCookieManager(super.cookieJar);
  @override
  Future<void> saveCookies(Response<dynamic> response) async {
    if (response.requestOptions.extra['debugProbe'] != true) {
      await super.saveCookies(response);
    }
  }
}

/// Hardens permissions on a Linux/Unix cookie storage directory (`0700` dir / `0600` files).
class RestrictedFileStorage extends FileStorage {
  RestrictedFileStorage([super.dir]);

  @override
  Future<void> init(bool persistSession, bool ignoreExpires) async {
    await super.init(persistSession, ignoreExpires);
    await _chmodIfUnix(dir, '700');
  }

  @override
  Future<void> write(String key, String value) async {
    await super.write(key, value);
    if (dir != null) {
      await _chmodIfUnix('$dir/$key', '600');
    }
  }

  Future<void> _chmodIfUnix(String? path, String mode) async {
    if (path == null || Platform.isWindows) return;
    try {
      await Process.run('chmod', <String>[mode, path]);
    } catch (_) {
      // Best-effort permission tightening on non-standard environments.
    }
  }
}
