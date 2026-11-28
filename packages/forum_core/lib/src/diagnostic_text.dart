import 'dart:convert';

abstract interface class DiagnosticRecording {
  bool get recording;

  /// Masks application-specific credentials without disclosing them to adapters.
  String redactKnownSecrets(String text);
}

bool captureDiagnostics(Object? observer) =>
    observer != null &&
    (observer is! DiagnosticRecording || observer.recording);

/// Shared credential scrubber for diagnostic surfaces in both pure Dart stacks.
abstract final class DiagnosticText {
  static const marker = '[REDACTED]';
  static final _credential = RegExp(
    r'''(?:["']?(authorization|proxy-authorization|x-api-key|api[_-]?key|password|formhash|answer|cdb_auth|access_token|set-cookie|cookie)["']?\s*[:=]\s*)(?:"[^"]*"|'[^']*'|(?:Bearer\s+|Basic\s+)?[^\s&;,<>"']+)''',
    caseSensitive: false,
  );
  static final _token = RegExp(
    r'''(?:\bBearer\s+[^\s,;"'<>]+|sk-[a-z0-9_*….\-]+)''',
    caseSensitive: false,
  );
  static final _cookie = RegExp(
    r'''\b(?:set-cookie|cookie)\s*:\s*[^\r\n]+''',
    caseSensitive: false,
  );
  static String redact(String input, {String secret = ''}) =>
      (secret.isEmpty ? input : input.replaceAll(secret, marker))
          .replaceAll(_cookie, marker)
          .replaceAllMapped(
            _credential,
            (m) => m[0]!.startsWith('"') && m[0]!.contains(RegExp(r'"\s*:'))
                ? '"${m[1]}":"[REDACTED]"'
                : marker,
          )
          .replaceAll(_token, marker);

  static String preview(String text, {int maxBytes = 65536}) {
    final safe = redact(text);
    if (safe.length * 3 <= maxBytes) return safe;
    final bytes = utf8.encode(
      safe.substring(0, safe.length.clamp(0, maxBytes)),
    );
    if (bytes.length <= maxBytes) return utf8.decode(bytes);
    var end = maxBytes;
    while (end > 0 && bytes[end] & 0xc0 == 0x80) {
      end--;
    }
    return utf8.decode(bytes.sublist(0, end));
  }
}
