import 'package:drift/drift.dart';
import 'package:forum_core/forum_core.dart';

import 'package:ai_core/ai_core.dart' show ReaderMemoryEdits;
import 'ai_stores.dart';
import 'database.dart';
import 'reparser.dart';
import 'request_scheduler.dart';

/// Read-model combining a remote `forum_favorite_thread` entry with any locally
/// cached `thread_meta`, `read_state`, `ai_summary`, and `local_post_note` count.
final class EnrichedFavoriteThread {
  const EnrichedFavoriteThread({
    required this.siteId,
    required this.threadId,
    required this.title,
    required this.boardId,
    required this.boardName,
    required this.replyCount,
    required this.pageOrder,
    required this.syncedAt,
    required this.hasLocalMeta,
    this.favId,
    this.lastPostAt,
    this.lastPoster,
    this.authorName,
    this.authorId,
    this.createdDate,
    this.viewCount,
    this.typeLabel,
    this.hasImage = false,
    this.hasAttachment = false,
    this.isDigest = false,
    this.tradeSignal,
    this.lastReadPostId,
    this.lastReadReplyCount,
    this.lastOpenedAt,
    this.hasAiSummary = false,
    this.noteCount = 0,
  });

  final String siteId;
  final String threadId;
  final String? favId;
  final String title;
  final String boardId;
  final String boardName;
  final int replyCount;
  final DateTime? lastPostAt;
  final String? lastPoster;
  final int pageOrder;
  final DateTime syncedAt;

  /// `true` when `thread_meta` exists locally (author, createdDate, flags known).
  /// `false` for historical remote favorites never opened locally yet.
  final bool hasLocalMeta;
  final String? authorName;
  final String? authorId;
  final DateTime? createdDate;
  final int? viewCount;
  final String? typeLabel;
  final bool hasImage;
  final bool hasAttachment;
  final bool isDigest;
  final TradeSignal? tradeSignal;

  final String? lastReadPostId;
  final int? lastReadReplyCount;
  final DateTime? lastOpenedAt;
  final bool hasAiSummary;
  final int noteCount;

  /// Whether the user has never opened this thread locally.
  bool get isUnread => lastOpenedAt == null;

  /// Whether the thread has strictly more replies than when last read.
  bool get hasNewReplies =>
      lastOpenedAt != null &&
      lastReadReplyCount != null &&
      replyCount > lastReadReplyCount!;

  /// Whether this thread is not yet caught up (unread or has new replies).
  bool get isUncaughtUp => isUnread || hasNewReplies;

  /// Builds a [ThreadSummary] suitable for rendering with `EditorialFeedRow`.
  /// When [hasLocalMeta] is `false`, missing fields stay honest (empty authorId,
  /// epoch-0 sentinel createdDate only as internal carrier; UI checks [hasLocalMeta]
  /// and never renders fabricated dates).
  ThreadSummary toThreadSummary() {
    return ThreadSummary(
      id: threadId,
      boardId: boardId,
      title: title,
      typeLabel: typeLabel,
      authorName: (hasLocalMeta && (authorName?.isNotEmpty ?? false))
          ? authorName!
          : '',
      authorId: (hasLocalMeta && (authorId?.isNotEmpty ?? false))
          ? authorId!
          : '',
      createdDate:
          createdDate ?? DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      replyCount: replyCount,
      viewCount: viewCount ?? 0,
      lastPostAt:
          lastPostAt ?? DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      lastPosterName: lastPoster ?? '',
      hasImage: hasImage,
      hasAttachment: hasAttachment,
      isDigest: isDigest,
      tradeSignal: tradeSignal,
    );
  }
}

/// Honest sort modes for remote 4D4Y favorite threads (no fabricated timestamps).
enum FavoriteThreadSort {
  /// Remote 4D4Y favorites order (`page_order ASC`).
  savedOrder,

  /// Latest reply timestamp descending (`COALESCE(f.last_post_at_ms, m.last_post_at_ms, 0) DESC`).
  lastReply,
}

/// Per-board collection count used by Collections filter menus so only boards
/// with `count > 0` appear and selecting a board never hides sibling boards.
final class BoardCollectionCount {
  const BoardCollectionCount({
    required this.boardId,
    required this.boardName,
    required this.count,
  });

  final String boardId;
  final String boardName;
  final int count;

  @override
  bool operator ==(Object other) =>
      other is BoardCollectionCount &&
      other.boardId == boardId &&
      other.boardName == boardName &&
      other.count == count;

  @override
  int get hashCode => Object.hash(boardId, boardName, count);
}

/// Summary counters for the "我的 → 收藏" entry card & dual-tab badges.
final class CollectionCounts {
  const CollectionCounts({
    required this.favoriteCount,
    required this.uncaughtFavoriteCount,
    required this.noteCount,
    required this.annotatedNoteCount,
  });

  final int favoriteCount;
  final int uncaughtFavoriteCount;
  final int noteCount;
  final int annotatedNoteCount;

  int get total => favoriteCount + noteCount;

  @override
  bool operator ==(Object other) =>
      other is CollectionCounts &&
      other.favoriteCount == favoriteCount &&
      other.uncaughtFavoriteCount == uncaughtFavoriteCount &&
      other.noteCount == noteCount &&
      other.annotatedNoteCount == annotatedNoteCount;

  @override
  int get hashCode => Object.hash(
    favoriteCount,
    uncaughtFavoriteCount,
    noteCount,
    annotatedNoteCount,
  );
}

/// Instant 0ms local search result across both tabs simultaneously.
final class CollectionSearchResult {
  const CollectionSearchResult({
    required this.favorites,
    required this.notes,
    required this.favoriteMatchCount,
    required this.noteMatchCount,
  });

  final List<EnrichedFavoriteThread> favorites;
  final List<LocalPostNote> notes;
  final int favoriteMatchCount;
  final int noteMatchCount;
}

/// Pair of a saved [LocalPostNote] snapshot and its sentence-level highlights
/// (ordered by blockIndex, startOffset, createdAt).
final class LocalPostNoteWithHighlights {
  const LocalPostNoteWithHighlights({
    required this.note,
    this.highlights = const <LocalPostHighlight>[],
  });

  final LocalPostNote note;
  final List<LocalPostHighlight> highlights;

  bool get hasAnyNote => note.hasNote || highlights.any((h) => h.hasNote);
  bool get hasHighlights => highlights.isNotEmpty;
}

/// A local edit, insertion or deletion won the race with a pending model call.
final class HighlightConflictException implements Exception {
  const HighlightConflictException();
}

/// Outcome returned by [CollectionsStore.deleteHighlight] so callers can offer
/// `[撤销]` and optionally clean up an empty implicit snapshot.
final class DeletedHighlightResult {
  const DeletedHighlightResult({
    required this.highlight,
    required this.implicitSnapshotBecameEmpty,
  });

  final LocalPostHighlight highlight;

  /// True when the owning `local_post_note` was implicit (`!explicitBookmark`),
  /// has no floor-level note, and now has zero remaining highlights.
  final bool implicitSnapshotBecameEmpty;
}

/// Summary counts powering the Collections Tab 1 quick-filter rail
/// (`全部` / `整楼 N` / 4 highlight colors `N`).
final class NoteHighlightRailCounts {
  const NoteHighlightRailCounts({
    required this.totalFloors,
    required this.explicitBookmarkFloors,
    required this.totalHighlights,
    required this.colorHighlightCounts,
  });

  final int totalFloors;
  final int explicitBookmarkFloors;
  final int totalHighlights;
  final Map<HighlightColor, int> colorHighlightCounts;

  int countForColor(HighlightColor color) => colorHighlightCounts[color] ?? 0;
}

/// Sync result returned after refreshing remote 4D4Y favorites.
final class FavoritesSyncResult {
  const FavoritesSyncResult({
    required this.totalSynced,
    required this.pagesFetched,
    required this.addedCount,
    required this.removedCount,
    required this.syncedAt,
  });

  final int totalSynced;
  final int pagesFetched;
  final int addedCount;
  final int removedCount;
  final DateTime syncedAt;

  bool get hasChanges => addedCount > 0 || removedCount > 0;
}

/// Store for remote 4D4Y thread favorites (SWR local mirror) and permanent
/// local post snapshots with L1 short annotations.
class CollectionsStore {
  CollectionsStore({
    required this.db,
    required this.adapter,
    this.catalog,
    this.reparser,
    this.tradeEnabled,
    this.scheduler,
    DateTime Function()? clock,
  }) : _clock = clock ?? (() => DateTime.now().toUtc());

  final DejavuDatabase db;
  final ForumAdapter adapter;
  final BoardCatalog? catalog;
  final RawHtmlReparser? reparser;
  final bool Function()? tradeEnabled;

  /// Paces remote favorites pages with the rest of the forum traffic.
  final RequestScheduler? scheduler;
  final DateTime Function() _clock;

  String get siteId => adapter.siteId;

  bool get supportsRemoteFavorites =>
      adapter is FavoriteForumAdapter &&
      adapter.capabilities.contains(ForumCapability.favorites);

  TradeExtension? get _trade => catalog == null
      ? null
      : TradeExtension(catalog!, enabled: tradeEnabled?.call() ?? true);

  // ---------------------------------------------------------------------------
  // Reactive streams
  // ---------------------------------------------------------------------------

  /// Watches the set of favorited `threadId`s for [siteId].
  Stream<Set<String>> watchFavoriteThreadIds() {
    final table = db.forumFavoriteThreadTable;
    final query = db.selectOnly(table)
      ..addColumns([table.threadId])
      ..where(table.siteId.equals(siteId));
    return query.watch().map(
      (rows) => {for (final row in rows) row.read(table.threadId)!},
    );
  }

  /// Watches enriched favorite threads (LEFT JOIN `thread_meta`, `read_state`,
  /// `ai_summary`, and `local_post_note` count).
  Stream<List<EnrichedFavoriteThread>> watchFavoriteThreads({
    String? search,
    String? boardId,
    bool uncaughtOnly = false,
    FavoriteThreadSort sort = FavoriteThreadSort.savedOrder,
  }) {
    final normalizedSearch = search?.trim() ?? '';
    final normalizedBoard = boardId?.trim();
    final whereClauses = <String>['f.site_id = ?'];
    final vars = <Variable<Object>>[Variable.withString(siteId)];

    if (normalizedBoard != null && normalizedBoard.isNotEmpty) {
      whereClauses.add("COALESCE(NULLIF(m.board_id, ''), f.board_id) = ?");
      vars.add(Variable.withString(normalizedBoard));
    }
    if (normalizedSearch.isNotEmpty) {
      for (final term in _splitTerms(normalizedSearch)) {
        whereClauses.add(
          '('
          'instr(lower(f.title), lower(?)) > 0 OR '
          "instr(lower(COALESCE(m.title, '')), lower(?)) > 0 OR "
          "instr(lower(COALESCE(m.author_name, '')), lower(?)) > 0 OR "
          "instr(lower(COALESCE(f.last_poster, '')), lower(?)) > 0 OR "
          "instr(lower(COALESCE(m.last_poster_name, '')), lower(?)) > 0 OR "
          'instr(lower(f.board_name), lower(?)) > 0'
          ')',
        );
        for (var i = 0; i < 6; i++) {
          vars.add(Variable.withString(term));
        }
      }
    }

    final orderByClause = switch (sort) {
      FavoriteThreadSort.savedOrder =>
        'f.page_order ASC, COALESCE(f.last_post_at_ms, m.last_post_at_ms, 0) DESC',
      FavoriteThreadSort.lastReply =>
        'COALESCE(f.last_post_at_ms, m.last_post_at_ms, 0) DESC, f.page_order ASC',
    };

    final sql =
        '''
      SELECT
        f.site_id, f.thread_id, f.fav_id, f.title AS fav_title,
        f.board_id AS fav_board_id, f.board_name AS fav_board_name,
        f.reply_count AS fav_reply_count, f.last_post_at_ms AS fav_last_post_at_ms,
        f.last_poster AS fav_last_poster, f.page_order, f.synced_at_ms,
        m.thread_id AS meta_tid, m.board_id AS meta_board_id,
        m.title AS meta_title, m.type_label AS meta_type_label,
        m.author_name AS meta_author_name, m.author_id AS meta_author_id,
        m.created_date_ms AS meta_created_date_ms,
        m.reply_count AS meta_reply_count, m.view_count AS meta_view_count,
        m.last_post_at_ms AS meta_last_post_at_ms,
        m.last_poster_name AS meta_last_poster_name,
        m.has_image AS meta_has_image, m.has_attachment AS meta_has_attachment,
        m.is_digest AS meta_is_digest,
        r.last_read_post_id, r.last_read_reply_count, r.last_opened_at_ms,
        EXISTS(
          SELECT 1 FROM ai_summary s
          WHERE s.site_id = f.site_id AND s.thread_id = f.thread_id
        ) AS has_ai_summary,
        (SELECT COUNT(*) FROM local_post_note n
         WHERE n.site_id = f.site_id AND n.thread_id = f.thread_id) AS note_count
      FROM forum_favorite_thread f
      LEFT JOIN thread_meta m
        ON m.site_id = f.site_id AND m.thread_id = f.thread_id
      LEFT JOIN read_state r
        ON r.site_id = f.site_id AND r.thread_id = f.thread_id
      WHERE ${whereClauses.join(' AND ')}
      ORDER BY $orderByClause
    ''';

    return db
        .customSelect(
          sql,
          variables: vars,
          readsFrom: <ResultSetImplementation<dynamic, dynamic>>{
            db.forumFavoriteThreadTable,
            db.threadMetaTable,
            db.readStateTable,
            db.aiSummaryTable,
            db.localPostNoteTable,
          },
        )
        .watch()
        .map((rows) {
          final items = rows.map(_mapEnrichedFavoriteRow).toList();
          if (uncaughtOnly) {
            return items.where((item) => item.isUncaughtUp).toList();
          }
          return items;
        });
  }

  /// Watches all local post snapshots/notes for [siteId] with optional search,
  /// board, and annotation filter (SQLite-pushed literal case-insensitive substring).
  Stream<List<LocalPostNote>> watchPostNotes({
    String? search,
    String? boardId,
    bool annotatedOnly = false,
  }) {
    return watchNotesWithHighlights(
      search: search,
      boardId: boardId,
      annotatedOnly: annotatedOnly,
    ).map((items) => items.map((e) => e.note).toList());
  }

  /// Watches per-thread local post note counts (`threadId -> count`) for [siteId].
  Stream<Map<String, int>> watchNoteCountsByThread() {
    const sql = '''
      SELECT thread_id, COUNT(*) AS cnt
      FROM local_post_note
      WHERE site_id = ?
      GROUP BY thread_id
    ''';
    return db
        .customSelect(
          sql,
          variables: <Variable<Object>>[Variable.withString(siteId)],
          readsFrom: <ResultSetImplementation<dynamic, dynamic>>{
            db.localPostNoteTable,
          },
        )
        .watch()
        .map((rows) {
          final out = <String, int>{};
          for (final row in rows) {
            final tid = row.read<String>('thread_id');
            final cnt = row.read<int>('cnt');
            if (cnt > 0) out[tid] = cnt;
          }
          return out;
        });
  }

  /// Watches favorite counts per board (unfiltered by `boardId`, strictly `count > 0`)
  /// so filter menus never lose sibling boards when one board is selected.
  Stream<List<BoardCollectionCount>> watchFavoriteBoardCounts() {
    const sql = '''
      SELECT
        COALESCE(NULLIF(m.board_id, ''), f.board_id) AS resolved_board_id,
        MAX(f.board_name) AS fav_board_name,
        COUNT(*) AS cnt
      FROM forum_favorite_thread f
      LEFT JOIN thread_meta m
        ON m.site_id = f.site_id AND m.thread_id = f.thread_id
      WHERE f.site_id = ?
      GROUP BY resolved_board_id
      HAVING cnt > 0
      ORDER BY cnt DESC, resolved_board_id ASC
    ''';
    return db
        .customSelect(
          sql,
          variables: <Variable<Object>>[Variable.withString(siteId)],
          readsFrom: <ResultSetImplementation<dynamic, dynamic>>{
            db.forumFavoriteThreadTable,
            db.threadMetaTable,
          },
        )
        .watch()
        .map((rows) {
          final out = <BoardCollectionCount>[];
          for (final row in rows) {
            final bid = row.read<String>('resolved_board_id').trim();
            if (bid.isEmpty) continue;
            final rawName = row.readNullable<String>('fav_board_name') ?? '';
            final resolvedName = _boardNameFor(bid);
            final name = resolvedName.isNotEmpty
                ? resolvedName
                : (rawName.isNotEmpty ? rawName : '#$bid');
            out.add(
              BoardCollectionCount(
                boardId: bid,
                boardName: name,
                count: row.read<int>('cnt'),
              ),
            );
          }
          return out;
        });
  }

  /// Watches local post note counts per board (unfiltered by `boardId`, strictly `count > 0`).
  Stream<List<BoardCollectionCount>> watchNoteBoardCounts() {
    const sql = '''
      SELECT
        board_id,
        MAX(board_name) AS saved_board_name,
        COUNT(*) AS cnt
      FROM local_post_note
      WHERE site_id = ?
      GROUP BY board_id
      HAVING cnt > 0
      ORDER BY cnt DESC, board_id ASC
    ''';
    return db
        .customSelect(
          sql,
          variables: <Variable<Object>>[Variable.withString(siteId)],
          readsFrom: <ResultSetImplementation<dynamic, dynamic>>{
            db.localPostNoteTable,
          },
        )
        .watch()
        .map((rows) {
          final out = <BoardCollectionCount>[];
          for (final row in rows) {
            final bid = row.read<String>('board_id').trim();
            if (bid.isEmpty) continue;
            final rawName = row.readNullable<String>('saved_board_name') ?? '';
            final resolvedName = _boardNameFor(bid);
            final name = resolvedName.isNotEmpty
                ? resolvedName
                : (rawName.isNotEmpty ? rawName : '#$bid');
            out.add(
              BoardCollectionCount(
                boardId: bid,
                boardName: name,
                count: row.read<int>('cnt'),
              ),
            );
          }
          return out;
        });
  }

  /// Watches all local post snapshots/notes belonging to a single thread, ordered
  /// by floor ascending (then savedAt ascending).
  Stream<List<LocalPostNote>> watchThreadPostNotes(String threadId) {
    final query = db.select(db.localPostNoteTable)
      ..where((t) => t.siteId.equals(siteId) & t.threadId.equals(threadId))
      ..orderBy([
        (t) => OrderingTerm.asc(t.floor),
        (t) => OrderingTerm.asc(t.savedAtMs),
      ]);
    return query.watch().asyncMap(_mapNoteRows);
  }

  /// Lightweight table-change notification stream (zero active Drift query
  /// subscription) so callers can refresh counts without holding an open
  /// Drift `watchSingle` query during test teardown.
  Stream<void> get collectionChanges => db
      .tableUpdates(
        TableUpdateQuery.onAllTables([
          db.forumFavoriteThreadTable,
          db.localPostNoteTable,
          db.localPostHighlightTable,
          db.readStateTable,
          db.threadMetaTable,
        ]),
      )
      .map((_) {});

  /// One-shot query for summary counts (`favoriteCount`, `uncaughtFavoriteCount`,
  /// `noteCount`, `annotatedNoteCount`).
  Future<CollectionCounts> loadCollectionCounts() async {
    const sql = '''
      SELECT
        (SELECT COUNT(*) FROM forum_favorite_thread f WHERE f.site_id = ?) AS fav_count,
        (SELECT COUNT(*) FROM forum_favorite_thread f
         LEFT JOIN thread_meta m
           ON m.site_id = f.site_id AND m.thread_id = f.thread_id
         LEFT JOIN read_state r
           ON r.site_id = f.site_id AND r.thread_id = f.thread_id
         WHERE f.site_id = ?
           AND (
             r.last_opened_at_ms IS NULL OR
             (r.last_read_reply_count IS NOT NULL AND
              MAX(f.reply_count, COALESCE(m.reply_count, 0)) > r.last_read_reply_count)
           )
        ) AS uncaught_count,
        (SELECT COUNT(*) FROM local_post_note n WHERE n.site_id = ?) AS note_count,
        (SELECT COUNT(*) FROM local_post_note n
         WHERE n.site_id = ? AND (
           LENGTH(TRIM(n.note_text)) > 0 OR EXISTS (
             SELECT 1 FROM local_post_highlight h
             WHERE h.site_id = n.site_id AND h.post_id = n.post_id
               AND LENGTH(TRIM(h.note_text)) > 0
           )
         )) AS annotated_count
    ''';
    final row = await db
        .customSelect(
          sql,
          variables: <Variable<Object>>[
            Variable.withString(siteId),
            Variable.withString(siteId),
            Variable.withString(siteId),
            Variable.withString(siteId),
          ],
        )
        .getSingle();
    return CollectionCounts(
      favoriteCount: row.read<int>('fav_count'),
      uncaughtFavoriteCount: row.read<int>('uncaught_count'),
      noteCount: row.read<int>('note_count'),
      annotatedNoteCount: row.read<int>('annotated_count'),
    );
  }

  /// Watches summary counts for the "我的" Collections card & tabs.
  Stream<CollectionCounts> watchCollectionCounts() {
    const sql = '''
      SELECT
        (SELECT COUNT(*) FROM forum_favorite_thread f WHERE f.site_id = ?) AS fav_count,
        (SELECT COUNT(*) FROM forum_favorite_thread f
         LEFT JOIN thread_meta m
           ON m.site_id = f.site_id AND m.thread_id = f.thread_id
         LEFT JOIN read_state r
           ON r.site_id = f.site_id AND r.thread_id = f.thread_id
         WHERE f.site_id = ?
           AND (
             r.last_opened_at_ms IS NULL OR
             (r.last_read_reply_count IS NOT NULL AND
              MAX(f.reply_count, COALESCE(m.reply_count, 0)) > r.last_read_reply_count)
           )
        ) AS uncaught_count,
        (SELECT COUNT(*) FROM local_post_note n WHERE n.site_id = ?) AS note_count,
        (SELECT COUNT(*) FROM local_post_note n
         WHERE n.site_id = ? AND (
           LENGTH(TRIM(n.note_text)) > 0 OR EXISTS (
             SELECT 1 FROM local_post_highlight h
             WHERE h.site_id = n.site_id AND h.post_id = n.post_id
               AND LENGTH(TRIM(h.note_text)) > 0
           )
         )) AS annotated_count
    ''';
    return db
        .customSelect(
          sql,
          variables: <Variable<Object>>[
            Variable.withString(siteId),
            Variable.withString(siteId),
            Variable.withString(siteId),
            Variable.withString(siteId),
          ],
          readsFrom: <ResultSetImplementation<dynamic, dynamic>>{
            db.forumFavoriteThreadTable,
            db.threadMetaTable,
            db.readStateTable,
            db.localPostNoteTable,
            db.localPostHighlightTable,
          },
        )
        .watchSingle()
        .map(
          (row) => CollectionCounts(
            favoriteCount: row.read<int>('fav_count'),
            uncaughtFavoriteCount: row.read<int>('uncaught_count'),
            noteCount: row.read<int>('note_count'),
            annotatedNoteCount: row.read<int>('annotated_count'),
          ),
        );
  }

  /// Zero-network 0ms instant search across both `forum_favorite_thread` and
  /// `local_post_note`, returning items and exact match counts for both tabs.
  Future<CollectionSearchResult> searchLocal({
    required String query,
    String? boardId,
    bool uncaughtOnly = false,
    bool annotatedOnly = false,
  }) async {
    final favorites = await watchFavoriteThreads(
      search: query,
      boardId: boardId,
      uncaughtOnly: uncaughtOnly,
    ).first;
    final notes = await watchPostNotes(
      search: query,
      annotatedOnly: annotatedOnly,
    ).first;
    return CollectionSearchResult(
      favorites: favorites,
      notes: notes,
      favoriteMatchCount: favorites.length,
      noteMatchCount: notes.length,
    );
  }

  /// Loads the latest synced timestamp for remote favorites (`null` if never synced).
  Future<DateTime?> loadLastFavoritesSyncedAt() async {
    final row = await db
        .customSelect(
          'SELECT MAX(synced_at_ms) AS max_ts FROM forum_favorite_thread WHERE site_id = ?',
          variables: <Variable<Object>>[Variable.withString(siteId)],
        )
        .getSingle();
    final ms = row.readNullable<int>('max_ts');
    if (ms == null) return null;
    return DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true);
  }

  // ---------------------------------------------------------------------------
  // Remote 4D4Y thread favorites sync & optimistic mutations
  // ---------------------------------------------------------------------------

  /// Syncs remote 4D4Y thread favorites into `forum_favorite_thread` in a single
  /// transaction. Follows pagination up to [maxPages] (default 10).
  Future<FavoritesSyncResult> syncRemoteFavorites({
    int maxPages = 10,
    ForumCancellation? cancellation,
  }) async {
    final favAdapter = adapter;
    if (favAdapter is! FavoriteForumAdapter) {
      throw UnsupportedError('当前站点适配器不支持远端主题收藏');
    }

    final collected = <FavoriteThreadEntry>[];
    final seenTids = <String>{};
    String? nextPath;
    var pagesFetched = 0;

    for (var page = 1; page <= maxPages; page++) {
      if (cancellation?.isCancelled == true) {
        throw const NetworkException('收藏同步已取消');
      }
      final pagePath = nextPath;
      Future<FavoriteThreadsPage> fetch() => favAdapter.fetchFavoriteThreads(
        page: page,
        pagePath: pagePath,
        cancellation: cancellation,
      );
      final pacer = scheduler;
      final result = pacer == null
          ? await fetch()
          : await pacer.schedule(fetch, cancellation: cancellation);
      pagesFetched++;
      for (final entry in result.items) {
        if (seenTids.add(entry.threadId)) {
          collected.add(entry);
        }
      }
      final next = result.nextPagePath?.trim();
      if (next == null || next.isEmpty || page >= result.totalPages) {
        break;
      }
      nextPath = next;
    }

    final now = _clock();
    final nowMs = now.millisecondsSinceEpoch;
    var added = 0;
    var removed = 0;

    await db.transaction(() async {
      final existingRows = await (db.select(
        db.forumFavoriteThreadTable,
      )..where((t) => t.siteId.equals(siteId))).get();
      final existingIds = existingRows.map((r) => r.threadId).toSet();
      final freshIds = collected.map((e) => e.threadId).toSet();

      added = freshIds.difference(existingIds).length;
      removed = existingIds.difference(freshIds).length;

      // Replace site snapshot atomically so removals on web are reflected cleanly.
      await (db.delete(
        db.forumFavoriteThreadTable,
      )..where((t) => t.siteId.equals(siteId))).go();

      for (var i = 0; i < collected.length; i++) {
        final item = collected[i];
        await db
            .into(db.forumFavoriteThreadTable)
            .insert(
              ForumFavoriteThreadTableCompanion.insert(
                siteId: siteId,
                threadId: item.threadId,
                favId: Value<String?>(item.favId),
                title: item.title,
                boardId: item.boardId,
                boardName: item.boardName,
                replyCount: Value<int>(item.replyCount),
                lastPostAtMs: Value<int?>(
                  item.lastPostAt?.toUtc().millisecondsSinceEpoch,
                ),
                lastPoster: Value<String?>(item.lastPoster),
                pageOrder: Value<int>(i),
                syncedAtMs: nowMs,
              ),
              mode: InsertMode.insertOrReplace,
            );
      }
    });

    return FavoritesSyncResult(
      totalSynced: collected.length,
      pagesFetched: pagesFetched,
      addedCount: added,
      removedCount: removed,
      syncedAt: now,
    );
  }

  /// Optimistically adds [threadId] to local favorites mirror, then commits to
  /// 4D4Y. Rolls back cleanly on any failure and rethrows.
  Future<void> addFavoriteThread({
    required String threadId,
    required String title,
    String boardId = '',
    String boardName = '',
    int replyCount = 0,
    DateTime? lastPostAt,
    String? lastPoster,
    bool isOffline = false,
    ForumCancellation? cancellation,
  }) async {
    if (isOffline) {
      throw const NetworkException('离线时暂不可更改 4D4Y 远端收藏');
    }
    final favAdapter = adapter;
    if (favAdapter is! FavoriteForumAdapter) {
      throw UnsupportedError('当前站点适配器不支持远端主题收藏');
    }

    final existing =
        await (db.select(db.forumFavoriteThreadTable)..where(
              (t) => t.siteId.equals(siteId) & t.threadId.equals(threadId),
            ))
            .getSingleOrNull();

    final nowMs = _clock().millisecondsSinceEpoch;
    final resolvedBoardName = boardName.isNotEmpty
        ? boardName
        : _boardNameFor(boardId);

    // Optimistic insert at top (pageOrder = minOrder - 1).
    await db.transaction(() async {
      final minRow = await db
          .customSelect(
            'SELECT MIN(page_order) AS min_ord FROM forum_favorite_thread WHERE site_id = ?',
            variables: <Variable<Object>>[Variable.withString(siteId)],
          )
          .getSingle();
      final nextOrder = (minRow.readNullable<int>('min_ord') ?? 0) - 1;
      await db
          .into(db.forumFavoriteThreadTable)
          .insertOnConflictUpdate(
            ForumFavoriteThreadTableCompanion.insert(
              siteId: siteId,
              threadId: threadId,
              favId: Value<String?>(existing?.favId ?? threadId),
              title: title.isNotEmpty ? title : (existing?.title ?? threadId),
              boardId: boardId.isNotEmpty ? boardId : (existing?.boardId ?? ''),
              boardName: resolvedBoardName.isNotEmpty
                  ? resolvedBoardName
                  : (existing?.boardName ?? ''),
              replyCount: Value<int>(replyCount),
              lastPostAtMs: Value<int?>(
                lastPostAt?.toUtc().millisecondsSinceEpoch ??
                    existing?.lastPostAtMs,
              ),
              lastPoster: Value<String?>(lastPoster ?? existing?.lastPoster),
              pageOrder: Value<int>(existing?.pageOrder ?? nextOrder),
              syncedAtMs: nowMs,
            ),
          );
    });

    try {
      await favAdapter.addThreadFavorite(threadId, cancellation: cancellation);
    } catch (_) {
      // Roll back optimistic insert on error.
      await db.transaction(() async {
        if (existing == null) {
          await (db.delete(db.forumFavoriteThreadTable)..where(
                (t) => t.siteId.equals(siteId) & t.threadId.equals(threadId),
              ))
              .go();
        } else {
          await db
              .into(db.forumFavoriteThreadTable)
              .insertOnConflictUpdate(existing.toCompanion(true));
        }
      });
      rethrow;
    }
    if (existing == null) {
      await DriftLivingArtifactStore(db).editMemory(siteId, nowMs, (p) {
        final next = p.recordFavorite(threadId, nowMs);
        return next.muted(threadId, nowMs)
            ? next.setMuted(threadId, title, nowMs, false)
            : next;
      });
    }
  }

  /// Optimistically removes [threadId] from local favorites mirror, then commits
  /// to 4D4Y. Rolls back cleanly on any failure and rethrows.
  Future<void> removeFavoriteThread(
    String threadId, {
    bool isOffline = false,
    ForumCancellation? cancellation,
  }) async {
    if (isOffline) {
      throw const NetworkException('离线时暂不可更改 4D4Y 远端收藏');
    }
    final favAdapter = adapter;
    if (favAdapter is! FavoriteForumAdapter) {
      throw UnsupportedError('当前站点适配器不支持远端主题收藏');
    }

    final existing =
        await (db.select(db.forumFavoriteThreadTable)..where(
              (t) => t.siteId.equals(siteId) & t.threadId.equals(threadId),
            ))
            .getSingleOrNull();

    await (db.delete(db.forumFavoriteThreadTable)
          ..where((t) => t.siteId.equals(siteId) & t.threadId.equals(threadId)))
        .go();

    try {
      await favAdapter.removeThreadFavorite(
        threadId,
        favId: existing?.favId,
        cancellation: cancellation,
      );
    } catch (_) {
      if (existing != null) {
        await db
            .into(db.forumFavoriteThreadTable)
            .insertOnConflictUpdate(existing.toCompanion(true));
      }
      rethrow;
    }
    await _forgetFavoriteSignal(threadId);
  }

  Future<void> _forgetFavoriteSignal([String? threadId]) async {
    await DriftLivingArtifactStore(db).editMemory(
      siteId,
      _clock().millisecondsSinceEpoch,
      (p) {
        if (p.recentFavoriteAtMs.isEmpty) return p;
        if (threadId == null) return p.copyWith(recentFavoriteAtMs: const {});
        if (!p.recentFavoriteAtMs.containsKey(threadId)) return p;
        return p.copyWith(
          recentFavoriteAtMs: {...p.recentFavoriteAtMs}..remove(threadId),
        );
      },
    );
  }

  /// Clears only the remote favorites mirror (called on logout / account switch)
  /// while preserving local post snapshots (`local_post_note`) unless explicitly
  /// requested otherwise.
  Future<void> clearRemoteFavoritesMirror() async {
    await (db.delete(
      db.forumFavoriteThreadTable,
    )..where((t) => t.siteId.equals(siteId))).go();
    await _forgetFavoriteSignal();
  }

  // ---------------------------------------------------------------------------
  // Permanent local post snapshots & L1 short notes
  // ---------------------------------------------------------------------------

  /// Saves a full permanent snapshot of [post] into `local_post_note` (immune
  /// to `CacheEvictor` and `HistoryPruner`). Preserves existing `savedAt` and
  /// `noteText` if already saved unless [noteText] is explicitly supplied.
  Future<LocalPostNote> savePostNote({
    required String threadId,
    required String threadTitle,
    required String boardId,
    required Post post,
    String? boardName,
    int? page,
    bool? isOp,
    String? noteText,
    bool explicitBookmark = true,
  }) async {
    final now = _clock();
    final nowMs = now.millisecondsSinceEpoch;
    final images = post.content.collectImages();
    final coverImage = images.isEmpty
        ? null
        : (images.first.thumbUrl?.isNotEmpty == true
              ? images.first.thumbUrl
              : images.first.url);
    final plainText = post.content.plainText();
    final parserVersion = reparser?.currentParserVersion ?? 1;
    final resolvedBoardName = (boardName != null && boardName.trim().isNotEmpty)
        ? boardName.trim()
        : _boardNameFor(boardId);

    final existing =
        await (db.select(
              db.localPostNoteTable,
            )..where((t) => t.siteId.equals(siteId) & t.postId.equals(post.id)))
            .getSingleOrNull();

    final effectiveSavedAtMs = existing?.savedAtMs ?? nowMs;
    final effectiveNoteText = noteText ?? existing?.noteText ?? '';
    final effectiveIsOp = isOp ?? (post.floor == 1);
    final effectiveExplicit =
        explicitBookmark ||
        (existing?.explicitBookmark ?? false) ||
        effectiveNoteText.trim().isNotEmpty;

    final companion = LocalPostNoteTableCompanion.insert(
      siteId: siteId,
      threadId: threadId,
      postId: post.id,
      floor: Value<int?>(post.floor ?? existing?.floor),
      page: Value<int?>(page ?? existing?.page),
      boardId: boardId,
      boardName: resolvedBoardName,
      threadTitle: threadTitle.isNotEmpty
          ? threadTitle
          : (existing?.threadTitle ?? ''),
      authorId: post.authorId,
      authorName: post.authorName,
      isOp: Value<bool>(effectiveIsOp),
      postedAtMs: post.postedAt.toUtc().millisecondsSinceEpoch,
      savedAtMs: effectiveSavedAtMs,
      updatedAtMs: nowMs,
      contentJson: ContentCodec.encode(post.content),
      rawHtml: Value<String>(post.rawHtml),
      parserVersion: Value<int>(parserVersion),
      contentHash: post.contentHash,
      plainText: plainText,
      noteText: Value<String>(effectiveNoteText),
      explicitBookmark: Value<bool>(effectiveExplicit),
      imageCount: Value<int>(images.length),
      coverImageUrl: Value<String?>(coverImage),
      clientTag: Value<String?>(post.clientTag),
      liveStatus: Value<String>(existing?.liveStatus ?? 'ok'),
      liveCheckedAtMs: Value<int?>(existing?.liveCheckedAtMs),
    );

    await db.into(db.localPostNoteTable).insertOnConflictUpdate(companion);

    return LocalPostNote(
      siteId: siteId,
      threadId: threadId,
      postId: post.id,
      floor: post.floor ?? existing?.floor,
      page: page ?? existing?.page,
      boardId: boardId,
      boardName: resolvedBoardName,
      threadTitle: threadTitle.isNotEmpty
          ? threadTitle
          : (existing?.threadTitle ?? ''),
      authorId: post.authorId,
      authorName: post.authorName,
      isOp: effectiveIsOp,
      postedAt: post.postedAt.toUtc(),
      savedAt: DateTime.fromMillisecondsSinceEpoch(
        effectiveSavedAtMs,
        isUtc: true,
      ),
      updatedAt: now,
      content: post.content,
      plainText: plainText,
      contentHash: post.contentHash,
      noteText: effectiveNoteText,
      explicitBookmark: effectiveExplicit,
      imageCount: images.length,
      coverImageUrl: coverImage,
      clientTag: post.clientTag,
      liveStatus: LocalPostNoteLiveStatus.parse(existing?.liveStatus),
      liveEditedAt: existing?.liveCheckedAtMs == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(
              existing!.liveCheckedAtMs!,
              isUtc: true,
            ),
      rawHtml: post.rawHtml,
      parserVersion: parserVersion,
    );
  }

  /// Restores a previously deleted [LocalPostNote] verbatim (used by `[撤销]`).
  Future<void> restorePostNote(LocalPostNote note) async {
    await db
        .into(db.localPostNoteTable)
        .insertOnConflictUpdate(
          LocalPostNoteTableCompanion.insert(
            siteId: note.siteId,
            threadId: note.threadId,
            postId: note.postId,
            floor: Value<int?>(note.floor),
            page: Value<int?>(note.page),
            boardId: note.boardId,
            boardName: note.boardName,
            threadTitle: note.threadTitle,
            authorId: note.authorId,
            authorName: note.authorName,
            isOp: Value<bool>(note.isOp),
            postedAtMs: note.postedAt.toUtc().millisecondsSinceEpoch,
            savedAtMs: note.savedAt.toUtc().millisecondsSinceEpoch,
            updatedAtMs: note.updatedAt.toUtc().millisecondsSinceEpoch,
            contentJson: ContentCodec.encode(note.content),
            rawHtml: Value<String>(note.rawHtml),
            parserVersion: Value<int>(
              note.parserVersion > 0 ? note.parserVersion : 1,
            ),
            contentHash: note.contentHash,
            plainText: note.plainText,
            noteText: Value<String>(note.noteText),
            explicitBookmark: Value<bool>(note.explicitBookmark),
            imageCount: Value<int>(note.imageCount),
            coverImageUrl: Value<String?>(note.coverImageUrl),
            clientTag: Value<String?>(note.clientTag),
            liveStatus: Value<String>(note.liveStatus.name),
            liveCheckedAtMs: Value<int?>(
              note.liveEditedAt?.toUtc().millisecondsSinceEpoch,
            ),
          ),
        );
  }

  /// Updates only the L1 short annotation (`noteText`) on an existing snapshot.
  /// Passing empty/whitespace-only clears the note while keeping the snapshot.
  Future<void> updateNoteText(String postId, String noteText) async {
    final nowMs = _clock().millisecondsSinceEpoch;
    final trimmed = noteText.trim();
    await (db.update(
      db.localPostNoteTable,
    )..where((t) => t.siteId.equals(siteId) & t.postId.equals(postId))).write(
      LocalPostNoteTableCompanion(
        noteText: Value<String>(trimmed),
        explicitBookmark: trimmed.isNotEmpty
            ? const Value<bool>(true)
            : const Value<bool>.absent(),
        updatedAtMs: Value<int>(nowMs),
      ),
    );
  }

  /// Explicitly toggles `explicit_bookmark` on an existing floor snapshot
  /// without removing sentence highlights.
  Future<void> setExplicitBookmark(String postId, bool explicit) async {
    final nowMs = _clock().millisecondsSinceEpoch;
    await (db.update(
      db.localPostNoteTable,
    )..where((t) => t.siteId.equals(siteId) & t.postId.equals(postId))).write(
      LocalPostNoteTableCompanion(
        explicitBookmark: Value<bool>(explicit),
        updatedAtMs: Value<int>(nowMs),
      ),
    );
  }

  /// Removes a single local post snapshot & note. Returns the removed record so
  /// callers can offer one-tap `[撤销]`.
  Future<LocalPostNote?> deletePostNote(String postId) async {
    return db.transaction(() async {
      final existing =
          await (db.select(db.localPostNoteTable)..where(
                (t) => t.siteId.equals(siteId) & t.postId.equals(postId),
              ))
              .getSingleOrNull();
      if (existing == null) return null;
      final mapped = await _rowToNote(existing);
      await (db.delete(
        db.localPostHighlightTable,
      )..where((t) => t.siteId.equals(siteId) & t.postId.equals(postId))).go();
      await (db.delete(
        db.localPostNoteTable,
      )..where((t) => t.siteId.equals(siteId) & t.postId.equals(postId))).go();
      return mapped;
    });
  }

  /// Restores a previously deleted snapshot together with its highlights
  /// atomically inside a single transaction (used by `[撤销]`).
  Future<void> restorePostNoteWithHighlights(
    LocalPostNote note,
    List<LocalPostHighlight> highlights,
  ) async {
    await db.transaction(() async {
      await restorePostNote(note);
      for (final hl in highlights) {
        await _insertHighlightRow(hl);
      }
    });
  }

  // ---------------------------------------------------------------------------
  // Multi-color sentence highlights & inline notes (`local_post_highlight`)
  // ---------------------------------------------------------------------------

  /// Compare against the current content, so even an edited post with shifted
  /// offsets resolves to its original highlight.
  Future<LocalPostHighlight?> highlightAt({
    required String postId,
    required Content content,
    required String exactText,
    required int blockIndex,
    required int startOffset,
    required int endOffset,
  }) async {
    final rows = await loadHighlightsForPost(postId);
    return rows.where((row) {
      if (row.exactText != exactText) return false;
      final anchor = reanchorHighlight(content, row);
      return anchor.blockIndex == blockIndex &&
          anchor.startOffset == startOffset &&
          anchor.endOffset == endOffset;
    }).firstOrNull;
  }

  Future<void> _checkNewAiHighlight(
    LocalPostHighlight hl,
    Content content,
  ) async {
    if (!hl.isAi) return;
    final existing = await highlightAt(
      postId: hl.postId,
      content: content,
      exactText: hl.exactText,
      blockIndex: hl.blockIndex,
      startOffset: hl.startOffset,
      endOffset: hl.endOffset,
    );
    if (existing != null && existing.id != hl.id) {
      throw const HighlightConflictException();
    }
  }

  /// Creates or updates a sentence highlight inside a single transaction.
  /// If the target post has no `local_post_note` snapshot yet, automatically
  /// creates a permanent anti-rot snapshot with `explicitBookmark = false`;
  /// if a snapshot already exists, preserves its `explicitBookmark` and
  /// `noteText` untouched.
  Future<LocalPostHighlight> upsertHighlight({
    required String id,
    required String threadId,
    required String threadTitle,
    required String boardId,
    required Post post,
    required HighlightColor color,
    HighlightOrigin origin = HighlightOrigin.user,
    String aiMode = '',
    required int blockIndex,
    required int startOffset,
    required int endOffset,
    required String exactText,
    String prefix = '',
    String suffix = '',
    String noteText = '',
    String? boardName,
    int? page,
    bool? isOp,
  }) async {
    final now = _clock();
    final nowMs = now.millisecondsSinceEpoch;
    final normalizedNote = noteText.trim();
    final resolvedBoardName = (boardName != null && boardName.trim().isNotEmpty)
        ? boardName.trim()
        : _boardNameFor(boardId);

    return db.transaction(() async {
      final existingNote =
          await (db.select(db.localPostNoteTable)..where(
                (t) => t.siteId.equals(siteId) & t.postId.equals(post.id),
              ))
              .getSingleOrNull();

      if (existingNote == null) {
        final images = post.content.collectImages();
        final coverImage = images.isEmpty
            ? null
            : (images.first.thumbUrl?.isNotEmpty == true
                  ? images.first.thumbUrl
                  : images.first.url);
        final plainText = post.content.plainText();
        final parserVersion = reparser?.currentParserVersion ?? 1;
        final effectiveIsOp = isOp ?? (post.floor == 1);
        await db
            .into(db.localPostNoteTable)
            .insertOnConflictUpdate(
              LocalPostNoteTableCompanion.insert(
                siteId: siteId,
                threadId: threadId,
                postId: post.id,
                floor: Value<int?>(post.floor),
                page: Value<int?>(page),
                boardId: boardId,
                boardName: resolvedBoardName,
                threadTitle: threadTitle,
                authorId: post.authorId,
                authorName: post.authorName,
                isOp: Value<bool>(effectiveIsOp),
                postedAtMs: post.postedAt.toUtc().millisecondsSinceEpoch,
                savedAtMs: nowMs,
                updatedAtMs: nowMs,
                contentJson: ContentCodec.encode(post.content),
                rawHtml: Value<String>(post.rawHtml),
                parserVersion: Value<int>(parserVersion),
                contentHash: post.contentHash,
                plainText: plainText,
                noteText: const Value<String>(''),
                explicitBookmark: const Value<bool>(false),
                imageCount: Value<int>(images.length),
                coverImageUrl: Value<String?>(coverImage),
                clientTag: Value<String?>(post.clientTag),
                liveStatus: const Value<String>('ok'),
                liveCheckedAtMs: const Value<int?>(null),
              ),
            );
      } else {
        // Keep existing explicitBookmark, noteText, and saved snapshot intact;
        // bump updatedAtMs so recent activity surfaces cleanly.
        await (db.update(
              db.localPostNoteTable,
            )..where((t) => t.siteId.equals(siteId) & t.postId.equals(post.id)))
            .write(LocalPostNoteTableCompanion(updatedAtMs: Value<int>(nowMs)));
      }

      final existingHl = await (db.select(
        db.localPostHighlightTable,
      )..where((t) => t.id.equals(id))).getSingleOrNull();
      final createdAtMs = existingHl?.createdAtMs ?? nowMs;

      final hl = LocalPostHighlight(
        id: id,
        siteId: siteId,
        threadId: threadId,
        postId: post.id,
        color: color,
        origin: origin,
        aiMode: aiMode,
        blockIndex: blockIndex,
        startOffset: startOffset,
        endOffset: endOffset,
        exactText: exactText,
        prefix: prefix,
        suffix: suffix,
        noteText: normalizedNote,
        createdAt: DateTime.fromMillisecondsSinceEpoch(
          createdAtMs,
          isUtc: true,
        ),
        updatedAt: now,
      );
      await _checkNewAiHighlight(hl, post.content);
      await _insertHighlightRow(hl);
      return hl;
    });
  }

  /// Upserts a highlight directly onto an already-saved [LocalPostNote] snapshot
  /// (for highlighting inside the offline snapshot desk / sheet).
  Future<LocalPostHighlight> upsertHighlightOnSnapshot({
    required String id,
    required LocalPostNote note,
    required HighlightColor color,
    HighlightOrigin origin = HighlightOrigin.user,
    String aiMode = '',
    required int blockIndex,
    required int startOffset,
    required int endOffset,
    required String exactText,
    String prefix = '',
    String suffix = '',
    String noteText = '',
  }) async {
    final now = _clock();
    final nowMs = now.millisecondsSinceEpoch;
    final normalizedNote = noteText.trim();
    return db.transaction(() async {
      final existingHl = await (db.select(
        db.localPostHighlightTable,
      )..where((t) => t.id.equals(id))).getSingleOrNull();
      final createdAtMs = existingHl?.createdAtMs ?? nowMs;
      final hl = LocalPostHighlight(
        id: id,
        siteId: note.siteId,
        threadId: note.threadId,
        postId: note.postId,
        color: color,
        origin: origin,
        aiMode: aiMode,
        blockIndex: blockIndex,
        startOffset: startOffset,
        endOffset: endOffset,
        exactText: exactText,
        prefix: prefix,
        suffix: suffix,
        noteText: normalizedNote,
        createdAt: DateTime.fromMillisecondsSinceEpoch(
          createdAtMs,
          isUtc: true,
        ),
        updatedAt: now,
      );
      await _checkNewAiHighlight(hl, note.content);
      final touched =
          await (db.update(db.localPostNoteTable)..where(
                (t) => t.siteId.equals(siteId) & t.postId.equals(note.postId),
              ))
              .write(
                LocalPostNoteTableCompanion(updatedAtMs: Value<int>(nowMs)),
              );
      if (touched != 1 || note.siteId != siteId) {
        throw const HighlightConflictException();
      }
      await _insertHighlightRow(hl);
      return hl;
    });
  }

  /// Restores a previously deleted highlight (used by `[撤销]`). If its owning
  /// snapshot is missing and [fallbackNote] is provided, restores both cleanly.
  Future<void> restoreHighlight(
    LocalPostHighlight highlight, {
    LocalPostNote? fallbackNote,
  }) async {
    await db.transaction(() async {
      if (fallbackNote != null) {
        final exists =
            await (db.select(db.localPostNoteTable)..where(
                  (t) =>
                      t.siteId.equals(fallbackNote.siteId) &
                      t.postId.equals(fallbackNote.postId),
                ))
                .getSingleOrNull();
        if (exists == null) {
          await restorePostNote(fallbackNote);
        }
      }
      await _insertHighlightRow(highlight);
    });
  }

  /// Changes the color of an existing highlight inside a single transaction.
  Future<void> updateHighlightColor(String id, HighlightColor color) async {
    final nowMs = _clock().millisecondsSinceEpoch;
    await db.transaction(() async {
      await (db.update(
        db.localPostHighlightTable,
      )..where((t) => t.siteId.equals(siteId) & t.id.equals(id))).write(
        LocalPostHighlightTableCompanion(
          color: Value<String>(color.key),
          updatedAtMs: Value<int>(nowMs),
        ),
      );
    });
  }

  /// Updates the sentence-level note text of a highlight (passing empty/blank
  /// clears the sentence note while keeping the highlight intact).
  Future<void> updateHighlightNote(String id, String noteText) async {
    final nowMs = _clock().millisecondsSinceEpoch;
    await db.transaction(() async {
      await (db.update(
        db.localPostHighlightTable,
      )..where((t) => t.siteId.equals(siteId) & t.id.equals(id))).write(
        LocalPostHighlightTableCompanion(
          noteText: Value<String>(noteText.trim()),
          updatedAtMs: Value<int>(nowMs),
        ),
      );
    });
  }

  /// Replace only the annotation, keeping the original selector and snapshot.
  Future<void> updateHighlightAiContent(
    String id, {
    required String noteText,
    required String aiMode,
    HighlightOrigin origin = HighlightOrigin.ai,
    HighlightColor color = HighlightColor.c4,
    LocalPostHighlight? expected,
  }) async {
    if (noteText.trim().isEmpty) return;
    final changed =
        await (db.update(db.localPostHighlightTable)..where((t) {
              final target = t.siteId.equals(siteId) & t.id.equals(id);
              if (expected == null) return target;
              // A new edit can share the same millisecond with the request.
              return target &
                  t.updatedAtMs.equals(
                    expected.updatedAt.millisecondsSinceEpoch,
                  ) &
                  t.noteText.equals(expected.noteText) &
                  t.origin.equals(expected.origin.key) &
                  t.aiMode.equals(expected.aiMode) &
                  t.color.equals(expected.color.key);
            }))
            .write(
              LocalPostHighlightTableCompanion(
                noteText: Value(noteText.trim()),
                aiMode: Value(aiMode),
                origin: Value(origin.key),
                color: Value(color.key),
                updatedAtMs: Value(_clock().millisecondsSinceEpoch),
              ),
            );
    if (changed != 1) throw const HighlightConflictException();
  }

  /// Deletes a single highlight and reports whether its owning snapshot was
  /// implicit (`!explicitBookmark && !hasNote`) and now has zero remaining
  /// highlights. When [cleanupEmptyImplicitSnapshot] is true, removes that
  /// orphaned implicit snapshot in the same transaction.
  Future<DeletedHighlightResult?> deleteHighlight(
    String id, {
    bool cleanupEmptyImplicitSnapshot = false,
  }) async {
    return db.transaction(() async {
      final row =
          await (db.select(db.localPostHighlightTable)
                ..where((t) => t.siteId.equals(siteId) & t.id.equals(id)))
              .getSingleOrNull();
      if (row == null) return null;
      final mapped = _rowToHighlight(row);

      await (db.delete(
        db.localPostHighlightTable,
      )..where((t) => t.siteId.equals(siteId) & t.id.equals(id))).go();

      final remainingRow = await db
          .customSelect(
            'SELECT COUNT(*) AS cnt FROM local_post_highlight '
            'WHERE site_id = ? AND post_id = ?',
            variables: <Variable<Object>>[
              Variable.withString(siteId),
              Variable.withString(row.postId),
            ],
          )
          .getSingle();
      final remaining = remainingRow.read<int>('cnt');
      var implicitEmpty = false;
      if (remaining == 0) {
        final noteRow =
            await (db.select(db.localPostNoteTable)..where(
                  (t) => t.siteId.equals(siteId) & t.postId.equals(row.postId),
                ))
                .getSingleOrNull();
        if (noteRow != null &&
            !noteRow.explicitBookmark &&
            noteRow.noteText.trim().isEmpty) {
          implicitEmpty = true;
          if (cleanupEmptyImplicitSnapshot) {
            await (db.delete(db.localPostNoteTable)..where(
                  (t) => t.siteId.equals(siteId) & t.postId.equals(row.postId),
                ))
                .go();
          }
        }
      }
      return DeletedHighlightResult(
        highlight: mapped,
        implicitSnapshotBecameEmpty: implicitEmpty,
      );
    });
  }

  /// Watches all highlights in a thread, ordered by block, offset, createdAt.
  Stream<List<LocalPostHighlight>> watchHighlightsForThread(String threadId) {
    final query = db.select(db.localPostHighlightTable)
      ..where((t) => t.siteId.equals(siteId) & t.threadId.equals(threadId))
      ..orderBy([
        (t) => OrderingTerm.asc(t.blockIndex),
        (t) => OrderingTerm.asc(t.startOffset),
        (t) => OrderingTerm.asc(t.createdAtMs),
      ]);
    return query.watch().map((rows) => rows.map(_rowToHighlight).toList());
  }

  /// Watches all highlights for a single post.
  Stream<List<LocalPostHighlight>> watchHighlightsForPost(String postId) {
    final query = db.select(db.localPostHighlightTable)
      ..where((t) => t.siteId.equals(siteId) & t.postId.equals(postId))
      ..orderBy([
        (t) => OrderingTerm.asc(t.blockIndex),
        (t) => OrderingTerm.asc(t.startOffset),
        (t) => OrderingTerm.asc(t.createdAtMs),
      ]);
    return query.watch().map((rows) => rows.map(_rowToHighlight).toList());
  }

  /// One-shot load of highlights for a single post.
  Future<List<LocalPostHighlight>> loadHighlightsForPost(String postId) async {
    final rows =
        await (db.select(db.localPostHighlightTable)
              ..where((t) => t.siteId.equals(siteId) & t.postId.equals(postId))
              ..orderBy([
                (t) => OrderingTerm.asc(t.blockIndex),
                (t) => OrderingTerm.asc(t.startOffset),
                (t) => OrderingTerm.asc(t.createdAtMs),
              ]))
            .get();
    return rows.map(_rowToHighlight).toList();
  }

  /// One-shot load of all notes & highlights belonging to a single thread
  /// (used for Markdown export so filtered views still export the full thread).
  Future<List<LocalPostNoteWithHighlights>> loadThreadNotesWithHighlights(
    String threadId,
  ) async {
    final noteRows =
        await (db.select(db.localPostNoteTable)
              ..where(
                (t) => t.siteId.equals(siteId) & t.threadId.equals(threadId),
              )
              ..orderBy([
                (t) => OrderingTerm.asc(t.floor),
                (t) => OrderingTerm.asc(t.savedAtMs),
              ]))
            .get();
    final hlRows =
        await (db.select(db.localPostHighlightTable)
              ..where(
                (t) => t.siteId.equals(siteId) & t.threadId.equals(threadId),
              )
              ..orderBy([
                (t) => OrderingTerm.asc(t.blockIndex),
                (t) => OrderingTerm.asc(t.startOffset),
                (t) => OrderingTerm.asc(t.createdAtMs),
              ]))
            .get();
    final hlByPost = <String, List<LocalPostHighlight>>{};
    for (final row in hlRows) {
      hlByPost
          .putIfAbsent(row.postId, () => <LocalPostHighlight>[])
          .add(_rowToHighlight(row));
    }
    final notes = await _mapNoteRows(noteRows);
    return <LocalPostNoteWithHighlights>[
      for (final n in notes)
        LocalPostNoteWithHighlights(
          note: n,
          highlights: hlByPost[n.postId] ?? const <LocalPostHighlight>[],
        ),
    ];
  }

  /// Watches summary counts for the Collections Tab 1 quick-filter rail
  /// (`全部` / `整楼 N` / 4 highlight colors `N`).
  Stream<NoteHighlightRailCounts> watchNoteHighlightRailCounts() {
    const sql = '''
      SELECT
        (SELECT COUNT(*) FROM local_post_note WHERE site_id = ?) AS total_floors,
        (SELECT COUNT(*) FROM local_post_note
         WHERE site_id = ? AND explicit_bookmark = 1) AS explicit_floors,
        (SELECT COUNT(*) FROM local_post_highlight WHERE site_id = ?) AS total_hl,
        (SELECT COUNT(*) FROM local_post_highlight
         WHERE site_id = ? AND color = 'c1') AS c1_cnt,
        (SELECT COUNT(*) FROM local_post_highlight
         WHERE site_id = ? AND color = 'c2') AS c2_cnt,
        (SELECT COUNT(*) FROM local_post_highlight
         WHERE site_id = ? AND color = 'c3') AS c3_cnt,
        (SELECT COUNT(*) FROM local_post_highlight
         WHERE site_id = ? AND color = 'c4') AS c4_cnt
    ''';
    return db
        .customSelect(
          sql,
          variables: List<Variable<Object>>.filled(
            7,
            Variable.withString(siteId),
          ),
          readsFrom: <ResultSetImplementation<dynamic, dynamic>>{
            db.localPostNoteTable,
            db.localPostHighlightTable,
          },
        )
        .watchSingle()
        .map(
          (row) => NoteHighlightRailCounts(
            totalFloors: row.read<int>('total_floors'),
            explicitBookmarkFloors: row.read<int>('explicit_floors'),
            totalHighlights: row.read<int>('total_hl'),
            colorHighlightCounts: <HighlightColor, int>{
              HighlightColor.c1: row.read<int>('c1_cnt'),
              HighlightColor.c2: row.read<int>('c2_cnt'),
              HighlightColor.c3: row.read<int>('c3_cnt'),
              HighlightColor.c4: row.read<int>('c4_cnt'),
            },
          ),
        );
  }

  /// Watches aggregated floor snapshots paired with their sentence highlights.
  /// Supports 0ms SQLite-pushed search across `local_post_note` AND
  /// `local_post_highlight` (`exact_text` / `note_text`), plus board,
  /// annotated-only (floor note OR sentence note), explicit-bookmark-only,
  /// and highlight-color filters.
  Stream<List<LocalPostNoteWithHighlights>> watchNotesWithHighlights({
    String? search,
    String? boardId,
    bool annotatedOnly = false,
    bool explicitBookmarkOnly = false,
    HighlightColor? highlightColor,
    HighlightOrigin? origin,
  }) {
    final normalizedSearch = search?.trim() ?? '';
    final normalizedBoard = boardId?.trim() ?? '';
    final whereClauses = <String>['n.site_id = ?'];
    final vars = <Variable<Object>>[Variable.withString(siteId)];

    if (normalizedBoard.isNotEmpty) {
      whereClauses.add('n.board_id = ?');
      vars.add(Variable.withString(normalizedBoard));
    }
    if (explicitBookmarkOnly) {
      whereClauses.add('n.explicit_bookmark = 1');
    }
    if (highlightColor != null || origin != null) {
      final filter = StringBuffer(
        'EXISTS (SELECT 1 FROM local_post_highlight h '
        'WHERE h.site_id = n.site_id AND h.post_id = n.post_id',
      );
      if (highlightColor != null) {
        filter.write(' AND h.color = ?');
        vars.add(Variable.withString(highlightColor.key));
      }
      if (origin != null) {
        filter.write(' AND h.origin = ?');
        vars.add(Variable.withString(origin.key));
      }
      whereClauses.add(
        origin == HighlightOrigin.user && highlightColor == null
            ? '(LENGTH(TRIM(n.note_text)) > 0 OR $filter))'
            : '$filter)',
      );
    }
    if (annotatedOnly) {
      whereClauses.add(
        '(LENGTH(TRIM(n.note_text)) > 0 OR EXISTS ('
        'SELECT 1 FROM local_post_highlight h '
        'WHERE h.site_id = n.site_id AND h.post_id = n.post_id '
        'AND LENGTH(TRIM(h.note_text)) > 0))',
      );
    }
    if (normalizedSearch.isNotEmpty) {
      for (final term in _splitTerms(normalizedSearch)) {
        final floorNum = term.startsWith('#')
            ? int.tryParse(term.substring(1))
            : int.tryParse(term);
        final termParts = <String>[
          'instr(lower(n.thread_title), lower(?)) > 0',
          'instr(lower(n.author_name), lower(?)) > 0',
          'instr(lower(n.board_name), lower(?)) > 0',
          'instr(lower(n.plain_text), lower(?)) > 0',
          'instr(lower(n.note_text), lower(?)) > 0',
          'EXISTS (SELECT 1 FROM local_post_highlight h '
              'WHERE h.site_id = n.site_id AND h.post_id = n.post_id '
              'AND (instr(lower(h.exact_text), lower(?)) > 0 '
              'OR instr(lower(h.note_text), lower(?)) > 0))',
        ];
        for (var i = 0; i < 7; i++) {
          vars.add(Variable.withString(term));
        }
        if (floorNum != null) {
          termParts.add('n.floor = ?');
          vars.add(Variable.withInt(floorNum));
        }
        whereClauses.add('(${termParts.join(' OR ')})');
      }
    }

    final sql =
        '''
      SELECT n.post_id
      FROM local_post_note n
      WHERE ${whereClauses.join(' AND ')}
      ORDER BY n.saved_at_ms DESC
    ''';

    return db
        .customSelect(
          sql,
          variables: vars,
          readsFrom: <ResultSetImplementation<dynamic, dynamic>>{
            db.localPostNoteTable,
            db.localPostHighlightTable,
          },
        )
        .watch()
        .asyncMap((idRows) async {
          if (idRows.isEmpty) return const <LocalPostNoteWithHighlights>[];
          final orderedPostIds = <String>[
            for (final r in idRows) r.read<String>('post_id'),
          ];
          final noteRows =
              await (db.select(db.localPostNoteTable)..where(
                    (t) =>
                        t.siteId.equals(siteId) & t.postId.isIn(orderedPostIds),
                  ))
                  .get();
          final hlRows =
              await (db.select(db.localPostHighlightTable)
                    ..where(
                      (t) =>
                          t.siteId.equals(siteId) &
                          t.postId.isIn(orderedPostIds),
                    )
                    ..orderBy([
                      (t) => OrderingTerm.asc(t.blockIndex),
                      (t) => OrderingTerm.asc(t.startOffset),
                      (t) => OrderingTerm.asc(t.createdAtMs),
                    ]))
                  .get();
          final noteById = <String, LocalPostNote>{};
          for (final row in noteRows) {
            noteById[row.postId] = await _rowToNote(row);
          }
          final hlByPost = <String, List<LocalPostHighlight>>{};
          for (final row in hlRows) {
            hlByPost
                .putIfAbsent(row.postId, () => <LocalPostHighlight>[])
                .add(_rowToHighlight(row));
          }
          return <LocalPostNoteWithHighlights>[
            for (final pid in orderedPostIds)
              if (noteById[pid] case final note?)
                LocalPostNoteWithHighlights(
                  note: note,
                  highlights: hlByPost[pid] ?? const <LocalPostHighlight>[],
                ),
          ];
        });
  }

  /// Reads a single local post snapshot by [postId].
  Future<LocalPostNote?> loadPostNote(String postId) async {
    final row =
        await (db.select(db.localPostNoteTable)
              ..where((t) => t.siteId.equals(siteId) & t.postId.equals(postId)))
            .getSingleOrNull();
    if (row == null) return null;
    return _rowToNote(row);
  }

  /// Loads the latest cached live post text from `post_cache` so the UI can
  /// display an optional lightweight diff hint when `liveStatus == edited`.
  Future<String?> loadLiveCachedPlainText(String postId) async {
    final row =
        await (db.select(db.postCacheTable)
              ..where((t) => t.siteId.equals(siteId) & t.postId.equals(postId)))
            .getSingleOrNull();
    if (row == null || row.isDeleted) return null;
    try {
      final content = ContentCodec.decode(row.contentJson);
      return content.plainText();
    } catch (_) {
      return null;
    }
  }

  // ---------------------------------------------------------------------------
  // Internals
  // ---------------------------------------------------------------------------

  Future<void> _insertHighlightRow(LocalPostHighlight hl) async {
    await db
        .into(db.localPostHighlightTable)
        .insertOnConflictUpdate(
          LocalPostHighlightTableCompanion.insert(
            id: hl.id,
            siteId: hl.siteId,
            threadId: hl.threadId,
            postId: hl.postId,
            color: hl.color.key,
            origin: Value(hl.origin.key),
            aiMode: Value(hl.aiMode),
            blockIndex: hl.blockIndex,
            startOffset: hl.startOffset,
            endOffset: hl.endOffset,
            exactText: hl.exactText,
            prefix: Value<String>(hl.prefix),
            suffix: Value<String>(hl.suffix),
            noteText: Value<String>(hl.noteText),
            createdAtMs: hl.createdAt.toUtc().millisecondsSinceEpoch,
            updatedAtMs: hl.updatedAt.toUtc().millisecondsSinceEpoch,
          ),
        );
  }

  LocalPostHighlight _rowToHighlight(LocalPostHighlightRow row) {
    return LocalPostHighlight(
      id: row.id,
      siteId: row.siteId,
      threadId: row.threadId,
      postId: row.postId,
      color: HighlightColor.parse(row.color),
      origin: HighlightOrigin.parse(row.origin),
      aiMode: row.aiMode,
      blockIndex: row.blockIndex,
      startOffset: row.startOffset,
      endOffset: row.endOffset,
      exactText: row.exactText,
      prefix: row.prefix,
      suffix: row.suffix,
      noteText: row.noteText,
      createdAt: DateTime.fromMillisecondsSinceEpoch(
        row.createdAtMs,
        isUtc: true,
      ),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(
        row.updatedAtMs,
        isUtc: true,
      ),
    );
  }

  Future<List<LocalPostNote>> _mapNoteRows(List<LocalPostNoteRow> rows) async {
    final out = <LocalPostNote>[];
    for (final row in rows) {
      out.add(await _rowToNote(row));
    }
    return out;
  }

  Future<LocalPostNote> _rowToNote(LocalPostNoteRow row) async {
    var content = ContentCodec.decode(row.contentJson);
    var plainText = row.plainText;
    var parserVersion = row.parserVersion;

    final activeReparser = reparser;
    if (activeReparser != null &&
        row.rawHtml.isNotEmpty &&
        row.parserVersion < activeReparser.currentParserVersion) {
      try {
        final reparsed = await activeReparser.reparse(row.rawHtml);
        content = reparsed.content;
        plainText = content.plainText();
        parserVersion = activeReparser.currentParserVersion;
        // Write back upgraded parse representation while keeping original
        // snapshot `contentHash`, `rawHtml`, `noteText`, and `liveStatus` intact.
        await (db.update(db.localPostNoteTable)..where(
              (t) =>
                  t.siteId.equals(row.siteId) &
                  t.postId.equals(row.postId) &
                  t.rawHtml.equals(row.rawHtml) &
                  t.parserVersion.equals(row.parserVersion),
            ))
            .write(
              LocalPostNoteTableCompanion(
                contentJson: Value<String>(ContentCodec.encode(content)),
                plainText: Value<String>(plainText),
                parserVersion: Value<int>(parserVersion),
              ),
            );
      } catch (_) {
        // Keep stored Content JSON if reparse fails.
      }
    }

    return LocalPostNote(
      siteId: row.siteId,
      threadId: row.threadId,
      postId: row.postId,
      floor: row.floor,
      page: row.page,
      boardId: row.boardId,
      boardName: row.boardName.isNotEmpty
          ? row.boardName
          : _boardNameFor(row.boardId),
      threadTitle: row.threadTitle,
      authorId: row.authorId,
      authorName: row.authorName,
      isOp: row.isOp,
      postedAt: DateTime.fromMillisecondsSinceEpoch(
        row.postedAtMs,
        isUtc: true,
      ),
      savedAt: DateTime.fromMillisecondsSinceEpoch(row.savedAtMs, isUtc: true),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(
        row.updatedAtMs,
        isUtc: true,
      ),
      content: content,
      plainText: plainText,
      contentHash: row.contentHash,
      noteText: row.noteText,
      explicitBookmark: row.explicitBookmark,
      imageCount: row.imageCount,
      coverImageUrl: row.coverImageUrl,
      clientTag: row.clientTag,
      liveStatus: LocalPostNoteLiveStatus.parse(row.liveStatus),
      liveEditedAt: row.liveCheckedAtMs == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(
              row.liveCheckedAtMs!,
              isUtc: true,
            ),
      rawHtml: row.rawHtml,
      parserVersion: parserVersion,
    );
  }

  EnrichedFavoriteThread _mapEnrichedFavoriteRow(QueryRow row) {
    final siteId = row.read<String>('site_id');
    final threadId = row.read<String>('thread_id');
    final metaTid = row.readNullable<String>('meta_tid');
    final hasLocalMeta = metaTid != null && metaTid.isNotEmpty;

    final favBoardId = row.read<String>('fav_board_id');
    final metaBoardId = row.readNullable<String>('meta_board_id') ?? '';
    final boardId = metaBoardId.isNotEmpty ? metaBoardId : favBoardId;

    final favBoardName = row.read<String>('fav_board_name');
    final boardName = favBoardName.isNotEmpty
        ? favBoardName
        : _boardNameFor(boardId);

    final favTitle = row.read<String>('fav_title');
    final metaTitle = row.readNullable<String>('meta_title') ?? '';
    final title = metaTitle.isNotEmpty ? metaTitle : favTitle;

    final favReplies = row.read<int>('fav_reply_count');
    final metaReplies = row.readNullable<int>('meta_reply_count') ?? 0;
    final replyCount = favReplies >= metaReplies ? favReplies : metaReplies;

    final favLastPostMs = row.readNullable<int>('fav_last_post_at_ms');
    final metaLastPostMs = row.readNullable<int>('meta_last_post_at_ms');
    final bestLastPostMs = _maxNullable(favLastPostMs, metaLastPostMs);

    final favLastPoster = row.readNullable<String>('fav_last_poster');
    final metaLastPoster = row.readNullable<String>('meta_last_poster_name');
    final lastPoster = (favLastPoster != null && favLastPoster.isNotEmpty)
        ? favLastPoster
        : ((metaLastPoster != null && metaLastPoster.isNotEmpty)
              ? metaLastPoster
              : null);

    final createdMs = row.readNullable<int>('meta_created_date_ms');
    final openedMs = row.readNullable<int>('last_opened_at_ms');

    final trade = _trade;
    final tradeSignal = (trade != null && trade.applies(boardId))
        ? TradeSignalExtractor.extract(title)
        : null;

    return EnrichedFavoriteThread(
      siteId: siteId,
      threadId: threadId,
      favId: row.readNullable<String>('fav_id'),
      title: title,
      boardId: boardId,
      boardName: boardName,
      replyCount: replyCount,
      lastPostAt: bestLastPostMs == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(bestLastPostMs, isUtc: true),
      lastPoster: lastPoster,
      pageOrder: row.read<int>('page_order'),
      syncedAt: DateTime.fromMillisecondsSinceEpoch(
        row.read<int>('synced_at_ms'),
        isUtc: true,
      ),
      hasLocalMeta: hasLocalMeta,
      authorName: row.readNullable<String>('meta_author_name'),
      authorId: row.readNullable<String>('meta_author_id'),
      createdDate: createdMs == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(createdMs, isUtc: true),
      viewCount: row.readNullable<int>('meta_view_count'),
      typeLabel: row.readNullable<String>('meta_type_label'),
      hasImage: row.readNullable<bool>('meta_has_image') ?? false,
      hasAttachment: row.readNullable<bool>('meta_has_attachment') ?? false,
      isDigest: row.readNullable<bool>('meta_is_digest') ?? false,
      tradeSignal: tradeSignal,
      lastReadPostId: row.readNullable<String>('last_read_post_id'),
      lastReadReplyCount: row.readNullable<int>('last_read_reply_count'),
      lastOpenedAt: openedMs == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(openedMs, isUtc: true),
      hasAiSummary: row.read<int>('has_ai_summary') > 0,
      noteCount: row.read<int>('note_count'),
    );
  }

  String _boardNameFor(String boardId) {
    if (boardId.isEmpty) return '';
    final cat = catalog;
    if (cat == null) return '';
    for (final b in cat.boards) {
      if (b.id == boardId) return b.name;
    }
    return '';
  }

  static List<String> _splitTerms(String query) {
    return query
        .trim()
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .where((s) => s.isNotEmpty)
        .toList();
  }

  static int? _maxNullable(int? a, int? b) {
    if (a == null) return b;
    if (b == null) return a;
    return a >= b ? a : b;
  }
}
