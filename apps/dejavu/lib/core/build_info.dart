import 'dart:io';

/// Compile-time build fingerprint injected by `tool/build_android_release.sh`
/// (with safe local-dev defaults). Used by diagnostic bundles and Variant B
/// feedback reports so obfuscated release stacks match their archived symbols.
abstract final class AppBuildInfo {
  static const _name = String.fromEnvironment(
    'FLUTTER_BUILD_NAME',
    defaultValue: '1.3.0',
  );
  static const _code = String.fromEnvironment(
    'FLUTTER_BUILD_NUMBER',
    defaultValue: '10300',
  );
  static String get semanticVersion => version.split('+').first;

  static const String version = String.fromEnvironment(
    'DEJAVU_APP_VERSION',
    defaultValue: '$_name+$_code',
  );

  static const String gitSha = String.fromEnvironment(
    'DEJAVU_GIT_SHA',
    defaultValue: 'dev',
  );

  static const String buildTime = String.fromEnvironment(
    'DEJAVU_BUILD_TIME',
    defaultValue: '',
  );

  static const String targetPlatform = String.fromEnvironment(
    'DEJAVU_TARGET_PLATFORM',
    defaultValue: '',
  );

  /// Compact identifier such as `v1.3.0+10300 (5d234e8 · android)`.
  static String compactLabel() {
    final os = Platform.operatingSystem;
    final platform = targetPlatform.isNotEmpty ? targetPlatform : os;
    return 'v$version ($gitSha · $platform)';
  }

  /// Canonical symbol archive directory tag (`v<version>-<gitSha>`).
  static String get symbolTag => 'v$version-$gitSha';

  static Map<String, Object?> toJson() => <String, Object?>{
    'version': version,
    'gitSha': gitSha,
    'symbolTag': symbolTag,
    if (buildTime.isNotEmpty) 'buildTime': buildTime,
    if (targetPlatform.isNotEmpty) 'targetPlatform': targetPlatform,
    'os': Platform.operatingSystem,
    'osVersion': Platform.operatingSystemVersion,
  };
}
