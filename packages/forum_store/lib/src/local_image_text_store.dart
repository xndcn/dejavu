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

  Future<String?> _revision(String hash, String model) async {
    final table = db.localImageTextTable;
    final query = db.selectOnly(table)
      ..addColumns([table.revision])
      ..where(
        table.siteId.equals(siteId) &
            table.imageHash.equals(hash) &
            table.model.equals(model),
      );
    return (await query.getSingleOrNull())?.read(table.revision);
  }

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
        final revision = await _revision(row.imageHash, row.model);
        if ((expectedRevision != null && revision != expectedRevision) ||
            (bindOnly && revision != row.revision)) {
          throw _Obsolete();
        }
        if (!bindOnly && revision != row.revision) {
          await db
              .into(db.localImageTextTable)
              .insertOnConflictUpdate(row.toCompanion(false));
        }
        for (final origin in origins) {
          await _bind(_source(origin, row.imageHash, row.model));
        }
        if (current?.call() == false) throw _Obsolete();
      });
      return true;
    } on _Obsolete {
      return false;
    }
  }

  /// A reader hit only needs the binding, never the layout blob. Check the
  /// precedence again on publication, in the same transaction as the write.
  Future<bool> bindReader(
    OcrOrigin origin,
    String hash,
    String model, {
    required bool thumbnail,
    required String preferredOriginalModel,
    required bool Function() current,
    LocalImageTextRow? recognized,
  }) async {
    if (recognized != null &&
        (recognized.siteId != siteId ||
            recognized.imageHash != hash ||
            recognized.model != model)) {
      throw ArgumentError('recognition');
    }
    try {
      return await db.transaction(() async {
        if (!current()) throw _Obsolete();
        var source = _source(origin, hash, model, thumbnail: thumbnail);
        final existing = await _sources(source.imageKey);
        final active = existing.firstOrNull;
        if (active != null &&
            !active.thumbnail &&
            active.model != 'v30' &&
            (thumbnail ||
                (active.imageHash == hash &&
                    active.model == preferredOriginalModel)) &&
            await _revision(active.imageHash, active.model) != null) {
          // Protect originals from previews and current higher-quality results
          // from background scans. Otherwise require the exact model revision.
          source = _source(origin, active.imageHash, active.model);
        } else if (await _revision(hash, model) == null) {
          if (recognized == null) return false;
          await db
              .into(db.localImageTextTable)
              .insert(recognized.toCompanion(false));
        }
        await _bind(source, existing);
        if (!current()) throw _Obsolete();
        return true;
      });
    } on _Obsolete {
      return false;
    }
  }

  LocalImageSourceRow _source(
    OcrOrigin o,
    String hash,
    String model, {
    bool thumbnail = false,
  }) => LocalImageSourceRow(
    siteId: siteId,
    imageHash: hash,
    model: model,
    thumbnail: thumbnail,
    imageKey: forumImageKey(o.url),
    imageUrl: o.url,
    threadId: o.threadId,
    postId: o.postId,
    floor: o.floor,
    imageIndex: o.imageIndex,
  );

  Expression<bool> _matches($LocalImageSourceTableTable r, String key) =>
      r.siteId.equals(siteId) & r.imageKey.equals(key);

  Future<List<LocalImageSourceRow>> _sources(String key) => (db.select(
    db.localImageSourceTable,
  )..where((r) => _matches(r, key))).get();

  Future<void> _bind(
    LocalImageSourceRow source, [
    List<LocalImageSourceRow>? rows,
  ]) async {
    final t = db.localImageSourceTable;
    final key = source.imageKey;
    final existing = rows ?? await _sources(key);
    // Keep empty recognitions too. They produce no search hits and prevent
    // an older thumbnail from resurrecting text after a successful empty scan.
    if (existing.any(
      (o) =>
          o.imageHash != source.imageHash ||
          o.model != source.model ||
          o.thumbnail != source.thumbnail,
    )) {
      await (db.update(t)..where((r) => _matches(r, key))).write(
        LocalImageSourceTableCompanion(
          imageHash: Value(source.imageHash),
          model: Value(source.model),
          thumbnail: Value(source.thumbnail),
        ),
      );
    }
    if (!existing.contains(source)) {
      await db.into(t).insertOnConflictUpdate(source.toCompanion(false));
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
