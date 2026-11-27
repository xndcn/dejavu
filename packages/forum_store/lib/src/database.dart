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
  ],
)
class DejavuDatabase extends _$DejavuDatabase {
  DejavuDatabase(super.e);

  @override
  int get schemaVersion => 2;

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
    },
  );
}
