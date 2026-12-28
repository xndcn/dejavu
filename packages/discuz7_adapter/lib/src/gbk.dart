import 'dart:io';

import 'package:enough_convert/enough_convert.dart';

const GbkCodec gbkCodec = GbkCodec(allowInvalid: true);

/// Compatibility inspection result for text destined for a GBK Discuz! 7.2 form.
final class GbkCompatibilityReport {
  const GbkCompatibilityReport({
    required this.bmpNonGbkChars,
    required this.astralChars,
  });

  /// Non-GBK characters in the Basic Multilingual Plane (`U+0000..U+FFFF`),
  /// e.g. `⬆️` (`U+2B06`, `U+FE0F`). Discuz! 7.2 preserves these cleanly when
  /// submitted as 5-digit decimal entities (`&#11014;`).
  final List<String> bmpNonGbkChars;

  /// Non-BMP astral characters (`U+10000..U+10FFFF`, e.g. `😂`, `🚀`) whose
  /// 6-digit numeric entities get double-escaped by Discuz! 7.2
  /// (`&amp;#128514;`). The website shows them as codes; [restoreEscapedEmoji]
  /// brings them back here.
  final List<String> astralChars;

  bool get hasBmpNonGbk => bmpNonGbkChars.isNotEmpty;
  bool get hasAstralEmoji => astralChars.isNotEmpty;
  int get astralCount => astralChars.length;
}

/// Returns true if [rune] can be encoded losslessly into GBK without
/// falling back to a replacement sequence.
///
/// Note: `enough_convert`'s `GbkEncoder` substitutes unmapped runes with a
/// fallback glyph instead of throwing, so we verify lossless round-tripping
/// (`decode(encode(ch)) == ch`) to determine true GBK encodability.
bool canEncodeRuneInGbk(int rune) {
  if (rune <= 0x7F) return true;
  if (rune > 0xFFFF) return false;
  final ch = String.fromCharCode(rune);
  final encoded = gbkCodec.encode(ch);
  if (encoded.isEmpty) return false;
  return gbkCodec.decode(encoded) == ch;
}

/// Inspects [text] for GBK compatibility, distinguishing safe BMP non-GBK
/// characters from astral 4-byte emoji that Discuz! 7.2 corrupts.
GbkCompatibilityReport inspectGbkCompatibility(String text) {
  final bmp = <String>[];
  final astral = <String>[];
  final seenBmp = <String>{};
  final seenAstral = <String>{};
  for (final rune in text.runes) {
    if (rune > 0xFFFF) {
      final ch = String.fromCharCode(rune);
      if (seenAstral.add(ch)) {
        astral.add(ch);
      }
      continue;
    }
    if (rune <= 0x7F) continue;
    if (!canEncodeRuneInGbk(rune)) {
      final ch = String.fromCharCode(rune);
      if (seenBmp.add(ch)) {
        bmp.add(ch);
      }
    }
  }
  return GbkCompatibilityReport(
    bmpNonGbkChars: List<String>.unmodifiable(bmp),
    astralChars: List<String>.unmodifiable(astral),
  );
}

/// Strips astral 4-byte characters (e.g. `😂`) or replaces common emoji with
/// optional text fallbacks so Discuz! 7.2 does not double-escape them.
String stripAstralEmoji(String text, {String replacement = ''}) {
  final buffer = StringBuffer();
  for (final rune in text.runes) {
    if (rune > 0xFFFF) {
      if (replacement.isNotEmpty) buffer.write(replacement);
    } else if (rune == 0x200D) {
      // Zero-width joiner left orphaned after removing astral emoji sequences.
      continue;
    } else {
      buffer.writeCharCode(rune);
    }
  }
  return buffer.toString();
}

final _escapedAstral = RegExp(r'&amp;#(?:(\d{5,7})|[xX]([0-9a-fA-F]{5,6}));');

/// Discuz! 7.2 keeps numeric entities of up to five digits and escapes longer
/// ones again, so a posted 😂 comes back as `&amp;#128514;`. Restores those
/// before HTML parsing. Text that spells out such an entity cannot be told
/// apart, just as the forum itself renders `&#11014;`.
String restoreEscapedEmoji(String html) =>
    html.replaceAllMapped(_escapedAstral, (match) {
      final decimal = match[1];
      final rune = decimal != null
          ? int.parse(decimal)
          : int.parse(match[2]!, radix: 16);
      return rune > 0xFFFF && rune <= 0x10FFFF
          ? String.fromCharCode(rune)
          : match[0]!;
    });

/// Decodes an unzipped forum page.
String decodeForumHtml(List<int> payload) =>
    restoreEscapedEmoji(gbkCodec.decode(payload));

/// Returns true if [bytes] start with the standard GZIP magic header (0x1f 0x8b).
bool isGzipBytes(List<int> bytes) =>
    bytes.length >= 2 && bytes[0] == 0x1f && bytes[1] == 0x8b;

/// Decompresses gzip once if needed, then decodes GBK bytes into UTF-16 Dart string.
String decodeGbkResponse(List<int> rawBytes, {String? contentEncoding}) {
  final shouldGunzip =
      isGzipBytes(rawBytes) ||
      ((contentEncoding ?? '').toLowerCase().contains('gzip') &&
          isGzipBytes(rawBytes));
  final payload = shouldGunzip ? gzip.decode(rawBytes) : rawBytes;
  return gbkCodec.decode(payload);
}

void _appendPercentEncodedBytes(List<int> bytes, StringBuffer buffer) {
  for (final byte in bytes) {
    final isUnreserved =
        (byte >= 0x30 && byte <= 0x39) ||
        (byte >= 0x41 && byte <= 0x5A) ||
        (byte >= 0x61 && byte <= 0x7A) ||
        byte == 0x2D ||
        byte == 0x5F ||
        byte == 0x2E ||
        byte == 0x7E;
    if (isUnreserved) {
      buffer.writeCharCode(byte);
    } else if (byte == 0x20) {
      buffer.write('+');
    } else {
      buffer
        ..write('%')
        ..write(byte.toRadixString(16).toUpperCase().padLeft(2, '0'));
    }
  }
}

/// Encodes a form field value as GBK percent-encoded application/x-www-form-urlencoded.
String encodeGbkFormComponent(String value) {
  final bytes = gbkCodec.encode(value);
  final buffer = StringBuffer();
  _appendPercentEncodedBytes(bytes, buffer);
  return buffer.toString();
}

/// Encodes [value] for GBK form submission while converting non-GBK Unicode
/// characters into decimal numeric entities (`&#<codePoint>;`) just like
/// standard desktop browsers do on `accept-charset="gbk"` forms, preventing
/// BMP symbols such as `⬆️` or Japanese kana from degrading into `?`.
String encodeGbkFormComponentPreservingBmpEntities(String value) {
  final buffer = StringBuffer();
  for (final rune in value.runes) {
    if (rune <= 0x7F) {
      _appendPercentEncodedBytes(<int>[rune], buffer);
      continue;
    }
    if (rune <= 0xFFFF) {
      final ch = String.fromCharCode(rune);
      final encoded = gbkCodec.encode(ch);
      if (encoded.isNotEmpty && gbkCodec.decode(encoded) == ch) {
        _appendPercentEncodedBytes(encoded, buffer);
        continue;
      }
    }
    final entity = '&#$rune;';
    _appendPercentEncodedBytes(entity.codeUnits, buffer);
  }
  return buffer.toString();
}

/// Encodes a map of key-value pairs into a GBK URL-encoded form body.
String encodeGbkFormBody(
  Map<String, String> fields, {
  bool preserveBmpEntities = false,
}) {
  final encodeValue = preserveBmpEntities
      ? encodeGbkFormComponentPreservingBmpEntities
      : encodeGbkFormComponent;
  return fields.entries
      .map((e) => '${encodeGbkFormComponent(e.key)}=${encodeValue(e.value)}')
      .join('&');
}

/// Encodes ordered form field entries (allowing repeated keys such as
/// `attachdel[]`) as GBK URL-encoded form body.
String encodeGbkFormEntries(
  Iterable<MapEntry<String, String>> entries, {
  bool preserveBmpEntities = false,
}) {
  final encodeValue = preserveBmpEntities
      ? encodeGbkFormComponentPreservingBmpEntities
      : encodeGbkFormComponent;
  return entries
      .map((e) => '${encodeGbkFormComponent(e.key)}=${encodeValue(e.value)}')
      .join('&');
}
