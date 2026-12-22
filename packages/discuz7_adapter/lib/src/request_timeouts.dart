/// Explicit per-request timeout layers. Connect, response headers, first
/// byte/body idle, low-speed progress and the overall deadline fail with
/// distinct kinds while remaining compatible with Dio's timeout errors.
enum HttpTimeoutKind {
  connect,
  responseHeaders,
  firstChunk,
  bodyStall,
  lowSpeed,
  overall,
}

final class HttpTimeout implements Exception {
  const HttpTimeout(this.kind);
  final HttpTimeoutKind kind;
  @override
  String toString() => 'HttpTimeout(${kind.name})';
}

/// Caller-provided budgets attached to [RequestOptions.extra]. Transport
/// budgets derived from route history stay shorter when they are safer.
final class RequestTimeouts {
  const RequestTimeouts({
    required this.overall,
    this.lowSpeedWindow = Duration.zero,
    this.minBytesPerSecond = 0,
    this.bodyIdleFloor = Duration.zero,
  });

  final Duration overall;
  final Duration lowSpeedWindow;
  final int minBytesPerSecond;

  /// Minimum body idle budget for responses that may legitimately pause
  /// between flushes, such as dynamically generated forum pages.
  final Duration bodyIdleFloor;

  static const thumbnail = RequestTimeouts(
    overall: Duration(seconds: 20),
    lowSpeedWindow: Duration(seconds: 4),
    minBytesPerSecond: 512,
  );
  static const original = RequestTimeouts(
    overall: Duration(seconds: 120),
    lowSpeedWindow: Duration(seconds: 10),
    minBytesPerSecond: 512,
  );
  static const page = RequestTimeouts(
    overall: Duration(seconds: 45),
    lowSpeedWindow: Duration(seconds: 10),
    minBytesPerSecond: 512,
    bodyIdleFloor: Duration(seconds: 8),
  );

  static const extraKey = 'dejavu.requestTimeouts';

  static RequestTimeouts fromExtra(Map<String, dynamic> extra) {
    final value = extra[extraKey];
    return value is RequestTimeouts ? value : page;
  }

  bool get hasLowSpeedGuard =>
      lowSpeedWindow.inMilliseconds > 0 && minBytesPerSecond > 0;
}

/// Shared clock for one attempt. Created by the adapter before connection
/// setup so the overall deadline includes DNS, connect, headers and body.
final class RequestDeadline {
  RequestDeadline(this.overall) : _watch = Stopwatch()..start();

  final Duration overall;
  final Stopwatch _watch;

  int get elapsedMs => _watch.elapsedMilliseconds;
  int get remainingMs {
    final remaining = overall.inMilliseconds - _watch.elapsedMilliseconds;
    return remaining > 0 ? remaining : 0;
  }

  bool get expired => remainingMs <= 0;

  static const extraKey = 'dejavu.requestDeadline';

  static RequestDeadline? fromExtra(Map<String, dynamic> extra) {
    final value = extra[extraKey];
    return value is RequestDeadline ? value : null;
  }
}
