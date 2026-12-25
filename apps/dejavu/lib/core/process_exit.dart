import 'dart:io';

import 'package:flutter/services.dart';

/// Why an earlier process of this app ended.
enum ProcessExit {
  /// Native code crashed.
  crash,

  /// The reader or the system ended it for a reason unrelated to its work,
  /// such as swiping the app away.
  harmless,

  /// No record, or one that fits both, such as a kill for lack of memory.
  unknown,
}

typedef ProcessExitLookup = Future<ProcessExit> Function(int pid);

const _channel = MethodChannel('dejavu/process_exit');

/// Asks Android 11 and later. Other systems keep no such record.
Future<ProcessExit> previousProcessExit(int pid) async {
  if (!Platform.isAndroid) return ProcessExit.unknown;
  try {
    final record = await _channel.invokeListMethod<int>('reason', pid);
    return switch (record) {
      [final reason, final status] => androidProcessExit(reason, status),
      _ => ProcessExit.unknown,
    };
  } on PlatformException {
    return ProcessExit.unknown;
  } on MissingPluginException {
    return ProcessExit.unknown;
  }
}

/// Reads `ApplicationExitInfo.getReason` and `getStatus`.
ProcessExit androidProcessExit(int reason, int status) => switch (reason) {
  5 => ProcessExit.crash, // CRASH_NATIVE
  // SIGNALED by ILL, TRAP, ABRT, BUS, FPE, SEGV or SYS. SIGKILL may be the
  // low memory killer, which some devices do not report as such.
  2 when const {4, 5, 6, 7, 8, 11, 31}.contains(status) => ProcessExit.crash,
  // EXIT_SELF, PERMISSION_CHANGE, USER_REQUESTED (also swiping the app away),
  // USER_STOPPED, DEPENDENCY_DIED, FREEZER, PACKAGE_STATE_CHANGE and
  // PACKAGE_UPDATED.
  1 || 8 || 10 || 11 || 12 || 14 || 15 || 16 => ProcessExit.harmless,
  _ => ProcessExit.unknown,
};
