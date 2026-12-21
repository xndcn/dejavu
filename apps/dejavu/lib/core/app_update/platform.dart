import 'package:flutter/services.dart';

class UpdatePlatform {
  const UpdatePlatform();
  static const _channel = MethodChannel('io.dejavu.reader/app_update');

  Future<List<String>> getSupportedAbis() async =>
      await _channel.invokeListMethod<String>('getSupportedAbis') ?? [];
  Future<bool> canRequestPackageInstalls() async =>
      await _channel.invokeMethod<bool>('canRequestPackageInstalls') ?? false;
  Future<void> openUnknownSourcesSettings() =>
      _channel.invokeMethod<void>('openUnknownSourcesSettings');
  Future<String?> installApk(String path, String sha256) => _channel
      .invokeMethod<String>('installApk', {'filePath': path, 'sha256': sha256});
}
