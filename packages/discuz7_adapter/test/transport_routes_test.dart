import 'package:discuz7_adapter/discuz7_adapter.dart';
import 'package:test/test.dart';

void main() {
  const origin = 'https://img02.4d4y.com';
  const peer = 'abcdef012345';
  late DateTime now;
  late TransportRoutes routes;
  RouteEstimate sample() => routes.estimate(origin, peer);
  setUp(() {
    now = DateTime.utc(2026);
    routes = TransportRoutes(now: () => now);
  });
  test(
    'backoff counts independent failures, full recovery alone clears it',
    () {
      for (final seconds in [15, 30, 60, 120, 300, 300]) {
        routes.report(origin, peer, 0, failed: true);
        expect(sample().remainingMs, seconds * 1000);
        now = now.add(const Duration(seconds: 1));
      }
      routes.report(origin, peer, 0, tlsMs: 100);
      expect(sample().failures, 6);
      routes.report(
        origin,
        peer,
        0,
        stallsMs: 2100,
        complete: true,
        firstByteMs: 150,
        transferMs: 2450,
      );
      expect(sample().remainingMs, greaterThan(45000));
      routes.report(
        origin,
        peer,
        0,
        stallsMs: 0,
        complete: true,
        firstByteMs: 140,
        transferMs: 400,
      );
      expect(sample().remainingMs, 0);
      expect(sample().failures, 0);
      routes.report(origin, peer, 0, failed: true);
      expect(sample().remainingMs, 15000);
      expect(routes.estimate('https://other.test', peer).samples, 0);
      now = now.add(const Duration(minutes: 5));
      expect(sample().samples, 0);
    },
  );
  test('millisecond differences, history, adaptive bounds and age decay', () {
    routes.report(origin, peer, 0, tcpMs: 30, tlsMs: 100);
    routes.report(origin, 'other', 0, tcpMs: 450, tlsMs: 950);
    expect(
      sample().quality,
      greaterThan(routes.estimate(origin, 'other').quality),
    );
    expect(sample().tlsDelay.inMilliseconds, 650);
    routes.report(origin, peer, 0, tcpMs: 40, tlsMs: 200);
    expect(sample().tls, 130);
    expect(sample().tcpDelay.inMilliseconds, 100);
    expect(sample().tlsDelay.inMilliseconds, 350);
    routes.report(origin, 'other', 0, tcpMs: 450, tlsMs: 950);
    final other = routes.estimate(origin, 'other');
    expect(other.tcpDelay.inMilliseconds, 400);
    expect(other.tlsDelay.inMilliseconds, 1000);
    final score = sample().quality;
    now = now.add(const Duration(seconds: 90));
    expect(sample().quality, closeTo((score + 84) / 2, .01));
  });
  test(
    'only trustworthy throughput samples and observed POPs affect estimates',
    () {
      void success(int bytes, int duration) => routes.report(
        origin,
        peer,
        0,
        complete: true,
        stallsMs: 0,
        firstByteMs: 120,
        bytes: bytes,
        transferMs: duration,
        pop: 'HKG',
      );
      success(50000, 400);
      success(80000, 160);
      expect(sample().kbps, isNull);
      expect(sample().popQuality, isNull);
      success(100000, 520);
      expect(sample().kbps, 2000);
      final popScore = sample().popQuality;
      expect(popScore, isNotNull);
      routes.report(
        origin,
        peer,
        0,
        failed: true,
        reason: RouteFailure.connectTimeout,
      );
      expect(sample().popQuality, popScore);
      expect(sample().toJson()['lastKnownPop'], 'HKG');
      routes.reset();
      routes.report(origin, peer, 0, failed: true);
      expect(sample().samples, 0);
      expect(sample().lastPop, isNull);
    },
  );
  test('bounded per origin and peer with distinct soft cooldowns', () {
    routes.report(origin, peer, 0, slow: true);
    expect(sample().remainingMs, 30000);
    routes.report(origin, peer, 0, stallsMs: 2000);
    expect(sample().remainingMs, 45000);
    for (var i = 0; i < 128; i++) {
      routes.report(origin, 'p$i', 0, failed: true);
    }
    expect(sample().remainingMs, 0);
  });
}
