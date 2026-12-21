import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';

/// Comparable only within this isolate. Neither addresses nor server-supplied
/// entity tags are retained or emitted. Keep the two namespaces separate.
final _key = () {
  final random = Random.secure();
  return Hmac(sha256, List.generate(32, (_) => random.nextInt(256)));
}();

String _alias(int domain, List<int> bytes) =>
    _key.convert([domain, ...bytes]).toString().substring(0, 12);

String peerAlias(InternetAddress address) => _alias(0, address.rawAddress);

/// Public datacenter code and cache facts only. Never keep the request ID,
/// free-form Server-Timing descriptions, or unknown header values.
final class CloudflareEvidence {
  CloudflareEvidence._(
    this.pop,
    this.cacheStatus,
    this.ageSeconds,
    this.edgeMs,
    this.originMs,
  );

  final String? pop, cacheStatus;
  final int? ageSeconds;
  final num? edgeMs, originMs;

  static final _ray = RegExp(r'^[0-9a-fA-F]{16}-([A-Za-z]{3})$');
  static final _age = RegExp(r'^[0-9]{1,10}$');
  static final _cacheDescription = RegExp(
    r'^cfCacheStatus;desc="[A-Z_/]{1,16}"\s*,',
    caseSensitive: false,
  );
  static final _metric = RegExp(
    r'^(cfEdge|cfOrigin)\s*;\s*dur=([0-9]{1,7}(?:\.[0-9]{1,3})?)$',
    caseSensitive: false,
  );
  static const _statuses = {
    'HIT',
    'MISS',
    'EXPIRED',
    'STALE',
    'BYPASS',
    'REVALIDATED',
    'UPDATING',
    'DYNAMIC',
    'NONE',
    'UNKNOWN',
    'NONE/UNKNOWN',
  };

  static CloudflareEvidence? parse(Map<String, List<String>> headers) {
    String? single(String name) {
      final values = headers[name];
      if (values == null || values.length != 1 || values.single.length > 64) {
        return null;
      }
      return values.single.trim();
    }

    final ray = single('cf-ray');
    final pop = ray == null
        ? null
        : _ray.firstMatch(ray)?.group(1)?.toUpperCase();
    if (pop == null && single('server')?.toLowerCase() != 'cloudflare') {
      return null;
    }
    final status = single('cf-cache-status')?.toUpperCase();
    final age = single('age');
    num? edge, origin;
    for (final line in (headers['server-timing'] ?? const <String>[]).take(8)) {
      if (line.length > 1024) continue;
      // Some clients combine both Server-Timing lines. Ignore arbitrary
      // quoted descriptions, including embedded commas and fake metrics.
      final metrics = line.replaceFirst(_cacheDescription, '');
      if (metrics.contains('"')) continue;
      for (final part in metrics.split(',')) {
        final match = _metric.firstMatch(part.trim());
        if (match == null) continue;
        final duration = num.tryParse(match.group(2)!);
        if (match.group(1)!.toLowerCase() == 'cfedge') {
          edge ??= duration;
        } else {
          origin ??= duration;
        }
      }
    }
    return CloudflareEvidence._(
      pop,
      _statuses.contains(status) ? status : null,
      age != null && _age.hasMatch(age) ? int.tryParse(age) : null,
      edge,
      origin,
    );
  }

  String get summary => [
    'Cloudflare',
    ?pop,
    ?cacheStatus,
    if (ageSeconds != null) 'Age $ageSeconds s',
    if (edgeMs != null) 'cfEdge $edgeMs ms',
    if (originMs != null) 'cfOrigin $originMs ms',
  ].join(' · ');

  Map<String, Object?> toJson() => {
    'provider': 'cloudflare',
    'pop': ?pop,
    'cacheStatus': ?cacheStatus,
    'ageSeconds': ?ageSeconds,
    'cfEdgeMs': ?edgeMs,
    'cfOriginMs': ?originMs,
  };
}

/// Only allow-listed categories. A server advertising ranges may still ignore
/// Range on a later GET. No probe or additional header is sent.
final class ResponseEvidence {
  ResponseEvidence._(
    this.acceptRanges,
    this.etagKind,
    this._tag,
    this.hasLastModified,
    this.rangeRequested,
    this.httpVersion,
    this.cdn,
  );

  final CloudflareEvidence? cdn;
  final String acceptRanges, etagKind;
  final String? _tag, httpVersion;
  final bool hasLastModified, rangeRequested;

  static final _etag = RegExp(r'^(W/)?"[\x21\x23-\x7e\x80-\xff]*"$');

  factory ResponseEvidence.fromHeaders(
    Map<String, List<String>> headers, {
    required bool rangeRequested,
    Object? httpVersion,
  }) {
    final ranges = headers[HttpHeaders.acceptRangesHeader];
    final tokens = ranges
        ?.expand((s) => s.toLowerCase().split(','))
        .map((s) => s.trim());
    final support = tokens == null
        ? 'absent'
        : tokens.contains('bytes')
        ? 'bytes'
        : tokens.contains('none')
        ? 'none'
        : 'other';
    final tags = headers[HttpHeaders.etagHeader];
    final tag = tags?.length == 1 ? tags!.single.trim() : null;
    final kind = tags == null
        ? 'absent'
        : tag == null || tag.length > 512 || !_etag.hasMatch(tag)
        ? 'invalid'
        : tag.startsWith('W/')
        ? 'weak'
        : 'strong';
    return ResponseEvidence._(
      support,
      kind,
      kind == 'strong' ? _alias(1, utf8.encode(tag!)) : null,
      headers.containsKey(HttpHeaders.lastModifiedHeader),
      rangeRequested,
      switch (httpVersion) {
        '1.0' || '1.1' || '2' || '2.0' || '3' => httpVersion as String,
        _ => null,
      },
      CloudflareEvidence.parse(headers),
    );
  }

  String get summary => [
    if (acceptRanges == 'bytes') '声明支持分段',
    if (etagKind == 'strong') '强 ETag',
    if (etagKind == 'weak') '弱 ETag',
  ].join(' · ');

  bool? sameStrongTag(ResponseEvidence? previous) =>
      previous?._tag == null || _tag == null ? null : _tag == previous!._tag;

  Map<String, Object?> toJson() => {
    'httpVersion': ?httpVersion,
    'cdn': ?cdn?.toJson(),
    'rangeRequested': rangeRequested,
    'acceptRanges': acceptRanges,
    'etagKind': etagKind,
    'hasLastModified': hasLastModified,
  };
}

/// At most four longest data waits. A terminal receive timeout has no
/// following chunk, so it needs to be recorded separately from chunk gaps.
final class TransferStalls {
  static const thresholdMs = 1000;
  final _longest = <({int start, int duration, int bytes, bool timeout})>[];
  int count = 0, totalMs = 0;
  void record(int? start, int end, int bytes, {bool timeout = false}) {
    if (start == null || end - start < thresholdMs) return;
    final duration = end - start;
    count++;
    totalMs += duration;
    if (_longest.length == 4 && duration <= _longest.last.duration) return;
    _longest.add((
      start: start,
      duration: duration,
      bytes: bytes,
      timeout: timeout,
    ));
    _longest.sort((a, b) => b.duration.compareTo(a.duration));
    if (_longest.length > 4) _longest.removeLast();
  }

  String get summary => count == 0
      ? ''
      : '停顿 $count 次 · 最长 ${_longest.first.duration} ms（${_longest.first.bytes} B 后）';

  Map<String, Object?> toJson() => {
    if (count > 0)
      'stalls': {
        'thresholdMs': thresholdMs,
        'count': count,
        'totalMs': totalMs,
        'longest': [
          for (final s in _longest)
            {
              'startOffsetMs': s.start,
              'afterBytes': s.bytes,
              'durationMs': s.duration,
              'endedBy': s.timeout ? 'receiveTimeout' : 'data',
            },
        ],
      },
  };
}
