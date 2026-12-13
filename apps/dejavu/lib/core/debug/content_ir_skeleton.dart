import 'package:forum_core/forum_core.dart';

/// Builds a privacy-preserving structural IR skeleton for a [Post] or
/// [ThreadPage] so parser/layout edge cases (e.g. punctuation runs, mixed
/// link/quote/image shapes) can be reproduced offline without exposing prose.
abstract final class ContentIrSkeleton {
  /// Returns a compact, redacted map describing one [post]'s block/inline shape.
  static Map<String, Object?> forPost(Post post) {
    return <String, Object?>{
      'postId': post.id,
      'floor': post.floor,
      'deleted': post.isDeleted,
      'hasClientTag': post.clientTag != null && post.clientTag!.isNotEmpty,
      'hasEdit': post.editedAt != null || post.editNote != null,
      'blocks': [
        for (final block in post.content.blocks) _summarizeBlock(block),
      ],
    };
  }

  /// Summarizes up to [maxPosts] posts around [focusPostId] (or from the top)
  /// so page-level reports stay bounded and fast to inspect.
  static Map<String, Object?> forPosts({
    required String threadId,
    int? page,
    int? totalPages,
    required List<Post> posts,
    String? focusPostId,
    int maxPosts = 6,
  }) {
    final selected = <Post>[];
    if (focusPostId != null && focusPostId.isNotEmpty) {
      final idx = posts.indexWhere((p) => p.id == focusPostId);
      if (idx >= 0) {
        final start = (idx - 1).clamp(0, posts.length);
        final end = (idx + 2).clamp(0, posts.length);
        selected.addAll(posts.sublist(start, end));
      }
    }
    if (selected.isEmpty) {
      selected.addAll(posts.take(maxPosts));
    }
    return <String, Object?>{
      'threadId': threadId,
      'page': ?page,
      'totalPages': ?totalPages,
      'totalLoadedPosts': posts.length,
      'focusPostId': ?focusPostId,
      'mode': 'skeleton',
      'redacted': true,
      'posts': [for (final p in selected) forPost(p)],
    };
  }

  /// One-line human-readable fingerprint for the compact feedback report.
  static String compactSummary(Post post) {
    final parts = <String>[];
    for (final block in post.content.blocks.take(6)) {
      parts.add(_shortBlockTag(block));
    }
    if (post.content.blocks.length > 6) {
      parts.add('+${post.content.blocks.length - 6}');
    }
    final floorTag = post.floor != null ? '#${post.floor}' : 'pid=${post.id}';
    return '$floorTag: [${parts.join(', ')}]';
  }

  static String _shortBlockTag(Block block) => switch (block) {
    TextBlock(:final inlines, :final heading, :final list) =>
      'Text(${heading > 0 ? 'h$heading,' : ''}${list != null ? 'li,' : ''}${inlines.map(_shortInlineTag).take(5).join('+')}${inlines.length > 5 ? '+…' : ''})',
    ImageBlock(:final width, :final height) =>
      'Image(${width ?? '?'}x${height ?? '?'})',
    QuoteBlock(:final blocks, :final postId) =>
      'Quote(${postId != null ? 'ref,' : ''}${blocks.length}b)',
    CodeBlock(:final code) => 'Code(${code.length})',
    FileBlock(:final filename) => 'File(${_safeExtension(filename)})',
    EmbedBlock(:final kind, :final platform) =>
      'Embed(${platform?.name ?? kind.name})',
    NoticeBlock(:final kind) => 'Notice(${kind.name})',
    FallbackBlock(:final source) => 'Fallback($source)',
  };

  static String _shortInlineTag(Inline inline) => switch (inline) {
    TextRun(:final text, :final href, :final size) => _shortTextRunTag(
      text,
      href: href,
      size: size,
    ),
    EmojiInline() => 'Emoji',
    PostRefInline() => 'PostRef',
    MentionInline() => 'Mention',
    FallbackInline() => 'Fallback',
  };

  static String _shortTextRunTag(
    String text, {
    required String? href,
    required TextSize size,
  }) {
    final trimmed = text.trim();
    final sizeTag = size == TextSize.normal ? '' : '/${size.name}';
    if (href != null) {
      final host = Uri.tryParse(href)?.host;
      return 'Link(${host != null && host.isNotEmpty ? host : 'rel'},${text.length}$sizeTag)';
    }
    final punctEdge = _punctuationShape(trimmed);
    if (punctEdge != null) {
      return 'Run(${text.length},$punctEdge$sizeTag)';
    }
    return 'Run(${text.length}$sizeTag)';
  }

  static Map<String, Object?> _summarizeBlock(Block block) => switch (block) {
    TextBlock(:final inlines, :final align, :final heading, :final list) =>
      <String, Object?>{
        'type': 'TextBlock',
        if (heading > 0) 'heading': heading,
        if (align != BlockAlign.start) 'align': align.name,
        if (list != null)
          'list': <String, Object?>{
            'ordered': list.ordered,
            'level': list.level,
          },
        'inlines': [for (final inl in inlines) _summarizeInline(inl)],
      },
    ImageBlock(:final url, :final thumbUrl, :final width, :final height) =>
      <String, Object?>{
        'type': 'ImageBlock',
        'host': _safeHost(url),
        'hasThumb': thumbUrl != null && thumbUrl.isNotEmpty,
        'width': ?width,
        'height': ?height,
      },
    QuoteBlock(:final postId, :final threadId, :final blocks) =>
      <String, Object?>{
        'type': 'QuoteBlock',
        'hasPostId': postId != null && postId.isNotEmpty,
        'hasThreadId': threadId != null && threadId.isNotEmpty,
        'blocks': [for (final b in blocks) _summarizeBlock(b)],
      },
    CodeBlock(:final language, :final code) => <String, Object?>{
      'type': 'CodeBlock',
      if (language != null && language.isNotEmpty) 'language': language,
      'length': code.length,
      'lines': '\n'.allMatches(code).length + 1,
    },
    FileBlock(:final sizeBytes, :final filename) => <String, Object?>{
      'type': 'FileBlock',
      'ext': _safeExtension(filename),
      'sizeBytes': ?sizeBytes,
    },
    EmbedBlock(:final kind, :final platform, :final url) => <String, Object?>{
      'type': 'EmbedBlock',
      'kind': kind.name,
      if (platform != null) 'platform': platform.name,
      'host': _safeHost(url),
    },
    NoticeBlock(:final kind, :final text) => <String, Object?>{
      'type': 'NoticeBlock',
      'kind': kind.name,
      'length': text.length,
    },
    FallbackBlock(:final source, :final text) => <String, Object?>{
      'type': 'FallbackBlock',
      'source': source,
      'textLength': text.length,
    },
  };
  static Map<String, Object?> _summarizeInline(Inline inline) =>
      switch (inline) {
        TextRun(
          :final text,
          :final marks,
          :final color,
          :final size,
          :final href,
        ) =>
          <String, Object?>{
            'type': 'TextRun',
            'len': text.length,
            'trimmedLen': text.trim().length,
            if (marks != 0) 'marks': marks,
            if (color != null) 'hasColor': true,
            if (size != TextSize.normal) 'size': size.name,
            if (href != null) 'hrefHost': _safeHost(href),
            'shape': ?_punctuationShape(text.trim()),
          },
        EmojiInline(:final code, :final url) => <String, Object?>{
          'type': 'EmojiInline',
          'codeLen': code.length,
          if (url != null) 'host': _safeHost(url),
        },
        PostRefInline(:final postId, :final threadId) => <String, Object?>{
          'type': 'PostRefInline',
          'hasPostId': postId.isNotEmpty,
          'hasThreadId': threadId != null && threadId.isNotEmpty,
        },
        MentionInline() => const <String, Object?>{'type': 'MentionInline'},
        FallbackInline(:final text) => <String, Object?>{
          'type': 'FallbackInline',
          'len': text.length,
        },
      };

  /// Captures structural punctuation/boundary shapes (e.g. lone `"`, `'`, `<`,
  /// `>`) without leaking arbitrary prose.
  static String? _punctuationShape(String trimmed) {
    if (trimmed.isEmpty) return 'ws';
    if (trimmed.length == 1 && '"\'<>[]()'.contains(trimmed)) {
      return 'single_punct($trimmed)';
    }
    final first = trimmed[0];
    final last = trimmed[trimmed.length - 1];
    final wrapped =
        (first == '"' && last == '"') ||
        (first == "'" && last == "'") ||
        (first == '<' && last == '>');
    if (wrapped) return 'wrapped($first..$last)';
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      return 'url(${_safeHost(trimmed)})';
    }
    return null;
  }

  static String _safeHost(String rawUrl) {
    final uri = Uri.tryParse(rawUrl.trim());
    if (uri == null || uri.host.isEmpty) return 'relative';
    return DiagnosticText.redact(uri.host);
  }

  static String _safeExtension(String filename) {
    final dot = filename.lastIndexOf('.');
    if (dot < 0 || dot >= filename.length - 1) return '';
    final ext = filename.substring(dot + 1).toLowerCase();
    return ext.length <= 12 ? ext : ext.substring(0, 12);
  }
}
