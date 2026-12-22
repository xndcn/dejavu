part of 'multiplex_pool.dart';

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
  bool stallTimedOut = false;
  HttpTimeoutKind? timeoutKind;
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
  late final TransferWatchdog _watchdog;
  late RequestTimeouts _policy;
  late RequestDeadline _deadline;
  int _idleBudgetMs = 0, _headerBudgetMs = 0;
  bool _done = false;

  int get idleBudgetMs => _idleBudgetMs;
  int get headerBudgetMs => _headerBudgetMs;

  void _timeout(HttpTimeoutKind kind, Duration budget) {
    if (_done) return;
    timeoutKind = kind;
    stallTimedOut =
        kind == HttpTimeoutKind.firstChunk ||
        kind == HttpTimeoutKind.bodyStall ||
        kind == HttpTimeoutKind.lowSpeed;
    _error(
      DioException.receiveTimeout(
        requestOptions: options,
        timeout: budget,
        error: HttpTimeout(kind),
      ),
    );
  }

  Future<ResponseBody> start() {
    _policy = RequestTimeouts.fromExtra(options.extra);
    final existing = RequestDeadline.fromExtra(options.extra);
    _deadline = existing ?? RequestDeadline(_policy.overall);
    if (existing == null) options.extra[RequestDeadline.extraKey] = _deadline;
    _idleBudgetMs = session.pool.routes.idleTimeoutMs(
      session.origin,
      session.hop.peerId,
      fallbackMs: math.max(
        1,
        (options.receiveTimeout ?? const Duration(seconds: 6)).inMilliseconds,
      ),
      floorMs: _policy.bodyIdleFloor.inMilliseconds,
    );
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
      ..onPause = () {
        _sub.pause();
        _watchdog.pause();
      }
      ..onResume = () {
        _sub.resume();
        if (_headers.isCompleted) {
          // Backpressure pause is not a transport gap.
          _last = _clock.elapsedMilliseconds;
          _watchdog.resume();
        }
      }
      ..onCancel = cancel;
    _watchdog = TransferWatchdog(
      onTimeout: _timeout,
      policy: _policy,
      deadline: _deadline,
      idleBudgetMs: _idleBudgetMs,
      bytes: () => bytes,
      paused: () => _sub.isPaused,
    );
    _watchdog.start();
    if (_done) return _headers.future;
    _headerBudgetMs = session.pool.routes.headerTimeoutMs(
      session.origin,
      session.hop.peerId,
      fallbackMs: math.max(
        1,
        (options.receiveTimeout ?? const Duration(seconds: 20)).inMilliseconds,
      ),
    );
    _timer = Timer(
      Duration(milliseconds: _headerBudgetMs),
      () => _timeout(
        HttpTimeoutKind.responseHeaders,
        Duration(milliseconds: _headerBudgetMs),
      ),
    );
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
      if (pop != null) session.lastPop = pop;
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
      _watchdog.startBody();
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
      _watchdog.progress();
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
    _watchdog.dispose();
    if (reset) {
      unawaited(_sub.cancel());
      stream.terminate();
    }
    unawaited(_data.close());
    release();
  }
}
