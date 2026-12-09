import 'content.dart';

/// Validates canonical Content IR invariants. Returns an empty list if valid.
List<String> validateContent(Content content) {
  final issues = <String>[];
  _validateBlocks(content.blocks, issues, quoteDepth: 0, path: 'b');
  return List<String>.unmodifiable(issues);
}

extension ContentValidation on Content {
  List<String> validate() => validateContent(this);
}

void _validateBlocks(
  List<Block> blocks,
  List<String> issues, {
  required int quoteDepth,
  required String path,
}) {
  for (var i = 0; i < blocks.length; i++) {
    final block = blocks[i];
    final loc = '$path[$i]';
    switch (block) {
      case TextBlock(:final inlines, :final heading, :final list):
        if (inlines.isEmpty) {
          issues.add('$loc: empty TextBlock');
          break;
        }
        if (heading < 0 || heading > 3) {
          issues.add('$loc: invalid heading $heading');
        }
        if (list != null && (list.level < 0 || list.level > 5)) {
          issues.add('$loc: invalid list level ${list.level}');
        }
        _validateInlines(inlines, issues, loc);
      case ImageBlock(:final url, :final thumbUrl):
        if (!_hasValidImageUrlScheme(url)) {
          issues.add('$loc: invalid image url "$url"');
        }
        if (thumbUrl != null && !_hasValidImageUrlScheme(thumbUrl)) {
          issues.add('$loc: invalid image thumbUrl "$thumbUrl"');
        }
      case QuoteBlock(:final blocks):
        if (quoteDepth >= 2) {
          issues.add('$loc: QuoteBlock nesting exceeds 2');
        }
        if (blocks.isEmpty) {
          issues.add('$loc: empty QuoteBlock');
        } else {
          _validateBlocks(
            blocks,
            issues,
            quoteDepth: quoteDepth + 1,
            path: '$loc.b',
          );
        }
      case CodeBlock(:final code):
        if (code.contains('\r')) {
          issues.add('$loc: CodeBlock contains CR');
        }
      case FileBlock():
        if (block.attachmentId.isEmpty || block.filename.isEmpty) {
          issues.add('$loc: FileBlock missing attachmentId or filename');
        }
        if (block.downloadUrl case final url?) {
          if (!_hasValidUrlScheme(url) || Uri.parse(url).host.isEmpty) {
            issues.add('$loc: invalid file downloadUrl');
          }
        }
        if ((block.sizeBytes ?? 0) < 0) issues.add('$loc: negative sizeBytes');
        if ((block.downloadCount ?? 0) < 0) {
          issues.add('$loc: negative downloadCount');
        }
      case EmbedBlock(:final url, :final thumbnailUrl):
        if (!_hasValidUrlScheme(url)) {
          issues.add('$loc: invalid embed url "$url"');
        }
        if (thumbnailUrl != null && !_hasValidUrlScheme(thumbnailUrl)) {
          issues.add('$loc: invalid embed thumbnailUrl "$thumbnailUrl"');
        }
      case NoticeBlock(:final text):
        if (text.trim().isEmpty) {
          issues.add('$loc: empty NoticeBlock');
        }
      case FallbackBlock(:final source):
        if (source.isEmpty) {
          issues.add('$loc: FallbackBlock empty source');
        }
    }
  }
}

void _validateInlines(List<Inline> inlines, List<String> issues, String loc) {
  for (var i = 0; i < inlines.length; i++) {
    final inline = inlines[i];
    final itemLoc = '$loc.i[$i]';
    switch (inline) {
      case TextRun(:final text, :final marks, :final href):
        if (text.isEmpty) {
          issues.add('$itemLoc: empty TextRun');
        }
        if (marks & ~Marks.all != 0) {
          issues.add('$itemLoc: invalid marks bitmask $marks');
        }
        if (text.contains('\r') ||
            text.contains('\u00A0') ||
            text.contains('\t')) {
          issues.add('$itemLoc: unnormalized whitespace in TextRun');
        }
        if (text.contains('  ')) {
          issues.add('$itemLoc: consecutive spaces in TextRun');
        }
        if (text.contains('\n\n')) {
          issues.add('$itemLoc: double newline inside TextBlock');
        }
        if (href != null && !_hasValidUrlScheme(href)) {
          issues.add('$itemLoc: invalid href "$href"');
        }
        if (i > 0) {
          final prev = inlines[i - 1];
          if (prev is TextRun && prev.hasSameStyleAs(inline)) {
            issues.add('$itemLoc: adjacent TextRuns with identical style');
          }
        }
      case EmojiInline(:final code, :final url):
        if (code.isEmpty) {
          issues.add('$itemLoc: empty EmojiInline code');
        }
        if (url != null && !_hasValidUrlScheme(url)) {
          issues.add('$itemLoc: invalid emoji url "$url"');
        }
      case PostRefInline(:final postId, :final label):
        if (postId.isEmpty || label.isEmpty) {
          issues.add('$itemLoc: empty PostRefInline postId or label');
        }
      case MentionInline(:final userId, :final name):
        if (userId.isEmpty || name.isEmpty) {
          issues.add('$itemLoc: empty MentionInline userId or name');
        }
      case FallbackInline(:final source):
        if (source.isEmpty) {
          issues.add('$itemLoc: empty FallbackInline source');
        }
    }
  }

  final first = inlines.first;
  if (first is TextRun && _startsWithWhitespace(first.text)) {
    issues.add('$loc: TextBlock starts with whitespace');
  }
  final last = inlines.last;
  if (last is TextRun && _endsWithWhitespace(last.text)) {
    issues.add('$loc: TextBlock ends with whitespace');
  }
}

bool _startsWithWhitespace(String text) =>
    text.isNotEmpty && (text.startsWith(' ') || text.startsWith('\n'));

bool _endsWithWhitespace(String text) =>
    text.isNotEmpty && (text.endsWith(' ') || text.endsWith('\n'));

bool _hasValidUrlScheme(String raw) {
  final uri = Uri.tryParse(raw);
  if (uri == null || uri.scheme.isEmpty) return false;
  return uri.scheme == 'http' || uri.scheme == 'https';
}

bool _hasValidImageUrlScheme(String raw) {
  final uri = Uri.tryParse(raw);
  if (uri == null || uri.scheme.isEmpty) return false;
  return uri.scheme == 'http' || uri.scheme == 'https' || uri.scheme == 'file';
}
