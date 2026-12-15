import 'package:drift/drift.dart';
import 'package:forum_core/forum_core.dart';

import 'database.dart';
import 'tables.dart';

/// Enriched view of a user's authored thread joined with local `thread_meta`,
/// `read_state`, and `authored_post_source` (for instant Markdown edit capability).
final class EnrichedMyThread {
  const EnrichedMyThread({
    required this.entry,
    this.cachedReplyCount,
    this.cachedLastPostAt,
    this.cachedLastPosterName,
    this.hasUnreadReplies = false,
    this.lastReadPostId,
    this.firstPostId,
    this.hasLocalMarkdownSource = false,
  });

  final MyThreadEntry entry;
  final int? cachedReplyCount;
  final DateTime? cachedLastPostAt;
  final String? cachedLastPosterName;
  final bool hasUnreadReplies;
  final String? lastReadPostId;
  final String? firstPostId;
  final bool hasLocalMarkdownSource;

  DateTime? get effectiveLastPostAt => entry.lastPostAt ?? cachedLastPostAt;
  String get effectiveLastPoster => entry.lastPosterName.isNotEmpty
      ? entry.lastPosterName
      : (cachedLastPosterName ?? '');
}

/// Enriched view of a user's reply post joined with local `post_cache` (for
/// known floor number) and `authored_post_source`.
final class EnrichedMyPost {
  const EnrichedMyPost({
    required this.entry,
    this.floor,
    this.hasLocalMarkdownSource = false,
  });

  final MyPostEntry entry;
  final int? floor;
  final bool hasLocalMarkdownSource;
}

/// Locally saved Markdown source for a post submitted/edited from Dejavu.
final class AuthoredPostSource {
  const AuthoredPostSource({
    required this.siteId,
    required this.postId,
    required this.threadId,
    required this.markdownBody,
    this.subject = '',
    this.bbcodeHash = '',
    required this.updatedAt,
  });

  final String siteId;
  final String postId;
  final String threadId;
  final String markdownBody;
  final String subject;
  final String bbcodeHash;
  final DateTime updatedAt;
}

/// Reactive Drift store powering the "发言" (My Activity) workspace and
/// local Markdown source tracking for lossless post editing.
class MyActivityStore {
  MyActivityStore(this._db, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final DejavuDatabase _db;
  final DateTime Function() _clock;

  // ---------------------------------------------------------------------------
  // Remote My Threads mirror (`my.php?item=threads`)
  // ---------------------------------------------------------------------------

  Stream<List<EnrichedMyThread>> watchMyThreads(
    String siteId, {
    String? boardId,
    MyActivityStatus? status,
    String search = '',
  }) {
    final normalizedSearch = search.trim().toLowerCase();
    final query = _db.select(_db.myThreadMirrorTable)
      ..where((t) {
        Expression<bool> pred = t.siteId.equals(siteId);
        if (boardId != null && boardId.isNotEmpty) {
          pred = pred & t.boardId.equals(boardId);
        }
        if (status != null) {
          pred = pred & t.status.equals(status.storageKey);
        }
        return pred;
      })
      ..orderBy(<OrderingTerm Function(MyThreadMirrorTable)>[
        (t) => OrderingTerm.asc(t.pageOrder),
      ]);

    return query.watch().asyncMap((rows) async {
      final filtered = normalizedSearch.isEmpty
          ? rows
          : rows.where((r) {
              return r.title.toLowerCase().contains(normalizedSearch) ||
                  r.boardName.toLowerCase().contains(normalizedSearch) ||
                  r.lastPosterName.toLowerCase().contains(normalizedSearch);
            }).toList();
      if (filtered.isEmpty) return const <EnrichedMyThread>[];

      final tids = filtered.map((r) => r.threadId).toList(growable: false);
      final metaRows = await (_db.select(
        _db.threadMetaTable,
      )..where((t) => t.siteId.equals(siteId) & t.threadId.isIn(tids))).get();
      final metaByTid = <String, ThreadMetaRow>{
        for (final r in metaRows) r.threadId: r,
      };

      final readRows = await (_db.select(
        _db.readStateTable,
      )..where((t) => t.siteId.equals(siteId) & t.threadId.isIn(tids))).get();
      final readByTid = <String, ReadStateRow>{
        for (final r in readRows) r.threadId: r,
      };

      final opRows =
          await (_db.select(_db.postCacheTable)..where(
                (t) =>
                    t.siteId.equals(siteId) &
                    t.threadId.isIn(tids) &
                    t.floor.equals(1) &
                    t.isDeleted.equals(false),
              ))
              .get();
      final opPidByTid = <String, String>{
        for (final r in opRows) r.threadId: r.postId,
      };

      final srcRows = await (_db.select(
        _db.authoredPostSourceTable,
      )..where((t) => t.siteId.equals(siteId) & t.threadId.isIn(tids))).get();
      final srcPids = <String>{for (final r in srcRows) r.postId};

      return filtered.map((row) {
        final meta = metaByTid[row.threadId];
        final read = readByTid[row.threadId];
        final opPid = opPidByTid[row.threadId];
        final hasUnread =
            meta != null &&
            read != null &&
            read.lastReadReplyCount != null &&
            meta.replyCount > read.lastReadReplyCount!;
        return EnrichedMyThread(
          entry: _rowToMyThread(row),
          cachedReplyCount: meta?.replyCount,
          cachedLastPostAt: meta != null
              ? DateTime.fromMillisecondsSinceEpoch(
                  meta.lastPostAtMs,
                  isUtc: true,
                )
              : null,
          cachedLastPosterName: meta?.lastPosterName,
          hasUnreadReplies: hasUnread,
          lastReadPostId: read?.lastReadPostId,
          firstPostId: opPid,
          hasLocalMarkdownSource: opPid != null && srcPids.contains(opPid),
        );
      }).toList();
    });
  }

  /// How long an on-open sync may trust the local mirror.
  static const Duration mirrorTtl = Duration(minutes: 5);

  /// Whether a mirror synced at [syncedAt] can still be shown without asking
  /// the forum: within [ttl] and no post written from this device since.
  /// Explicit syncs ignore this.
  Future<bool> isMirrorFresh(
    String siteId, {
    required DateTime syncedAt,
    Duration ttl = mirrorTtl,
  }) async {
    if (_clock().toUtc().difference(syncedAt.toUtc()) > ttl) return false;
    final since = syncedAt.toUtc().millisecondsSinceEpoch;
    final authored =
        await (_db.selectOnly(_db.authoredPostSourceTable)
              ..addColumns([_db.authoredPostSourceTable.postId])
              ..where(
                _db.authoredPostSourceTable.siteId.equals(siteId) &
                    _db.authoredPostSourceTable.updatedAtMs
                        .isBiggerOrEqualValue(since),
              )
              ..limit(1))
            .getSingleOrNull();
    return authored == null;
  }

  Future<void> replaceMyThreads(
    String siteId,
    List<MyThreadEntry> items, {
    int startOrder = 0,
    bool replaceAll = true,
  }) async {
    final nowMs = _clock().toUtc().millisecondsSinceEpoch;
    await _db.transaction(() async {
      if (replaceAll) {
        await (_db.delete(
          _db.myThreadMirrorTable,
        )..where((t) => t.siteId.equals(siteId))).go();
      }
      for (var i = 0; i < items.length; i++) {
        final item = items[i];
        await _db
            .into(_db.myThreadMirrorTable)
            .insertOnConflictUpdate(
              MyThreadMirrorTableCompanion.insert(
                siteId: siteId,
                threadId: item.threadId,
                title: item.title,
                boardId: item.boardId,
                boardName: Value<String>(item.boardName),
                status: Value<String>(item.status.storageKey),
                statusLabel: Value<String>(item.statusLabel),
                lastPosterName: Value<String>(item.lastPosterName),
                lastPostAtMs: Value<int?>(
                  item.lastPostAt?.toUtc().millisecondsSinceEpoch,
                ),
                isLocked: Value<bool>(item.isLocked),
                pageOrder: Value<int>(startOrder + i),
                syncedAtMs: nowMs,
              ),
            );
      }
    });
  }

  /// Updates an existing mirrored thread title immediately after a successful edit.
  Future<void> updateMirroredThreadTitle(
    String siteId,
    String threadId,
    String title,
  ) async {
    await (_db.update(_db.myThreadMirrorTable)
          ..where((t) => t.siteId.equals(siteId) & t.threadId.equals(threadId)))
        .write(MyThreadMirrorTableCompanion(title: Value<String>(title)));
  }

  /// Removes a deleted thread from the local mirror.
  Future<void> removeMirroredThread(String siteId, String threadId) async {
    await (_db.delete(_db.myThreadMirrorTable)
          ..where((t) => t.siteId.equals(siteId) & t.threadId.equals(threadId)))
        .go();
  }

  // ---------------------------------------------------------------------------
  // Remote My Posts mirror (`my.php?item=posts`)
  // ---------------------------------------------------------------------------

  Stream<List<EnrichedMyPost>> watchMyPosts(
    String siteId, {
    String? boardId,
    MyActivityStatus? status,
    String search = '',
  }) {
    final normalizedSearch = search.trim().toLowerCase();
    final query = _db.select(_db.myPostMirrorTable)
      ..where((t) {
        Expression<bool> pred = t.siteId.equals(siteId);
        if (boardId != null && boardId.isNotEmpty) {
          pred = pred & t.boardId.equals(boardId);
        }
        if (status != null) {
          pred = pred & t.status.equals(status.storageKey);
        }
        return pred;
      })
      ..orderBy(<OrderingTerm Function(MyPostMirrorTable)>[
        (t) => OrderingTerm.asc(t.pageOrder),
      ]);

    return query.watch().asyncMap((rows) async {
      final filtered = normalizedSearch.isEmpty
          ? rows
          : rows.where((r) {
              return r.threadTitle.toLowerCase().contains(normalizedSearch) ||
                  r.excerpt.toLowerCase().contains(normalizedSearch) ||
                  r.boardName.toLowerCase().contains(normalizedSearch);
            }).toList();
      if (filtered.isEmpty) return const <EnrichedMyPost>[];

      final pids = filtered.map((r) => r.postId).toList(growable: false);
      final postRows = await (_db.select(
        _db.postCacheTable,
      )..where((t) => t.siteId.equals(siteId) & t.postId.isIn(pids))).get();
      final floorByPid = <String, int?>{
        for (final r in postRows) r.postId: r.floor,
      };

      final srcRows = await (_db.select(
        _db.authoredPostSourceTable,
      )..where((t) => t.siteId.equals(siteId) & t.postId.isIn(pids))).get();
      final srcPids = <String>{for (final r in srcRows) r.postId};

      return filtered.map((row) {
        return EnrichedMyPost(
          entry: _rowToMyPost(row),
          floor: floorByPid[row.postId],
          hasLocalMarkdownSource: srcPids.contains(row.postId),
        );
      }).toList();
    });
  }

  Future<void> replaceMyPosts(
    String siteId,
    List<MyPostEntry> items, {
    int startOrder = 0,
    bool replaceAll = true,
  }) async {
    final nowMs = _clock().toUtc().millisecondsSinceEpoch;
    await _db.transaction(() async {
      if (replaceAll) {
        await (_db.delete(
          _db.myPostMirrorTable,
        )..where((t) => t.siteId.equals(siteId))).go();
      }
      for (var i = 0; i < items.length; i++) {
        final item = items[i];
        await _db
            .into(_db.myPostMirrorTable)
            .insertOnConflictUpdate(
              MyPostMirrorTableCompanion.insert(
                siteId: siteId,
                postId: item.postId,
                threadId: item.threadId,
                threadTitle: item.threadTitle,
                boardId: item.boardId,
                boardName: Value<String>(item.boardName),
                excerpt: Value<String>(item.excerpt),
                status: Value<String>(item.status.storageKey),
                statusLabel: Value<String>(item.statusLabel),
                postedAtMs: Value<int?>(
                  item.postedAt?.toUtc().millisecondsSinceEpoch,
                ),
                isLocked: Value<bool>(item.isLocked),
                pageOrder: Value<int>(startOrder + i),
                syncedAtMs: nowMs,
              ),
            );
      }
    });
  }

  /// Updates the local excerpt mirror immediately after a reply edit.
  Future<void> updateMirroredPostExcerpt(
    String siteId,
    String postId,
    String excerpt,
  ) async {
    await (_db.update(_db.myPostMirrorTable)
          ..where((t) => t.siteId.equals(siteId) & t.postId.equals(postId)))
        .write(MyPostMirrorTableCompanion(excerpt: Value<String>(excerpt)));
  }

  /// Removes a deleted reply from the local mirror.
  Future<void> removeMirroredPost(String siteId, String postId) async {
    await (_db.delete(
      _db.myPostMirrorTable,
    )..where((t) => t.siteId.equals(siteId) & t.postId.equals(postId))).go();
  }

  // ---------------------------------------------------------------------------
  // Counts & Board Filters
  // ---------------------------------------------------------------------------

  /// Lightweight table-change notification stream (zero active Drift query
  /// subscription) so callers can refresh counts without holding an open
  /// Drift `watchSingle` query during test teardown.
  Stream<void> get activityChanges => _db
      .tableUpdates(
        TableUpdateQuery.onAllTables([
          _db.myThreadMirrorTable,
          _db.myPostMirrorTable,
        ]),
      )
      .map((_) {});

  Future<({int threadCount, int postCount})> loadMyActivityCounts(
    String siteId,
  ) async {
    final row = await _db
        .customSelect(
          'SELECT '
          '(SELECT COUNT(*) FROM my_thread_mirror WHERE site_id = ?1) AS tc, '
          '(SELECT COUNT(*) FROM my_post_mirror WHERE site_id = ?1) AS pc',
          variables: <Variable<Object>>[Variable.withString(siteId)],
          readsFrom: <ResultSetImplementation<dynamic, dynamic>>{
            _db.myThreadMirrorTable,
            _db.myPostMirrorTable,
          },
        )
        .getSingle();
    return (threadCount: row.read<int>('tc'), postCount: row.read<int>('pc'));
  }

  Stream<({int threadCount, int postCount})> watchMyActivityCounts(
    String siteId,
  ) {
    return _db
        .customSelect(
          'SELECT '
          '(SELECT COUNT(*) FROM my_thread_mirror WHERE site_id = ?1) AS tc, '
          '(SELECT COUNT(*) FROM my_post_mirror WHERE site_id = ?1) AS pc',
          variables: <Variable<Object>>[Variable.withString(siteId)],
          readsFrom: <ResultSetImplementation<dynamic, dynamic>>{
            _db.myThreadMirrorTable,
            _db.myPostMirrorTable,
          },
        )
        .watchSingle()
        .map(
          (row) => (
            threadCount: row.read<int>('tc'),
            postCount: row.read<int>('pc'),
          ),
        );
  }

  Future<Map<String, int>> loadThreadBoardCounts(String siteId) async {
    final rows = await _db
        .customSelect(
          'SELECT board_id, COUNT(*) AS cnt FROM my_thread_mirror '
          'WHERE site_id = ?1 GROUP BY board_id',
          variables: <Variable<Object>>[Variable.withString(siteId)],
          readsFrom: <ResultSetImplementation<dynamic, dynamic>>{
            _db.myThreadMirrorTable,
          },
        )
        .get();
    return <String, int>{
      for (final r in rows)
        if (r.read<String>('board_id').isNotEmpty)
          r.read<String>('board_id'): r.read<int>('cnt'),
    };
  }

  Future<Map<String, int>> loadPostBoardCounts(String siteId) async {
    final rows = await _db
        .customSelect(
          'SELECT board_id, COUNT(*) AS cnt FROM my_post_mirror '
          'WHERE site_id = ?1 GROUP BY board_id',
          variables: <Variable<Object>>[Variable.withString(siteId)],
          readsFrom: <ResultSetImplementation<dynamic, dynamic>>{
            _db.myPostMirrorTable,
          },
        )
        .get();
    return <String, int>{
      for (final r in rows)
        if (r.read<String>('board_id').isNotEmpty)
          r.read<String>('board_id'): r.read<int>('cnt'),
    };
  }

  // ---------------------------------------------------------------------------
  // Authored Markdown source tracking (lossless Markdown ↔ BBCode editing)
  // ---------------------------------------------------------------------------

  /// Records the local Markdown source alongside a normalized hash of the
  /// compiled BBCode submitted to the server so re-editing the same post from
  /// Dejavu can stay in Markdown mode unless modified externally.
  Future<void> saveAuthoredSource({
    required String siteId,
    required String postId,
    required String threadId,
    required String markdownBody,
    String subject = '',
    String bbcodeHash = '',
  }) async {
    final pid = postId.trim();
    if (pid.isEmpty) return;
    final nowMs = _clock().toUtc().millisecondsSinceEpoch;
    await _db
        .into(_db.authoredPostSourceTable)
        .insertOnConflictUpdate(
          AuthoredPostSourceTableCompanion.insert(
            siteId: siteId,
            postId: pid,
            threadId: threadId.trim(),
            subject: Value<String>(subject),
            markdownBody: markdownBody,
            bbcodeHash: Value<String>(bbcodeHash),
            updatedAtMs: nowMs,
          ),
        );
  }

  Future<AuthoredPostSource?> getAuthoredSource(
    String siteId,
    String postId,
  ) async {
    final row =
        await (_db.select(_db.authoredPostSourceTable)..where(
              (t) => t.siteId.equals(siteId) & t.postId.equals(postId.trim()),
            ))
            .getSingleOrNull();
    if (row == null) return null;
    return AuthoredPostSource(
      siteId: row.siteId,
      postId: row.postId,
      threadId: row.threadId,
      subject: row.subject,
      markdownBody: row.markdownBody,
      bbcodeHash: row.bbcodeHash,
      updatedAt: DateTime.fromMillisecondsSinceEpoch(
        row.updatedAtMs,
        isUtc: true,
      ),
    );
  }

  Future<void> deleteAuthoredSource(String siteId, String postId) async {
    await (_db.delete(_db.authoredPostSourceTable)..where(
          (t) => t.siteId.equals(siteId) & t.postId.equals(postId.trim()),
        ))
        .go();
  }

  /// Clears user-specific remote activity mirrors upon logout to prevent
  /// cross-account leakage.
  Future<void> clearRemoteActivityMirror(String siteId) async {
    await _db.transaction(() async {
      await (_db.delete(
        _db.myThreadMirrorTable,
      )..where((t) => t.siteId.equals(siteId))).go();
      await (_db.delete(
        _db.myPostMirrorTable,
      )..where((t) => t.siteId.equals(siteId))).go();
    });
  }

  /// Computes a stable FNV-1a 64-bit hex fingerprint of normalized BBCode text
  /// (ignoring line ending differences and leading/trailing whitespace) to
  /// detect whether the server copy diverged from the last Dejavu submission.
  static String normalizeAndHashBbcode(String raw) {
    final normalized = raw
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n')
        .trim();
    var hash = 0x811c9dc5;
    for (final unit in normalized.codeUnits) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0xffffffff;
    }
    return '${normalized.length}:${hash.toRadixString(16).padLeft(8, '0')}';
  }

  static MyThreadEntry _rowToMyThread(MyThreadMirrorRow row) {
    return MyThreadEntry(
      threadId: row.threadId,
      title: row.title,
      boardId: row.boardId,
      boardName: row.boardName,
      status: MyActivityStatus.fromStorageKey(row.status),
      statusLabel: row.statusLabel,
      lastPosterName: row.lastPosterName,
      lastPostAt: row.lastPostAtMs == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(row.lastPostAtMs!, isUtc: true),
      isLocked: row.isLocked,
    );
  }

  static MyPostEntry _rowToMyPost(MyPostMirrorRow row) {
    return MyPostEntry(
      postId: row.postId,
      threadId: row.threadId,
      threadTitle: row.threadTitle,
      boardId: row.boardId,
      boardName: row.boardName,
      excerpt: row.excerpt,
      status: MyActivityStatus.fromStorageKey(row.status),
      statusLabel: row.statusLabel,
      postedAt: row.postedAtMs == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(row.postedAtMs!, isUtc: true),
      isLocked: row.isLocked,
    );
  }
}
