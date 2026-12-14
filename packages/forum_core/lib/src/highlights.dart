import 'dart:math' as math;

import 'content.dart';

/// Four pure editorial highlight brush colors mapped strictly onto Dejavu's
/// existing 15-Token architecture (no semantic business labels).
enum HighlightColor {
  /// Warm yellow (`tokens.semanticWarning`, Markdown `🟡`).
  c1('c1', '🟡'),

  /// Vermilion red (`tokens.accentPrimary`, Markdown `🔴`).
  c2('c2', '🔴'),

  /// Bamboo green (`tokens.semanticPositive`, Markdown `🟢`).
  c3('c3', '🟢'),

  /// Mineral blue (`tokens.accentAi`, Markdown `🔵`).
  c4('c4', '🔵');

  const HighlightColor(this.key, this.markdownDot);

  /// Stable serialized persistence key (`c1`..`c4`).
  final String key;

  /// Markdown bullet dot for M3-A export.
  final String markdownDot;

  /// Parses a serialized color key with safe fallback to [HighlightColor.c2].
  static HighlightColor parse(
    String? raw, {
    HighlightColor fallback = HighlightColor.c2,
  }) {
    return switch (raw?.trim().toLowerCase()) {
      'c1' => HighlightColor.c1,
      'c2' => HighlightColor.c2,
      'c3' => HighlightColor.c3,
      'c4' => HighlightColor.c4,
      _ => fallback,
    };
  }
}

enum HighlightOrigin {
  user('user'),
  ai('ai');

  const HighlightOrigin(this.key);
  final String key;

  static HighlightOrigin parse(String? raw) =>
      raw?.trim().toLowerCase() == ai.key ? ai : user;
}

/// Sentence/span-level highlight attached to a forum post's canonical [Content] IR,
/// storing W3C `TextQuoteSelector` context (`exactText` + 32-char `prefix`/`suffix`)
/// for resilient re-anchoring across live post edits.
final class LocalPostHighlight {
  const LocalPostHighlight({
    required this.id,
    required this.siteId,
    required this.threadId,
    required this.postId,
    required this.color,
    required this.blockIndex,
    required this.startOffset,
    required this.endOffset,
    required this.exactText,
    required this.createdAt,
    required this.updatedAt,
    this.prefix = '',
    this.suffix = '',
    this.noteText = '',
    this.origin = HighlightOrigin.user,
    this.aiMode = '',
  });

  final String id;
  final String siteId;
  final String threadId;
  final String postId;
  final HighlightColor color;

  /// Index inside [Content.blocks] when created.
  final int blockIndex;

  /// UTF-16 start offset within the block's plain text (`>= 0`).
  final int startOffset;

  /// UTF-16 exclusive end offset within the block's plain text (`> startOffset`).
  final int endOffset;

  /// Exact highlighted snippet.
  final String exactText;

  /// Up to 32 UTF-16 code units immediately before [exactText].
  final String prefix;

  /// Up to 32 UTF-16 code units immediately after [exactText].
  final String suffix;

  /// Optional sentence-level note attached to this highlight.
  final String noteText;
  final HighlightOrigin origin;
  final String aiMode;

  bool get isAi => origin == HighlightOrigin.ai;

  final DateTime createdAt;
  final DateTime updatedAt;

  bool get hasNote => noteText.trim().isNotEmpty;

  LocalPostHighlight copyWith({
    HighlightColor? color,
    int? blockIndex,
    int? startOffset,
    int? endOffset,
    String? exactText,
    String? prefix,
    String? suffix,
    String? noteText,
    HighlightOrigin? origin,
    String? aiMode,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return LocalPostHighlight(
      id: id,
      siteId: siteId,
      threadId: threadId,
      postId: postId,
      color: color ?? this.color,
      blockIndex: blockIndex ?? this.blockIndex,
      startOffset: startOffset ?? this.startOffset,
      endOffset: endOffset ?? this.endOffset,
      exactText: exactText ?? this.exactText,
      prefix: prefix ?? this.prefix,
      suffix: suffix ?? this.suffix,
      noteText: noteText ?? this.noteText,
      origin: origin ?? this.origin,
      aiMode: aiMode ?? this.aiMode,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is LocalPostHighlight &&
      other.id == id &&
      other.siteId == siteId &&
      other.threadId == threadId &&
      other.postId == postId &&
      other.color == color &&
      other.blockIndex == blockIndex &&
      other.startOffset == startOffset &&
      other.endOffset == endOffset &&
      other.exactText == exactText &&
      other.prefix == prefix &&
      other.suffix == suffix &&
      other.noteText == noteText &&
      other.origin == origin &&
      other.aiMode == aiMode &&
      other.createdAt == createdAt &&
      other.updatedAt == updatedAt;

  @override
  int get hashCode => Object.hash(
    id,
    siteId,
    threadId,
    postId,
    color,
    blockIndex,
    startOffset,
    endOffset,
    exactText,
    prefix,
    suffix,
    noteText,
    origin,
    aiMode,
    createdAt,
    updatedAt,
  );
}

/// Resolution status returned by [reanchorHighlight].
enum HighlightAnchorStatus {
  /// Exact match at the original `(blockIndex, startOffset, endOffset)`.
  exact,

  /// Re-anchored via `prefix`/`suffix` or unique fallback search after edit.
  reanchored,

  /// Unable to locate inside the current [Content]; caller must still surface
  /// the highlight gracefully (never silently drop user data).
  unanchored,
}

/// Resolved location of a [LocalPostHighlight] against a [Content] instance.
final class AnchoredHighlight {
  const AnchoredHighlight({
    required this.highlight,
    required this.status,
    this.blockIndex,
    this.startOffset,
    this.endOffset,
  });

  final LocalPostHighlight highlight;
  final HighlightAnchorStatus status;
  final int? blockIndex;
  final int? startOffset;
  final int? endOffset;

  bool get isAnchored =>
      status != HighlightAnchorStatus.unanchored &&
      blockIndex != null &&
      startOffset != null &&
      endOffset != null &&
      endOffset! > startOffset!;
}

/// Extracts the exact selectable plain-text string for a single [TextBlock]
/// without trimming leading/trailing spaces so character offsets align 1:1
/// with inline rich-text rendering.
String textBlockRawPlainText(TextBlock block) {
  final buffer = StringBuffer();
  for (final inline in block.inlines) {
    switch (inline) {
      case TextRun(:final text):
        buffer.write(text);
      case EmojiInline():
        break;
      case PostRefInline(:final label, :final authorName):
        buffer.write(label);
        if (authorName != null && authorName.isNotEmpty) {
          buffer
            ..write(' ')
            ..write(authorName);
        }
      case MentionInline(:final name):
        buffer
          ..write('@')
          ..write(name);
      case FallbackInline(:final text):
        buffer.write(text);
    }
  }
  return buffer.toString();
}

/// Extracts up to [maxContextChars] (default 32) prefix and suffix context
/// around `[startOffset, endOffset)` inside [blockText].
({String prefix, String suffix}) extractHighlightQuoteContext(
  String blockText,
  int startOffset,
  int endOffset, {
  int maxContextChars = 32,
}) {
  final safeStart = startOffset.clamp(0, blockText.length);
  final safeEnd = endOffset.clamp(safeStart, blockText.length);
  final prefixStart = math.max(0, safeStart - maxContextChars);
  final suffixEnd = math.min(blockText.length, safeEnd + maxContextChars);
  return (
    prefix: blockText.substring(prefixStart, safeStart),
    suffix: blockText.substring(safeEnd, suffixEnd),
  );
}

/// Resolves a [LocalPostHighlight] against [content] using W3C
/// `TextQuoteSelector` rules:
/// 1. Exact check at `(blockIndex, startOffset, endOffset)`.
/// 2. Contextual `prefix` + `suffix` scoring in the same block and nearby blocks.
/// 3. Unique exact fallback match across all [TextBlock]s in [content].
/// 4. Returns [HighlightAnchorStatus.unanchored] if not found (never drops data).
AnchoredHighlight reanchorHighlight(
  Content content,
  LocalPostHighlight highlight,
) {
  final blockTexts = <int, String>{};
  for (var i = 0; i < content.blocks.length; i++) {
    final block = content.blocks[i];
    if (block is TextBlock) {
      blockTexts[i] = textBlockRawPlainText(block);
    }
  }
  return reanchorHighlightInBlocks(blockTexts, highlight);
}

/// Pure block-map variant of [reanchorHighlight] allowing callers that already
/// extracted block strings (such as UI rendering) to avoid redundant passes.
AnchoredHighlight reanchorHighlightInBlocks(
  Map<int, String> blockTexts,
  LocalPostHighlight highlight,
) {
  final exact = highlight.exactText;
  if (exact.isEmpty || blockTexts.isEmpty) {
    return AnchoredHighlight(
      highlight: highlight,
      status: HighlightAnchorStatus.unanchored,
    );
  }

  // 1. Direct verification at stored blockIndex & offsets.
  final directText = blockTexts[highlight.blockIndex];
  if (directText != null &&
      highlight.startOffset >= 0 &&
      highlight.endOffset > highlight.startOffset &&
      highlight.endOffset <= directText.length &&
      directText.substring(highlight.startOffset, highlight.endOffset) ==
          exact) {
    return AnchoredHighlight(
      highlight: highlight,
      status: HighlightAnchorStatus.exact,
      blockIndex: highlight.blockIndex,
      startOffset: highlight.startOffset,
      endOffset: highlight.endOffset,
    );
  }

  // Collect all exact occurrences across all TextBlocks.
  final candidates = <({int blockIndex, int start, int end, int score})>[];
  final hasContext = highlight.prefix.isNotEmpty || highlight.suffix.isNotEmpty;

  for (final entry in blockTexts.entries) {
    final bIdx = entry.key;
    final text = entry.value;
    var searchFrom = 0;
    while (true) {
      final pos = text.indexOf(exact, searchFrom);
      if (pos < 0) break;
      final end = pos + exact.length;
      final score = _scoreCandidate(
        blockText: text,
        start: pos,
        end: end,
        prefix: highlight.prefix,
        suffix: highlight.suffix,
        blockDistance: (bIdx - highlight.blockIndex).abs(),
        offsetDistance: (pos - highlight.startOffset).abs(),
      );
      candidates.add((blockIndex: bIdx, start: pos, end: end, score: score));
      searchFrom = pos + 1;
    }
  }

  if (candidates.isEmpty) {
    return AnchoredHighlight(
      highlight: highlight,
      status: HighlightAnchorStatus.unanchored,
    );
  }

  // 2. Context-guided matching in same / nearby / any block.
  if (hasContext) {
    final contextMatched = candidates.where((c) => c.score > 0).toList();
    if (contextMatched.isNotEmpty) {
      contextMatched.sort((a, b) {
        final byScore = b.score.compareTo(a.score);
        if (byScore != 0) return byScore;
        final distA = (a.blockIndex - highlight.blockIndex).abs();
        final distB = (b.blockIndex - highlight.blockIndex).abs();
        if (distA != distB) return distA.compareTo(distB);
        return (a.start - highlight.startOffset).abs().compareTo(
          (b.start - highlight.startOffset).abs(),
        );
      });
      final best = contextMatched.first;
      return AnchoredHighlight(
        highlight: highlight,
        status: HighlightAnchorStatus.reanchored,
        blockIndex: best.blockIndex,
        startOffset: best.start,
        endOffset: best.end,
      );
    }
  }

  // 3. Unique exact fallback across the post.
  if (candidates.length == 1) {
    final only = candidates.first;
    return AnchoredHighlight(
      highlight: highlight,
      status: HighlightAnchorStatus.reanchored,
      blockIndex: only.blockIndex,
      startOffset: only.start,
      endOffset: only.end,
    );
  }

  // If multiple occurrences exist without any context match, check if exactly
  // one lies in the original block.
  final sameBlock = candidates
      .where((c) => c.blockIndex == highlight.blockIndex)
      .toList();
  if (sameBlock.length == 1) {
    final only = sameBlock.first;
    return AnchoredHighlight(
      highlight: highlight,
      status: HighlightAnchorStatus.reanchored,
      blockIndex: only.blockIndex,
      startOffset: only.start,
      endOffset: only.end,
    );
  }

  return AnchoredHighlight(
    highlight: highlight,
    status: HighlightAnchorStatus.unanchored,
  );
}

int _scoreCandidate({
  required String blockText,
  required int start,
  required int end,
  required String prefix,
  required String suffix,
  required int blockDistance,
  required int offsetDistance,
}) {
  var prefixOverlap = 0;
  if (prefix.isNotEmpty && start > 0) {
    final maxLen = math.min(prefix.length, start);
    while (prefixOverlap < maxLen &&
        prefix.codeUnitAt(prefix.length - 1 - prefixOverlap) ==
            blockText.codeUnitAt(start - 1 - prefixOverlap)) {
      prefixOverlap++;
    }
  }

  var suffixOverlap = 0;
  if (suffix.isNotEmpty && end < blockText.length) {
    final maxLen = math.min(suffix.length, blockText.length - end);
    while (suffixOverlap < maxLen &&
        suffix.codeUnitAt(suffixOverlap) ==
            blockText.codeUnitAt(end + suffixOverlap)) {
      suffixOverlap++;
    }
  }

  final rawOverlap = prefixOverlap + suffixOverlap;
  if (rawOverlap == 0) return 0;

  // Reward full prefix/suffix matches and proximity to original block.
  var bonus = 0;
  if (prefix.isNotEmpty && prefixOverlap == prefix.length) bonus += 24;
  if (suffix.isNotEmpty && suffixOverlap == suffix.length) bonus += 24;
  if (blockDistance == 0) {
    bonus += 12;
  } else if (blockDistance <= 2) {
    bonus += 6;
  }
  final offsetPenalty = math.min(10, offsetDistance ~/ 40);
  return rawOverlap * 4 + bonus - offsetPenalty;
}

/// Anchors a list of highlights for a single post, separating anchored ranges
/// (grouped by `blockIndex` and sorted by `startOffset`) from unanchored ones.
({
  Map<int, List<AnchoredHighlight>> byBlock,
  List<LocalPostHighlight> unanchored,
})
anchorPostHighlights(Content content, List<LocalPostHighlight> highlights) {
  if (highlights.isEmpty) {
    return (
      byBlock: const <int, List<AnchoredHighlight>>{},
      unanchored: const <LocalPostHighlight>[],
    );
  }
  final blockTexts = <int, String>{};
  for (var i = 0; i < content.blocks.length; i++) {
    final block = content.blocks[i];
    if (block is TextBlock) {
      blockTexts[i] = textBlockRawPlainText(block);
    }
  }

  final byBlock = <int, List<AnchoredHighlight>>{};
  final unanchored = <LocalPostHighlight>[];

  for (final hl in highlights) {
    final resolved = reanchorHighlightInBlocks(blockTexts, hl);
    if (resolved.isAnchored) {
      byBlock
          .putIfAbsent(resolved.blockIndex!, () => <AnchoredHighlight>[])
          .add(resolved);
    } else {
      unanchored.add(hl);
    }
  }

  for (final list in byBlock.values) {
    list.sort((a, b) {
      final byStart = a.startOffset!.compareTo(b.startOffset!);
      if (byStart != 0) return byStart;
      final byEnd = a.endOffset!.compareTo(b.endOffset!);
      if (byEnd != 0) return byEnd;
      return a.highlight.createdAt.compareTo(b.highlight.createdAt);
    });
  }

  return (byBlock: byBlock, unanchored: unanchored);
}
