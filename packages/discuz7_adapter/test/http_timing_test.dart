import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:discuz7_adapter/discuz7_adapter.dart';
import 'package:discuz7_adapter/src/timed_connection.dart';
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
