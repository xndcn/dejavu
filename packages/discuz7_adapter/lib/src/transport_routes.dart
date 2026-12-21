import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;

enum RouteFailure { connect, connectTimeout, transport, stalled, slowHandshake }

/// Only aggregate, process-local samples. No DNS addresses, network identifiers,
/// credentials or URLs are retained in a route decision.
final class TransportRoutes {
  TransportRoutes({DateTime Function()? now}) : _now = now ?? DateTime.now;
  final DateTime Function() _now;
  final _quality = <(String, String), _Quality>{};
  final _pops = <(String, String), _Quality>{};
  final _gates = <String, _Gate>{};
  int _generation = 0;
  int get generation => _generation;

  void reset() {
    _generation++;
    _quality.clear();
    _pops.clear();
  }

  void report(
    String origin,
    String peer,
    int generation, {
    bool failed = false,
    bool slow = false,
    RouteFailure? reason,
    int? tcpMs,
    int? tlsMs,
    int? stallsMs,
    int? firstByteMs,
    int? transferMs,
    int? bytes,
    String? pop,
    bool complete = false,
  }) {
    if (generation != _generation) return;
    final now = _now();
    final observedPop = pop != null && RegExp(r'^[A-Z]{3}$').hasMatch(pop)
        ? pop
        : null;

    void record(Map<(String, String), _Quality> table, String id, int limit) {
      final key = (origin, id);
      final old = table.remove(key);
      final q = old != null && old.alive(now) ? old : _Quality(now);
      q.age(now);
      if (observedPop != null) q.lastPop = observedPop;
      if (failed) {
        q.fail(now, reason ?? RouteFailure.connect);
      } else if (slow) {
        q.defer(now, 30, RouteFailure.slowHandshake);
      } else {
        if (tlsMs != null) {
          q.handshakes++;
          q.tls = _blend(q.tls, tlsMs);
          if (tcpMs != null) q.tcp = _blend(q.tcp, tcpMs);
        }
        if (stallsMs != null) {
          final total = math.max(1, transferMs ?? stallsMs);
          q.stallRatio = _blend(q.stallRatio, (stallsMs / total).clamp(0, 1));
          if (stallsMs >= 2000) q.defer(now, 45, RouteFailure.stalled);
        }
        if (complete) {
          q.samples++;
          q.failureRate = _blend(q.failureRate, 0);
          if (firstByteMs != null) {
            q.firstByte = _blend(q.firstByte, firstByteMs);
          }
          // Tiny thumbnails and sub-RTT bursts are poor bandwidth samples.
          final bodyMs = (transferMs ?? 0) - (firstByteMs ?? 0);
          if (bytes != null && bytes >= 65536 && bodyMs >= 200) {
            q.kbps = _blend(q.kbps, bytes * 8 / bodyMs);
          }
          if ((stallsMs ?? 0) == 0 && (firstByteMs ?? 0) < 1500) {
            q.consecutive = 0;
            q.until = null;
            q.reason = null;
          }
        }
      }
      table[key] = q;
      if (table.length > limit) table.remove(table.keys.first);
    }

    record(_quality, peer, 128);
    // A TLS failure cannot be attributed to a previously seen POP.
    if (observedPop != null) record(_pops, observedPop, 32);
  }

  RouteEstimate estimate(String origin, String peer) {
    final now = _now();
    final q = _quality[(origin, peer)];
    if (q == null || !q.alive(now)) return const RouteEstimate();
    final pop = _pops[(origin, q.lastPop)];
    final usePop = pop != null && pop.alive(now) && pop.samples >= 3;
    final score = q.score(now);
    final remaining = q.until?.difference(now).inMilliseconds ?? 0;
    return RouteEstimate(
      quality: usePop ? score * .9 + pop.score(now) * .1 : score,
      popQuality: usePop ? pop.score(now).round() : null,
      samples: q.samples,
      failures: q.consecutive,
      remainingMs: math.max(0, remaining),
      reason: remaining > 0 ? q.reason : null,
      tcp: q.tcp,
      tls: q.tls,
      firstByte: q.firstByte,
      kbps: q.kbps,
      failureRate: q.failureRate,
      stallRatio: q.stallRatio,
      lastPop: q.lastPop,
      adaptive: q.handshakes >= 2,
    );
  }

  int penalty(String origin, String peer) => estimate(origin, peer).penalty;

  // Only give outstanding DNS a short grace period if there is evidence that
  // another family may contain a better route. Never dial a cached address.
  bool waitForAlternative(String origin, RouteEstimate first) {
    if (first.penalty > 0) return true;
    final now = _now();
    return _quality.entries.any(
      (e) =>
          e.key.$1 == origin &&
          e.value.alive(now) &&
          e.value.score(now) > first.quality + 1 &&
          e.value.until?.isAfter(now) != true,
    );
  }

  /// Limit handshakes across concurrent readers and independent connection pools.
  Future<void Function()> acquire(String origin) async {
    final gate = _gates.putIfAbsent(origin, _Gate.new);
    if (gate.running >= 4) {
      final waiter = Completer<void>();
      gate.waiters.add(waiter);
      await waiter.future;
    } else {
      gate.running++;
    }
    return () {
      if (gate.waiters.isNotEmpty) {
        gate.waiters.removeFirst().complete();
      } else if (--gate.running == 0) {
        _gates.remove(origin);
      }
    };
  }
}

double _blend(double? old, num sample) =>
    old == null ? sample.toDouble() : old * .7 + sample * .3;

final class _Quality {
  _Quality(this.updated);
  DateTime updated;
  DateTime? until;
  RouteFailure? reason;
  String? lastPop;
  double? tcp, tls, firstByte, stallRatio, failureRate, kbps;
  int samples = 0, consecutive = 0, handshakes = 0;

  bool alive(DateTime now) =>
      now.difference(updated) < const Duration(minutes: 5);
  double _weight(DateTime now) => math
      .pow(.5, math.max(0, now.difference(updated).inMilliseconds) / 90000)
      .toDouble();

  void age(DateTime now) {
    // Decay old failures even when a new handshake precedes the next body.
    if (failureRate != null) failureRate = failureRate! * _weight(now);
    updated = now;
  }

  void defer(DateTime now, int seconds, RouteFailure cause) {
    final end = now.add(Duration(seconds: seconds));
    if (until == null || end.isAfter(until!)) {
      until = end;
      reason = cause;
    }
  }

  void fail(DateTime now, RouteFailure cause) {
    samples++;
    consecutive++;
    failureRate = _blend(failureRate, 1);
    defer(
      now,
      const [15, 30, 60, 120, 300][math.min(consecutive - 1, 4)],
      cause,
    );
  }

  double score(DateTime now) {
    final cost =
        35 * (failureRate ?? 0) +
        20 * ((tls ?? 400) / 2000).clamp(0, 1) +
        20 * (stallRatio ?? .15) +
        15 * ((firstByte ?? 500) / 2000).clamp(0, 1) +
        10 * (1 - (kbps ?? 1000) / 2000).clamp(0, 1);
    return 84 + (16 - cost) * _weight(now);
  }
}

final class RouteEstimate {
  const RouteEstimate({
    this.quality = 84,
    this.samples = 0,
    this.failures = 0,
    this.remainingMs = 0,
    this.reason,
    this.tcp,
    this.tls,
    this.firstByte,
    this.kbps,
    this.failureRate,
    this.stallRatio,
    this.lastPop,
    this.popQuality,
    this.adaptive = false,
  });
  final double quality;
  final int samples, failures, remainingMs;
  final double? tcp, tls, firstByte, kbps, failureRate, stallRatio;
  final String? lastPop;
  final int? popQuality;
  final RouteFailure? reason;
  final bool adaptive;

  int get penalty =>
      remainingMs > 0 ? 1000 + failures : math.max(0, (84 - quality).round());
  double get rank =>
      remainingMs > 0 ? 200 + failures + (100 - quality) / 100 : 100 - quality;
  Duration get tcpDelay => Duration(
    milliseconds: adaptive && tcp != null
        ? (tcp! * 1.5).round().clamp(100, 400)
        : 250,
  );
  Duration get tlsDelay => Duration(
    milliseconds: adaptive && tls != null
        ? (tls! * 1.6).round().clamp(350, 1000)
        : 650,
  );

  Map<String, Object?> toJson() => {
    'qualityScore': quality.round(),
    'sampleCount': samples,
    'consecutiveFailures': failures,
    'tcpEwmaMs': ?tcp?.round(),
    'tlsEwmaMs': ?tls?.round(),
    'ttfbEwmaMs': ?firstByte?.round(),
    'throughputKbps': ?kbps?.round(),
    'failureRate': ?failureRate,
    'stallRatio': ?stallRatio,
    'lastKnownPop': ?lastPop,
    'popQualityScore': ?popQuality,
    if (remainingMs > 0) ...{
      'remainingMs': remainingMs,
      'deferredFor': ?reason?.name,
    },
  };
}

final class _Gate {
  int running = 0;
  final waiters = Queue<Completer<void>>();
}
