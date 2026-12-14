import 'dart:convert';
import 'dart:io';

import 'package:forum_core/forum_core.dart';

import 'snapshot.dart';

/// Only the latest observed revision exists. Exclude a post when its last
/// edit is outside the window rather than replaying a later revision early.
final class ForumCapture {
  ForumCapture({required this.from, required this.until}) {
    if (!from.isUtc || !until.isUtc || !from.isBefore(until)) {
      throw const FormatException('Invalid UTC capture window');
    }
  }

  final DateTime from, until;
  final _threads = <String, Map<String, Object?>>{};
  int laterEdits = 0;
  int missingTime = 0;
  int postCount = 0;
  int get threadCount => _threads.length;

  /// Encode only public post fields projected from the parsed IR. In
  /// particular, never serialize rawHtml, form state or author sidebars.
  void add(ThreadSummary summary, Iterable<ThreadPage> pages) {
    final byId = <String, Map<String, Object?>>{};
    for (final page in pages) {
      if (page.threadId != summary.id ||
          (page.boardId != null && page.boardId != summary.boardId)) {
        throw const FormatException('Thread list/page mismatch');
      }
      for (final p in page.posts) {
        if (p.postedAt.millisecondsSinceEpoch == 0) {
          missingTime++;
          continue;
        }
        if (p.postedAt.isBefore(from) || !p.postedAt.isBefore(until)) continue;
        if (p.editedAt?.isBefore(until) == false) {
          laterEdits++;
          continue;
        }
        if (p.floor == null) throw const FormatException('Missing floor');
        byId[p.id] = {
          'id': p.id,
          'page': page.page,
          'floor': p.floor,
          'name': p.authorName,
          'uid': p.authorId,
          'time': p.postedAt.millisecondsSinceEpoch,
          'edited': ?p.editedAt?.millisecondsSinceEpoch,
          'client': ?p.clientTag,
          'content': _scrub(ContentCodec.toJson(p.content)),
        };
      }
    }
    if (byId.isEmpty) return;
    final posts = byId.values.toList()
      ..sort((a, b) => (a['floor']! as int).compareTo(b['floor']! as int));
    if (_threads.containsKey(summary.id)) {
      throw const FormatException('Duplicate topic');
    }
    final last = posts.last;
    _threads[summary.id] = {
      'meta': {
        ...summary.toJson(),
        'title': DiagnosticText.redact(summary.title),
        'lastPostAtMs': last['time'],
        'lastPosterName': last['name'],
        'replyCount': (last['floor']! as int) - 1,
      },
      'posts': posts,
    };
    postCount += posts.length;
  }

  List<int> encode() {
    final ids = _threads.keys.toList()..sort();
    final bytes = gzip.encode(
      utf8.encode(
        jsonEncode({
          'format': ForumSnapshot.format,
          'fromUtc': from.toIso8601String(),
          'untilUtc': until.toIso8601String(),
          'threads': [for (final id in ids) _threads[id]],
        }),
      ),
    );
    ForumSnapshot.decode(bytes);
    return bytes;
  }

  static final _signed = RegExp(
    r'''[?&](?:formhash|auth|sid|aid|token|signature|access_token|key|hash|sign|authkey|verify|x-amz-[a-z-]+)=[^&#\s"']*''',
    caseSensitive: false,
  );

  // Visit IR values, including nested quotes. Preserve numeric attachment
  // identifiers, but drop download URLs and opaque legacy attachment tokens.
  static Object? _scrub(Object? value) {
    if (value is String) {
      return DiagnosticText.redact(value.replaceAll(_signed, ''));
    }
    if (value is Map<String, Object?>) {
      return value.map((k, v) => MapEntry(k, _scrub(v)));
    }
    if (value is List<Object?>) {
      final out = value.map(_scrub).toList();
      if (out.firstOrNull == 'file' && out.length >= 3) {
        if (out.length >= 5 && (out[4] is Map<String, Object?>)) {
          (out[4]! as Map<String, Object?>).remove('u');
        }
        if (int.tryParse(out[1].toString()) == null) {
          out[1] = DiagnosticText.marker;
        }
      }
      if (out.firstOrNull == 'img' &&
          out.length >= 3 &&
          out[2] is Map<String, Object?>) {
        final attrs = out[2]! as Map<String, Object?>;
        if (int.tryParse(attrs['a'].toString()) == null) attrs.remove('a');
      }
      return out;
    }
    return value;
  }
}
