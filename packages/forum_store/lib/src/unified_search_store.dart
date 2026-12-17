import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:forum_core/forum_core.dart';

import 'database.dart';

/// Unified local search source categories (6 asset types + `all`).
enum LocalSearchCategory { all, post, thread, note, favorite, footprint, ai }

/// One unified local search hit across all 6 local asset stores.
final class UnifiedLocalHit {
  const UnifiedLocalHit({
    required this.id,
    required this.category,
    required this.title,
    required this.snippet,
    required this.authorName,
    required this.boardId,
    required this.timestampMs,
    this.boardName,
    this.threadId,
    this.postId,
    this.floor,
    this.page,
    this.artifactId,
    this.artifactKind,
    this.noteExcerpt,
    this.metaLabel,
    this.imageUrl,
    this.imageKey,
    this.sortKey,
    this.imageIndex,
    this.isAiChannel = false,
  });

  final String id;
  final LocalSearchCategory category;
  final String title;
  final String snippet;
  final String authorName;
  final String boardId;
  final String? boardName;
  final int timestampMs;
  final String? threadId;
  final String? postId;
  final int? floor;
  final int? page;
  final String? artifactId;
  final String? artifactKind;
  final String? noteExcerpt;
  final String? metaLabel;
  final int? sortKey;
  final String? imageKey, imageUrl;
  final int? imageIndex;
  final bool isAiChannel;
}

/// Aggregated result returned by [UnifiedLocalSearchStore.searchAll].
final class UnifiedLocalSearchResult {
  const UnifiedLocalSearchResult({
    required this.query,
    required this.hits,
    required this.counts,
  });

  final String query;
  final List<UnifiedLocalHit> hits;
  final Map<LocalSearchCategory, int> counts;

  int countFor(LocalSearchCategory category) => counts[category] ?? 0;

  List<UnifiedLocalHit> hitsFor(LocalSearchCategory category) {
    if (category == LocalSearchCategory.all) return hits;
    return hits.where((h) => h.category == category).toList(growable: false);
  }
}

/// One match inside a thread's locally cached pages (zero-network in-thread find).
final class ThreadFloorSearchHit {
  const ThreadFloorSearchHit({
    required this.postId,
    required this.sortKey,
    required this.authorName,
    required this.snippet,
    this.floor,
    this.page,
    this.imageIndex,
    this.isLocalImageText = false,
    this.matchCount = 1,
  });

  final String postId;
  final int sortKey;
  final int? floor;
  final int? page;
  final String authorName;
  final String snippet;
  final int? imageIndex;
  final bool isLocalImageText;
  final int matchCount;
}

/// Result of in-thread cached-page search.
final class ThreadCachedSearchResult {
  const ThreadCachedSearchResult({
    required this.hits,
    required this.cachedPagesCount,
    required this.totalPages,
  });

  final List<ThreadFloorSearchHit> hits;
  final int cachedPagesCount;
  final int totalPages;

  bool get hasUncachedPages => totalPages > cachedPagesCount;
}

/// Zero-network unified local full-text search across:
/// 1. `post_cache` (FTS5 trigram + short-term fallback + lazy backfill of `plain_text`)
/// 2. `thread_meta` (title, author, type label)
/// 3. `local_post_note` + `local_post_highlight` (highlights, quotes, annotations)
/// 4. `forum_favorite_thread` (remote favorites mirror)
/// 5. `read_state` + `daily_read_log` (reading footprint)
/// 6. `ai_summary` + `ai_living_artifact` (AI archive channel)
class UnifiedLocalSearchStore {
  UnifiedLocalSearchStore(this.db, {required this.siteId});

  final DejavuDatabase db;
  final String siteId;

  bool _backfilled = false;
  bool? _ftsAvailable;

  /// Lazily populates `post_cache.plain_text` for pre-v16 rows so FTS5 & LIKE
  /// queries cover legacy cached pages without blocking database open.
  Future<int> ensurePlainTextBackfilled({int batchSize = 160}) async {
    if (_backfilled) return 0;
    var updated = 0;
    while (true) {
      final rows = await db
          .customSelect(
            'SELECT site_id, post_id, content_json FROM post_cache '
            'WHERE site_id = ? AND is_deleted = 0 AND plain_text = \'\' '
            'LIMIT ?',
            variables: <Variable<Object>>[
              Variable.withString(siteId),
              Variable.withInt(batchSize),
            ],
          )
          .get();
      if (rows.isEmpty) {
        _backfilled = true;
        break;
      }
      await db.transaction(() async {
        for (final row in rows) {
          final postId = row.read<String>('post_id');
          final contentJson = row.read<String>('content_json');
          var plain = ' ';
          try {
            final extracted = ContentCodec.decode(
              contentJson,
            ).plainText().trim();
            if (extracted.isNotEmpty) plain = extracted;
          } catch (_) {
            // Keep sentinel space so malformed legacy rows are not re-scanned.
          }
          await db.customUpdate(
            'UPDATE post_cache SET plain_text = ? '
            'WHERE site_id = ? AND post_id = ?',
            variables: <Variable<Object>>[
              Variable.withString(plain),
              Variable.withString(siteId),
              Variable.withString(postId),
            ],
            updates: <TableInfo<Table, Object?>>{db.postCacheTable},
          );
          updated++;
        }
      });
      if (rows.length < batchSize) {
        _backfilled = true;
        break;
      }
    }
    return updated;
  }

  /// Searches all 6 local asset classes simultaneously (0ms local SQLite).
  Future<UnifiedLocalSearchResult> searchAll(
    String rawQuery, {
    LocalSearchCategory category = LocalSearchCategory.all,
    String? boardId,
    Set<String>? allowedBoardIds,
    int perCategoryLimit = 25,
  }) async {
    final trimmed = rawQuery.trim();
    final terms = _splitTerms(trimmed);
    if (terms.isEmpty) {
      return UnifiedLocalSearchResult(
        query: trimmed,
        hits: const <UnifiedLocalHit>[],
        counts: const <LocalSearchCategory, int>{
          LocalSearchCategory.all: 0,
          LocalSearchCategory.post: 0,
          LocalSearchCategory.thread: 0,
          LocalSearchCategory.note: 0,
          LocalSearchCategory.favorite: 0,
          LocalSearchCategory.footprint: 0,
          LocalSearchCategory.ai: 0,
        },
      );
    }

    await ensurePlainTextBackfilled();

    final cleanBoard =
        (boardId == null ||
            boardId.trim().isEmpty ||
            boardId.trim().toLowerCase() == 'all')
        ? null
        : boardId.trim();

    // Always compute all 6 categories so the scope chips display accurate live counts.
    final results = await Future.wait<List<UnifiedLocalHit>>(
      <Future<List<UnifiedLocalHit>>>[
        _searchPosts(terms, boardId: cleanBoard, limit: perCategoryLimit),
        _searchThreads(terms, boardId: cleanBoard, limit: perCategoryLimit),
        _searchNotes(terms, boardId: cleanBoard, limit: perCategoryLimit),
        _searchFavorites(terms, boardId: cleanBoard, limit: perCategoryLimit),
        _searchFootprint(terms, boardId: cleanBoard, limit: perCategoryLimit),
        _searchAi(terms, boardId: cleanBoard, limit: perCategoryLimit),
        _imageHits(
          terms,
          boardId: cleanBoard,
          limit: perCategoryLimit,
          allowed: allowedBoardIds,
        ),
      ],
    );

    final effectiveAllowed =
        (allowedBoardIds != null && allowedBoardIds.isNotEmpty)
        ? allowedBoardIds
        : null;

    bool hitAllowed(UnifiedLocalHit hit) {
      if (effectiveAllowed == null) return true;
      if (hit.boardId.isEmpty) {
        // Non-board-scoped AI artifacts (e.g. adHocQa or legacy daily) remain
        // visible unless explicitly tied to a hidden board.
        if (hit.artifactId != null && hit.artifactId!.startsWith('daily:')) {
          final marker = hit.artifactId!.indexOf(':b:');
          if (marker >= 0) {
            final bid = hit.artifactId!.substring(marker + 3).trim();
            if (bid.isNotEmpty) return effectiveAllowed.contains(bid);
          }
        }
        return true;
      }
      return effectiveAllowed.contains(hit.boardId);
    }

    final posts = [
      ...results[0].where(hitAllowed),
      ...results[6].where((h) => !h.isAiChannel),
    ]..sort((a, b) => b.timestampMs.compareTo(a.timestampMs));
    if (posts.length > perCategoryLimit) posts.length = perCategoryLimit;
    final threads = results[1].where(hitAllowed).toList(growable: false);
    final notes = results[2].where(hitAllowed).toList(growable: false);
    final favorites = results[3].where(hitAllowed).toList(growable: false);
    final footprints = results[4].where(hitAllowed).toList(growable: false);
    final aiHits = [
      ...results[5].where(hitAllowed),
      ...results[6].where((h) => h.isAiChannel),
    ]..sort((a, b) => b.timestampMs.compareTo(a.timestampMs));
    if (aiHits.length > perCategoryLimit) aiHits.length = perCategoryLimit;

    final allHits = <UnifiedLocalHit>[
      ...posts,
      ...threads,
      ...notes,
      ...favorites,
      ...footprints,
      ...aiHits,
    ];

    final counts = <LocalSearchCategory, int>{
      LocalSearchCategory.all: allHits.length,
      LocalSearchCategory.post: posts.length,
      LocalSearchCategory.thread: threads.length,
      LocalSearchCategory.note: notes.length,
      LocalSearchCategory.favorite: favorites.length,
      LocalSearchCategory.footprint: footprints.length,
      LocalSearchCategory.ai: aiHits.length,
    };

    final filtered = category == LocalSearchCategory.all
        ? allHits
        : allHits.where((h) => h.category == category).toList(growable: false);

    return UnifiedLocalSearchResult(
      query: trimmed,
      hits: List<UnifiedLocalHit>.unmodifiable(filtered),
      counts: Map<LocalSearchCategory, int>.unmodifiable(counts),
    );
  }

  /// Zero-network search across all locally cached pages of [threadId],
  /// returning ordered matches plus `(cachedPagesCount, totalPages)` so the
  /// reader can honestly disclose uncached pages without crawling the server.
  Future<ThreadCachedSearchResult> searchThreadCachedPages(
    String threadId,
    String rawQuery,
  ) async {
    final terms = _splitTerms(rawQuery.trim());
    final meta =
        await (db.select(db.threadMetaTable)..where(
              (t) => t.siteId.equals(siteId) & t.threadId.equals(threadId),
            ))
            .getSingleOrNull();
    final pages =
        await (db.select(db.threadPageTable)
              ..where(
                (t) => t.siteId.equals(siteId) & t.threadId.equals(threadId),
              )
              ..orderBy([(t) => OrderingTerm.asc(t.page)]))
            .get();
    final totalPages = meta?.totalPages != null && meta!.totalPages! > 0
        ? meta.totalPages!
        : (pages.isEmpty ? 1 : pages.last.page);

    if (terms.isEmpty) {
      return ThreadCachedSearchResult(
        hits: const <ThreadFloorSearchHit>[],
        cachedPagesCount: pages.length,
        totalPages: totalPages,
      );
    }

    await ensurePlainTextBackfilled();

    final likeClauses = <String>[];
    final vars = <Variable<Object>>[
      Variable.withString(siteId),
      Variable.withString(threadId),
    ];
    for (final term in terms) {
      likeClauses.add(
        '(INSTR(LOWER(plain_text), ?) > 0 OR INSTR(LOWER(author_name), ?) > 0)',
      );
      vars
        ..add(Variable.withString(term))
        ..add(Variable.withString(term));
    }

    final rows = await db
        .customSelect(
          'SELECT post_id, sort_key, floor, author_name, plain_text '
          'FROM post_cache '
          'WHERE site_id = ? AND thread_id = ? AND is_deleted = 0 '
          'AND ${likeClauses.join(' AND ')} '
          'ORDER BY sort_key ASC '
          'LIMIT 400',
          variables: vars,
        )
        .get();

    int? resolvePage(int sortKey) {
      ThreadPageRow? best;
      for (final p in pages) {
        if (p.firstSortKey <= sortKey && sortKey <= p.lastSortKey) {
          if (best == null || p.fetchedAtMs > best.fetchedAtMs) {
            best = p;
          }
        }
      }
      return best?.page;
    }

    final hits = <ThreadFloorSearchHit>[];
    for (final row in rows) {
      final plain = row.read<String>('plain_text');
      final author = row.read<String>('author_name');
      final sortKey = row.read<int>('sort_key');
      hits.add(
        ThreadFloorSearchHit(
          postId: row.read<String>('post_id'),
          sortKey: sortKey,
          floor: row.readNullable<int>('floor'),
          page: resolvePage(sortKey),
          authorName: author,
          snippet: buildContextSnippet(plain, terms),
          matchCount: _countMatches(plain, terms),
        ),
      );
    }

    for (final hit in await _imageHits(terms, threadId: threadId, limit: 400)) {
      final sortKey = hit.sortKey!;
      hits.add(
        ThreadFloorSearchHit(
          postId: hit.postId!,
          sortKey: sortKey,
          floor: hit.floor,
          page: resolvePage(sortKey),
          authorName: hit.authorName,
          imageIndex: hit.imageIndex,
          isLocalImageText: !hit.isAiChannel,
          snippet:
              '${hit.isAiChannel ? "图证" : "图片文字"} · 图${hit.imageIndex} · ${hit.snippet}',
        ),
      );
    }
    hits.sort((a, b) => a.sortKey.compareTo(b.sortKey));
    return ThreadCachedSearchResult(
      hits: List<ThreadFloorSearchHit>.unmodifiable(hits),
      cachedPagesCount: pages.length,
      totalPages: totalPages,
    );
  }

  /// Recent local items for the zero-query state (recent footprint + recent notes).
  Future<List<UnifiedLocalHit>> loadRecentLocal({
    int limit = 8,
    Set<String>? allowedBoardIds,
  }) async {
    final hits = <UnifiedLocalHit>[];
    final fetchLimit = (allowedBoardIds != null && allowedBoardIds.isNotEmpty)
        ? limit * 4
        : limit;
    final fpRows = await db
        .customSelect(
          'SELECT r.thread_id, r.last_opened_at_ms, r.last_read_post_id, '
          'm.title, m.board_id, m.author_name, m.reply_count '
          'FROM read_state r '
          'LEFT JOIN thread_meta m '
          '  ON m.site_id = r.site_id AND m.thread_id = r.thread_id '
          'WHERE r.site_id = ? '
          'ORDER BY r.last_opened_at_ms DESC '
          'LIMIT ?',
          variables: <Variable<Object>>[
            Variable.withString(siteId),
            Variable.withInt(fetchLimit),
          ],
        )
        .get();
    for (final row in fpRows) {
      final bid = row.readNullable<String>('board_id') ?? '';
      if (allowedBoardIds != null &&
          allowedBoardIds.isNotEmpty &&
          bid.isNotEmpty &&
          !allowedBoardIds.contains(bid)) {
        continue;
      }
      final tid = row.read<String>('thread_id');
      final title = row.readNullable<String>('title') ?? '帖子 #$tid';
      final replies = row.readNullable<int>('reply_count') ?? 0;
      hits.add(
        UnifiedLocalHit(
          id: 'recent_fp_$tid',
          category: LocalSearchCategory.footprint,
          title: title,
          snippet: '最近阅读 · $replies 条回复',
          authorName: row.readNullable<String>('author_name') ?? '',
          boardId: bid,
          timestampMs: row.read<int>('last_opened_at_ms'),
          threadId: tid,
          postId: row.readNullable<String>('last_read_post_id'),
          metaLabel: '最近足迹',
        ),
      );
      if (hits.length >= limit) break;
    }
    return hits;
  }

  Future<bool> _hasFtsTable() async {
    final cached = _ftsAvailable;
    if (cached != null) return cached;
    final rows = await db
        .customSelect(
          "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'post_cache_fts'",
        )
        .get();
    _ftsAvailable = rows.isNotEmpty;
    return _ftsAvailable!;
  }

  Future<List<UnifiedLocalHit>> _searchPosts(
    List<String> terms, {
    required String? boardId,
    required int limit,
  }) async {
    final useFts =
        await _hasFtsTable() && terms.any((t) => t.runes.length >= 3);
    final longTerms = terms.where((t) => t.runes.length >= 3).toList();

    final where = <String>['p.site_id = ?', 'p.is_deleted = 0'];
    final vars = <Variable<Object>>[Variable.withString(siteId)];

    String fromSql =
        'FROM post_cache p '
        'LEFT JOIN thread_meta m '
        '  ON m.site_id = p.site_id AND m.thread_id = p.thread_id ';

    if (useFts && longTerms.isNotEmpty) {
      fromSql =
          'FROM post_cache_fts f '
          'JOIN post_cache p ON p.rowid = f.rowid '
          'LEFT JOIN thread_meta m '
          '  ON m.site_id = p.site_id AND m.thread_id = p.thread_id ';
      final ftsExpr = longTerms.map(_escapeFtsPhrase).join(' AND ');
      where.add('post_cache_fts MATCH ?');
      vars.add(Variable.withString(ftsExpr));
    }

    // Apply exact case-insensitive substring check for all terms (handles 1-2 CJK chars & mixed queries).
    for (final term in terms) {
      where.add(
        '(INSTR(LOWER(p.plain_text), ?) > 0 OR INSTR(LOWER(p.author_name), ?) > 0)',
      );
      vars
        ..add(Variable.withString(term))
        ..add(Variable.withString(term));
    }

    if (boardId != null) {
      where.add('m.board_id = ?');
      vars.add(Variable.withString(boardId));
    }

    vars.add(Variable.withInt(limit));

    final rows = await db
        .customSelect(
          'SELECT p.post_id, p.thread_id, p.floor, p.author_name, p.posted_at_ms, '
          'p.plain_text, m.title AS thread_title, m.board_id AS board_id '
          '$fromSql '
          'WHERE ${where.join(' AND ')} '
          'ORDER BY p.posted_at_ms DESC '
          'LIMIT ?',
          variables: vars,
        )
        .get();

    return rows
        .map((row) {
          final tid = row.read<String>('thread_id');
          final pid = row.read<String>('post_id');
          final floor = row.readNullable<int>('floor');
          final plain = row.read<String>('plain_text');
          final title = row.readNullable<String>('thread_title');
          return UnifiedLocalHit(
            id: 'post_$pid',
            category: LocalSearchCategory.post,
            title: (title != null && title.isNotEmpty) ? title : '帖子 #$tid',
            snippet: buildContextSnippet(plain, terms),
            authorName: row.read<String>('author_name'),
            boardId: row.readNullable<String>('board_id') ?? '',
            timestampMs: row.read<int>('posted_at_ms'),
            threadId: tid,
            postId: pid,
            floor: floor,
            metaLabel: floor != null ? '#$floor · 本地缓存正文' : '本地缓存正文',
          );
        })
        .toList(growable: false);
  }

  Future<List<UnifiedLocalHit>> _searchThreads(
    List<String> terms, {
    required String? boardId,
    required int limit,
  }) async {
    final where = <String>['site_id = ?'];
    final vars = <Variable<Object>>[Variable.withString(siteId)];
    if (boardId != null) {
      where.add('board_id = ?');
      vars.add(Variable.withString(boardId));
    }
    for (final term in terms) {
      where.add(
        '(INSTR(LOWER(title), ?) > 0 OR INSTR(LOWER(author_name), ?) > 0 '
        'OR INSTR(LOWER(COALESCE(type_label, \'\')), ?) > 0)',
      );
      vars
        ..add(Variable.withString(term))
        ..add(Variable.withString(term))
        ..add(Variable.withString(term));
    }
    vars.add(Variable.withInt(limit));

    final rows = await db
        .customSelect(
          'SELECT thread_id, board_id, title, type_label, author_name, '
          'reply_count, view_count, last_post_at_ms, total_pages '
          'FROM thread_meta '
          'WHERE ${where.join(' AND ')} '
          'ORDER BY last_post_at_ms DESC '
          'LIMIT ?',
          variables: vars,
        )
        .get();

    return rows
        .map((row) {
          final tid = row.read<String>('thread_id');
          final replies = row.read<int>('reply_count');
          final views = row.read<int>('view_count');
          final typeLabel = row.readNullable<String>('type_label');
          final snippetPrefix = (typeLabel != null && typeLabel.isNotEmpty)
              ? '[$typeLabel] '
              : '';
          return UnifiedLocalHit(
            id: 'thread_$tid',
            category: LocalSearchCategory.thread,
            title: row.read<String>('title'),
            snippet: '$snippetPrefix$replies 回复 · $views 查看',
            authorName: row.read<String>('author_name'),
            boardId: row.read<String>('board_id'),
            timestampMs: row.read<int>('last_post_at_ms'),
            threadId: tid,
            metaLabel: '$replies 回 · 缓存元数据',
          );
        })
        .toList(growable: false);
  }

  Future<List<UnifiedLocalHit>> _searchNotes(
    List<String> terms, {
    required String? boardId,
    required int limit,
  }) async {
    final where = <String>['n.site_id = ?'];
    final vars = <Variable<Object>>[Variable.withString(siteId)];
    if (boardId != null) {
      where.add('n.board_id = ?');
      vars.add(Variable.withString(boardId));
    }
    for (final term in terms) {
      where.add(
        '(INSTR(LOWER(n.thread_title), ?) > 0 '
        'OR INSTR(LOWER(n.author_name), ?) > 0 '
        'OR INSTR(LOWER(n.plain_text), ?) > 0 '
        'OR INSTR(LOWER(n.note_text), ?) > 0 '
        'OR EXISTS (SELECT 1 FROM local_post_highlight h '
        '  WHERE h.site_id = n.site_id AND h.post_id = n.post_id '
        '  AND (INSTR(LOWER(h.exact_text), ?) > 0 OR INSTR(LOWER(h.note_text), ?) > 0)))',
      );
      for (var i = 0; i < 6; i++) {
        vars.add(Variable.withString(term));
      }
    }
    vars.add(Variable.withInt(limit));

    final rows = await db
        .customSelect(
          'SELECT n.post_id, n.thread_id, n.floor, n.page, n.board_id, '
          'n.board_name, n.thread_title, n.author_name, n.plain_text, '
          'n.note_text, n.updated_at_ms, n.explicit_bookmark, '
          '(SELECT GROUP_CONCAT(h.exact_text || CASE WHEN h.note_text != \'\' THEN \' — \' || h.note_text ELSE \'\' END, \' · \') '
          ' FROM local_post_highlight h '
          ' WHERE h.site_id = n.site_id AND h.post_id = n.post_id) AS hl_summary '
          'FROM local_post_note n '
          'WHERE ${where.join(' AND ')} '
          'ORDER BY n.updated_at_ms DESC '
          'LIMIT ?',
          variables: vars,
        )
        .get();

    return rows
        .map((row) {
          final pid = row.read<String>('post_id');
          final tid = row.read<String>('thread_id');
          final floor = row.readNullable<int>('floor');
          final plain = row.read<String>('plain_text');
          final noteText = row.read<String>('note_text').trim();
          final hlSummary =
              row.readNullable<String>('hl_summary')?.trim() ?? '';
          final snippetSource = hlSummary.isNotEmpty ? hlSummary : plain;
          return UnifiedLocalHit(
            id: 'note_$pid',
            category: LocalSearchCategory.note,
            title: row.read<String>('thread_title'),
            snippet: buildContextSnippet(snippetSource, terms),
            noteExcerpt: noteText.isNotEmpty
                ? buildContextSnippet(noteText, terms, maxChars: 110)
                : null,
            authorName: row.read<String>('author_name'),
            boardId: row.read<String>('board_id'),
            boardName: row.read<String>('board_name'),
            timestampMs: row.read<int>('updated_at_ms'),
            threadId: tid,
            postId: pid,
            floor: floor,
            page: row.readNullable<int>('page'),
            metaLabel: hlSummary.isNotEmpty ? '朱批划线 · 本机永久快照' : '楼层笔记 · 本机永久快照',
          );
        })
        .toList(growable: false);
  }

  Future<List<UnifiedLocalHit>> _searchFavorites(
    List<String> terms, {
    required String? boardId,
    required int limit,
  }) async {
    final where = <String>['f.site_id = ?'];
    final vars = <Variable<Object>>[Variable.withString(siteId)];
    if (boardId != null) {
      where.add('f.board_id = ?');
      vars.add(Variable.withString(boardId));
    }
    for (final term in terms) {
      where.add(
        '(INSTR(LOWER(f.title), ?) > 0 '
        'OR INSTR(LOWER(f.board_name), ?) > 0 '
        'OR INSTR(LOWER(COALESCE(f.last_poster, \'\')), ?) > 0 '
        'OR INSTR(LOWER(COALESCE(m.author_name, \'\')), ?) > 0)',
      );
      for (var i = 0; i < 4; i++) {
        vars.add(Variable.withString(term));
      }
    }
    vars.add(Variable.withInt(limit));

    final rows = await db
        .customSelect(
          'SELECT f.thread_id, f.title, f.board_id, f.board_name, '
          'f.reply_count, f.last_post_at_ms, f.synced_at_ms, '
          'COALESCE(m.author_name, f.last_poster, \'\') AS author_name '
          'FROM forum_favorite_thread f '
          'LEFT JOIN thread_meta m '
          '  ON m.site_id = f.site_id AND m.thread_id = f.thread_id '
          'WHERE ${where.join(' AND ')} '
          'ORDER BY f.page_order ASC '
          'LIMIT ?',
          variables: vars,
        )
        .get();

    return rows
        .map((row) {
          final tid = row.read<String>('thread_id');
          final replies = row.read<int>('reply_count');
          final ts =
              row.readNullable<int>('last_post_at_ms') ??
              row.read<int>('synced_at_ms');
          return UnifiedLocalHit(
            id: 'fav_$tid',
            category: LocalSearchCategory.favorite,
            title: row.read<String>('title'),
            snippet: '$replies 条回复 · 4D4Y 同步主题收藏',
            authorName: row.read<String>('author_name'),
            boardId: row.read<String>('board_id'),
            boardName: row.read<String>('board_name'),
            timestampMs: ts,
            threadId: tid,
            metaLabel: '主题收藏',
          );
        })
        .toList(growable: false);
  }

  Future<List<UnifiedLocalHit>> _searchFootprint(
    List<String> terms, {
    required String? boardId,
    required int limit,
  }) async {
    final where = <String>['r.site_id = ?', 'm.thread_id IS NOT NULL'];
    final vars = <Variable<Object>>[Variable.withString(siteId)];
    if (boardId != null) {
      where.add('m.board_id = ?');
      vars.add(Variable.withString(boardId));
    }
    for (final term in terms) {
      where.add(
        '(INSTR(LOWER(m.title), ?) > 0 '
        'OR INSTR(LOWER(m.author_name), ?) > 0 '
        'OR INSTR(LOWER(m.last_poster_name), ?) > 0)',
      );
      vars
        ..add(Variable.withString(term))
        ..add(Variable.withString(term))
        ..add(Variable.withString(term));
    }
    vars.add(Variable.withInt(limit));

    final rows = await db
        .customSelect(
          'SELECT r.thread_id, r.last_opened_at_ms, r.last_read_post_id, '
          'r.last_read_reply_count, m.title, m.board_id, m.author_name, m.reply_count '
          'FROM read_state r '
          'LEFT JOIN thread_meta m '
          '  ON m.site_id = r.site_id AND m.thread_id = r.thread_id '
          'WHERE ${where.join(' AND ')} '
          'ORDER BY r.last_opened_at_ms DESC '
          'LIMIT ?',
          variables: vars,
        )
        .get();

    return rows
        .map((row) {
          final tid = row.read<String>('thread_id');
          final replies = row.read<int>('reply_count');
          final seen = row.readNullable<int>('last_read_reply_count');
          final delta = (seen != null && replies > seen) ? replies - seen : 0;
          return UnifiedLocalHit(
            id: 'fp_$tid',
            category: LocalSearchCategory.footprint,
            title: row.read<String>('title'),
            snippet: delta > 0
                ? '上次阅读后新增 $delta 条回复 · 共 $replies 回'
                : '已追平 · 共 $replies 条回复',
            authorName: row.read<String>('author_name'),
            boardId: row.read<String>('board_id'),
            timestampMs: row.read<int>('last_opened_at_ms'),
            threadId: tid,
            postId: row.readNullable<String>('last_read_post_id'),
            metaLabel: delta > 0 ? '+$delta 新回 · 足迹' : '阅读足迹',
          );
        })
        .toList(growable: false);
  }

  Future<List<UnifiedLocalHit>> _imageHits(
    List<String> terms, {
    String? boardId,
    String? threadId,
    Set<String>? allowed,
    required int limit,
  }) async {
    final results = await Future.wait([
      for (final local in [true, false])
        _imageSourceHits(
          terms,
          boardId: boardId,
          threadId: threadId,
          allowed: allowed,
          limit: limit,
          local: local,
        ),
    ]);
    final seen = <(String?, String?)>{};
    return [
      for (final group in results)
        for (final hit in group)
          if (seen.add((hit.postId, hit.imageKey))) hit,
    ];
  }

  Future<List<UnifiedLocalHit>> _imageSourceHits(
    List<String> terms, {
    String? boardId,
    String? threadId,
    Set<String>? allowed,
    required int limit,
    required bool local,
  }) async {
    final index = local ? 'local_image_text_fts' : 'ai_image_reading_fts';
    final from = local
        ? 'local_image_source i JOIN local_image_text a ON a.site_id=i.site_id AND a.image_hash=i.image_hash AND a.model=i.model'
        : 'ai_image_reading i';
    final archive = local ? 'a' : 'i';
    final where = ['i.site_id=?', 'coalesce(p.is_deleted,0)=0'];
    final vars = <Variable<Object>>[Variable.withString(siteId)];
    if (threadId != null) {
      where.add('i.thread_id=? AND p.sort_key IS NOT NULL');
      vars.add(Variable.withString(threadId));
    }
    if (boardId != null) {
      where.add('m.board_id=?');
      vars.add(Variable.withString(boardId));
    }
    if (allowed != null) {
      if (allowed.isEmpty) return [];
      where.add(
        "m.board_id IN (${List.filled(allowed.length, '?').join(',')})",
      );
      vars.addAll(allowed.map(Variable.withString));
    }
    // An old vision excerpt may still contain a number since corrected by
    // the user. Keep AI captions searchable, but prefer the current OCR text.
    final body = local
        ? 'a.ocr_text'
        : """i.short_label||' '||i.summary_text||' '||
      CASE WHEN EXISTS(SELECT 1 FROM local_image_source o
         WHERE o.site_id=i.site_id AND o.image_key=i.image_key)
      THEN '' ELSE i.ocr_text END""";
    final long = terms.where((t) => t.runes.length >= 3);
    final fts =
        long.isNotEmpty &&
        (await db
                .customSelect("SELECT 1 FROM sqlite_master WHERE name='$index'")
                .get())
            .isNotEmpty;
    if (fts) {
      where.add('$index MATCH ?');
      vars.add(Variable.withString(long.map(_escapeFtsPhrase).join(' AND ')));
    }
    for (final term in terms) {
      if (local && fts && term.runes.length >= 3) continue;
      where.add('instr(lower($body),?)>0');
      vars.add(Variable.withString(term));
    }
    final rows = await db
        .customSelect(
          '''
 SELECT i.thread_id,i.post_id,i.floor,i.image_key,i.image_url,i.image_index,
        $archive.updated_at_ms,${local ? "NULL" : "i.short_label"} AS short_label,
        $body AS body,m.title,m.board_id,p.author_name,p.sort_key
 FROM $from
 ${fts ? 'JOIN main.$index ON $index.rowid=$archive.rowid' : ''}
 LEFT JOIN thread_meta m ON m.site_id=i.site_id AND m.thread_id=i.thread_id
 LEFT JOIN post_cache p ON p.site_id=i.site_id AND p.thread_id=i.thread_id AND p.post_id=i.post_id
 WHERE ${where.join(' AND ')} ORDER BY $archive.updated_at_ms DESC LIMIT ?
 ''',
          variables: [...vars, Variable.withInt(limit)],
        )
        .get();
    return rows.map((row) {
      final floor = row.readNullable<int>('floor'),
          idx = row.read<int>('image_index');
      final key = row.read<String>('image_key');
      return UnifiedLocalHit(
        id: local ? 'ocr_${row.read<String>("post_id")}_$key' : 'img_$key',
        category: local ? LocalSearchCategory.post : LocalSearchCategory.ai,
        isAiChannel: !local,
        title:
            row.readNullable<String>('title') ??
            (local ? '图片文字' : row.read<String>('short_label')),
        snippet: buildContextSnippet(row.read<String>('body'), terms),
        authorName: row.readNullable<String>('author_name') ?? '',
        boardId: row.readNullable<String>('board_id') ?? '',
        timestampMs: row.read<int>('updated_at_ms'),
        threadId: row.read<String>('thread_id'),
        postId: row.read<String>('post_id'),
        floor: floor,
        imageUrl: row.read<String>('image_url'),
        imageKey: key,
        imageIndex: idx,
        sortKey: row.readNullable<int>('sort_key'),
        metaLabel:
            '${local ? "图片文字" : "✦ 图证"} · ${floor == null ? '' : '#$floor 楼'}图 $idx',
      );
    }).toList();
  }

  Future<List<UnifiedLocalHit>> _searchAi(
    List<String> terms, {
    required String? boardId,
    required int limit,
  }) async {
    final hits = <UnifiedLocalHit>[];

    // 1. Thread AI summaries
    final sumWhere = <String>['s.site_id = ?'];
    final sumVars = <Variable<Object>>[Variable.withString(siteId)];
    if (boardId != null) {
      sumWhere.add('m.board_id = ?');
      sumVars.add(Variable.withString(boardId));
    }
    for (final term in terms) {
      sumWhere.add(
        '(INSTR(LOWER(s.summary_md), ?) > 0 OR INSTR(LOWER(COALESCE(m.title, \'\')), ?) > 0)',
      );
      sumVars
        ..add(Variable.withString(term))
        ..add(Variable.withString(term));
    }
    sumVars.add(Variable.withInt(limit));

    final summaryRows = await db
        .customSelect(
          'SELECT s.thread_id, s.summary_md, s.created_at_ms, s.mode, '
          'm.title AS thread_title, m.board_id AS board_id, m.author_name AS author_name '
          'FROM ai_summary s '
          'LEFT JOIN thread_meta m '
          '  ON m.site_id = s.site_id AND m.thread_id = s.thread_id '
          'WHERE ${sumWhere.join(' AND ')} '
          'ORDER BY s.created_at_ms DESC '
          'LIMIT ?',
          variables: sumVars,
        )
        .get();

    for (final row in summaryRows) {
      final tid = row.read<String>('thread_id');
      final mode = row.readNullable<String>('mode') ?? 'standard';
      final title = row.readNullable<String>('thread_title');
      final md = row.read<String>('summary_md');
      hits.add(
        UnifiedLocalHit(
          id: 'ai_sum_${tid}_$mode',
          category: LocalSearchCategory.ai,
          title: (title != null && title.isNotEmpty) ? title : '帖子 #$tid 摘要',
          snippet: buildContextSnippet(md, terms),
          authorName: row.readNullable<String>('author_name') ?? 'AI 摘要',
          boardId: row.readNullable<String>('board_id') ?? '',
          timestampMs: row.read<int>('created_at_ms'),
          threadId: tid,
          metaLabel: '单帖 AI 摘要 · 零 Token',
          isAiChannel: true,
        ),
      );
    }

    // 2. AI Living Artifacts (daily chronicles & AI search sessions; excludes legacy dossier rows)
    if (boardId == null && hits.length < limit) {
      final artWhere = <String>['site_id = ?', "kind IN ('daily', 'adHocQa')"];
      final artVars = <Variable<Object>>[Variable.withString(siteId)];
      for (final term in terms) {
        artWhere.add(
          '(INSTR(LOWER(title), ?) > 0 OR INSTR(LOWER(brief), ?) > 0 OR INSTR(LOWER(payload_json), ?) > 0)',
        );
        artVars
          ..add(Variable.withString(term))
          ..add(Variable.withString(term))
          ..add(Variable.withString(term));
      }
      artVars.add(Variable.withInt(limit - hits.length));

      final artRows = await db
          .customSelect(
            'SELECT id, kind, title, brief, payload_json, updated_at_ms '
            'FROM ai_living_artifact '
            'WHERE ${artWhere.join(' AND ')} '
            'ORDER BY updated_at_ms DESC '
            'LIMIT ?',
            variables: artVars,
          )
          .get();

      for (final row in artRows) {
        final artId = row.read<String>('id');
        final kind = row.read<String>('kind');
        final brief = row.read<String>('brief');
        var bodyText = brief;
        try {
          final decoded = jsonDecode(row.read<String>('payload_json'));
          if (decoded is Map) {
            final summary = decoded['summaryMd']?.toString() ?? '';
            if (summary.isNotEmpty) {
              bodyText = '$brief $summary';
            } else if (decoded['timelineEntries'] is List &&
                (decoded['timelineEntries'] as List).isNotEmpty) {
              final first = (decoded['timelineEntries'] as List).first;
              if (first is Map && first['markdown'] is String) {
                bodyText = '$brief ${first['markdown']}';
              }
            }
          }
        } catch (_) {}
        hits.add(
          UnifiedLocalHit(
            id: 'ai_art_$artId',
            category: LocalSearchCategory.ai,
            title: row.read<String>('title'),
            snippet: buildContextSnippet(bodyText, terms),
            authorName: switch (kind) {
              'daily' => 'AI 日报',
              'readerMemory' => '阅读记忆',
              _ => 'AI 搜索',
            },
            boardId: '',
            boardName: 'AI 情报',
            timestampMs: row.read<int>('updated_at_ms'),
            artifactId: artId,
            artifactKind: kind,
            metaLabel: switch (kind) {
              'daily' => '活版日报',
              'readerMemory' => '阅读记忆档案',
              _ => 'AI 搜索历史',
            },
            isAiChannel: true,
          ),
        );
      }
    }

    hits.sort((a, b) => b.timestampMs.compareTo(a.timestampMs));
    return hits.take(limit).toList(growable: false);
  }

  static List<String> _splitTerms(String query) {
    return query
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .where((t) => t.isNotEmpty)
        .toList(growable: false);
  }

  static String _escapeFtsPhrase(String term) {
    final escaped = term.replaceAll('"', '""');
    return '"$escaped"';
  }

  static int _countMatches(String text, List<String> terms) {
    final lower = text.toLowerCase();
    var count = 0;
    for (final term in terms) {
      var idx = 0;
      while (true) {
        final found = lower.indexOf(term, idx);
        if (found == -1) break;
        count++;
        idx = found + term.length;
      }
    }
    return count == 0 ? 1 : count;
  }

  /// Extracts a compact contextual snippet centered around the first match.
  static String buildContextSnippet(
    String rawText,
    List<String> terms, {
    int maxChars = 140,
  }) {
    final clean = rawText
        .replaceAll(RegExp(r'[#*`>\[\]]+'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (clean.isEmpty) return '';
    final lower = clean.toLowerCase();
    var firstIdx = -1;
    for (final term in terms) {
      final idx = lower.indexOf(term);
      if (idx != -1 && (firstIdx == -1 || idx < firstIdx)) {
        firstIdx = idx;
      }
    }
    if (clean.length <= maxChars) return clean;
    if (firstIdx <= 0) {
      return '${clean.substring(0, maxChars)}…';
    }
    final lead = (maxChars * 0.28).round();
    final start = (firstIdx - lead).clamp(0, clean.length);
    final end = (start + maxChars).clamp(0, clean.length);
    final prefix = start > 0 ? '…' : '';
    final suffix = end < clean.length ? '…' : '';
    return '$prefix${clean.substring(start, end).trim()}$suffix';
  }
}
