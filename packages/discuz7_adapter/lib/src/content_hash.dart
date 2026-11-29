import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:forum_core/forum_core.dart';

/// Computes a deterministic SHA-256 fingerprint over canonical content + edit metadata.
///
/// Immune to volatile HTML tokens such as `attachment.php?aid=...` or download counts.
String computePostContentHash(
  Content content, {
  DateTime? editedAt,
  String? clientTag,
}) {
  final payload = StringBuffer()
    ..write(ContentCodec.encode(Content(content.blocks.map(_forHash).toList())))
    ..write('\n')
    ..write(editedAt?.toUtc().toIso8601String() ?? '')
    ..write('\n')
    ..write(clientTag ?? '');
  return sha256.convert(utf8.encode(payload.toString())).toString();
}

Block _forHash(Block block) => switch (block) {
  FileBlock() => FileBlock(
    attachmentId: block.attachmentId,
    filename: block.filename,
    sizeBytes: block.sizeBytes,
    uploadedAt: block.uploadedAt,
    description: block.description,
  ),
  ImageBlock(attachmentId: final id?) => ImageBlock(
    url: _stableImageUrl(block.url, id),
    thumbUrl: block.thumbUrl == null
        ? null
        : _stableImageUrl(block.thumbUrl!, id),
    attachmentId: id,
    width: block.width,
    height: block.height,
  ),
  QuoteBlock() => QuoteBlock(
    block.blocks.map(_forHash).toList(),
    authorName: block.authorName,
    postId: block.postId,
    postedAt: block.postedAt,
    threadId: block.threadId,
  ),
  _ => block,
};

String _stableImageUrl(String url, String id) {
  final uri = Uri.tryParse(url);
  if (uri == null || !uri.path.endsWith('/attachment.php')) return url;
  try {
    final params = uri.queryParameters;
    if (!params.containsKey('aid')) return url;
    return uri.replace(queryParameters: {...params, 'aid': id}).toString();
  } on FormatException {
    return url;
  }
}
