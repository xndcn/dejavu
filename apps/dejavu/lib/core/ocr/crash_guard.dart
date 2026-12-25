import 'dart:io';

import 'package:shared_preferences/shared_preferences.dart';

import '../build_info.dart';
import 'models.dart';

/// Stops a native inference crash from turning into a launch crash loop.
///
/// A signal such as SIGILL inside ONNX Runtime kills the process, so no Dart
/// error handler sees it. The first inference per model therefore leaves a
/// marker on disk before it enters native code and replaces it once the call
/// returns. A marker still there on the next launch means the process died in
/// between. After one success the model is trusted, with no further writes,
/// until the app or OS version changes.
///
/// The user killing the app during that first inference looks the same. The
/// only cost is switching OCR on again.
class OcrCrashGuard {
  OcrCrashGuard(this._prefs, {String? environment})
    : _environment =
          environment ??
          '${AppBuildInfo.version}|${Platform.operatingSystemVersion}';

  final SharedPreferences _prefs;
  final String _environment;
  final _active = <OcrModel, int>{};

  String get _running => 'run|$_environment';
  String get _trusted => 'ok|$_environment';
  static String _key(OcrModel model) => 'ocr.probe.${model.name}';

  /// Whether an earlier process died during inference on this app and OS
  /// version. An update may carry the fix, so older markers do not count.
  bool get crashed =>
      OcrModel.values.any((m) => _prefs.getString(_key(m)) == _running);

  Future<void> clear() async {
    for (final model in OcrModel.values) {
      if (_prefs.getString(_key(model)) == _running) {
        await _prefs.remove(_key(model));
      }
    }
  }

  Future<T> run<T>(OcrModel model, Future<T> Function() inference) async {
    final key = _key(model);
    if (_prefs.getString(key) == _trusted) return inference();
    _active[model] = (_active[model] ?? 0) + 1;
    var completed = false;
    try {
      // Must reach disk before native code runs.
      await _prefs.setString(key, _running);
      final result = await inference();
      completed = true;
      return result;
    } finally {
      final left = _active[model]! - 1;
      _active[model] = left;
      if (completed) {
        await _prefs.setString(key, _trusted);
      } else if (left == 0 && _prefs.getString(key) == _running) {
        await _prefs.remove(key);
      }
    }
  }
}
