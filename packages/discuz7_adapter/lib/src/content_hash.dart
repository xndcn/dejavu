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
    ..write(ContentCodec.encode(content))
    ..write('\n')
    ..write(editedAt?.toUtc().toIso8601String() ?? '')
    ..write('\n')
    ..write(clientTag ?? '');
  return sha256.convert(utf8.encode(payload.toString())).toString();
}
