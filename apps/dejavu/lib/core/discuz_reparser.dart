import 'dart:isolate';

import 'package:discuz7_adapter/discuz7_adapter.dart';
import 'package:forum_store/forum_store.dart';

/// Production [RawHtmlReparser] offloading Discuz HTML parsing into an Isolate.
class DiscuzIsolateReparser implements RawHtmlReparser {
  const DiscuzIsolateReparser({this.useIsolate = true});

  final bool useIsolate;

  @override
  int get currentParserVersion => DiscuzContentParser.currentParserVersion;

  @override
  Future<ReparsedPost> reparse(String rawHtml) {
    return useIsolate
        ? Isolate.run(() => _parseSync(rawHtml))
        : Future<ReparsedPost>.value(_parseSync(rawHtml));
  }

  static ReparsedPost _parseSync(String rawHtml) {
    final parsed = DiscuzContentParser.parseRawHtml(rawHtml);
    final hash = computePostContentHash(
      parsed.content,
      editedAt: parsed.editedAt,
      clientTag: parsed.clientTag,
    );
    return ReparsedPost(
      content: parsed.content,
      contentHash: hash,
      editedAt: parsed.editedAt,
      editNote: parsed.editNote,
      clientTag: parsed.clientTag,
      clientTagUrl: parsed.clientTagUrl,
    );
  }
}
