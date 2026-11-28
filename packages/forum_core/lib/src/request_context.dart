import 'dart:async';

/// Carries scheduling metadata to an adapter without changing domain operations.
abstract final class ForumRequestContext {
  static String get priority =>
      Zone.current[#dejavuRequestPriority] as String? ?? 'user';
  static bool get isRevalidation => Zone.current[#dejavuSwr] == true;
  static T run<T>(
    T Function() operation, {
    String? priority,
    bool? revalidation,
  }) => runZoned(
    operation,
    zoneValues: {#dejavuRequestPriority: ?priority, #dejavuSwr: ?revalidation},
  );
}
