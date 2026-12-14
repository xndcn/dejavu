import 'dart:convert';
import 'dart:io';

import 'package:discuz7_adapter/discuz7_adapter.dart'
    show computePostContentHash;
import 'package:forum_core/forum_core.dart';

/// Page numbers belong to Discuz. An old thread may begin on page 200 here.
final class SnapshotTopic {
  SnapshotTopic(this.summary, Map<int, List<Post>> pages)
    : pages = Map.unmodifiable({
        for (final e in pages.entries) e.key: List<Post>.unmodifiable(e.value),
      });

  final ThreadSummary summary;
  final Map<int, List<Post>> pages;
  Iterable<Post> get posts => pages.values.expand((page) => page);

  SnapshotTopic? visibleAt(DateTime now) {
    final visible = <int, List<Post>>{};
    for (final entry in pages.entries) {
      final rows = entry.value
          .where(
            (p) =>
                !p.postedAt.isAfter(now) &&
                !(p.editedAt?.isAfter(now) ?? false),
          )
          .toList();
      if (rows.isNotEmpty) visible[entry.key] = rows;
    }
    if (visible.isEmpty) return null;
    final last = visible.values.last.last;
    // The last floor includes replies before the window, even when their
    // bodies are unavailable. Never substitute the number of cached rows.
    return SnapshotTopic(
      ThreadSummary.fromJson({
        ...summary.toJson(),
        'replyCount': last.floor! - 1,
        'lastPostAtMs': last.postedAt.millisecondsSinceEpoch,
        'lastPosterName': last.authorName,
      }),
      visible,
    );
  }
}

/// A frozen, private capture of the server. No account, HTML, user history,
/// model output or network fallback belongs to a replay.
final class ForumSnapshot {
  ForumSnapshot._(this.from, this.until, this._topics);
  static const format = '4d4y-snapshot-v1';
  final DateTime from;
  final DateTime until;
  final List<SnapshotTopic> _topics;
  DateTime get lastInstant => until.subtract(const Duration(milliseconds: 1));

  static Future<ForumSnapshot> read(File file) async {
    final bytes = await file.readAsBytes();
    return decode(bytes);
  }

  static ForumSnapshot decode(List<int> bytes) {
    try {
      final doc =
          jsonDecode(utf8.decode(gzip.decode(bytes))) as Map<String, dynamic>;
      if (doc['format'] != format) {
        throw const FormatException('Unknown forum snapshot format');
      }
      final from = DateTime.parse(doc['fromUtc'] as String);
      final until = DateTime.parse(doc['untilUtc'] as String);
      if (!from.isUtc || !until.isUtc || !from.isBefore(until)) {
        throw const FormatException('Invalid snapshot date range');
      }
      final topics = <SnapshotTopic>[];
      final tids = <String>{};
      final pids = <String>{};
      final catalog = siteBoardCatalog('4d4y');
      for (final entry
          in (doc['threads'] as List).cast<Map<String, dynamic>>()) {
        final s = ThreadSummary.fromJson(entry['meta'] as Map<String, dynamic>);
        if (!tids.add(s.id) ||
            int.tryParse(s.id) == null ||
            !catalog.boards.any((b) => b.id == s.boardId)) {
          throw const FormatException('Invalid or duplicate thread');
        }
        final pages = <int, List<Post>>{};
        var lastFloor = 0;
        var lastPage = 0;
        for (final row
            in (entry['posts'] as List).cast<Map<String, dynamic>>()) {
          final page = row['page'] as int;
          final floor = row['floor'] as int;
          final id = row['id'] as String;
          final at = DateTime.fromMillisecondsSinceEpoch(
            row['time'] as int,
            isUtc: true,
          );
          final edit = row['edited'] as int?;
          final edited = edit == null
              ? null
              : DateTime.fromMillisecondsSinceEpoch(edit, isUtc: true);
          if (!pids.add(id) ||
              page < 1 ||
              page < lastPage ||
              floor <= lastFloor ||
              at.isBefore(from) ||
              !at.isBefore(until) ||
              (edited != null && !edited.isBefore(until))) {
            throw const FormatException(
              'Duplicate, unordered or out-of-window post',
            );
          }
          lastPage = page;
          lastFloor = floor;
          final content = ContentCodec.fromJson(
            row['content'] as Map<String, dynamic>,
          );
          final client = row['client'] as String?;
          (pages[page] ??= []).add(
            Post(
              id: id,
              sortKey: int.parse(id),
              floor: floor,
              authorId: row['uid'] as String,
              authorName: row['name'] as String,
              postedAt: at,
              editedAt: edited,
              clientTag: client,
              rawHtml: '',
              content: content,
              contentHash: computePostContentHash(
                content,
                editedAt: edited,
                clientTag: client,
              ),
            ),
          );
        }
        if (pages.isEmpty) throw const FormatException('Thread without posts');
        topics.add(SnapshotTopic(s, pages));
      }
      if (topics.isEmpty) throw const FormatException('Empty snapshot');
      return ForumSnapshot._(from, until, topics);
    } on TypeError {
      throw const FormatException('Malformed forum snapshot');
    }
  }

  Map<String, SnapshotTopic> at(DateTime now) => Map.unmodifiable({
    for (final t in _topics) t.summary.id: ?t.visibleAt(now),
  });
}
