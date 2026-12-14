import 'dart:async';
import 'dart:convert';

final class PartialJsonParseResult {
  const PartialJsonParseResult({
    this.value,
    this.isComplete = false,
    this.activeTopLevelKey,
    this.openStringField,
    this.closedTopLevelKeys = const {},
    this.closedArrayCounts = const {},
  });
  final Map<String, dynamic>? value;
  final bool isComplete;
  final String? activeTopLevelKey;

  /// Innermost field whose string (or string array element) is unfinished.
  final String? openStringField;
  final Set<String> closedTopLevelKeys;
  final Map<String, int> closedArrayCounts;
}

/// Also used by the strict decoder. Never insert delimiters or repair a
/// truncated escape here. Whitespace between JSON tokens is significant input.
String escapeJsonStringControls(String source) {
  final out = StringBuffer();
  var start = 0;
  var quoted = false;
  for (var i = 0; i < source.length; i++) {
    final code = source.codeUnitAt(i);
    if (quoted && code == 92) {
      i++;
    } else if (code == 34) {
      quoted = !quoted;
    } else if (quoted && code < 32) {
      out.write(source.substring(start, i));
      out.write(switch (code) {
        10 => r'\n',
        13 => r'\r',
        9 => r'\t',
        _ => r'\u00' + code.toRadixString(16).padLeft(2, '0'),
      });
      start = i + 1;
    }
  }
  if (start == 0) return source;
  out.write(source.substring(start));
  return out.toString();
}

/// Keep a stable prefix ending at a value or container opener. Pending keys,
/// colons, separators and incomplete scalars never advance that boundary.
PartialJsonParseResult parsePartialJsonObject(String raw) {
  final first = raw.indexOf('{');
  if (first < 0) return const PartialJsonParseResult();
  final source = escapeJsonStringControls(raw.substring(first));
  final stack = ['}'];
  final closed = <String>{};
  final counts = <String, int>{};
  String? key;
  String? field;
  var expectingKey = true;
  var stable = 1;
  var i = 1;
  var quote = '';

  void finishValue() {
    stable = i;
    if (stack.length == 1 && key != null) {
      closed.add(key!);
      key = null;
    } else if (stack.length == 2 && stack.last == ']') {
      counts[key!] = counts[key!]! + 1;
    }
  }

  try {
    while (i < source.length && stack.isNotEmpty) {
      final start = i;
      final c = source[i++];
      if (c.trim().isEmpty || c == ':') continue;
      if (c == ',') {
        expectingKey = stack.last == '}';
      } else if (c == '{' || c == '[') {
        if (stack.length == 1 && c == '[') counts[key!] = 0;
        stack.add(c == '{' ? '}' : ']');
        expectingKey = c == '{';
        stable = i;
      } else if (c == stack.last) {
        stack.removeLast();
        finishValue();
      } else if (c == '"') {
        var ended = false;
        while (i < source.length) {
          final ch = source[i++];
          if (ch == '"') {
            ended = true;
            break;
          }
          if (ch == r'\') {
            final width = i < source.length && source[i] == 'u' ? 5 : 1;
            if (i + width > source.length) {
              i--;
              break;
            }
            i += width;
          }
        }
        if (expectingKey) {
          if (!ended) break;
          field = jsonDecode(source.substring(start, i)) as String;
          if (stack.length == 1) key = field;
          expectingKey = false;
        } else if (ended) {
          finishValue();
        } else {
          stable = i;
          quote = '"';
          break;
        }
      } else {
        while (i < source.length && !',]} \t\r\n'.contains(source[i])) {
          i++;
        }
        final token = source.substring(start, i);
        try {
          final scalar = jsonDecode(token);
          // Numbers may still grow. Only mark them closed after a delimiter.
          if (scalar is num && i == source.length) {
            stable = i;
          } else {
            finishValue();
          }
        } on FormatException {
          break;
        }
      }
    }
    final candidate =
        source.substring(0, stable) + quote + stack.reversed.join();
    return PartialJsonParseResult(
      value: jsonDecode(candidate) as Map<String, dynamic>,
      isComplete: stack.isEmpty,
      activeTopLevelKey: key,
      openStringField: quote.isEmpty ? null : field,
      closedTopLevelKeys: Set.unmodifiable(closed),
      closedArrayCounts: Map.unmodifiable(counts),
    );
  } on FormatException {
    return const PartialJsonParseResult();
  } on TypeError {
    return const PartialJsonParseResult();
  }
}

/// Leading and trailing edge coalescing. The caller owns the decoder for one
/// request and must reset it on tool boundaries and in its finally block.
final class StructuredJsonStreamDecoder<T> {
  StructuredJsonStreamDecoder({
    required this.preview,
    required this.onPartial,
    this.fingerprint,
    this.interval = const Duration(milliseconds: 40),
    this.clock = DateTime.now,
  });

  final T? Function(PartialJsonParseResult) preview;
  final void Function(T) onPartial;
  final Object? Function(T)? fingerprint;
  final Duration interval;
  final DateTime Function() clock;
  final _buffer = StringBuffer();
  DateTime? _last;
  Object? _previous;
  Timer? _timer;
  bool _pending = false;

  void add(String delta) {
    if (delta.isEmpty) return;
    _buffer.write(delta);
    _pending = true;
    final remaining = _last == null
        ? Duration.zero
        : interval - clock().difference(_last!);
    if (remaining <= Duration.zero) {
      flush();
    } else {
      _timer ??= Timer(remaining, flush);
    }
  }

  void flush() {
    _timer?.cancel();
    _timer = null;
    if (!_pending) return;
    _last = clock();
    _pending = false;
    final parsed = parsePartialJsonObject(_buffer.toString());
    if (parsed.value == null) return;
    final next = preview(parsed);
    if (next == null) return;
    final id =
        fingerprint?.call(next) ??
        (next is Map || next is List ? jsonEncode(next) : next);
    if (_previous == id) return;
    _previous = id;
    onPartial(next);
  }

  Future<R> track<R>(Future<R> request) async {
    try {
      final result = await request;
      flush();
      return result;
    } finally {
      reset();
    }
  }

  void reset() {
    _timer?.cancel();
    _timer = null;
    _last = null;
    _previous = null;
    _pending = false;
    _buffer.clear();
  }
}
