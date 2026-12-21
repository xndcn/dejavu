import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:http2/transport.dart' as h2;

import 'http_evidence.dart';
import 'http_timing.dart';
import 'timed_connection.dart';
import 'transport_routes.dart';

typedef H2Dial =
    ConnectionTask<Socket> Function(Uri uri, ConnectionTiming timing);

/// One ALPN negotiation per origin. Only GETs with no request body can reach
/// this pool. A null return means that no HTTP request was sent.
final class MultiplexPool {
  MultiplexPool(
    this.routes, {
    required this.idle,
    this.dial,
    this.standbyDelay = const Duration(seconds: 3),
  }) : _generation = routes.generation;
  final TransportRoutes routes;
  final Duration idle, standbyDelay;
  final H2Dial? dial;
  int _generation;
  final _sessions = <String, _Session>{};
  final _legacy = <String, DateTime>{};
  bool _closed = false;

  static bool eligible(RequestOptions options) {
    final uri = options.uri;
    if (options.method != 'GET' ||
        !options.persistentConnection ||
        uri.scheme != 'https' ||
        uri.port != 443 ||
        uri.userInfo.isNotEmpty ||
        HttpOverrides.current != null ||
        HttpClient.findProxyFromEnvironment(uri) != 'DIRECT') {
      return false;
    }
    if (RegExp(r'^img[0-9]{1,3}\.4d4y\.com$').hasMatch(uri.host)) {
      return !options.followRedirects;
    }
    return uri.host == 'www.4d4y.com' &&
        const {
          '/forum/viewthread.php',
          '/forum/forumdisplay.php',
        }.contains(uri.path);
  }

  static ConnectionTask<Socket> _connect(
    Uri uri,
    ConnectionTiming timing,
    TransportRoutes routes,
  ) => TimedConnection(
    uri,
    timing,
    routes: routes,
    singleAddressBackup: true,
    secure: (socket, host) => SecureSocket.secure(
      socket,
      host: host,
      supportedProtocols: const ['h2', 'http/1.1'],
    ),
  ).start();

  void _remove(_Session session, {bool force = false}) {
    if (identical(_sessions[session.origin], session)) {
      _sessions.remove(session.origin);
    }
    session.close(force: force);
  }

  void close({bool force = false}) {
    _closed = true;
    for (final s in _sessions.values.toList()) {
      _remove(s, force: force);
    }
  }

  Future<ResponseBody?> fetch(
    RequestOptions options,
    Future<void>? cancelled,
    HttpTiming? timing, {
    void Function(Socket socket)? onHttp1,
  }) async {
    if (_closed) throw StateError('Closed HTTP pool');
    if (_generation != routes.generation) {
      _generation = routes.generation;
      _legacy.clear();
      for (final s in _sessions.values.toList()) {
        _remove(s);
      }
    }
    final uri = options.uri;
    final key = uri.origin;
    if (_legacy[key]?.isAfter(DateTime.now()) == true) {
      timing?.nextFallback = 'recentHttp1';
      return null;
    }
    final existing = _sessions[key];
    final hop = timing?.beginOpen() ?? HttpTiming().beginOpen();
    hop.poolIdleTimeoutMs = idle.inMilliseconds;
    final slot = existing ?? (_sessions[key] = _Session(this, key, hop));
    final joining = existing != null && slot.connection == null;
    slot.idleTimer?.cancel();
    hop.http2 = {'connectionId': slot.id, 'health': 'connecting'};
    slot.users++;
    var released = false;
    void release() {
      if (released) return;
      released = true;
      slot.release();
    }

    final abort = Completer<void>();
    void Function()? stop;
    var cancelledNow = false;
    unawaited(
      cancelled?.then((_) {
        if (released) return;
        cancelledNow = true;
        abort.complete();
        stop?.call();
        release();
      }),
    );
    try {
      final ready = slot.pending ??= slot.open(options);
      try {
        await Future.any<void>([ready, abort.future]);
      } catch (_) {
        if (joining) hop.sharedFailure(slot.hop);
        rethrow;
      }
      if (cancelledNow || options.cancelToken?.isCancelled == true) {
        throw DioException.requestCancelled(
          requestOptions: options,
          reason: 'Cancelled',
        );
      }
      if (existing != null) {
        hop.shared(slot.hop, joining: joining);
        if (slot.warmed) {
          hop.routeSelection = {
            ...?slot.hop.routeSelection,
            'reason': 'standbyReuse',
          };
        }
      }
      final connection = slot.connection;
      if (slot.hop.fallbackReason != null) {
        hop.http2 = null;
        hop.fallbackReason = slot.hop.fallbackReason;
      }
      if (slot.http1 != null && onHttp1 != null) {
        onHttp1(slot.http1!);
        slot.http1 = null;
      }
      if (connection == null || !connection.isOpen) {
        if (connection != null) _remove(slot);
        release();
        return null;
      }
      final stream = connection.makeRequest(_headers(options), endStream: true);
      final exchange = _Exchange(stream, options, release, slot, hop);
      stop = exchange.cancel;
      return await exchange.start();
    } catch (error) {
      final h = hop.http2;
      if (h != null && h['streamId'] == null) {
        h['health'] = cancelledNow || options.cancelToken?.isCancelled == true
            ? 'cancelled'
            : 'failed';
      }
      release();
      if (error is DioException &&
          error.type == DioExceptionType.connectionTimeout) {
        throw DioException.connectionTimeout(
          requestOptions: options,
          timeout: options.connectTimeout ?? const Duration(seconds: 10),
        );
      }
      if (error is DioException) rethrow;
      if (error is HandshakeException) rethrow;
      throw DioException.connectionError(
        requestOptions: options,
        reason: 'HTTP/2 connection failed',
        error: error,
      );
    }
  }

  static List<h2.Header> _headers(RequestOptions options) {
    final uri = options.uri;
    final path = uri.path.isEmpty ? '/' : uri.path;
    final result = <h2.Header>[
      h2.Header.ascii(':method', 'GET'),
      h2.Header.ascii(':scheme', 'https'),
      h2.Header.ascii(':authority', uri.authority),
      h2.Header(
        ascii.encode(':path'),
        ascii.encode(uri.hasQuery ? '$path?${uri.query}' : path),
        neverIndexed: true,
      ),
    ];
    for (final entry in options.headers.entries) {
      final name = entry.key.toLowerCase();
      if (entry.value == null ||
          name.startsWith(':') ||
          const {
            'host',
            'connection',
            'keep-alive',
            'proxy-connection',
            'proxy-authorization',
            'upgrade',
            'transfer-encoding',
            'te',
            'content-length',
          }.contains(name)) {
        continue;
      }
      final value = entry.value.toString();
      if (value.contains('\r') || value.contains('\n')) {
        throw const FormatException('Invalid header');
      }
      result.add(
        h2.Header(
          ascii.encode(name),
          latin1.encode(value),
          neverIndexed: const {
            'cookie',
            'authorization',
            'referer',
            'if-range',
          }.contains(name),
        ),
      );
    }
    return result;
  }
}

final class _Session {
  _Session(this.pool, this.origin, this.hop)
    : generation = pool.routes.generation;
  final MultiplexPool pool;
  final String origin;
  final int generation;
  final ConnectionTiming hop;
  ConnectionTask<Socket>? task;
  Socket? http1;
  h2.ClientTransportConnection? connection;
  Future<void>? pending;
  Timer? idleTimer;
  int users = 0;
  bool retired = false;
  static int _sequence = 0;
  final id = 'C${++_sequence}';
  final clock = Stopwatch();
  final streams = <_Exchange>{};
  int completed = 0, lastIdle = 0, lastProgress = 0;
  int? _lastCompletion;
  int get now => clock.elapsedMilliseconds;
  Timer? _check;
  _Session? _spare;
  bool warmed = false;
  String? retiredFor;

  void begin(_Exchange stream) {
    final idle = streams.isEmpty && completed > 0 ? now - lastIdle : 0;
    streams.add(stream);
    stream.trace.addAll({
      'alpn': 'h2',
      'health': 'healthy',
      'connectionAgeMs': now,
      'idleBeforeRequestMs': idle,
      'streamId': stream.stream.id,
      'activeStreamsAtStart': streams.length,
      'completedStreams': completed,
    });
    for (final s in streams) {
      s.peak = math.max(s.peak, streams.length);
    }
    if (streams.length == 1) {
      lastProgress = now;
      _watch();
    }
  }

  // A sibling that completed after this stream stopped progressing is
  // evidence for an isolated stall only while no other stream is stuck.
  bool _finishedSibling(_Exchange stream) =>
      completed > stream.completedAtStart &&
      (_lastCompletion ?? -1) >= stream.progressAt;

  // A single timer per busy connection. Never replay a request, never warm
  // a third connection, and never probe with cookies or any HTTP payload.
  void _watch() {
    if (retired || streams.isEmpty || _spare != null || warmed) return;
    final delay = pool.standbyDelay.inMilliseconds;
    final remaining = delay - (now - lastProgress);
    if (remaining > 0) {
      _check = Timer(Duration(milliseconds: remaining), _watch);
      return;
    }
    if (generation != pool.routes.generation || pool._closed) return;
    if (streams.any((s) => s.paused) ||
        (streams.length == 1 && _finishedSibling(streams.single))) {
      _check = Timer(pool.standbyDelay, _watch);
      return;
    }
    final spare = _spare = _Session(pool, origin, HttpTiming().beginOpen())
      ..warmed = true;
    for (final s in streams) {
      s.trace['health'] = 'suspect';
      s.trace['standbyConnectionId'] = spare.id;
    }
    final opening = spare.pending = spare.open(
      RequestOptions(path: origin, connectTimeout: const Duration(seconds: 10)),
    );
    // No GET until a normal caller uses this session. A failed speculative
    // connection must never interrupt streams on the original connection.
    unawaited(
      opening.then<void>((_) {
        if (spare.retired || spare.generation != pool.routes.generation) {
          pool._remove(spare, force: true);
        } else if (identical(_spare, spare)) {
          spare.idleTimer = Timer(
            pool.idle,
            () => pool._remove(spare, force: true),
          );
        }
      }, onError: (Object _) {}),
    );
  }

  void _retire(String reason) {
    retiredFor = reason;
    final spare = _spare;
    if (spare != null &&
        !spare.retired &&
        generation == pool.routes.generation &&
        !pool._closed &&
        identical(pool._sessions[origin], this)) {
      _spare = null;
      pool._sessions[origin] = spare;
      spare.idleTimer?.cancel();
      spare.idleTimer = Timer(
        pool.idle,
        () => pool._remove(spare, force: true),
      );
    }
    pool._remove(this);
  }

  void _clearStandby() {
    _check?.cancel();
    _check = null;
    _spare?.close(force: true);
    _spare = null;
  }

  void end(_Exchange s, {required bool failed, required bool cancelled}) {
    final at = now;
    streams.remove(s);
    final stalled = streams
        .where((other) => at - other.progressAt >= 1000)
        .length;
    final progressing = streams
        .where((other) => other.status != null && at - other.progressAt < 1000)
        .length;
    final recentSibling =
        progressing > 0 || (stalled == 0 && _finishedSibling(s));
    final connectionClosed = connection?.isOpen != true;
    final isolated =
        !connectionClosed &&
        (s.lengthMismatch || s.resetCode != null || recentSibling || s.paused);
    final peer = hop.peerId;
    final unhealthy = failed || s._stalls >= 2000;
    final badStatus = s.status != null && (s.status! < 200 || s.status! >= 300);
    final eligible = !cancelled && !retired && !badStatus;
    final scoped = isolated && unhealthy;
    if (eligible && !scoped) {
      final transfer = math.max(1, at - s.started);
      final complete =
          !failed &&
          s.bytes > 0 &&
          (s.expected == null || s.expected == s.bytes);
      if (peer != null && (failed || complete)) {
        pool.routes.report(
          origin,
          peer,
          generation,
          failed: failed,
          reason: RouteFailure.transport,
          stallsMs: s._stalls,
          firstByteMs: s.firstHeaderMs,
          transferMs: transfer,
          bytes: s.bytes,
          pop: s.pop,
          complete: complete,
        );
      }
      if (unhealthy) {
        _retire(
          connectionClosed
              ? 'connectionClosed'
              : failed
              ? 'transportFailure'
              : 'sustainedStalls',
        );
      }
    }
    final details = s.trace;
    details.addAll({
      'peakActiveStreams': s.peak,
      'dataMessages': s.messages,
      // package:http2 omits empty DATA messages, even with END_STREAM.
      // Distinguish an observed flag from an ordinary stream completion.
      if (s.endStream || !s.completed) 'endStreamReceived': s.endStream,
      'streamCompleted': s.completed,
      if (s.lengthMismatch) 'lengthMismatch': true,
      'resetCode': ?s.resetCode,
      'lastConnectionProgressMsAgo': at - lastProgress,
      'siblingStreams': {
        'active': streams.length,
        'progressing': progressing,
        'stalled': stalled,
      },
      'health': retiredFor != null
          ? 'degraded'
          : scoped
          ? 'isolated'
          : 'healthy',
      if (failed)
        'failureScope': retiredFor != null ? 'suspectedConnection' : 'stream',
      if (cancelled) 'cancelled': true,
      'retireReason': ?retiredFor,
    });
    if (!cancelled && !failed) {
      completed++;
      _lastCompletion = at;
    }
    if (streams.isEmpty) {
      lastIdle = at;
      _clearStandby();
      warmed = false;
    }
  }

  Future<void> open(RequestOptions options) async {
    final timeout = options.connectTimeout ?? const Duration(seconds: 10);
    final race = task =
        pool.dial?.call(options.uri, hop) ??
        MultiplexPool._connect(options.uri, hop, pool.routes);
    try {
      final socket = await race.socket.timeout(
        timeout,
        onTimeout: () {
          for (final peer in hop.pendingPeers.toSet()) {
            pool.routes.report(
              origin,
              peer,
              generation,
              failed: true,
              reason: RouteFailure.connectTimeout,
            );
          }
          race.cancel();
          throw DioException.connectionTimeout(
            requestOptions: options,
            timeout: timeout,
          );
        },
      );
      if (retired) {
        socket.destroy();
        throw const SocketException('Cancelled');
      }
      hop.opened(null, canDetectReuse: false);
      if (socket is! SecureSocket || socket.selectedProtocol != 'h2') {
        hop.fallbackReason =
            socket is SecureSocket && socket.selectedProtocol == 'http/1.1'
            ? 'http1Negotiated'
            : 'noAlpn';
        hop.http2 = null;
        if (warmed) {
          socket.destroy();
          pool._remove(this);
          return;
        }
        http1 = socket;
        pool._legacy[origin] = DateTime.now().add(const Duration(minutes: 5));
        pool._remove(this);
        return;
      }
      clock.start();
      hop.negotiated = '2';
      socket.setOption(SocketOption.tcpNoDelay, true);
      connection = h2.ClientTransportConnection.viaSocket(
        socket,
        settings: const h2.ClientSettings(
          streamWindowSize: 512 * 1024,
          connectionWindowSize: 2 * 1024 * 1024,
        ),
      );
    } catch (_) {
      pool._remove(this);
      rethrow;
    } finally {
      task = null;
    }
  }

  void release() {
    if (--users != 0) return;
    if (retired || connection == null || !connection!.isOpen) {
      pool._remove(this, force: true);
    } else {
      idleTimer = Timer(pool.idle, () => pool._remove(this, force: true));
    }
  }

  void close({required bool force}) {
    idleTimer?.cancel();
    retired = true;
    _clearStandby();
    if (force || users == 0) {
      task?.cancel();
      http1?.destroy();
      http1 = null;
      final h = connection;
      connection = null;
      if (h != null) {
        unawaited(h.terminate().then<void>((_) {}, onError: (Object _) {}));
      }
    }
  }
}

/// The Dio receive timer covers DATA. Before headers arrive, guard this
/// stream separately; cancellation sends RST_STREAM, never a connection reset.
final class _Exchange {
  _Exchange(
    this.stream,
    this.options,
    this.release,
    this.session,
    ConnectionTiming hop,
  ) : trace = hop.http2!,
      started = session.now,
      completedAtStart = session.completed {
    progressAt = started;
    session.begin(this);
  }
  final _Session session;
  final Map<String, Object?> trace;
  final int started, completedAtStart;
  late int progressAt;
  int peak = 1, messages = 0, bytes = 0;
  int? status, expected, firstHeaderMs, resetCode;
  String? pop;
  bool endStream = false, completed = false, lengthMismatch = false;
  bool get paused => _sub.isPaused;
  final h2.ClientTransportStream stream;
  final RequestOptions options;
  final void Function() release;

  // Observe transport gaps even when debug recording is disabled.
  final _clock = Stopwatch();
  int _last = 0, _stalls = 0;
  final _headers = Completer<ResponseBody>();
  final _data = StreamController<Uint8List>();
  late final StreamSubscription<h2.StreamMessage> _sub;
  Timer? _timer;
  bool _done = false;

  Future<ResponseBody> start() {
    stream.onTerminated = (code) {
      resetCode = code;
    };
    _sub = stream.incomingMessages.listen(
      _message,
      onError: (Object e) => _error(e),
      onDone: () {
        if (!_headers.isCompleted) {
          _error(const HttpException('Missing response headers'));
          return;
        }
        if (expected != null && bytes != expected) {
          _invalidLength();
          return;
        }
        completed = true;
        _finish();
      },
    );
    _data
      ..onPause = _sub.pause
      ..onResume = _sub.resume
      ..onCancel = cancel;
    final timeout = options.receiveTimeout;
    if (timeout != null && timeout > Duration.zero) {
      _timer = Timer(
        timeout,
        () => _error(
          DioException.receiveTimeout(
            requestOptions: options,
            timeout: timeout,
          ),
        ),
      );
    }
    return _headers.future;
  }

  void _message(h2.StreamMessage message) {
    if (_done) return;
    progressAt = session.lastProgress = session.now;
    endStream = endStream || message.endStream;
    if (message is h2.HeadersStreamMessage) {
      if (_headers.isCompleted) return;
      final fields = <String, List<String>>{};
      int? status;
      for (final header in message.headers) {
        final name = latin1.decode(header.name);
        final value = latin1.decode(header.value);
        if (name == ':status') {
          status = int.tryParse(value);
        } else if (!name.startsWith(':')) {
          (fields[name] ??= []).add(value);
        }
      }
      if (status == null) {
        _error(const HttpException('Missing status'));
        return;
      }
      if (status < 200) return;
      _timer?.cancel();
      this.status = status;
      firstHeaderMs = session.now - started;
      pop = CloudflareEvidence.parse(fields)?.pop;
      final lengths = fields['content-length'];
      if (status == 204 || status == 304) {
        // On a 304 this header describes the original representation.
        expected = 0;
      } else if (lengths != null) {
        final raw = lengths.singleOrNull?.trim();
        if (raw == null ||
            !RegExp(r'^[0-9]+$').hasMatch(raw) ||
            (expected = int.tryParse(raw)) == null) {
          _invalidLength();
          return;
        }
      }
      _clock.start();
      _headers.complete(
        ResponseBody(
          _data.stream,
          status,
          headers: fields,
          onClose: () {
            if (options.cancelToken?.isCancelled == true) {
              cancel();
            } else if (!_done) {
              _finish(reset: true, failed: true);
            }
          },
        )..extra[HttpClientAdapter.extraKeyHttpVersion] = '2',
      );
    } else if (message is h2.DataStreamMessage) {
      if (!_headers.isCompleted) {
        _error(const HttpException('DATA before headers'));
        return;
      }
      messages++;
      bytes += message.bytes.length;
      if (expected != null && bytes > expected!) {
        _invalidLength();
        return;
      }
      final now = _clock.elapsedMilliseconds;
      final gap = now - _last;
      if (gap >= TransferStalls.thresholdMs) _stalls += gap;
      _last = now;
      _data.add(Uint8List.fromList(message.bytes));
    }
  }

  void _invalidLength() {
    lengthMismatch = true;
    _error(const HttpException('Invalid HTTP/2 response length'));
  }

  void _error(Object error) {
    if (_done) return;

    final e = error is DioException
        ? error
        : DioException.connectionError(
            requestOptions: options,
            reason: 'HTTP/2 stream closed',
          );
    if (!_headers.isCompleted) {
      _headers.completeError(e);
    } else {
      _data.addError(e);
    }
    _finish(reset: true, failed: true);
  }

  void cancel() {
    if (_done) return;
    if (!_headers.isCompleted) {
      _headers.completeError(
        DioException.requestCancelled(
          requestOptions: options,
          reason: 'Cancelled',
        ),
      );
    }
    _finish(reset: true);
  }

  void _finish({bool reset = false, bool failed = false}) {
    if (_done) return;
    _done = true;
    session.end(this, failed: failed, cancelled: reset && !failed);
    _timer?.cancel();
    if (reset) {
      unawaited(_sub.cancel());
      stream.terminate();
    }
    unawaited(_data.close());
    release();
  }
}
