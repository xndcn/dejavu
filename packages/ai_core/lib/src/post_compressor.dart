import 'package:forum_core/forum_core.dart';
import 'stores.dart';

final class CompressedPostUnit {
  const CompressedPostUnit({
    required this.sequence,
    required this.postId,
    required this.sortKey,
    required this.text,
  });

  final int sequence;
  final String postId;
  final int sortKey;
  final String text;
}

final class CompressedThread {
  CompressedThread({
    required List<CompressedPostUnit> units,
    required Map<int, String> postIdsBySequence,
  }) : units = List<CompressedPostUnit>.unmodifiable(units),
       postIdsBySequence = Map<int, String>.unmodifiable(postIdsBySequence);

  final List<CompressedPostUnit> units;
  final Map<int, String> postIdsBySequence;

  String joinUnits() => units.map((u) => u.text).join('\n\n');
}

/// Losslessly compresses Canonical Content IR posts into compact plain-text LLM input.
abstract final class PostCompressor {
  static CompressedThread compress(
    List<Post> posts, {
    Map<String, StoredImageReading> imageReadingsByKey = const {},
    bool reuseSequences = false,
    int startingSequence = 1,
    Map<String, int> existingSeqByPostId = const <String, int>{},
  }) {
    final seqByPostId = <String, int>{...existingSeqByPostId};
    final postIdsBySequence = <int, String>{};
    for (final entry in existingSeqByPostId.entries) {
      postIdsBySequence[entry.value] = entry.key;
    }

    var nextSeq = startingSequence;
    if (reuseSequences) {
      for (final n in postIdsBySequence.keys) {
        if (n >= nextSeq) nextSeq = n + 1;
      }
    }
    for (final post in posts) {
      if (reuseSequences && seqByPostId.containsKey(post.id)) continue;
      final seq = nextSeq++;
      seqByPostId[post.id] = seq;
      postIdsBySequence[seq] = post.id;
    }

    final units = <CompressedPostUnit>[];
    var seq = startingSequence;
    for (final post in posts) {
      final currentSeq = reuseSequences ? seqByPostId[post.id]! : seq++;
      final ts = _formatTimestamp(post.postedAt);
      final body = _compressContent(
        post.content,
        seqByPostId,
        currentSeq,
        imageReadingsByKey,
      );
      final header = '[$currentSeq] ${post.authorName} | $ts';
      final unitText = body.isEmpty ? header : '$header\n$body';
      units.add(
        CompressedPostUnit(
          sequence: currentSeq,
          postId: post.id,
          sortKey: post.sortKey,
          text: unitText,
        ),
      );
    }

    return CompressedThread(units: units, postIdsBySequence: postIdsBySequence);
  }

  static String _compressContent(
    Content content,
    Map<String, int> seqByPostId,
    int seq,
    Map<String, StoredImageReading> readings,
  ) {
    var index = 0;
    final parts = <String>[];
    void imageMarker(ImageBlock block) {
      final label = readings.isEmpty
          ? null
          : readings[forumImageKey(block.url)]?.shortLabel;
      parts.add('[图 #$seq·${++index}${label == null ? '' : '｜$label'}]');
    }

    for (final block in content.blocks) {
      if (block is ImageBlock) {
        imageMarker(block);
        continue;
      }
      final rendered = _compressBlock(block, seqByPostId);
      if (rendered.isNotEmpty) {
        parts.add(rendered);
      }
      // The gallery and reader number quoted photos in document order too.
      if (block is QuoteBlock) {
        Content(block.blocks).collectImages().forEach(imageMarker);
      }
    }
    return parts
        .join('\n\n')
        .replaceAll(RegExp(r'\n[ \t]*\n[ \t]*\n+'), '\n\n')
        .trim();
  }

  static String _compressBlock(Block block, Map<String, int> seqByPostId) {
    switch (block) {
      case TextBlock(:final inlines):
        final buffer = StringBuffer();
        for (final inline in inlines) {
          switch (inline) {
            case TextRun(:final text, :final href):
              buffer.write(text);
              if (href != null && href.isNotEmpty && !text.contains(href)) {
                buffer
                  ..write(' (')
                  ..write(href)
                  ..write(')');
              }
            case EmojiInline():
              buffer.write('[表情]');
            case PostRefInline(:final postId, :final label, :final authorName):
              final refSeq = seqByPostId[postId];
              if (authorName != null && authorName.isNotEmpty) {
                buffer.write(
                  refSeq != null ? '↪[$refSeq] @$authorName' : '↪@$authorName',
                );
              } else {
                buffer.write(refSeq != null ? '$label [$refSeq]' : label);
              }
            case MentionInline(:final name):
              buffer
                ..write('@')
                ..write(name);
            case FallbackInline(:final text):
              buffer.write(text);
          }
        }
        return buffer.toString().trim();
      case QuoteBlock(:final authorName, :final postId, :final blocks):
        final refSeq = postId != null ? seqByPostId[postId] : null;
        final prefix = StringBuffer('↪');
        if (refSeq != null) prefix.write('[$refSeq] ');
        if (authorName != null && authorName.isNotEmpty) {
          prefix
            ..write('@')
            ..write(authorName);
        }
        final snippet = _truncateRunes(
          Content(blocks).plainText().replaceAll(RegExp(r'\s+'), ' ').trim(),
          30,
        );
        if (snippet.isEmpty) return prefix.toString().trim();
        return prefix.length > 1 ? '$prefix: $snippet' : '↪ $snippet';
      case ImageBlock():
        return '[图]';
      case CodeBlock(:final code):
        return code;
      case FileBlock(:final filename):
        return '[附件:$filename]';
      case EmbedBlock(:final title, :final url):
        return (title != null && title.isNotEmpty) ? '$title ($url)' : url;
      case NoticeBlock(:final text):
        return text;
      case FallbackBlock(:final text):
        return text;
    }
  }

  static String _truncateRunes(String text, int maxRunes) {
    final runes = text.runes.toList();
    if (runes.length <= maxRunes) return text;
    return '${String.fromCharCodes(runes.take(maxRunes))}…';
  }

  static String _formatTimestamp(DateTime dt) {
    final cst = dt.toUtc().add(const Duration(hours: 8));
    final y = cst.year.toString().padLeft(4, '0');
    final m = cst.month.toString().padLeft(2, '0');
    final d = cst.day.toString().padLeft(2, '0');
    final h = cst.hour.toString().padLeft(2, '0');
    final min = cst.minute.toString().padLeft(2, '0');
    return '$y-$m-$d $h:$min';
  }
}
