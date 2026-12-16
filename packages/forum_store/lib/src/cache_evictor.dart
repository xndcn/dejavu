import 'package:drift/drift.dart';

import 'database.dart';

/// Computes logical UTF-8 cache usage and evicts oldest-read threads beyond [maxBytes].
/// Never evicts user assets (`read_state`, `ai_summary`, `ai_daily_digest`, `llm_usage_log`).
class CacheEvictor {
  CacheEvictor(this._db, {this.maxBytes = 200 * 1024 * 1024});

  final DejavuDatabase _db;
  final int maxBytes;

  Future<int> computeLogicalCacheBytes() async {
    final postRow = await _db
        .customSelect(
          'SELECT COALESCE(SUM(LENGTH(CAST(raw_html AS BLOB)) + '
          'LENGTH(CAST(content_json AS BLOB))), 0) AS total FROM post_cache',
        )
        .getSingle();
    final pageRow = await _db
        .customSelect('SELECT COUNT(*) AS cnt FROM thread_page')
        .getSingle();
    final postBytes = postRow.read<int>('total');
    final pageCount = pageRow.read<int>('cnt');
    return postBytes + pageCount * 64;
  }

  /// Cheap upper bound on [computeLogicalCacheBytes]: the bytes SQLite has
  /// in use for the whole database, from page accounting alone.
  ///
  /// Every logical byte of `post_cache` is stored in some used page, so this
  /// is never below the logical size (the `thread_page` allowance is added
  /// separately to keep the bound strict). It reads three pragmas and an index
  /// count instead of every row's text, which on a large cache means hundreds
  /// of megabytes of overflow pages.
  Future<int> estimateCacheBytesUpperBound() async {
    final row = await _db
        .customSelect(
          'SELECT (p.page_count - f.freelist_count) * s.page_size AS used, '
          '(SELECT COUNT(*) FROM thread_page) AS pages '
          'FROM pragma_page_count() p, pragma_freelist_count() f, '
          'pragma_page_size() s',
        )
        .getSingle();
    return row.read<int>('used') + row.read<int>('pages') * 64;
  }

  /// Evicts entire threads (least-recently opened first; unread threads first)
  /// until cache drops to or below [maxBytes]. Returns count of evicted threads.
  ///
  /// Checks [estimateCacheBytesUpperBound] first, so the common under-cap
  /// launch never runs the full-table byte count.
  Future<int> evictIfNeeded() async {
    if (await estimateCacheBytesUpperBound() <= maxBytes) return 0;
    var currentBytes = await computeLogicalCacheBytes();
    if (currentBytes <= maxBytes) return 0;

    final candidates = await _db.customSelect('''
          SELECT p.site_id, p.thread_id,
                 COALESCE(r.last_opened_at_ms, -1) AS last_opened,
                 SUM(LENGTH(CAST(p.raw_html AS BLOB)) + LENGTH(CAST(p.content_json AS BLOB))) AS thread_bytes
          FROM post_cache p
          LEFT JOIN read_state r
            ON r.site_id = p.site_id AND r.thread_id = p.thread_id
          GROUP BY p.site_id, p.thread_id
          ORDER BY last_opened ASC
          ''').get();

    var evicted = 0;
    for (final row in candidates) {
      if (currentBytes <= maxBytes) break;
      final siteId = row.read<String>('site_id');
      final threadId = row.read<String>('thread_id');
      final threadBytes = row.read<int>('thread_bytes');

      await _db.transaction(() async {
        await (_db.delete(_db.postCacheTable)..where(
              (t) => t.siteId.equals(siteId) & t.threadId.equals(threadId),
            ))
            .go();
        await (_db.delete(_db.threadPageTable)..where(
              (t) => t.siteId.equals(siteId) & t.threadId.equals(threadId),
            ))
            .go();
      });

      currentBytes -= threadBytes;
      evicted++;
    }
    return evicted;
  }

  /// Clears post & page caches while preserving read progress, AI summaries, digests, and usage logs.
  Future<void> clearPostCache() async {
    await _db.transaction(() async {
      await _db.delete(_db.postCacheTable).go();
      await _db.delete(_db.threadPageTable).go();
    });
  }
}

/// Prunes expired rolling telemetry (`thread_stat_snapshot` 14d, `ai_hot_radar` 30d, `llm_usage_log` 12m).
class HistoryPruner {
  HistoryPruner(this._db);

  final DejavuDatabase _db;

  Future<void> prune(DateTime now, {bool preserveUsageLedger = false}) async {
    final utcNow = now.toUtc();
    final statCutoff = utcNow
        .subtract(const Duration(days: 14))
        .millisecondsSinceEpoch;
    final radarCutoff = utcNow
        .subtract(const Duration(days: 30))
        .millisecondsSinceEpoch;
    final usageCutoff = DateTime.utc(
      utcNow.year - 1,
      utcNow.month,
      utcNow.day,
      utcNow.hour,
      utcNow.minute,
      utcNow.second,
    ).millisecondsSinceEpoch;

    await _db.transaction(() async {
      await (_db.delete(
        _db.threadStatSnapshotTable,
      )..where((t) => t.tsMs.isSmallerThanValue(statCutoff))).go();
      await (_db.delete(
        _db.aiHotRadarTable,
      )..where((t) => t.generatedAtMs.isSmallerThanValue(radarCutoff))).go();
      if (!preserveUsageLedger) {
        await (_db.delete(
          _db.llmUsageLogTable,
        )..where((t) => t.tsMs.isSmallerThanValue(usageCutoff))).go();
      }
    });
  }
}
