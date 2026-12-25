import 'dart:async';
import 'dart:io';

import 'package:shared_preferences/shared_preferences.dart';

import 'build_info.dart';
import 'process_exit.dart';

/// Stops a native inference crash from turning into a launch crash loop.
///
/// A signal such as SIGILL inside ONNX Runtime kills the process, so no Dart
/// error handler sees it. The first inference per model therefore leaves a
/// marker on disk before it enters native code and replaces it once the call
/// returns. After one success the model is trusted, with no further writes,
/// until the app or OS version changes.
///
/// A marker still there on the next launch means the process ended in between,
/// which swiping the app away does as well. The system's exit record tells the
/// two apart. Without a clear record only the second time in a row counts.
class InferenceCrashGuard {
  /// [feature] keeps the markers of each on-device feature apart.
  InferenceCrashGuard(
    this._prefs,
    String feature, {
    String? environment,
    ProcessExitLookup exit = previousProcessExit,
    int? processId,
  }) : _prefix = '$feature.probe.',
       _exit = exit,
       _pid = processId ?? pid,
       _environment =
           environment ??
           '${AppBuildInfo.version}|${Platform.operatingSystemVersion}';

  /// Unexplained interruptions in a row that count as a crash.
  static const _limit = 2;

  final SharedPreferences _prefs;
  final String _prefix, _environment;
  final ProcessExitLookup _exit;
  final int _pid;

  /// The last unproven run of any feature, by the store they share.
  static final _last = Expando<Future<void>>();

  String get _trusted => 'ok|$_environment';

  /// Followed by the process id and the earlier unexplained interruptions.
  String get _running => 'run|$_environment|';

  /// Followed by the unexplained interruptions so far.
  String get _again => 'again|$_environment|';

  Iterable<String> get _interrupted => _prefs
      .getKeys()
      .where((key) => key.startsWith(_prefix))
      .where((key) => '${_prefs.get(key)}'.startsWith(_running))
      .toList();

  /// Whether an earlier process died of inference on this app and OS version.
  /// An update may carry the fix, so older markers do not count. The answer
  /// stays the same until [clear], so that the caller can store its switch
  /// first.
  Future<bool> crashed() async {
    var crashed = false;
    for (final key in _interrupted) {
      final [process, count] = _prefs
          .getString(key)!
          .substring(_running.length)
          .split('|');
      final misses = int.parse(count);
      switch (await _exit(int.parse(process))) {
        case ProcessExit.harmless:
          await _retry(key, misses);
        case ProcessExit.unknown when misses + 1 < _limit:
          await _retry(key, misses + 1);
        case ProcessExit.crash || ProcessExit.unknown:
          crashed = true;
      }
    }
    return crashed;
  }

  Future<void> _retry(String key, int misses) => misses == 0
      ? _prefs.remove(key)
      : _prefs.setString(key, '$_again$misses');

  Future<void> clear() async {
    for (final key in _interrupted) {
      await _prefs.remove(key);
    }
  }

  bool trusts(String model) => _prefs.getString('$_prefix$model') == _trusted;

  Future<T> run<T>(String model, Future<T> Function() inference) async {
    if (trusts(model)) return inference();
    // One at a time, or a crash would be blaming every feature at work.
    final before = _last[_prefs];
    final done = Completer<void>();
    _last[_prefs] = done.future;
    try {
      if (before != null) await before;
      return trusts(model) ? await inference() : await _prove(model, inference);
    } finally {
      done.complete();
    }
  }

  Future<T> _prove<T>(String model, Future<T> Function() inference) async {
    final key = '$_prefix$model';
    final value = _prefs.getString(key) ?? '';
    final misses = value.startsWith(_again)
        ? int.parse(value.substring(_again.length))
        : 0;
    var completed = false;
    try {
      // Must reach disk before native code runs.
      await _prefs.setString(key, '$_running$_pid|$misses');
      final result = await inference();
      completed = true;
      return result;
    } finally {
      if (completed) {
        await _prefs.setString(key, _trusted);
      } else {
        await _retry(key, misses);
      }
    }
  }
}
