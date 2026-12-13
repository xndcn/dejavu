import 'package:forum_core/forum_core.dart';

/// Pure Dart Discuz! 7.2 / 4D4Y (and legacy Hi-PDA) internal link parser.
///
/// Recognizes threads, anchored posts, author-filtered threads, last/new-post
/// redirects, `gotopost.php`, pseudo-static `thread-*.html` / `forum-*.html`,
/// board listings (`forumdisplay.php`), and member spaces (`space.php`),
/// normalizing legacy hosts (`hi-pda.com` / `hipda.com` / bare `4d4y.com`) to
/// [baseUri].
abstract final class DiscuzForumLinkParser {
  static final Uri defaultBaseUri = Uri.parse('https://www.4d4y.com/forum/');

  static const Set<String> _known4d4yHosts = <String>{
    'www.4d4y.com',
    '4d4y.com',
    'www.hi-pda.com',
    'hi-pda.com',
    'www.hipda.com',
    'hipda.com',
  };

  static final RegExp _numericId = RegExp(r'^\d+$');
  static final RegExp _fragmentPid = RegExp(
    r'^(?:pid|post_|postmessage_)(\d+)$',
    caseSensitive: false,
  );
  static final RegExp _staticThread = RegExp(
    r'^thread-(\d+)-(\d+)(?:-\d+)?\.html$',
    caseSensitive: false,
  );
  static final RegExp _staticForum = RegExp(
    r'^forum-(\d+)-(\d+)\.html$',
    caseSensitive: false,
  );
  static final RegExp _bareHostPrefix = RegExp(
    r'^(?:www\.)?(?:4d4y\.com|hi-pda\.com|hipda\.com)/',
    caseSensitive: false,
  );
  static final RegExp _embeddedForumUrl = RegExp(
    r'''(?:https?://|//)?(?:www\.)?(?:4d4y\.com|hi-pda\.com|hipda\.com)/[^\s<>"'）)】》\]]+''',
    caseSensitive: false,
  );
  static final RegExp _trailingPunct = RegExp(r'[.,;!?。，！？；：）》】\]"\x27>]+$');

  /// Extracts the first recognizable 4D4Y / legacy Hi-PDA link even when
  /// pasted inside share text (e.g. "标题 https://www.4d4y.com/...。").
  static ForumLinkTarget? parseLoose(String rawText, {Uri? baseUri}) {
    final direct = parse(rawText, baseUri: baseUri);
    if (direct != null) return direct;
    final match = _embeddedForumUrl.firstMatch(rawText);
    if (match == null) return null;
    final candidate = match.group(0)!.replaceFirst(_trailingPunct, '');
    return parse(candidate, baseUri: baseUri);
  }

  /// Parses [rawUrl] against [baseUri] (defaulting to 4D4Y).
  ///
  /// Returns `null` for external sites, unsupported forum endpoints (such as
  /// `attachment.php`, `pm.php`, `misc.php`), or malformed input.
  static ForumLinkTarget? parse(String rawUrl, {Uri? baseUri}) {
    final resolvedBase = baseUri ?? defaultBaseUri;
    final cleaned = _sanitizeRawInput(rawUrl);
    if (cleaned == null) return null;

    final Uri? parsed;
    if (_bareHostPrefix.hasMatch(cleaned)) {
      parsed = Uri.tryParse('https://$cleaned');
    } else {
      parsed = Uri.tryParse(cleaned);
    }
    if (parsed == null) return null;

    final Uri uri;
    if (parsed.hasScheme) {
      if (parsed.scheme != 'http' && parsed.scheme != 'https') return null;
      if (!_isSameForumHost(parsed.host, resolvedBase.host)) return null;
      uri = parsed;
    } else if (parsed.host.isNotEmpty) {
      if (!_isSameForumHost(parsed.host, resolvedBase.host)) return null;
      uri = parsed.replace(scheme: resolvedBase.scheme);
    } else {
      // Only treat explicit Discuz relative endpoints as site links.
      if (!_looksLikeRelativeForumPath(cleaned)) return null;
      uri = resolvedBase.resolveUri(parsed);
    }

    final relPath = _extractRelativeForumPath(uri.path, resolvedBase.path);
    if (relPath == null || relPath.isEmpty) return null;
    final lowerPath = relPath.toLowerCase();

    final params = _normalizedQueryParameters(uri);
    final fragmentPid = _extractFragmentPid(uri.fragment);

    // 1. viewthread.php
    if (lowerPath == 'viewthread.php') {
      final tid = _validNumeric(params['tid']);
      if (tid == null) return null;
      final pid = _validNumeric(params['pid']) ?? fragmentPid;
      final page = _validPositiveInt(params['page']);
      final authorId = _validNumeric(params['authorid']);
      return ThreadLinkTarget(
        canonicalUri: _canonicalThreadUri(
          resolvedBase,
          threadId: tid,
          postId: pid,
          page: page,
          authorId: authorId,
        ),
        threadId: tid,
        postId: pid,
        page: page,
        authorId: authorId,
      );
    }

    // 2. redirect.php (findpost / lastpost / newpost)
    if (lowerPath == 'redirect.php') {
      final goto = (params['goto'] ?? '').toLowerCase();
      final tid = _validNumeric(params['tid']) ?? _validNumeric(params['ptid']);
      final pid = _validNumeric(params['pid']) ?? fragmentPid;
      if (goto == 'findpost') {
        if (pid == null) return null;
        if (tid != null) {
          return ThreadLinkTarget(
            canonicalUri: _canonicalThreadUri(
              resolvedBase,
              threadId: tid,
              postId: pid,
            ),
            threadId: tid,
            postId: pid,
          );
        }
        return PostOnlyLinkTarget(
          canonicalUri: resolvedBase.resolve('gotopost.php?pid=$pid'),
          postId: pid,
        );
      }
      if (goto == 'lastpost' || goto == 'newpost') {
        if (tid == null) return null;
        return ThreadLinkTarget(
          canonicalUri: resolvedBase.resolve(
            'redirect.php?tid=$tid&goto=$goto',
          ),
          threadId: tid,
          lastPage: true,
        );
      }
      if (tid != null) {
        return ThreadLinkTarget(
          canonicalUri: _canonicalThreadUri(
            resolvedBase,
            threadId: tid,
            postId: pid,
          ),
          threadId: tid,
          postId: pid,
        );
      }
      return null;
    }

    // 3. gotopost.php?pid=...
    if (lowerPath == 'gotopost.php') {
      final pid = _validNumeric(params['pid']) ?? fragmentPid;
      if (pid == null) return null;
      return PostOnlyLinkTarget(
        canonicalUri: resolvedBase.resolve('gotopost.php?pid=$pid'),
        postId: pid,
      );
    }

    // 4. Pseudo-static thread-<tid>-<page>-<prev>.html
    final staticThreadMatch = _staticThread.firstMatch(relPath);
    if (staticThreadMatch != null) {
      final tid = staticThreadMatch.group(1)!;
      final page = _validPositiveInt(staticThreadMatch.group(2));
      return ThreadLinkTarget(
        canonicalUri: _canonicalThreadUri(
          resolvedBase,
          threadId: tid,
          postId: fragmentPid,
          page: page,
        ),
        threadId: tid,
        postId: fragmentPid,
        page: page,
      );
    }

    // 5. forumdisplay.php?fid=...
    if (lowerPath == 'forumdisplay.php') {
      final fid = _validNumeric(params['fid']);
      if (fid == null) return null;
      final page = _validPositiveInt(params['page']);
      final filter = (params['filter'] ?? '').toLowerCase();
      final orderby = (params['orderby'] ?? '').toLowerCase();
      final mode = filter == 'digest'
          ? 'digest'
          : (orderby == 'heats' || orderby == 'replies' || filter == 'heat')
          ? 'hot'
          : null;
      final query = <String, String>{
        'fid': fid,
        if (filter.isNotEmpty) 'filter': filter,
        if (orderby.isNotEmpty) 'orderby': orderby,
        if (page != null && page > 1) 'page': '$page',
      };
      return BoardLinkTarget(
        canonicalUri: resolvedBase
            .resolve('forumdisplay.php')
            .replace(queryParameters: query),
        boardId: fid,
        mode: mode,
        page: page,
      );
    }

    // 6. Pseudo-static forum-<fid>-<page>.html
    final staticForumMatch = _staticForum.firstMatch(relPath);
    if (staticForumMatch != null) {
      final fid = staticForumMatch.group(1)!;
      final page = _validPositiveInt(staticForumMatch.group(2));
      return BoardLinkTarget(
        canonicalUri: resolvedBase
            .resolve('forumdisplay.php')
            .replace(
              queryParameters: <String, String>{
                'fid': fid,
                if (page != null && page > 1) 'page': '$page',
              },
            ),
        boardId: fid,
        page: page,
      );
    }

    // 7. space.php?uid=... / space.php?username=...
    if (lowerPath == 'space.php') {
      final uid = _validNumeric(params['uid']);
      final username = params['username']?.trim();
      if (uid != null) {
        return MemberLinkTarget(
          canonicalUri: resolvedBase.resolve('space.php?uid=$uid'),
          userId: uid,
          username: (username != null && username.isNotEmpty) ? username : null,
        );
      }
      if (username != null && username.isNotEmpty) {
        return MemberLinkTarget(
          canonicalUri: resolvedBase
              .resolve('space.php')
              .replace(queryParameters: <String, String>{'username': username}),
          username: username,
        );
      }
      return null;
    }

    return null;
  }

  static String? _sanitizeRawInput(String raw) {
    var trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    // Strip wrapping angle brackets / quotes common when pasting links.
    if (trimmed.length >= 2 &&
        ((trimmed.startsWith('<') && trimmed.endsWith('>')) ||
            (trimmed.startsWith('"') && trimmed.endsWith('"')) ||
            (trimmed.startsWith("'") && trimmed.endsWith("'")))) {
      trimmed = trimmed.substring(1, trimmed.length - 1).trim();
    }
    if (trimmed.isEmpty) return null;
    // Strip trailing sentence punctuation occasionally copied alongside a URL.
    trimmed = trimmed.replaceFirst(_trailingPunct, '');
    if (trimmed.isEmpty) return null;
    // Decode double-escaped HTML ampersands occasionally copied from raw HTML.
    trimmed = trimmed.replaceAll('&amp;', '&');
    // Reject strings containing whitespace (e.g. normal multi-word search queries).
    if (RegExp(r'\s').hasMatch(trimmed)) return null;
    return trimmed;
  }

  static bool _isSameForumHost(String host, String baseHost) {
    final h = host.toLowerCase();
    final b = baseHost.toLowerCase();
    if (h == b) return true;
    if (_known4d4yHosts.contains(h) && _known4d4yHosts.contains(b)) {
      return true;
    }
    return false;
  }

  static bool _looksLikeRelativeForumPath(String input) {
    var lower = input.toLowerCase();
    if (lower.startsWith('./')) {
      lower = lower.substring(2);
    }
    final stripped = lower.startsWith('/forum/')
        ? lower.substring('/forum/'.length)
        : (lower.startsWith('/') ? lower.substring(1) : lower);
    return stripped.startsWith('viewthread.php') ||
        stripped.startsWith('redirect.php') ||
        stripped.startsWith('gotopost.php') ||
        stripped.startsWith('forumdisplay.php') ||
        stripped.startsWith('space.php') ||
        stripped.startsWith('thread-') ||
        stripped.startsWith('forum-');
  }

  static String? _extractRelativeForumPath(String path, String basePath) {
    final normalizedBase = basePath.endsWith('/') ? basePath : '$basePath/';
    if (path.toLowerCase().startsWith(normalizedBase.toLowerCase())) {
      return path.substring(normalizedBase.length);
    }
    if (path.toLowerCase().startsWith('/forum/')) {
      return path.substring('/forum/'.length);
    }
    final trimmed = path.startsWith('/') ? path.substring(1) : path;
    // Accept root-level Discuz endpoints if basePath is '/'.
    if (normalizedBase == '/' && !trimmed.contains('/')) {
      return trimmed;
    }
    return null;
  }

  static Map<String, String> _normalizedQueryParameters(Uri uri) {
    final rawQuery = uri.query;
    if (rawQuery.isEmpty) return const <String, String>{};
    final out = <String, String>{};
    for (final segment in rawQuery.split('&')) {
      if (segment.isEmpty) continue;
      final eq = segment.indexOf('=');
      if (eq < 0) continue;
      final rawKey = segment.substring(0, eq);
      final rawVal = segment.substring(eq + 1);
      final key = _safeDecodeQueryComponent(rawKey).toLowerCase().trim();
      final val = _safeDecodeQueryComponent(rawVal).trim();
      if (key.isNotEmpty) {
        out[key] = val;
      }
    }
    return out;
  }

  /// Decodes a query component tolerating GBK percent-encoded sequences
  /// common on 4D4Y (e.g. `extra=page%3D1` or GBK `username=%D5%C5%C8%FD`)
  /// without throwing [FormatException] and dropping unrelated numeric params.
  static String _safeDecodeQueryComponent(String raw) {
    try {
      return Uri.decodeQueryComponent(raw);
    } on FormatException {
      return raw.replaceAll('+', ' ');
    }
  }

  static String? _extractFragmentPid(String fragment) {
    if (fragment.isEmpty) return null;
    return _fragmentPid.firstMatch(fragment.trim())?.group(1);
  }

  static String? _validNumeric(String? value) {
    if (value == null) return null;
    final trimmed = value.trim();
    if (!_numericId.hasMatch(trimmed)) return null;
    final parsed = int.tryParse(trimmed);
    if (parsed == null || parsed <= 0) return null;
    return trimmed;
  }

  static int? _validPositiveInt(String? value) {
    final numeric = _validNumeric(value);
    if (numeric == null) return null;
    return int.tryParse(numeric);
  }

  static Uri _canonicalThreadUri(
    Uri baseUri, {
    required String threadId,
    String? postId,
    int? page,
    String? authorId,
  }) {
    if (postId != null && postId.isNotEmpty && authorId == null) {
      return baseUri.resolve(
        'redirect.php?goto=findpost&ptid=$threadId&pid=$postId',
      );
    }
    final query = <String, String>{
      'tid': threadId,
      if (page != null && page > 1) 'page': '$page',
      if (authorId != null && authorId.isNotEmpty) 'authorid': authorId,
    };
    return baseUri
        .resolve('viewthread.php')
        .replace(
          queryParameters: query,
          fragment: (postId != null && postId.isNotEmpty) ? 'pid$postId' : null,
        );
  }
}
