import 'dart:ui';

import 'timing.dart';

/// Coordinates refer to the oriented input. Gallery and AI use only originals.
class OcrLine {
  const OcrLine({
    required this.original,
    required this.rect,
    required this.edges,
    this.correction,
    this.confidence = 1,
  });

  final String original;
  final Rect rect;
  final List<double> edges;
  final double confidence;
  final String? correction;
  String get text => correction ?? original;

  OcrLine edit(String? value) => OcrLine(
    original: original,
    rect: rect,
    edges: edges,
    confidence: confidence,
    correction: value == original ? null : value,
  );

  factory OcrLine._fromMetadata(
    Map<String, dynamic> json,
    String text,
    String? correction,
  ) {
    final edges = (json['x'] as List)
        .cast<num>()
        .map((v) => v.toDouble())
        .toList();
    if (text.isEmpty || text.runes.length + 1 != edges.length) {
      throw const FormatException();
    }
    return OcrLine(
      original: text,
      edges: edges,
      rect: Rect.fromLTRB(
        edges.first,
        (json['t'] as num).toDouble(),
        edges.last,
        (json['b'] as num).toDouble(),
      ),
      confidence: (json['p'] as num).toDouble(),
      correction: correction,
    );
  }
}

class OcrDocument {
  const OcrDocument({
    required this.width,
    required this.height,
    required this.lines,
    this.timing,
  });
  final int width, height;
  final List<OcrLine> lines;
  final OcrRunTiming? timing;
  bool get corrected => lines.any((l) => l.correction != null);
  String get text => _display(original: false);
  String get originalText => _display(original: true);

  // A logo, byline or row of counters can be split across many detections.
  // Only reflow the display, leaving OCR line numbers stable for AI evidence.
  String separator(Rect last, Rect next) {
    final sameRow =
        (next.center.dy - last.center.dy).abs() < last.height * .5 &&
        next.left > last.center.dx;
    if (sameRow) return ' ';
    final alignedColumn =
        last.right >= width * .72 &&
        last.left <= width * .25 &&
        (next.left - last.left).abs() <= last.height;
    if ((!alignedColumn &&
            (last.width < width * .72 || next.left > width * .18)) ||
        next.top < last.bottom ||
        next.top - last.bottom > last.height * .85 ||
        (next.height - last.height).abs() > last.height * .30) {
      return '\n';
    }
    return '';
  }

  String _display({required bool original}) {
    final out = StringBuffer();
    Rect? last;
    for (final line in lines) {
      final r = line.rect;
      if (last != null) out.write(separator(last, r));
      out.write(original ? line.original : line.text);
      last = r;
    }
    return out.toString();
  }

  // Store only geometry and UTF-16 ranges into the two SQLite strings.
  // Character edges, in contrast, are indexed by Unicode scalar value.
  Map<String, Object> get metadata {
    final rows = <Map<String, Object>>[];
    var start = 0, correctedStart = 0;
    Rect? last;
    for (final line in lines) {
      final gap = last == null ? 0 : separator(last, line.rect).length;
      start += gap;
      correctedStart += gap;
      rows.add({
        's0': start,
        's1': start + line.original.length,
        if (correctedStart != start || line.correction != null) ...{
          'c0': correctedStart,
          'c1': correctedStart + line.text.length,
        },
        'x': line.edges,
        't': line.rect.top,
        'b': line.rect.bottom,
        'p': line.confidence,
      });
      start += line.original.length;
      correctedStart += line.text.length;
      last = line.rect;
    }
    return {'version': 1, 'width': width, 'height': height, 'lines': rows};
  }

  factory OcrDocument.fromMetadata(
    Map<String, dynamic> metadata,
    String original,
    String? corrected,
  ) {
    if (metadata['version'] != 1) {
      throw const FormatException('Invalid OCR version');
    }
    final w = metadata['width'] as int, h = metadata['height'] as int;
    final lines = <OcrLine>[];
    for (final row
        in (metadata['lines'] as List).cast<Map<String, dynamic>>()) {
      final a = row['s0'] as int, b = row['s1'] as int;
      final raw = original.substring(a, b);
      final edit = corrected?.substring(
        (row['c0'] as int?) ?? a,
        (row['c1'] as int?) ?? b,
      );
      lines.add(OcrLine._fromMetadata(row, raw, edit == raw ? null : edit));
    }
    if (w < 1 ||
        h < 1 ||
        lines.any(
          (l) =>
              l.rect.isEmpty ||
              l.rect.left < 0 ||
              l.rect.top < 0 ||
              l.rect.right > w ||
              l.rect.bottom > h,
        )) {
      throw const FormatException();
    }
    final result = OcrDocument(width: w, height: h, lines: lines);
    if (result.originalText != original ||
        result.text != (corrected ?? original)) {
      throw const FormatException('Inconsistent OCR layout');
    }
    return result;
  }

  OcrDocument edit(Map<int, String>? changes) => OcrDocument(
    width: width,
    height: height,
    timing: timing,
    lines: [
      for (final (i, l) in lines.indexed)
        if (changes == null)
          l.edit(null)
        else if (changes.containsKey(i + 1))
          l.edit(changes[i + 1])
        else
          l,
    ],
  );
}

class OcrState {
  const OcrState({this.document, this.progress, this.error});
  final OcrDocument? document;
  final double? progress;
  final String? error;
}
