import 'dart:io';

import 'package:flutter/services.dart';

const _channel = MethodChannel('dejavu/power');

/// Whether the device draws power from outside. Reports `true` when that is
/// unknown or there is no battery, so "only while charging" never blocks work
/// forever on a desktop.
Future<bool> deviceCharging() async {
  try {
    if (Platform.isAndroid) {
      return await _channel.invokeMethod<bool>('isCharging') ?? true;
    }
    if (Platform.isLinux) {
      return await linuxCharging(Directory('/sys/class/power_supply'));
    }
  } on PlatformException {
    // Fall through to unknown.
  } on MissingPluginException {
    // Fall through to unknown.
  } on FileSystemException {
    // Fall through to unknown.
  }
  return true;
}

/// Reads the kernel's power supplies below [root].
Future<bool> linuxCharging(Directory root) async {
  if (!await root.exists()) return true;
  var battery = false;
  await for (final entry in root.list()) {
    Future<String?> read(String name) async {
      final file = File('${entry.path}/$name');
      return await file.exists() ? (await file.readAsString()).trim() : null;
    }

    if (await read('type') == 'Battery') {
      // A wireless mouse also reports a battery, with device scope.
      if (await read('scope') != 'Device') battery = true;
    } else if (await read('online') == '1') {
      return true;
    }
  }
  return !battery;
}
