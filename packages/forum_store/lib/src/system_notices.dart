import 'package:drift/drift.dart';
import 'package:forum_core/forum_core.dart';

import 'database.dart';
import 'forum_repository.dart';

typedef SystemNoticeEntry = ({SystemNotice notice, bool isNew});

extension SystemNoticeHistory on ForumRepository {
  /// Newest first. An account collects only a handful of these.
  Future<List<SystemNoticeEntry>> cachedSystemNotices(String owner) async {
    final query = db.select(db.systemNoticeTable)
      ..where((t) => t.siteId.equals(siteId) & t.owner.equals(owner))
      ..orderBy([
        (t) => OrderingTerm.desc(t.sortKey),
        (t) => OrderingTerm.desc(t.noticeKey),
      ]);
    return [
      for (final row in await query.get())
        (
          notice: (
            message: row.message,
            title: row.title,
            threadId: row.threadId,
            actor: row.actor,
            action: row.action,
            reason: row.reason,
            time: row.timeLabel,
            postedAtMs: row.sortKey == 0 ? null : row.sortKey,
          ),
          isNew: row.isNew,
        ),
    ];
  }

  /// The forum marks no row as new, it only counts them. The first [unread]
  /// rows not seen on this device are the ones behind that count.
  Future<void> saveSystemNotices(
    String owner,
    List<SystemNotice> items, {
    int unread = 0,
  }) => db.transaction(() async {
    if (items.isEmpty) return;
    final t = db.systemNoticeTable;
    final query = db.selectOnly(t)
      ..addColumns([t.noticeKey])
      ..where(
        t.siteId.equals(siteId) &
            t.owner.equals(owner) &
            t.noticeKey.isIn(items.map((i) => i.noticeKey)),
      );
    final known = {for (final row in await query.get()) row.read(t.noticeKey)!};
    final added = [
      for (final item in items)
        if (known.add(item.noticeKey)) item,
    ];
    await db.batch((batch) {
      batch.insertAll(t, [
        for (final (index, item) in added.indexed)
          SystemNoticeRow(
            siteId: siteId,
            owner: owner,
            noticeKey: item.noticeKey,
            message: item.message,
            title: item.title,
            threadId: item.threadId,
            actor: item.actor,
            action: item.action,
            reason: item.reason,
            timeLabel: item.time,
            sortKey: item.postedAtMs ?? 0,
            isNew: index < unread,
          ),
      ]);
    });
  });

  Future<void> acknowledgeSystemNotices(String owner) =>
      (db.update(db.systemNoticeTable)..where(
            (t) => t.siteId.equals(siteId) & t.owner.equals(owner) & t.isNew,
          ))
          .write(const SystemNoticeTableCompanion(isNew: Value(false)));
}
