import 'package:drift/drift.dart';

import 'database.dart';

/// The media owners serialize operations and produce only the changed keys.
final class MediaCacheStore {
  MediaCacheStore(this.db, this.siteId);

  final DejavuDatabase db;
  final String siteId;

  Future<List<ImageIndexRow>> images() =>
      (db.select(db.imageIndexTable)
            ..where((t) => t.siteId.equals(siteId))
            ..orderBy([(t) => OrderingTerm.asc(t.layoutOrder)]))
          .get();

  Future<void> patchImages(
    List<ImageIndexRow> changed,
    Set<String> removed,
  ) async {
    if (changed.any((row) => row.siteId != siteId)) {
      throw ArgumentError('siteId');
    }
    final table = db.imageIndexTable;
    await db.batch((b) {
      for (final key in removed) {
        b.deleteWhere(
          table,
          (t) => t.siteId.equals(siteId) & t.imageKey.equals(key),
        );
      }
      // Include explicit NULLs when a file or its layout hint is evicted.
      if (changed.isNotEmpty) {
        b.insertAllOnConflictUpdate(
          table,
          changed.map((r) => r.toCompanion(false)),
        );
      }
    });
  }

  Future<void> clearImages() async {
    await (db.delete(
      db.imageIndexTable,
    )..where((t) => t.siteId.equals(siteId))).go();
  }

  Future<List<VideoMetadataRow>> videos() =>
      (db.select(db.videoMetadataTable)
            ..where((t) => t.siteId.equals(siteId))
            ..orderBy([(t) => OrderingTerm.asc(t.cacheOrder)]))
          .get();

  Future<void> patchVideos(
    List<VideoMetadataRow> changed,
    Set<String> removed,
  ) async {
    if (changed.any((row) => row.siteId != siteId)) {
      throw ArgumentError('siteId');
    }
    final table = db.videoMetadataTable;
    await db.batch((b) {
      for (final key in removed) {
        b.deleteWhere(
          table,
          (t) => t.siteId.equals(siteId) & t.cacheKey.equals(key),
        );
      }
      if (changed.isNotEmpty) b.insertAllOnConflictUpdate(table, changed);
    });
  }
}
