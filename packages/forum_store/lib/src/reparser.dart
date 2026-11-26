import 'package:forum_core/forum_core.dart';

final class ReparsedPost {
  const ReparsedPost({
    required this.content,
    required this.contentHash,
    this.editedAt,
    this.editNote,
    this.clientTag,
  });

  final Content content;
  final String contentHash;
  final DateTime? editedAt;
  final String? editNote;
  final String? clientTag;
}

/// Re-parses stored `raw_html` when [currentParserVersion] increments.
abstract interface class RawHtmlReparser {
  int get currentParserVersion;

  Future<ReparsedPost> reparse(String rawHtml);
}
