import 'dart:async';

/// Lets a running tool replace the detail line of its own step.
///
/// A zone binds each concurrent tool call to its step, as with images.
abstract final class ToolStepDetail {
  static T run<T>(void Function(String detail) update, T Function() body) =>
      runZoned(body, zoneValues: {ToolStepDetail: update});

  static void report(String detail) =>
      (Zone.current[ToolStepDetail] as void Function(String)?)?.call(detail);
}
