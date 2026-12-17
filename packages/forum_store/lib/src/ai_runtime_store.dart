import 'package:drift/drift.dart';

import 'database.dart';

/// Preload only the active site's recovery records before task providers build.
final class AiRuntimeStore {
  AiRuntimeStore(this.db, this.siteId);

  final DejavuDatabase db;
  final String siteId;
  Map<String, String> _drafts = const {};
  Map<String, String> get drafts => _drafts;
  Map<String, String> _committed = const {};
  Future<void> _writes = Future.value();
  Future<void> get flushed => _writes;

  Future<void> initialize() async {
    try {
      final rows = await (db.select(
        db.aiTaskDraftTable,
      )..where((t) => t.siteId.equals(siteId))).get();
      _drafts = _committed = Map.unmodifiable({
        for (final r in rows) r.taskId: r.draftJson,
      });
    } on Exception {
      // An unavailable recovery snapshot should not block the reader.
    }
  }

  /// Updates the synchronous snapshot immediately. Compare with the last
  /// committed snapshot *inside* the queue, including after a failed write.
  Future<void> saveDrafts(Map<String, String> values) {
    final next = _drafts = Map.unmodifiable(values);
    final write = _writes.then((_) async {
      final table = db.aiTaskDraftTable;
      final removed = _committed.keys
          .where((k) => !next.containsKey(k))
          .toList();
      final changed = [
        for (final e in next.entries)
          if (_committed[e.key] != e.value)
            AiTaskDraftRow(siteId: siteId, taskId: e.key, draftJson: e.value),
      ];
      if (removed.isEmpty && changed.isEmpty) return;
      await db.batch((b) {
        if (removed.isNotEmpty) {
          b.deleteWhere(
            table,
            (t) => t.siteId.equals(siteId) & t.taskId.isIn(removed),
          );
        }
        if (changed.isNotEmpty) b.insertAllOnConflictUpdate(table, changed);
      });
      _committed = next;
    });
    _writes = write.catchError((Object _) {});
    return write;
  }
}
