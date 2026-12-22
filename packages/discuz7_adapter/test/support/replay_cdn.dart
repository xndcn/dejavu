import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:discuz7_adapter/discuz7_adapter.dart';
import 'package:discuz7_adapter/src/multiplex_pool.dart';
import 'package:discuz7_adapter/src/timed_connection.dart';
import 'package:http2/transport.dart' as h2;

import 'memory_h2_socket.dart';

/// Program the transport boundary only. All timers, frame parsing, route
/// selection, pooling, cancellation and body timeouts run in production code.
typedef ReplayPath = ({int tcpMs, int? tlsMs, String pop});

final class ReplayCdn implements HttpClientAdapter {
  ReplayCdn({
    required this.paths,
    required this.timing,
    required this.serve,
    this.singleAnswerFirst = false,
    this.ipv6Paths = const [],
    this.dnsMs = 0,
  });

  final List<ReplayPath> paths, ipv6Paths;
  final int dnsMs;
  final bool singleAnswerFirst;
  final HttpTiming Function(Uri) timing;
  final Future<void> Function(ReplayGet) serve;
  final routes = TransportRoutes();
  final requests = <ReplayGet>[];
  final _servers = <h2.ServerTransportConnection>[];
  final clock = Stopwatch();
  final dials = <int>[];
  final _pending = <Future<void>>[];
  late final _pool = MultiplexPool(
    routes,
    idle: const Duration(seconds: 30),
    dial: _open,
  );

  ConnectionTask<Socket> _open(Uri uri, ConnectionTiming hop) {
    final chosen = <Socket, ReplayPath>{};
    final firstOnly = singleAnswerFirst && dials.isEmpty;
    return TimedConnection(
      uri,
      hop,
      routes: routes,
      singleAddressBackup: true,
      lookup: (_, {required type}) async {
        if (dnsMs > 0) {
          await Future<void>.delayed(Duration(milliseconds: dnsMs));
        }
        if (type == InternetAddressType.IPv6) {
          return [
            if (!firstOnly)
              for (var i = 0; i < ipv6Paths.length; i++)
                InternetAddress('2001:db8::${(i + 1).toRadixString(16)}'),
          ];
        }
        return [
          for (var i = 0; i < (firstOnly ? 1 : paths.length); i++)
            InternetAddress('192.0.2.${i + 1}'),
        ];
      },
      dial: (address, port) async {
        final candidates = address.type == InternetAddressType.IPv6
            ? ipv6Paths
            : paths;
        final route = candidates[address.rawAddress.last - 1];
        final socket = MemoryH2Socket();
        chosen[socket] = route;
        dials.add(clock.elapsedMilliseconds);
        return ConnectionTask.fromSocket(
          Future<Socket>.delayed(
            Duration(milliseconds: route.tcpMs),
            () => socket,
          ),
          socket.destroy,
        );
      },
      secure: (socket, host) async {
        final route = chosen[socket]!;
        final ms = route.tlsMs;
        if (ms == null) return Completer<Socket>().future;
        await Future<void>.delayed(Duration(milliseconds: ms));
        final pipe = socket as MemoryH2Socket;
        if (pipe.destroyed) return pipe;
        final server = pipe.server;
        _servers.add(server);
        final connection = _servers.length;
        server.incomingStreams.listen((stream) {
          _pending.add(_receive(stream, connection, route.pop));
        });
        return socket;
      },
    ).start();
  }

  Future<void> _receive(
    h2.ServerTransportStream stream,
    int connection,
    String pop,
  ) async {
    final message =
        await stream.incomingMessages.first as h2.HeadersStreamMessage;
    final get = ReplayGet._(
      stream,
      connection,
      pop,
      clock.elapsedMilliseconds,
      {
        for (final h in message.headers)
          ascii.decode(h.name): latin1.decode(h.value),
      },
    );
    requests.add(get);
    await serve(get);
  }

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (options.method != 'GET' ||
        requestStream != null ||
        options.uri.host != 'cdn.invalid') {
      throw StateError('Unexpected replay request');
    }
    final watch = timing(options.uri);
    final body = await _pool.fetch(options, cancelFuture, watch);
    if (body == null) throw StateError('Unexpected HTTP/1 fallback');
    return body;
  }

  @override
  void close({bool force = false}) => _pool.close(force: force);

  Future<void> dispose() async {
    close(force: true);
    for (final server in _servers) {
      await server.terminate();
    }
    await Future.wait(_pending);
  }
}

final class ReplayGet {
  ReplayGet._(this._stream, this.connection, this.pop, this.atMs, this.headers);
  final h2.ServerTransportStream _stream;
  final int connection, atMs;
  final String pop;
  final Map<String, String> headers;
  String get path => headers[':path']!;
  static const tag = '"synthetic-v1"';

  void headersFor(int total, {int offset = 0, int? ageSeconds}) {
    try {
      _stream.sendHeaders([
        h2.Header.ascii(':status', offset > 0 ? '206' : '200'),
        h2.Header.ascii('content-length', '${total - offset}'),
        h2.Header.ascii('accept-ranges', 'bytes'),
        h2.Header.ascii('etag', tag),
        h2.Header.ascii('cf-ray', '0123456789abcdef-$pop'),
        h2.Header.ascii('cf-cache-status', 'HIT'),
        if (ageSeconds != null) h2.Header.ascii('age', '$ageSeconds'),
        if (offset > 0)
          h2.Header.ascii('content-range', 'bytes $offset-${total - 1}/$total'),
      ]);
    } on StateError {
      // The client may cancel while a staged response is still being scripted.
    }
  }

  void write(List<int> bytes, {bool end = false}) {
    try {
      _stream.sendData(bytes, endStream: end);
    } on StateError {
      // The client may cancel while a staged response is still being scripted.
    }
  }
}
