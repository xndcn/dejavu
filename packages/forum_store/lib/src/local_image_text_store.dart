import 'package:drift/drift.dart';
import 'package:forum_core/forum_core.dart';

import 'database.dart';

typedef OcrOrigin = ({
  String url,
  String threadId,
  String postId,
  int? floor,
  int imageIndex,
});

class _Obsolete implements Exception {}

/// Only the gallery reads the layout. Search joins source rows to the virtual
/// effective text and never selects the metadata blob.
final class LocalImageTextStore {
  LocalImageTextStore(this.db, this.siteId);
  final DejavuDatabase db;
  final String siteId;

  Future<LocalImageTextRow?> load(String hash, String model) =>
      (db.select(db.localImageTextTable)..where(
            (r) =>
                r.siteId.equals(siteId) &
                r.imageHash.equals(hash) &
                r.model.equals(model),
          ))
          .getSingleOrNull();

  /// Publish the archive and its locations together. A stale correction or
  /// cancelled recognition must not leave an index ahead of the archive.
  Future<bool> save(
    LocalImageTextRow row,
    Iterable<OcrOrigin> origins, {
    String? expectedRevision,
    bool Function()? current,
    bool bindOnly = false,
  }) async {
    if (row.siteId != siteId) throw ArgumentError('siteId');
    try {
      await db.transaction(() async {
        if (current?.call() == false) throw _Obsolete();
        final table = db.localImageTextTable;
        final query = db.selectOnly(table)
          ..addColumns([table.revision])
          ..where(
            table.siteId.equals(siteId) &
                table.imageHash.equals(row.imageHash) &
                table.model.equals(row.model),
          );
        final revision = (await query.getSingleOrNull())?.read(table.revision);
        if ((expectedRevision != null && revision != expectedRevision) ||
            (bindOnly && revision != row.revision)) {
          throw _Obsolete();
        }
        if (!bindOnly && revision != row.revision) {
          await db.into(table).insertOnConflictUpdate(row.toCompanion(false));
        }
        for (final origin in origins) {
          await _bind(row, origin);
        }
        if (current?.call() == false) throw _Obsolete();
      });
      return true;
    } on _Obsolete {
      return false;
    }
  }

  LocalImageSourceRow _source(LocalImageTextRow row, OcrOrigin o) =>
      LocalImageSourceRow(
        siteId: siteId,
        imageHash: row.imageHash,
        model: row.model,
        imageKey: forumImageKey(o.url),
        imageUrl: o.url,
        threadId: o.threadId,
        postId: o.postId,
        floor: o.floor,
        imageIndex: o.imageIndex,
        thumbnail: false,
      );

  Future<void> _bind(LocalImageTextRow row, OcrOrigin origin) async {
    final t = db.localImageSourceTable;
    final source = _source(row, origin);
    final key = source.imageKey;
    Expression<bool> matches($LocalImageSourceTableTable r) =>
        r.siteId.equals(siteId) & r.imageKey.equals(key);
    final existing = await (db.select(t)..where(matches)).get();
    if (row.ocrText.isEmpty) {
      if (existing.isNotEmpty) await (db.delete(t)..where(matches)).go();
    } else {
      if (existing.any(
        (o) => o.imageHash != row.imageHash || o.model != row.model,
      )) {
        await (db.update(t)..where(matches)).write(
          LocalImageSourceTableCompanion(
            imageHash: Value(row.imageHash),
            model: Value(row.model),
          ),
        );
      }
      if (!existing.contains(source)) {
        await db.into(t).insertOnConflictUpdate(source.toCompanion(false));
      }
    }
    if (existing.any((o) => o.model == 'v30')) await _dropFallback(key);
  }

  Future<void> _dropFallback(String key) async {
    await (db.delete(db.localImageTextTable)..where(
          (r) =>
              r.siteId.equals(siteId) &
              r.imageHash.equals(key) &
              r.model.equals('v30'),
        ))
        .go();
  }
}
