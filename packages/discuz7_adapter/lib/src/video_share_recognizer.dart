import 'package:forum_core/forum_core.dart';

import 'video_link_recognizer.dart';

/// Offline classification. A short URL or a note may lead to non-video content.
enum VideoShareKind {
  youtubeVideo,
  bilibiliVideo,
  bilibiliShort,
  bilibiliLive,
  douyinVideo,
  douyinShort,
  douyinLive,
  xiaohongshuNote,
  xiaohongshuLive,
}

typedef VideoShare = ({VideoShareKind kind, Uri uri, String? videoId});

/// One recognized share item projected from a post block for visual denoising
/// and on-demand media resolution.
final class ProjectedVideoShare {
  const ProjectedVideoShare({
    required this.share,
    required this.sourceBlockIndex,
    this.fallbackTitle,
    this.fallbackAuthor,
    this.rawShareText,
    this.platformHint,
    this.directStreamUrl,
    this.thumbnailUrl,
  });

  final VideoShare share;
  final int sourceBlockIndex;
  final String? fallbackTitle;
  final String? fallbackAuthor;
  final String? rawShareText;
  final VideoPlatform? platformHint;
  final String? directStreamUrl;
  final String? thumbnailUrl;

  /// Canonical deduplication key for resolver caches and player state.
  String get cacheKey => share.uri.toString();

  VideoPlatform get effectivePlatform =>
      platformHint ??
      switch (share.kind) {
        VideoShareKind.youtubeVideo => VideoPlatform.youtube,
        VideoShareKind.bilibiliVideo ||
        VideoShareKind.bilibiliShort ||
        VideoShareKind.bilibiliLive => VideoPlatform.bilibili,
        VideoShareKind.douyinVideo ||
        VideoShareKind.douyinShort ||
        VideoShareKind.douyinLive => VideoPlatform.douyin,
        VideoShareKind.xiaohongshuNote ||
        VideoShareKind.xiaohongshuLive => VideoPlatform.directVideo,
      };

  bool get isExplicitLive =>
      share.kind == VideoShareKind.bilibiliLive ||
      share.kind == VideoShareKind.douyinLive ||
      share.kind == VideoShareKind.xiaohongshuLive;
}

/// Visual-only projection of a [TextBlock] after stripping mechanical share
/// boilerplate (Douyin/Bilibili/Xiaohongshu share tokens, cfemail wrappers,
/// and promo tails) while preserving the poster's own commentary.
final class VideoShareTextProjection {
  const VideoShareTextProjection({
    required this.shares,
    required this.remainingLines,
    required this.strippedAll,
  });

  final List<ProjectedVideoShare> shares;

  /// Non-boilerplate lines left in the paragraph (poster's own commentary).
  /// Empty when the entire paragraph consisted of share text.
  final List<String> remainingLines;

  /// True when the entire [TextBlock] should be visually replaced by video
  /// cards (nothing left to render as prose).
  final bool strippedAll;
}

/// Read-only projection of top-level shares. Never fetches a URL, changes
/// Content, or treats an unverified share as a playable media stream.
abstract final class VideoShareRecognizer {
  static final _url = RegExp(
    r'''https?://[^\s<>"'，。！？；、【】（）《》“”]+''',
    caseSensitive: false,
  );
  static final _trailing = RegExp(r'[.,;!?\)\]]+$');
  static final _short = RegExp(r'^/[a-zA-Z0-9_-]+/?$');
  static final _bili = RegExp(r'^/video/(BV[a-zA-Z0-9]{10}|av[0-9]+)/?$');
  static final _biliLive = RegExp(r'^/(?:h5/)?([0-9]{1,12})/?$');
  static final _douyin = RegExp(r'^/video/([0-9]{15,20})/?$');
  static final _douyinShare = RegExp(r'^/share/video/([0-9]{15,20})/?$');
  static final _douyinLive = RegExp(r'^/([0-9]{5,20})/?$');
  static final _douyinReflow = RegExp(
    r'^/douyin/webcast/reflow/([0-9]{10,22})/?$',
  );
  static final _note = RegExp(r'^/(explore|discovery/item)/[a-fA-F0-9]{24}/?$');
  static final _xhsLive = RegExp(r'^/livestream/([0-9]{8,22})/?$');
  static final _shortNote = RegExp(r'^/o/[a-zA-Z0-9_-]+/?$');

  /// Broken BBCode anchors observed on 4D4Y where a trailing `]title` leaked
  /// into the `<a href="...">` attribute.
  static final _brokenBbcodeSuffix = RegExp(
    r'(?:\]|%5D).*$',
    caseSensitive: false,
  );

  /// Matches Douyin share tokens such as `3.14`, `:01pm`, `05/15`, `ZMW:/`,
  /// `[email protected]`, `复制打开抖音(极速版)...`, `复制此链接，打开Dou音搜索...`.
  static final _douyinLeadingNoise = RegExp(
    r'^(?:(?:\d+\.\d+|\d+[-–—]|:\d{1,2}[ap]m|\d{2}/\d{2}|[A-Za-z]{2,4}:/|\[email\s*protected\]|\S+@\S+)\s*)+',
    caseSensitive: false,
  );
  static final _douyinTrailingNoise = RegExp(
    r'^(?:(?:\s*(?:复制此链接[，,]?打开\s*(?:Dou音|抖音)搜索[，,]?直接观看视频[！!]?|(?:\d+\.\d+|:\d{1,2}[ap]m|\d{2}/\d{2}|[A-Za-z]{2,4}:/|\[email\s*protected\]|[A-Za-z0-9._+-]+@[A-Za-z0-9.-]+)))+)',
    caseSensitive: false,
  );
  static final _douyinCopyPrefix = RegExp(
    r'复制打开抖音(?:极速版)?[，,]\s*看看(?:【([^】]{1,48})】)?\s*',
  );
  static final _douyinLiveCopy = RegExp(
    r'(?:#在抖音[，,]?记录美好生活#\s*)?【([^】]{1,48})】\s*正在直播[^\n]*?(?:直接观看直播[！!]?|打开【抖音】[^\n]*?$)',
  );
  static final _douyinAuthorWorkSuffix = RegExp(r'的作品$');
  static final _biliShareBracket = RegExp(r'【(.+?)\s*[-－—]\s*哔哩哔哩】\s*$');

  /// Matches Xiaohongshu dynamic share tails observed on 4D4Y:
  /// - `打开【小红书】查看笔记~`
  /// - `复制后打开【小红书】查看笔记~`
  /// - `存好这段口令，去【小红书】查看原文~`
  /// - `先复制文字，然后进入【小红书】查看笔记。`
  /// - `把文本复制好，进入【小红书】即可浏览全文。`
  /// - `留住这段口令，去【小红书】瞅瞅笔记~`
  /// - `复制好文字，去【小红书】解锁完整内容~`
  static final _xhsTail = RegExp(
    r'(?:(?:复制后|先复制文字[，,]?\s*(?:然后)?|把文本复制好[，,]?\s*|复制好文字[，,]?\s*|存好这段口令[，,]?\s*|留住这段口令[，,]?\s*|拷走文字[，,]?\s*)?(?:打开|进入|去))?【小红书(?:app)?】[^\n]*$',
    caseSensitive: false,
  );

  static final _onlyXhsTailLine = RegExp(
    r'^\s*(?:(?:复制后|先复制文字[，,]?\s*(?:然后)?|把文本复制好[，,]?\s*|复制好文字[，,]?\s*|存好这段口令[，,]?\s*|留住这段口令[，,]?\s*|拷走文字[，,]?\s*)?(?:打开|进入|去))?【小红书(?:app)?】[^\n]*$',
    caseSensitive: false,
  );

  /// Returns true when a standalone paragraph consists solely of a dangling
  /// Xiaohongshu share tail line (e.g. `打开【小红书】查看笔记~`) separated from
  /// the preceding share block by `<br/>\n`.
  static bool isStandaloneXiaohongshuTailBlock(TextBlock block) {
    if (block.heading > 0 || block.list != null) return false;
    final text = Content(<Block>[block]).plainText().trim();
    return text.isNotEmpty && _onlyXhsTailLine.hasMatch(text);
  }

  static final _bbcodeClosingGarbage = RegExp(
    r'^\s*\[/url\]\s*$',
    caseSensitive: false,
  );

  // Only carry the video and playback offset across the embed boundary.
  static int _startSeconds(Uri uri) {
    final value =
        uri.queryParameters['t'] ??
        uri.queryParameters['start'] ??
        (uri.fragment.startsWith('t=') ? uri.fragment.substring(2) : '');
    final match = RegExp(
      r'^(?:(\d{1,5})h)?(?:(\d{1,5})m)?(?:(\d{1,9})s?)?$',
    ).firstMatch(value);
    if (match == null) return 0;
    int part(int i) => int.tryParse(match[i] ?? '') ?? 0;
    return part(1) * 3600 + part(2) * 60 + part(3);
  }

  /// Recognizes YouTube, Bilibili, Douyin, or Xiaohongshu share URLs.
  ///
  /// Accepts `https://` and upgrades known legacy `http://` Bilibili/Douyin
  /// links to `https://` when safe. Strips broken BBCode `]title` suffixes
  /// leaked into Discuz anchor hrefs.
  static VideoShare? recognize(String url) {
    var normalized = url.trim();
    if (normalized.isEmpty || normalized.contains(r'\')) return null;

    // Repair broken BBCode anchor href like
    // `https://www.bilibili.com/video/BV1xx411c7mG/?p=1]示范动作` or its
    // percent-encoded form (`%5D...`).
    if (normalized.contains(']') ||
        normalized.contains('%5D') ||
        normalized.contains('%5d')) {
      normalized = normalized.replaceFirst(_brokenBbcodeSuffix, '');
    }

    final uri = Uri.tryParse(normalized);
    if (uri == null || uri.userInfo.isNotEmpty) return null;

    final isHttp = uri.isScheme('http');
    final isHttps = uri.isScheme('https');
    if (!isHttps && !isHttp) return null;
    if (isHttps && uri.port != 443) return null;
    if (isHttp && uri.port != 80) return null;

    final canonicalUri = isHttp ? uri.replace(scheme: 'https', port: 443) : uri;
    final host = canonicalUri.host.toLowerCase();
    final path = canonicalUri.path;

    VideoShare share(VideoShareKind kind, [String? id]) =>
        (kind: kind, uri: canonicalUri, videoId: id);

    switch (host) {
      case 'youtu.be' ||
          'youtube.com' ||
          'www.youtube.com' ||
          'm.youtube.com' ||
          'music.youtube.com' ||
          'youtube-nocookie.com' ||
          'www.youtube-nocookie.com':
        if (host.endsWith('youtube-nocookie.com') &&
            !path.startsWith('/embed/')) {
          return null;
        }
        final id = VideoLinkRecognizer.youtubeId(canonicalUri);
        if (id == null) return null;
        final expectedDepth = host == 'youtu.be' || path == '/watch' ? 1 : 2;
        if (path.split('/').where((part) => part.isNotEmpty).length !=
            expectedDepth) {
          return null;
        }
        final int start;
        try {
          start = _startSeconds(canonicalUri);
        } on FormatException {
          return null;
        }
        return (
          kind: VideoShareKind.youtubeVideo,
          uri: Uri.https('www.youtube.com', '/watch', {
            'v': id,
            if (start > 0) 't': '$start',
          }),
          videoId: id,
        );
      case 'b23.tv':
        if (isHttps && _short.hasMatch(path)) {
          return share(VideoShareKind.bilibiliShort);
        }
      case 'bilibili.com' || 'www.bilibili.com' || 'm.bilibili.com':
        final id = _bili.firstMatch(path)?[1];
        if (id != null) return share(VideoShareKind.bilibiliVideo, id);
      case 'live.bilibili.com':
        final id = _biliLive.firstMatch(path)?[1];
        if (id != null) {
          return (
            kind: VideoShareKind.bilibiliLive,
            uri: Uri.https('live.bilibili.com', '/$id'),
            videoId: id,
          );
        }
      case 'v.douyin.com':
        if (isHttps && _short.hasMatch(path)) {
          return share(VideoShareKind.douyinShort);
        }
      case 'www.iesdouyin.com' || 'www.douyin.com' || 'douyin.com':
        final pattern = host == 'www.iesdouyin.com' ? _douyinShare : _douyin;
        final id = pattern.firstMatch(path)?[1];
        if (id != null) return share(VideoShareKind.douyinVideo, id);
      case 'live.douyin.com':
        final id = _douyinLive.firstMatch(path)?[1];
        if (id != null) return share(VideoShareKind.douyinLive, id);
      case 'webcast.amemv.com':
        final id = _douyinReflow.firstMatch(path)?[1];
        if (id != null) return share(VideoShareKind.douyinLive, id);
      case 'xhslink.com' || 'xhslink.cn':
        if (isHttps && _shortNote.hasMatch(path)) {
          return share(VideoShareKind.xiaohongshuNote);
        }
      case 'www.xiaohongshu.com' || 'xiaohongshu.com':
        if (isHttps) {
          final liveId = _xhsLive.firstMatch(path)?[1];
          if (liveId != null) {
            return share(VideoShareKind.xiaohongshuLive, liveId);
          }
          if (_note.hasMatch(path)) {
            return share(VideoShareKind.xiaohongshuNote);
          }
        }
    }
    return null;
  }

  /// Preserve order. A styled anchor can span multiple runs. Only inspect
  /// its actual destination, never a URL in its display text.
  static Iterable<VideoShare> scan(Content content) sync* {
    for (final block in content.blocks) {
      if (block is EmbedBlock) {
        final share = recognize(block.url);
        if (share != null) yield share;
      } else if (block is TextBlock) {
        final seen = <String>{};
        for (final run in block.inlines.whereType<TextRun>()) {
          final urls = run.href != null
              ? [run.href!]
              : _url
                    .allMatches(run.text)
                    .map((m) => m[0]!.replaceFirst(_trailing, ''));
          for (final url in urls) {
            final share = recognize(url);
            if (share != null && seen.add(share.uri.toString())) {
              yield share;
            }
          }
        }
      }
    }
  }

  /// Projects a top-level [TextBlock] for visual denoising in the reader.
  ///
  /// Returns `null` when the block contains no recognized video/note shares
  /// (or is a heading/list item where prose should stay untouched).
  /// Never mutates [block]; the original share text is captured per card so
  /// the reader can display it inside the in-card "口令" drawer.
  static VideoShareTextProjection? projectTextBlock(
    TextBlock block, {
    required int blockIndex,
  }) {
    if (block.heading > 0 || block.list != null) return null;

    // Split the block's flat inlines into logical lines on `\n`, keeping
    // anchor hrefs attached to each line so we never inspect display text of
    // misleading links.
    final lines = _splitLines(block.inlines);
    if (lines.isEmpty) return null;

    final shares = <ProjectedVideoShare>[];
    final remaining = <String>[];
    final seenUrls = <String>{};

    var i = 0;
    while (i < lines.length) {
      final line = lines[i];
      final lineShares = _extractLineShares(line);
      if (lineShares.isEmpty) {
        final trimmed = line.plainText.trim();
        // If previous line was an XHS share and this line is purely the
        // dangling XHS tail ("打开【小红书】查看笔记~"), fold it into the
        // previous share's rawShareText instead of keeping noisy prose.
        if (shares.isNotEmpty &&
            shares.last.share.kind == VideoShareKind.xiaohongshuNote &&
            _onlyXhsTailLine.hasMatch(trimmed)) {
          final prev = shares.removeLast();
          final mergedRaw = prev.rawShareText == null
              ? trimmed
              : '${prev.rawShareText}\n$trimmed';
          shares.add(
            ProjectedVideoShare(
              share: prev.share,
              sourceBlockIndex: prev.sourceBlockIndex,
              fallbackTitle: prev.fallbackTitle,
              fallbackAuthor: prev.fallbackAuthor,
              rawShareText: mergedRaw,
              platformHint: prev.platformHint,
              directStreamUrl: prev.directStreamUrl,
              thumbnailUrl: prev.thumbnailUrl,
            ),
          );
          i++;
          continue;
        }
        if (trimmed.isNotEmpty && !_bbcodeClosingGarbage.hasMatch(trimmed)) {
          remaining.add(line.plainText.trimRight());
        }
        i++;
        continue;
      }

      // A line containing one or more recognized shares.
      // Check if it looks like a dedicated share line (boilerplate or pure link)
      // vs inline prose mentioning a URL mid-sentence.
      final rawLine = line.plainText.trim();
      final denoised = _denoiseShareLine(line, lineShares, blockIndex);
      if (denoised.commentary != null && denoised.commentary!.isNotEmpty) {
        remaining.add(denoised.commentary!);
      }
      for (final item in denoised.projected) {
        if (seenUrls.add(item.cacheKey)) {
          shares.add(item);
        }
      }
      // Consume immediately following standalone XHS tail line if present.
      if (i + 1 < lines.length &&
          shares.isNotEmpty &&
          shares.last.share.kind == VideoShareKind.xiaohongshuNote &&
          _onlyXhsTailLine.hasMatch(lines[i + 1].plainText.trim())) {
        final tail = lines[i + 1].plainText.trim();
        final prev = shares.removeLast();
        shares.add(
          ProjectedVideoShare(
            share: prev.share,
            sourceBlockIndex: prev.sourceBlockIndex,
            fallbackTitle: prev.fallbackTitle,
            fallbackAuthor: prev.fallbackAuthor,
            rawShareText: '${prev.rawShareText ?? rawLine}\n$tail',
            platformHint: prev.platformHint,
            directStreamUrl: prev.directStreamUrl,
            thumbnailUrl: prev.thumbnailUrl,
          ),
        );
        i += 2;
        continue;
      }
      i++;
    }

    if (shares.isEmpty) return null;
    return VideoShareTextProjection(
      shares: List<ProjectedVideoShare>.unmodifiable(shares),
      remainingLines: List<String>.unmodifiable(remaining),
      strippedAll: remaining.isEmpty,
    );
  }

  /// Projects a standalone [EmbedBlock] into a [ProjectedVideoShare] when it
  /// represents a supported video share or direct video.
  static ProjectedVideoShare? projectEmbedBlock(
    EmbedBlock block, {
    required int blockIndex,
  }) {
    final share = recognize(block.url);
    if (share != null) {
      return ProjectedVideoShare(
        share: share,
        sourceBlockIndex: blockIndex,
        fallbackTitle: _cleanAnchorTitle(block.title, block.url),
        rawShareText: block.url,
        platformHint: block.platform,
        thumbnailUrl: block.thumbnailUrl,
      );
    }
    if (block.platform == VideoPlatform.directVideo) {
      final uri = Uri.tryParse(block.url);
      if (uri != null && (uri.isScheme('https') || uri.isScheme('http'))) {
        return ProjectedVideoShare(
          share: (
            kind: VideoShareKind.bilibiliVideo,
            uri: uri,
            videoId: block.mediaId,
          ),
          sourceBlockIndex: blockIndex,
          fallbackTitle: block.title,
          rawShareText: block.url,
          platformHint: VideoPlatform.directVideo,
          directStreamUrl: block.url,
          thumbnailUrl: block.thumbnailUrl,
        );
      }
    }
    return null;
  }

  static List<_LogicalLine> _splitLines(List<Inline> inlines) {
    final result = <_LogicalLine>[];
    var current = <_LineSegment>[];

    void flush() {
      if (current.isEmpty) return;
      result.add(_LogicalLine(List<_LineSegment>.unmodifiable(current)));
      current = <_LineSegment>[];
    }

    for (final inline in inlines) {
      if (inline is TextRun) {
        final parts = inline.text.split('\n');
        for (var i = 0; i < parts.length; i++) {
          if (i > 0) flush();
          final part = parts[i];
          if (part.isEmpty) continue;
          current.add(
            _LineSegment(
              text: part,
              href: inline.href,
              isSmall: inline.size == TextSize.small,
            ),
          );
        }
      } else if (inline is EmojiInline) {
      } else if (inline is MentionInline) {
        current.add(_LineSegment(text: '@${inline.name}', isNonText: true));
      } else if (inline is PostRefInline) {
      } else if (inline is FallbackInline) {
        current.add(_LineSegment(text: inline.text, isNonText: true));
      }
    }
    flush();
    return result;
  }

  static List<_LineShareMatch> _extractLineShares(_LogicalLine line) {
    final matches = <_LineShareMatch>[];
    final seen = <String>{};
    var offset = 0;

    for (final seg in line.segments) {
      final segStart = offset;
      final segEnd = offset + seg.text.length;
      offset = segEnd;

      if (seg.isSmall) continue;
      if (seg.href != null) {
        final share = recognize(seg.href!);
        if (share != null && seen.add(share.uri.toString())) {
          matches.add(
            _LineShareMatch(
              share: share,
              start: segStart,
              end: segEnd,
              anchorText: seg.text,
              rawHref: seg.href!,
            ),
          );
        }
      } else if (!seg.isNonText) {
        for (final m in _url.allMatches(seg.text)) {
          final cleaned = m[0]!.replaceFirst(_trailing, '');
          final share = recognize(cleaned);
          if (share != null && seen.add(share.uri.toString())) {
            matches.add(
              _LineShareMatch(
                share: share,
                start: segStart + m.start,
                end: segStart + m.start + cleaned.length,
                anchorText: null,
                rawHref: cleaned,
              ),
            );
          }
        }
      }
    }
    return matches;
  }

  static ({List<ProjectedVideoShare> projected, String? commentary})
  _denoiseShareLine(
    _LogicalLine line,
    List<_LineShareMatch> matches,
    int blockIndex,
  ) {
    final full = line.plainText;
    final trimmedFull = full.trim();

    // Multiple shares in a single line: preserve surrounding prose unless
    // removing the matched URLs leaves only punctuation/separators.
    if (matches.length > 1) {
      final leftoverBuf = StringBuffer();
      var cursor = 0;
      for (final m in matches) {
        if (m.start > cursor) {
          leftoverBuf.write(full.substring(cursor, m.start));
        }
        cursor = m.end;
      }
      if (cursor < full.length) {
        leftoverBuf.write(full.substring(cursor));
      }
      final leftover = leftoverBuf
          .toString()
          .replaceAll(RegExp(r'[\s,，、;；|/\-]+'), '')
          .trim();
      return (
        projected: [
          for (final m in matches)
            ProjectedVideoShare(
              share: m.share,
              sourceBlockIndex: blockIndex,
              fallbackTitle: _cleanAnchorTitle(m.anchorText, m.rawHref),
              rawShareText: trimmedFull,
            ),
        ],
        commentary: leftover.isNotEmpty ? trimmedFull : null,
      );
    }

    final m = matches.single;
    final before = full.substring(0, m.start).trim();
    var after = full.substring(m.end).trim();
    // Strip dangling broken `[/url]` tail left by malformed Discuz BBCode.
    after = after.replaceFirst(
      RegExp(r'^\[/url\]\s*', caseSensitive: false),
      '',
    );

    final isDouyinBoilerplate =
        m.share.kind == VideoShareKind.douyinShort ||
        m.share.kind == VideoShareKind.douyinVideo ||
        m.share.kind == VideoShareKind.douyinLive;
    final isBili =
        m.share.kind == VideoShareKind.bilibiliShort ||
        m.share.kind == VideoShareKind.bilibiliVideo ||
        m.share.kind == VideoShareKind.bilibiliLive;
    final isXhs =
        m.share.kind == VideoShareKind.xiaohongshuNote ||
        m.share.kind == VideoShareKind.xiaohongshuLive;

    // 1. Douyin share copywriting (VOD + live room shares)
    if (isDouyinBoilerplate &&
        (_douyinCopyPrefix.hasMatch(before) ||
            _douyinLiveCopy.hasMatch(before) ||
            _douyinLeadingNoise.hasMatch(before) ||
            _douyinTrailingNoise.hasMatch(after) ||
            (before.isEmpty && after.isEmpty))) {
      String? author;
      var bodyTitle = before;
      bodyTitle = bodyTitle.replaceFirst(_douyinLeadingNoise, '').trim();
      final liveMatch = _douyinLiveCopy.firstMatch(bodyTitle);
      String? prefixComment;
      if (liveMatch != null) {
        prefixComment = bodyTitle.substring(0, liveMatch.start).trim();
        final rawAuthor = liveMatch.group(1)?.trim();
        if (rawAuthor != null && rawAuthor.isNotEmpty) {
          author = rawAuthor;
        }
        bodyTitle = author != null ? '$author 的直播间' : '抖音直播';
      } else {
        final copyMatch = _douyinCopyPrefix.firstMatch(bodyTitle);
        if (copyMatch != null) {
          final rawAuthor = copyMatch.group(1)?.trim();
          if (rawAuthor != null && rawAuthor.isNotEmpty) {
            author = rawAuthor.replaceFirst(_douyinAuthorWorkSuffix, '').trim();
            if (author.isEmpty) author = null;
          }
          bodyTitle = bodyTitle.substring(copyMatch.end).trim();
        }
      }
      final anchorTitle = _cleanAnchorTitle(m.anchorText, m.rawHref);
      final title = bodyTitle.isNotEmpty
          ? bodyTitle
          : anchorTitle?.replaceFirst(RegExp(r'\s*[-－—]\s*抖音$'), '').trim();
      // Preserve any real user commentary before live share or after tail tokens.
      final cleanedAfter = after.replaceFirst(_douyinTrailingNoise, '').trim();
      final mergedComment = [
        if (prefixComment != null && prefixComment.isNotEmpty) prefixComment,
        if (cleanedAfter.isNotEmpty) cleanedAfter,
      ].join(' ').trim();
      return (
        projected: [
          ProjectedVideoShare(
            share: m.share,
            sourceBlockIndex: blockIndex,
            fallbackTitle: title?.isNotEmpty == true ? title : null,
            fallbackAuthor: author,
            rawShareText: trimmedFull,
          ),
        ],
        commentary: mergedComment.isNotEmpty ? mergedComment : null,
      );
    }
    // 2. Bilibili app share copywriting: `【标题-哔哩哔哩】 https://b23.tv/...`
    if (isBili || m.share.kind == VideoShareKind.youtubeVideo) {
      final biliMatch = isBili ? _biliShareBracket.firstMatch(before) : null;
      if (biliMatch != null) {
        final title = biliMatch.group(1)?.trim();
        final prefixComment = before.substring(0, biliMatch.start).trim();
        final mergedComment = [
          if (prefixComment.isNotEmpty) prefixComment,
          if (after.isNotEmpty) after,
        ].join(' ').trim();
        return (
          projected: [
            ProjectedVideoShare(
              share: m.share,
              sourceBlockIndex: blockIndex,
              fallbackTitle: title?.isNotEmpty == true ? title : null,
              rawShareText: trimmedFull,
            ),
          ],
          commentary: mergedComment.isNotEmpty ? mergedComment : null,
        );
      }

      // Standalone link or broken BBCode anchor (no surrounding prose)
      if (before.isEmpty && after.isEmpty) {
        final titleFromBrokenHref = _extractBrokenBbcodeTitle(m.rawHref);
        final anchorTitle = _cleanAnchorTitle(m.anchorText, m.rawHref);
        return (
          projected: [
            ProjectedVideoShare(
              share: m.share,
              sourceBlockIndex: blockIndex,
              fallbackTitle: titleFromBrokenHref ?? anchorTitle,
              rawShareText: trimmedFull,
            ),
          ],
          commentary: null,
        );
      }
    }

    // 3. Xiaohongshu share copywriting: `标题 https://xhslink.com/o/... 打开【小红书】...`
    if (isXhs) {
      final hasXhsTail = _xhsTail.hasMatch(after);
      if (hasXhsTail || (before.isEmpty && after.isEmpty)) {
        final title = before.isNotEmpty
            ? before
            : _cleanAnchorTitle(m.anchorText, m.rawHref);
        final cleanedAfter = after.replaceFirst(_xhsTail, '').trim();
        return (
          projected: [
            ProjectedVideoShare(
              share: m.share,
              sourceBlockIndex: blockIndex,
              fallbackTitle: title?.isNotEmpty == true ? title : null,
              rawShareText: trimmedFull,
            ),
          ],
          commentary: cleanedAfter.isNotEmpty ? cleanedAfter : null,
        );
      }
      // Even if tail is on the next line (handled by caller), a short title
      // immediately preceding `xhslink.com/o/...` with empty `after` is a
      // standard XHS share line.
      // Only strip `before` without a tail when the link is an app short share
      // (`xhslink.com` / `xhslink.cn`); full web URLs with leading prose keep
      // the user's sentence intact so commentary is never lost after metadata
      // resolves and replaces fallbackTitle.
      final isShortXhs =
          m.share.uri.host == 'xhslink.com' || m.share.uri.host == 'xhslink.cn';
      if (isShortXhs &&
          after.isEmpty &&
          before.isNotEmpty &&
          before.length <= 120) {
        return (
          projected: [
            ProjectedVideoShare(
              share: m.share,
              sourceBlockIndex: blockIndex,
              fallbackTitle: before,
              rawShareText: trimmedFull,
            ),
          ],
          commentary: null,
        );
      }
    }

    // 4. Inline prose sentence containing a link (e.g. `另一个视角：https://... 这段有慢放。`)
    // Keep the user's prose intact AND emit the video card underneath.
    final anchorTitle = _cleanAnchorTitle(m.anchorText, m.rawHref);
    return (
      projected: [
        ProjectedVideoShare(
          share: m.share,
          sourceBlockIndex: blockIndex,
          fallbackTitle: anchorTitle,
          rawShareText: trimmedFull,
        ),
      ],
      commentary: trimmedFull,
    );
  }

  static String? _extractBrokenBbcodeTitle(String rawHref) {
    var decoded = rawHref;
    try {
      decoded = Uri.decodeFull(rawHref);
    } catch (_) {
      // Keep raw string if malformed percent-encoding.
    }
    final idx = decoded.indexOf(']');
    if (idx < 0 || idx + 1 >= decoded.length) return null;
    final candidate = decoded.substring(idx + 1).trim();
    if (candidate.isEmpty) return null;
    return candidate
        .replaceFirst(RegExp(r'\s*\(bilibili\.com\)\s*$'), '')
        .trim();
  }

  static String? _cleanAnchorTitle(String? title, String rawUrl) {
    final trimmed = title?.trim();
    if (trimmed == null || trimmed.isEmpty) return null;
    if (trimmed == rawUrl.trim()) return null;
    final lower = trimmed.toLowerCase();
    if (lower.startsWith('http://') ||
        lower.startsWith('https://') ||
        lower.startsWith('www.') ||
        lower.startsWith('bilibili.com/') ||
        lower.startsWith('b23.tv/') ||
        lower.startsWith('v.douyin.com/') ||
        lower.startsWith('xhslink.com/') ||
        lower.startsWith('xhslink.cn/')) {
      return null;
    }
    return trimmed;
  }
}

final class _LineSegment {
  const _LineSegment({
    required this.text,
    this.href,
    this.isSmall = false,
    this.isNonText = false,
  });

  final String text;
  final String? href;
  final bool isSmall;
  final bool isNonText;
}

final class _LogicalLine {
  const _LogicalLine(this.segments);

  final List<_LineSegment> segments;

  String get plainText => [for (final s in segments) s.text].join();
}

final class _LineShareMatch {
  const _LineShareMatch({
    required this.share,
    required this.start,
    required this.end,
    required this.anchorText,
    required this.rawHref,
  });

  final VideoShare share;
  final int start;
  final int end;
  final String? anchorText;
  final String rawHref;
}
