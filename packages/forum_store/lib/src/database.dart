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
  ],
)
class DejavuDatabase extends _$DejavuDatabase {
  DejavuDatabase(super.e);

  @override
  int get schemaVersion => 4;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      await m.createAll();
    },
    onUpgrade: (m, from, to) async {
      if (from < 2) {
        await m.createTable(readingActivityTable);
        await m.createTable(userProfileCacheTable);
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
    },
  );
}
