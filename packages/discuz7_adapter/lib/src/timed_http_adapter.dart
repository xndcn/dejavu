import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:dio/io.dart';

import 'http_timing.dart';
import 'timed_connection.dart';

/// Each Dio keeps its own client, cookies, compression and idle timeout.
/// The zone only associates observations with the initiating request.
final class TimedHttpAdapter extends IOHttpClientAdapter {
  TimedHttpAdapter({required HttpClient Function() client})
    : super(createHttpClient: () => _Client(client()));

  static final _key = Object();

  static Future<T> observe<T>(
    HttpTiming? timing,
    Future<T> Function() action,
  ) => timing == null ? action() : runZoned(action, zoneValues: {_key: timing});

  static HttpTiming? get _current => Zone.current[_key] as HttpTiming?;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final timing = _current;
    final body = await super.fetch(options, requestStream, cancelFuture);
    timing?.response();
    timing?.recordHeaders(
      body.headers,
      options,
      body.extra[HttpClientAdapter.extraKeyHttpVersion],
    );
    return body;
  }
}

final class _Client implements HttpClient {
  _Client(this._inner) : _native = HttpOverrides.current == null {
    // Never replace a custom client's transport (including test doubles).
    if (_native) _inner.connectionFactory = _connect;
  }
  final HttpClient _inner;
  final bool _native;

  static Future<ConnectionTask<Socket>> _connect(
    Uri uri,
    String? proxyHost,
    int? proxyPort,
  ) async {
    if (uri.scheme != 'https' && uri.scheme != 'http') {
      throw const HttpException('Unsupported scheme');
    }
    final timing = TimedHttpAdapter._current?.current;
    if (proxyHost != null) {
      timing?.fresh(proxy: true, lookup: false);
      // HttpClient performs CONNECT and TLS on an HTTPS proxy route.
      return Socket.startConnect(proxyHost, proxyPort!);
    }
    if (timing == null) {
      return uri.scheme == 'https'
          ? SecureSocket.startConnect(uri.host, uri.port)
          : Socket.startConnect(uri.host, uri.port);
    }
    return TimedConnection(uri, timing).start();
  }

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async {
    final hop = TimedHttpAdapter._current?.beginOpen();
    if (hop != null && _native) {
      hop.poolIdleTimeoutMs = _inner.idleTimeout.inMilliseconds;
    }
    final request = await _inner.openUrl(method, url);
    hop?.opened(
      _native ? request.connectionInfo : null,
      canDetectReuse: _native,
    );
    return request;
  }

  @override
  void close({bool force = false}) => _inner.close(force: force);
  @override
  Duration? get connectionTimeout => _inner.connectionTimeout;
  @override
  set connectionTimeout(Duration? value) => _inner.connectionTimeout = value;
  @override
  Duration get idleTimeout => _inner.idleTimeout;
  @override
  set idleTimeout(Duration value) => _inner.idleTimeout = value;
  @override
  int? get maxConnectionsPerHost => _inner.maxConnectionsPerHost;
  @override
  set maxConnectionsPerHost(int? value) => _inner.maxConnectionsPerHost = value;
  @override
  bool get autoUncompress => _inner.autoUncompress;
  @override
  set autoUncompress(bool value) => _inner.autoUncompress = value;
  @override
  String? get userAgent => _inner.userAgent;
  @override
  set userAgent(String? value) => _inner.userAgent = value;
  @override
  set authenticate(Future<bool> Function(Uri, String, String?)? f) =>
      _inner.authenticate = f;
  @override
  set authenticateProxy(
    Future<bool> Function(String, int, String, String?)? f,
  ) => _inner.authenticateProxy = f;
  @override
  void addCredentials(
    Uri url,
    String realm,
    HttpClientCredentials credentials,
  ) => _inner.addCredentials(url, realm, credentials);
  @override
  void addProxyCredentials(
    String host,
    int port,
    String realm,
    HttpClientCredentials credentials,
  ) => _inner.addProxyCredentials(host, port, realm, credentials);
  @override
  set connectionFactory(
    Future<ConnectionTask<Socket>> Function(Uri, String?, int?)? f,
  ) => _inner.connectionFactory = f;
  @override
  set findProxy(String Function(Uri)? f) => _inner.findProxy = f;
  @override
  set badCertificateCallback(bool Function(X509Certificate, String, int)? f) =>
      _inner.badCertificateCallback = f;
  @override
  set keyLog(dynamic Function(String)? f) => _inner.keyLog = f;
  @override
  Future<HttpClientRequest> open(
    String method,
    String host,
    int port,
    String path,
  ) => _inner.open(method, host, port, path);
  @override
  Future<HttpClientRequest> get(String host, int port, String path) =>
      _inner.get(host, port, path);
  @override
  Future<HttpClientRequest> getUrl(Uri url) => _inner.getUrl(url);
  @override
  Future<HttpClientRequest> post(String host, int port, String path) =>
      _inner.post(host, port, path);
  @override
  Future<HttpClientRequest> postUrl(Uri url) => _inner.postUrl(url);
  @override
  Future<HttpClientRequest> put(String host, int port, String path) =>
      _inner.put(host, port, path);
  @override
  Future<HttpClientRequest> putUrl(Uri url) => _inner.putUrl(url);
  @override
  Future<HttpClientRequest> delete(String host, int port, String path) =>
      _inner.delete(host, port, path);
  @override
  Future<HttpClientRequest> deleteUrl(Uri url) => _inner.deleteUrl(url);
  @override
  Future<HttpClientRequest> patch(String host, int port, String path) =>
      _inner.patch(host, port, path);
  @override
  Future<HttpClientRequest> patchUrl(Uri url) => _inner.patchUrl(url);
  @override
  Future<HttpClientRequest> head(String host, int port, String path) =>
      _inner.head(host, port, path);
  @override
  Future<HttpClientRequest> headUrl(Uri url) => _inner.headUrl(url);
}
