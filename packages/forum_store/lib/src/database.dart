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
  ],
)
class DejavuDatabase extends _$DejavuDatabase {
  DejavuDatabase(super.e);

  @override
  int get schemaVersion => 1;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      await m.createAll();
    },
  );
}
