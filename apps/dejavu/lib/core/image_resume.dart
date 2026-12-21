import 'dart:io';

import 'package:dio/dio.dart';

/// A validator is kept only for the lifetime of one transfer, never in a
/// diagnostic, cache index or subsequent request to a different resource.
final class ImageResume {
  ImageResume._(this.uri, this._etag, this.total, this.offset);

  final Uri uri;
  final String _etag;
  final int total, offset;

  static final _strong = RegExp(r'^"[\x21\x23-\x7e\x80-\xff]*"$');

  static ImageResume? from(
    Response<ResponseBody> response,
    int? total,
    int bytes,
  ) {
    if (response.statusCode != 200 ||
        total == null ||
        bytes <= 0 ||
        bytes >= total) {
      return null;
    }
    final headers = response.headers;
    final tags = headers[HttpHeaders.etagHeader];
    if (tags == null || tags.length != 1) return null;
    final etag = tags.single;
    if (etag.length > 512 || !_strong.hasMatch(etag)) return null;
    final ranges = headers[HttpHeaders.acceptRangesHeader];
    if (ranges == null ||
        !ranges.any((v) => v.trim().toLowerCase() == 'bytes')) {
      return null;
    }
    return ImageResume._(response.requestOptions.uri, etag, total, bytes);
  }

  Map<String, String> get headers => {
    HttpHeaders.rangeHeader: 'bytes=$offset-',
    HttpHeaders.ifRangeHeader: _etag,
  };

  bool accepts(Response<ResponseBody> response) {
    if (response.requestOptions.uri != uri || response.statusCode != 206) {
      return false;
    }
    final h = response.headers;
    bool matches(String key, String value, {bool optional = false}) {
      final values = h[key];
      return values == null
          ? optional
          : values.length == 1 && values.single == value;
    }

    return matches(HttpHeaders.etagHeader, _etag) &&
        matches(
          HttpHeaders.contentRangeHeader,
          'bytes $offset-${total - 1}/$total',
        ) &&
        matches(
          HttpHeaders.contentLengthHeader,
          '${total - offset}',
          optional: true,
        ) &&
        matches(HttpHeaders.contentEncodingHeader, 'identity', optional: true);
  }
}
