/// Bitmask flags for inline text styling.
abstract final class Marks {
  static const int none = 0;
  static const int bold = 1;
  static const int italic = 2;
  static const int underline = 4;
  static const int strike = 8;
  static const int code = 16;
  static const int sup = 32;
  static const int sub = 64;
  static const int all = bold | italic | underline | strike | code | sup | sub;
}

enum TextSize { small, normal, large, xLarge }

enum BlockAlign { start, center, end }

enum EmbedKind { video, audio, link }

enum VideoPlatform { bilibili, youtube, douyin, directVideo }

enum NoticeKind { blocked, hidden, system }

/// Canonical two-layer Content IR (ordered blocks + flat inlines).
final class Content {
  Content(List<Block> blocks) : blocks = List<Block>.unmodifiable(blocks);

  static const int schemaVersion = 1;

  final List<Block> blocks;

  bool get isEmpty => blocks.isEmpty;

  /// Collects all referenced post IDs from [QuoteBlock] and [PostRefInline].
  List<String> referencedPostIds() {
    final seen = <String>{};
    final result = <String>[];
    void visitBlock(Block block) {
      switch (block) {
        case QuoteBlock(:final postId, :final blocks):
          if (postId != null && postId.isNotEmpty && seen.add(postId)) {
            result.add(postId);
          }
          for (final child in blocks) {
            visitBlock(child);
          }
        case TextBlock(:final inlines):
          for (final inline in inlines) {
            if (inline is PostRefInline &&
                inline.postId.isNotEmpty &&
                seen.add(inline.postId)) {
              result.add(inline.postId);
            }
          }
        case ImageBlock() ||
            CodeBlock() ||
            FileBlock() ||
            EmbedBlock() ||
            NoticeBlock() ||
            FallbackBlock():
          break;
      }
    }

    for (final block in blocks) {
      visitBlock(block);
    }
    return List<String>.unmodifiable(result);
  }

  /// Whether any block or inline degraded to a fallback node.
  bool get hasFallback {
    bool visitBlock(Block block) {
      return switch (block) {
        FallbackBlock() => true,
        QuoteBlock(:final blocks) => blocks.any(visitBlock),
        TextBlock(:final inlines) => inlines.any((i) => i is FallbackInline),
        ImageBlock() ||
        CodeBlock() ||
        FileBlock() ||
        EmbedBlock() ||
        NoticeBlock() => false,
      };
    }

    return blocks.any(visitBlock);
  }

  /// Collects all [ImageBlock] nodes in document order (including inside quotes).
  List<ImageBlock> collectImages() {
    final images = <ImageBlock>[];
    void visit(Block block) {
      switch (block) {
        case ImageBlock():
          images.add(block);
        case QuoteBlock(:final blocks):
          for (final child in blocks) {
            visit(child);
          }
        case TextBlock() ||
            CodeBlock() ||
            FileBlock() ||
            EmbedBlock() ||
            NoticeBlock() ||
            FallbackBlock():
          break;
      }
    }

    for (final block in blocks) {
      visit(block);
    }
    return List<ImageBlock>.unmodifiable(images);
  }

  @override
  bool operator ==(Object other) =>
      other is Content && _listEquals(blocks, other.blocks);

  @override
  int get hashCode => Object.hashAll(blocks);
}

sealed class Block {
  const Block();
}

final class ListMark {
  const ListMark({required this.ordered, this.level = 0});

  final bool ordered;
  final int level;

  @override
  bool operator ==(Object other) =>
      other is ListMark && other.ordered == ordered && other.level == level;

  @override
  int get hashCode => Object.hash(ordered, level);
}

final class TextBlock extends Block {
  TextBlock(
    List<Inline> inlines, {
    this.heading = 0,
    this.list,
    this.align = BlockAlign.start,
  }) : inlines = List<Inline>.unmodifiable(inlines);

  final List<Inline> inlines;
  final int heading;
  final ListMark? list;
  final BlockAlign align;

  @override
  bool operator ==(Object other) =>
      other is TextBlock &&
      other.heading == heading &&
      other.list == list &&
      other.align == align &&
      _listEquals(inlines, other.inlines);

  @override
  int get hashCode =>
      Object.hash(heading, list, align, Object.hashAll(inlines));
}

final class ImageBlock extends Block {
  const ImageBlock({
    required this.url,
    this.thumbUrl,
    this.attachmentId,
    this.width,
    this.height,
  });

  final String url;
  final String? thumbUrl;
  final String? attachmentId;
  final int? width;
  final int? height;

  @override
  bool operator ==(Object other) =>
      other is ImageBlock &&
      other.url == url &&
      other.thumbUrl == thumbUrl &&
      other.attachmentId == attachmentId &&
      other.width == width &&
      other.height == height;

  @override
  int get hashCode => Object.hash(url, thumbUrl, attachmentId, width, height);
}

final class QuoteBlock extends Block {
  QuoteBlock(
    List<Block> blocks, {
    this.authorName,
    this.postId,
    this.postedAt,
    this.threadId,
  }) : blocks = List<Block>.unmodifiable(blocks);

  final String? authorName;
  final String? postId;
  final DateTime? postedAt;
  final String? threadId;
  final List<Block> blocks;

  @override
  bool operator ==(Object other) =>
      other is QuoteBlock &&
      other.authorName == authorName &&
      other.postId == postId &&
      other.postedAt == postedAt &&
      other.threadId == threadId &&
      _listEquals(blocks, other.blocks);

  @override
  int get hashCode => Object.hash(
    authorName,
    postId,
    postedAt,
    threadId,
    Object.hashAll(blocks),
  );
}

final class CodeBlock extends Block {
  const CodeBlock({required this.code, this.language});

  final String code;
  final String? language;

  @override
  bool operator ==(Object other) =>
      other is CodeBlock && other.code == code && other.language == language;

  @override
  int get hashCode => Object.hash(code, language);
}

final class FileBlock extends Block {
  const FileBlock({
    required this.attachmentId,
    required this.filename,
    this.sizeBytes,
    this.downloadUrl,
    this.downloadCount,
    this.uploadedAt,
    this.description,
  });

  final String attachmentId;
  final String filename;
  final int? sizeBytes;
  final String? downloadUrl;
  final int? downloadCount;
  final DateTime? uploadedAt;
  final String? description;

  @override
  bool operator ==(Object other) =>
      other is FileBlock &&
      other.attachmentId == attachmentId &&
      other.filename == filename &&
      other.sizeBytes == sizeBytes &&
      other.downloadUrl == downloadUrl &&
      other.downloadCount == downloadCount &&
      other.uploadedAt?.toUtc() == uploadedAt?.toUtc() &&
      other.description == description;

  @override
  int get hashCode => Object.hash(
    attachmentId,
    filename,
    sizeBytes,
    downloadUrl,
    downloadCount,
    uploadedAt?.toUtc(),
    description,
  );
}

final class EmbedBlock extends Block {
  const EmbedBlock({
    required this.kind,
    required this.url,
    this.platform,
    this.title,
    this.mediaId,
    this.thumbnailUrl,
  });

  final EmbedKind kind;
  final VideoPlatform? platform;
  final String url;
  final String? title;
  final String? mediaId;
  final String? thumbnailUrl;

  @override
  bool operator ==(Object other) =>
      other is EmbedBlock &&
      other.kind == kind &&
      other.platform == platform &&
      other.url == url &&
      other.title == title &&
      other.mediaId == mediaId &&
      other.thumbnailUrl == thumbnailUrl;

  @override
  int get hashCode =>
      Object.hash(kind, platform, url, title, mediaId, thumbnailUrl);
}

final class NoticeBlock extends Block {
  const NoticeBlock({required this.kind, required this.text});

  final NoticeKind kind;
  final String text;

  @override
  bool operator ==(Object other) =>
      other is NoticeBlock && other.kind == kind && other.text == text;

  @override
  int get hashCode => Object.hash(kind, text);
}

final class FallbackBlock extends Block {
  const FallbackBlock({required this.source, required this.text});

  final String source;
  final String text;

  @override
  bool operator ==(Object other) =>
      other is FallbackBlock && other.source == source && other.text == text;

  @override
  int get hashCode => Object.hash(source, text);
}

sealed class Inline {
  const Inline();
}

final class TextRun extends Inline {
  const TextRun(
    this.text, {
    this.marks = Marks.none,
    this.size = TextSize.normal,
    this.color,
    this.href,
  });

  final String text;
  final int marks;
  final TextSize size;
  final int? color;
  final String? href;

  bool get isPlain =>
      marks == Marks.none &&
      size == TextSize.normal &&
      color == null &&
      href == null;

  bool hasSameStyleAs(TextRun other) =>
      marks == other.marks &&
      size == other.size &&
      color == other.color &&
      href == other.href;

  @override
  bool operator ==(Object other) =>
      other is TextRun &&
      other.text == text &&
      other.marks == marks &&
      other.size == size &&
      other.color == color &&
      other.href == href;

  @override
  int get hashCode => Object.hash(text, marks, size, color, href);
}

final class EmojiInline extends Inline {
  const EmojiInline({required this.code, this.url});

  final String code;
  final String? url;

  @override
  bool operator ==(Object other) =>
      other is EmojiInline && other.code == code && other.url == url;

  @override
  int get hashCode => Object.hash(code, url);
}

final class PostRefInline extends Inline {
  const PostRefInline({
    required this.postId,
    required this.label,
    this.authorName,
    this.threadId,
  });

  final String postId;
  final String label;
  final String? authorName;
  final String? threadId;

  @override
  bool operator ==(Object other) =>
      other is PostRefInline &&
      other.postId == postId &&
      other.label == label &&
      other.authorName == authorName &&
      other.threadId == threadId;

  @override
  int get hashCode => Object.hash(postId, label, authorName, threadId);
}

final class MentionInline extends Inline {
  const MentionInline({required this.userId, required this.name});

  final String userId;
  final String name;

  @override
  bool operator ==(Object other) =>
      other is MentionInline && other.userId == userId && other.name == name;

  @override
  int get hashCode => Object.hash(userId, name);
}

final class FallbackInline extends Inline {
  const FallbackInline({required this.source, required this.text});

  final String source;
  final String text;

  @override
  bool operator ==(Object other) =>
      other is FallbackInline && other.source == source && other.text == text;

  @override
  int get hashCode => Object.hash(source, text);
}

bool _listEquals<T>(List<T> a, List<T> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
