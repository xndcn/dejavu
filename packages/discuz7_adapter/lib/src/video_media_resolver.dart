import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:forum_core/forum_core.dart';

import 'video_share_recognizer.dart';

/// Platform identity for resolved external media.
/// Thrown when a video metadata or stream resolution request is cancelled.
final class VideoResolutionCancelledException implements Exception {
  const VideoResolutionCancelledException();
}

/// Mutable [ForumCancellation] controller used by video cards and callers.
final class VideoCancellationToken implements ForumCancellation {
  bool _cancelled = false;
  final List<void Function()> _listeners = <void Function()>[];

  @override
  bool get isCancelled => _cancelled;

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    final copy = List<void Function()>.of(_listeners);
    _listeners.clear();
    for (final listener in copy) {
      listener();
    }
  }

  @override
  void Function() addListener(void Function() listener) {
    if (_cancelled) {
      listener();
      return () {};
    }
    _listeners.add(listener);
    return () => _listeners.remove(listener);
  }
}

enum ResolvedVideoPlatform {
  youtube,
  bilibili,
  douyin,
  xiaohongshu,
  directVideo,
}

/// Classification of the resolved destination so non-video shares (e.g.
/// Xiaohongshu normal photo notes, Douyin image albums, or live rooms) degrade
/// or render in their exact native mode instead of a broken VOD player.
enum ResolvedMediaKind {
  video,
  liveStream,
  liveOffline,
  imageNote,
  unavailable,
}

/// Resolved metadata and optional playable media stream for one shared URL.
final class ResolvedVideoMedia {
  const ResolvedVideoMedia({
    required this.sourceUrl,
    required this.canonicalUrl,
    required this.platform,
    required this.kind,
    required this.resolvedAt,
    this.title,
    this.author,
    this.coverUrl,
    this.durationSeconds,
    this.liveViewerCount,
    this.width,
    this.height,
    this.streamUrl,
    this.backupStreamUrls = const <String>[],
    this.streamHeaders = const <String, String>{},
    this.mediaId,
    this.noteReason,
  });

  final String sourceUrl;
  final String canonicalUrl;
  final ResolvedVideoPlatform platform;
  final ResolvedMediaKind kind;
  final DateTime resolvedAt;
  final String? title;
  final String? author;
  final String? coverUrl;
  final int? durationSeconds;
  final int? liveViewerCount;
  final int? width;
  final int? height;
  final String? streamUrl;
  final List<String> backupStreamUrls;
  final Map<String, String> streamHeaders;
  final String? mediaId;
  final String? noteReason;

  /// Ordered list of candidate playable stream URLs (primary followed by backups).
  List<String> get candidateStreamUrls => <String>[
    if (streamUrl != null && streamUrl!.isNotEmpty) streamUrl!,
    for (final u in backupStreamUrls)
      if (u.isNotEmpty && u != streamUrl) u,
  ];
  double? get aspectRatio {
    final w = width;
    final h = height;
    if (w == null || h == null || w <= 0 || h <= 0) return null;
    return w / h;
  }

  bool get isLiveKind =>
      kind == ResolvedMediaKind.liveStream ||
      kind == ResolvedMediaKind.liveOffline;

  bool get isLiveStream => kind == ResolvedMediaKind.liveStream;

  bool get isPlayableVideo =>
      (kind == ResolvedMediaKind.video ||
          kind == ResolvedMediaKind.liveStream) &&
      streamUrl != null &&
      streamUrl!.isNotEmpty;

  bool isMetadataFreshAt(DateTime now) {
    final ttl = isLiveKind
        ? const Duration(seconds: 30)
        : const Duration(hours: 6);
    return now.difference(resolvedAt) < ttl;
  }

  bool get isMetadataFresh => isMetadataFreshAt(DateTime.now());

  /// Stream URLs carry short-lived signatures; live rooms expire aggressively
  /// (30s) so viewers always verify live status and edge URLs.
  bool isStreamFreshAt(DateTime now) {
    if (!isPlayableVideo) return false;
    final ttl = isLiveStream
        ? const Duration(seconds: 30)
        : const Duration(minutes: 20);
    return now.difference(resolvedAt) < ttl;
  }

  bool get isStreamFresh => isStreamFreshAt(DateTime.now());
  Map<String, Object?> toMetadataJson() => <String, Object?>{
    'sourceUrl': sourceUrl,
    'canonicalUrl': canonicalUrl,
    'platform': platform.name,
    'kind': kind.name,
    'resolvedAt': resolvedAt.toUtc().toIso8601String(),
    'title': ?title,
    'author': ?author,
    'coverUrl': ?coverUrl,
    'durationSeconds': ?durationSeconds,
    'width': ?width,
    'height': ?height,
    'mediaId': ?mediaId,
    'noteReason': ?noteReason,
  };

  static ResolvedVideoMedia? fromMetadataJson(Map<String, Object?> json) {
    final sourceUrl = json['sourceUrl'];
    final canonicalUrl = json['canonicalUrl'];
    final platformName = json['platform'];
    final kindName = json['kind'];
    final resolvedAtStr = json['resolvedAt'];
    if (sourceUrl is! String ||
        canonicalUrl is! String ||
        platformName is! String ||
        kindName is! String ||
        resolvedAtStr is! String) {
      return null;
    }
    final platform = ResolvedVideoPlatform.values
        .where((e) => e.name == platformName)
        .firstOrNull;
    final kind = ResolvedMediaKind.values
        .where((e) => e.name == kindName)
        .firstOrNull;
    final resolvedAt = DateTime.tryParse(resolvedAtStr);
    if (platform == null || kind == null || resolvedAt == null) return null;
    return ResolvedVideoMedia(
      sourceUrl: sourceUrl,
      canonicalUrl: canonicalUrl,
      platform: platform,
      kind: kind,
      resolvedAt: resolvedAt,
      title: json['title'] as String?,
      author: json['author'] as String?,
      coverUrl: json['coverUrl'] as String?,
      durationSeconds: (json['durationSeconds'] as num?)?.toInt(),
      width: (json['width'] as num?)?.toInt(),
      height: (json['height'] as num?)?.toInt(),
      mediaId: json['mediaId'] as String?,
      noteReason: json['noteReason'] as String?,
    );
  }

  ResolvedVideoMedia copyWith({
    String? canonicalUrl,
    ResolvedMediaKind? kind,
    DateTime? resolvedAt,
    String? title,
    String? author,
    String? coverUrl,
    int? durationSeconds,
    int? liveViewerCount,
    int? width,
    int? height,
    String? streamUrl,
    List<String>? backupStreamUrls,
    Map<String, String>? streamHeaders,
    String? mediaId,
    String? noteReason,
  }) => ResolvedVideoMedia(
    sourceUrl: sourceUrl,
    canonicalUrl: canonicalUrl ?? this.canonicalUrl,
    platform: platform,
    kind: kind ?? this.kind,
    resolvedAt: resolvedAt ?? this.resolvedAt,
    title: title ?? this.title,
    author: author ?? this.author,
    coverUrl: coverUrl ?? this.coverUrl,
    durationSeconds: durationSeconds ?? this.durationSeconds,
    liveViewerCount: liveViewerCount ?? this.liveViewerCount,
    width: width ?? this.width,
    height: height ?? this.height,
    streamUrl: streamUrl ?? this.streamUrl,
    backupStreamUrls: backupStreamUrls ?? this.backupStreamUrls,
    streamHeaders: streamHeaders ?? this.streamHeaders,
    mediaId: mediaId ?? this.mediaId,
    noteReason: noteReason ?? this.noteReason,
  );
}

/// Optional persistent metadata cache hook (keyed by share sourceUrl) so video
/// titles, covers, durations, and aspect ratios survive process restarts.
abstract interface class VideoMetadataCachePersistence {
  Future<Map<String, ResolvedVideoMedia>> loadAll();
  Future<void> saveAll(Map<String, ResolvedVideoMedia> entries);
}

/// Abstract transport used by [VideoMediaResolver] so production Dio and
/// offline unit tests share the exact same parsing logic without network IO.
abstract interface class VideoHttpTransport {
  Future<({int statusCode, String? location, String body, String finalUrl})>
  get(
    Uri uri, {
    required Map<String, String> headers,
    bool followRedirects = true,
    ForumCancellation? cancellation,
  });

  void close();
}

/// Optional POST capability for [VideoHttpTransport] implementations used to
/// register anonymous visitor tokens (e.g. ByteDance `ttwid`) without breaking
/// existing GET-only test fakes.
abstract interface class VideoHttpPostTransport {
  Future<
    ({
      int statusCode,
      String? location,
      String body,
      String finalUrl,
      List<String> setCookies,
    })
  >
  post(
    Uri uri, {
    required Map<String, String> headers,
    Object? body,
    ForumCancellation? cancellation,
  });
}

/// Default [Dio]-backed transport for [VideoMediaResolver].
///
/// Manually follows redirect chains when [followRedirects] is true so cookies
/// set by intermediate redirects (e.g., Xiaohongshu `xhslink.cn` -> `xiaohongshu.com`
/// `acw_tc` / `abRequestId`) are preserved and forwarded to subsequent hops.
final class DioVideoHttpTransport
    implements VideoHttpTransport, VideoHttpPostTransport {
  DioVideoHttpTransport({Dio? dio})
    : _ownsDio = dio == null,
      _dio =
          dio ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 10),
              receiveTimeout: const Duration(seconds: 15),
              responseType: ResponseType.plain,
              validateStatus: (_) => true,
            ),
          );

  final Dio _dio;
  final bool _ownsDio;
  final Map<String, Map<String, String>> _sessionCookies =
      <String, Map<String, String>>{};

  String _cookieBucketKey(Uri uri) {
    final host = uri.host.toLowerCase();
    if (host == 'xiaohongshu.com' || host.endsWith('.xiaohongshu.com')) {
      return 'xiaohongshu.com';
    }
    if (host == 'bilibili.com' || host.endsWith('.bilibili.com')) {
      return 'bilibili.com';
    }
    if (host == 'douyin.com' ||
        host.endsWith('.douyin.com') ||
        host == 'iesdouyin.com' ||
        host.endsWith('.iesdouyin.com')) {
      return 'douyin.com';
    }
    return host;
  }

  void _captureCookies(Uri uri, Headers responseHeaders) {
    final setCookies = responseHeaders['set-cookie'];
    if (setCookies == null || setCookies.isEmpty) return;
    final bucketKey = _cookieBucketKey(uri);
    final bucket = _sessionCookies.putIfAbsent(
      bucketKey,
      () => <String, String>{},
    );
    for (final raw in setCookies) {
      final parts = raw.split(';');
      final firstPart = parts.first.trim();
      final eq = firstPart.indexOf('=');
      if (eq <= 0) continue;
      final name = firstPart.substring(0, eq).trim();
      final value = firstPart.substring(eq + 1).trim();
      if (name.isEmpty) continue;
      final expired =
          value.isEmpty ||
          parts.skip(1).any((attr) {
            final lower = attr.trim().toLowerCase();
            return lower == 'max-age=0' || lower.startsWith('max-age=-');
          });
      if (expired) {
        bucket.remove(name);
      } else {
        bucket[name] = value;
        // Keep per-origin cookie jar bounded.
        while (bucket.length > 32) {
          bucket.remove(bucket.keys.first);
        }
      }
    }
    while (_sessionCookies.length > 32) {
      _sessionCookies.remove(_sessionCookies.keys.first);
    }
  }

  String? _mergedCookieHeader(Uri uri, String? explicitCookie) {
    final bucket = _sessionCookies[_cookieBucketKey(uri)];
    if (bucket == null || bucket.isEmpty) return explicitCookie;
    final merged = <String, String>{...bucket};
    if (explicitCookie != null && explicitCookie.isNotEmpty) {
      for (final part in explicitCookie.split(';')) {
        final trimmed = part.trim();
        final eq = trimmed.indexOf('=');
        if (eq <= 0) continue;
        merged[trimmed.substring(0, eq).trim()] = trimmed
            .substring(eq + 1)
            .trim();
      }
    }
    return merged.entries.map((e) => '${e.key}=${e.value}').join('; ');
  }

  @override
  Future<({int statusCode, String? location, String body, String finalUrl})>
  get(
    Uri uri, {
    required Map<String, String> headers,
    bool followRedirects = true,
    ForumCancellation? cancellation,
  }) async {
    if (cancellation?.isCancelled ?? false) {
      throw const VideoResolutionCancelledException();
    }
    final cancelToken = CancelToken();
    final removeListener = cancellation?.addListener(() {
      if (!cancelToken.isCancelled) {
        cancelToken.cancel('cancelled');
      }
    });
    try {
      var currentUri = uri;
      final initialBucket = _cookieBucketKey(uri);
      final maxHops = followRedirects ? 6 : 0;
      for (var hop = 0; hop <= maxHops; hop++) {
        if (cancellation?.isCancelled ?? false) {
          throw const VideoResolutionCancelledException();
        }
        final reqHeaders = <String, String>{};
        String? explicitCookie;
        final sameOriginBucket = _cookieBucketKey(currentUri) == initialBucket;
        for (final entry in headers.entries) {
          final lower = entry.key.toLowerCase();
          if (lower == 'cookie') {
            if (sameOriginBucket) explicitCookie = entry.value;
            continue;
          }
          if (!sameOriginBucket && lower == 'origin') {
            continue;
          }
          reqHeaders[entry.key] = entry.value;
        }
        final mergedCookie = _mergedCookieHeader(currentUri, explicitCookie);
        if (mergedCookie != null && mergedCookie.isNotEmpty) {
          reqHeaders['Cookie'] = mergedCookie;
        }
        final response = await _dio.getUri<String>(
          currentUri,
          cancelToken: cancelToken,
          options: Options(
            headers: reqHeaders,
            followRedirects: false,
            maxRedirects: 0,
            responseType: ResponseType.plain,
            validateStatus: (_) => true,
          ),
        );
        _captureCookies(currentUri, response.headers);
        final status = response.statusCode ?? 0;
        final location = response.headers.value('location');
        if (followRedirects &&
            status >= 300 &&
            status < 400 &&
            location != null &&
            location.isNotEmpty &&
            hop < maxHops) {
          currentUri = currentUri.resolve(location);
          continue;
        }
        return (
          statusCode: status,
          location: location,
          body: response.data ?? '',
          finalUrl: currentUri.toString(),
        );
      }
      return (
        statusCode: 0,
        location: null,
        body: '',
        finalUrl: currentUri.toString(),
      );
    } on DioException catch (e) {
      if (e.type == DioExceptionType.cancel ||
          (cancellation?.isCancelled ?? false)) {
        throw const VideoResolutionCancelledException();
      }
      rethrow;
    } finally {
      removeListener?.call();
    }
  }

  @override
  Future<
    ({
      int statusCode,
      String? location,
      String body,
      String finalUrl,
      List<String> setCookies,
    })
  >
  post(
    Uri uri, {
    required Map<String, String> headers,
    Object? body,
    ForumCancellation? cancellation,
  }) async {
    if (cancellation?.isCancelled ?? false) {
      throw const VideoResolutionCancelledException();
    }
    final cancelToken = CancelToken();
    final removeListener = cancellation?.addListener(() {
      if (!cancelToken.isCancelled) {
        cancelToken.cancel('cancelled');
      }
    });
    try {
      final response = await _dio.postUri<String>(
        uri,
        data: body,
        cancelToken: cancelToken,
        options: Options(
          headers: headers,
          followRedirects: false,
          maxRedirects: 0,
          responseType: ResponseType.plain,
          validateStatus: (_) => true,
        ),
      );
      _captureCookies(uri, response.headers);
      final setCookies = response.headers['set-cookie'] ?? const <String>[];
      return (
        statusCode: response.statusCode ?? 0,
        location: response.headers.value('location'),
        body: response.data ?? '',
        finalUrl: uri.toString(),
        setCookies: List<String>.unmodifiable(setCookies),
      );
    } on DioException catch (e) {
      if (e.type == DioExceptionType.cancel ||
          (cancellation?.isCancelled ?? false)) {
        throw const VideoResolutionCancelledException();
      }
      rethrow;
    } finally {
      removeListener?.call();
    }
  }

  @override
  void close() {
    _sessionCookies.clear();
    if (_ownsDio) {
      _dio.close(force: true);
    }
  }
}

/// Client-side, login-free media metadata & playable stream resolver for
/// Bilibili, Douyin, Xiaohongshu, and direct video URLs.
///
/// - Lightweight metadata mode (`resolveStream: false`) fetches cover, title,
///   author, duration, and natural aspect ratio for B1-B contact-sheet layout
///   without requesting video stream URLs until playback starts (except where
///   the single SSR/Feed payload already contains the stream).
/// - Playback mode (`resolveStream: true`) resolves direct MP4 stream URLs
///   plus required HTTP headers (e.g., Bilibili `Referer`).
/// - Deduplicates concurrent in-flight lookups and caches results in memory.
class VideoMediaResolver {
  VideoMediaResolver({
    VideoHttpTransport? transport,
    DateTime Function()? clock,
    int maxCacheEntries = 240,
    VideoMetadataCachePersistence? persistence,
  }) : _transport = transport ?? DioVideoHttpTransport(),
       _clock = clock ?? DateTime.now,
       _maxCacheEntries = maxCacheEntries,
       _persistence = persistence;

  static const String desktopUserAgent =
      'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';
  static const String mobileUserAgent =
      'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36';
  static const String iosSafariUserAgent =
      'Mozilla/5.0 (iPhone; CPU iPhone OS 17_6 like Mac OS X) '
      'AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.6 '
      'Mobile/15E148 Safari/604.1';

  static final RegExp _bvidInUrl = RegExp(r'(BV[0-9A-Za-z]{10})');
  static final RegExp _aidInUrl = RegExp(r'/video/av(\d+)');
  static final RegExp _douyinIdInUrl = RegExp(
    r'/(?:share/)?(?:video|note|slides)/(\d{15,20})',
  );
  static final RegExp _ogTitleRe = RegExp(
    r'''<meta[^>]+(?:property|name)=["']og:title["'][^>]+content=["']([^"']+)["']''',
    caseSensitive: false,
  );
  static final RegExp _ogImageRe = RegExp(
    r'''<meta[^>]+(?:property|name)=["']og:image["'][^>]+content=["']([^"']+)["']''',
    caseSensitive: false,
  );
  static final RegExp _ogVideoRe = RegExp(
    r'''<meta[^>]+(?:property|name)=["']og:video["'][^>]+content=["']([^"']+)["']''',
    caseSensitive: false,
  );
  static final RegExp _ogTypeRe = RegExp(
    r'''<meta[^>]+(?:property|name)=["']og:type["'][^>]+content=["']([^"']+)["']''',
    caseSensitive: false,
  );

  final VideoHttpTransport _transport;
  final DateTime Function() _clock;
  final int _maxCacheEntries;
  final VideoMetadataCachePersistence? _persistence;
  Timer? _persistDebounce;
  final Map<String, ResolvedVideoMedia> _cache = <String, ResolvedVideoMedia>{};
  final List<void Function(String cacheKey, ResolvedVideoMedia media)>
  _cacheListeners =
      <void Function(String cacheKey, ResolvedVideoMedia media)>[];

  /// Registers a lightweight listener notified whenever cached video/live
  /// metadata updates (e.g. so the reader Minimap refreshes cached titles,
  /// durations, and excludes photo notes asynchronously without extra IO).
  /// Returns a disposer callback.
  void Function() addCacheListener(
    void Function(String cacheKey, ResolvedVideoMedia media) listener,
  ) {
    _cacheListeners.add(listener);
    return () => _cacheListeners.remove(listener);
  }

  final Map<String, _SharedInFlightResolution> _inFlightMeta =
      <String, _SharedInFlightResolution>{};
  final Map<String, _SharedInFlightResolution> _inFlightStream =
      <String, _SharedInFlightResolution>{};
  // Shared single-flight anonymous visitor sessions / signing keys across
  // platforms (Bilibili buvid3/buvid4 + WBI daily key, ByteDance ttwid).
  final Map<String, ({String value, DateTime expiresAt})> _visitorTokens =
      <String, ({String value, DateTime expiresAt})>{};
  final Map<String, Future<String?>> _visitorTokenFutures =
      <String, Future<String?>>{};
  bool _xhsWarmedUp = false;

  static const List<int> _biliWbiMixinTab = <int>[
    46,
    47,
    18,
    2,
    53,
    8,
    23,
    32,
    15,
    50,
    10,
    31,
    58,
    3,
    45,
    35,
    27,
    43,
    5,
    49,
    33,
    9,
    42,
    19,
    29,
    28,
    14,
    39,
    12,
    38,
    41,
    13,
    37,
    48,
    7,
    16,
    24,
    55,
    40,
    61,
    26,
    17,
    0,
    1,
    60,
    51,
    30,
    4,
    22,
    25,
    54,
    21,
    56,
    59,
    6,
    63,
    57,
    62,
    11,
    36,
    20,
    34,
    44,
    52,
  ];

  /// Returns a cached snapshot immediately if available, or `null`.
  ResolvedVideoMedia? peekCached(String sourceUrl) => _cache[sourceUrl];

  /// Hydrates cached metadata from [VideoMetadataCachePersistence] at startup.
  Future<void> initialize() async {
    final p = _persistence;
    if (p == null) return;
    try {
      final loaded = await p.loadAll();
      for (final entry in loaded.entries) {
        if (entry.value.kind != ResolvedMediaKind.unavailable &&
            !entry.value.isLiveKind) {
          _cache.putIfAbsent(entry.key, () => entry.value);
        }
      }
      while (_cache.length > _maxCacheEntries) {
        _cache.remove(_cache.keys.first);
      }
    } catch (_) {
      // Corrupt or missing cache starts clean.
    }
  }

  /// Resolves lightweight metadata (and playable stream when [resolveStream]
  /// is true) for [share].
  Future<ResolvedVideoMedia> resolve(
    ProjectedVideoShare share, {
    bool resolveStream = false,
    bool forceRefresh = false,
    ForumCancellation? cancellation,
  }) async {
    if (cancellation?.isCancelled ?? false) {
      throw const VideoResolutionCancelledException();
    }
    final key = share.cacheKey;
    // Direct video URL needs zero extra resolution.
    if (share.directStreamUrl != null &&
        share.platformHint == VideoPlatform.directVideo) {
      final direct = ResolvedVideoMedia(
        sourceUrl: key,
        canonicalUrl: share.directStreamUrl!,
        platform: ResolvedVideoPlatform.directVideo,
        kind: ResolvedMediaKind.video,
        resolvedAt: _clock(),
        title: share.fallbackTitle ?? '直链视频',
        coverUrl: share.thumbnailUrl,
        streamUrl: share.directStreamUrl,
      );
      _putCache(key, direct);
      return direct;
    }

    // An official embed has no second stream resolution phase.
    if (share.share.kind == VideoShareKind.youtubeVideo) resolveStream = false;
    final cached = forceRefresh ? null : _cache[key];
    if (cached != null && cached.kind != ResolvedMediaKind.unavailable) {
      final now = _clock();
      if (!resolveStream && cached.isMetadataFreshAt(now)) return cached;
      if (resolveStream &&
          ((cached.kind != ResolvedMediaKind.video &&
                  cached.kind != ResolvedMediaKind.liveStream &&
                  cached.kind != ResolvedMediaKind.liveOffline) ||
              cached.isStreamFreshAt(now))) {
        return cached;
      }
    }
    final map = resolveStream ? _inFlightStream : _inFlightMeta;
    if (!forceRefresh) {
      final existing = map[key];
      if (existing != null) {
        return existing.attach(cancellation);
      }
    }

    final sharedToken = VideoCancellationToken();
    late final _SharedInFlightResolution entry;
    final future = () async {
      try {
        final result = await _resolveUncached(
          share,
          resolveStream: resolveStream,
          cachedMeta: cached,
          cancellation: sharedToken,
        );
        if (result.kind != ResolvedMediaKind.unavailable) {
          _putCache(key, result);
        }
        return result;
      } finally {
        if (identical(map[key], entry)) {
          map.remove(key);
        }
      }
    }();
    entry = _SharedInFlightResolution(future, sharedToken);
    if (!forceRefresh) {
      map[key] = entry;
    }
    return entry.attach(cancellation);
  }

  Future<ResolvedVideoMedia> _resolveUncached(
    ProjectedVideoShare share, {
    required bool resolveStream,
    required ResolvedVideoMedia? cachedMeta,
    required ForumCancellation? cancellation,
  }) async {
    switch (share.share.kind) {
      case VideoShareKind.youtubeVideo:
        return _resolveYouTube(share, cancellation);
      case VideoShareKind.bilibiliVideo || VideoShareKind.bilibiliShort:
        return _resolveBilibili(
          share,
          resolveStream: resolveStream,
          cachedMeta: cachedMeta,
          cancellation: cancellation,
        );
      case VideoShareKind.bilibiliLive:
        return _resolveBilibiliLive(
          share,
          roomId: share.share.videoId,
          resolveStream: resolveStream,
          cancellation: cancellation,
        );
      case VideoShareKind.douyinVideo || VideoShareKind.douyinShort:
        return _resolveDouyin(share, cancellation: cancellation);
      case VideoShareKind.douyinLive:
        return _resolveDouyinLive(
          share,
          landingUri: share.share.uri,
          roomId: share.share.videoId,
          cancellation: cancellation,
        );
      case VideoShareKind.xiaohongshuNote:
        return _resolveXiaohongshu(share, cancellation: cancellation);
      case VideoShareKind.xiaohongshuLive:
        return _resolveXiaohongshuLive(
          share,
          roomId: share.share.videoId,
          landingUri: share.share.uri,
          cancellation: cancellation,
        );
    }
  }

  // oEmbed is metadata only. Never execute returned HTML or pass a watch
  // page to the native decoder. Playback works even if this request fails.
  Future<ResolvedVideoMedia> _resolveYouTube(
    ProjectedVideoShare share,
    ForumCancellation? cancellation,
  ) async {
    final id = share.share.videoId!;
    final response = await _transport.get(
      Uri.https('www.youtube.com', '/oembed', {
        'url': 'https://www.youtube.com/watch?v=$id',
        'format': 'json',
      }),
      headers: const {
        'Accept': 'application/json',
        'User-Agent': desktopUserAgent,
      },
      followRedirects: false,
      cancellation: cancellation,
    );
    final data = response.statusCode == 200
        ? _tryDecodeJsonMap(response.body)
        : null;
    if (data?['type'] != 'video') throw const FormatException('YouTube oEmbed');
    return ResolvedVideoMedia(
      sourceUrl: share.cacheKey,
      canonicalUrl: share.cacheKey,
      platform: ResolvedVideoPlatform.youtube,
      kind: ResolvedMediaKind.video,
      resolvedAt: _clock(),
      mediaId: id,
      title: data?['title'] as String?,
      author: data?['author_name'] as String?,
      coverUrl: 'https://i.ytimg.com/vi/$id/hqdefault.jpg',
    );
  }

  Future<ResolvedVideoMedia> _resolveBilibili(
    ProjectedVideoShare share, {
    required bool resolveStream,
    required ResolvedVideoMedia? cachedMeta,
    required ForumCancellation? cancellation,
  }) async {
    final sourceUrl = share.cacheKey;
    var canonicalUri = share.share.uri;
    var bvid = share.share.videoId?.startsWith('BV') == true
        ? share.share.videoId
        : null;
    var aid = share.share.videoId?.startsWith('av') == true
        ? share.share.videoId!.substring(2)
        : null;

    if (bvid == null &&
        aid == null &&
        share.share.kind == VideoShareKind.bilibiliShort) {
      final hop = await _resolveRedirectOnce(
        share.share.uri,
        userAgent: desktopUserAgent,
        cancellation: cancellation,
      );
      if (hop != null) {
        canonicalUri = hop;
        if (hop.host.toLowerCase() == 'live.bilibili.com') {
          final liveRoomId = RegExp(
            r'^/(?:h5/)?([0-9]{1,12})/?$',
          ).firstMatch(hop.path)?.group(1);
          return _resolveBilibiliLive(
            share,
            roomId: liveRoomId,
            resolveStream: resolveStream,
            cancellation: cancellation,
          );
        }
        bvid = _bvidInUrl.firstMatch(hop.toString())?.group(1);
        aid = _aidInUrl.firstMatch(hop.path)?.group(1);
      }
    }
    if (bvid == null && aid == null) {
      return ResolvedVideoMedia(
        sourceUrl: sourceUrl,
        canonicalUrl: canonicalUri.toString(),
        platform: ResolvedVideoPlatform.bilibili,
        kind: ResolvedMediaKind.unavailable,
        resolvedAt: _clock(),
        title: share.fallbackTitle ?? 'Bilibili 链接',
        noteReason: '未能解析视频编号（可能为直播/专栏/动态链接）',
      );
    }

    // 1. Fetch public view API for metadata + cid + dimension (with buvid3
    // cookie + m.bilibili.com SSR fallback when api.bilibili.com throttles
    // or blocks unauthenticated requests).
    final biliCookie = await _ensureBiliCookie(cancellation);
    final apiHeaders = <String, String>{
      'User-Agent': desktopUserAgent,
      'Referer': 'https://www.bilibili.com/',
      'Origin': 'https://www.bilibili.com',
      'Accept': 'application/json, text/plain, */*',
      'Accept-Language': 'zh-CN,zh;q=0.9',
      'Cookie': ?biliCookie,
    };
    final viewUri = bvid != null
        ? Uri.https('api.bilibili.com', '/x/web-interface/view', {'bvid': bvid})
        : Uri.https('api.bilibili.com', '/x/web-interface/view', {'aid': aid!});
    Map<String, Object?>? data;
    try {
      final viewResp = await _transport.get(
        viewUri,
        headers: apiHeaders,
        cancellation: cancellation,
      );
      final viewJson = _tryDecodeJsonMap(viewResp.body);
      final rawData = viewJson?['data'];
      if (viewJson != null &&
          viewJson['code'] == 0 &&
          rawData is Map<String, Object?>) {
        data = rawData;
      }
    } on VideoResolutionCancelledException {
      rethrow;
    } catch (_) {
      // Fall through to mobile SSR fallback below.
    }

    String? ssrStreamUrl;
    if (data == null && bvid != null) {
      final ssr = await _resolveBilibiliMobileSsr(
        bvid,
        cancellation: cancellation,
      );
      if (ssr != null) {
        data = ssr.viewInfo;
        ssrStreamUrl = ssr.streamUrl;
      }
    }

    if (data == null) {
      return ResolvedVideoMedia(
        sourceUrl: sourceUrl,
        canonicalUrl: bvid != null
            ? 'https://www.bilibili.com/video/$bvid'
            : canonicalUri.toString(),
        platform: ResolvedVideoPlatform.bilibili,
        kind: ResolvedMediaKind.unavailable,
        resolvedAt: _clock(),
        title: share.fallbackTitle ?? bvid ?? 'Bilibili 视频',
        mediaId: bvid ?? (aid != null ? 'av$aid' : null),
        noteReason: '视频暂不可用或触发站点风控，可重试或原站打开',
      );
    }

    final resolvedBvid = (data['bvid'] as String?) ?? bvid;
    final cid = _resolveBiliCid(data, canonicalUri.queryParameters['p']);
    final title = (data['title'] as String?)?.trim();
    final owner = data['owner'] is Map<String, Object?>
        ? (data['owner']! as Map<String, Object?>)['name'] as String?
        : null;
    final rawPic = (data['pic'] as String?)?.trim();
    final coverUrl = _normalizeHttpsUrl(rawPic);
    final duration = (data['duration'] as num?)?.toInt();
    final dim = data['dimension'] is Map<String, Object?>
        ? data['dimension']! as Map<String, Object?>
        : null;
    final rotate = (dim?['rotate'] as num?)?.toInt() ?? 0;
    final rawW = (dim?['width'] as num?)?.toInt();
    final rawH = (dim?['height'] as num?)?.toInt();
    final width = (rotate == 90 || rotate == 270) ? rawH : rawW;
    final height = (rotate == 90 || rotate == 270) ? rawW : rawH;
    final canonicalUrl = resolvedBvid != null
        ? 'https://www.bilibili.com/video/$resolvedBvid'
        : canonicalUri.toString();

    final canReuseCachedStream =
        cachedMeta != null && cachedMeta.isStreamFreshAt(_clock());
    String? streamUrl = canReuseCachedStream
        ? cachedMeta.streamUrl
        : _normalizeHttpsUrl(ssrStreamUrl);
    final backupUrls = <String>[
      if (canReuseCachedStream) ...cachedMeta.backupStreamUrls,
    ];
    var streamHeaders =
        canReuseCachedStream && cachedMeta.streamHeaders.isNotEmpty
        ? cachedMeta.streamHeaders
        : (streamUrl != null && ssrStreamUrl != null)
        ? const <String, String>{
            'User-Agent': mobileUserAgent,
            'Referer': 'https://m.bilibili.com/',
          }
        : const <String, String>{
            'User-Agent': desktopUserAgent,
            'Referer': 'https://www.bilibili.com/',
          };

    if (resolveStream &&
        streamUrl == null &&
        resolvedBvid != null &&
        cid != null) {
      // Prefer official WBI-signed `/x/player/wbi/playurl` (per bilibili-API-collect
      // & yt-dlp), falling back to legacy `/x/player/playurl` and m.bilibili.com SSR.
      final wbiMixinKey = await _ensureBiliWbiMixinKey(
        apiHeaders: apiHeaders,
        cancellation: cancellation,
      );
      final playAttempts =
          <({String path, Map<String, String> params, bool signWbi})>[
            if (wbiMixinKey != null) ...[
              (
                path: '/x/player/wbi/playurl',
                params: {
                  'bvid': resolvedBvid,
                  'cid': cid.toString(),
                  'qn': '64',
                  'fnval': '1',
                  'platform': 'html5',
                  'high_quality': '1',
                },
                signWbi: true,
              ),
              (
                path: '/x/player/wbi/playurl',
                params: {
                  'bvid': resolvedBvid,
                  'cid': cid.toString(),
                  'qn': '32',
                  'fnval': '1',
                  'platform': 'html5',
                },
                signWbi: true,
              ),
            ],
            (
              path: '/x/player/playurl',
              params: {
                'bvid': resolvedBvid,
                'cid': cid.toString(),
                'qn': '64',
                'fnval': '1',
                'platform': 'html5',
                'high_quality': '1',
              },
              signWbi: false,
            ),
            (
              path: '/x/player/playurl',
              params: {
                'bvid': resolvedBvid,
                'cid': cid.toString(),
                'qn': '32',
                'fnval': '1',
                'platform': 'html5',
              },
              signWbi: false,
            ),
          ];
      for (final attempt in playAttempts) {
        try {
          final queryParams = attempt.signWbi && wbiMixinKey != null
              ? signBilibiliWbiParams(
                  attempt.params,
                  mixinKey: wbiMixinKey,
                  now: _clock(),
                )
              : attempt.params;
          final playUri = Uri.https(
            'api.bilibili.com',
            attempt.path,
            queryParams,
          );
          final playResp = await _transport.get(
            playUri,
            headers: apiHeaders,
            cancellation: cancellation,
          );
          final playJson = _tryDecodeJsonMap(playResp.body);
          final pData = playJson?['data'];
          if (pData is Map<String, Object?>) {
            final durl = pData['durl'];
            if (durl is List<Object?> && durl.isNotEmpty) {
              final first = durl.first;
              if (first is Map<String, Object?>) {
                final u = _normalizeHttpsUrl(first['url'] as String?);
                if (u != null && u.isNotEmpty) {
                  streamUrl = u;
                  final backups = first['backup_url'];
                  if (backups is List<Object?>) {
                    for (final b in backups) {
                      if (b is String) {
                        final norm = _normalizeHttpsUrl(b);
                        if (norm != null &&
                            norm.isNotEmpty &&
                            norm != streamUrl &&
                            !backupUrls.contains(norm)) {
                          backupUrls.add(norm);
                        }
                      }
                    }
                  }
                  break;
                }
              }
            }
          }
        } on VideoResolutionCancelledException {
          rethrow;
        } catch (_) {
          // Try next fallback endpoint / quality / mobile SSR.
        }
      }

      if (streamUrl == null) {
        final ssr = await _resolveBilibiliMobileSsr(
          resolvedBvid,
          cancellation: cancellation,
        );
        final normalizedSsr = _normalizeHttpsUrl(ssr?.streamUrl);
        if (normalizedSsr != null) {
          streamUrl = normalizedSsr;
          streamHeaders = const <String, String>{
            'User-Agent': mobileUserAgent,
            'Referer': 'https://m.bilibili.com/',
          };
        }
      }
    }

    return ResolvedVideoMedia(
      sourceUrl: sourceUrl,
      canonicalUrl: canonicalUrl,
      platform: ResolvedVideoPlatform.bilibili,
      kind: ResolvedMediaKind.video,
      resolvedAt: _clock(),
      title: (title != null && title.isNotEmpty) ? title : share.fallbackTitle,
      author: owner ?? share.fallbackAuthor,
      coverUrl: coverUrl,
      durationSeconds: duration,
      width: width,
      height: height,
      streamUrl: streamUrl,
      backupStreamUrls: backupUrls.isEmpty
          ? const <String>[]
          : List<String>.unmodifiable(backupUrls),
      streamHeaders: streamHeaders,
      mediaId: resolvedBvid,
    );
  }

  /// Generic single-flight anonymous visitor token / signing key cache with
  /// TTL and cancellation isolation (one cancelled caller never aborts the
  /// shared bootstrap request).
  Future<String?> _ensureVisitorToken(
    String slot, {
    required Duration ttl,
    required Future<String?> Function() fetcher,
    bool forceRefresh = false,
    ForumCancellation? cancellation,
  }) {
    if (cancellation?.isCancelled ?? false) {
      return Future<String?>.error(const VideoResolutionCancelledException());
    }
    if (!forceRefresh) {
      final cached = _visitorTokens[slot];
      if (cached != null && _clock().isBefore(cached.expiresAt)) {
        return Future<String?>.value(cached.value);
      }
    } else {
      _visitorTokens.remove(slot);
    }
    final pending = _visitorTokenFutures[slot];
    if (pending != null) {
      return _awaitWithCancellation(pending, cancellation);
    }
    final future = () async {
      try {
        final value = await fetcher();
        if (value != null && value.isNotEmpty) {
          _visitorTokens[slot] = (value: value, expiresAt: _clock().add(ttl));
          return value;
        }
      } catch (_) {
        // Best-effort anonymous bootstrap; caller degrades gracefully.
      }
      return _visitorTokens[slot]?.value;
    }();
    _visitorTokenFutures[slot] = future;
    unawaited(
      future.whenComplete(() {
        if (identical(_visitorTokenFutures[slot], future)) {
          _visitorTokenFutures.remove(slot);
        }
      }),
    );
    return _awaitWithCancellation(future, cancellation);
  }

  Future<String?> _ensureBiliCookie(ForumCancellation? cancellation) =>
      _ensureVisitorToken(
        'bili_buvid',
        ttl: const Duration(hours: 24),
        cancellation: cancellation,
        fetcher: () async {
          final resp = await _transport.get(
            Uri.https('api.bilibili.com', '/x/frontend/finger/spi'),
            headers: const <String, String>{
              'User-Agent': desktopUserAgent,
              'Referer': 'https://www.bilibili.com/',
            },
          );
          final jsonMap = _tryDecodeJsonMap(resp.body);
          final d = jsonMap?['data'];
          if (d is Map<String, Object?>) {
            final b3 = d['b_3'] as String?;
            final b4 = d['b_4'] as String?;
            if (b3 != null && b3.isNotEmpty) {
              return (b4 != null && b4.isNotEmpty)
                  ? 'buvid3=$b3; buvid4=$b4'
                  : 'buvid3=$b3';
            }
          }
          return null;
        },
      );

  /// Fetches and caches Bilibili's daily WBI mixin key from
  /// `/x/web-interface/nav` (same algorithm as yt-dlp & bilibili-API-collect).
  Future<String?> _ensureBiliWbiMixinKey({
    required Map<String, String> apiHeaders,
    ForumCancellation? cancellation,
  }) => _ensureVisitorToken(
    'bili_wbi_mixin',
    ttl: const Duration(hours: 6),
    cancellation: cancellation,
    fetcher: () async {
      final resp = await _transport.get(
        Uri.https('api.bilibili.com', '/x/web-interface/nav'),
        headers: apiHeaders,
      );
      final jsonMap = _tryDecodeJsonMap(resp.body);
      final data = jsonMap?['data'];
      if (data is! Map<String, Object?>) return null;
      final wbiImg = data['wbi_img'];
      if (wbiImg is! Map<String, Object?>) return null;
      final imgUrl = wbiImg['img_url'] as String?;
      final subUrl = wbiImg['sub_url'] as String?;
      if (imgUrl == null || subUrl == null) return null;
      final imgKey = _extractWbiKeySegment(imgUrl);
      final subKey = _extractWbiKeySegment(subUrl);
      if (imgKey == null || subKey == null) return null;
      return computeBilibiliWbiMixinKey(imgKey, subKey);
    },
  );

  static String? _extractWbiKeySegment(String rawUrl) {
    final slash = rawUrl.lastIndexOf('/');
    final file = slash >= 0 ? rawUrl.substring(slash + 1) : rawUrl;
    final dot = file.indexOf('.');
    final key = dot > 0 ? file.substring(0, dot) : file;
    return key.length >= 32 ? key : null;
  }

  /// Computes Bilibili's 32-char WBI mixin key from `img_key` + `sub_key`.
  static String? computeBilibiliWbiMixinKey(String imgKey, String subKey) {
    final raw = '$imgKey$subKey';
    if (raw.length < 64) return null;
    final buf = StringBuffer();
    for (var i = 0; i < 32; i++) {
      buf.writeCharCode(raw.codeUnitAt(_biliWbiMixinTab[i]));
    }
    return buf.toString();
  }

  /// Signs Bilibili Web API query parameters using official WBI (`wts` + `w_rid`).
  static Map<String, String> signBilibiliWbiParams(
    Map<String, String> params, {
    required String mixinKey,
    DateTime? now,
  }) {
    final wts = ((now ?? DateTime.now()).millisecondsSinceEpoch ~/ 1000)
        .toString();
    final filtered = <String, String>{};
    final keys = <String>[...params.keys, 'wts']..sort();
    final stripRe = RegExp(r"[!'()*]");
    for (final k in keys) {
      final raw = k == 'wts' ? wts : (params[k] ?? '');
      filtered[k] = raw.replaceAll(stripRe, '');
    }
    final encodedPairs = <String>[
      for (final k in keys)
        '${Uri.encodeQueryComponent(k).replaceAll('+', '%20')}='
            '${Uri.encodeQueryComponent(filtered[k]!).replaceAll('+', '%20')}',
    ];
    final query = encodedPairs.join('&');
    final wRid = md5.convert(utf8.encode('$query$mixinKey')).toString();
    return <String, String>{...filtered, 'w_rid': wRid};
  }

  /// Registers an anonymous ByteDance `ttwid` visitor cookie via the official
  /// union register endpoint so `iesdouyin.com` SSR embeds `videoInfoRes` and
  /// `live.douyin.com/webcast/room/web/enter/` succeeds without login.
  Future<String?> _ensureDouyinTtwid({
    bool forceRefresh = false,
    ForumCancellation? cancellation,
  }) => _ensureVisitorToken(
    'douyin_ttwid',
    ttl: const Duration(hours: 24),
    forceRefresh: forceRefresh,
    cancellation: cancellation,
    fetcher: () async {
      final Object transport = _transport;
      if (transport is! VideoHttpPostTransport) return null;
      final payload = jsonEncode(const <String, Object?>{
        'region': 'cn',
        'aid': 6383,
        'need_fid': false,
        'service': 'www.douyin.com',
        'migrate_info': <String, String>{'ticket': '', 'source': 'node'},
        'cb_url_protocol': 'https',
        'union': true,
      });
      final resp = await transport.post(
        Uri.https('ttwid.bytedance.com', '/ttwid/union/register/'),
        headers: const <String, String>{
          'User-Agent': iosSafariUserAgent,
          'Content-Type': 'application/json',
          'Accept': 'application/json',
        },
        body: payload,
      );
      for (final raw in resp.setCookies) {
        final m = RegExp(r'ttwid=([^;]+)').firstMatch(raw);
        if (m != null && m.group(1)!.isNotEmpty) {
          return m.group(1)!;
        }
      }
      return null;
    },
  );
  static Future<T> _awaitWithCancellation<T>(
    Future<T> future,
    ForumCancellation? cancellation,
  ) {
    if (cancellation == null) return future;
    if (cancellation.isCancelled) {
      return Future<T>.error(const VideoResolutionCancelledException());
    }
    final completer = Completer<T>();
    final remove = cancellation.addListener(() {
      if (!completer.isCompleted) {
        completer.completeError(const VideoResolutionCancelledException());
      }
    });
    future.then(
      (value) {
        remove();
        if (!completer.isCompleted) completer.complete(value);
      },
      onError: (Object error, StackTrace st) {
        remove();
        if (!completer.isCompleted) completer.completeError(error, st);
      },
    );
    return completer.future;
  }

  static String? _normalizeHttpsUrl(String? raw) {
    final trimmed = raw?.trim();
    if (trimmed == null || trimmed.isEmpty) return null;
    if (trimmed.startsWith('http://')) {
      final uri = Uri.tryParse(trimmed);
      final host = uri?.host.toLowerCase();
      if (host == '127.0.0.1' || host == 'localhost' || host == '::1') {
        return trimmed;
      }
      return trimmed.replaceFirst('http://', 'https://');
    }
    return trimmed;
  }

  Future<({Map<String, Object?> viewInfo, String? streamUrl})?>
  _resolveBilibiliMobileSsr(
    String bvid, {
    required ForumCancellation? cancellation,
  }) async {
    try {
      final resp = await _transport.get(
        Uri.https('m.bilibili.com', '/video/$bvid'),
        headers: const <String, String>{
          'User-Agent': mobileUserAgent,
          'Accept-Language': 'zh-CN,zh;q=0.9',
        },
        cancellation: cancellation,
      );
      final state = extractInitialStateJson(resp.body);
      final video = state?['video'];
      if (video is! Map<String, Object?>) return null;
      final viewInfo = video['viewInfo'];
      if (viewInfo is! Map<String, Object?> ||
          (viewInfo['title'] as String?)?.trim().isEmpty != false) {
        return null;
      }
      String? streamUrl;
      final playUrlInfo = video['playUrlInfo'];
      if (playUrlInfo is List<Object?> && playUrlInfo.isNotEmpty) {
        final first = playUrlInfo.first;
        if (first is Map<String, Object?>) {
          final u = first['url'] as String?;
          if (u != null && u.isNotEmpty) {
            streamUrl = u;
          }
        }
      }
      return (viewInfo: viewInfo, streamUrl: streamUrl);
    } on VideoResolutionCancelledException {
      rethrow;
    } catch (_) {
      return null;
    }
  }

  int? _resolveBiliCid(Map<String, Object?> data, String? pParam) {
    final pageIndex = int.tryParse(pParam ?? '') ?? 1;
    final pages = data['pages'];
    if (pages is List<Object?> && pageIndex >= 1 && pageIndex <= pages.length) {
      final entry = pages[pageIndex - 1];
      if (entry is Map<String, Object?> && entry['cid'] is num) {
        return (entry['cid']! as num).toInt();
      }
    }
    final cid = data['cid'];
    return cid is num ? cid.toInt() : null;
  }

  Future<ResolvedVideoMedia> _resolveDouyin(
    ProjectedVideoShare share, {
    required ForumCancellation? cancellation,
  }) async {
    final sourceUrl = share.cacheKey;
    var canonicalUri = share.share.uri;
    var awemeId = share.share.videoId;
    var isImagePost = false;

    if (awemeId == null && share.share.kind == VideoShareKind.douyinShort) {
      final hop = await _resolveRedirectOnce(
        share.share.uri,
        userAgent: mobileUserAgent,
        cancellation: cancellation,
      );
      if (hop != null) {
        canonicalUri = hop;
        final hopHost = hop.host.toLowerCase();
        final path = hop.path.toLowerCase();
        if (hopHost == 'webcast.amemv.com' || hopHost == 'live.douyin.com') {
          final roomId =
              RegExp(
                r'/reflow/([0-9]{10,22})',
              ).firstMatch(hop.path)?.group(1) ??
              RegExp(r'^/([0-9]{5,20})/?$').firstMatch(hop.path)?.group(1) ??
              hop.queryParameters['room_id'];
          return _resolveDouyinLive(
            share,
            landingUri: hop,
            roomId: roomId,
            cancellation: cancellation,
          );
        }
        if (path.contains('/note/') || path.contains('/slides/')) {
          isImagePost = true;
        }
        awemeId = _douyinIdInUrl.firstMatch(hop.path)?.group(1);
      }
    }
    if (awemeId == null) {
      return ResolvedVideoMedia(
        sourceUrl: sourceUrl,
        canonicalUrl: canonicalUri.toString(),
        platform: ResolvedVideoPlatform.douyin,
        kind: isImagePost
            ? ResolvedMediaKind.imageNote
            : ResolvedMediaKind.unavailable,
        resolvedAt: _clock(),
        title: share.fallbackTitle ?? '抖音分享',
        author: share.fallbackAuthor,
        noteReason: isImagePost ? '该分享为抖音图文/图集，非视频' : '未能解析抖音作品 ID',
      );
    }

    final cleanCanonical = isImagePost
        ? 'https://www.douyin.com/note/$awemeId'
        : 'https://www.douyin.com/video/$awemeId';

    // 1. Query Douyin mobile feed endpoints (primary + fallback host), no cookies.
    const hosts = <String>['api5-normal-c-hl.amemv.com', 'aweme.snssdk.com'];
    Map<String, Object?>? aweme;
    for (final host in hosts) {
      final feedUri = Uri.https(host, '/aweme/v1/feed/', {
        'aweme_id': awemeId,
        'aid': '1128',
      });
      try {
        final resp = await _transport.get(
          feedUri,
          headers: const <String, String>{
            'User-Agent': mobileUserAgent,
            'Accept-Language': 'zh-CN,zh;q=0.9',
          },
          cancellation: cancellation,
        );
        final jsonMap = _tryDecodeJsonMap(resp.body);
        final list = jsonMap?['aweme_list'];
        if (list is List<Object?>) {
          for (final item in list) {
            if (item is Map<String, Object?> &&
                item['aweme_id']?.toString() == awemeId) {
              aweme = item;
              break;
            }
          }
        }
        if (aweme != null) break;
      } on VideoResolutionCancelledException {
        rethrow;
      } catch (_) {
        // Fall through to backup host.
      }
    }

    // 2. Fallback: `iesdouyin.com` mobile share SSR (`window._ROUTER_DATA`) with
    // an anonymous server-issued `ttwid` cookie. Certain works (e.g. duets /
    // specific feed buckets) are omitted by `/aweme/v1/feed/` while SSR returns
    // the complete `videoInfoRes.item_list[0]` with cover, dimensions, and stream.
    aweme ??= await _resolveDouyinShareSsr(
      awemeId: awemeId,
      isImagePost: isImagePost,
      cancellation: cancellation,
    );
    if (aweme == null) {
      return ResolvedVideoMedia(
        sourceUrl: sourceUrl,
        canonicalUrl: cleanCanonical,
        platform: ResolvedVideoPlatform.douyin,
        kind: isImagePost
            ? ResolvedMediaKind.imageNote
            : ResolvedMediaKind.unavailable,
        resolvedAt: _clock(),
        title: share.fallbackTitle ?? '抖音短视频',
        author: share.fallbackAuthor,
        mediaId: awemeId,
        noteReason: isImagePost ? '抖音图文作品' : '视频暂不可用或需原站查看',
      );
    }

    final awemeType = (aweme['aweme_type'] as num?)?.toInt();
    final images = aweme['images'];
    final hasImageAlbum =
        isImagePost ||
        awemeType == 68 ||
        (images is List<Object?> && images.isNotEmpty);

    final desc = (aweme['desc'] as String?)?.trim();
    final authorMap = aweme['author'] is Map<String, Object?>
        ? aweme['author']! as Map<String, Object?>
        : null;
    final nickname = (authorMap?['nickname'] as String?)?.trim();

    if (hasImageAlbum) {
      String? firstImg;
      if (images is List<Object?> && images.isNotEmpty) {
        final first = images.first;
        if (first is Map<String, Object?>) {
          final urls = first['url_list'];
          if (urls is List<Object?> && urls.isNotEmpty && urls.last is String) {
            firstImg = _normalizeHttpsUrl(urls.last! as String);
          }
        }
      }
      return ResolvedVideoMedia(
        sourceUrl: sourceUrl,
        canonicalUrl: 'https://www.douyin.com/note/$awemeId',
        platform: ResolvedVideoPlatform.douyin,
        kind: ResolvedMediaKind.imageNote,
        resolvedAt: _clock(),
        title: (desc != null && desc.isNotEmpty) ? desc : share.fallbackTitle,
        author: nickname ?? share.fallbackAuthor,
        coverUrl: firstImg,
        mediaId: awemeId,
        noteReason: '抖音图文/图集作品，非视频',
      );
    }

    final video = aweme['video'] is Map<String, Object?>
        ? aweme['video']! as Map<String, Object?>
        : const <String, Object?>{};
    final durationMs = (video['duration'] as num?)?.toInt();
    final durationSec = durationMs == null ? null : (durationMs / 1000).round();
    final width = (video['width'] as num?)?.toInt();
    final height = (video['height'] as num?)?.toInt();
    final coverUrl = _normalizeHttpsUrl(
      _firstUrlListEntry(video['origin_cover']) ??
          _firstUrlListEntry(video['cover']),
    );
    final streamCandidates = _collectDouyinStreamCandidates(video);
    final streamUrl = streamCandidates.isNotEmpty
        ? streamCandidates.first
        : null;
    final backupUrls = streamCandidates.length > 1
        ? List<String>.unmodifiable(streamCandidates.sublist(1))
        : const <String>[];
    return ResolvedVideoMedia(
      sourceUrl: sourceUrl,
      canonicalUrl: cleanCanonical,
      platform: ResolvedVideoPlatform.douyin,
      kind: streamUrl != null
          ? ResolvedMediaKind.video
          : ResolvedMediaKind.unavailable,
      resolvedAt: _clock(),
      title: (desc != null && desc.isNotEmpty) ? desc : share.fallbackTitle,
      author: nickname ?? share.fallbackAuthor,
      coverUrl: coverUrl,
      durationSeconds: durationSec,
      width: width,
      height: height,
      streamUrl: streamUrl,
      backupStreamUrls: backupUrls,
      streamHeaders: const <String, String>{'User-Agent': iosSafariUserAgent},
      mediaId: awemeId,
      noteReason: streamUrl == null ? '未提取到可播放视频流' : null,
    );
  }

  Future<Map<String, Object?>?> _resolveDouyinShareSsr({
    required String awemeId,
    required bool isImagePost,
    required ForumCancellation? cancellation,
  }) async {
    final shareUri = Uri.https(
      'www.iesdouyin.com',
      isImagePost ? '/share/note/$awemeId/' : '/share/video/$awemeId/',
    );
    for (final refresh in const <bool>[false, true]) {
      final ttwid = await _ensureDouyinTtwid(
        forceRefresh: refresh,
        cancellation: cancellation,
      );
      try {
        final resp = await _transport.get(
          shareUri,
          headers: <String, String>{
            'User-Agent': iosSafariUserAgent,
            'Accept':
                'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
            'Accept-Language': 'zh-CN,zh;q=0.9',
            if (ttwid != null && ttwid.isNotEmpty) 'Cookie': 'ttwid=$ttwid',
          },
          cancellation: cancellation,
        );
        final routerData = extractRouterDataJson(resp.body);
        final item = _findDouyinRouterItem(routerData, awemeId);
        if (item != null) return item;
        // If transport cannot register ttwid (e.g. GET-only fake), do not loop.
        if (ttwid == null) break;
      } on VideoResolutionCancelledException {
        rethrow;
      } catch (_) {
        if (ttwid == null) break;
      }
    }
    return null;
  }

  static Map<String, Object?>? _findDouyinRouterItem(
    Map<String, Object?>? routerData,
    String awemeId,
  ) {
    if (routerData == null) return null;
    final loaderData = routerData['loaderData'];
    if (loaderData is! Map<String, Object?>) return null;
    for (final value in loaderData.values) {
      if (value is! Map<String, Object?>) continue;
      final videoInfoRes = value['videoInfoRes'];
      if (videoInfoRes is! Map<String, Object?>) continue;
      final itemList = videoInfoRes['item_list'];
      if (itemList is! List<Object?> || itemList.isEmpty) continue;
      for (final rawItem in itemList) {
        if (rawItem is Map<String, Object?> &&
            rawItem['aweme_id']?.toString() == awemeId) {
          return rawItem;
        }
      }
      final first = itemList.first;
      if (first is Map<String, Object?>) return first;
    }
    return null;
  }

  List<String> _collectDouyinStreamCandidates(Map<String, Object?> video) {
    final out = <String>[];
    void addUrl(String? raw) {
      final norm = _normalizeHttpsUrl(raw);
      if (norm != null && norm.isNotEmpty && !out.contains(norm)) {
        out.add(norm);
      }
    }

    // 1. Prefer H.264 highest-bitrate stream when `bit_rate` is provided (feed API).
    final bitRates = video['bit_rate'];
    if (bitRates is List<Object?> && bitRates.isNotEmpty) {
      final parsed = <({int bitrate, bool isH265, String url})>[];
      for (final item in bitRates) {
        if (item is! Map<String, Object?>) continue;
        final url = _firstUrlListEntry(item['play_addr']);
        if (url == null) continue;
        final br = (item['bit_rate'] as num?)?.toInt() ?? 0;
        final isH265 = (item['is_h265'] as num?)?.toInt() == 1;
        parsed.add((
          bitrate: br,
          isH265: isH265,
          url: _dewatermarkDouyin(url, upgradeRatio: true),
        ));
      }
      final h264 = parsed.where((e) => !e.isH265).toList()
        ..sort((a, b) => b.bitrate.compareTo(a.bitrate));
      for (final e in h264) {
        addUrl(e.url);
      }
      final h264Addr = _firstUrlListEntry(video['play_addr_h264']);
      if (h264Addr != null) {
        addUrl(_dewatermarkDouyin(h264Addr, upgradeRatio: true));
      }
      parsed.sort((a, b) => b.bitrate.compareTo(a.bitrate));
      for (final e in parsed) {
        addUrl(e.url);
      }
    }

    // 2. Fallback to `play_addr_h264` / `play_addr` (primary path for iesdouyin SSR):
    // emit clean watermark-free `/play/` URLs (1080p first, then original ratio
    // such as 720p as backup in case source lacks 1080p).
    final directAddr =
        _firstUrlListEntry(video['play_addr_h264']) ??
        _firstUrlListEntry(video['play_addr']);
    if (directAddr != null) {
      addUrl(_dewatermarkDouyin(directAddr, upgradeRatio: true));
      addUrl(_dewatermarkDouyin(directAddr, upgradeRatio: false));
    }
    final playAddr = video['play_addr'];
    if (playAddr is Map<String, Object?>) {
      final uriId = (playAddr['uri'] as String?)?.trim();
      if (uriId != null && uriId.isNotEmpty) {
        addUrl(
          'https://aweme.snssdk.com/aweme/v1/play/?video_id=$uriId&ratio=1080p&line=0',
        );
        addUrl(
          'https://aweme.snssdk.com/aweme/v1/play/?video_id=$uriId&ratio=720p&line=0',
        );
      }
    }
    return out;
  }

  String _dewatermarkDouyin(String url, {bool upgradeRatio = true}) {
    var cleaned = url.replaceFirst('/playwm/', '/play/');
    final parsed = Uri.tryParse(cleaned);
    if (parsed != null && parsed.queryParameters.containsKey('logo_name')) {
      final qp = Map<String, String>.of(parsed.queryParameters)
        ..remove('logo_name');
      cleaned = parsed.replace(queryParameters: qp).toString();
    }
    if (upgradeRatio) {
      cleaned = cleaned.replaceFirst('ratio=720p', 'ratio=1080p');
    }
    return cleaned;
  }

  Future<ResolvedVideoMedia> _resolveXiaohongshu(
    ProjectedVideoShare share, {
    required ForumCancellation? cancellation,
  }) async {
    final sourceUrl = share.cacheKey;
    var landingUri = share.share.uri;

    if (share.share.uri.host == 'xhslink.com' ||
        share.share.uri.host == 'xhslink.cn') {
      final hop = await _resolveRedirectOnce(
        share.share.uri,
        userAgent: mobileUserAgent,
        cancellation: cancellation,
      );
      if (hop != null) {
        landingUri = hop;
      }
    }

    final xhsLiveMatch = RegExp(
      r'^/livestream/([0-9]{8,22})/?$',
    ).firstMatch(landingUri.path);
    if (xhsLiveMatch != null) {
      return _resolveXiaohongshuLive(
        share,
        roomId: xhsLiveMatch.group(1),
        landingUri: landingUri,
        cancellation: cancellation,
      );
    }
    final typeHint = landingUri.queryParameters['type']?.toLowerCase();

    // Build a multi-UA + path fallback ladder:
    // 1. Mobile Chrome on landing URL (standard mobile H5 SSR with __INITIAL_STATE__)
    // 2. iPhone Safari on landing URL (bypasses Android-specific sec walls on some IPs)
    // 3. Direct short-link follow with Safari UA (refreshes fresh xsec_token if first hop was flagged)
    // 4. `/explore/` <-> `/discovery/item/` path mirror with Safari UA
    final candidates = <({Uri uri, String ua})>[
      (uri: landingUri, ua: mobileUserAgent),
      (uri: landingUri, ua: iosSafariUserAgent),
      if (share.share.uri.host == 'xhslink.com' ||
          share.share.uri.host == 'xhslink.cn')
        (uri: share.share.uri, ua: iosSafariUserAgent),
      if (landingUri.path.startsWith('/explore/'))
        (
          uri: landingUri.replace(
            path: landingUri.path.replaceFirst('/explore/', '/discovery/item/'),
          ),
          ua: iosSafariUserAgent,
        ),
      // Desktop Chrome fallback (after mobile attempts fail): avoids mobile
      // app-download shell on `/explore/` links with valid `xsec_token`.
      (uri: landingUri, ua: desktopUserAgent),
    ];
    var lastHtml = '';
    Map<String, Object?>? stateJson;
    Map<String, Object?>? noteData;

    for (final attempt in candidates) {
      if (attempt.ua == desktopUserAgent && !_xhsWarmedUp) {
        _xhsWarmedUp = true;
        try {
          await _transport.get(
            Uri.https('www.xiaohongshu.com', '/explore'),
            headers: const <String, String>{
              'User-Agent': desktopUserAgent,
              'Accept-Language': 'zh-CN,zh;q=0.9',
            },
            cancellation: cancellation,
          );
        } on VideoResolutionCancelledException {
          rethrow;
        } catch (_) {
          // Best-effort anonymous cookie warmup (`acw_tc` / `abRequestId`).
        }
      }
      final resp = await _transport.get(
        attempt.uri,
        headers: <String, String>{
          'User-Agent': attempt.ua,
          'Accept':
              'text/html,application/xhtml+xml,application/xml;q=0.9,'
              'image/avif,image/webp,*/*;q=0.8',
          'Accept-Language': 'zh-CN,zh;q=0.9',
          'Upgrade-Insecure-Requests': '1',
        },
        cancellation: cancellation,
      );
      lastHtml = resp.body;
      final parsedState = extractInitialStateJson(resp.body);
      if (parsedState != null) {
        final parsedNote = _findXhsNoteData(parsedState);
        if (parsedNote != null) {
          stateJson = parsedState;
          noteData = parsedNote;
          break;
        }
      }
      // Even without __INITIAL_STATE__, check if og:video is directly embedded.
      if (_ogVideoRe.hasMatch(resp.body)) {
        break;
      }
    }
    // Fallback to OpenGraph meta tags (og:video / og:image / og:title) when
    // __INITIAL_STATE__ is absent or redirected on login-gated paths.
    if (stateJson == null || noteData == null) {
      final ogVid = _ogVideoRe.firstMatch(lastHtml)?.group(1)?.trim();
      final ogImg = _ogImageRe.firstMatch(lastHtml)?.group(1)?.trim();
      final ogTitle = _ogTitleRe.firstMatch(lastHtml)?.group(1)?.trim();
      final ogType = _ogTypeRe.firstMatch(lastHtml)?.group(1)?.toLowerCase();
      if (ogVid != null && ogVid.startsWith('http')) {
        final normalizedStream = ogVid.startsWith('http://')
            ? ogVid.replaceFirst('http://', 'https://')
            : ogVid;
        final normalizedCover = ogImg != null && ogImg.startsWith('http://')
            ? ogImg.replaceFirst('http://', 'https://')
            : ogImg;
        return ResolvedVideoMedia(
          sourceUrl: sourceUrl,
          canonicalUrl: _cleanXhsCanonical(landingUri),
          platform: ResolvedVideoPlatform.xiaohongshu,
          kind: ResolvedMediaKind.video,
          resolvedAt: _clock(),
          title: (ogTitle != null && ogTitle.isNotEmpty)
              ? ogTitle.replaceFirst(RegExp(r'\s*[-－—]\s*小红书$'), '').trim()
              : (share.fallbackTitle ?? '小红书视频'),
          coverUrl: normalizedCover,
          streamUrl: normalizedStream,
          streamHeaders: const <String, String>{
            'User-Agent': mobileUserAgent,
            'Referer': 'https://www.xiaohongshu.com/',
          },
        );
      }
      final isNormal =
          typeHint == 'normal' ||
          (ogType != null && !ogType.contains('video') && ogImg != null);
      return ResolvedVideoMedia(
        sourceUrl: sourceUrl,
        canonicalUrl: _cleanXhsCanonical(landingUri),
        platform: ResolvedVideoPlatform.xiaohongshu,
        kind: isNormal
            ? ResolvedMediaKind.imageNote
            : ResolvedMediaKind.unavailable,
        resolvedAt: _clock(),
        title: (ogTitle != null && ogTitle.isNotEmpty)
            ? ogTitle.replaceFirst(RegExp(r'\s*[-－—]\s*小红书$'), '').trim()
            : (share.fallbackTitle ?? '小红书笔记'),
        coverUrl: ogImg != null && ogImg.startsWith('http://')
            ? ogImg.replaceFirst('http://', 'https://')
            : ogImg,
        noteReason: isNormal ? '小红书图文笔记，非视频' : '页面触发登录校验，可重试或点击原站打开',
      );
    }
    final noteType = (noteData['type'] as String?)?.toLowerCase() ?? typeHint;
    final title = (noteData['title'] as String?)?.trim();
    final desc = (noteData['desc'] as String?)?.trim();
    final displayTitle = (title != null && title.isNotEmpty)
        ? title
        : (desc != null && desc.isNotEmpty)
        ? desc.split('\n').first.trim()
        : share.fallbackTitle;
    final user = noteData['user'] is Map<String, Object?>
        ? noteData['user']! as Map<String, Object?>
        : null;
    final author =
        (user?['nickName'] as String?)?.trim() ??
        (user?['nickname'] as String?)?.trim();
    final noteId = noteData['noteId'] as String?;

    String? coverUrl;
    int? width;
    int? height;
    final imageList = noteData['imageList'];
    if (imageList is List<Object?> && imageList.isNotEmpty) {
      final first = imageList.first;
      if (first is Map<String, Object?>) {
        final rawCover =
            (first['url'] as String?) ??
            (first['urlDefault'] as String?) ??
            (first['urlPre'] as String?);
        coverUrl = _normalizeHttpsUrl(rawCover);
        width = (first['width'] as num?)?.toInt();
        height = (first['height'] as num?)?.toInt();
      }
    }

    if (noteType != 'video') {
      return ResolvedVideoMedia(
        sourceUrl: sourceUrl,
        canonicalUrl: _cleanXhsCanonical(landingUri, noteId: noteId),
        platform: ResolvedVideoPlatform.xiaohongshu,
        kind: ResolvedMediaKind.imageNote,
        resolvedAt: _clock(),
        title: displayTitle ?? '小红书图文笔记',
        author: author,
        coverUrl: coverUrl,
        width: width,
        height: height,
        mediaId: noteId,
        noteReason: '小红书图文笔记，非视频',
      );
    }

    final video = noteData['video'] is Map<String, Object?>
        ? noteData['video']! as Map<String, Object?>
        : null;
    final capa = video?['capa'] is Map<String, Object?>
        ? video!['capa']! as Map<String, Object?>
        : null;
    final duration = (capa?['duration'] as num?)?.toInt();
    final media = video?['media'] is Map<String, Object?>
        ? video!['media']! as Map<String, Object?>
        : null;
    final stream = media?['stream'] is Map<String, Object?>
        ? media!['stream']! as Map<String, Object?>
        : null;

    final candidatesUrls = <String>[];
    void addStreamUrl(String? raw) {
      if (raw == null || raw.isEmpty) return;
      final https = raw.startsWith('http://')
          ? raw.replaceFirst('http://', 'https://')
          : raw;
      if (!candidatesUrls.contains(https)) {
        candidatesUrls.add(https);
      }
    }

    for (final codec in const <String>['h264', 'h265']) {
      final list = stream?[codec];
      if (list is List<Object?> && list.isNotEmpty) {
        for (final item in list) {
          if (item is! Map<String, Object?>) continue;
          final master = item['masterUrl'] as String?;
          if (master != null && master.isNotEmpty) {
            addStreamUrl(master);
            width ??= (item['width'] as num?)?.toInt();
            height ??= (item['height'] as num?)?.toInt();
          }
          final backups = item['backupUrls'];
          if (backups is List<Object?>) {
            for (final b in backups) {
              if (b is String && b.isNotEmpty) {
                addStreamUrl(b);
              }
            }
          }
        }
      }
    }

    // Also fallback to consumer.originVideoKey direct CDN URL if stream list is empty.
    if (candidatesUrls.isEmpty) {
      final consumer = video?['consumer'] is Map<String, Object?>
          ? video!['consumer']! as Map<String, Object?>
          : null;
      final originKey = consumer?['originVideoKey'] as String?;
      if (originKey != null && originKey.isNotEmpty) {
        addStreamUrl('https://sns-video-bd.xhscdn.com/$originKey');
      }
    }

    final streamUrl = candidatesUrls.isNotEmpty ? candidatesUrls.first : null;
    final backupUrls = candidatesUrls.length > 1
        ? List<String>.unmodifiable(candidatesUrls.sublist(1))
        : const <String>[];

    return ResolvedVideoMedia(
      sourceUrl: sourceUrl,
      canonicalUrl: _cleanXhsCanonical(landingUri, noteId: noteId),
      platform: ResolvedVideoPlatform.xiaohongshu,
      kind: streamUrl != null
          ? ResolvedMediaKind.video
          : ResolvedMediaKind.unavailable,
      resolvedAt: _clock(),
      title: displayTitle ?? '小红书视频',
      author: author,
      coverUrl: coverUrl,
      durationSeconds: duration,
      width: width,
      height: height,
      streamUrl: streamUrl,
      backupStreamUrls: backupUrls,
      streamHeaders: const <String, String>{
        'User-Agent': mobileUserAgent,
        'Referer': 'https://www.xiaohongshu.com/',
      },
      mediaId: noteId,
      noteReason: streamUrl == null ? '未提取到可播放视频流' : null,
    );
  }

  /// Generic brace-depth extractor for SSR global JSON assignments embedded in
  /// `<script>` tags (e.g. `window.__INITIAL_STATE__`, `window._ROUTER_DATA`).
  /// Replaces JS `undefined` literals with JSON `null` without truncating on
  /// nested objects or `</script>` inside strings.
  static Map<String, Object?>? extractAssignedJsonObject(
    String html,
    String marker,
  ) {
    final markerIdx = html.indexOf(marker);
    if (markerIdx < 0) return null;
    final braceStart = html.indexOf('{', markerIdx + marker.length);
    if (braceStart < 0) return null;

    var depth = 0;
    var inString = false;
    var escaped = false;
    var end = -1;
    for (var i = braceStart; i < html.length; i++) {
      final ch = html.codeUnitAt(i);
      if (inString) {
        if (escaped) {
          escaped = false;
        } else if (ch == 0x5C /* \ */ ) {
          escaped = true;
        } else if (ch == 0x22 /* " */ ) {
          inString = false;
        }
        continue;
      }
      if (ch == 0x22 /* " */ ) {
        inString = true;
      } else if (ch == 0x7B /* { */ ) {
        depth++;
      } else if (ch == 0x7D /* } */ ) {
        depth--;
        if (depth == 0) {
          end = i + 1;
          break;
        }
      }
    }
    if (end < 0) return null;

    final rawJson = html
        .substring(braceStart, end)
        .replaceAllMapped(RegExp(r':\s*undefined(?=[,}\]])'), (_) => ':null')
        .replaceAllMapped(
          RegExp(r'([\[,])\s*undefined(?=[,\]])'),
          (m) => '${m[1]}null',
        );
    return _tryDecodeJsonMap(rawJson);
  }

  /// Extracts `window.__INITIAL_STATE__ = {...}` (Bilibili & Xiaohongshu SSR).
  static Map<String, Object?>? extractInitialStateJson(String html) =>
      extractAssignedJsonObject(html, 'window.__INITIAL_STATE__');

  /// Extracts `window._ROUTER_DATA = {...}` (Douyin `iesdouyin.com` share SSR).
  static Map<String, Object?>? extractRouterDataJson(String html) =>
      extractAssignedJsonObject(html, 'window._ROUTER_DATA');
  static Map<String, Object?>? _findXhsNoteData(Map<String, Object?> state) {
    final outer = state['noteData'];
    if (outer is Map<String, Object?>) {
      final data = outer['data'];
      if (data is Map<String, Object?> &&
          data['noteData'] is Map<String, Object?>) {
        return data['noteData']! as Map<String, Object?>;
      }
      if (outer['noteId'] != null) return outer;
    }
    final note = state['note'];
    if (note is Map<String, Object?>) {
      final detailMap = note['noteDetailMap'];
      if (detailMap is Map<String, Object?> && detailMap.isNotEmpty) {
        final first = detailMap.values.first;
        if (first is Map<String, Object?> &&
            first['note'] is Map<String, Object?>) {
          return first['note']! as Map<String, Object?>;
        }
      }
    }
    return null;
  }

  String _cleanXhsCanonical(Uri uri, {String? noteId}) {
    if (noteId != null && noteId.isNotEmpty) {
      return 'https://www.xiaohongshu.com/discovery/item/$noteId';
    }
    return uri.replace(query: '').toString().replaceFirst(RegExp(r'\?$'), '');
  }

  Future<Uri?> _resolveRedirectOnce(
    Uri uri, {
    required String userAgent,
    required ForumCancellation? cancellation,
  }) async {
    final resp = await _transport.get(
      uri,
      headers: <String, String>{
        'User-Agent': userAgent,
        'Accept-Language': 'zh-CN,zh;q=0.9',
      },
      followRedirects: false,
      cancellation: cancellation,
    );
    final loc = resp.location;
    if (loc != null && loc.isNotEmpty) {
      return uri.resolve(loc);
    }
    return Uri.tryParse(resp.finalUrl);
  }

  static String? _firstUrlListEntry(Object? holder) {
    if (holder is! Map<String, Object?>) return null;
    final list = holder['url_list'];
    if (list is! List<Object?> || list.isEmpty) return null;
    for (final entry in list) {
      if (entry is String && entry.startsWith('http')) {
        return entry;
      }
    }
    return null;
  }

  static Map<String, Object?>? _tryDecodeJsonMap(String body) {
    if (body.isEmpty) return null;
    try {
      final decoded = jsonDecode(body);
      return decoded is Map<String, Object?> ? decoded : null;
    } catch (_) {
      return null;
    }
  }

  Future<ResolvedVideoMedia> _resolveBilibiliLive(
    ProjectedVideoShare share, {
    required String? roomId,
    required bool resolveStream,
    required ForumCancellation? cancellation,
  }) async {
    final sourceUrl = share.cacheKey;
    if (roomId == null || roomId.isEmpty) {
      return ResolvedVideoMedia(
        sourceUrl: sourceUrl,
        canonicalUrl: share.share.uri.toString(),
        platform: ResolvedVideoPlatform.bilibili,
        kind: ResolvedMediaKind.unavailable,
        resolvedAt: _clock(),
        title: share.fallbackTitle ?? 'B 站直播间',
        noteReason: '未能解析 B 站直播房间号',
      );
    }

    final canonical = 'https://live.bilibili.com/$roomId';
    final infoUri = Uri.https(
      'api.live.bilibili.com',
      '/room/v1/Room/get_info',
      <String, String>{'room_id': roomId},
    );
    final infoResp = await _transport.get(
      infoUri,
      headers: const <String, String>{
        'User-Agent': desktopUserAgent,
        'Referer': 'https://live.bilibili.com/',
      },
      cancellation: cancellation,
    );
    final infoJson = _tryDecodeJsonMap(infoResp.body);
    final data = infoJson?['data'];
    if (infoJson == null ||
        infoJson['code'] != 0 ||
        data is! Map<String, Object?>) {
      return ResolvedVideoMedia(
        sourceUrl: sourceUrl,
        canonicalUrl: canonical,
        platform: ResolvedVideoPlatform.bilibili,
        kind: ResolvedMediaKind.unavailable,
        resolvedAt: _clock(),
        title: share.fallbackTitle ?? 'B 站直播间 $roomId',
        mediaId: roomId,
        noteReason: '暂无法获取 B 站直播间状态',
      );
    }

    final realRoomId = (data['room_id']?.toString() ?? roomId).trim();
    final liveStatus = (data['live_status'] as num?)?.toInt() ?? 0;
    final uid = (data['uid'] as num?)?.toInt();
    final title = (data['title'] as String?)?.trim();
    final rawCover =
        (data['user_cover'] as String?) ?? (data['keyframe'] as String?);
    final coverUrl = _normalizeHttpsUrl(rawCover);
    final viewers = (data['online'] as num?)?.toInt();
    final isLive = liveStatus == 1;
    final cleanCanonical = 'https://live.bilibili.com/$realRoomId';

    String? author = share.fallbackAuthor;
    if (uid != null && uid > 0) {
      try {
        final masterResp = await _transport.get(
          Uri.https('api.live.bilibili.com', '/live_user/v1/Master/info', {
            'uid': '$uid',
          }),
          headers: const <String, String>{
            'User-Agent': desktopUserAgent,
            'Referer': 'https://live.bilibili.com/',
          },
          cancellation: cancellation,
        );
        final masterJson = _tryDecodeJsonMap(masterResp.body);
        final masterData = masterJson?['data'];
        final masterInfo = masterData is Map<String, Object?>
            ? masterData['info']
            : null;
        final uname = masterInfo is Map<String, Object?>
            ? (masterInfo['uname'] as String?)?.trim()
            : null;
        if (uname != null && uname.isNotEmpty) {
          author = uname;
        }
      } on VideoResolutionCancelledException {
        rethrow;
      } catch (_) {
        // Author lookup is best-effort; never block room playback.
      }
    }

    if (!isLive) {
      return ResolvedVideoMedia(
        sourceUrl: sourceUrl,
        canonicalUrl: cleanCanonical,
        platform: ResolvedVideoPlatform.bilibili,
        kind: ResolvedMediaKind.liveOffline,
        resolvedAt: _clock(),
        title: (title != null && title.isNotEmpty)
            ? title
            : (share.fallbackTitle ?? 'B 站直播间 $realRoomId'),
        author: author,
        coverUrl: coverUrl,
        mediaId: realRoomId,
        noteReason: liveStatus == 2 ? '直播间轮播中，非实时直播' : '主播暂未开播',
      );
    }

    final streamCandidates = <String>[];
    if (resolveStream) {
      final playUri = Uri.https(
        'api.live.bilibili.com',
        '/xlive/web-room/v2/index/getRoomPlayInfo',
        <String, String>{
          'room_id': realRoomId,
          'protocol': '0,1',
          'format': '0,1,2',
          'codec': '0,1',
          'qn': '10000',
          'platform': 'web',
        },
      );
      final playResp = await _transport.get(
        playUri,
        headers: <String, String>{
          'User-Agent': desktopUserAgent,
          'Referer': cleanCanonical,
        },
        cancellation: cancellation,
      );
      final playJson = _tryDecodeJsonMap(playResp.body);
      final playData = playJson?['data'];
      if (playData is Map<String, Object?>) {
        final playurlInfo = playData['playurl_info'];
        final playurl = playurlInfo is Map<String, Object?>
            ? playurlInfo['playurl']
            : null;
        final streams = playurl is Map<String, Object?>
            ? playurl['stream']
            : null;
        if (streams is List<Object?>) {
          // Collect HLS/FLV streams prioritizing H.264 (avc) then HEVC.
          final hlsAvc = <String>[];
          final flvAvc = <String>[];
          final other = <String>[];
          for (final s in streams) {
            if (s is! Map<String, Object?>) continue;
            final proto = s['protocol_name'] as String? ?? '';
            final formats = s['format'];
            if (formats is! List<Object?>) continue;
            for (final f in formats) {
              if (f is! Map<String, Object?>) continue;
              final codecs = f['codec'];
              if (codecs is! List<Object?>) continue;
              for (final c in codecs) {
                if (c is! Map<String, Object?>) continue;
                final codecName = c['codec_name'] as String? ?? '';
                final baseUrl = c['base_url'] as String? ?? '';
                final urlInfos = c['url_info'];
                if (baseUrl.isEmpty || urlInfos is! List<Object?>) continue;
                for (final info in urlInfos) {
                  if (info is! Map<String, Object?>) continue;
                  final rawHost = info['host'] as String? ?? '';
                  final extra = info['extra'] as String? ?? '';
                  if (rawHost.isEmpty) continue;
                  final host = _normalizeHttpsUrl(rawHost) ?? rawHost;
                  final full = '$host$baseUrl$extra';
                  if (proto == 'http_hls' && codecName == 'avc') {
                    if (!hlsAvc.contains(full)) hlsAvc.add(full);
                  } else if (proto == 'http_stream' && codecName == 'avc') {
                    if (!flvAvc.contains(full)) flvAvc.add(full);
                  } else {
                    if (!other.contains(full)) other.add(full);
                  }
                }
              }
            }
          }
          streamCandidates
            ..addAll(hlsAvc)
            ..addAll(flvAvc)
            ..addAll(other);
        }
      }
    }

    return ResolvedVideoMedia(
      sourceUrl: sourceUrl,
      canonicalUrl: cleanCanonical,
      platform: ResolvedVideoPlatform.bilibili,
      kind: ResolvedMediaKind.liveStream,
      resolvedAt: _clock(),
      title: (title != null && title.isNotEmpty)
          ? title
          : (share.fallbackTitle ?? 'B 站直播间 $realRoomId'),
      author: author,
      coverUrl: coverUrl,
      liveViewerCount: viewers,
      width: 16,
      height: 9,
      streamUrl: streamCandidates.isNotEmpty ? streamCandidates.first : null,
      backupStreamUrls: streamCandidates.length > 1
          ? List<String>.unmodifiable(streamCandidates.sublist(1))
          : const <String>[],
      streamHeaders: <String, String>{
        'User-Agent': desktopUserAgent,
        'Referer': cleanCanonical,
      },
      mediaId: realRoomId,
    );
  }

  Future<ResolvedVideoMedia> _resolveDouyinLive(
    ProjectedVideoShare share, {
    required Uri landingUri,
    required String? roomId,
    required ForumCancellation? cancellation,
  }) async {
    final sourceUrl = share.cacheKey;
    final secUserId = landingUri.queryParameters['sec_user_id'] ?? '';
    final fallbackCanonical = roomId != null && roomId.isNotEmpty
        ? 'https://live.douyin.com/$roomId'
        : landingUri.toString();

    if (roomId == null || roomId.isEmpty) {
      return ResolvedVideoMedia(
        sourceUrl: sourceUrl,
        canonicalUrl: fallbackCanonical,
        platform: ResolvedVideoPlatform.douyin,
        kind: ResolvedMediaKind.unavailable,
        resolvedAt: _clock(),
        title: share.fallbackTitle ?? '抖音直播',
        author: share.fallbackAuthor,
        noteReason: '未能解析抖音直播间 ID',
      );
    }

    // Distinguish web_rid URLs (`live.douyin.com/<web_rid>`, typically 6–12
    // digits) from reflow room_id URLs (`webcast.amemv.com/.../reflow/<room_id>`,
    // 19 digits): the reflow API requires a real room_id, whereas web_rid needs
    // the web enter API (which may require ttwid cookie).
    final isWebRidUrl =
        landingUri.host.toLowerCase() == 'live.douyin.com' &&
        roomId.length < 15;
    Map<String, Object?>? room;
    if (isWebRidUrl) {
      final enterUri = Uri.https(
        'live.douyin.com',
        '/webcast/room/web/enter/',
        <String, String>{
          'aid': '6383',
          'app_name': 'douyin_web',
          'live_id': '1',
          'device_platform': 'web',
          'enter_from': 'web_live',
          'web_rid': roomId,
        },
      );
      final ttwid = await _ensureDouyinTtwid(cancellation: cancellation);
      final enterResp = await _transport.get(
        enterUri,
        headers: <String, String>{
          'User-Agent': desktopUserAgent,
          'Referer': 'https://live.douyin.com/',
          if (ttwid != null && ttwid.isNotEmpty) 'Cookie': 'ttwid=$ttwid',
        },
        cancellation: cancellation,
      );
      final enterJson = _tryDecodeJsonMap(enterResp.body);
      final enterData = enterJson?['data'];
      final roomList = enterData is Map<String, Object?>
          ? enterData['data']
          : null;
      if (roomList is List<Object?> &&
          roomList.isNotEmpty &&
          roomList.first is Map<String, Object?>) {
        room = roomList.first! as Map<String, Object?>;
      }
    } else {
      // Mobile reflow room info endpoint works without login cookies when given
      // room_id (and optional sec_user_id from short-link redirect).
      final reflowUri = Uri.https(
        'webcast.amemv.com',
        '/webcast/room/reflow/info/',
        <String, String>{
          'type_id': '0',
          'live_id': '1',
          'room_id': roomId,
          if (secUserId.isNotEmpty) 'sec_user_id': secUserId,
          'version_code': '99.99.99',
          'app_id': '1128',
        },
      );
      final resp = await _transport.get(
        reflowUri,
        headers: const <String, String>{
          'User-Agent': mobileUserAgent,
          'Accept-Language': 'zh-CN,zh;q=0.9',
        },
        cancellation: cancellation,
      );
      final jsonMap = _tryDecodeJsonMap(resp.body);
      final data = jsonMap?['data'];
      if (data is Map<String, Object?> &&
          data['room'] is Map<String, Object?>) {
        room = data['room']! as Map<String, Object?>;
      }
    }
    if (room == null) {
      return ResolvedVideoMedia(
        sourceUrl: sourceUrl,
        canonicalUrl: fallbackCanonical,
        platform: ResolvedVideoPlatform.douyin,
        kind: isWebRidUrl
            ? ResolvedMediaKind.unavailable
            : ResolvedMediaKind.liveOffline,
        resolvedAt: _clock(),
        title: share.fallbackTitle ?? '抖音直播间',
        author: share.fallbackAuthor,
        mediaId: roomId,
        noteReason: isWebRidUrl ? '抖音网页直链需原站验证，请点击原站打开' : '直播已结束或房间暂不可访问',
      );
    }
    final status = (room['status'] as num?)?.toInt() ?? 0;
    final title = (room['title'] as String?)?.trim();
    final owner = room['owner'] is Map<String, Object?>
        ? room['owner']! as Map<String, Object?>
        : null;
    final nickname = (owner?['nickname'] as String?)?.trim();
    final webRid = owner?['web_rid']?.toString().trim();
    final canonical = (webRid != null && webRid.isNotEmpty)
        ? 'https://live.douyin.com/$webRid'
        : fallbackCanonical;
    final coverUrl = _normalizeHttpsUrl(
      _firstUrlListEntry(room['cover']) ??
          _firstUrlListEntry(owner?['avatar_large']),
    );
    final viewers = (room['user_count'] as num?)?.toInt();
    final isLive = status == 2;

    final resolvedTitle = (title != null && title.isNotEmpty)
        ? title
        : (nickname != null && nickname.isNotEmpty)
        ? '$nickname 的直播间'
        : (share.fallbackTitle ?? '抖音直播间');

    if (!isLive) {
      return ResolvedVideoMedia(
        sourceUrl: sourceUrl,
        canonicalUrl: canonical,
        platform: ResolvedVideoPlatform.douyin,
        kind: ResolvedMediaKind.liveOffline,
        resolvedAt: _clock(),
        title: resolvedTitle,
        author: nickname ?? share.fallbackAuthor,
        coverUrl: coverUrl,
        mediaId: webRid ?? roomId,
        noteReason: '主播已下播',
      );
    }

    final streamMap = room['stream_url'] is Map<String, Object?>
        ? room['stream_url']! as Map<String, Object?>
        : const <String, Object?>{};
    final candidates = <String>[];
    void addLiveUrl(Object? raw) {
      if (raw is! String || raw.isEmpty) return;
      final normalized = raw.startsWith('http://')
          ? raw.replaceFirst('http://', 'https://')
          : raw;
      if (!candidates.contains(normalized)) {
        candidates.add(normalized);
      }
    }

    // Prefer HLS (FULL_HD1 > HD1 > SD1 > default hls_pull_url) then FLV backups.
    final hlsMap = streamMap['hls_pull_url_map'];
    if (hlsMap is Map<String, Object?>) {
      for (final q in const <String>['FULL_HD1', 'HD1', 'SD1', 'SD2']) {
        addLiveUrl(hlsMap[q]);
      }
      for (final v in hlsMap.values) {
        addLiveUrl(v);
      }
    }
    addLiveUrl(streamMap['hls_pull_url']);
    final flvMap = streamMap['flv_pull_url'];
    if (flvMap is Map<String, Object?>) {
      for (final q in const <String>['FULL_HD1', 'HD1', 'SD1', 'SD2']) {
        addLiveUrl(flvMap[q]);
      }
      for (final v in flvMap.values) {
        addLiveUrl(v);
      }
    }
    addLiveUrl(streamMap['rtmp_pull_url']);

    // Detect portrait vs landscape from stream resolution when reported;
    // default to 9:16 portrait for mobile Douyin live streams.
    var width = 9;
    var height = 16;
    final extra = streamMap['live_core_sdk_data'];
    if (extra is Map<String, Object?>) {
      final pullData = extra['pull_data'];
      if (pullData is Map<String, Object?>) {
        final opts = pullData['options'];
        if (opts is Map<String, Object?>) {
          final defQ = opts['default_quality'];
          if (defQ is Map<String, Object?>) {
            final res = defQ['resolution'] as String?;
            if (res != null && res.contains('x')) {
              final parts = res.split('x');
              final w = int.tryParse(parts[0]);
              final h = int.tryParse(parts[1]);
              if (w != null && h != null && w > 0 && h > 0) {
                width = w;
                height = h;
              }
            }
          }
        }
      }
    }

    return ResolvedVideoMedia(
      sourceUrl: sourceUrl,
      canonicalUrl: canonical,
      platform: ResolvedVideoPlatform.douyin,
      kind: candidates.isNotEmpty
          ? ResolvedMediaKind.liveStream
          : ResolvedMediaKind.liveOffline,
      resolvedAt: _clock(),
      title: resolvedTitle,
      author: nickname ?? share.fallbackAuthor,
      coverUrl: coverUrl,
      liveViewerCount: viewers,
      width: width,
      height: height,
      streamUrl: candidates.isNotEmpty ? candidates.first : null,
      backupStreamUrls: candidates.length > 1
          ? List<String>.unmodifiable(candidates.sublist(1))
          : const <String>[],
      streamHeaders: const <String, String>{'User-Agent': mobileUserAgent},
      mediaId: webRid ?? roomId,
      noteReason: candidates.isEmpty ? '暂未获取到直播拉流地址' : null,
    );
  }

  Future<ResolvedVideoMedia> _resolveXiaohongshuLive(
    ProjectedVideoShare share, {
    required String? roomId,
    required Uri landingUri,
    required ForumCancellation? cancellation,
  }) async {
    final sourceUrl = share.cacheKey;
    final requestedRoomId = roomId?.trim();
    final canonical = requestedRoomId != null && requestedRoomId.isNotEmpty
        ? 'https://www.xiaohongshu.com/livestream/$requestedRoomId'
        : _cleanXhsCanonical(landingUri);

    if (requestedRoomId == null || requestedRoomId.isEmpty) {
      return ResolvedVideoMedia(
        sourceUrl: sourceUrl,
        canonicalUrl: canonical,
        platform: ResolvedVideoPlatform.xiaohongshu,
        kind: ResolvedMediaKind.unavailable,
        resolvedAt: _clock(),
        title: share.fallbackTitle ?? '小红书直播间',
        noteReason: '未能解析小红书直播房间号',
      );
    }

    var targetUri = Uri.parse(canonical);
    var resp = await _transport.get(
      targetUri,
      headers: const <String, String>{
        'User-Agent': mobileUserAgent,
        'Accept':
            'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
        'Accept-Language': 'zh-CN,zh;q=0.9',
        'Referer': 'https://www.xiaohongshu.com/',
      },
      followRedirects: false,
      cancellation: cancellation,
    );
    // Follow same-room redirect hops (e.g. canonical trailing slash or query)
    // while refusing redirects to another room ID or login wall.
    for (var hop = 0; hop < 2; hop++) {
      if (resp.statusCode < 300 ||
          resp.statusCode >= 400 ||
          resp.location == null ||
          resp.location!.isEmpty) {
        break;
      }
      final nextUri = targetUri.resolve(resp.location!);
      final nextHost = nextUri.host.toLowerCase();
      final sameRoom =
          (nextHost == 'www.xiaohongshu.com' ||
              nextHost == 'xiaohongshu.com') &&
          nextUri.path.contains('/livestream/$requestedRoomId');
      if (!sameRoom) break;
      targetUri = nextUri;
      resp = await _transport.get(
        targetUri,
        headers: const <String, String>{
          'User-Agent': mobileUserAgent,
          'Accept':
              'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
          'Accept-Language': 'zh-CN,zh;q=0.9',
          'Referer': 'https://www.xiaohongshu.com/',
        },
        followRedirects: false,
        cancellation: cancellation,
      );
    }
    final state = extractInitialStateJson(resp.body);
    final liveStreamState = state?['liveStream'] is Map<String, Object?>
        ? state!['liveStream']! as Map<String, Object?>
        : null;
    final roomData = state?['roomData'] ?? liveStreamState?['roomData'];
    final roomInfo = roomData is Map<String, Object?>
        ? roomData['roomInfo']
        : null;
    if (roomData is! Map<String, Object?> ||
        roomInfo is! Map<String, Object?>) {
      return ResolvedVideoMedia(
        sourceUrl: sourceUrl,
        canonicalUrl: canonical,
        platform: ResolvedVideoPlatform.xiaohongshu,
        kind: ResolvedMediaKind.unavailable,
        resolvedAt: _clock(),
        title: share.fallbackTitle ?? '小红书直播间',
        mediaId: requestedRoomId,
        noteReason: '页面暂不可访问或需原站查看',
      );
    }

    final responseRoomId = (roomInfo['roomId'] ?? roomInfo['room_id'])
        ?.toString()
        .trim();
    final status = (roomInfo['status'] as num?)?.toInt();
    final liveStatus = (roomData['liveStatus'] as String?)?.toLowerCase();
    final title =
        (roomInfo['roomTitle'] as String?)?.trim() ??
        (roomInfo['title'] as String?)?.trim();
    final hostInfo = roomData['hostInfo'] is Map<String, Object?>
        ? roomData['hostInfo']! as Map<String, Object?>
        : (roomInfo['hostInfo'] is Map<String, Object?>
              ? roomInfo['hostInfo']! as Map<String, Object?>
              : null);
    final author =
        (hostInfo?['nickname'] as String?)?.trim() ??
        (hostInfo?['nickName'] as String?)?.trim() ??
        share.fallbackAuthor;
    final rawCover =
        (roomInfo['roomCover'] as String?) ??
        (roomInfo['cover'] as String?) ??
        (hostInfo?['avatar'] as String?);
    final coverUrl = _normalizeHttpsUrl(rawCover);
    final liveViewerCount =
        (roomInfo['onlineCount'] as num?)?.toInt() ??
        (roomInfo['viewerCount'] as num?)?.toInt();
    // Strict anti-pollution contract (PureLive 2026-09 audit):
    // Offline pages omit roomId and attach `nextRoomInfo.pullConfig` from
    // another streamer. NEVER read `nextRoomInfo` or `replayInfo`, and require
    // exact `responseRoomId == requestedRoomId`, `status == 2`, `liveStatus == 'success'`.
    final isOffline =
        status == 3 ||
        liveStatus == 'end' ||
        responseRoomId == null ||
        responseRoomId.isEmpty;
    if (isOffline) {
      return ResolvedVideoMedia(
        sourceUrl: sourceUrl,
        canonicalUrl: canonical,
        platform: ResolvedVideoPlatform.xiaohongshu,
        kind: ResolvedMediaKind.liveOffline,
        resolvedAt: _clock(),
        title: (title != null && title.isNotEmpty)
            ? title
            : (share.fallbackTitle ?? '小红书直播间'),
        author: author,
        coverUrl: coverUrl,
        mediaId: requestedRoomId,
        noteReason: '直播已结束',
      );
    }

    if (responseRoomId != requestedRoomId ||
        status != 2 ||
        (liveStatus != null && liveStatus != 'success')) {
      return ResolvedVideoMedia(
        sourceUrl: sourceUrl,
        canonicalUrl: canonical,
        platform: ResolvedVideoPlatform.xiaohongshu,
        kind: ResolvedMediaKind.unavailable,
        resolvedAt: _clock(),
        title: (title != null && title.isNotEmpty)
            ? title
            : (share.fallbackTitle ?? '小红书直播间'),
        author: author,
        coverUrl: coverUrl,
        mediaId: requestedRoomId,
        noteReason: '直播间状态异常，请点击原站查看',
      );
    }

    // Restrict stream extraction to public free rooms (`monetizeType == 0` and
    // no non-zero joinLimitTypes).
    final monetizeType = (roomInfo['monetizeType'] as num?)?.toInt() ?? 0;
    final joinLimits = roomInfo['joinLimitTypes'];
    final hasJoinRestriction =
        joinLimits is List<Object?> &&
        joinLimits.any((e) => e is num && e.toInt() != 0);
    if (monetizeType != 0 || hasJoinRestriction) {
      return ResolvedVideoMedia(
        sourceUrl: sourceUrl,
        canonicalUrl: canonical,
        platform: ResolvedVideoPlatform.xiaohongshu,
        kind: ResolvedMediaKind.unavailable,
        resolvedAt: _clock(),
        title: (title != null && title.isNotEmpty)
            ? title
            : (share.fallbackTitle ?? '小红书直播间'),
        author: author,
        coverUrl: coverUrl,
        mediaId: requestedRoomId,
        noteReason: '该直播间存在付费或观看门槛，请前往原站观看',
      );
    }

    // Extract HLS/FLV URLs strictly scoped to `/live/{requestedRoomId}.(m3u8|flv)`
    // on xhscdn hosts from `roomInfo.pullConfig` (never nextRoomInfo).
    final pullConfig = roomInfo['pullConfig'];
    final hlsUrls = <String>[];
    final flvUrls = <String>[];
    void collectPullUrls(Object? node) {
      if (node is String) {
        final trimmed = node.trim();
        if (trimmed.startsWith('{') && trimmed.endsWith('}')) {
          final nested = _tryDecodeJsonMap(trimmed);
          if (nested != null) collectPullUrls(nested);
          return;
        }
        final uri = Uri.tryParse(trimmed);
        if (uri == null ||
            (!uri.isScheme('http') && !uri.isScheme('https')) ||
            uri.userInfo.isNotEmpty) {
          return;
        }
        final host = uri.host.toLowerCase();
        if (!host.endsWith('.xhscdn.com')) return;
        final path = uri.path;
        final expectedM3u8 = '/live/$requestedRoomId.m3u8';
        final expectedFlv = '/live/$requestedRoomId.flv';
        if (path == expectedM3u8) {
          final norm = trimmed.startsWith('http://')
              ? trimmed.replaceFirst('http://', 'https://')
              : trimmed;
          if (!hlsUrls.contains(norm)) hlsUrls.add(norm);
        } else if (path == expectedFlv) {
          final norm = trimmed.startsWith('http://')
              ? trimmed.replaceFirst('http://', 'https://')
              : trimmed;
          if (!flvUrls.contains(norm)) flvUrls.add(norm);
        }
        return;
      }
      if (node is List<Object?>) {
        for (final item in node) {
          collectPullUrls(item);
        }
      } else if (node is Map<String, Object?>) {
        for (final value in node.values) {
          collectPullUrls(value);
        }
      }
    }

    collectPullUrls(pullConfig);
    final allStreams = <String>[...hlsUrls, ...flvUrls];

    return ResolvedVideoMedia(
      sourceUrl: sourceUrl,
      canonicalUrl: canonical,
      platform: ResolvedVideoPlatform.xiaohongshu,
      kind: allStreams.isNotEmpty
          ? ResolvedMediaKind.liveStream
          : ResolvedMediaKind.unavailable,
      resolvedAt: _clock(),
      title: (title != null && title.isNotEmpty)
          ? title
          : (share.fallbackTitle ?? '小红书直播间'),
      author: author,
      coverUrl: coverUrl,
      liveViewerCount: liveViewerCount,
      width: 9,
      height: 16,
      streamUrl: allStreams.isNotEmpty ? allStreams.first : null,
      backupStreamUrls: allStreams.length > 1
          ? List<String>.unmodifiable(allStreams.sublist(1))
          : const <String>[],
      streamHeaders: const <String, String>{
        'User-Agent': mobileUserAgent,
        'Referer': 'https://www.xiaohongshu.com/',
      },
      mediaId: requestedRoomId,
      noteReason: allStreams.isEmpty ? '未提取到可播放直播流' : null,
    );
  }

  void _putCache(String key, ResolvedVideoMedia value) {
    _cache.remove(key);
    _cache[key] = value;
    while (_cache.length > _maxCacheEntries) {
      _cache.remove(_cache.keys.first);
    }
    _schedulePersist();
    if (_cacheListeners.isNotEmpty) {
      final snapshot =
          List<void Function(String cacheKey, ResolvedVideoMedia media)>.of(
            _cacheListeners,
          );
      for (final listener in snapshot) {
        listener(key, value);
      }
    }
  }

  Map<String, ResolvedVideoMedia> _persistableSnapshot() =>
      <String, ResolvedVideoMedia>{
        for (final entry in _cache.entries)
          if (entry.value.kind != ResolvedMediaKind.unavailable &&
              !entry.value.isLiveKind)
            entry.key: entry.value,
      };

  void _schedulePersist() {
    final p = _persistence;
    if (p == null) return;
    _persistDebounce?.cancel();
    _persistDebounce = Timer(const Duration(milliseconds: 600), () {
      final snapshot = _persistableSnapshot();
      unawaited(p.saveAll(snapshot).catchError((_) {}));
    });
  }

  void dispose() {
    _persistDebounce?.cancel();
    _persistDebounce = null;
    final p = _persistence;
    if (p != null && _cache.isNotEmpty) {
      unawaited(p.saveAll(_persistableSnapshot()).catchError((_) {}));
    }
    _cache.clear();
    _cacheListeners.clear();
    _visitorTokens.clear();
    _visitorTokenFutures.clear();
    _inFlightMeta.clear();
    _inFlightStream.clear();
    _transport.close();
  }
}

/// Reference-counted shared in-flight resolution so cancelling one caller
/// never aborts another active caller sharing the same request; the underlying
/// transport token is cancelled only once all attached callers have cancelled.
final class _SharedInFlightResolution {
  _SharedInFlightResolution(this._future, this._sharedToken) {
    unawaited(
      _future.then<void>(
        (_) => _completed = true,
        onError: (Object _, StackTrace _) => _completed = true,
      ),
    );
  }

  final Future<ResolvedVideoMedia> _future;
  final VideoCancellationToken _sharedToken;
  int _activeCallers = 0;
  bool _completed = false;

  Future<ResolvedVideoMedia> attach(ForumCancellation? cancellation) {
    if (cancellation?.isCancelled ?? false) {
      return Future<ResolvedVideoMedia>.error(
        const VideoResolutionCancelledException(),
      );
    }
    _activeCallers++;
    final completer = Completer<ResolvedVideoMedia>();
    var detached = false;
    void detach({required bool cancelled}) {
      if (detached) return;
      detached = true;
      _activeCallers--;
      if (cancelled && _activeCallers <= 0 && !_completed) {
        _sharedToken.cancel();
      }
    }

    final remove = cancellation?.addListener(() {
      detach(cancelled: true);
      if (!completer.isCompleted) {
        completer.completeError(const VideoResolutionCancelledException());
      }
    });

    _future.then(
      (value) {
        remove?.call();
        detach(cancelled: false);
        if (!completer.isCompleted) completer.complete(value);
      },
      onError: (Object error, StackTrace st) {
        remove?.call();
        detach(cancelled: false);
        if (!completer.isCompleted) completer.completeError(error, st);
      },
    );
    return completer.future;
  }
}
