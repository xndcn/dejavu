import 'dart:async';
import 'dart:io';

import 'http_evidence.dart';
import 'http_timing.dart';
import 'transport_routes.dart';

typedef SecureDial = Future<Socket> Function(Socket socket, String host);

/// Race only sockets. No HTTP request or credentials are sent to a losing candidate.
final class TimedConnection {
  TimedConnection(
    this.uri,
    this.timing, {
    this.lookup = InternetAddress.lookup,
    this.dial = Socket.startConnect,
    this.secure,
    this.singleAddressBackup = false,
    TransportRoutes? routes,
    this.tcpDelay,
    this.tlsDelay,
  }) : routes = routes ?? TransportRoutes();

  final Future<List<InternetAddress>> Function(
    String, {
    required InternetAddressType type,
  })
  lookup;
  final Future<ConnectionTask<Socket>> Function(InternetAddress, int) dial;
  final SecureDial? secure;
  final bool singleAddressBackup;
  final TransportRoutes routes;
  final Duration? tcpDelay, tlsDelay;
  final _decisions = <InternetAddress, RouteEstimate>{};
  final _failed = <String>{};
  final Uri uri;
  final ConnectionTiming timing;
  final _pending = <InternetAddress>[];
  final _seen = <InternetAddress>{};
  final _active = <_Candidate>{};
  final _result = Completer<Socket>();
  Timer? _ipv6, _fallback, _grace, _single;
  int _lookups = 0;
  String? _hedgedAt;
  late final int _generation;
  InternetAddressType? _lastFamily;
  Object? _firstError;
  bool get _done => _result.isCompleted;

  ConnectionTask<Socket> start() {
    _generation = routes.generation;
    final literal = InternetAddress.tryParse(uri.host);
    timing.fresh(proxy: false, lookup: literal == null);
    if (literal != null) {
      _pending.add(literal);
      _next();
    } else {
      _lookups = 2;
      _ipv6 = Timer(
        const Duration(milliseconds: 10),
        () => _lookup(InternetAddressType.IPv6),
      );
      unawaited(_lookup(InternetAddressType.IPv4));
    }
    return ConnectionTask.fromSocket(_result.future, _cancel);
  }

  Future<void> _lookup(InternetAddressType type) async {
    try {
      final addresses = await lookup(uri.host, type: type);
      if (!_done) _pending.addAll(addresses.where(_seen.add));
    } catch (error) {
      _firstError ??= error;
    } finally {
      _lookups--;
      if (!_done && _fallback?.isActive != true) _next();
    }
  }

  RouteEstimate _estimate(InternetAddress ip) => _decisions.putIfAbsent(
    ip,
    () => routes.estimate(uri.origin, peerAlias(ip)),
  );

  void _decision(InternetAddress address, {bool selected = false}) {
    final value = _estimate(address);
    final deferred = [
      for (final e in _decisions.entries.take(8))
        if (e.value.remainingMs > 0 && e.key != address)
          {
            'peerId': peerAlias(e.key),
            'reason': ?e.value.reason?.name,
            'remainingMs': e.value.remainingMs,
          },
    ];
    timing.routeSelection = {
      'candidateCount': _decisions.length,
      'singleAddressBackupPhase': ?_hedgedAt,
      if (selected) 'selectedPeerId': peerAlias(address),
      'reason': value.remainingMs > 0
          ? 'deferredFallback'
          : deferred.isNotEmpty
          ? 'avoidDeferred'
          : _decisions.length == 1
          ? 'singleAddress'
          : (_decisions.values.any((v) => v.rank != value.rank) &&
                _decisions.values.every((v) => v.rank >= value.rank))
          ? 'bestHistoricalQuality'
          : selected
          ? 'handshakeWinner'
          : 'dnsOrder',
      ...value.toJson(),
      'tcpDelayMs': (tcpDelay ?? value.tcpDelay).inMilliseconds,
      'tlsDelayMs': (tlsDelay ?? value.tlsDelay).inMilliseconds,
      if (deferred.isNotEmpty) 'deferredCandidates': deferred,
    };
  }

  void _next() {
    if (_done || _active.length >= 2) return;
    if (_pending.isEmpty) {
      if (_lookups == 0 && _active.isEmpty) {
        _result.completeError(
          _firstError ?? const SocketException('No usable address'),
        );
      }
      return;
    }
    // Prefer a fresh alternative to a recently failed peer. Otherwise alternate
    // families and preserve DNS order for ties.
    for (final ip in _pending) {
      _estimate(ip);
    }
    final avoid = timing.avoidPeer;
    final avoidPop = timing.avoidPop;
    double rank(InternetAddress ip) {
      final estimate = _estimate(ip);
      return estimate.rank +
          (avoid != null && peerAlias(ip) == avoid ? 100 : 0) +
          (avoidPop != null && estimate.lastPop == avoidPop ? 100 : 0) +
          (ip.type == _lastFamily ? .5 : 0);
    }

    final address = _pending.reduce((a, b) => rank(a) <= rank(b) ? a : b);
    if (_lookups > 0 &&
        _active.isEmpty &&
        _lastFamily == null &&
        routes.waitForAlternative(uri.origin, _estimate(address)) &&
        _grace == null) {
      _grace = Timer(const Duration(milliseconds: 25), _next);
      return;
    }
    _grace?.cancel();
    _pending.remove(address);
    _decision(address);
    _lastFamily = address.type;
    final c = _Candidate()..address = address;
    _active.add(c);
    unawaited(_connect(c, address));
  }

  // A single DNS answer still needs a way out of a stalled SYN or TLS.
  // TCP and TLS share one backup budget, never one GET per candidate.
  void _armSingle(_Candidate c, InternetAddress address, String phase) {
    if (!singleAddressBackup ||
        _hedgedAt != null ||
        _seen.length != 1 ||
        uri.scheme != 'https') {
      return;
    }
    _single?.cancel();
    _single = Timer(c.delay * 2, () {
      if (_done ||
          !_active.contains(c) ||
          _active.length != 1 ||
          _seen.length != 1 ||
          _pending.isNotEmpty) {
        return;
      }
      _hedgedAt = phase;
      _pending.add(address);
      _next();
    });
  }

  Future<void> _connect(_Candidate c, InternetAddress address) async {
    final release = await routes.acquire(uri.origin);
    if (_done) {
      release();
      return;
    }
    c.release = release;
    final d = c.dial = timing.dialing(address);
    final watch = c.watch..start();
    final quality = _estimate(address);
    final handshakeDelay = c.delay = tlsDelay ?? quality.tlsDelay;
    if (_active.length == 1) {
      _fallback = Timer(tcpDelay ?? quality.tcpDelay, _next);
      _armSingle(c, address, 'tcp');
    }
    try {
      final task = c.task = await dial(address, uri.port);
      if (_done) task.cancel();
      final socket = c.socket = await task.socket;
      c.task = null;
      if (_done) {
        socket.destroy();
        return;
      }
      limitSendBuffer(socket);
      final https = uri.scheme == 'https';
      timing.tcpConnected(d, secure: https);
      final tcpMs = watch.elapsedMilliseconds;
      Socket ready = socket;
      if (https) {
        // When the first TCP socket is available, give TLS a separate budget
        // before launching the backup, without cancelling an existing rival.
        if (_active.length == 1) {
          _fallback?.cancel();
          _fallback = Timer(handshakeDelay, _next);
          _armSingle(c, address, 'tls');
        }
        watch.reset();
        ready =
            await (secure?.call(socket, uri.host) ??
                SecureSocket.secure(socket, host: uri.host));
        if (_done) {
          ready.destroy();
          return;
        }
      }
      routes.report(
        uri.origin,
        d.peerId,
        _generation,
        tcpMs: tcpMs,
        tlsMs: https ? watch.elapsedMilliseconds : 0,
      );
      for (final ip in _pending) {
        _estimate(ip);
      }
      if (_hasHealthierRival(c, address)) {
        // A previously penalized route may not win a handshake race while a
        // healthy candidate is still completing. Give the healthy path a
        // short commit grace, then fall back to the winner if it stalls.
        c.commit = Timer(const Duration(milliseconds: 300), () {
          if (_done || !_active.contains(c)) return;
          _select(c, address, ready, d);
        });
        return;
      }
      _select(c, address, ready, d);
    } catch (error, stack) {
      if (_done) return;
      d.finish(TcpOutcome.failed);
      if (_failed.add(d.peerId)) {
        routes.report(uri.origin, d.peerId, _generation, failed: true);
      }
      _firstError ??= error;
      _active.remove(c);
      c.socket?.destroy();
      _fallback?.cancel();
      if (error is CertificateException ||
          error is HandshakeException &&
              error.osError?.message.contains('CERTIFICATE_VERIFY_FAILED') ==
                  true) {
        _result.completeError(error, stack);
        _stopOthers();
      } else {
        _next();
      }
    } finally {
      c.done();
    }
  }

  bool _hasHealthierRival(_Candidate self, InternetAddress address) {
    final mine = _estimate(address);
    if (mine.penalty <= 0) return false;
    return _active.any((other) {
      if (other == self || other.address == null) return false;
      final estimate = _estimate(other.address!);
      return estimate.penalty < mine.penalty && estimate.remainingMs == 0;
    });
  }

  void _select(
    _Candidate candidate,
    InternetAddress address,
    Socket ready,
    TcpDial dial,
  ) {
    if (_done) {
      ready.destroy();
      return;
    }
    _decision(address, selected: true);
    timing.selected(dial);
    _result.complete(ready);
    _active.remove(candidate);
    _stopOthers(winner: dial.peerId);
  }

  void _stopOthers({String? winner}) {
    _single?.cancel();
    _ipv6?.cancel();
    _fallback?.cancel();
    _grace?.cancel();
    for (final candidate in _active) {
      candidate.commit?.cancel();
      candidate.commit = null;
      // A slower handshake lost the race. Count its delay, not a failure.
      if (winner != null &&
          winner != candidate.dial?.peerId &&
          candidate.dial != null &&
          candidate.socket != null &&
          candidate.watch.elapsed >= candidate.delay) {
        routes.report(
          uri.origin,
          candidate.dial!.peerId,
          _generation,
          slow: true,
        );
      }
      candidate.task?.cancel();
      candidate.socket?.destroy();
      candidate.done();
    }
    _active.clear();
  }

  void _cancel() {
    if (_done) return;
    _result.completeError(const SocketException('Connection cancelled'));
    _stopOthers();
  }
}

final class _Candidate {
  late Duration delay;
  final watch = Stopwatch();
  InternetAddress? address;
  TcpDial? dial;
  ConnectionTask<Socket>? task;
  Socket? socket;
  Timer? commit;
  void Function()? release;
  void done() {
    release?.call();
    release = null;
  }
}

/// What the kernel may still hold after a body was handed over. It doubles the
/// size asked for.
const sendBufferBytes = 256 << 10;

/// Caps the kernel send buffer so upload progress follows the network.
///
/// Linux otherwise grows it to several MiB: a whole photo disappears into the
/// buffer at once, shows 99% and then appears to hang. This size
/// still allows about 1 MiB/s at a 200 ms round trip.
void limitSendBuffer(Socket socket) {
  if (!Platform.isLinux && !Platform.isAndroid) return;
  const soSndbuf = 7;
  try {
    socket.setRawOption(
      RawSocketOption.fromInt(
        RawSocketOption.levelSocket,
        soSndbuf,
        sendBufferBytes ~/ 2,
      ),
    );
  } on Object {
    // Only progress accuracy depends on this option.
  }
}
