import 'dart:io';
import 'package:forum_core/forum_core.dart';

import 'http_timing.dart';

abstract interface class DiscuzNetworkObserver {
  void onTrace(DiscuzHttpTrace trace);
}

String _identity(String value) => value;

Uri redactTraceUri(Uri uri, {String Function(String) scrub = _identity}) {
  const numeric = {'fid', 'tid', 'pid', 'ptid', 'uid', 'page'};
  Map<String, String> query;
  try {
    query = {
      for (final e in uri.queryParameters.entries)
        DiagnosticText.redact(
          e.key,
        ): numeric.contains(e.key) && RegExp(r'^\d+$').hasMatch(e.value)
            ? scrub(e.value)
            : DiagnosticText.marker,
    };
  } on FormatException {
    // Legacy GBK query bytes need not be valid UTF-8.
    query = {'query': DiagnosticText.marker};
  }
  return uri
      .replace(
        userInfo: '',
        path: DiagnosticText.redact(scrub(uri.path)),
        queryParameters: query,
      )
      .removeFragment();
}

Map<String, String> redactSensitiveHeaders(
  Map<String, Object?> headers, {
  String Function(String) scrub = _identity,
}) => Map.unmodifiable({
  for (final e in headers.entries)
    scrub(e.key): scrub(_header(e.key.toLowerCase(), e.value)),
});

String _header(String name, Object? value) {
  final values = value is Iterable
      ? value.map((e) => e.toString())
      : [value.toString()];
  if (name == 'cookie' || name == 'set-cookie') {
    return values
        .expand((s) => name == 'cookie' ? s.split(';') : [s.split(';').first])
        .where((s) => s.contains('='))
        .map((s) => '${s.split('=').first.trim()} [REDACTED]')
        .join('; ');
  }
  if (!const {
    'content-type',
    'content-length',
    'content-encoding',
    'user-agent',
    'accept',
    'accept-encoding',
    'date',
  }.contains(name)) {
    return DiagnosticText.marker;
  }
  return DiagnosticText.preview(values.join(', '), maxBytes: 1024);
}

final class DiscuzHttpTrace {
  DiscuzHttpTrace({
    required this.id,
    required this.timestamp,
    required this.method,
    required Uri uri,
    required this.statusCode,
    required this.priority,
    required this.networkDurationMs,
    required this.parseDurationMs,
    required this.compressedBytes,
    required this.decodedBytes,
    required String? contentEncoding,
    required this.redirectCount,
    required this.pageGuardSummary,
    required Map<String, Object?> redactedRequestHeaders,
    required Map<String, Object?> redactedResponseHeaders,
    required String htmlSnippet,
    String? errorMessage,
    String Function(String) scrub = _identity,
    this.timing,
    this.isSwr = false,
    required this.isDebugProbe,
  }) : uri = redactTraceUri(uri, scrub: scrub),
       redactedRequestHeaders = redactSensitiveHeaders(
         redactedRequestHeaders,
         scrub: scrub,
       ),
       redactedResponseHeaders = redactSensitiveHeaders(
         redactedResponseHeaders,
         scrub: scrub,
       ),
       contentEncoding = contentEncoding == null
           ? null
           : DiagnosticText.preview(scrub(contentEncoding), maxBytes: 256),
       errorMessage = errorMessage == null
           ? null
           : DiagnosticText.preview(scrub(errorMessage)),
       htmlSnippet = uri.path.toLowerCase().endsWith('/logging.php')
           ? DiagnosticText.marker
           : DiagnosticText.preview(scrub(htmlSnippet));
  final String id, method, priority, pageGuardSummary, htmlSnippet;
  final Uri uri;
  final DateTime timestamp;
  final int statusCode,
      networkDurationMs,
      parseDurationMs,
      compressedBytes,
      decodedBytes,
      redirectCount;
  final String? contentEncoding, errorMessage;
  final Map<String, String> redactedRequestHeaders, redactedResponseHeaders;
  final bool isDebugProbe, isSwr;
  final HttpTiming? timing;
  String get redactedCurl {
    String quote(String word) => "'${word.replaceAll("'", "'\\''")}'";
    return [
      'curl',
      '-X',
      quote(method),
      for (final header in redactedRequestHeaders.entries) ...[
        '-H',
        quote('${header.key}: ${header.value}'),
      ],
      '--',
      quote(uri.toString()),
    ].join(' ');
  }

  Map<String, Object?> toJson({bool details = true}) => {
    'id': id,
    'time': timestamp.toIso8601String(),
    'method': method,
    'uri': uri.toString(),
    'status': statusCode,
    'priority': priority,
    'swr': isSwr,
    'networkMs': networkDurationMs,
    'transport': ?timing?.toJson(),
    'parseMs': parseDurationMs,
    'wireBytes': compressedBytes,
    'decodedBytes': decodedBytes,
    'encoding': contentEncoding,
    'redirects': redirectCount,
    'guard': pageGuardSummary,
    'error': errorMessage,
    if (details) ...{
      'requestHeaders': redactedRequestHeaders,
      'responseHeaders': redactedResponseHeaders,
      'html': htmlSnippet,
    },
  };
}

typedef DiscuzProbeResult = ({
  String summary,
  String pageGuardSummary,
  int statusCode,
  int compressedBytes,
  int decodedBytes,
  int? threadCount,
  int? postCount,
  int? validationErrors,
  String? memberId,
});

final class CookieMetadataSummary {
  CookieMetadataSummary(Cookie cookie, Uri uri)
    : name = cookie.name,
      domain = cookie.domain ?? uri.host,
      path = cookie.path ?? '/',
      expires = cookie.expires,
      httpOnly = cookie.httpOnly,
      secure = cookie.secure,
      valueLength = cookie.value.length,
      maskedPreview = cookie.value.length < 12
          ? '••••'
          : '${cookie.value.substring(0, 4)}••••${cookie.value.substring(cookie.value.length - 4)}';
  final String name, domain, path, maskedPreview;
  final DateTime? expires;
  final bool httpOnly, secure;
  final int valueLength;
  @override
  String toString() =>
      '$domain $path · $name · $maskedPreview ($valueLength) · expires $expires · HttpOnly $httpOnly · Secure $secure';
}
