import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

/// Persistent disk cache for UCenter avatars (`<cacheDir>/avatars/<uid>.jpg`).
/// - 30-day TTL, 2 MiB single-file limit, atomic temp-file swap, 500 MiB LRU cap.
typedef AvatarCacheStats = ({int fileCount, int totalBytes});

class AvatarDiskCache {
  Future<AvatarCacheStats> inspectStats() =>
      compute(_scan, (path: directory?.path, clear: false));
  Future<int> clearAll() async =>
      (await compute(_scan, (path: directory?.path, clear: true))).fileCount;
  static AvatarCacheStats _scan(({String? path, bool clear}) args) {
    var count = 0, bytes = 0;
    final path = args.path;
    if (path != null && Directory(path).existsSync()) {
      for (final file in Directory(
        path,
      ).listSync(followLinks: false).whereType<File>()) {
        if (!file.path.endsWith('.jpg')) continue;
        try {
          final size = file.lengthSync();
          if (args.clear) file.deleteSync();
          count++;
          bytes += size;
        } on PathNotFoundException {
          continue;
        }
      }
    }
    return (fileCount: count, totalBytes: bytes);
  }

  AvatarDiskCache(
    this.directory, {
    this.ttl = const Duration(days: 30),
    this.maxFileBytes = 2 * 1024 * 1024,
    this.maxTotalBytes = 500 * 1024 * 1024,
    Future<Uint8List?> Function(Uri uri)? fetcher,
  }) : _fetcher = fetcher ?? _defaultFetch;

  final Directory? directory;
  final Duration ttl;
  final int maxFileBytes;
  final int maxTotalBytes;
  final Future<Uint8List?> Function(Uri uri) _fetcher;

  final Map<String, Future<Uint8List?>> _inFlight =
      <String, Future<Uint8List?>>{};

  Future<void>? _trimTask;
  bool _trimRequested = false;

  Future<Uint8List?> load(String userId, Uri uri) {
    final numeric = int.tryParse(userId);
    if (numeric == null || numeric <= 0) return Future<Uint8List?>.value(null);
    return _inFlight.putIfAbsent(userId, () async {
      try {
        return await _loadInternal(userId, uri);
      } finally {
        unawaited(_inFlight.remove(userId));
      }
    });
  }

  Future<Uint8List?> _loadInternal(String userId, Uri uri) async {
    final dir = directory;
    final file = dir == null ? null : File(p.join(dir.path, '$userId.jpg'));
    Uint8List? staleBytes;

    if (file != null) {
      try {
        final stat = await file.stat();
        if (stat.type == FileSystemEntityType.file) {
          final bytes = await file.readAsBytes();
          if (bytes.isNotEmpty) {
            if (DateTime.now().difference(stat.modified) <= ttl) return bytes;
            staleBytes = bytes;
          }
        }
      } on FileSystemException {
        // A concurrent eviction is a cache miss.
      }
    }

    final downloaded = await _fetcher(uri);
    if (downloaded != null &&
        downloaded.isNotEmpty &&
        downloaded.length <= maxFileBytes) {
      if (file != null && dir != null) {
        try {
          await dir.create(recursive: true);
          final tmp = File('${file.path}.download');
          await tmp.writeAsBytes(downloaded, flush: true);
          await tmp.rename(file.path);
          unawaited(enforceCap());
        } catch (_) {}
      }
      return downloaded;
    }
    return staleBytes;
  }

  Future<void> evictCorrupted(String userId) async {
    final dir = directory;
    if (dir == null) return;
    final file = File(p.join(dir.path, '$userId.jpg'));
    try {
      await file.delete();
    } on FileSystemException {
      // The cache file may already have been evicted.
    }
  }

  Future<void> enforceCap() {
    final dir = directory;
    if (dir == null) return Future<void>.value();
    _trimRequested = true;
    return _trimTask ??= Future.microtask(() async {
      try {
        while (_trimRequested) {
          _trimRequested = false;
          await compute(_trimFiles, (path: dir.path, maxBytes: maxTotalBytes));
        }
      } finally {
        _trimTask = null;
      }
    });
  }

  static void _trimFiles(({String path, int maxBytes}) cache) {
    final dir = Directory(cache.path);
    try {
      final files = <({File file, FileStat stat})>[];
      var total = 0;
      for (final entry in dir.listSync(followLinks: false)) {
        if (entry is! File || !entry.path.endsWith('.jpg')) continue;
        final stat = entry.statSync();
        if (stat.type != FileSystemEntityType.file) continue;
        files.add((file: entry, stat: stat));
        total += stat.size;
      }
      if (total <= cache.maxBytes) return;
      files.sort((a, b) => a.stat.modified.compareTo(b.stat.modified));
      for (final entry in files) {
        if (total <= cache.maxBytes) break;
        // Keep avatars refreshed since the scan. Their write requests another pass.
        final current = entry.file.statSync();
        if (current.modified != entry.stat.modified ||
            current.size != entry.stat.size) {
          continue;
        }
        entry.file.deleteSync();
        total -= entry.stat.size;
      }
    } on FileSystemException {
      // Cache maintenance is best effort (including a missing directory).
    }
  }

  static Future<Uint8List?> _defaultFetch(Uri uri) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
    try {
      final req = await client.getUrl(uri);
      final res = await req.close().timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) return null;
      final builder = BytesBuilder(copy: false);
      await for (final chunk in res) {
        builder.add(chunk);
        if (builder.length > 2 * 1024 * 1024) return null;
      }
      return builder.takeBytes();
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }
}

/// Custom [ImageProvider] backed by [AvatarDiskCache] with DPR-clamped decoding.
@immutable
class AvatarImageProvider extends ImageProvider<AvatarImageProvider> {
  const AvatarImageProvider({
    required this.cache,
    required this.userId,
    required this.uri,
    this.cacheDimension = 128,
  });

  final AvatarDiskCache cache;
  final String userId;
  final Uri uri;
  final int cacheDimension;

  @override
  Future<AvatarImageProvider> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture<AvatarImageProvider>(this);

  @override
  ImageStreamCompleter loadImage(
    AvatarImageProvider key,
    ImageDecoderCallback decode,
  ) {
    return MultiFrameImageStreamCompleter(
      codec: _loadAsync(decode),
      scale: 1.0,
      debugLabel: 'Avatar($userId)',
    );
  }

  Future<ui.Codec> _loadAsync(ImageDecoderCallback decode) async {
    final bytes = await cache.load(userId, uri);
    if (bytes == null || bytes.isEmpty) {
      throw StateError('Avatar unavailable for uid=$userId');
    }
    try {
      final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
      return await decode(
        buffer,
        getTargetSize: (w, h) => ui.TargetImageSize(
          width: w > cacheDimension ? cacheDimension : w,
          height: h > cacheDimension ? cacheDimension : h,
        ),
      );
    } catch (_) {
      await cache.evictCorrupted(userId);
      rethrow;
    }
  }

  @override
  bool operator ==(Object other) =>
      other is AvatarImageProvider &&
      other.userId == userId &&
      other.uri == uri &&
      other.cacheDimension == cacheDimension;

  @override
  int get hashCode => Object.hash(userId, uri, cacheDimension);
}
