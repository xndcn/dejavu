import 'favorites.dart';
import 'highlights.dart';

/// Input floor record pairing a saved [LocalPostNote] snapshot with its
/// sentence-level [LocalPostHighlight]s for M3-A Markdown export.
final class ThreadExportFloorEntry {
  const ThreadExportFloorEntry({
    required this.note,
    this.highlights = const <LocalPostHighlight>[],
  });

  final LocalPostNote note;
  final List<LocalPostHighlight> highlights;
}

/// Pure M3-A (no `==` mark syntax, plain indented sub-bullets) Markdown exporter
/// for a single thread's saved floor snapshots, floor-level annotations, and
/// multi-color sentence highlights.
abstract final class ThreadNotesMarkdownExporter {
  /// Generates the single canonical M3-A Markdown document for a thread.
  static String exportThread({
    required String threadId,
    required String threadTitle,
    required String boardName,
    required String sourceUrl,
    required List<ThreadExportFloorEntry> floors,
    DateTime? publishedAt,
    DateTime? exportedAt,
  }) {
    final sortedFloors = List<ThreadExportFloorEntry>.of(floors)
      ..sort((a, b) {
        final fa = a.note.floor ?? 1 << 20;
        final fb = b.note.floor ?? 1 << 20;
        if (fa != fb) return fa.compareTo(fb);
        return a.note.savedAt.compareTo(b.note.savedAt);
      });

    final totalHighlights = sortedFloors.fold<int>(
      0,
      (sum, entry) => sum + entry.highlights.length,
    );
    final effectivePublished =
        publishedAt ??
        (sortedFloors.isNotEmpty
            ? sortedFloors
                  .map((e) => e.note.postedAt)
                  .reduce((a, b) => a.isBefore(b) ? a : b)
            : (exportedAt ?? DateTime.now().toUtc()));
    final effectiveExported = exportedAt ?? DateTime.now().toUtc();

    final cleanTitle = _collapseSingleLine(
      threadTitle.isEmpty ? '主题 #$threadId' : threadTitle,
    );
    final cleanBoard = _collapseSingleLine(
      boardName.isEmpty ? '4D4Y' : boardName,
    );
    final cleanSource = _collapseSingleLine(sourceUrl);

    final out = StringBuffer()
      ..writeln('---')
      ..writeln('title: "${_escapeYamlDoubleQuoted(cleanTitle)}"')
      ..writeln('source: "${_escapeYamlDoubleQuoted(cleanSource)}"')
      ..writeln('forum: "4D4Y"')
      ..writeln('board: "${_escapeYamlDoubleQuoted(cleanBoard)}"')
      ..writeln('thread_id: "${_escapeYamlDoubleQuoted(threadId.trim())}"')
      ..writeln('published: ${_formatDateYmd(effectivePublished)}')
      ..writeln('exported: ${_formatDateYmd(effectiveExported)}')
      ..writeln('floors: ${sortedFloors.length}')
      ..writeln('highlights: $totalHighlights')
      ..writeln('tags:')
      ..writeln('  - 4d4y')
      ..writeln('  - ${_formatYamlScalarTag(cleanBoard)}')
      ..writeln('---')
      ..writeln()
      ..writeln('# $cleanTitle')
      ..writeln()
      ..writeln('> 来源：4D4Y · $cleanBoard · [原帖 #$threadId]($cleanSource)');

    for (final entry in sortedFloors) {
      final note = entry.note;
      final floorLabel = note.floor != null ? '#${note.floor}' : '#?';
      final author = _collapseSingleLine(
        note.authorName.isEmpty ? '匿名' : note.authorName,
      );
      final deletedTag = note.liveStatus == LocalPostNoteLiveStatus.deleted
          ? '（原楼已删 · 本机快照）'
          : '';
      out
        ..writeln()
        ..writeln(
          '### $floorLabel $author · ${_formatDateTimeYmdHm(note.postedAt)}$deletedTag',
        );

      final floorNote = note.noteText.trim();
      final orderedHighlights = List<LocalPostHighlight>.of(entry.highlights)
        ..sort((a, b) {
          final byBlock = a.blockIndex.compareTo(b.blockIndex);
          if (byBlock != 0) return byBlock;
          final byStart = a.startOffset.compareTo(b.startOffset);
          if (byStart != 0) return byStart;
          return a.createdAt.compareTo(b.createdAt);
        });

      if (floorNote.isNotEmpty) {
        out.writeln();
        _writeFloorNoteBlockquote(out, floorNote);
      }

      if (orderedHighlights.isNotEmpty) {
        out.writeln();
        for (final hl in orderedHighlights) {
          _writeHighlightBullet(out, hl);
        }
      } else {
        // Pure whole-floor bookmark (no sentence highlights): output full
        // plain-text snapshot as a standard Markdown blockquote.
        final snapshotText = note.plainText.trim();
        if (snapshotText.isNotEmpty) {
          out.writeln();
          _writePlainBlockquote(out, snapshotText);
        }
      }
    }

    return out.toString();
  }

  /// Generates a sanitized `.md` filename (`YYYY-MM-DD-<sanitized-title>.md`),
  /// stripping forbidden path characters and line breaks and truncating overly
  /// long titles cleanly.
  static String suggestedFileName({
    required String threadTitle,
    required String threadId,
    DateTime? exportedAt,
    int maxTitleChars = 48,
  }) {
    final date = _formatDateYmd(exportedAt ?? DateTime.now().toUtc());
    var sanitized = threadTitle
        .replaceAll(RegExp(r'[\r\n\t]+'), ' ')
        .replaceAll(RegExp(r'[/\\:*?"<>|]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    sanitized = sanitized.replaceAll(RegExp(r'^[.\s]+|[.\s]+$'), '');
    if (sanitized.isEmpty) {
      sanitized = 'thread-$threadId';
    } else if (sanitized.runes.length > maxTitleChars) {
      sanitized = String.fromCharCodes(
        sanitized.runes.take(maxTitleChars),
      ).trimRight();
      sanitized = sanitized.replaceAll(RegExp(r'[.\s]+$'), '');
      if (sanitized.isEmpty) sanitized = 'thread-$threadId';
    }
    return '$date-$sanitized.md';
  }

  static void _writeFloorNoteBlockquote(StringBuffer out, String noteText) {
    final lines = noteText.replaceAll('\r\n', '\n').split('\n');
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i].trimRight();
      if (i == 0) {
        out.writeln('> **整楼批注**：$line');
      } else if (line.isEmpty) {
        out.writeln('>');
      } else {
        out.writeln('> $line');
      }
    }
  }

  static void _writePlainBlockquote(StringBuffer out, String plainText) {
    final lines = plainText.replaceAll('\r\n', '\n').split('\n');
    for (final rawLine in lines) {
      final line = rawLine.trimRight();
      if (line.isEmpty) {
        out.writeln('>');
      } else {
        out.writeln('> $line');
      }
    }
  }

  static void _writeHighlightBullet(StringBuffer out, LocalPostHighlight hl) {
    final exactLines = hl.exactText
        .replaceAll('\r\n', '\n')
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();
    if (exactLines.isEmpty) return;

    out.writeln(
      '- ${hl.isAi ? '✦' : hl.color.markdownDot} ${exactLines.first}',
    );
    for (var i = 1; i < exactLines.length; i++) {
      out.writeln('  ${exactLines[i]}');
    }

    final note = hl.noteText.trim();
    if (note.isNotEmpty) {
      final noteLines = note.replaceAll('\r\n', '\n').split('\n');
      out.writeln(
        '  - ${hl.isAi ? '[AI 解读] ' : ''}${noteLines.first.trimRight()}',
      );
      for (var i = 1; i < noteLines.length; i++) {
        final line = noteLines[i].trimRight();
        if (line.isEmpty) {
          out.writeln();
        } else {
          out.writeln('    $line');
        }
      }
    }
  }

  static String _collapseSingleLine(String raw) =>
      raw.replaceAll(RegExp(r'[\r\n]+'), ' ').trim();

  static String _escapeYamlDoubleQuoted(String raw) => raw
      .replaceAll('\\', '\\\\')
      .replaceAll('"', '\\"')
      .replaceAll('\r', ' ')
      .replaceAll('\n', ' ');

  static String _formatYamlScalarTag(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '4d4y';
    // Quote tag only if it contains YAML-significant punctuation or spaces.
    final needsQuotes = RegExp(r'''[:#\[\]{},&*!|>'"%@`?]''').hasMatch(trimmed);
    if (!needsQuotes) return trimmed;
    return '"${_escapeYamlDoubleQuoted(trimmed)}"';
  }

  static String _formatDateYmd(DateTime dt) {
    final l = dt.toLocal();
    String p2(int n) => n.toString().padLeft(2, '0');
    return '${l.year}-${p2(l.month)}-${p2(l.day)}';
  }

  static String _formatDateTimeYmdHm(DateTime dt) {
    final l = dt.toLocal();
    String p2(int n) => n.toString().padLeft(2, '0');
    return '${l.year}-${p2(l.month)}-${p2(l.day)} ${p2(l.hour)}:${p2(l.minute)}';
  }
}
