import 'package:forum_core/forum_core.dart';

final class ReparsedPost {
  const ReparsedPost({
    required this.content,
    required this.contentHash,
    this.editedAt,
    this.editNote,
    this.clientTag,
    this.clientTagUrl,
  });

  final Content content;
  final String contentHash;
  final DateTime? editedAt;
  final String? editNote;
  final String? clientTag;
  final String? clientTagUrl;
}

/// Re-parses stored `raw_html` when [currentParserVersion] increments.
abstract interface class RawHtmlReparser {
  int get currentParserVersion;

  Future<ReparsedPost> reparse(String rawHtml);
}

/// Optional capability: reparses many floors in one call, so a page written
/// by an older parser costs one isolate hop instead of one per floor.
///
/// Must return exactly one result per input, in input order.
abstract interface class BatchRawHtmlReparser implements RawHtmlReparser {
  Future<List<ReparsedPost>> reparseAll(List<String> rawHtml);
}
