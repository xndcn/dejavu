import 'dart:convert';

/// Preserve query order/escaping and signed URLs. Fragments never identify
/// the bytes the HTTP server returns.
String normalizeImageUrl(String url) =>
    Uri.parse(url).removeFragment().toString();

String forumImageKey(String url) {
  // Stable 64-bit FNV-1a. Split the signed VM integer when rendering hex.
  var hash = 0xcbf29ce484222325;
  for (final unit in utf8.encode(normalizeImageUrl(url))) {
    hash = (hash ^ unit) * 0x100000001b3;
  }
  final high = (hash >>> 32).toRadixString(16).padLeft(8, '0');
  final low = (hash & 0xffffffff).toRadixString(16).padLeft(8, '0');
  return '$high$low';
}
