import 'package:forum_core/forum_core.dart';

/// Pure deterministic video URL recognizer (zero extra HTTP requests).
abstract final class VideoLinkRecognizer {
  static final RegExp _bvidPattern = RegExp(r'(BV[0-9A-Za-z]{10})');
  static final RegExp _directVideoExt = RegExp(
    r'\.(mp4|webm|m3u8|mov)(\?.*)?$',
    caseSensitive: false,
  );

  /// Recognizes Bilibili, YouTube, Douyin, or direct video links.
  /// Returns null for ordinary web links.
  static EmbedBlock? recognize(String rawUrl, {String? title}) {
    final uri = Uri.tryParse(rawUrl.trim());
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
      return null;
    }
    final host = uri.host.toLowerCase();
    final cleanTitle = _cleanTitle(title, rawUrl);

    // YouTube
    if (host == 'youtu.be' ||
        host.endsWith('.youtube.com') ||
        host == 'youtube.com') {
      final videoId = youtubeId(uri);
      if (videoId != null) {
        return EmbedBlock(
          kind: EmbedKind.video,
          platform: VideoPlatform.youtube,
          url: rawUrl,
          title: cleanTitle ?? 'YouTube 视频 ($videoId)',
          mediaId: videoId,
          thumbnailUrl: 'https://i.ytimg.com/vi/$videoId/hqdefault.jpg',
        );
      }
    }

    // Bilibili
    if (host == 'b23.tv' ||
        host.endsWith('.bilibili.com') ||
        host == 'bilibili.com') {
      final bv = _bvidPattern.firstMatch(rawUrl)?.group(1);
      if (bv != null || host == 'b23.tv' || uri.path.contains('/video/')) {
        return EmbedBlock(
          kind: EmbedKind.video,
          platform: VideoPlatform.bilibili,
          url: rawUrl,
          title:
              cleanTitle ?? (bv != null ? 'Bilibili 视频 · $bv' : 'Bilibili 视频'),
          mediaId: bv,
        );
      }
    }

    // Douyin
    if (host == 'v.douyin.com' ||
        host.endsWith('.douyin.com') ||
        host == 'douyin.com') {
      final segs = uri.pathSegments.where((s) => s.isNotEmpty).toList();
      final mediaId = segs.isNotEmpty ? segs.last : null;
      return EmbedBlock(
        kind: EmbedKind.video,
        platform: VideoPlatform.douyin,
        url: rawUrl,
        title: cleanTitle ?? '抖音短视频',
        mediaId: mediaId,
      );
    }

    // Direct video URL
    if (_directVideoExt.hasMatch(uri.path)) {
      final filename = uri.pathSegments.isNotEmpty
          ? uri.pathSegments.last
          : null;
      return EmbedBlock(
        kind: EmbedKind.video,
        platform: VideoPlatform.directVideo,
        url: rawUrl,
        title: cleanTitle ?? filename ?? '直链视频',
      );
    }

    return null;
  }

  /// Extract a single video after the caller has checked the YouTube host.
  /// Uri.tryParse can succeed even if decoding a path or query later fails
  /// (e.g. a legacy GBK byte in an otherwise well-formed link).
  static String? youtubeId(Uri uri) {
    try {
      if (uri.host == 'youtu.be') {
        return _validYtId(uri.pathSegments.firstOrNull);
      }
      if (uri.path == '/watch') return _validYtId(uri.queryParameters['v']);
      if (uri.pathSegments.length >= 2 &&
          const {'shorts', 'embed', 'live'}.contains(uri.pathSegments.first)) {
        return _validYtId(uri.pathSegments[1]);
      }
    } on FormatException {
      return null;
    }
    return null;
  }

  static String? _validYtId(String? candidate) {
    if (candidate == null) return null;
    return RegExp(r'^[0-9A-Za-z_-]{11}$').hasMatch(candidate)
        ? candidate
        : null;
  }

  static String? _cleanTitle(String? title, String rawUrl) {
    if (title == null) return null;
    final trimmed = title.trim();
    if (trimmed.isEmpty || trimmed == rawUrl) return null;
    return trimmed;
  }
}
