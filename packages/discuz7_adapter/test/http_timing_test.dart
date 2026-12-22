import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:discuz7_adapter/discuz7_adapter.dart';
import 'package:discuz7_adapter/src/timed_connection.dart';
import 'package:discuz7_adapter/src/http_evidence.dart' show peerAlias;
import 'package:test/test.dart';

class _Clock extends Stopwatch {
  int now = 0;
  @override
  int get elapsedMilliseconds => now;
}

class _Socket implements Socket {
  bool destroyed = false;
  @override
  void destroy() => destroyed = true;
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('unexpected socket operation');
}

class _Info implements HttpConnectionInfo {
  @override
  InternetAddress get remoteAddress => InternetAddress('192.0.2.9');
  @override
  int get remotePort => 443;
  @override
  int get localPort => 56565;
}

void main() {
  final uri = Uri.parse('http://example.test/path?secret=test');
  final ipv4 = InternetAddress('192.0.2.9');
  final ipv6 = InternetAddress('2001:db8::1');
  final timeout = DioException.connectionTimeout(
    requestOptions: RequestOptions(path: uri.toString()),
    timeout: const Duration(seconds: 10),
  );

  test('response status and headers survive a failed body stream', () {
    final timing = HttpTiming()
      ..recordStatus(200, {
        'cf-cache-status': ['DYNAMIC'],
        'content-type': ['text/html; charset=gbk'],
      });
    expect(timing.responseStatus, 200);
    expect(timing.responseHeaders, {
      'cf-cache-status': 'DYNAMIC',
      'content-type': 'text/html; charset=gbk',
    });
  });

  group('Cloudflare response evidence', () {
    const id = '1234567890abcdef';
    HttpTiming capture(Map<String, List<String>> fields) => HttpTiming()
      ..recordHeaders(
        fields,
        RequestOptions(path: 'https://img02.4d4y.com/'),
        '1.1',
      )
      ..response()
      ..finish();
    Object? cdn(HttpTiming timing) =>
        (timing.toJson()['response']! as Map<String, Object?>)['cdn'];

    test(
      'only the POP suffix and typed cache facts survive JSON and summary',
      () {
        final timing = capture({
          'Server': ['cloudflare'],
          'CF-Ray': ['$id-HKG'],
          'CF-Cache-Status': ['hit'],
          'Age': ['178476'],
          'Report-To': ['never-export'],
          'Set-Cookie': ['credential'],
        });
        expect(cdn(timing), {
          'provider': 'cloudflare',
          'pop': 'HKG',
          'cacheStatus': 'HIT',
          'ageSeconds': 178476,
        });
        expect(timing.cdnSummary, contains('HKG'));
        for (final secret in [id, 'never-export', 'credential']) {
          expect(
            '${timing.cdnSummary}${jsonEncode(timing.toJson())}',
            isNot(contains(secret)),
          );
        }
        timing.beginOpen();
        expect(timing.cdnPop, isNull);
      },
    );
    test('forum timing accepts separate and combined header lines', () {
      for (final lines in [
        ['cfCacheStatus;desc="DYNAMIC"', 'cfEdge;dur=5,cfOrigin;dur=224.5'],
        ['cfCacheStatus;desc="DYNAMIC", cfEdge;dur=5, cfOrigin;dur=224.5'],
      ]) {
        final timing = capture({
          'cf-ray': ['$id-nrt'],
          'cf-cache-status': ['DYNAMIC'],
          'Server-Timing': lines,
        });
        expect(cdn(timing), {
          'provider': 'cloudflare',
          'pop': 'NRT',
          'cacheStatus': 'DYNAMIC',
          'cfEdgeMs': 5,
          'cfOriginMs': 224.5,
        });
      }
    });
    test(
      'no inference from missing, malformed, duplicate or untrusted values',
      () {
        expect(
          cdn(
            capture({
              'age': ['55'],
              'server': ['nginx'],
            }),
          ),
          isNull,
        );
        expect(
          cdn(
            capture({
              'cf-ray': ['bogus-HKG'],
            }),
          ),
          isNull,
        );
        expect(
          cdn(
            capture({
              'server': ['cloudflare'],
              'CF-Ray': ['$id-HKG'],
              'cf-ray': ['$id-SIN'],
              'cf-cache-status': ['HIT never-export'],
              'age': ['-1'],
              'server-timing': [
                'custom;desc="ignored,cfEdge;dur=9,ignored"',
                'cfOrigin;dur=NaN',
              ],
            }),
          ),
          {'provider': 'cloudflare'},
        );
        expect(
          cdn(
            capture({
              'server': ['cloudflare'],
              'cf-ray': ['$id-HKG/secret'],
            }),
          ),
          {'provider': 'cloudflare'},
        );
      },
    );
  });

  test(
    'body stall offsets include the final idle timeout after 80622 bytes',
    () {
      final clock = _Clock()..start();
      final timing = HttpTiming(clock: clock);
      clock.now = 1318;
      timing
        ..response()
        ..progress(1000);
      clock.now += 4159;
      timing.progress(16000);
      for (final size in [40000, 80622]) {
        clock.now += 734;
        timing.progress(size);
      }
      clock.now += 6004;
      timing.finish(
        error: DioException.receiveTimeout(
          requestOptions: RequestOptions(path: 'private'),
          timeout: const Duration(seconds: 6),
        ),
      );
      final json = timing.toJson();
      final stalls = json['stalls']! as Map<String, Object>;
      expect(json['bodyMs'], 11631);
      expect(json['maxChunkGapMs'], 4159);
      expect(stalls['count'], 2);
      expect(stalls['totalMs'], 10163);
      expect(stalls['longest'], [
        {
          'afterBytes': 80622,
          'durationMs': 6004,
          'endedBy': 'receiveTimeout',
          'startOffsetMs': 6945,
        },
        {
          'afterBytes': 1000,
          'durationMs': 4159,
          'endedBy': 'data',
          'startOffsetMs': 1318,
        },
      ]);
      expect(timing.stallSummary, contains('80622 B'));
    },
  );

  test(
    'only the four longest waits are retained, excluding post-body work',
    () {
      final clock = _Clock()..start();
      final timing = HttpTiming(clock: clock)..response();
      for (var i = 1; i <= 10; i++) {
        clock.now += i * 1000;
        timing.progress(i);
      }
      timing.endBody();
      clock.now += 30000;
      timing.finish();
      final stalls = timing.bodyJson()['stalls']! as Map<String, Object>;
      expect(stalls['count'], 10);
      expect(stalls['totalMs'], 55000);
      expect(stalls['longest'], hasLength(4));
      expect(timing.bodyMs, 55000);
    },
  );

  test(
    'response evidence retains only categories, comparing strong tags privately',
    () {
      HttpTiming sample(String? etag) {
        final t = HttpTiming();
        t.beginOpen().opened(_Info(), canDetectReuse: true);
        t.recordHeaders(
          {
            'accept-ranges': ['bytes'],
            if (etag != null) 'etag': [etag],
            'last-modified': ['sensitive-date'],
            'set-cookie': ['private-cookie'],
          },
          RequestOptions(
            path: uri.toString(),
            headers: {'Range': 'bytes=100-'},
          ),
          '1.1',
        );
        return t
          ..response()
          ..finish();
      }

      final first = sample('"private-token"'),
          second = sample('"private-token"');
      expect(second.sameStrongEtagAs(first), isTrue);
      expect(second.sameStrongEtagAs(sample('"different"')), isFalse);
      expect(second.sameStrongEtagAs(sample('W/"private-token"')), isNull);
      expect(second.sameStrongEtagAs(sample(null)), isNull);
      expect(second.sameStrongEtagAs(sample('malformed')), isNull);
      expect(first.peerId, isNotNull);
      expect(first.peerId, second.peerId);
      expect(first.toJson()['response'], {
        'rangeRequested': true,
        'acceptRanges': 'bytes',
        'etagKind': 'strong',
        'httpVersion': '1.1',
        'hasLastModified': true,
      });
      for (final field in [
        '192.0.2.9',
        'private',
        'sensitive-date',
        'secret=test',
        '56565',
        'bytes=100-',
      ]) {
        expect(jsonEncode(first.toJson()), isNot(contains(field)));
      }
    },
  );

  test(
    'candidate details are bounded and failures distinct from cancelled competitors',
    () {
      final timing = HttpTiming();
      final hop = timing.beginOpen()..fresh(proxy: false, lookup: true);
      for (var i = 0; i < 10; i++) {
        hop.dialing(ipv4).finish(TcpOutcome.failed);
      }
      timing.finish(error: timeout);
      final map = timing.toJson();
      expect(map['omittedDials'], 2);
      expect(map['tcpDials'], hasLength(8));
      expect(map['tcpAttempts'], {'ipv4': 10, 'ipv6': 0});
    },
  );

  test(
    'a slow TLS handshake keeps a second family eligible and the first verified socket wins',
    () async {
      final secureUri = Uri.parse('https://example.test/photo');
      final timing = HttpTiming();
      final first = _Socket(), second = _Socket();
      final slow = Completer<Socket>();
      final dialed = <InternetAddress>[];
      final handshake = <String>[];
      final task = TimedConnection(
        secureUri,
        timing.beginOpen(),
        tlsDelay: const Duration(milliseconds: 45),
        lookup: (host, {required type}) async =>
            type == InternetAddressType.IPv4
            ? [ipv4, InternetAddress('192.0.2.10')]
            : [ipv6],
        dial: (address, port) async {
          dialed.add(address);
          return ConnectionTask.fromSocket(
            Future<Socket>.value(address == ipv4 ? first : second),
            () {},
          );
        },
        secure: (socket, host) async {
          handshake.add(host);
          return socket == first ? slow.future : socket;
        },
      ).start();
      expect(await task.socket, same(second));
      expect(first.destroyed, isTrue);
      expect(second.destroyed, isFalse);
      expect(dialed, [ipv4, ipv6]);
      expect(handshake, ['example.test', 'example.test']);
      final lateSocket = _Socket();
      slow.complete(lateSocket);
      await Future<void>.delayed(Duration.zero);
      expect(lateSocket.destroyed, isTrue);
      final map = timing.toJson();
      expect(map['ipFamily'], 'IPv6');
      final dials = map['tcpDials']! as List<Map<String, Object?>>;
      expect(dials.first['result'], 'superseded');
      expect(dials.first['tlsMs'], isA<int>());
      expect(dials.last['result'], 'selected');
      expect(dials.last['startOffsetMs'] as int, greaterThanOrEqualTo(35));
    },
  );

  test(
    'one backup covers a stalled TCP socket without waiting for TLS',
    () async {
      final timing = HttpTiming();
      final waiting = Completer<Socket>();
      final winner = _Socket();
      var count = 0;
      final task = TimedConnection(
        Uri.parse('https://example.test/'),
        timing.beginOpen(),
        lookup: (_, {required type}) async =>
            type == InternetAddressType.IPv4 ? [ipv4] : [],
        dial: (_, _) async {
          if (++count == 1) {
            return ConnectionTask.fromSocket(waiting.future, () {
              waiting.completeError(const SocketException('stopped'));
            });
          }
          return ConnectionTask.fromSocket(Future<Socket>.value(winner), () {});
        },
        secure: (socket, _) async => socket,
        singleAddressBackup: true,
        tcpDelay: const Duration(milliseconds: 10),
        tlsDelay: const Duration(milliseconds: 30),
      ).start();
      expect(
        await task.socket.timeout(const Duration(seconds: 2)),
        same(winner),
      );
      expect(waiting.isCompleted, true);
      expect(count, 2);
      expect(
        timing.connections.single.routeSelection!['singleAddressBackupPhase'],
        'tcp',
      );
    },
  );
  test(
    'a lone DNS answer permits one backup when read-only TLS stalls',
    () async {
      final timing = HttpTiming();
      final routes = TransportRoutes();
      final url = Uri.parse('https://example.test/photo');
      final first = _Socket(), backup = _Socket();
      final slow = Completer<Socket>();
      var count = 0;
      final task = TimedConnection(
        url,
        timing.beginOpen(),
        routes: routes,
        singleAddressBackup: true,
        tlsDelay: const Duration(milliseconds: 20),
        lookup: (_, {required type}) async =>
            type == InternetAddressType.IPv4 ? [ipv4] : [],
        dial: (address, port) async => ConnectionTask.fromSocket(
          Future<Socket>.value(++count == 1 ? first : backup),
          () {},
        ),
        secure: (socket, host) =>
            socket == first ? slow.future : Future.value(socket),
      ).start();
      expect(await task.socket, same(backup));
      expect(count, 2);
      expect(first.destroyed, isTrue);
      expect(routes.penalty(url.origin, timing.peerId!), 0);
      slow.complete(_Socket());
    },
  );

  test(
    'fast TLS completes without extra dial even if both DNS answers are available',
    () async {
      final seen = <InternetAddress>[];
      final task = TimedConnection(
        Uri.parse('https://example.test/'),
        HttpTiming().beginOpen(),
        singleAddressBackup: true,
        lookup: (host, {required type}) async =>
            type == InternetAddressType.IPv4
            ? [ipv4, InternetAddress('192.0.2.19')]
            : [ipv6],
        dial: (address, port) async {
          seen.add(address);
          return ConnectionTask.fromSocket(
            Future<Socket>.value(_Socket()),
            () {},
          );
        },
        secure: (socket, _) async {
          await Future<void>.delayed(const Duration(milliseconds: 25));
          return socket;
        },
      ).start();
      await task.socket;
      expect(seen, [ipv4]);
    },
  );

  test(
    'failed peer is deferred on retry and a network switch clears the preference',
    () async {
      var now = DateTime.utc(2026);
      final routes = TransportRoutes(now: () => now);
      final seen = <InternetAddress>[];
      Future<Socket> one() => TimedConnection(
        uri,
        HttpTiming().beginOpen(),
        routes: routes,
        lookup: (host, {required type}) async =>
            type == InternetAddressType.IPv4
            ? [ipv4, InternetAddress('192.0.2.10')]
            : [],
        dial: (address, port) async {
          seen.add(address);
          if (seen.length == 1) throw const SocketException('offline test');
          return ConnectionTask.fromSocket(
            Future<Socket>.value(_Socket()),
            () {},
          );
        },
      ).start().socket;
      await one();
      expect(seen, [ipv4, InternetAddress('192.0.2.10')]);
      await one();
      expect(seen.last, InternetAddress('192.0.2.10'));
      now = now.add(const Duration(minutes: 6));
      await one();
      expect(seen.last, InternetAddress('192.0.2.10'));
      routes.report(uri.origin, 'test', 0, stallsMs: 2600);
      expect(routes.penalty(uri.origin, 'test'), greaterThan(0));
      routes.reset();
      routes.report(uri.origin, 'test', 0, failed: true);
      expect(routes.penalty(uri.origin, 'test'), 0);
    },
  );

  test(
    'historical ranking can wait for the faster family and exports only anonymous evidence',
    () async {
      final routes = TransportRoutes();
      final origin = uri.origin;
      routes.report(origin, peerAlias(ipv4), 0, tlsMs: 300, tcpMs: 250);
      for (var i = 0; i < 2; i++) {
        routes.report(origin, peerAlias(ipv6), 0, tlsMs: 70, tcpMs: 60);
      }
      Future<ConnectionTiming> race() async {
        final hop = HttpTiming().beginOpen();
        final task = TimedConnection(
          uri,
          hop,
          routes: routes,
          lookup: (_, {required type}) async =>
              type == InternetAddressType.IPv4 ? [ipv4] : [ipv6],
          dial: (address, _) async =>
              ConnectionTask.fromSocket(Future<Socket>.value(_Socket()), () {}),
        ).start();
        await task.socket;
        return hop;
      }

      final selected = await race();
      expect(selected.peerId, peerAlias(ipv6));
      expect(selected.routeSelection!['tcpDelayMs'], 100);
      expect(selected.routeSelection!['reason'], 'bestHistoricalQuality');
      expect(selected.routeSummary, contains('历史质量优先'));
      routes.report(origin, peerAlias(ipv6), 0, failed: true);
      routes.report(origin, peerAlias(ipv4), 0, tlsMs: 1200);
      final fallback = await race();
      expect(fallback.peerId, peerAlias(ipv4));
      expect(fallback.routeSelection!['reason'], 'avoidDeferred');
      expect(fallback.routeSelection!['deferredCandidates'], hasLength(1));
      final json = jsonEncode(fallback.toJson());
      expect(json, isNot(contains(ipv4.address)));
      expect(json, isNot(contains(ipv6.address)));
    },
  );

  test('avoidPop prefers a different POP over an equal peer', () async {
    final routes = TransportRoutes();
    final origin = uri.origin;
    final other = InternetAddress('192.0.2.10');
    void ok(InternetAddress address, String pop) => routes.report(
      origin,
      peerAlias(address),
      0,
      complete: true,
      stallsMs: 0,
      firstByteMs: 150,
      transferMs: 350,
      pop: pop,
    );
    ok(ipv4, 'LAX');
    ok(other, 'HKG');
    final hop = HttpTiming().beginOpen()..avoidPop = 'LAX';
    final seen = <InternetAddress>[];
    final task = TimedConnection(
      uri,
      hop,
      routes: routes,
      lookup: (_, {required type}) async =>
          type == InternetAddressType.IPv4 ? [ipv4, other] : [],
      dial: (address, _) async {
        seen.add(address);
        return ConnectionTask.fromSocket(
          Future<Socket>.value(_Socket()),
          () {},
        );
      },
      secure: (socket, _) async => socket,
    ).start();
    await task.socket;
    expect(seen.first, other);
    expect(hop.peerId, peerAlias(other));
  });

  test('a penalized handshake waits briefly for a healthy rival', () async {
    final routes = TransportRoutes();
    final url = Uri.parse('https://example.test/photo');
    final other = InternetAddress('192.0.2.10');
    routes.report(url.origin, peerAlias(ipv4), 0, failed: true);
    final hkgSocket = _Socket();
    final laxSocket = _Socket();
    final timing = HttpTiming();
    final task = TimedConnection(
      url,
      timing.beginOpen(),
      routes: routes,
      tcpDelay: const Duration(milliseconds: 20),
      tlsDelay: const Duration(milliseconds: 20),
      lookup: (_, {required type}) async =>
          type == InternetAddressType.IPv4 ? [other, ipv4] : [],
      dial: (address, _) async => ConnectionTask.fromSocket(
        Future<Socket>.value(address == other ? hkgSocket : laxSocket),
        () {},
      ),
      secure: (socket, _) async {
        if (socket == hkgSocket) {
          await Future<void>.delayed(const Duration(milliseconds: 200));
        }
        return socket;
      },
    ).start();
    expect(
      await task.socket.timeout(const Duration(seconds: 2)),
      same(hkgSocket),
    );
    expect(laxSocket.destroyed, isTrue);
    expect(timing.peerId, peerAlias(other));
  });

  test('handshake budget is shared by origin, not by other hosts', () async {
    final routes = TransportRoutes();
    final leases = [
      for (var i = 0; i < 4; i++) await routes.acquire(uri.origin),
    ];
    var acquired = false;
    final next = routes.acquire(uri.origin).then((release) {
      acquired = true;
      release();
    });
    final other = await routes.acquire('https://other.test');
    expect(acquired, isFalse);
    other();
    leases.first();
    await next;
    expect(acquired, isTrue);
    for (final release in leases.skip(1)) {
      release();
    }
  });
  test(
    'A/AAAA supply the actual dial candidates and the losing task is cancelled',
    () async {
      final timing = HttpTiming(network: HttpNetwork.mobile);
      final hop = timing.beginOpen();
      final pending = Completer<Socket>();
      final winner = _Socket();
      final lookups = <InternetAddressType>[];
      final dialed = <InternetAddress>[];
      var cancelled = false;
      final task = TimedConnection(
        uri,
        hop,
        lookup: (host, {required type}) async {
          lookups.add(type);
          return [type == InternetAddressType.IPv4 ? ipv4 : ipv6];
        },
        dial: (address, port) async {
          expect(port, 80);
          dialed.add(address);
          if (address == ipv4) {
            return ConnectionTask.fromSocket(pending.future, () {
              cancelled = true;
              pending.completeError(const SocketException('cancel'));
            });
          }
          return ConnectionTask.fromSocket(Future<Socket>.value(winner), () {});
        },
      ).start();
      expect(await task.socket, same(winner));
      expect(cancelled, isTrue);
      expect(lookups, [InternetAddressType.IPv4, InternetAddressType.IPv6]);
      expect(dialed, [ipv4, ipv6]);
      hop.opened(null, canDetectReuse: true);
      timing
        ..response()
        ..progress(4)
        ..progress(9)
        ..finish(network: HttpNetwork.wifi);
      final map = timing.toJson();
      expect(map['network'], 'mobile');
      expect(map['endNetwork'], 'wifi');
      expect(map['ipFamily'], 'IPv6');
      expect(map['connectionReused'], false);
      expect(map['tcpAttempts'], {'ipv4': 1, 'ipv6': 1});
      final dials = map['tcpDials']! as List<Map<String, Object?>>;
      expect(dials.first['result'], 'superseded');
      expect(dials.last['result'], 'selected');
      expect(dials.last['peerId'], map['peerId']);
      expect(dials.first['peerId'], isNot(map['peerId']));
      expect(jsonEncode(map), isNot(contains('192.0.2.9')));
      expect(map['chunks'], 2);
      expect(map['receivedBytes'], 9);
      expect(map, isNot(contains('tlsMs')));
      for (final name in [
        'tcpMs',
        'dnsMs',
        'responseWaitMs',
        'maxChunkGapMs',
        'bodyMs',
        'firstChunkAfterHeadersMs',
      ]) {
        expect(map[name], isA<int>());
      }
      expect(jsonEncode(map), isNot(contains('2001:db8')));
    },
  );

  test(
    'cancelling during lookup prevents late dials, including the second family',
    () async {
      final pending = Completer<List<InternetAddress>>();
      final timing = HttpTiming();
      var attempts = 0;
      final task = TimedConnection(
        uri,
        timing.beginOpen(),
        lookup: (host, {required type}) => pending.future,
        dial: (address, port) async {
          attempts++;
          throw StateError('late dial');
        },
      ).start();
      final failure = expectLater(task.socket, throwsA(isA<SocketException>()));
      task.cancel();
      timing.finish(error: timeout);
      pending.complete([ipv4]);
      await failure;
      await Future<void>.delayed(Duration.zero);
      expect(attempts, 0);
      expect(timing.phase, 'dns');
      expect(timing.toJson()['dnsMs'], isA<int>());
      expect(timing.toJson(), isNot(contains('tcpMs')));
    },
  );

  test(
    'address literals skip lookup, timeout freezes TCP timing and stops a pending connect',
    () async {
      final timing = HttpTiming();
      final pending = Completer<Socket>();
      final task = TimedConnection(
        Uri.parse('https://[2001:db8::1]/'),
        timing.beginOpen(),
        lookup: (host, {required type}) =>
            throw StateError('unexpected lookup'),
        dial: (address, port) async => ConnectionTask.fromSocket(
          pending.future,
          () => pending.completeError(const SocketException('cancel')),
        ),
      ).start();
      await Future<void>.delayed(Duration.zero);
      final failure = expectLater(task.socket, throwsA(isA<SocketException>()));
      timing.finish(error: timeout);
      task.cancel();
      await failure;
      expect(pending.isCompleted, isTrue);
      expect(timing.phase, 'tcp');
      expect(timing.toJson()['tcpAttempts'], {'ipv4': 0, 'ipv6': 1});
      expect(timing.toJson(), isNot(contains('dnsMs')));
      expect(timing.toJson(), isNot(contains('ipFamily')));
      expect(timing.toJson()['result'], 'connectionTimeout');
    },
  );

  test(
    'dual lookup failure propagates without persisting exception text',
    () async {
      final timing = HttpTiming();
      final task = TimedConnection(
        uri,
        timing.beginOpen(),
        lookup: (host, {required type}) async =>
            throw const SocketException('private dns error'),
        dial: (address, port) async => throw StateError('unexpected dial'),
      ).start();
      await expectLater(task.socket, throwsA(isA<SocketException>()));
      timing.finish(error: const SocketException('private dns error'));
      expect(timing.phase, 'dns');
      expect(jsonEncode(timing.toJson()), isNot(contains('private')));
    },
  );

  test(
    'TLS timeout retains winning family and does not accept late success',
    () {
      final timing = HttpTiming();
      final hop = timing.beginOpen()
        ..fresh(proxy: false, lookup: true)
        ..startTcp(InternetAddressType.IPv4)
        ..connected(InternetAddressType.IPv4, secure: true);
      timing.finish(error: timeout);
      hop.opened(_Info(), canDetectReuse: true);
      final map = timing.toJson();
      expect(map['connectionPhase'], 'tls');
      expect(map['phase'], 'tls');
      expect(map['tlsMs'], isA<int>());
      expect(map['ipFamily'], 'IPv4');
      expect(map, isNot(contains('responseWaitMs')));
      expect(jsonEncode(map), isNot(contains('secret')));
    },
  );

  test(
    'avoidPeer prefers an alternate address when one is available',
    () async {
      final timing = HttpTiming();
      final other = InternetAddress('192.0.2.10');
      final winner = _Socket();
      final dialed = <InternetAddress>[];
      final task = TimedConnection(
        Uri.parse('https://example.test/'),
        timing.beginOpen()..avoidPeer = peerAlias(ipv4),
        lookup: (_, {required type}) async =>
            type == InternetAddressType.IPv4 ? [ipv4, other] : [],
        dial: (address, _) async {
          dialed.add(address);
          return ConnectionTask.fromSocket(
            Future<Socket>.value(address == other ? winner : _Socket()),
            () {},
          );
        },
        secure: (socket, _) async => socket,
      ).start();
      expect(
        await task.socket.timeout(const Duration(seconds: 2)),
        same(winner),
      );
      expect(dialed.single, other);
    },
  );

  test('reuse and proxy avoid fabricating direct DNS/TCP/TLS splits', () {
    final timing = HttpTiming();
    timing.beginOpen().opened(_Info(), canDetectReuse: true);
    timing.response();
    final map = timing.toJson();
    expect(map['connectionReused'], true);
    expect(map['ipFamily'], 'IPv4');
    expect(timing.summary, contains('复用'));
    expect(jsonEncode(map), isNot(contains('192.0.2.9')));
    timing.beginOpen()
      ..fresh(proxy: true, lookup: false)
      ..opened(null, canDetectReuse: true);
    timing
      ..response()
      ..finish();
    final hops = timing.toJson()['connections'] as List<dynamic>;
    expect(hops, hasLength(2));
    expect(hops.last, containsPair('proxy', true));
    for (final hop in hops) {
      for (final key in ['dnsMs', 'tcpMs', 'tlsMs']) {
        expect(hop, isNot(contains(key)));
      }
    }
  });
}
