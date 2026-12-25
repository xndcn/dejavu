import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:dio/io.dart';

import 'http_timing.dart';
import 'multiplex_pool.dart';
import 'request_timeouts.dart';
import 'transfer_watchdog.dart';
import 'transport_routes.dart';
import 'timed_connection.dart';

/// Each Dio keeps its own client, cookies, compression and idle timeout.
/// The zone only associates observations with the initiating request.
final class TimedHttpAdapter implements HttpClientAdapter {
  TimedHttpAdapter({
    required this.client,
    TransportRoutes? routes,
    Duration idle = const Duration(seconds: 15),
  }) : routes = routes ?? TransportRoutes(),
       _idle = idle;

  final HttpClient Function() client;
  final TransportRoutes routes;
  final Duration _idle;
  late final _h2 = MultiplexPool(routes, idle: _idle);
  IOHttpClientAdapter? _http1;
  _Client? _http1Client;
  int? _generation;
  bool _closed = false;

  IOHttpClientAdapter get _sdk {
    if (_closed) throw StateError('Closed HTTP adapter');
    if (_generation != routes.generation) {
      _http1?.close();
      _generation = routes.generation;
      _http1 = IOHttpClientAdapter(
        createHttpClient: () => _http1Client = _Client(client(), routes),
      );
    }
    return _http1!;
  }

  @override
  void close({bool force = false}) {
    _closed = true;
    _h2.close(force: force);
    _http1?.close(force: force);
  }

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
    if (_closed) throw StateError('Closed HTTP adapter');
    final generation = routes.generation;
    final origin = options.uri.origin;
    final policy = RequestTimeouts.fromExtra(options.extra);
    final deadline =
        RequestDeadline.fromExtra(options.extra) ??
        RequestDeadline(policy.overall);
    options.extra[RequestDeadline.extraKey] = deadline;
    _Handoff? fallback;
    final h2 = requestStream == null && MultiplexPool.eligible(options)
        ? await _h2.fetch(
            options,
            cancelFuture,
            timing,
            onHttp1: (socket) => fallback = _Handoff(options.uri, socket),
          )
        : null;
    late ResponseBody body;
    Future<ResponseBody> legacy(
      RequestOptions opts,
      Stream<Uint8List>? stream,
    ) {
      final peer = timing?.peerId;
      final headerBudget = routes.headerTimeoutMs(
        origin,
        peer,
        fallbackMs: math.max(
          1,
          (opts.receiveTimeout ?? const Duration(seconds: 20)).inMilliseconds,
        ),
      );
      final remaining = deadline.remainingMs;
      final budget = remaining <= 0 ? 1 : math.min(headerBudget, remaining);
      final cancel = Completer<void>();
      cancelFuture?.then((_) {
        if (!cancel.isCompleted) cancel.complete();
      });
      if (stream != null) {
        return _fetchWithBody(
          _sdk,
          opts,
          stream,
          cancel,
          policy: policy,
          deadline: deadline,
          proxied: () => _http1Client?.proxied ?? false,
        );
      }
      final future = _sdk.fetch(opts, stream, cancel.future);
      return future.timeout(
        Duration(milliseconds: math.max(1, budget)),
        onTimeout: () {
          if (!cancel.isCompleted) cancel.complete();
          unawaited(future.then<void>((_) {}, onError: (Object _) {}));
          final overall = deadline.expired;
          throw DioException.receiveTimeout(
            requestOptions: opts,
            timeout: overall
                ? policy.overall
                : Duration(milliseconds: headerBudget),
            error: HttpTimeout(
              overall
                  ? HttpTimeoutKind.overall
                  : HttpTimeoutKind.responseHeaders,
            ),
          );
        },
      );
    }

    void reportFailure(DioException error) {
      final kind = error.error is HttpTimeout
          ? (error.error! as HttpTimeout).kind
          : null;
      if (error.type == DioExceptionType.connectionTimeout) {
        for (final peer
            in timing?.current?.pendingPeers.toSet() ?? const <String>{}) {
          routes.report(
            origin,
            peer,
            generation,
            failed: true,
            reason: RouteFailure.connectTimeout,
          );
        }
      } else if (error.type == DioExceptionType.receiveTimeout &&
          kind != HttpTimeoutKind.overall &&
          timing?.peerId != null) {
        routes.report(
          origin,
          timing!.peerId!,
          generation,
          failed: true,
          reason: RouteFailure.transport,
        );
      }
    }

    try {
      if (options.cancelToken?.isCancelled == true) {
        throw options.cancelToken!.cancelError!;
      }
      body =
          h2 ??
          await (fallback == null
              ? legacy(options, requestStream)
              : runZoned(
                  () => legacy(options, requestStream),
                  zoneValues: {_Handoff.key: fallback},
                ));
    } on DioException catch (error) {
      reportFailure(error);
      rethrow;
    } finally {
      fallback?.socket?.destroy();
    }
    if (h2 != null &&
        options.followRedirects &&
        const {301, 302, 303, 307, 308}.contains(body.statusCode)) {
      final location = body.headers[HttpHeaders.locationHeader]?.firstOrNull;
      if (location != null) {
        final destination = options.uri.resolve(location);
        await body.stream.listen(null).cancel();
        if (destination.userInfo.isNotEmpty ||
            destination.scheme != 'https' ||
            destination.origin != origin ||
            options.maxRedirects < 1) {
          throw const HttpException('Invalid forum redirect');
        }
        final redirected = options.copyWith(
          path: destination.toString(),
          queryParameters: {},
          maxRedirects: options.maxRedirects - 1,
        );
        try {
          body = await legacy(redirected, null);
        } on DioException catch (error) {
          reportFailure(error);
          rethrow;
        }
        body.redirects = [
          RedirectRecord(h2.statusCode, 'GET', destination),
          ...?body.redirects,
        ];
      }
    }
    final peer = timing?.peerId;
    if (h2 == null &&
        options.method == 'GET' &&
        body.statusCode >= 200 &&
        body.statusCode < 300) {
      final length = int.tryParse(
        body.headers['content-length']?.firstOrNull ?? '',
      );
      if (peer != null) {
        timing!.onTransfer = (stalls, failed, stallTimeout) {
          final kind = timing.timeoutKind;
          // An overall request deadline does not prove the route is damaged.
          if (kind == HttpTimeoutKind.overall) return;
          routes.report(
            origin,
            peer,
            generation,
            failed: failed,
            stallsMs: stalls,
            stallTimeout: stallTimeout,
            reason: stallTimeout
                ? RouteFailure.stalled
                : RouteFailure.transport,
            firstByteMs: timing.responseWaitMs,
            transferMs: timing.responseWaitMs + (timing.bodyMs ?? 0),
            bytes: timing.receivedBytes,
            pop: timing.cdnPop,
            complete:
                !failed &&
                !stallTimeout &&
                timing.receivedBytes > 0 &&
                (length == null || length == timing.receivedBytes),
          );
        };
      }
      final idle = routes.idleTimeoutMs(
        origin,
        peer,
        fallbackMs: (options.receiveTimeout ?? const Duration(seconds: 20))
            .inMilliseconds,
        floorMs: policy.bodyIdleFloor.inMilliseconds,
      );
      if (idle > 0) {
        body.stream = _guardBody(
          body.stream,
          idle,
          policy: policy,
          deadline: deadline,
          onTimeout: (kind, timeout) {
            timing?.markTimeout(kind);
            return DioException.receiveTimeout(
              requestOptions: options,
              timeout: timeout,
              error: HttpTimeout(kind),
            );
          },
        );
      }
    }
    timing?.response();
    timing?.recordStatus(body.statusCode, body.headers);
    timing?.recordHeaders(
      body.headers,
      options,
      body.extra[HttpClientAdapter.extraKeyHttpVersion],
    );
    return body;
  }
}

/// Sends a request body with separate guards for each phase: no progress while
/// sending, waiting for the response headers, and the overall deadline.
/// Connecting keeps Dio's own `connectTimeout`. One shared budget would give
/// up on a large upload that is still moving.
Future<ResponseBody> _fetchWithBody(
  HttpClientAdapter sdk,
  RequestOptions options,
  Stream<Uint8List> body,
  Completer<void> cancel, {
  required RequestTimeouts policy,
  required RequestDeadline deadline,
  required bool Function() proxied,
}) {
  final result = Completer<ResponseBody>();
  Timer? phase;
  Timer? overall;

  void fail(HttpTimeoutKind kind, Duration timeout) {
    if (result.isCompleted) return;
    final error = HttpTimeout(kind);
    result.completeError(
      kind == HttpTimeoutKind.sendStall
          ? DioException.sendTimeout(
              requestOptions: options,
              timeout: timeout,
            ).copyWith(error: error)
          : DioException.receiveTimeout(
              requestOptions: options,
              timeout: timeout,
              error: error,
            ),
      StackTrace.current,
    );
    if (!cancel.isCompleted) cancel.complete();
  }

  void arm(HttpTimeoutKind kind, Duration timeout) {
    phase?.cancel();
    if (!result.isCompleted) phase = Timer(timeout, () => fail(kind, timeout));
  }

  // The SDK pauses this stream while the socket cannot take more bytes, so
  // each chunk pulled here is evidence that earlier ones have left.
  Stream<Uint8List> guarded() async* {
    var bytes = 0;
    arm(HttpTimeoutKind.sendStall, policy.sendIdle);
    await for (final chunk in body) {
      yield chunk;
      bytes += chunk.length;
      arm(HttpTimeoutKind.sendStall, policy.sendIdle);
    }
    // A proxy on this machine takes the whole body at once and forwards it at
    // the speed of the real uplink. Otherwise only the send buffer is left.
    final queued = proxied() ? bytes : math.min(bytes, sendBufferBytes);
    arm(HttpTimeoutKind.responseHeaders, policy.responseWaitFor(queued));
  }

  overall = Timer(
    Duration(milliseconds: math.max(1, deadline.remainingMs)),
    () => fail(HttpTimeoutKind.overall, policy.overall),
  );
  sdk
      .fetch(
        options.copyWith(
          sendTimeout: Duration.zero,
          receiveTimeout: Duration.zero,
        ),
        guarded(),
        cancel.future,
      )
      .then(
        (response) {
          if (!result.isCompleted) result.complete(response);
        },
        onError: (Object error, StackTrace stack) {
          if (!result.isCompleted) result.completeError(error, stack);
        },
      );
  return result.future.whenComplete(() {
    phase?.cancel();
    overall?.cancel();
  });
}

/// Byte-progress guards for an HTTP/1.1 response body: idle, sustained low
/// speed and the shared overall deadline. Local consumer pauses pause the
/// idle/low-speed timers but not the wall-clock deadline.
Stream<Uint8List> _guardBody(
  Stream<Uint8List> source,
  int budgetMs, {
  required RequestTimeouts policy,
  required RequestDeadline deadline,
  required DioException Function(HttpTimeoutKind kind, Duration timeout)
  onTimeout,
}) {
  late StreamController<Uint8List> controller;
  StreamSubscription<Uint8List>? sub;
  late TransferWatchdog watchdog;
  var closed = false, bytes = 0;

  void fail(HttpTimeoutKind kind, Duration timeout) {
    if (closed) return;
    closed = true;
    watchdog.dispose();
    unawaited(sub?.cancel());
    controller.addError(onTimeout(kind, timeout));
    unawaited(controller.close());
  }

  controller = StreamController<Uint8List>(
    onListen: () {
      watchdog = TransferWatchdog(
        onTimeout: fail,
        policy: policy,
        deadline: deadline,
        idleBudgetMs: budgetMs,
        bytes: () => bytes,
        paused: () => controller.isPaused,
      );
      watchdog.start();
      if (closed) return;
      sub = source.listen(
        (data) {
          if (closed) return;
          bytes += data.length;
          controller.add(data);
          watchdog.progress();
        },
        onError: (Object error, StackTrace stack) {
          if (closed) return;
          closed = true;
          watchdog.dispose();
          controller.addError(error, stack);
          unawaited(controller.close());
        },
        onDone: () {
          if (closed) return;
          closed = true;
          watchdog.dispose();
          unawaited(controller.close());
        },
      );
      watchdog.startBody();
    },
    onPause: () {
      sub?.pause();
      watchdog.pause();
    },
    onResume: () {
      sub?.resume();
      watchdog.resume();
    },
    onCancel: () async {
      closed = true;
      watchdog.dispose();
      await sub?.cancel();
    },
  );
  return controller.stream;
}

/// Hand the negotiated HTTP/1.1 socket to the SDK without another handshake.
/// Only the matching origin may claim it and only once.
final class _Handoff {
  _Handoff(this.uri, this.socket);
  static final key = Object();
  static _Handoff? get current => Zone.current[key] as _Handoff?;
  final Uri uri;
  Socket? socket;
}

final class _Client implements HttpClient {
  _Client(this._inner, this.routes) : _native = HttpOverrides.current == null {
    // Never replace a custom client's transport (including test doubles).
    if (_native) _inner.connectionFactory = _connect;
  }
  final HttpClient _inner;
  final TransportRoutes routes;
  final bool _native;

  /// Whether the last connection went through a proxy.
  bool proxied = false;

  Future<ConnectionTask<Socket>> _connect(
    Uri uri,
    String? proxyHost,
    int? proxyPort,
  ) async {
    if (uri.scheme != 'https' && uri.scheme != 'http') {
      throw const HttpException('Unsupported scheme');
    }
    final timing = TimedHttpAdapter._current?.current;
    proxied = proxyHost != null;
    if (proxyHost != null) {
      timing?.fresh(proxy: true, lookup: false);
      // HttpClient performs CONNECT and TLS on an HTTPS proxy route.
      return Socket.startConnect(proxyHost, proxyPort!);
    }
    final handoff = _Handoff.current;
    if (handoff != null && handoff.uri == uri && handoff.socket != null) {
      final socket = handoff.socket!;
      handoff.socket = null;
      return ConnectionTask.fromSocket(
        Future<Socket>.value(socket),
        socket.destroy,
      );
    }
    return TimedConnection(
      uri,
      timing ?? HttpTiming().beginOpen(),
      routes: routes,
    ).start();
  }

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async {
    final hop = _Handoff.current == null
        ? TimedHttpAdapter._current?.beginOpen()
        : null;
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
