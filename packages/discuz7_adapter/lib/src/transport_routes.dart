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
  final _switches = <String, DateTime>{};
  int _generation = 0;
  int get generation => _generation;

  void reset() {
    _generation++;
    _quality.clear();
    _pops.clear();
    _switches.clear();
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
    bool stallTimeout = false,
  }) {
    if (generation != _generation) return;
    final now = _now();
    final observedPop = pop != null && RegExp(r'^[A-Z]{3}$').hasMatch(pop)
        ? pop
        : null;
    final prior = _quality[(origin, peer)];
    final knownPop = prior != null && prior.alive(now) ? prior.lastPop : null;
    // A TLS failure cannot be attributed to a previously seen POP. Data-plane
    // failures (headers, body stalls and timeouts) can.
    final popTarget =
        observedPop ??
        (((failed &&
                    reason != RouteFailure.connect &&
                    reason != RouteFailure.connectTimeout) ||
                stallTimeout ||
                (stallsMs != null && stallsMs >= 2000))
            ? knownPop
            : null);

    void record(Map<(String, String), _Quality> table, String id, int limit) {
      final key = (origin, id);
      final old = table.remove(key);
      final q = old != null && old.alive(now) ? old : _Quality(now);
      q.age(now);
      q.attempts++;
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
        }
        if (stallTimeout || (stallsMs != null && stallsMs >= 2000)) {
          q.penalize(now, RouteFailure.stalled);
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
            q.recover();
          }
        }
      }
      table[key] = q;
      if (table.length > limit) table.remove(table.keys.first);
    }

    record(_quality, peer, 128);
    if (popTarget != null) record(_pops, popTarget, 32);
  }

  RouteEstimate estimate(String origin, String peer) {
    final now = _now();
    final q = _quality[(origin, peer)];
    if (q == null || !q.alive(now)) return const RouteEstimate();
    final pop = _pops[(origin, q.lastPop)];
    final popAlive = pop != null && pop.alive(now);
    final usePop = popAlive && pop.attempts >= 3;
    final score = q.score(now);
    final peerRemaining = q.until?.difference(now).inMilliseconds ?? 0;
    final popRemaining = popAlive
        ? pop.until?.difference(now).inMilliseconds ?? 0
        : 0;
    final remaining = math.max(0, math.max(peerRemaining, popRemaining));
    final usePopReason = popRemaining > peerRemaining;
    return RouteEstimate(
      quality: usePop ? score * .75 + pop.score(now) * .25 : score,
      popQuality: usePop ? pop.score(now).round() : null,
      samples: q.samples,
      failures: q.consecutive,
      strikes: math.max(q.strikes, popAlive ? pop.strikes : 0),
      remainingMs: remaining,
      reason: remaining > 0 ? (usePopReason ? pop?.reason : q.reason) : null,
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

  /// Byte-progress idle budget for a response body. Uses the EWMA time to
  /// first byte when available and stays within 2-5 s unless a request asked
  /// for something shorter or a caller-specific floor applies. Never extends
  /// a caller's explicit timeout.
  int idleTimeoutMs(
    String origin,
    String? peer, {
    required int fallbackMs,
    int floorMs = 0,
  }) {
    if (fallbackMs <= 0) return fallbackMs;
    final q = peer == null ? null : estimate(origin, peer);
    final observed =
        q?.firstByte ??
        (q?.tcp != null && q?.tls != null ? q!.tcp! + q.tls! : null);
    final adaptive = ((observed ?? 500) * 3).round().clamp(2000, 5000);
    final budget = math.max(adaptive, floorMs);
    return math.min(fallbackMs, budget);
  }

  /// Response-header budget. Uses observed first-byte or handshake history
  /// when available and stays within 4-15 s unless the caller asked for less.
  int headerTimeoutMs(String origin, String? peer, {required int fallbackMs}) {
    if (fallbackMs <= 0) return fallbackMs;
    final q = peer == null ? null : estimate(origin, peer);
    final observed =
        q?.firstByte ??
        (q?.tcp != null && q?.tls != null ? q!.tcp! + q.tls! : null);
    final budget = observed == null
        ? 8000
        : (observed * 5 + 1000).round().clamp(4000, 15000);
    return math.min(fallbackMs, budget);
  }

  /// Remember an actual connection migration so speculative prewarming does
  /// not flap between near-equal routes right after a switch.
  void recordSwitch(String origin) {
    final now = _now();
    _switches.remove(origin);
    _switches[origin] = now;
    if (_switches.length > 128) _switches.remove(_switches.keys.first);
  }

  bool inSwitchCooldown(String origin) {
    final last = _switches[origin];
    return last != null &&
        _now().difference(last) < const Duration(seconds: 10);
  }

  RouteEstimate? bestAlternative(String origin, String? currentPeer) {
    final now = _now();
    RouteEstimate? best;
    String? bestId;
    for (final entry in _quality.entries) {
      if (entry.key.$1 != origin || entry.key.$2 == currentPeer) continue;
      if (!entry.value.alive(now)) continue;
      final candidate = estimate(origin, entry.key.$2);
      if (candidate.remainingMs > 0) continue;
      if (best == null || candidate.rank < best.rank) {
        best = candidate;
        bestId = entry.key.$2;
      }
    }
    return bestId == null ? null : best;
  }

  /// Whether opening a speculative connection or migrating is expected to pay
  /// off. Connection-wide stalls justify a fresh socket even without a second
  /// address; a single stalled stream on the only known route waits for the
  /// request timeout instead of paying for an unproven handshake.
  bool switchBenefit(
    String origin,
    String? currentPeer, {
    int? remainingBytes,
    bool connectionWide = false,
  }) {
    if (connectionWide) return true;
    final current = currentPeer == null ? null : estimate(origin, currentPeer);
    if (current != null && current.remainingMs > 0) return true;
    if (inSwitchCooldown(origin)) return false;
    final alt = bestAlternative(origin, currentPeer);
    if (alt == null) return false;
    if (current == null) return true;
    if (alt.quality >= current.quality + 6) return true;
    final rate = current.kbps, altRate = alt.kbps;
    if (rate == null || altRate == null || rate <= 0 || altRate <= 0) {
      return false;
    }
    final bytes = remainingBytes ?? 65536;
    double predicted(RouteEstimate q, double kbps) {
      final body = bytes * 8 / kbps;
      return (q.firstByte ?? 500) + body * (1 + (q.stallRatio ?? .15));
    }

    final currentMs = predicted(current, rate);
    final altMs = predicted(alt, altRate);
    return altMs < currentMs * .8 && currentMs - altMs >= 250;
  }

  /// Handshake budget. A stalled single-address connect should not wait ten
  /// seconds before the caller can retry with fresh DNS answers. History
  /// narrows the default 5 s cap but never extends a caller's timeout.
  int connectTimeoutMs(String origin, {String? peer, required int fallbackMs}) {
    if (fallbackMs <= 0) return fallbackMs;
    final q = peer == null ? null : estimate(origin, peer);
    final observed = q != null && (q.tcp != null || q.tls != null)
        ? (q.tcp ?? 0) + (q.tls ?? 0)
        : null;
    final budget = observed == null
        ? 5000
        : (observed * 4 + 1000).round().clamp(3000, 8000);
    return math.min(fallbackMs, budget);
  }

  /// Origin-wide handshake budget for a new connection before an address is
  /// selected. Uses the fastest known handshake history for this origin.
  int connectTimeoutForOrigin(String origin, {required int fallbackMs}) {
    if (fallbackMs <= 0) return fallbackMs;
    final now = _now();
    int? observed;
    for (final entry in _quality.entries) {
      if (entry.key.$1 != origin || !entry.value.alive(now)) continue;
      final tcp = entry.value.tcp, tls = entry.value.tls;
      if (tcp == null && tls == null) continue;
      final sum = ((tcp ?? 0) + (tls ?? 0)).round();
      if (observed == null || sum < observed) observed = sum;
    }
    final budget = observed == null
        ? 5000
        : (observed * 4 + 1000).clamp(3000, 8000);
    return math.min(fallbackMs, budget);
  }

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
  int samples = 0, consecutive = 0, handshakes = 0, attempts = 0, strikes = 0;

  static const _backoffSeconds = [300, 900, 3600, 7200];
  static const _historyRetention = Duration(hours: 24);

  bool alive(DateTime now) => now.difference(updated) < _historyRetention;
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
    strikes++;
    failureRate = _blend(failureRate, 1);
    defer(
      now,
      _backoffSeconds[math.min(strikes - 1, _backoffSeconds.length - 1)],
      cause,
    );
  }

  void penalize(DateTime now, RouteFailure cause) {
    strikes++;
    defer(
      now,
      _backoffSeconds[math.min(strikes - 1, _backoffSeconds.length - 1)],
      cause,
    );
  }

  void recover() {
    consecutive = 0;
    strikes = 0;
    until = null;
    reason = null;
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
    this.strikes = 0,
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
  final int samples, failures, strikes, remainingMs;
  final double? tcp, tls, firstByte, kbps, failureRate, stallRatio;
  final String? lastPop;
  final int? popQuality;
  final RouteFailure? reason;
  final bool adaptive;

  int get penalty => remainingMs > 0
      ? 1000 + failures + strikes
      : math.max(0, (84 - quality).round()) + strikes * 4;
  double get rank => remainingMs > 0
      ? 200 + failures + strikes + (100 - quality) / 100
      : 100 - quality + strikes * 4;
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
