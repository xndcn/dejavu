import 'dart:async';
import 'dart:collection';
import 'dart:io';

import 'http_timing.dart';

/// Only for a new direct socket. DNS results are used for the actual dial.
/// Mirrors dart:io's staggered A / AAAA lookup and address fallback.
final class TimedConnection {
  TimedConnection(
    this.uri,
    this.timing, {
    this.lookup = InternetAddress.lookup,
    this.dial = Socket.startConnect,
  });
  final Future<List<InternetAddress>> Function(
    String, {
    required InternetAddressType type,
  })
  lookup;
  final Future<ConnectionTask<Socket>> Function(InternetAddress, int) dial;
  final Uri uri;
  final ConnectionTiming timing;
  final _pending = Queue<InternetAddress>();
  final _tasks = <ConnectionTask<Socket>>{};
  final _result = Completer<Socket>();
  Timer? _ipv6, _fallback;
  int _lookups = 0, _connecting = 0;
  Object? _firstError;
  Socket? _socket;
  bool get _done => _result.isCompleted || _socket != null;

  ConnectionTask<Socket> start() {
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
      if (!_done) _pending.addAll(addresses);
    } catch (error) {
      _firstError ??= error;
    } finally {
      _lookups--;
      if (_fallback?.isActive != true) _next();
      // As in dart:io, advance when the lookup stream closes.
      if (_lookups == 0) _next();
    }
  }

  void _next() {
    if (_done) return;
    _fallback?.cancel();
    if (_pending.isEmpty) {
      if (_lookups == 0 && _connecting == 0) {
        _result.completeError(
          _firstError ?? const SocketException('No usable address'),
        );
      }
      return;
    }
    final address = _pending.removeFirst();
    final observation = timing.dialing(address);
    _fallback = Timer(
      Duration(milliseconds: address.isLoopback ? 25 : 250),
      _next,
    );
    _connecting++;
    unawaited(_connect(address, observation));
  }

  Future<void> _connect(InternetAddress address, TcpDial observation) async {
    ConnectionTask<Socket>? task;
    late final Socket socket;
    try {
      task = await dial(address, uri.port);
      if (_done) task.cancel();
      _tasks.add(task);
      socket = await task.socket;
    } catch (error) {
      _firstError ??= error;
      observation.finish(_done ? TcpOutcome.interrupted : TcpOutcome.failed);
      _connecting--;
      _next();
      return;
    } finally {
      _tasks.remove(task);
    }
    if (_done) {
      socket.destroy();
      return;
    }
    timing.selected(observation);
    _socket = socket;
    _stopOthers();
    final secure = uri.scheme == 'https';
    timing.connected(address.type, secure: secure);
    try {
      // Pass the original hostname for SNI and normal certificate verification.
      final ready = secure
          ? await SecureSocket.secure(socket, host: uri.host)
          : socket;
      if (_result.isCompleted) {
        ready.destroy();
      } else {
        _result.complete(ready);
      }
    } catch (error, stack) {
      socket.destroy();
      if (!_result.isCompleted) _result.completeError(error, stack);
    }
  }

  void _stopOthers() {
    _ipv6?.cancel();
    _fallback?.cancel();
    for (final task in _tasks) {
      task.cancel();
    }
  }

  void _cancel() {
    if (_result.isCompleted) return;
    _result.completeError(const SocketException('Connection cancelled'));
    _stopOthers();
    _socket?.destroy();
  }
}
