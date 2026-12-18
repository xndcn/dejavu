import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data' show BytesBuilder;
import 'dart:ui' as ui;

import 'package:discuz7_adapter/discuz7_adapter.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:forum_core/forum_core.dart'
    show forumImageKey, normalizeImageUrl, ForumCancellation;
import 'package:forum_store/forum_store.dart'
    show DejavuDatabase, MediaCacheStore, ImageIndexRow;
import 'package:path/path.dart' as p;

import 'debug/image_trace.dart';
import 'deferred_work.dart';
import 'forum_avif.dart';
import 'image_resume.dart';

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

// Only fixed messages and HTTP status codes may reach AI traces. Dio errors
// can include signed URLs, headers and response bodies.
final class _ImageFailure implements Exception {
  const _ImageFailure(this.message, {this.transient = false});
  final String message;
  final bool transient;

  static _ImageFailure classify(Object error) => switch (error) {
    _ImageFailure() => error,
    DioException(
      type: DioExceptionType.receiveTimeout,
      error: final HttpTimeout timeout,
    ) =>
      _ImageFailure(switch (timeout.kind) {
        HttpTimeoutKind.responseHeaders => '原图等待响应头超时',
        HttpTimeoutKind.firstChunk => '原图首块超时',
        HttpTimeoutKind.lowSpeed => '原图下载过慢',
        HttpTimeoutKind.overall => '原图整体超时',
        _ => '原图下载超时',
      }, transient: true),
    DioException(
      type: DioExceptionType.connectionTimeout ||
          DioExceptionType.receiveTimeout ||
          DioExceptionType.sendTimeout,
    ) ||
    TimeoutException() => const _ImageFailure('原图下载超时', transient: true),
    DioException(type: DioExceptionType.connectionError) ||
    DioException(error: HttpException() || SocketException()) ||
    HttpException() ||
    SocketException() => const _ImageFailure('原图连接中断', transient: true),
    DioException(response: Response(statusCode: final status?)) =>
      _ImageFailure(
        '原图请求失败（HTTP $status）',
        transient: const {502, 503, 504}.contains(status),
      ),
    FileSystemException() => const _ImageFailure('原图缓存读写失败'),
    FormatException() => const _ImageFailure('原图格式无效或数据不完整'),
    _ => const _ImageFailure('原图加载失败'),
  };
}

final class ImageTransfer {
  const ImageTransfer(
    this.phase, {
    this.receivedBytes = 0,
    this.totalBytes,
    this.image,
    this.failure,
    String? mimeExt,
    bool animated = false,
  }) : _mimeExt = mimeExt,
       _animated = animated;

  final ImageTransferPhase phase;
  final int receivedBytes;
  final int? totalBytes;
  final CachedForumImage? image;
  final String? failure;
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

typedef _UnindexedFile = ({File file, FileStat stat});

typedef _ImageIndex = ({
  int bytes,
  Map<String, ForumImageInfo> dimensions,
  Map<String, int> orders,
  Map<String, CachedForumImage> images,
  Set<String> originals,
  Set<String> stale,
  Map<String, _UnindexedFile> unindexed,
});

final class _InFlightImageTask {
  _InFlightImageTask(this.source, this.url, this.thumbnail, this.priority);

  final ForumImageSource source;
  final String url;
  final bool thumbnail;
  late final host = Uri.parse(url).host;
  Timer? previewGrace;
  ImageTrace? trace;
  ImageResume? resume;
  HttpTiming? transport;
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
/// joins the SQLite index with a background directory scan and becomes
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
    TransportRoutes? routes,
    this.forumBase,
    this.cookieHeader,
    this.maxBytes = defaultMaxBytes,
    this.fullConcurrency = 2,
    this.thumbnailConcurrency = 4,
    this.traces,
    this.adoptAfter,
    this.indexStore,
    this.thumbnailTimeouts = RequestTimeouts.thumbnail,
    this.originalTimeouts = RequestTimeouts.original,
    this.thumbnailTimeout = const Duration(seconds: 6),
  }) : assert(fullConcurrency > 0 && thumbnailConcurrency > 0),
       _dio =
           dio ??
           (Dio(
               BaseOptions(
                 connectTimeout: const Duration(seconds: 10),
                 receiveTimeout: const Duration(seconds: 20),
               ),
             )
             ..httpClientAdapter = TimedHttpAdapter(
               routes: routes,
               idle: const Duration(seconds: 30),
               client: () =>
                   HttpClient()..idleTimeout = const Duration(seconds: 30),
             )),
       _ownsDio = dio == null;

  static const defaultMaxBytes = 300 * 1024 * 1024;
  static const _dimensionLimit = 2048;

  final MediaCacheStore? indexStore;
  final ImageTraceLog? traces;
  final RequestTimeouts thumbnailTimeouts, originalTimeouts;
  final Duration thumbnailTimeout;
  final _frames = Expando<WeakReference<ImageTrace>>();

  void readerFrame(CachedForumImage image, {required bool decoded}) {
    final trace = _frames[image]?.target;
    if (trace == null) return;
    _frames[image] = null;
    traces?.readerFrame(trace, decoded: decoded);
  }

  var _dirty = <String>{};
  var _layoutOrders = <String, int>{};
  var _layoutClock = 0;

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
  var _images = <String, CachedForumImage>{};
  var _dimensions = <String, ForumImageInfo>{};
  final _thumbs = <String, Set<String>>{};
  var _originalKeys = <String>{};
  final _visible = <String, Set<Object>>{};
  final _previews = <String, Set<Object>>{};
  final _gallery = <String, Set<Object>>{};
  final _providers = <String, Set<ImageProvider<Object>>>{};
  final _lastTouch = <String, DateTime>{};
  var _unindexed = <String, _UnindexedFile>{};
  // Includes files awaiting validation. Explicit trims still check the disk.
  int _accountedBytes = 0;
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
    final info = _dimensions[key];
    if (info != null) _remember(key, info);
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
        thumb != null && _thumbs.putIfAbsent(key, () => {}).add(thumb);
    if (!_clearing &&
        !_closed &&
        (newOriginal || newLink) &&
        _images.containsKey(key)) {
      unawaited(
        _onDisk(() async {
          if (newOriginal) _dirty.add(key);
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
      final index = await _loadIndex(directory!.path, indexStore);
      if (!_closed) {
        _dimensions = index.dimensions;
        _layoutOrders = index.orders;
        if (_layoutOrders.isNotEmpty) _layoutClock = _layoutOrders.values.last;
        _dirty = index.stale;
        _images = index.images;
        _accountedBytes = index.bytes;
        _originalKeys = index.originals;
        _unindexed = index.unindexed;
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
    if (_unindexed.isEmpty) {
      if (_dirty.isNotEmpty && !_clearing && !_closed) {
        await _onDisk(_writeIndex);
      }
      return;
    }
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
          info = await _describe(entry.file, entry.file.path);
        } catch (_) {
          if (_unindexed.remove(key) != null) {
            _accountedBytes -= entry.stat.size;
            await _delete(entry.file);
          }
          return null;
        }
        // A trim or clear can forget the file while it is being checked.
        if (_unindexed.remove(key) == null) return _images[key];
        final image = CachedForumImage(entry.file, entry.stat.size, info);
        _images[key] = image;
        _originalKeys.add(key);
        _remember(key, info);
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

  void setThumbnailVisible(
    ForumImageSource source,
    Object owner,
    bool visible,
  ) => _setDemand(
    source,
    owner,
    visible,
    _previews,
    ImagePriority.visible,
    thumbnail: true,
  );

  void setGalleryCurrent(ForumImageSource source, Object owner, bool current) =>
      _setDemand(source, owner, current, _gallery, ImagePriority.urgent);

  void _setDemand(
    ForumImageSource source,
    Object owner,
    bool active,
    Map<String, Set<Object>> demand,
    ImagePriority priority, {
    bool thumbnail = false,
  }) {
    final url = thumbnail ? thumbnailUrl(source) : normalize(source.fullUrl);
    if (url == null) return;
    if (active) {
      final added = demand.putIfAbsent(url, () => {}).add(owner);
      if (!added) return;
      final phase = watch(url).value.phase;
      if (!thumbnail &&
          phase == ImageTransferPhase.failed &&
          priority != ImagePriority.urgent) {
        return;
      }
      register(source);
      unawaited(
        _request(
          source,
          url,
          thumbnail,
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
    if ((_visible.containsKey(url) || _previews.containsKey(url)) &&
        (explicit == null || explicit == ImagePriority.background)) {
      task.priority = ImagePriority.visible;
    } else if (explicit != null) {
      task.priority = explicit;
    } else {
      _cancel(task);
    }
  }

  CachedForumImage? byKey(String key) => _images[key];

  /// Display-only fallback for search hits that identify the original.
  /// Original-only consumers must continue using [byKey] or [cached].
  CachedForumImage? previewByKey(String key) {
    final full = byKey(key);
    if (full != null) return full;
    for (final url in _thumbs[key] ?? const <String>{}) {
      final image = cached(url);
      if (image != null) return image;
    }
    return null;
  }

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
        _request(
          source,
          url,
          false,
          ImagePriority.urgent,
          explicit: false,
          stillWanted: () => !token.isCancelled,
        ),
      ]);
    } finally {
      detach();
      if (_visionWaiters[url] == 1) {
        _visionWaiters.remove(url);
        final task = _tasks[url];
        if (token.isCancelled &&
            task != null &&
            task.explicitPriority == null &&
            !_previews.containsKey(url) &&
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
    final thumb = thumbnailUrl(source);
    if (thumb != null) return _request(source, thumb, true, priority);
    // With no separate preview, only reuse an existing file. Downloading the
    // original is still subject to the reader's network policy.
    final key = fileKey(source.fullUrl);
    return _unindexed.containsKey(key)
        ? _adopt(key)
        : Future.value(_images[key]);
  }

  Future<CachedForumImage?> _request(
    ForumImageSource source,
    String url,
    bool thumbnail,
    ImagePriority priority, {
    bool explicit = true,
    bool Function()? stillWanted,
  }) {
    if (_closed ||
        _clearing ||
        directory == null ||
        stillWanted?.call() == false) {
      return Future.value();
    }
    Future<CachedForumImage?> resume() => _request(
      source,
      url,
      thumbnail,
      priority,
      explicit: explicit,
      stillWanted: stillWanted,
    );
    if (!_isReady) return ready.then((_) => resume());
    if (thumbnail) {
      final fullKey = fileKey(source.fullUrl);
      if (_unindexed.containsKey(fullKey)) {
        return _adopt(fullKey).then((_) => resume());
      }
      final full = _images[fullKey];
      if (full != null) return Future.value(full);
    }
    final existing = _tasks[url];
    if (existing != null) {
      existing.trace?.joined++;
      if (priority.index > existing.priority.index) {
        existing.priority = priority;
      }
      if (explicit &&
          (existing.explicitPriority == null ||
              priority.index > existing.explicitPriority!.index)) {
        existing.explicitPriority = priority;
      }
      if (!existing.started && existing.previewGrace != null) _pump();
      return existing.result.future;
    }
    final image = cached(url);
    if (image != null) {
      return _reuseOrRequest(source, url, image, thumbnail, resume);
    }
    final key = fileKey(url);
    if (_unindexed.containsKey(key)) {
      // On disk but not checked yet: check it now instead of downloading.
      return _adopt(key).then((_) => resume());
    }
    final task = _InFlightImageTask(source, url, thumbnail, priority);
    task.trace = traces?.begin(
      fullUrl: source.fullUrl,
      host: task.host,
      thumbnail: thumbnail,
      referer: source.referer,
    );
    if (explicit) task.explicitPriority = priority;
    _tasks[url] = task;
    _publish(url, const ImageTransfer(ImageTransferPhase.queued));
    _pump();
    return task.result.future;
  }

  Future<CachedForumImage?> _reuseOrRequest(
    ForumImageSource source,
    String url,
    CachedForumImage image,
    bool thumbnail,
    Future<CachedForumImage?> Function() resume,
  ) async {
    // Full reads can follow promotion of a file previously indexed as preview.
    if (!thumbnail) await _disk;
    final stat = await image.file.stat();
    if (stat.type == FileSystemEntityType.file &&
        stat.size == image.bytes &&
        identical(cached(url), image)) {
      touch(image);
      final trace = traces?.begin(
        fullUrl: source.fullUrl,
        host: Uri.parse(url).host,
        thumbnail: thumbnail,
        referer: source.referer,
      );
      if (trace != null) {
        trace.bytes = image.bytes;
        trace.finish(ImageResult.cached);
        _frames[image] = WeakReference(trace);
      }
      return image;
    }
    await invalidate(image);
    return resume();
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
    // Do not let automatic originals compete with the first visible previews.
    // A stalled CDN must not hold the original queue indefinitely.
    final previewHosts = {
      for (final task in _tasks.values)
        if (task.thumbnail && task.priority != ImagePriority.background)
          task.host,
    };
    while (true) {
      _InFlightImageTask? next;
      for (final task in _tasks.values) {
        if (task.started) continue;
        if (task.thumbnail
            ? _thumbRunning >= thumbnailConcurrency
            : _fullRunning >= fullConcurrency) {
          continue;
        }
        if (!task.thumbnail &&
            task.source.thumbUrl != null &&
            task.priority == ImagePriority.visible &&
            task.explicitPriority == null &&
            previewHosts.contains(task.host)) {
          task.previewGrace ??= Timer(
            const Duration(milliseconds: 1200),
            _pump,
          );
          if (task.previewGrace!.isActive) continue;
        }
        if (next == null || task.priority.index > next.priority.index) {
          next = task;
        }
      }
      if (next == null) return;
      next.previewGrace?.cancel();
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
    CachedForumImage? saved;
    String? failure;
    final trace = task.trace;
    try {
      trace?.enter(ImageStage.prepare);
      _publish(task.url, const ImageTransfer(ImageTransferPhase.loading));
      await dir.create(recursive: true);
      trace?.enter(ImageStage.headers);
      try {
        saved = await _attempt(task, part, key);
      } catch (error) {
        // Keep the same queue slot, cancellation and single flight on retry.
        final preview =
            task.thumbnail &&
            (_previews.containsKey(task.url) ||
                task.explicitPriority == ImagePriority.visible ||
                task.explicitPriority == ImagePriority.urgent);
        final vision =
            _visionWaiters.containsKey(task.url) &&
            task.source.validate != null;
        final problem = _ImageFailure.classify(error);
        final partialOriginal =
            !task.thumbnail &&
            task.resume != null &&
            (_visible.containsKey(task.url) ||
                _gallery.containsKey(task.url) ||
                task.explicitPriority == ImagePriority.urgent);
        if ((!preview && !vision && !partialOriginal) ||
            task.token.isCancelled ||
            !problem.transient) {
          rethrow;
        }
        trace?.retryReason = problem.message.replaceFirst('原图', '');
        trace?.status = null;
        trace?.bytes = 0;
        trace?.expectedBytes = null;
        final partial = task.resume;
        if (partial != null && await part.length() != partial.offset) {
          task.resume = null;
        }
        _checkCancelled(task);
        trace?.enter(ImageStage.headers);
        _publish(
          task.url,
          ImageTransfer(
            ImageTransferPhase.loading,
            receivedBytes: task.resume?.offset ?? 0,
            totalBytes: task.resume?.total,
          ),
        );
        saved = await _attempt(task, part, key);
      }
    } catch (error) {
      if (error is DioException && error.response != null) {
        trace?.status = error.response!.statusCode;
      }
      final message = _ImageFailure.classify(error).message;
      failure = task.thumbnail ? message.replaceFirst('原图', '缩略图') : message;
    } finally {
      await _delete(part);
      _finish(task, saved, failure: failure);
      if (saved != null && _accountedBytes > maxBytes) unawaited(enforceCap());
      if (task.thumbnail) {
        _thumbRunning--;
      } else {
        _fullRunning--;
      }
      _pump();
    }
  }

  Future<CachedForumImage?> _attempt(
    _InFlightImageTask task,
    File part,
    String key,
  ) async {
    final trace = task.trace;
    if (trace == null) {
      // Keep route feedback independent of developer mode. No trace is stored.
      final transport = task.transport = HttpTiming();
      try {
        final saved = await _downloadOnce(task, part, key);
        transport.finish();
        return saved;
      } catch (error) {
        transport.finish(error: error);
        rethrow;
      } finally {
        task.transport = null;
      }
    }
    ImageNetwork network() => traces?.network?.call() ?? trace.network;
    final attempt = ImageAttempt(
      startOffsetMs: trace.elapsedMs,
      network: network(),
      connectTimeout: _dio.options.connectTimeout,
      receiveTimeout: task.thumbnail
          ? thumbnailTimeout
          : _dio.options.receiveTimeout,
      activeThumbnails: _thumbRunning,
      activeOriginals: _fullRunning,
    );
    trace.attempts.add(attempt);
    try {
      final saved = await _downloadOnce(task, part, key);
      attempt.finish(network(), null, cancelled: saved == null);
      return saved;
    } catch (error) {
      attempt.finish(network(), error, cancelled: task.token.isCancelled);
      rethrow;
    }
  }

  Future<CachedForumImage?> _downloadOnce(
    _InFlightImageTask task,
    File part,
    String key,
  ) async {
    final dir = directory!;
    var received = 0;
    final header = <int>[];
    String? ext;
    var animated = false;
    final response = await _stream(task);
    final partial = response.statusCode == 206 ? task.resume : null;
    task.resume = null;
    final trace = task.trace;
    trace?.enter(ImageStage.body);
    final rawLength = int.tryParse(
      response.headers.value(HttpHeaders.contentLengthHeader) ?? '',
    );
    final encoding = response.headers.value(HttpHeaders.contentEncodingHeader);
    final total =
        partial?.total ??
        (rawLength != null &&
                rawLength > 0 &&
                (encoding == null || encoding == 'identity')
            ? rawLength
            : null);
    trace?.expectedBytes = total;
    final attempt = trace?.currentAttempt;
    attempt?.expectedBytes = total;
    final fileIo = attempt?.fileIo;
    fileIo?.start();
    if (partial != null) {
      received = partial.offset;
      attempt?.resumedFromBytes = received;
      final prefix = await part.open();
      try {
        if (await prefix.length() != received) {
          throw const FormatException('Invalid partial file');
        }
        header.addAll(await prefix.read(math.min(received, 32)));
        if (header.length == 32) {
          ext = imageExtension(header, task.url);
          animated = _animatedHeader(header, ext);
        }
      } finally {
        await prefix.close();
      }
    }
    final sink = await part.open(
      mode: partial == null ? FileMode.write : FileMode.append,
    );
    fileIo?.stop();
    Future<void> write(List<int> data) async {
      fileIo?.start();
      await sink.writeFrom(data);
      fileIo?.stop();
      attempt?.writtenBytes += data.length;
    }

    final progressClock = Stopwatch();
    final buffer = BytesBuilder();
    try {
      await for (final chunk in response.data!.stream) {
        _checkCancelled(task);
        attempt?.chunk(chunk.length);
        task.transport?.progress(
          received - (partial?.offset ?? 0) + chunk.length,
        );
        if (total != null && received + chunk.length > total) {
          throw const FormatException('Oversize image');
        }
        // Small CDN packets should not each cost a file write and a rebuild.
        if (chunk.length >= 64 * 1024) {
          if (buffer.isNotEmpty) await write(buffer.takeBytes());
          await write(chunk);
        } else {
          buffer.add(chunk);
          if (buffer.length >= 64 * 1024) {
            await write(buffer.takeBytes());
          }
        }
        received += chunk.length;
        trace?.bytes = received - (partial?.offset ?? 0);
        if (header.length < 32) {
          header.addAll(chunk.take(32 - header.length));
          if (header.length == 32) {
            ext = imageExtension(header, task.url);
            animated = _animatedHeader(header, ext);
          }
        }
        if (progressClock.isRunning && progressClock.elapsedMilliseconds < 50) {
          continue;
        }
        progressClock
          ..reset()
          ..start();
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
      if (total != null && received < total) {
        throw const _ImageFailure('原图下载不完整', transient: true);
      }
      if (received == 0 || (total != null && total != received)) {
        throw const FormatException('Incomplete image');
      }
      if (buffer.isNotEmpty) await write(buffer.takeBytes());
      fileIo?.start();
      await sink.flush();
    } catch (error) {
      if (!task.token.isCancelled &&
          partial == null &&
          _ImageFailure.classify(error).transient) {
        final resume = ImageResume.from(response, total, received);
        if (resume != null) {
          // Include the buffered tail; the retry starts at the checked file length.
          if (buffer.isNotEmpty) await write(buffer.takeBytes());
          fileIo?.start();
          await sink.flush();
          task.resume = resume;
        }
      }
      rethrow;
    } finally {
      fileIo?.start();
      await sink.close();
      fileIo?.stop();
    }
    _checkCancelled(task);
    trace?.enter(ImageStage.verify);
    final ForumImageInfo info;
    try {
      info = await _describe(part, task.url);
    } on FileSystemException {
      rethrow;
    } catch (_) {
      throw const _ImageFailure('原图格式无效或数据不完整');
    }
    trace?.enter(ImageStage.publish);
    return _onDisk(() async {
      _checkCancelled(task);
      final thumbnailOnly = task.thumbnail && !_originalKeys.contains(key);
      if (thumbnailOnly && cached(task.source.fullUrl) != null) return null;
      final file = await part.rename(p.join(dir.path, '$key.image'));
      final image = CachedForumImage(file, received, info);
      _accountedBytes -= _unindexed.remove(key)?.stat.size ?? 0;
      _accountedBytes += received - (_images[key]?.bytes ?? 0);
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
        throw const _ImageFailure('原图地址未通过安全校验');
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
      final attempt = task.trace?.currentAttempt;
      final resume = task.resume?.uri == uri ? task.resume : null;
      final response = await TimedHttpAdapter.observe(
        attempt?.timing ?? task.transport,
        () => _dio.getUri<ResponseBody>(
          uri,
          cancelToken: task.token,
          options: Options(
            responseType: ResponseType.stream,
            receiveTimeout: task.thumbnail ? thumbnailTimeout : null,
            followRedirects: false,
            validateStatus: (status) =>
                status != null && status >= 200 && status < 400,
            extra: {
              RequestTimeouts.extraKey: task.thumbnail
                  ? thumbnailTimeouts
                  : originalTimeouts,
            },
            headers: {
              HttpHeaders.userAgentHeader: kDiscuzDesktopUserAgent,
              HttpHeaders.acceptHeader: 'image/*',
              HttpHeaders.acceptEncodingHeader: 'identity',
              'priority': _priorityHeader(task),
              if (resume != null) ...resume.headers,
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
        ),
      );
      attempt?.timing.recordResponseIfMissing(response);
      attempt?.response(response.statusCode);
      task.trace?.status = response.statusCode;
      if (response.statusCode == HttpStatus.ok ||
          (resume != null && resume.accepts(response))) {
        return response;
      }
      final location = response.headers.value(HttpHeaders.locationHeader);
      await response.data?.stream.listen(null).cancel();
      if (response.statusCode! < 300 || location == null) break;
      task.trace?.redirects++;
      uri = uri.resolve(location);
    }
    throw const FormatException('Image response unavailable');
  }

  // RFC 9218 urgency/incremental hint. Interactive previews outrank
  // originals, and background work never competes with visible images.
  static String _priorityHeader(_InFlightImageTask task) {
    if (task.priority == ImagePriority.background) return 'u=6, i';
    if (task.thumbnail || task.priority == ImagePriority.urgent) {
      return 'u=0, i';
    }
    return 'u=2, i';
  }

  static void _checkCancelled(_InFlightImageTask task) {
    if (task.token.isCancelled) throw task.token.cancelError!;
  }

  void _finish(
    _InFlightImageTask task,
    CachedForumImage? image, {
    String? failure,
  }) {
    task.previewGrace?.cancel();
    _tasks.remove(task.url);
    final trace = task.trace;
    if (trace != null) {
      if (image != null) {
        trace.finish(ImageResult.ready);
        _frames[image] = WeakReference(trace);
      } else if (task.token.isCancelled || failure == null) {
        trace.finish(ImageResult.cancelled);
      } else {
        trace.finish(ImageResult.failed, reason: failure);
      }
    }
    _publish(
      task.url,
      image != null
          ? _ready(image)
          : ImageTransfer(
              task.token.isCancelled
                  ? ImageTransferPhase.idle
                  : ImageTransferPhase.failed,
              failure: task.token.isCancelled ? null : failure,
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
    for (final thumb in _thumbs[fileKey(full)] ?? const <String>{}) {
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
    _dirty.add(key);
    _accountedBytes -= _images.remove(key)?.bytes ?? 0;
    _accountedBytes -= _unindexed.remove(key)?.stat.size ?? 0;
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
    _layoutOrders[key] = ++_layoutClock;
    _dirty.add(key);
    if (_dimensions.length > _dimensionLimit) {
      final oldest = _dimensions.keys.first;
      _dimensions.remove(oldest);
      _layoutOrders.remove(oldest);
      _dirty.add(oldest);
    }
  }

  // Serialized with file operations. Only flush touched keys, never rebuild
  // every row when one image downloads. Failed batches can retry later.
  Future<void> _writeIndex() async {
    if (_dirty.isEmpty) return;
    final store = indexStore;
    final keys = _dirty.toList();
    _dirty.clear();
    if (store == null) return;
    final changed = <ImageIndexRow>[];
    final removed = <String>{};
    for (final key in keys) {
      final image = _images[key];
      final info = image?.info ?? _dimensions[key];
      if (info == null) {
        removed.add(key);
        continue;
      }
      changed.add(
        ImageIndexRow(
          siteId: store.siteId,
          imageKey: key,
          width: info.dimensions.width,
          height: info.dimensions.height,
          mimeExt: info.mimeExt,
          animated: info.animated,
          thumbnail: image != null && !_originalKeys.contains(key),
          fileBytes: image?.bytes,
          layoutOrder: _layoutOrders[key],
        ),
      );
    }
    try {
      await store.patchImages(changed, removed);
    } on Exception {
      _dirty.addAll(keys);
    }
  }

  // Read through the existing Drift connection on the same worker that
  // checks the files. No full result set crosses the UI isolate twice.
  static Future<_ImageIndex> _loadIndex(
    String path,
    MediaCacheStore? store,
  ) async {
    if (store != null) {
      final siteId = store.siteId;
      try {
        return await store.db.computeWithDatabase<_ImageIndex, DejavuDatabase>(
          connect: DejavuDatabase.new,
          computation: (db) async {
            final rows = await MediaCacheStore(db, siteId).images();
            return _readIndex((path: path, rows: rows));
          },
        );
      } on Exception {
        // Even without SQLite the bytes can be verified and reused.
      }
    }
    return compute(_readIndex, (path: path, rows: const <ImageIndexRow>[]));
  }

  static _ImageIndex _readIndex(
    ({String path, List<ImageIndexRow> rows}) input,
  ) {
    final dimensions = <String, ForumImageInfo>{};
    final orders = <String, int>{};
    final originals = <String>{};
    final images = <String, CachedForumImage>{};
    final stale = <String>{};
    final files = {
      for (final item in _diskImages(input.path))
        p.basenameWithoutExtension(item.file.path): item,
    };
    final bytes = files.values.fold<int>(
      0,
      (sum, file) => sum + file.stat.size,
    );
    for (final row in input.rows) {
      final key = row.imageKey;
      if (row.width <= 0 || row.height <= 0 || row.mimeExt.isEmpty) {
        stale.add(key);
        continue;
      }
      final info = ForumImageInfo(
        (width: row.width, height: row.height),
        row.mimeExt,
        row.animated,
      );
      if (row.layoutOrder case final order?) {
        dimensions[key] = info;
        orders[key] = order;
        if (dimensions.length > _dimensionLimit) {
          final oldest = dimensions.keys.first;
          dimensions.remove(oldest);
          orders.remove(oldest);
          stale.add(oldest);
        }
      }
      if (row.fileBytes == null) continue;
      final item = files[key];
      if (item == null || item.stat.size != row.fileBytes) {
        stale.add(key);
        continue;
      }
      files.remove(key);
      images[key] = CachedForumImage(item.file, item.stat.size, info);
      if (!row.thumbnail) originals.add(key);
    }
    return (
      bytes: bytes,
      dimensions: dimensions,
      orders: orders,
      images: images,
      originals: originals,
      stale: stale,
      unindexed: files,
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
            final (:removed, :bytes) = await compute(_trimFiles, (
              path: dir.path,
              limit: maxBytes,
            ));
            for (final key in removed) {
              _forgetFile(key);
            }
            _accountedBytes = bytes;
            if (removed.isNotEmpty) {
              await _writeIndex();
              _revision.value++;
            }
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
        // Files without index rows are recoverable on the next startup.
        // If SQLite refuses the clear, leave both disk and memory untouched.
        await indexStore?.clearImages();
        try {
          await compute(_clearFiles, dir.path);
        } on FileSystemException {
          // Only some deletes may have succeeded. Reindex survivors.
          final files = await compute(_diskImages, dir.path);
          final remaining = {
            for (final item in files)
              p.basenameWithoutExtension(item.file.path),
          };
          for (final key in {
            ..._images.keys,
            ..._unindexed.keys,
          }.difference(remaining)) {
            _forgetFile(key);
          }
          _dirty.addAll(_images.keys);
          _dirty.addAll(_dimensions.keys);
          await _writeIndex();
          rethrow;
        }
        for (final key in _images.keys.toList()) {
          _forgetFile(key);
        }
        _dimensions.clear();
        _layoutOrders.clear();
        _dirty.clear();
        _unindexed.clear();
        _thumbs.clear();
        _originalKeys.clear();
        _accountedBytes = 0;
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
    await _writeIndex();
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

  static List<_UnindexedFile> _diskImages(String path) {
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

  static ({List<String> removed, int bytes}) _trimFiles(
    ({String path, int limit}) args,
  ) {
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
    return (removed: removed, bytes: bytes);
  }

  static void _clearFiles(String path) {
    final dir = Directory(path);
    if (!dir.existsSync()) return;
    for (final file in dir.listSync(followLinks: false).whereType<File>()) {
      if (file.path.endsWith('.image') || file.path.endsWith('.part')) {
        try {
          file.deleteSync();
        } on PathNotFoundException {
          continue;
        }
      }
    }
  }

  static Future<ForumImageInfo> _describe(File file, String url) async {
    final headerFile = await file.open();
    final Uint8List header;
    final String ext;
    try {
      header = await headerFile.read(32);
      final format = _magicImageExtension(header);
      ext = format ?? _extensionFromUrl(url);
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
