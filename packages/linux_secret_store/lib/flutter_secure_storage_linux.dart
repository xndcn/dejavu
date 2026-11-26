import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';

/// Pure-Dart Linux implementation of [FlutterSecureStoragePlatform] delegating
/// to `secret-tool` (Freedesktop Secret Service / libsecret) over stdin so
/// secrets never appear in process arguments and C++ `libsecret-1-dev` headers
/// are not required to build the Linux desktop bundle.
class FlutterSecureStorageLinux extends FlutterSecureStoragePlatform {
  static void registerWith() {
    FlutterSecureStoragePlatform.instance = FlutterSecureStorageLinux();
  }

  static const String _service = 'com.dejavu.reader';

  @override
  Future<void> write({
    required String key,
    required String value,
    required Map<String, String> options,
  }) async {
    try {
      final proc = await Process.start('secret-tool', <String>[
        'store',
        '--label=Dejavu $key',
        'service',
        _service,
        'key',
        key,
      ]);
      proc.stdin.write(value);
      await proc.stdin.flush();
      await proc.stdin.close();
      final code = await proc.exitCode;
      if (code != 0) {
        final err = await proc.stderr.transform(utf8.decoder).join();
        throw PlatformException(
          code: 'secret_service_unavailable',
          message: err.trim().isEmpty ? 'secret-tool exited with $code' : err,
        );
      }
    } on ProcessException catch (e) {
      throw PlatformException(
        code: 'secret_service_unavailable',
        message: e.message,
      );
    }
  }

  @override
  Future<String?> read({
    required String key,
    required Map<String, String> options,
  }) async {
    try {
      final result = await Process.run('secret-tool', <String>[
        'lookup',
        'service',
        _service,
        'key',
        key,
      ]);
      if (result.exitCode == 0) {
        final out = (result.stdout as String).trim();
        return out.isEmpty ? null : out;
      }
      if (result.exitCode == 1 && (result.stderr as String).trim().isEmpty) {
        return null;
      }
      throw PlatformException(
        code: 'secret_service_unavailable',
        message: (result.stderr as String).trim(),
      );
    } on ProcessException catch (e) {
      throw PlatformException(
        code: 'secret_service_unavailable',
        message: e.message,
      );
    }
  }

  @override
  Future<bool> containsKey({
    required String key,
    required Map<String, String> options,
  }) async => (await read(key: key, options: options)) != null;

  @override
  Future<void> delete({
    required String key,
    required Map<String, String> options,
  }) async {
    try {
      final result = await Process.run('secret-tool', <String>[
        'clear',
        'service',
        _service,
        'key',
        key,
      ]);
      if (result.exitCode != 0 && result.exitCode != 1) {
        throw PlatformException(
          code: 'secret_service_unavailable',
          message: (result.stderr as String).trim(),
        );
      }
    } on ProcessException catch (e) {
      throw PlatformException(
        code: 'secret_service_unavailable',
        message: e.message,
      );
    }
  }

  @override
  Future<Map<String, String>> readAll({
    required Map<String, String> options,
  }) async => const <String, String>{};

  @override
  Future<void> deleteAll({required Map<String, String> options}) async {}
}
