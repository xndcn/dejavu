import 'dart:async';

import 'request_timeouts.dart';

/// Shared idle, sustained-low-speed and overall-deadline watchdog for HTTP/2
/// streams and HTTP/1.1 response bodies. Local consumer pauses pause the idle
/// and low-speed timers but not the wall-clock overall deadline.
final class TransferWatchdog {
  TransferWatchdog({
    required this.onTimeout,
    required this.policy,
    required this.deadline,
    required this.idleBudgetMs,
    required this.bytes,
    required this.paused,
  });

  final void Function(HttpTimeoutKind kind, Duration timeout) onTimeout;
  final RequestTimeouts policy;
  final RequestDeadline deadline;
  final int idleBudgetMs;
  final int Function() bytes;
  final bool Function() paused;

  Timer? _idle, _low, _overall;
  final _clock = Stopwatch();
  int _windowStart = 0, _windowStartBytes = 0;
  bool _started = false, _disposed = false;

  /// Starts the overall deadline immediately (before headers arrive).
  void start() {
    if (_disposed) return;
    _started = true;
    _clock.start();
    _armOverall();
  }

  /// Enables body-progress guards once response headers have arrived.
  void startBody() {
    if (_disposed || !_started) return;
    _windowStart = _clock.elapsedMilliseconds;
    _windowStartBytes = bytes();
    _armIdle();
    _armLow();
  }

  void progress() {
    if (_disposed || !_started) return;
    _armIdle();
  }

  void pause() {
    _idle?.cancel();
    _low?.cancel();
  }

  void resume() {
    if (_disposed || !_started) return;
    _windowStart = _clock.elapsedMilliseconds;
    _windowStartBytes = bytes();
    _armIdle();
    _armLow();
  }

  void dispose() {
    _disposed = true;
    _idle?.cancel();
    _low?.cancel();
    _overall?.cancel();
    _idle = _low = _overall = null;
  }

  void _armIdle() {
    _idle?.cancel();
    if (_disposed || paused() || idleBudgetMs <= 0) return;
    _idle = Timer(Duration(milliseconds: idleBudgetMs), () {
      if (_disposed || paused()) return;
      onTimeout(
        bytes() == 0 ? HttpTimeoutKind.firstChunk : HttpTimeoutKind.bodyStall,
        Duration(milliseconds: idleBudgetMs),
      );
    });
  }

  void _armLow() {
    _low?.cancel();
    if (_disposed || paused() || !policy.hasLowSpeedGuard) return;
    _low = Timer(policy.lowSpeedWindow, () {
      if (_disposed || paused()) return;
      final now = _clock.elapsedMilliseconds;
      final elapsed = now - _windowStart;
      final delta = bytes() - _windowStartBytes;
      if (elapsed >= policy.lowSpeedWindow.inMilliseconds &&
          delta * 1000 < policy.minBytesPerSecond * elapsed) {
        onTimeout(HttpTimeoutKind.lowSpeed, Duration(milliseconds: elapsed));
        return;
      }
      _windowStart = now;
      _windowStartBytes = bytes();
      _armLow();
    });
  }

  void _armOverall() {
    _overall?.cancel();
    if (_disposed) return;
    final remaining = deadline.remainingMs;
    if (remaining <= 0) {
      onTimeout(HttpTimeoutKind.overall, policy.overall);
      return;
    }
    _overall = Timer(Duration(milliseconds: remaining), () {
      if (_disposed) return;
      if (!deadline.expired) {
        _armOverall();
        return;
      }
      onTimeout(HttpTimeoutKind.overall, policy.overall);
    });
  }
}
