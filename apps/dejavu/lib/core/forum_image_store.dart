import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:discuz7_adapter/discuz7_adapter.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:forum_core/forum_core.dart'
    show forumImageKey, normalizeImageUrl, ForumCancellation;
import 'package:path/path.dart' as p;

import 'deferred_work.dart';
import 'forum_avif.dart';

enum ImageTransferPhase { idle, queued, loading, ready, failed }

enum ImagePriority { background, visible, urgent }

typedef ImageDimensions = ({int width, int height});
typedef ImageCacheStats = ({int totalBytes, int fileCount});

final class ForumImageSource {
  const ForumImageSource(
    this.fullUrl, {
    this.thumbUrl,
    this.referer,
    this.validate,
  });
  final String fullUrl;
  final String? thumbUrl;
  final Uri? referer;
  final Future<String?> Function(Uri)? validate;
}

final class CachedForumImage {
  const CachedForumImage(this.file, this.bytes, this.info);

  final File file;
  final int bytes;
  final ForumImageInfo info;
}

final class ForumImageInfo {
  const ForumImageInfo(this.dimensions, this.mimeExt, this.animated);

  final ImageDimensions dimensions;
  final String mimeExt;
  final bool animated;
}

final class ImageTransfer {
  const ImageTransfer(
    this.phase, {
    this.receivedBytes = 0,
    this.totalBytes,
    this.image,
    String? mimeExt,
    bool animated = false,
  }) : _mimeExt = mimeExt,
       _animated = animated;

  final ImageTransferPhase phase;
  final int receivedBytes;
  final int? totalBytes;
  final CachedForumImage? image;
  final String? _mimeExt;
  final bool _animated;

  File? get file => image?.file;
  ImageDimensions? get dimensions => image?.info.dimensions;
  String? get mimeExt => image?.info.mimeExt ?? _mimeExt;
  bool get animated => image?.info.animated ?? _animated;

  double? get fraction {
    final total = totalBytes;
    return total == null || total <= 0
        ? null
        : (receivedBytes / total).clamp(0.0, 1.0);
  }

  bool get pending =>
      phase == ImageTransferPhase.queued || phase == ImageTransferPhase.loading;
}

typedef _UnindexedFile = ({File file, FileStat stat, String? extensionHint});

final class _InFlightImageTask {
  _InFlightImageTask(this.source, this.url, this.thumbnail, this.priority);

  final ForumImageSource source;
  final String url;
  final bool thumbnail;
  final token = CancelToken();
  final result = Completer<CachedForumImage?>();
  ImagePriority priority;
  ImagePriority? explicitPriority;
  bool started = false;
}

/// Shared disk files and download state for reader slots, darkroom pages and
/// exports. Viewport demand owns only queued automatic requests.
///
/// Startup never waits for the cache. [initialize] (or the first request)
/// reads the disk index in a background isolate, and the store becomes
/// [isReady] when that read is merged:
/// - Before then, synchronous lookups ([cached], [imageInfo], [watch]) report
///   nothing, and every request, registration, trim and clear waits for
///   [ready]. A file already on disk is therefore never downloaded again.
///   Listenables handed out early switch to `ready` when the index lands, and
///   [revision] ticks.
/// - Files the index does not describe (a legacy or lost index) still need a
///   header check and a small decode. That pass runs after [adoptAfter], one
///   file per idle moment, and a request for such a file checks it first.
final class ForumImageStore {
  ForumImageStore(
    this.directory, {
    Dio? dio,
    this.forumBase,
    this.cookieHeader,
    this.maxBytes = defaultMaxBytes,
    this.fullConcurrency = 2,
    this.thumbnailConcurrency = 4,
    this.adoptAfter,
  }) : assert(fullConcurrency > 0 && thumbnailConcurrency > 0),
       _dio =
           dio ??
           Dio(
             BaseOptions(
               connectTimeout: const Duration(seconds: 10),
               receiveTimeout: const Duration(seconds: 20),
             ),
           ),
       _ownsDio = dio == null;

  static const defaultMaxBytes = 300 * 1024 * 1024;
  static const _dimensionLimit = 2048;
  static const _indexVersion = 2;

  final Directory? directory;
  final Dio _dio;
  final bool _ownsDio;
  final Uri? forumBase;
  final Future<String?> Function(Uri uri)? cookieHeader;
  final int maxBytes;
  final int fullConcurrency;
  final int thumbnailConcurrency;

  /// Awaited once before files missing from the index are checked, so that
  /// work never competes with the first frame (production passes
  /// `waitUntilFirstFrameRasterized`).
  final Future<void> Function()? adoptAfter;

  final _tasks = <String, _InFlightImageTask>{};
  final _states = <String, ValueNotifier<ImageTransfer>>{};
  final _images = <String, CachedForumImage>{};
  final _dimensions = <String, ForumImageInfo>{};
  final _thumbs = <String, Set<String>>{};
  final _originalKeys = <String>{};
  final _visible = <String, Set<Object>>{};
  final _gallery = <String, Set<Object>>{};
  final _providers = <String, Set<ImageProvider<Object>>>{};
  final _lastTouch = <String, DateTime>{};
  final _unindexed = <String, _UnindexedFile>{};
  final _adopting = <String, Future<CachedForumImage?>>{};
  final _revision = ValueNotifier<int>(0);
  ValueListenable<int> get revision => _revision;

  var _fullRunning = 0, _thumbRunning = 0;
  bool _clearing = false, _closed = false;
  Future<void> _disk = Future<void>.value();
  Future<void>? _trim;
  bool _trimRequested = false;
  late bool _isReady = directory == null;
  Completer<void>? _readyGate;
  Future<void>? _settled;

  static String normalize(String url) => normalizeImageUrl(url);
  static String fileKey(String url) => forumImageKey(url);

  String? thumbnailUrl(ForumImageSource source) {
    final raw = source.thumbUrl;
    if (raw == null || raw.isEmpty) return null;
    final thumb = normalize(raw);
    return thumb == normalize(source.fullUrl) ? null : thumb;
  }

  ImageTransfer _state(String url) {
    final image = cached(url);
    return image == null
        ? const ImageTransfer(ImageTransferPhase.idle)
        : _ready(image);
  }

  ValueListenable<ImageTransfer> watch(String url) {
    url = normalize(url);
    return _states.putIfAbsent(fileKey(url), () => ValueNotifier(_state(url)));
  }

  CachedForumImage? cached(String url) => _images[fileKey(url)];

  CachedForumImage? bestCached(ForumImageSource source) {
    final full = cached(source.fullUrl);
    if (full != null) return full;
    final thumb = thumbnailUrl(source);
    return thumb == null ? null : cached(thumb);
  }

  ForumImageInfo? imageInfo(ForumImageSource source) {
    final key = fileKey(source.fullUrl);
    final cachedInfo = cached(source.fullUrl)?.info;
    if (cachedInfo != null) return cachedInfo;
    final info = _dimensions.remove(key);
    if (info != null) _dimensions[key] = info;
    return info;
  }

  void register(ForumImageSource source) {
    if (!_isReady) {
      // Thumbnail links are merged into the index once it has loaded.
      unawaited(ready.then((_) => register(source)));
      return;
    }
    final full = normalize(source.fullUrl);
    final key = fileKey(full);
    final newOriginal = _originalKeys.add(key);
    final thumb = thumbnailUrl(source);
    final newLink =
        thumb != null && _thumbs.putIfAbsent(full, () => {}).add(thumb);
    if (!_clearing &&
        !_closed &&
        (newOriginal || newLink) &&
        _images.containsKey(key)) {
      unawaited(
        _onDisk(() async {
          await _retireThumbnails(full);
          await _writeIndex();
        }),
      );
    }
  }

  /// Whether the disk index has been read. Until then [cached] and
  /// [imageInfo] return null even for files on disk.
  bool get isReady => _isReady;

  /// Completes once the disk index is merged. Starts reading it if needed.
  /// Never completes with an error: an unreadable cache starts empty.
  Future<void> get ready {
    if (_isReady) return Future<void>.value();
    _start();
    return _readyGate!.future;
  }

  /// Starts reading the disk index without blocking the caller's frame.
  /// Completes when files missing from the index have also been checked.
  Future<void> initialize() {
    _start();
    return _settled ?? Future<void>.value();
  }

  void _start() {
    if (directory == null || _settled != null) return;
    _readyGate = Completer<void>();
    _settled = _load();
  }

  Future<void> _load() async {
    try {
      final index = await compute(_readIndex, directory!.path);
      if (!_closed) {
        _dimensions.addAll(index.dimensions);
        _images.addAll(index.images);
        _originalKeys.addAll(index.originals);
        for (final entry in index.unindexed) {
          _unindexed[p.basenameWithoutExtension(entry.file.path)] = entry;
        }
      }
    } catch (error) {
      // A purged or unavailable cache starts empty.
      debugPrint('image cache index unavailable: $error');
    } finally {
      _isReady = true;
      _readyGate!.complete();
    }
    if (_closed) return;
    // Listeners may call [watch] for new URLs, so iterate over a snapshot.
    for (final MapEntry(:key, value: state) in _states.entries.toList()) {
      final image = _images[key];
      if (image != null && state.value.phase == ImageTransferPhase.idle) {
        state.value = _ready(image);
      }
    }
    if (_images.isNotEmpty) _revision.value++;
    await _adoptUnindexed();
  }

  /// Checks files the index does not describe, one per idle moment.
  Future<void> _adoptUnindexed() async {
    if (_unindexed.isEmpty) return;
    await adoptAfter?.call();
    while (!_closed && !_clearing && _unindexed.isNotEmpty) {
      await _idle();
      if (_closed || _clearing || _unindexed.isEmpty) break;
      await _adopt(_unindexed.keys.first);
    }
    // Requests may have checked every file already; the index still needs
    // to record them (or drop the deleted ones).
    if (!_closed && !_clearing) {
      await _onDisk(_writeIndex);
      _revision.value++;
    }
  }

  static Future<void> _idle() {
    final done = Completer<void>();
    runWhenIdle(
      done.complete,
      maxDelay: const Duration(milliseconds: 250),
      debugLabel: 'image cache check',
    );
    return done.future;
  }

  /// Validates an unindexed file from its own bytes and adds it to the
  /// cache, or deletes it when it is not a complete image. Always removes
  /// [key] from [_unindexed].
  Future<CachedForumImage?> _adopt(String key) => _adopting[key] ??=
      _onDisk(() async {
        final entry = _unindexed[key];
        if (entry == null || _closed) return _images[key];
        final ForumImageInfo info;
        try {
          info = await _describe(
            entry.file,
            entry.file.path,
            extensionHint: entry.extensionHint,
          );
        } catch (_) {
          if (_unindexed.remove(key) != null) await _delete(entry.file);
          return null;
        }
        // A trim or clear can forget the file while it is being checked.
        if (_unindexed.remove(key) == null) return _images[key];
        final image = CachedForumImage(entry.file, entry.stat.size, info);
        _images[key] = image;
        _originalKeys.add(key);
        final state = _states[key];
        if (state != null && state.value.phase == ImageTransferPhase.idle) {
          state.value = _ready(image);
        }
        return image;
      }).whenComplete(() {
        // A block body: returning the removed future would await itself.
        _adopting.remove(key);
      });

  /// Whether a file for [source] is on disk, including files whose check is
  /// still pending. False before [isReady].
  bool hasLocalCopy(ForumImageSource source) {
    if (bestCached(source) != null) return true;
    if (_unindexed.containsKey(fileKey(source.fullUrl))) return true;
    final thumb = thumbnailUrl(source);
    return thumb != null && _unindexed.containsKey(fileKey(thumb));
  }

  void touch(CachedForumImage image) {
    final key = p.basenameWithoutExtension(image.file.path);
    final now = DateTime.now();
    final last = _lastTouch[key];
    if (last != null && now.difference(last) < const Duration(minutes: 1)) {
      return;
    }
    _lastTouch[key] = now;
    unawaited(_touchFile(image.file, now));
  }

  static Future<void> _touchFile(File file, DateTime now) async {
    try {
      await file.setLastModified(now);
    } on FileSystemException {
      // A concurrent eviction can remove the file before the access is recorded.
    }
  }

  ImageProvider<Object> provider(
    CachedForumImage image, {
    int? width,
    int? height,
  }) {
    final ImageProvider<Object> provider = image.info.mimeExt == 'avif'
        ? ForumAvifFileImage(image.file, width: width, height: height)
        : width == null && height == null
        ? FileImage(image.file)
        : ResizeImage(
            FileImage(image.file),
            width: width,
            height: height,
            policy: ResizeImagePolicy.fit,
          );
    final key = p.basenameWithoutExtension(image.file.path);
    _providers.putIfAbsent(key, () => {}).add(provider);
    return provider;
  }

  ImageProvider<Object> previewProvider(CachedForumImage image) {
    final key = p.basenameWithoutExtension(image.file.path);
    final options = _providers[key];
    if (options != null) {
      for (final preview in options) {
        final width = switch (preview) {
          ResizeImage() => preview.width,
          ForumAvifFileImage() => preview.width,
          _ => null,
        };
        if ((width ?? 0) >= 160) {
          return preview;
        }
      }
    }
    return provider(image);
  }

  void setVisible(ForumImageSource source, Object owner, bool visible) =>
      _setDemand(source, owner, visible, _visible, ImagePriority.visible);

  void setGalleryCurrent(ForumImageSource source, Object owner, bool current) =>
      _setDemand(source, owner, current, _gallery, ImagePriority.urgent);

  void _setDemand(
    ForumImageSource source,
    Object owner,
    bool active,
    Map<String, Set<Object>> demand,
    ImagePriority priority,
  ) {
    final url = normalize(source.fullUrl);
    if (active) {
      final added = demand.putIfAbsent(url, () => {}).add(owner);
      if (!added) return;
      final phase = watch(url).value.phase;
      if (phase == ImageTransferPhase.failed &&
          priority != ImagePriority.urgent) {
        return;
      }
      register(source);
      unawaited(
        _request(
          source,
          url,
          false,
          priority,
          explicit: false,
          stillWanted: () => demand[url]?.contains(owner) ?? false,
        ),
      );
      return;
    }
    final owners = demand[url];
    if (owners == null || !owners.remove(owner) || owners.isNotEmpty) return;
    demand.remove(url);

    final task = _tasks[url];
    if (task == null || task.started) return;
    if (_gallery.containsKey(url) || _visionWaiters.containsKey(url)) return;
    final explicit = task.explicitPriority;
    if (_visible.containsKey(url) &&
        (explicit == null || explicit == ImagePriority.background)) {
      task.priority = ImagePriority.visible;
    } else if (explicit != null) {
      task.priority = explicit;
    } else {
      _cancel(task);
    }
  }

  CachedForumImage? byKey(String key) => _images[key];
  final _visionWaiters = <String, int>{};
  Future<CachedForumImage?> ensureVisionImage(
    ForumImageSource source,
    ForumCancellation token,
  ) async {
    final url = normalize(source.fullUrl);
    _visionWaiters[url] = (_visionWaiters[url] ?? 0) + 1;
    final stop = Completer<CachedForumImage?>();
    final detach = token.addListener(() => stop.complete(null));
    try {
      register(source);
      return await Future.any([
        stop.future,
        _request(source, url, false, ImagePriority.urgent, explicit: false),
      ]);
    } finally {
      detach();
      if (_visionWaiters[url] == 1) {
        _visionWaiters.remove(url);
        final task = _tasks[url];
        if (token.isCancelled &&
            task != null &&
            task.explicitPriority == null &&
            !_visible.containsKey(url) &&
            !_gallery.containsKey(url)) {
          _cancel(task);
        }
      } else {
        _visionWaiters[url] = _visionWaiters[url]! - 1;
      }
    }
  }

  Future<CachedForumImage?> ensureFullImage(
    ForumImageSource source, {
    ImagePriority priority = ImagePriority.urgent,
  }) {
    register(source);
    return _request(source, normalize(source.fullUrl), false, priority);
  }

  Future<CachedForumImage?> ensureThumbnail(
    ForumImageSource source, {
    ImagePriority priority = ImagePriority.visible,
  }) {
    if (!_isReady) {
      return ready.then((_) => ensureThumbnail(source, priority: priority));
    }
    register(source);
    final fullKey = fileKey(source.fullUrl);
    if (_unindexed.containsKey(fullKey)) {
      // The original may already be on disk; check it before a preview.
      return _adopt(
        fullKey,
      ).then((_) => ensureThumbnail(source, priority: priority));
    }
    final full = cached(source.fullUrl);
    if (full != null) return Future.value(full);
    final thumb = thumbnailUrl(source);
    return thumb == null
        ? Future.value()
        : _request(source, thumb, true, priority);
  }

  Future<CachedForumImage?> _request(
    ForumImageSource source,
    String url,
    bool thumbnail,
    ImagePriority priority, {
    bool explicit = true,
    bool Function()? stillWanted,
  }) {
    if (_closed || _clearing || directory == null) return Future.value();
    if (!_isReady) {
      return ready.then(
        (_) => stillWanted?.call() ?? true
            ? _request(source, url, thumbnail, priority, explicit: explicit)
            : null,
      );
    }
    final existing = _tasks[url];
    if (existing != null) {
      if (priority.index > existing.priority.index) {
        existing.priority = priority;
      }
      if (explicit &&
          (existing.explicitPriority == null ||
              priority.index > existing.explicitPriority!.index)) {
        existing.explicitPriority = priority;
      }
      return existing.result.future;
    }
    final image = cached(url);
    if (image != null) {
      return _reuseOrRequest(source, url, thumbnail, priority, explicit, image);
    }
    final key = fileKey(url);
    if (_unindexed.containsKey(key)) {
      // On disk but not checked yet: check it now instead of downloading.
      return _adopt(key).then(
        (_) => stillWanted?.call() ?? true
            ? _request(source, url, thumbnail, priority, explicit: explicit)
            : null,
      );
    }
    final task = _InFlightImageTask(source, url, thumbnail, priority);
    if (explicit) task.explicitPriority = priority;
    _tasks[url] = task;
    _publish(url, const ImageTransfer(ImageTransferPhase.queued));
    _pump();
    return task.result.future;
  }

  Future<CachedForumImage?> _reuseOrRequest(
    ForumImageSource source,
    String url,
    bool thumbnail,
    ImagePriority priority,
    bool explicit,
    CachedForumImage image,
  ) async {
    // Full reads can follow promotion of a file previously indexed as preview.
    if (!thumbnail) await _disk;
    final stat = await image.file.stat();
    if (stat.type == FileSystemEntityType.file &&
        stat.size == image.bytes &&
        identical(cached(url), image)) {
      touch(image);
      return image;
    }
    await invalidate(image);
    return _request(source, url, thumbnail, priority, explicit: explicit);
  }

  void cancel(String url) {
    final task = _tasks[normalize(url)];
    if (task != null) _cancel(task);
  }

  void _cancel(_InFlightImageTask task) {
    task.token.cancel();
    if (!task.started) _finish(task, null);
  }

  void _pump() {
    if (_closed || _clearing) return;
    while (true) {
      _InFlightImageTask? next;
      for (final task in _tasks.values) {
        if (task.started) continue;
        if (task.thumbnail
            ? _thumbRunning >= thumbnailConcurrency
            : _fullRunning >= fullConcurrency) {
          continue;
        }
        if (next == null || task.priority.index > next.priority.index) {
          next = task;
        }
      }
      if (next == null) return;
      next.started = true;
      if (next.thumbnail) {
        _thumbRunning++;
      } else {
        _fullRunning++;
      }
      unawaited(_download(next));
    }
  }

  Future<void> _download(_InFlightImageTask task) async {
    final dir = directory!;
    final key = fileKey(task.url);
    final part = File(p.join(dir.path, '$key.part'));
    var received = 0;
    final header = <int>[];
    String? ext;
    var animated = false;
    CachedForumImage? saved;
    try {
      _publish(task.url, const ImageTransfer(ImageTransferPhase.loading));
      await dir.create(recursive: true);
      final response = await _stream(task);
      final rawLength = int.tryParse(
        response.headers.value(HttpHeaders.contentLengthHeader) ?? '',
      );
      final encoding = response.headers.value(
        HttpHeaders.contentEncodingHeader,
      );
      final total =
          rawLength != null &&
              rawLength > 0 &&
              (encoding == null || encoding == 'identity')
          ? rawLength
          : null;
      final sink = await part.open(mode: FileMode.write);
      try {
        await for (final chunk in response.data!.stream) {
          _checkCancelled(task);
          await sink.writeFrom(chunk);
          received += chunk.length;
          if (header.length < 32) {
            header.addAll(chunk.take(32 - header.length));
            if (header.length == 32) {
              ext = imageExtension(header, task.url);
              animated = _animatedHeader(header, ext);
            }
          }
          _publish(
            task.url,
            ImageTransfer(
              ImageTransferPhase.loading,
              receivedBytes: received,
              totalBytes: total,
              mimeExt: ext,
              animated: animated,
            ),
          );
        }
        if (received == 0 || (total != null && total != received)) {
          throw const FormatException('Incomplete image');
        }
        await sink.flush();
      } finally {
        await sink.close();
      }
      _checkCancelled(task);
      final info = await _describe(part, task.url);
      saved = await _onDisk(() async {
        _checkCancelled(task);
        final thumbnailOnly = task.thumbnail && !_originalKeys.contains(key);
        if (thumbnailOnly && cached(task.source.fullUrl) != null) return null;
        final file = await part.rename(p.join(dir.path, '$key.image'));
        final image = CachedForumImage(file, received, info);
        _unindexed.remove(key);
        _images[key] = image;
        _remember(key, info);
        final fullKey = fileKey(task.source.fullUrl);
        if (thumbnailOnly && !_dimensions.containsKey(fullKey)) {
          _remember(fullKey, info);
        }
        if (!thumbnailOnly) await _retireThumbnails(task.url);
        await _writeIndex();
        _revision.value++;
        return image;
      });
    } catch (_) {
      // The shared completion below publishes a retryable terminal state.
    } finally {
      await _delete(part);
      _finish(task, saved);
      if (saved != null) unawaited(enforceCap());
      if (task.thumbnail) {
        _thumbRunning--;
      } else {
        _fullRunning--;
      }
      _pump();
    }
  }

  Future<Response<ResponseBody>> _stream(_InFlightImageTask task) async {
    var uri = Uri.parse(task.url);
    for (var hop = 0; hop <= 5; hop++) {
      _checkCancelled(task);
      if ((uri.scheme != 'https' && uri.scheme != 'http') ||
          uri.host.isEmpty ||
          uri.userInfo.isNotEmpty) {
        throw const FormatException('Invalid image URL');
      }
      if (await task.source.validate?.call(uri) != null) {
        throw const FormatException('无法安全加载配图');
      }
      _checkCancelled(task);
      final base = forumBase;
      final sameOrigin = base != null && uri.origin == base.origin;
      // Forum-owned CDN attachments use their own origin as a Referer. Login
      // cookies are scoped to the adapter origin and never forwarded to a CDN.
      final forumCdn =
          base != null &&
          uri.scheme == base.scheme &&
          (uri.host == '4d4y.com' || uri.host.endsWith('.4d4y.com'));
      final referer = task.source.referer;
      final cookie = sameOrigin ? await cookieHeader?.call(uri) : null;
      final response = await _dio.getUri<ResponseBody>(
        uri,
        cancelToken: task.token,
        options: Options(
          responseType: ResponseType.stream,
          followRedirects: false,
          validateStatus: (status) =>
              status != null && status >= 200 && status < 400,
          headers: {
            HttpHeaders.userAgentHeader: kDiscuzDesktopUserAgent,
            HttpHeaders.acceptHeader: 'image/*',
            HttpHeaders.acceptEncodingHeader: 'identity',
            if (sameOrigin)
              HttpHeaders.refererHeader:
                  referer != null && referer.origin == uri.origin
                  ? referer.toString()
                  : base.toString()
            else if (forumCdn)
              HttpHeaders.refererHeader: '${uri.origin}/forum/'
            else if (referer != null)
              HttpHeaders.refererHeader: referer.toString(),
            if (cookie != null && cookie.isNotEmpty)
              HttpHeaders.cookieHeader: cookie,
          },
        ),
      );
      if (response.statusCode == HttpStatus.ok) return response;
      final location = response.headers.value(HttpHeaders.locationHeader);
      await response.data?.stream.listen(null).cancel();
      if (response.statusCode! < 300 || location == null) break;
      uri = uri.resolve(location);
    }
    throw const FormatException('Image response unavailable');
  }

  static void _checkCancelled(_InFlightImageTask task) {
    if (task.token.isCancelled) throw task.token.cancelError!;
  }

  void _finish(_InFlightImageTask task, CachedForumImage? image) {
    _tasks.remove(task.url);
    _publish(
      task.url,
      image != null
          ? _ready(image)
          : ImageTransfer(
              task.token.isCancelled
                  ? ImageTransferPhase.idle
                  : ImageTransferPhase.failed,
            ),
    );
    task.result.complete(image);
  }

  static ImageTransfer _ready(CachedForumImage image) => ImageTransfer(
    ImageTransferPhase.ready,
    receivedBytes: image.bytes,
    totalBytes: image.bytes,
    image: image,
  );

  void _publish(String url, ImageTransfer state) {
    final listenable = _states.putIfAbsent(
      fileKey(url),
      () => ValueNotifier(state),
    );
    listenable.value = state;
  }

  Future<void> _retireThumbnails(String full) async {
    for (final thumb in _thumbs[full] ?? const <String>{}) {
      final key = fileKey(thumb);
      if (_originalKeys.contains(key)) continue;
      final task = _tasks[thumb];
      if (task != null && task.thumbnail) _cancel(task);
      await _removeCached(key);
    }
  }

  Future<void> _removeCached(String key) async {
    final file = _images[key]?.file;
    if (file != null) await _delete(file);
    _forgetFile(key);
  }

  void _forgetFile(String key) {
    _images.remove(key);
    _unindexed.remove(key);
    _lastTouch.remove(key);
    final cache = PaintingBinding.instance.imageCache;
    for (final provider
        in _providers.remove(key) ?? const <ImageProvider<Object>>{}) {
      // Both FileImage and ResizeImage have synchronous keys. Evict live
      // entries, while a currently painted frame can finish its crossfade.
      unawaited(provider.obtainKey(ImageConfiguration.empty).then(cache.evict));
    }
    final state = _states[key];
    if (state?.value.image != null) {
      state!.value = const ImageTransfer(ImageTransferPhase.idle);
    }
  }

  void _remember(String key, ForumImageInfo info) {
    _dimensions.remove(key);
    _dimensions[key] = info;
    if (_dimensions.length > _dimensionLimit) {
      _dimensions.remove(_dimensions.keys.first);
    }
  }

  Future<void> _writeIndex() async {
    final dir = directory!;
    final part = File(p.join(dir.path, 'size-index.part'));
    try {
      await part.writeAsString(
        jsonEncode({
          'version': _indexVersion,
          'thumbnailFiles': _images.keys
              .where((key) => !_originalKeys.contains(key))
              .toList(),
          'sizes': {
            for (final e in _dimensions.entries) e.key: _encodeInfo(e.value),
          },
          'files': {
            for (final e in _images.entries) e.key: _encodeInfo(e.value.info),
          },
        }),
        flush: true,
      );
      await part.rename(p.join(dir.path, 'size-index.json'));
    } on FileSystemException {
      // Files are still usable in this process if the index could not be saved.
      await _delete(part);
    }
  }

  // The disk index preserves image geometry even after byte eviction.
  static List<Object> _encodeInfo(ForumImageInfo info) => [
    info.dimensions.width,
    info.dimensions.height,
    info.mimeExt,
    info.animated,
  ];

  static ({
    Map<String, ForumImageInfo> dimensions,
    Map<String, CachedForumImage> images,
    Set<String> originals,
    List<_UnindexedFile> unindexed,
  })
  _readIndex(String path) {
    final dimensions = <String, ForumImageInfo>{};
    final files = <String, ForumImageInfo>{};
    final thumbnails = <String>{};
    final originals = <String>{};
    final images = <String, CachedForumImage>{};
    final unindexed = <_UnindexedFile>[];
    var verified = false;

    void readInfo(Object? raw, Map<String, ForumImageInfo> target) {
      if (raw is! Map<String, dynamic>) return;
      for (final MapEntry(:key, :value) in raw.entries) {
        if (value case [
          final int w,
          final int h,
          final String ext,
          final bool animated,
        ] when w > 0 && h > 0) {
          target[key] = ForumImageInfo((width: w, height: h), ext, animated);
        }
      }
    }

    try {
      final raw = jsonDecode(
        File(p.join(path, 'size-index.json')).readAsStringSync(),
      );
      if (raw is Map<String, dynamic>) {
        readInfo(raw['sizes'], dimensions);
        readInfo(raw['files'], files);
        verified = raw['version'] == _indexVersion;
        if (verified) {
          if (raw['thumbnailFiles'] case final List<dynamic> keys) {
            thumbnails.addAll(keys.whereType<String>());
          }
        }
      }
    } on FileSystemException {
      // The first read can precede cache creation.
    } on FormatException {
      // Recover files from their own headers.
    }
    for (final entry in _diskImages(path)) {
      final key = p.basenameWithoutExtension(entry.file.path);
      final info = files[key];
      if (!verified || info == null) {
        unindexed.add((
          file: entry.file,
          stat: entry.stat,
          extensionHint: info?.mimeExt,
        ));
      } else {
        images[key] = CachedForumImage(entry.file, entry.stat.size, info);
        if (!thumbnails.contains(key)) originals.add(key);
      }
    }
    return (
      dimensions: dimensions,
      images: images,
      originals: originals,
      unindexed: unindexed,
    );
  }

  Future<T> _onDisk<T>(Future<T> Function() operation) {
    final result = _disk.then((_) => operation());
    _disk = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }

  Future<void> enforceCap() {
    final dir = directory;
    if (dir == null || _closed || _clearing) return Future.value();
    _trimRequested = true;
    return _trim ??= Future.microtask(() async {
      try {
        // Forgetting trimmed files only works on a loaded index.
        await ready;
        while (_trimRequested && !_clearing && !_closed) {
          _trimRequested = false;
          await _onDisk(() async {
            final removed = await compute(_trimFiles, (
              path: dir.path,
              limit: maxBytes,
            ));
            for (final key in removed) {
              _forgetFile(key);
            }
            if (removed.isNotEmpty) _revision.value++;
          });
        }
      } finally {
        _trim = null;
      }
    });
  }

  Future<ImageCacheStats> inspectStats() async {
    final dir = directory;
    if (dir == null) return (totalBytes: 0, fileCount: 0);
    return compute(_scanStats, dir.path);
  }

  Future<void> clearAll() async {
    final dir = directory;
    if (dir == null || _clearing || _closed) return;
    // A late index merge would resurrect the files cleared here.
    await ready;
    if (_clearing || _closed) return;
    _clearing = true;
    try {
      final tasks = _tasks.values.toList();
      for (final task in tasks) {
        _cancel(task);
      }
      await Future.wait(tasks.map((task) => task.result.future));
      await _onDisk(() async {
        await compute(_clearFiles, dir.path);
        for (final key in _images.keys.toList()) {
          _forgetFile(key);
        }
        _dimensions.clear();
        _unindexed.clear();
        _thumbs.clear();
        _originalKeys.clear();
        for (final state in _states.values) {
          state.value = const ImageTransfer(ImageTransferPhase.idle);
        }
      });
    } finally {
      _clearing = false;
      _revision.value++;
    }
  }

  /// A private snapshot gives the chooser and platform plugin a stable,
  /// correctly named source while the cache can continue to evict files.
  Future<File> copyForExport(CachedForumImage image, String name) =>
      _onDisk(() async {
        final dir = await Directory.systemTemp.createTemp('dejavu-export-');
        try {
          return await image.file.copy(p.join(dir.path, name));
        } catch (_) {
          await dir.delete(recursive: true);
          rethrow;
        }
      });

  Future<void> invalidate(CachedForumImage image) => _onDisk(() async {
    final key = p.basenameWithoutExtension(image.file.path);
    if (!identical(_images[key], image)) return;
    await _removeCached(key);
    _revision.value++;
  });

  void dispose() {
    if (_closed) return;
    _closed = true;
    for (final task in _tasks.values.toList()) {
      _cancel(task);
    }
    if (_ownsDio) _dio.close(force: true);
  }

  static Future<void> _delete(File file) async {
    try {
      await file.delete();
    } on FileSystemException {
      // A missing file has already been removed.
    }
  }

  static List<({File file, FileStat stat})> _diskImages(String path) {
    try {
      return Directory(path)
          .listSync(followLinks: false)
          .whereType<File>()
          .where((file) => file.path.endsWith('.image'))
          .map((file) => (file: file, stat: file.statSync()))
          .where((entry) => entry.stat.type == FileSystemEntityType.file)
          .toList();
    } on FileSystemException {
      return [];
    }
  }

  static ImageCacheStats _scanStats(String path) {
    final files = _diskImages(path);
    return (
      totalBytes: files.fold(0, (sum, entry) => sum + entry.stat.size),
      fileCount: files.length,
    );
  }

  static List<String> _trimFiles(({String path, int limit}) args) {
    final files = _diskImages(args.path)
      ..sort((a, b) => a.stat.modified.compareTo(b.stat.modified));
    var bytes = files.fold(0, (sum, entry) => sum + entry.stat.size);
    final removed = <String>[];
    for (final entry in files) {
      if (bytes <= args.limit) break;
      try {
        entry.file.deleteSync();
        removed.add(p.basenameWithoutExtension(entry.file.path));
        bytes -= entry.stat.size;
      } on FileSystemException {
        continue;
      }
    }
    return removed;
  }

  static void _clearFiles(String path) {
    final dir = Directory(path);
    if (!dir.existsSync()) return;
    for (final file in dir.listSync(followLinks: false).whereType<File>()) {
      if (file.path.endsWith('.image') ||
          file.path.endsWith('.part') ||
          p.basename(file.path) == 'size-index.json') {
        try {
          file.deleteSync();
        } on PathNotFoundException {
          continue;
        }
      }
    }
  }

  static Future<ForumImageInfo> _describe(
    File file,
    String url, {
    String? extensionHint,
  }) async {
    final headerFile = await file.open();
    final Uint8List header;
    final String ext;
    try {
      header = await headerFile.read(32);
      final format = _magicImageExtension(header);
      ext = format ?? extensionHint ?? _extensionFromUrl(url);
      if (format == 'png') await _validatePng(headerFile);
      if (format == 'webp') {
        final length = ByteData.sublistView(
          Uint8List.fromList(header),
        ).getUint32(4, Endian.little);
        if (length + 8 > await headerFile.length()) {
          throw const FormatException('Incomplete WebP container');
        }
      }
    } finally {
      await headerFile.close();
    }
    if (ext == 'avif') {
      return ForumImageInfo(await describeForumAvif(file.path), ext, false);
    }
    final buffer = await ui.ImmutableBuffer.fromFilePath(file.path);
    try {
      final descriptor = await ui.ImageDescriptor.encoded(buffer);
      try {
        final ratio = math.min(
          1.0,
          256 / math.max(descriptor.width, descriptor.height),
        );
        final codec = await descriptor.instantiateCodec(
          targetWidth: math.max(1, (descriptor.width * ratio).round()),
          targetHeight: math.max(1, (descriptor.height * ratio).round()),
        );
        try {
          final frame = await codec.getNextFrame();
          frame.image.dispose();
        } finally {
          codec.dispose();
        }
        return ForumImageInfo(
          (width: descriptor.width, height: descriptor.height),
          ext,
          _animatedHeader(header, ext),
        );
      } finally {
        descriptor.dispose();
      }
    } finally {
      buffer.dispose();
    }
  }

  // Some decoders return a partial PNG frame when the final chunks are gone.
  // Follow the chunk boundaries to validate the end without reading all IDATs.
  static Future<void> _validatePng(RandomAccessFile file) async {
    final length = await file.length();
    for (var offset = 8; offset + 12 <= length;) {
      await file.setPosition(offset);
      final chunk = await file.read(8);
      if (chunk.length < 8) break;
      final size = ByteData.sublistView(chunk).getUint32(0);
      offset += size + 12;
      if (offset > length) break;
      if (size == 0 &&
          ascii.decode(chunk.sublist(4), allowInvalid: true) == 'IEND') {
        final checksum = await file.read(4);
        if (checksum.length == 4 &&
            ByteData.sublistView(checksum).getUint32(0) == 0xae426082) {
          return;
        }
        break;
      }
    }
    throw const FormatException('Incomplete PNG container');
  }

  static bool _animatedHeader(List<int> header, String ext) =>
      ext == 'gif' ||
      (ext == 'webp' &&
          header.length > 20 &&
          ascii.decode(header.sublist(12, 16), allowInvalid: true) == 'VP8X' &&
          header[20] & 2 != 0);

  static String? _magicImageExtension(List<int> bytes) {
    bool matches(List<int> magic, [int offset = 0]) =>
        bytes.length >= offset + magic.length &&
        Iterable<int>.generate(
          magic.length,
        ).every((i) => bytes[offset + i] == magic[i]);
    if (matches(const [0xff, 0xd8, 0xff])) return 'jpg';
    if (matches(const [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a])) {
      return 'png';
    }
    if (matches(const [0x47, 0x49, 0x46, 0x38])) return 'gif';
    if (matches(const [0x52, 0x49, 0x46, 0x46]) &&
        matches(const [0x57, 0x45, 0x42, 0x50], 8)) {
      return 'webp';
    }
    if (matches(const [0x66, 0x74, 0x79, 0x70], 4)) {
      bool avifBrand(int offset) =>
          matches(const [0x61, 0x76, 0x69, 0x66], offset) ||
          matches(const [0x61, 0x76, 0x69, 0x73], offset);
      if (avifBrand(8)) return 'avif';
      for (var offset = 16; offset + 4 <= bytes.length; offset += 4) {
        if (avifBrand(offset)) return 'avif';
      }
    }
    return null;
  }

  static String imageExtension(List<int> bytes, String url) =>
      _magicImageExtension(bytes) ?? _extensionFromUrl(url);

  static String _extensionFromUrl(String url) {
    final ext = p.extension(Uri.parse(url).path).toLowerCase();
    return switch (ext) {
      '.png' => 'png',
      '.webp' => 'webp',
      '.gif' => 'gif',
      '.bmp' => 'bmp',
      '.avif' => 'avif',
      _ => 'jpg',
    };
  }
}
