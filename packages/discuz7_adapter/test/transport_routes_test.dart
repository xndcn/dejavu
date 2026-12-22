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
      for (final seconds in [300, 900, 3600, 7200, 7200, 7200]) {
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
      expect(sample().remainingMs, greaterThan(7000000));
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
      expect(sample().strikes, 0);
      routes.report(origin, peer, 0, failed: true);
      expect(sample().remainingMs, 300000);
      expect(routes.estimate('https://other.test', peer).samples, 0);
      now = now.add(const Duration(minutes: 5));
      expect(sample().samples, 9);
      now = now.add(const Duration(hours: 25));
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
    expect(sample().remainingMs, 300000);
    for (var i = 0; i < 128; i++) {
      routes.report(origin, 'p$i', 0, failed: true);
    }
    expect(sample().remainingMs, 0);
  });
  test(
    'adaptive idle and handshake budgets stay bounded by caller timeouts',
    () {
      expect(routes.idleTimeoutMs(origin, null, fallbackMs: 6000), 2000);
      routes.report(
        origin,
        peer,
        0,
        complete: true,
        stallsMs: 0,
        firstByteMs: 698,
        transferMs: 800,
      );
      expect(routes.idleTimeoutMs(origin, peer, fallbackMs: 6000), 2094);
      expect(routes.idleTimeoutMs(origin, peer, fallbackMs: 1500), 1500);
      expect(routes.idleTimeoutMs(origin, peer, fallbackMs: 0), 0);
      expect(
        routes.idleTimeoutMs(origin, peer, fallbackMs: 20000, floorMs: 8000),
        8000,
      );
      expect(
        routes.idleTimeoutMs(origin, peer, fallbackMs: 6000, floorMs: 8000),
        6000,
      );
      expect(routes.connectTimeoutMs(origin, fallbackMs: 10000), 5000);
      routes.report(origin, 'fast', 0, tcpMs: 100, tlsMs: 300);
      expect(
        routes.connectTimeoutMs(origin, peer: 'fast', fallbackMs: 10000),
        3000,
      );
      expect(routes.connectTimeoutForOrigin(origin, fallbackMs: 10000), 3000);
      expect(routes.connectTimeoutMs(origin, peer: 'fast', fallbackMs: 45), 45);
      expect(routes.connectTimeoutForOrigin(origin, fallbackMs: 45), 45);
    },
  );
  test('response-header budget adapts to history and respects the caller', () {
    expect(routes.headerTimeoutMs(origin, null, fallbackMs: 6000), 6000);
    expect(routes.headerTimeoutMs(origin, null, fallbackMs: 20000), 8000);
    routes.report(
      origin,
      peer,
      0,
      complete: true,
      stallsMs: 0,
      firstByteMs: 698,
      transferMs: 800,
    );
    expect(routes.headerTimeoutMs(origin, peer, fallbackMs: 20000), 4490);
    expect(routes.headerTimeoutMs(origin, peer, fallbackMs: 1000), 1000);
    expect(routes.headerTimeoutMs(origin, peer, fallbackMs: 0), 0);
  });
  test('switch benefit prefers clear wins, respects cooldown and recovery', () {
    expect(routes.switchBenefit(origin, peer), isFalse);
    expect(routes.switchBenefit(origin, peer, connectionWide: true), isTrue);
    void sample(String id, {required int bodyMs, required int firstByteMs}) {
      routes.report(
        origin,
        id,
        0,
        complete: true,
        stallsMs: 0,
        firstByteMs: firstByteMs,
        transferMs: firstByteMs + bodyMs,
        bytes: 100000,
      );
    }

    sample(peer, bodyMs: 900, firstByteMs: 100);
    sample('better', bodyMs: 200, firstByteMs: 100);
    expect(routes.bestAlternative(origin, peer), isNotNull);
    expect(routes.switchBenefit(origin, peer, remainingBytes: 100000), isTrue);
    expect(
      routes.switchBenefit(origin, 'better', remainingBytes: 100000),
      isFalse,
    );
    routes.recordSwitch(origin);
    expect(routes.switchBenefit(origin, peer, remainingBytes: 100000), isFalse);
    routes.report(origin, peer, 0, failed: true);
    expect(routes.switchBenefit(origin, peer, remainingBytes: 100000), isTrue);
  });
  test('stall timeout defers a route without counting a failure', () {
    routes.report(
      origin,
      peer,
      0,
      stallTimeout: true,
      stallsMs: 2000,
      complete: false,
    );
    expect(sample().failures, 0);
    expect(sample().samples, 0);
    expect(sample().reason, RouteFailure.stalled);
    expect(sample().remainingMs, inInclusiveRange(299000, 300000));
  });
  test(
    'POP penalties propagate to other peers and survive beyond five minutes',
    () {
      void ok(String id, String pop) => routes.report(
        origin,
        id,
        0,
        complete: true,
        stallsMs: 0,
        firstByteMs: 140,
        transferMs: 320,
        pop: pop,
      );
      ok('lax-a', 'LAX');
      ok('lax-b', 'LAX');
      ok('hkg', 'HKG');
      now = now.add(const Duration(minutes: 6));
      expect(routes.estimate(origin, 'lax-b').samples, 1);
      routes.report(
        origin,
        'lax-a',
        0,
        stallTimeout: true,
        stallsMs: 2000,
        pop: 'LAX',
      );
      final sibling = routes.estimate(origin, 'lax-b');
      expect(sibling.remainingMs, inInclusiveRange(299000, 300000));
      expect(sibling.reason, RouteFailure.stalled);
      expect(sibling.penalty, greaterThan(0));
      expect(routes.estimate(origin, 'hkg').remainingMs, 0);
      expect(routes.estimate(origin, 'hkg').penalty, 0);
      now = now.add(const Duration(minutes: 6));
      expect(routes.estimate(origin, 'lax-b').remainingMs, 0);
      expect(routes.estimate(origin, 'lax-b').penalty, greaterThan(0));
      expect(routes.bestAlternative(origin, 'lax-a'), isNotNull);
      ok('lax-a', 'LAX');
      expect(routes.estimate(origin, 'lax-b').penalty, 0);
      now = now.add(const Duration(hours: 25));
      expect(routes.estimate(origin, 'lax-b').samples, 0);
    },
  );
  test('stale peer history does not attribute failures to an old POP', () {
    routes.report(
      origin,
      peer,
      0,
      complete: true,
      stallsMs: 0,
      firstByteMs: 120,
      transferMs: 300,
      pop: 'LAX',
    );
    now = now.add(const Duration(hours: 25));
    routes.report(
      origin,
      'fresh',
      0,
      complete: true,
      stallsMs: 0,
      firstByteMs: 120,
      transferMs: 300,
      pop: 'LAX',
    );
    routes.report(
      origin,
      peer,
      0,
      failed: true,
      reason: RouteFailure.transport,
    );
    expect(routes.estimate(origin, 'fresh').remainingMs, 0);
  });
  test(
    'data-plane failure attributes to a known POP but connect failure does not',
    () {
      routes.report(
        origin,
        peer,
        0,
        complete: true,
        stallsMs: 0,
        firstByteMs: 120,
        transferMs: 300,
        pop: 'LAX',
      );
      routes.report(
        origin,
        'other',
        0,
        complete: true,
        stallsMs: 0,
        firstByteMs: 120,
        transferMs: 300,
        pop: 'LAX',
      );
      routes.report(
        origin,
        peer,
        0,
        failed: true,
        reason: RouteFailure.connectTimeout,
      );
      expect(routes.estimate(origin, 'other').remainingMs, 0);
      routes.report(
        origin,
        peer,
        0,
        failed: true,
        reason: RouteFailure.transport,
      );
      expect(routes.estimate(origin, 'other').remainingMs, greaterThan(0));
    },
  );
}
