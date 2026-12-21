import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:discuz7_adapter/discuz7_adapter.dart';
import 'package:discuz7_adapter/src/multiplex_pool.dart';
import 'package:http2/transport.dart' as h2;
import 'package:test/test.dart';

import 'support/memory_h2_socket.dart';

RequestOptions _get(String path) => RequestOptions(
  path: 'https://img02.4d4y.com/$path',
  followRedirects: false,
  receiveTimeout: const Duration(seconds: 2),
  headers: {
    'User-Agent': 'test',
    'Accept-Encoding': 'identity',
    'Range': 'bytes=8-',
    'Connection': 'keep-alive',
  },
);

void main() {
  late TransportRoutes routes;
  late MultiplexPool pool;
  late List<MemoryH2Socket> pipes;
  late void Function(h2.ServerTransportStream) handle;
  setUp(() {
    routes = TransportRoutes();
    pipes = [];
    handle = (stream) {
      stream.sendHeaders([
        h2.Header.ascii(':status', '206'),
        h2.Header.ascii('content-length', '3'),
      ]);
      stream.sendData([1, 2, 3], endStream: true);
    };
    pool = MultiplexPool(
      routes,
      idle: const Duration(seconds: 30),
      dial: (uri, hop) {
        final pipe = MemoryH2Socket();
        pipes.add(pipe);
        hop.fresh(proxy: false, lookup: true);
        final d = hop.dialing(InternetAddress.loopbackIPv4);
        hop.tcpConnected(d, secure: true);
        hop.selected(d);
        pipe.server.incomingStreams.listen((stream) => handle(stream));
        return ConnectionTask.fromSocket(
          Future<Socket>.value(pipe),
          pipe.destroy,
        );
      },
    );
  });
  tearDown(() async {
    pool.close(force: true);
    for (final pipe in pipes) {
      await pipe.server.terminate();
    }
  });
  test(
    'concurrent GETs share a single handshake, pool and authority',
    () async {
      final headers = <Map<String, String>>[];
      handle = (stream) async {
        final h =
            await stream.incomingMessages.first as h2.HeadersStreamMessage;
        headers.add({
          for (final h in h.headers)
            ascii.decode(h.name): ascii.decode(h.value),
        });
        stream.sendHeaders([h2.Header.ascii(':status', '200')]);
        stream.sendData([4, 5], endStream: true);
      };
      final times = List.generate(4, (_) => HttpTiming());
      await Future.wait([
        for (final (i, t) in times.indexed)
          () async {
            final result = (await pool.fetch(_get('a$i.jpg?b=%20'), null, t))!;
            expect(result.extra[HttpClientAdapter.extraKeyHttpVersion], '2');
            expect(await result.stream.expand((s) => s).toList(), [4, 5]);
            t
              ..response()
              ..finish();
          }(),
      ]);
      expect(pipes, hasLength(1));
      expect(headers, hasLength(4));
      final records = times.map((t) => t.connections.single).toList();
      expect(records.map((t) => t.connectionId).toSet(), hasLength(1));
      expect(records.map((t) => t.http2!['streamId']), [1, 3, 5, 7]);
      for (final t in records) {
        expect(t.http2!['endStreamReceived'], true);
        expect(t.http2!['peakActiveStreams'], 4);
        expect(t.http2!['dataMessages'], 1);
        expect(t.healthSummary, contains('正常'));
      }
      for (final h in headers) {
        expect(h[':method'], 'GET');
        expect(h[':authority'], 'img02.4d4y.com');
        expect(h[':path'], endsWith('.jpg?b=%20'));
        expect(h['range'], 'bytes=8-');
        expect(h, isNot(contains('connection')));
      }
      expect(times.first.toJson()['connectionReused'], isFalse);
      expect(times.last.toJson()['joinedHandshake'], isTrue);
      final reuse = HttpTiming();
      await (await pool.fetch(_get('b'), null, reuse))!.stream.drain<void>();
      expect(reuse.toJson()['connectionReused'], isTrue);
      expect(pipes, hasLength(1));
      routes.reset();
      await (await pool.fetch(
        _get('c'),
        null,
        HttpTiming(),
      ))!.stream.drain<void>();
      expect(pipes, hasLength(2));
    },
  );
  test('cancelling a stream does not close its neighbour', () async {
    var count = 0;
    final response = Completer<h2.ServerTransportStream>();
    handle = (stream) {
      stream.sendHeaders([h2.Header.ascii(':status', '200')]);
      if (++count == 2) response.complete(stream);
    };
    final cancelled = Completer<void>();
    final a = pool.fetch(_get('a'), cancelled.future, null);
    final b = pool.fetch(_get('b'), null, null);
    final first = (await a)!;
    final second = (await b)!;
    cancelled.complete();
    await first.stream.drain<void>();
    (await response.future).sendData([42], endStream: true);
    expect(await second.stream.single, [42]);
    expect(pipes, hasLength(1));
  });
  test(
    'unsupported ALPN defers to HTTP/1.1 and remembers the negotiation',
    () async {
      var dials = 0;
      final legacy = MemoryH2Socket('http/1.1');
      final fallback = MultiplexPool(
        routes,
        idle: const Duration(seconds: 2),
        dial: (uri, timing) {
          dials++;
          return ConnectionTask.fromSocket(Future<Socket>.value(legacy), () {});
        },
      );
      addTearDown(() => fallback.close(force: true));
      final legacyTime = HttpTiming();
      expect(await fallback.fetch(_get('a'), null, legacyTime), isNull);
      expect(legacyTime.connections.single.http2, isNull);
      expect(legacyTime.connections.single.fallbackReason, 'http1Negotiated');
      expect(await fallback.fetch(_get('b'), null, null), isNull);
      expect(dials, 1);
      expect(legacy.destroyed, isTrue);
    },
  );
  test('HTTP/1.1 handoff consumes the verified socket only once', () async {
    final socket = MemoryH2Socket('http/1.1');
    final fallback = MultiplexPool(
      routes,
      idle: const Duration(seconds: 1),
      dial: (_, _) => ConnectionTask.fromSocket(
        Future<Socket>.value(socket),
        socket.destroy,
      ),
    );
    final handed = <Socket>[];
    await Future.wait([
      for (final name in ['a', 'b'])
        fallback.fetch(_get(name), null, HttpTiming(), onHttp1: handed.add),
    ]);
    fallback.close(force: true);
    expect(handed, [socket]);
    expect(socket.destroyed, isFalse);
    socket.destroy();
  });
  test(
    'exclude writes, third parties, private messages and automatic CDN redirects',
    () {
      for (final options in [
        _get('a')..method = 'POST',
        _get('a')..followRedirects = true,
        _get('a')..path = 'https://img02.4d4y.com.example.org/a',
        _get('a')..path = 'https://www.4d4y.com/forum/pm.php',
        _get('a')..path = 'http://www.4d4y.com/forum/viewthread.php',
      ]) {
        expect(MultiplexPool.eligible(options), isFalse);
      }
    },
  );
  test(
    'only connection timeout penalizes a pending peer, even without a trace',
    () async {
      for (final cancel in [true, false]) {
        final controller = Completer<void>();
        final socket = Completer<Socket>();
        late String peer;
        final delayed = MultiplexPool(
          routes,
          idle: const Duration(seconds: 1),
          dial: (_, hop) {
            hop.fresh(proxy: false, lookup: false);
            final d = hop.dialing(InternetAddress.loopbackIPv4);
            hop.tcpConnected(d, secure: true);
            peer = d.peerId;
            return ConnectionTask.fromSocket(socket.future, () {
              if (!socket.isCompleted) {
                socket.completeError(const SocketException('cancelled'));
              }
            });
          },
        );
        final req = _get('wait')
          ..connectTimeout = const Duration(milliseconds: 45);
        final result = delayed.fetch(req, controller.future, null);
        final joined = HttpTiming();
        final sibling = cancel
            ? null
            : expectLater(
                delayed.fetch(_get('sibling'), null, joined),
                throwsA(isA<DioException>()),
              );
        if (cancel) controller.complete();
        await expectLater(
          result,
          throwsA(
            isA<DioException>().having(
              (e) => e.type,
              'type',
              cancel
                  ? DioExceptionType.cancel
                  : DioExceptionType.connectionTimeout,
            ),
          ),
        );
        if (sibling != null) {
          await sibling;
          expect(joined.toJson()['joinedHandshake'], isTrue);
          expect(joined.toJson()['connectionPhase'], 'tls');
          expect(joined.phase, 'tls');
          expect(joined.connections.single.healthSummary, contains('TLS 握手失败'));
          expect(joined.toJson(), isNot(contains('tcpDials')));
        }
        expect(
          routes.penalty(req.uri.origin, peer),
          cancel ? equals(0) : greaterThan(0),
        );
        delayed.close(force: true);
      }
    },
  );
  test(
    'one hanging stream and a healthy sibling preserve the connection',
    () async {
      var calls = 0;
      handle = (stream) {
        if (++calls == 1) return;
        stream.sendHeaders([h2.Header.ascii(':status', '200')]);
        stream.sendData([1, 2, 3], endStream: true);
      };
      final t = HttpTiming();
      final req = _get('a')..receiveTimeout = const Duration(milliseconds: 140);
      final slow = expectLater(
        pool.fetch(req, null, t),
        throwsA(isA<DioException>()),
      );
      final b = (await pool.fetch(_get('b'), null, null))!;
      await b.stream.drain<void>();
      await slow;
      final hop = t.connections.single;
      expect(hop.http2!['failureScope'], 'stream');
      expect(hop.http2!['health'], 'isolated');
      expect(routes.estimate(req.uri.origin, hop.peerId!).failures, 0);
      await (await pool.fetch(_get('c'), null, null))!.stream.drain<void>();
      expect(pipes, hasLength(1));
    },
  );

  test(
    'shared outage counts once and warms exactly one socket without sending a GET',
    () async {
      var calls = 0;
      handle = (stream) {
        if (++calls <= 4) return;
        stream.sendHeaders([h2.Header.ascii(':status', '200')]);
        stream.sendData([42], endStream: true);
      };
      pool = MultiplexPool(
        routes,
        idle: pool.idle,
        dial: pool.dial,
        standbyDelay: const Duration(milliseconds: 30),
      );
      final times = List.generate(4, (_) => HttpTiming());
      final req = _get('a')..receiveTimeout = const Duration(milliseconds: 180);
      await Future.wait([
        for (final t in times)
          expectLater(pool.fetch(req, null, t), throwsA(isA<DioException>())),
      ]);
      expect(calls, 4);
      expect(pipes, hasLength(2));
      final hop = times.first.connections.single;
      expect(routes.estimate(req.uri.origin, hop.peerId!).failures, 1);
      for (final t in times) {
        expect(
          t.connections.single.http2!['failureScope'],
          'suspectedConnection',
        );
      }
      final retry = HttpTiming();
      expect(
        await (await pool.fetch(_get('retry'), null, retry))!.stream.single,
        [42],
      );
      expect(
        retry.connections.single.connectionId,
        hop.http2!['standbyConnectionId'],
      );
      expect(calls, 5);
      expect(pipes, hasLength(2));
      expect(routes.estimate(req.uri.origin, hop.peerId!).failures, 0);
    },
  );

  test(
    'RST_STREAM is scoped to the stream and records the peer error code',
    () async {
      handle = (stream) => stream.terminate();
      final timing = HttpTiming();
      await expectLater(
        pool.fetch(_get('a'), null, timing),
        throwsA(isA<DioException>()),
      );
      final h = timing.connections.single;
      expect(h.http2!['resetCode'], 8);
      expect(h.http2!['failureScope'], 'stream');
      expect(h.http2!['endStreamReceived'], false);
      expect(h.healthSummary, contains('RST_STREAM'));
      handle = (stream) => stream.sendHeaders([
        h2.Header.ascii(':status', '204'),
      ], endStream: true);
      await (await pool.fetch(_get('next'), null, null))!.stream.drain<void>();
      expect(pipes, hasLength(1));
    },
  );
  test(
    'clean close with a separate empty DATA terminator never reports an interrupted stream',
    () async {
      handle = (stream) {
        stream.sendHeaders([
          h2.Header.ascii(':status', '200'),
          h2.Header.ascii('content-length', '2'),
        ]);
        stream.sendData([4, 5]);
        stream.sendData([], endStream: true);
      };
      final timing = HttpTiming();
      final body = (await pool.fetch(_get('end'), null, timing))!;
      expect(await body.stream.single, [4, 5]);
      final hop = timing.connections.single;
      expect(hop.http2!['endStreamReceived'], isNot(false));
      expect(hop.http2!['streamCompleted'], true);
      expect(hop.healthSummary, isNot(contains('未正常结束')));
    },
  );

  for (final count in [1, 3]) {
    test(
      'never publish a truncated or oversized HTTP/2 page ($count of 2 bytes)',
      () async {
        handle = (stream) {
          stream.sendHeaders([
            h2.Header.ascii(':status', '200'),
            h2.Header.ascii('content-length', '2'),
          ]);
          stream.sendData(List<int>.filled(count, 4), endStream: true);
        };
        final timing = HttpTiming();
        final req = _get('page')
          ..path = 'https://www.4d4y.com/forum/viewthread.php?tid=1';
        final result = (await pool.fetch(req, null, timing))!;
        await expectLater(
          result.stream.drain<void>(),
          throwsA(isA<DioException>()),
        );
        final hop = timing.connections.single;
        expect(hop.http2!['failureScope'], 'stream');
        expect(hop.http2!['lengthMismatch'], true);
        expect(routes.estimate(req.uri.origin, hop.peerId!).failures, 0);
      },
    );
  }

  test('304 allows a representation size without a body', () async {
    handle = (stream) => stream.sendHeaders([
      h2.Header.ascii(':status', '304'),
      h2.Header.ascii('content-length', '321'),
    ], endStream: true);
    final body = (await pool.fetch(_get('cached'), null, HttpTiming()))!;
    expect(await body.stream.toList(), isEmpty);
  });
  test('one cancelled waiter cannot abort a second waiter', () async {
    final c = Completer<void>();
    final first = pool.fetch(_get('first'), c.future, null);
    final second = pool.fetch(_get('second'), null, null);
    c.complete();
    await expectLater(
      first,
      throwsA(
        isA<DioException>().having(
          (d) => d.type,
          'type',
          DioExceptionType.cancel,
        ),
      ),
    );
    expect(await (await second)!.stream.single, [1, 2, 3]);
    expect(pipes, hasLength(1));
  });
  test(
    'missing headers time out without poisoning the next connection',
    () async {
      handle = (_) {};
      final req = _get('slow')
        ..receiveTimeout = const Duration(milliseconds: 60);
      await expectLater(
        pool.fetch(req, null, null),
        throwsA(
          isA<DioException>().having(
            (d) => d.type,
            'type',
            DioExceptionType.receiveTimeout,
          ),
        ),
      );
      handle = (stream) => stream.sendHeaders([
        h2.Header.ascii(':status', '204'),
      ], endStream: true);
      expect((await pool.fetch(_get('next'), null, null))!.statusCode, 204);
      expect(pipes, hasLength(2));
    },
  );
}
