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
  ],
)
class DejavuDatabase extends _$DejavuDatabase {
  DejavuDatabase(super.e);

  @override
  int get schemaVersion => 10;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      await m.createAll();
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
          INSERT INTO daily_read_log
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
    },
  );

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
}
