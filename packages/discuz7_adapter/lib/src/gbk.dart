import 'dart:io';

import 'package:enough_convert/enough_convert.dart';

const GbkCodec gbkCodec = GbkCodec(allowInvalid: true);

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

/// Encodes a form field value as GBK percent-encoded application/x-www-form-urlencoded.
String encodeGbkFormComponent(String value) {
  final bytes = gbkCodec.encode(value);
  final buffer = StringBuffer();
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
  return buffer.toString();
}

/// Encodes a map of key-value pairs into a GBK URL-encoded form body.
String encodeGbkFormBody(Map<String, String> fields) {
  return fields.entries
      .map(
        (e) =>
            '${encodeGbkFormComponent(e.key)}=${encodeGbkFormComponent(e.value)}',
      )
      .join('&');
}
