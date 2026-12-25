import 'dart:convert';

import 'package:drift/drift.dart';

import 'tables.dart';

part 'database.g.dart';

@DriftDatabase(
  tables: <Type>[
    PostCacheTable,
    ThreadPageTable,
    ThreadMetaTable,
    ThreadStatSnapshotTable,
    ReadStateTable,
    AiSummaryTable,
    AiHotRadarTable,
    AiDailyDigestTable,
    LlmUsageLogTable,
    ReadingActivityTable,
    UserProfileCacheTable,
    MemberTopicPageTable,
    DailyReadLogTable,
    AiThreadQaSessionTable,
    AiPromptOverrideTable,
    AiWatchlistTopicTable,
    AiDailyRecapTable,
    AiTopicBroadsheetTable,
    AiWatchlistBriefingTable,
    AiLivingArtifactTable,
    ForumFavoriteThreadTable,
    LocalPostNoteTable,
    LocalPostHighlightTable,
    ComposeDraftTable,
    MyThreadMirrorTable,
    MyPostMirrorTable,
    AuthoredPostSourceTable,
    BoardListPageTable,
    AiImageReadingTable,
    AiThreadGistTable,
    ThreadNoticeTable,
    PendingNoticeVisitTable,
    LocalImageTextTable,
    LocalImageSourceTable,
    ImageIndexTable,
    VideoMetadataTable,
    AiTaskDraftTable,
    SystemNoticeTable,
  ],
)
class DejavuDatabase extends _$DejavuDatabase {
  DejavuDatabase(super.e);

  @override
  int get schemaVersion => 35;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      await m.createAll();
      await _ensurePostSearchFts();
    },
    onUpgrade: (m, from, to) async {
      if (from >= 5 && from < 7) {
        await customStatement(
          'ALTER TABLE ai_watchlist_topic RENAME TO old_watchlist',
        );
        await m.createTable(aiWatchlistTopicTable);
        await customStatement(
          "INSERT INTO ai_watchlist_topic (site_id,id,title,keywords_json,board_scope,enabled,sort_order,created_at_ms) SELECT '4d4y',id,title,keywords_json,board_scope,enabled,sort_order,created_at_ms FROM old_watchlist",
        );
        await customStatement('DROP TABLE old_watchlist');
      }
      if (from < 6) {
        await m.addColumn(threadMetaTable, threadMetaTable.hasAttachment);
      }
      if (from < 2) {
        await m.createTable(readingActivityTable);
        await m.createTable(userProfileCacheTable);
      }
      if (from < 5) {
        await m.addColumn(aiSummaryTable, aiSummaryTable.promptHash);
        await m.createTable(dailyReadLogTable);
        await m.createTable(aiThreadQaSessionTable);
        await m.createTable(aiPromptOverrideTable);
        await m.createTable(aiWatchlistTopicTable);
        await m.createTable(aiDailyRecapTable);
        await m.createTable(aiTopicBroadsheetTable);
        await m.createTable(aiWatchlistBriefingTable);
        await m.createIndex(dailyReadLogDateIdx);
        await customStatement("""
          INSERT INTO daily_read_log(
            site_id, date_key, thread_id, first_opened_at_ms,
            last_opened_at_ms, last_reply_count_seen, last_read_post_id
          )
          SELECT site_id, date(last_opened_at_ms / 1000, 'unixepoch','localtime'),
                 thread_id, last_opened_at_ms, last_opened_at_ms,
                 last_read_reply_count, last_read_post_id FROM read_state
        """);
      }
      if (from < 4) await m.createTable(memberTopicPageTable);
      if (from < 3) {
        await m.addColumn(postCacheTable, postCacheTable.authorPreviewJson);
        // Older versions only kept a last-open timestamp per thread. Seed each
        // local hour once, preserving any more detailed v2 activity records.
        await customStatement("""
          INSERT INTO reading_activity(site_id, date_key, hour_bucket, opened_count, active_seconds)
          SELECT site_id, date(last_opened_at_ms / 1000, 'unixepoch', 'localtime'),
                 CAST(strftime('%H', last_opened_at_ms / 1000, 'unixepoch', 'localtime') AS INTEGER),
                 COUNT(*), 0
          FROM read_state GROUP BY 1, 2, 3
          ON CONFLICT(site_id, date_key, hour_bucket) DO UPDATE SET
            opened_count = MAX(opened_count, excluded.opened_count)
        """);
      }
      if (from < 8) {
        await _addColumnIfMissing(
          m,
          'ai_summary',
          aiSummaryTable,
          aiSummaryTable.citationsJson,
          'citations_json',
        );
        await _addColumnIfMissing(
          m,
          'ai_summary',
          aiSummaryTable,
          aiSummaryTable.auditSummary,
          'audit_summary',
        );
        await _addColumnIfMissing(
          m,
          'ai_daily_recap',
          aiDailyRecapTable,
          aiDailyRecapTable.webCitationsJson,
          'web_citations_json',
        );
        await _addColumnIfMissing(
          m,
          'ai_daily_recap',
          aiDailyRecapTable,
          aiDailyRecapTable.auditSummary,
          'audit_summary',
        );
      }
      if (from < 9) {
        await _addColumnIfMissing(
          m,
          'ai_summary',
          aiSummaryTable,
          aiSummaryTable.suggestedFollowupsJson,
          'suggested_followups_json',
        );
      }
      if (from < 10) {
        await _addColumnIfMissing(
          m,
          'ai_summary',
          aiSummaryTable,
          aiSummaryTable.stepsJson,
          'steps_json',
        );
        await _addColumnIfMissing(
          m,
          'ai_summary',
          aiSummaryTable,
          aiSummaryTable.elapsedMs,
          'elapsed_ms',
        );
        await _addColumnIfMissing(
          m,
          'ai_daily_recap',
          aiDailyRecapTable,
          aiDailyRecapTable.stepsJson,
          'steps_json',
        );
        await _addColumnIfMissing(
          m,
          'ai_daily_recap',
          aiDailyRecapTable,
          aiDailyRecapTable.elapsedMs,
          'elapsed_ms',
        );
      }
      if (from < 11) {
        final exists = await customSelect(
          "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'ai_living_artifact'",
        ).get();
        if (exists.isEmpty) {
          await m.createTable(aiLivingArtifactTable);
          await m.createIndex(aiLivingArtifactKindIdx);
        }
        await _migrateWatchlistTopicsToDossiers();
      }
      if (from < 12) {
        final favExists = await customSelect(
          "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'forum_favorite_thread'",
        ).get();
        if (favExists.isEmpty) {
          await m.createTable(forumFavoriteThreadTable);
          await m.createIndex(forumFavoriteThreadOrderIdx);
        }
        final noteExists = await customSelect(
          "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'local_post_note'",
        ).get();
        if (noteExists.isEmpty) {
          await m.createTable(localPostNoteTable);
          await m.createIndex(localPostNoteThreadIdx);
          await m.createIndex(localPostNoteSavedIdx);
        }
      }
      if (from < 13) {
        final draftExists = await customSelect(
          "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'compose_draft'",
        ).get();
        if (draftExists.isEmpty) {
          await m.createTable(composeDraftTable);
          await m.createIndex(composeDraftSiteUpdatedIdx);
          await m.createIndex(composeDraftLookupIdx);
        }
      }
      if (from < 14) {
        final noteExists = await customSelect(
          "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'local_post_note'",
        ).get();
        if (noteExists.isNotEmpty) {
          await _addColumnIfMissing(
            m,
            'local_post_note',
            localPostNoteTable,
            localPostNoteTable.explicitBookmark,
            'explicit_bookmark',
          );
        }
        final hlExists = await customSelect(
          "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'local_post_highlight'",
        ).get();
        if (hlExists.isEmpty) {
          await m.createTable(localPostHighlightTable);
          await m.createIndex(localPostHighlightPostIdx);
          await m.createIndex(localPostHighlightThreadIdx);
        }
      }
      if (from < 15) {
        final postCacheExists = await customSelect(
          "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'post_cache'",
        ).get();
        if (postCacheExists.isNotEmpty) {
          await customStatement(
            'CREATE INDEX IF NOT EXISTS post_cache_author_idx '
            'ON post_cache (site_id, author_id, posted_at_ms)',
          );
        }
      }
      if (from < 16) {
        final postCacheExists = await customSelect(
          "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'post_cache'",
        ).get();
        if (postCacheExists.isNotEmpty) {
          await _addColumnIfMissing(
            m,
            'post_cache',
            postCacheTable,
            postCacheTable.plainText,
            'plain_text',
          );
        }
        await _ensurePostSearchFts();
      }
      if (from < 17) {
        final postCacheExists = await customSelect(
          "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'post_cache'",
        ).get();
        if (postCacheExists.isNotEmpty) {
          await _addColumnIfMissing(
            m,
            'post_cache',
            postCacheTable,
            postCacheTable.clientTagUrl,
            'client_tag_url',
          );
        }
      }
      if (from < 18) {
        final postCacheExists = await customSelect(
          "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'post_cache'",
        ).get();
        if (postCacheExists.isNotEmpty) {
          await _addColumnIfMissing(
            m,
            'post_cache',
            postCacheTable,
            postCacheTable.canEdit,
            'can_edit',
          );
        }
        await _createTableIfMissing(
          m,
          'my_thread_mirror',
          myThreadMirrorTable,
          indices: <Index>[myThreadMirrorOrderIdx],
        );
        await _createTableIfMissing(
          m,
          'my_post_mirror',
          myPostMirrorTable,
          indices: <Index>[myPostMirrorOrderIdx],
        );
        await _createTableIfMissing(
          m,
          'authored_post_source',
          authoredPostSourceTable,
          indices: <Index>[authoredPostSourceThreadIdx],
        );
      }
      if (from < 19) {
        await _migrateAiSummaryToCompositePk(m);
      }
      if (from < 20) {
        final tables = (await customSelect(
          "SELECT name FROM sqlite_master WHERE type = 'table'",
        ).get()).map((r) => r.read<String>('name')).toSet();
        if (tables.contains('read_state')) {
          await _addColumnIfMissing(
            m,
            'read_state',
            readStateTable,
            readStateTable.activeSeconds,
            'active_seconds',
          );
        }
        if (tables.contains('daily_read_log')) {
          await _addColumnIfMissing(
            m,
            'daily_read_log',
            dailyReadLogTable,
            dailyReadLogTable.activeSeconds,
            'active_seconds',
          );
        }
      }
      if (from < 21) {
        await _createTableIfMissing(
          m,
          'board_list_page_cache',
          boardListPageTable,
        );
        await _backfillBoardListPageCache();
      }
      if (from < 22) {
        await _createTableIfMissing(m, 'ai_image_reading', aiImageReadingTable);
      }
      if (from < 23) {
        await _createTableIfMissing(m, 'ai_thread_gist', aiThreadGistTable);
        await customStatement(
          'CREATE INDEX IF NOT EXISTS ai_thread_gist_updated_idx ON ai_thread_gist(site_id, updated_at_ms)',
        );
      }
      if (from < 24) {
        const name = 'local_post_highlight';
        final table = localPostHighlightTable;
        await _createTableIfMissing(m, name, table);
        await _addColumnIfMissing(m, name, table, table.origin, 'origin');
        await _addColumnIfMissing(m, name, table, table.aiMode, 'ai_mode');
      }
      if (from < 25) {
        const name = 'read_state';
        final table = readStateTable;
        await _createTableIfMissing(m, name, table);
        await _addColumnIfMissing(
          m,
          name,
          table,
          table.lastTailPage,
          'last_tail_page',
        );
        await _addColumnIfMissing(
          m,
          name,
          table,
          table.lastTailPostId,
          'last_tail_post_id',
        );
      }
      if (from < 27) await _ensureReadOrigins(m);
      if (from < 29) {
        await _createTableIfMissing(
          m,
          'thread_notice',
          threadNoticeTable,
          indices: [threadNoticeOrderIdx],
        );
        await _addColumnIfMissing(
          m,
          'thread_notice',
          threadNoticeTable,
          threadNoticeTable.isNew,
          'is_new',
        );
        await customStatement(
          'CREATE INDEX IF NOT EXISTS thread_notice_unread_idx ON thread_notice(site_id, owner, is_new, thread_id)',
        );
        await _createTableIfMissing(
          m,
          'pending_notice_visit',
          pendingNoticeVisitTable,
        );
      }
      // Mainline v32 has media caches but may not have either OCR table.
      if (from < 33) await _upgradeOcr(m);
      if (from < 32) {
        for (final table in <TableInfo<Table, Object?>>[
          imageIndexTable,
          videoMetadataTable,
          aiTaskDraftTable,
        ]) {
          await _createTableIfMissing(m, table.actualTableName, table);
        }
      }
      if (from < 33) {
        await _addColumnIfMissing(
          m,
          'local_image_source',
          localImageSourceTable,
          localImageSourceTable.thumbnail,
          'thumbnail',
        );
      }
      if (from < 34) {
        await _createTableIfMissing(m, 'system_notice', systemNoticeTable);
      }
      if (from < 35) {
        // Early development databases can lack this table.
        await _createTableIfMissing(m, 'thread_meta', threadMetaTable);
        await _ensureColumns(m, threadMetaTable, [
          threadMetaTable.isRated,
          threadMetaTable.titleStyleJson,
        ]);
      }
    },
    beforeOpen: (details) async {
      await _ensureImageSearch();

      // Defensive repair: ensure v12/v13 protected tables exist even if an
      // earlier dev branch wrote user_version=12 with different table names.
      if (!details.wasCreated) {
        final existing = (await customSelect(
          "SELECT name FROM sqlite_master WHERE type = 'table'",
        ).get()).map((r) => r.read<String>('name')).toSet();
        final m = createMigrator();
        await _ensureReadOrigins(m, existing: existing);
        if (!existing.contains('forum_favorite_thread')) {
          await m.createTable(forumFavoriteThreadTable);
          await m.createIndex(forumFavoriteThreadOrderIdx);
        }
        if (!existing.contains('local_post_note')) {
          await m.createTable(localPostNoteTable);
          await m.createIndex(localPostNoteThreadIdx);
          await m.createIndex(localPostNoteSavedIdx);
        }
        if (!existing.contains('compose_draft')) {
          await m.createTable(composeDraftTable);
          await m.createIndex(composeDraftSiteUpdatedIdx);
          await m.createIndex(composeDraftLookupIdx);
        }
        await _addColumnIfMissing(
          m,
          'local_post_note',
          localPostNoteTable,
          localPostNoteTable.explicitBookmark,
          'explicit_bookmark',
        );
        if (!existing.contains('my_thread_mirror')) {
          await m.createTable(myThreadMirrorTable);
          await m.createIndex(myThreadMirrorOrderIdx);
        }
        if (!existing.contains('my_post_mirror')) {
          await m.createTable(myPostMirrorTable);
          await m.createIndex(myPostMirrorOrderIdx);
        }
        if (!existing.contains('authored_post_source')) {
          await m.createTable(authoredPostSourceTable);
          await m.createIndex(authoredPostSourceThreadIdx);
        }
        if (!existing.contains('local_post_highlight')) {
          await m.createTable(localPostHighlightTable);
          await m.createIndex(localPostHighlightPostIdx);
          await m.createIndex(localPostHighlightThreadIdx);
        }
        if (existing.contains('post_cache')) {
          await customStatement(
            'CREATE INDEX IF NOT EXISTS post_cache_author_idx '
            'ON post_cache (site_id, author_id, posted_at_ms)',
          );
          await _ensureColumns(m, postCacheTable, [
            postCacheTable.clientTagUrl,
            postCacheTable.canEdit,
            postCacheTable.plainText,
          ]);
          await _ensurePostSearchFts();
        }
        if (existing.contains('ai_summary')) {
          await _migrateAiSummaryToCompositePk(m);
        }
        if (!existing.contains('board_list_page_cache')) {
          await m.createTable(boardListPageTable);
          await _backfillBoardListPageCache();
        }
      }
    },
  );

  Future<void> _migrateWatchlistTopicsToDossiers() async {
    final tableCheck = await customSelect(
      "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'ai_watchlist_topic'",
    ).get();
    if (tableCheck.isEmpty) return;
    final cols = await customSelect(
      'PRAGMA table_info(ai_watchlist_topic)',
    ).get();
    final hasSiteId = cols.any((row) => row.read<String>('name') == 'site_id');
    final rows = await customSelect(
      hasSiteId
          ? 'SELECT site_id, id, title, keywords_json, board_scope, created_at_ms '
                'FROM ai_watchlist_topic WHERE enabled = 1 '
                'ORDER BY sort_order ASC, created_at_ms ASC'
          : "SELECT '4d4y' AS site_id, id, title, keywords_json, board_scope, created_at_ms "
                'FROM ai_watchlist_topic WHERE enabled = 1 '
                'ORDER BY sort_order ASC, created_at_ms ASC',
    ).get();
    for (final row in rows) {
      final siteId = row.read<String>('site_id');
      final rawId = row.read<String>('id');
      final title = row.read<String>('title');
      final keywordsJson = row.read<String>('keywords_json');
      final boardScope = row.read<String>('board_scope');
      final createdAtMs = row.read<int>('created_at_ms');
      var keywords = const <String>[];
      try {
        final decoded = jsonDecode(keywordsJson);
        if (decoded is List) {
          keywords = decoded
              .map((e) => e.toString().trim())
              .where((s) => s.isNotEmpty)
              .toList();
        }
      } catch (_) {}
      final brief = keywords.isEmpty
          ? '持续追踪社区关于「$title」的新讨论、关键评测与行情动态。'
          : '持续追踪社区关于「$title」的讨论与动态，重点关注关键词：${keywords.join('、')}。';
      final artifactId = 'dossier:wl_$rawId';
      await into(aiLivingArtifactTable).insert(
        AiLivingArtifactTableCompanion.insert(
          siteId: siteId,
          id: artifactId,
          kind: 'dossier',
          title: title,
          brief: Value<String>(brief),
          boardScope: Value<String>(boardScope.isEmpty ? 'all' : boardScope),
          pinned: const Value<bool>(true),
          watermarkMs: const Value<int>(0),
          unreadDeltaCount: const Value<int>(0),
          payloadJson: const Value<String>('{}'),
          qaTurnsJson: const Value<String>('[]'),
          promptHash: const Value<String>(''),
          createdAtMs: createdAtMs,
          updatedAtMs: createdAtMs,
        ),
        mode: InsertMode.insertOrIgnore,
      );
    }
  }

  /// Migrates `ai_summary` from PK `(site_id, thread_id)` to `(site_id, thread_id, mode)`
  /// idempotently so each lens keeps its own cached summary without overwriting others.
  Future<void> _migrateAiSummaryToCompositePk(Migrator m) async {
    final cols = await customSelect('PRAGMA table_info(ai_summary)').get();
    if (cols.isEmpty) return;
    final pkCols = <String>{
      for (final row in cols)
        if (row.read<int>('pk') > 0) row.read<String>('name'),
    };
    if (pkCols.contains('site_id') &&
        pkCols.contains('thread_id') &&
        pkCols.contains('mode')) {
      return;
    }
    final colNames = cols.map((r) => r.read<String>('name')).toSet();
    await customStatement(
      'ALTER TABLE ai_summary RENAME TO _ai_summary_old_v18',
    );
    await m.createTable(aiSummaryTable);
    String pick(String name, String fallbackExpr) =>
        colNames.contains(name) ? name : fallbackExpr;
    await customStatement('''
      INSERT OR REPLACE INTO ai_summary (
        site_id, thread_id, covered_until_sort_key, covered_post_count,
        summary_md, post_ids_by_sequence_json, citations_json,
        suggested_followups_json, audit_summary, steps_json, elapsed_ms,
        mode, model, prompt_hash, prompt_version, created_at_ms
      )
      SELECT
        ${pick('site_id', "'4d4y'")},
        thread_id,
        covered_until_sort_key,
        covered_post_count,
        summary_md,
        post_ids_by_sequence_json,
        ${pick('citations_json', "'[]'")},
        ${pick('suggested_followups_json', "'[]'")},
        ${pick('audit_summary', "''")},
        ${pick('steps_json', "'[]'")},
        ${pick('elapsed_ms', '0')},
        COALESCE(NULLIF(${pick('mode', "'standard'")}, ''), 'standard'),
        model,
        ${pick('prompt_hash', "''")},
        prompt_version,
        created_at_ms
      FROM _ai_summary_old_v18
    ''');
    await customStatement('DROP TABLE _ai_summary_old_v18');
  }

  Future<void> _ensureReadOrigins(Migrator m, {Set<String>? existing}) async {
    final state = readStateTable;
    final log = dailyReadLogTable;
    for (final table in <TableInfo<Table, Object?>>[state, log]) {
      if (existing == null) {
        await _createTableIfMissing(m, table.actualTableName, table);
      } else if (!existing.contains(table.actualTableName)) {
        await m.createTable(table);
      }
    }
    await _ensureColumns(m, state, [
      state.lastTailPage,
      state.lastTailPostId,
      state.markedUnread,
      state.origin,
      state.fullSeconds,
      state.readVersion,
      state.activeSeconds,
    ]);
    await _ensureColumns(m, log, [
      log.origin,
      log.fullSeconds,
      log.readVersion,
      log.activeSeconds,
    ]);
  }

  /// One schema read per table, including on the common no-repair startup path.
  Future<void> _ensureColumns(
    Migrator m,
    TableInfo<Table, Object?> table,
    List<GeneratedColumn<Object>> columns,
  ) async {
    final rows = await customSelect(
      'PRAGMA table_info(${table.actualTableName})',
    ).get();
    final names = rows.map((row) => row.read<String>('name')).toSet();
    for (final column in columns) {
      if (!names.contains(column.name)) await m.addColumn(table, column);
    }
  }

  Future<void> _addColumnIfMissing(
    Migrator m,
    String tableName,
    TableInfo<Table, Object?> table,
    GeneratedColumn<Object> column,
    String columnName,
  ) async {
    final cols = await customSelect('PRAGMA table_info($tableName)').get();
    final exists = cols.any((row) => row.read<String>('name') == columnName);
    if (!exists) {
      await m.addColumn(table, column);
    }
  }

  Future<void> _createTableIfMissing(
    Migrator m,
    String tableName,
    TableInfo<Table, Object?> table, {
    List<Index> indices = const <Index>[],
  }) async {
    final exists = await customSelect(
      "SELECT name FROM sqlite_master WHERE type = 'table' AND name = ?1",
      variables: <Variable<Object>>[Variable.withString(tableName)],
    ).get();
    if (exists.isEmpty) {
      await m.createTable(table);
      for (final index in indices) {
        await m.createIndex(index);
      }
    }
  }

  /// Freezes existing `thread_meta` list-page memberships (`list_page > 0`)
  /// into `board_list_page_cache` on v20 → v21 upgrade so background SWR or
  /// AI sync on first boot after upgrade cannot scramble legacy latest caches.
  Future<void> _backfillBoardListPageCache() async {
    final hasMeta = (await customSelect(
      "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'thread_meta'",
    ).get()).isNotEmpty;
    if (!hasMeta) return;
    final existingRows = await customSelect(
      'SELECT site_id, board_id, page FROM board_list_page_cache',
    ).get();
    final existingKeys = <String>{
      for (final row in existingRows)
        '${row.read<String>('site_id')}\u0000${row.read<String>('board_id')}\u0000${row.read<int>('page')}',
    };
    final metaRows = await customSelect(
      'SELECT site_id, thread_id, board_id, title, type_label, author_name, '
      'author_id, created_date_ms, reply_count, view_count, last_post_at_ms, '
      'last_poster_name, is_sticky, has_image, has_attachment, is_digest, '
      'list_page, list_total_pages, list_fetched_at_ms, fetched_at_ms '
      'FROM thread_meta '
      'WHERE list_page IS NOT NULL AND list_page > 0 '
      'ORDER BY site_id ASC, board_id ASC, list_page ASC, '
      'is_sticky DESC, last_post_at_ms DESC',
    ).get();
    if (metaRows.isEmpty) return;

    final grouped = <String, List<QueryRow>>{};
    for (final row in metaRows) {
      final key =
          '${row.read<String>('site_id')}\u0000${row.read<String>('board_id')}\u0000${row.read<int>('list_page')}';
      if (existingKeys.contains(key)) continue;
      grouped.putIfAbsent(key, () => <QueryRow>[]).add(row);
    }

    for (final group in grouped.values) {
      final first = group.first;
      final siteId = first.read<String>('site_id');
      final boardId = first.read<String>('board_id');
      final page = first.read<int>('list_page');
      var totalPages = page;
      var fetchedAtMs = first.read<int>('fetched_at_ms');
      final threads = <Map<String, Object?>>[];
      for (final row in group) {
        final rowTotal = row.readNullable<int>('list_total_pages');
        if (rowTotal != null && rowTotal > totalPages) totalPages = rowTotal;
        final rowFetched = row.readNullable<int>('list_fetched_at_ms');
        if (rowFetched != null && rowFetched > fetchedAtMs) {
          fetchedAtMs = rowFetched;
        }
        final typeLabel = row.readNullable<String>('type_label');
        final isSticky = row.read<bool>('is_sticky');
        final hasImage = row.read<bool>('has_image');
        final hasAttachment = row.read<bool>('has_attachment');
        final isDigest = row.read<bool>('is_digest');
        threads.add(<String, Object?>{
          'id': row.read<String>('thread_id'),
          'boardId': row.read<String>('board_id'),
          'title': row.read<String>('title'),
          'typeLabel': ?typeLabel,
          'authorName': row.read<String>('author_name'),
          'authorId': row.read<String>('author_id'),
          'createdDateMs': row.read<int>('created_date_ms'),
          'replyCount': row.read<int>('reply_count'),
          'viewCount': row.read<int>('view_count'),
          'lastPostAtMs': row.read<int>('last_post_at_ms'),
          'lastPosterName': row.read<String>('last_poster_name'),
          if (isSticky) 'isSticky': true,
          if (hasImage) 'hasImage': true,
          if (hasAttachment) 'hasAttachment': true,
          if (isDigest) 'isDigest': true,
        });
      }
      final payload = <String, Object?>{
        'boardId': boardId,
        'page': page,
        'totalPages': totalPages,
        'mode': 'latest',
        'threads': threads,
        'subforums': const <Map<String, Object?>>[],
      };
      await into(boardListPageTable).insertOnConflictUpdate(
        BoardListPageTableCompanion.insert(
          siteId: siteId,
          boardId: boardId,
          page: page,
          resultJson: jsonEncode(payload),
          fetchedAtMs: fetchedAtMs,
        ),
      );
    }
  }

  /// Creates the FTS5 trigram virtual table & triggers over `post_cache`
  /// idempotently. Falls back cleanly if the SQLite build lacks FTS5 trigram.
  Future<void> _ensurePostSearchFts() async {
    final postCacheExists = await customSelect(
      "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'post_cache'",
    ).get();
    if (postCacheExists.isEmpty) return;
    try {
      await customStatement('''
        CREATE VIRTUAL TABLE IF NOT EXISTS post_cache_fts USING fts5(
          plain_text,
          author_name,
          content='post_cache',
          content_rowid='rowid',
          tokenize='trigram'
        )
      ''');
      await customStatement('''
        CREATE TRIGGER IF NOT EXISTS post_cache_fts_ai AFTER INSERT ON post_cache BEGIN
          INSERT INTO post_cache_fts(rowid, plain_text, author_name)
          VALUES (new.rowid, new.plain_text, new.author_name);
        END
      ''');
      await customStatement('''
        CREATE TRIGGER IF NOT EXISTS post_cache_fts_ad AFTER DELETE ON post_cache BEGIN
          INSERT INTO post_cache_fts(post_cache_fts, rowid, plain_text, author_name)
          VALUES ('delete', old.rowid, old.plain_text, old.author_name);
        END
      ''');
      await customStatement('''
        CREATE TRIGGER IF NOT EXISTS post_cache_fts_au AFTER UPDATE OF plain_text, author_name ON post_cache BEGIN
          INSERT INTO post_cache_fts(post_cache_fts, rowid, plain_text, author_name)
          VALUES ('delete', old.rowid, old.plain_text, old.author_name);
          INSERT INTO post_cache_fts(rowid, plain_text, author_name)
          VALUES (new.rowid, new.plain_text, new.author_name);
        END
      ''');
    } catch (_) {
      // Graceful fallback when running against an embedded SQLite without trigram.
    }
  }

  Future<void> _upgradeOcr(Migrator m) async {
    final legacy = (await customSelect(
      'PRAGMA table_info(local_image_text)',
    ).get()).any((column) => column.read<String>('name') == 'image_key');
    await transaction(() async {
      if (legacy) {
        for (final op in const ['ai', 'au', 'ad']) {
          await customStatement(
            'DROP TRIGGER IF EXISTS local_image_text_fts_$op',
          );
        }
        await customStatement('DROP TABLE IF EXISTS local_image_text_fts');
        await customStatement('ALTER TABLE local_image_text RENAME TO ocr_v30');
      }
      await _createTableIfMissing(m, 'local_image_text', localImageTextTable);
      await _createTableIfMissing(
        m,
        'local_image_source',
        localImageSourceTable,
        indices: [localImageSourceThreadIdx, localImageSourceArchiveIdx],
      );
      if (!legacy) return;
      // v30 only knew the URL key and display text. Keep it searchable
      // until the next recognition supplies geometry.
      await customStatement("""
        INSERT OR IGNORE INTO local_image_text
          (site_id,image_hash,model,revision,original_text,metadata_json,updated_at_ms)
        SELECT site_id,image_key,'v30','v30',ocr_text,'{}',updated_at_ms
        FROM ocr_v30 ORDER BY updated_at_ms DESC
      """);
      await customStatement("""
        INSERT INTO local_image_source
          (site_id,image_key,image_url,thread_id,post_id,floor,image_index,image_hash,model)
        SELECT site_id,image_key,image_url,thread_id,post_id,floor,image_index,image_key,'v30'
        FROM ocr_v30
      """);
      await customStatement('DROP TABLE ocr_v30');
    });
  }

  Future<void> _ensureImageSearch() async {
    final existing = (await customSelect(
      "SELECT name FROM sqlite_master WHERE name LIKE 'ai_image_reading%' OR name LIKE 'local_image_text%'",
    ).get()).map((row) => row.read<String>('name')).toSet();
    final m = createMigrator();
    if (!existing.contains('ai_image_reading')) {
      await m.createTable(aiImageReadingTable);
    }
    for (final index in [
      aiImageReadingThreadIdx,
      aiImageReadingPostIdx,
      aiImageReadingUpdatedIdx,
    ]) {
      if (!existing.contains(index.entityName)) await m.createIndex(index);
    }
    await _ensureImageFts(existing, 'ai_image_reading', [
      'short_label',
      'summary_text',
      'ocr_text',
    ]);
    await _ensureImageFts(existing, 'local_image_text', ['ocr_text']);
  }

  Future<void> _ensureImageFts(
    Set<String> existing,
    String table,
    List<String> fields,
  ) async {
    final fts = '${table}_fts';
    final columns = fields.join(',');
    final values = fields.map((name) => 'new.$name').join(',');
    final old = fields.map((name) => 'old.$name').join(',');
    try {
      await customStatement(
        "CREATE VIRTUAL TABLE IF NOT EXISTS $fts USING fts5($columns,content='$table',content_rowid='rowid',tokenize='trigram')",
      );
    } catch (e) {
      if (e.toString().contains('no such module') ||
          e.toString().contains('no such tokenizer')) {
        return;
      }
      rethrow;
    }
    final insert =
        'INSERT INTO $fts(rowid,$columns) VALUES(new.rowid,$values);';
    final remove =
        "INSERT INTO $fts($fts,rowid,$columns) VALUES('delete',old.rowid,$old);";
    var rebuild = !existing.contains(fts);
    for (final (suffix, event, body) in [
      ('ai', 'INSERT', insert),
      ('ad', 'DELETE', remove),
      (
        'au',
        'UPDATE OF ${table == "local_image_text" ? "original_text,corrected_text" : columns}',
        '$remove $insert',
      ),
    ]) {
      final name = '${fts}_$suffix';
      if (!existing.contains(name)) {
        await customStatement(
          'CREATE TRIGGER IF NOT EXISTS $name AFTER $event ON $table BEGIN $body END',
        );
        rebuild = true;
      }
    }
    if (rebuild) {
      await customStatement("INSERT INTO $fts($fts) VALUES('rebuild')");
    }
  }
}
