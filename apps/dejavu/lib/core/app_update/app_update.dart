import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../build_info.dart';
import '../deferred_work.dart';
import '../providers.dart';
import 'platform.dart';
import 'release.dart';
import 'update_service.dart';

final appUpdateProvider = ChangeNotifierProvider<AppUpdate>((ref) {
  return AppUpdate(
    prefs: ref.watch(appDependenciesProvider).prefs,
    service: UpdateService(
      currentVersion: AppBuildInfo.semanticVersion,
      cacheDir: getApplicationCacheDirectory,
      dio: Dio(
        BaseOptions(
          connectTimeout: const Duration(seconds: 12),
          receiveTimeout: const Duration(seconds: 30),
        ),
      ),
    ),
    platform: Platform.isAndroid ? const UpdatePlatform() : null,
  );
});

/// First login may finish long after the app's first rasterized frame.
class UpdateStartup extends ConsumerStatefulWidget {
  const UpdateStartup({required this.child, super.key});
  final Widget child;
  @override
  ConsumerState<UpdateStartup> createState() => _UpdateStartupState();
}

class _UpdateStartupState extends ConsumerState<UpdateStartup> {
  IdleTask? _task;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await WidgetsBinding.instance.waitUntilFirstFrameRasterized;
      if (!mounted) return;
      _task = runWhenIdle(
        () => unawaited(ref.read(appUpdateProvider).startup()),
        debugLabel: 'check releases',
      );
    });
  }

  @override
  void dispose() {
    _task?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

enum UpdatePhase {
  unchecked,
  checking,
  latest,
  available,
  skipped,
  downloading,
  verifying,
  verifyFailed,
  ready,
  permissionRequired,
  installing,
}

class AppUpdate extends ChangeNotifier {
  AppUpdate({
    required this.prefs,
    required this.service,
    this.platform,
    this.now = DateTime.now,
  });
  final SharedPreferences prefs;
  final UpdateService service;
  final UpdatePlatform? platform;
  final DateTime Function() now;

  static const _auto = 'appUpdateAutoCheck';
  static const _skip = 'appUpdateSkippedTag';
  static const _etag = 'appUpdateEtag';
  static const _last = 'appUpdateLastCheckedAtMs';
  static const _cache = 'appUpdateCachedReleaseJson';

  UpdatePhase phase = UpdatePhase.unchecked;
  AppRelease? _cached;
  AppRelease? release;
  List<String> _abis = [];
  ReleaseAsset? apk;
  DownloadProgress? progress;
  VerifiedApk? _verified;
  String? fingerprint;
  String? error;
  int cacheBytes = 0;
  bool _disposed = false;
  bool _startupDone = false;
  bool _awaitingPermission = false;
  bool _cleaning = false;
  Future<void>? _initializing;
  CancelToken? _cancel;

  String get version => service.currentVersion;
  bool get autoCheckUpdates => prefs.getBool(_auto) ?? true;
  bool get android => platform != null;
  String get systemLabel =>
      !android ? 'linux' : apk?.abi ?? _abis.firstOrNull ?? 'Android';
  String? get badge =>
      phase == UpdatePhase.skipped ||
          (phase == UpdatePhase.checking && prefs.containsKey(_skip))
      ? null
      : release?.label;
  bool get busy =>
      _cleaning ||
      switch (phase) {
        UpdatePhase.checking ||
        UpdatePhase.verifying ||
        UpdatePhase.downloading ||
        UpdatePhase.installing => true,
        _ => false,
      };
  double? get fraction =>
      progress == null ? null : progress!.receivedBytes / progress!.totalBytes;
  String get downloadLabel =>
      fraction == null ? '下载中' : '下载 ${(fraction! * 100).floor()}%';
  String? get capsule => badge == null
      ? null
      : switch (phase) {
          UpdatePhase.downloading => downloadLabel,
          UpdatePhase.ready || UpdatePhase.permissionRequired => '安装 $badge',
          _ => '升级 $badge',
        };

  void _emit() {
    if (!_disposed) notifyListeners();
  }

  Future<void> initialize() => _initializing ??= _initialize();
  Future<void> _initialize() async {
    final cached = prefs.getString(_cache);
    if (cached != null) {
      try {
        _cached = AppRelease.parse(jsonDecode(cached) as Map<String, dynamic>);
      } catch (_) {
        // An unreadable cache must not authorize a conditional GET.
      }
    }
    if (platform != null) {
      try {
        _abis = await platform!.getSupportedAbis();
      } catch (_) {
        // Only universal packages can be offered without ABI information.
      }
    }
    if (_cached != null) _apply(_cached);
    _emit();
  }

  Future<void> startup() async {
    if (_startupDone) return;
    _startupDone = true;
    await initialize();
    if (_disposed || busy || _verified != null) return;
    if (android) {
      try {
        await clearUpdateCache();
      } on Exception {
        // A missing cache directory must not interrupt a silent check.
      }
    }
    if (!_disposed && autoCheckUpdates) await check(silent: true);
  }

  void _apply(AppRelease? next) {
    final current = ReleaseVersion.parse(version)!;
    final skipped = ReleaseVersion.parse(prefs.getString(_skip) ?? '');
    _cached = next;
    release = next != null && next.version.compareTo(current) > 0 ? next : null;
    apk = android ? release?.apkFor(_abis) : null;
    if (release == null) {
      phase = UpdatePhase.latest;
    } else if (skipped != null && release!.version.compareTo(skipped) <= 0) {
      phase = UpdatePhase.skipped;
    } else {
      phase = UpdatePhase.available;
      if (skipped != null) unawaited(prefs.remove(_skip));
    }
  }

  Future<void> check({bool silent = false}) async {
    await initialize();
    if (busy || _disposed) return;
    final last = prefs.getInt(_last);
    final elapsed = now().millisecondsSinceEpoch - (last ?? 0);
    if (silent &&
        last != null &&
        elapsed >= 0 &&
        elapsed < const Duration(hours: 12).inMilliseconds) {
      return;
    }
    final before = phase;
    error = null;
    phase = UpdatePhase.checking;
    _emit();
    try {
      final result = await service.latest(
        cached: _cached,
        etag: prefs.getString(_etag),
      );
      if (_disposed) return;
      final next = result.release;
      final unchanged = identical(next, _cached);
      if (!unchanged) {
        // Never persist a new validator paired with stale metadata.
        await prefs.remove(_etag);
        if (next == null) {
          await prefs.remove(_cache);
        } else {
          await prefs.setString(_cache, jsonEncode(next));
        }
      }
      if (result.etag != null) await prefs.setString(_etag, result.etag!);
      await prefs.setInt(_last, now().millisecondsSinceEpoch);
      if (_verified case final verified?) {
        final candidate = next?.apkFor(_abis);
        // A fresh 200 can replace SHA256SUMS without changing the APK name
        // or length. A missing digest must never compare equal to another null.
        final samePackage =
            candidate != null &&
            candidate.url == apk?.url &&
            candidate.size == apk?.size &&
            (unchanged || candidate.digest == verified.sha256);
        if (!samePackage || !await verified.file.exists()) {
          _forgetFile();
          if (!samePackage) {
            try {
              await verified.file.delete();
            } on FileSystemException {
              // A reclaimed or locked cache entry is no longer installable.
            }
          }
          await _refreshBytes();
        }
      }
      _apply(next);
      if (_verified != null) phase = before;
    } catch (_) {
      phase = before;
      if (!silent) error = '无法检查更新，请稍后重试。';
    }
    _emit();
  }

  Future<void> setAutoCheck(bool value) async {
    await prefs.setBool(_auto, value);
    _emit();
  }

  Future<void> skip() async {
    if (busy || release == null) return;
    phase = UpdatePhase.skipped;
    error = null;
    _forgetFile();
    _emit();
    await prefs.setString(_skip, release!.tag);
  }

  Future<void> reveal() async {
    if (phase != UpdatePhase.skipped || busy) return;
    phase = UpdatePhase.available;
    _emit();
    await prefs.remove(_skip);
  }

  Future<void> refreshCacheSize() async {
    if (!android || busy) return;
    await _refreshBytes();
    _emit();
  }

  Future<void> _refreshBytes() async {
    try {
      final size = await service.inspectUpdateCacheBytes();
      if (phase != UpdatePhase.downloading) cacheBytes = size;
    } on Exception {
      // Best effort. Package cache files can disappear at any time.
    }
  }

  void _forgetFile() {
    _verified = null;
    fingerprint = null;
    _awaitingPermission = false;
  }

  Future<void> clearUpdateCache() async {
    if (!android || busy) return;
    _cleaning = true;
    _emit();
    try {
      await service.clearUpdateCache();
      if (_verified != null) {
        _forgetFile();
        phase = UpdatePhase.available;
      }
    } finally {
      await _refreshBytes();
      _cleaning = false;
      _emit();
    }
  }

  void cancel() => _cancel?.cancel();

  Future<void> download() async {
    if (busy || badge == null || apk == null || _verified != null) return;
    error = null;
    progress = null;
    fingerprint = null;
    phase = UpdatePhase.downloading;
    final token = CancelToken();
    _cancel = token;
    _emit();
    try {
      _verified = await service.download(
        release: release!,
        apk: apk!,
        cancel: token,
        onProgress: (value) {
          progress = value;
          cacheBytes = value.receivedBytes;
          _emit();
        },
        onVerifying: (digest) {
          fingerprint = digest;
          phase = UpdatePhase.verifying;
          _emit();
        },
      );
      phase = UpdatePhase.ready;
    } on VerificationFailure catch (failure) {
      phase = UpdatePhase.verifyFailed;
      error = failure.reason;
    } catch (_) {
      phase = UpdatePhase.available;
      if (!token.isCancelled) error = '下载失败，请检查网络与存储空间后重试。';
    } finally {
      _cancel = null;
      await _refreshBytes();
      _emit();
    }
  }

  Future<void> openSettings() async {
    if (phase != UpdatePhase.permissionRequired || busy) return;
    _awaitingPermission = true;
    try {
      await platform!.openUnknownSourcesSettings();
    } catch (_) {
      _awaitingPermission = false;
      error = '无法打开系统设置，请手动允许安装未知应用。';
      _emit();
    }
  }

  Future<void> onResume() async {
    if (!_awaitingPermission || phase != UpdatePhase.permissionRequired) return;
    _awaitingPermission = false;
    await install();
  }

  Future<void> install() async {
    final verified = _verified;
    if (busy || verified == null || _disposed) return;
    final file = verified.file;
    phase = UpdatePhase.installing;
    error = null;
    _emit();
    try {
      if (!await file.exists()) {
        _forgetFile();
        phase = UpdatePhase.available;
        error = '安装包已被回收，请重新下载。';
        await _refreshBytes();
      } else if (!await platform!.canRequestPackageInstalls()) {
        phase = UpdatePhase.permissionRequired;
      } else if (!_disposed) {
        final status = await platform!.installApk(file.path, verified.sha256);
        if (status == 'verifyFailed') {
          _forgetFile();
          phase = UpdatePhase.verifyFailed;
          try {
            if (await file.exists()) await file.delete();
            error = '安装包已改变，已自动删除损坏文件。';
          } on FileSystemException {
            error = '安装包已改变，已阻止安装，请清理临时安装包缓存。';
          }
          await _refreshBytes();
        } else if (status == 'success') {
          _forgetFile();
          release = null;
          phase = UpdatePhase.latest;
        } else {
          phase = UpdatePhase.ready;
          error = switch (status) {
            'aborted' => null,
            'conflict' => '安装包与已安装的应用冲突。请核对签名，调试版和正式版无法直接互相覆盖。',
            _ => '安装失败，请确认应用签名和系统兼容性。',
          };
        }
      }
    } catch (_) {
      phase = UpdatePhase.ready;
      error = '无法启动安装程序，请重试或使用浏览器下载。';
    }
    _emit();
  }

  @override
  void dispose() {
    _disposed = true;
    cancel();
    service.dio.close(force: true);
    super.dispose();
  }
}
