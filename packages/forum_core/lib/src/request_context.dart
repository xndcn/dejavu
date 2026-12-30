import 'dart:async';

/// Carries scheduling metadata to an adapter without changing domain operations.
abstract final class ForumRequestContext {
  static String get priority =>
      Zone.current[#dejavuRequestPriority] as String? ?? 'user';
  static bool get isRevalidation => Zone.current[#dejavuSwr] == true;

  /// Told how long the scheduler waits before it retries a rate-limited
  /// request, so that a long operation can say why it pauses.
  static void Function(Duration wait)? get onRateLimited =>
      Zone.current[#dejavuRateLimited] as void Function(Duration)?;
  static T run<T>(
    T Function() operation, {
    String? priority,
    bool? revalidation,
    void Function(Duration wait)? onRateLimited,
  }) => runZoned(
    operation,
    zoneValues: {
      #dejavuRequestPriority: ?priority,
      #dejavuSwr: ?revalidation,
      #dejavuRateLimited: ?onRateLimited,
    },
  );
}
