import 'dart:io';

import 'package:drift/native.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:test/test.dart';

class _Site implements ForumAdapter {
  @override
  String siteId = '4d4y';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('v28 records gain NEW state without lighting old history', () async {
    final dir = await Directory.systemTemp.createTemp('dejavu-old-notices');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/db');
    var db = DejavuDatabase(NativeDatabase(file));
    await db.customStatement('DROP TABLE pending_notice_visit');
    await db.customStatement('DROP INDEX thread_notice_unread_idx');
    await db.customStatement('ALTER TABLE thread_notice DROP COLUMN is_new');
    await db.customStatement(
      "INSERT INTO thread_notice VALUES ('4d4y','1','p:42:51','42','51','标题','作者','',0)",
    );
    await db.customStatement('PRAGMA user_version=28');
    await db.close();
    db = DejavuDatabase(NativeDatabase(file));
    final row = await db.select(db.threadNoticeTable).getSingle();
    expect(row.postId, '51');
    expect(row.isNew, isFalse);
    expect(await db.select(db.pendingNoticeVisitTable).get(), isEmpty);
    await db.close();
  });

  test(
    'split copies of one answer merge and keep their unread state',
    () async {
      final db = DejavuDatabase(NativeDatabase.memory());
      final scheduler = RequestScheduler();
      addTearDown(db.close);
      addTearDown(scheduler.close);
      final repo = ForumRepository(
        adapter: _Site(),
        db: db,
        scheduler: scheduler,
      );
      ThreadNotice row(String tid, String? pid, {String author = 'river'}) => (
        title: author.isEmpty ? '查看' : '主题',
        author: author,
        threadId: tid,
        postId: pid,
        time: author.isEmpty ? '' : '2026-12-25 11:49',
        postedAtMs: author.isEmpty ? null : 1,
        isNew: author.isNotEmpty && pid == null,
      );
      for (final tid in ['42', '43']) {
        await repo.saveThreadNotices('1', [
          row(tid, null),
          row(tid, '5$tid', author: ''),
        ]);
      }
      await repo.acknowledgeThreadNotices('1', '43', pendingHint: false);
      await repo.saveThreadNotices('1', [row('42', '542'), row('43', '543')]);
      final items = (await repo.loadCachedThreadNotices('1')).items;
      expect(
        {for (final n in items) n.postId: n.isNew},
        {'542': true, '543': false},
      );
      expect(items, hasLength(2));
      expect(items.every((n) => n.author == 'river'), isTrue);
    },
  );

  test(
    'v27 upgrade, restart, cache eviction and scoped reply history',
    () async {
      final dir = await Directory.systemTemp.createTemp('dejavu-notices');
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/db');
      var db = DejavuDatabase(NativeDatabase(file));
      await db.customStatement('DROP TABLE thread_notice');
      await db.customStatement('PRAGMA user_version=27');
      await db.close();
      final site = _Site();
      final scheduler = RequestScheduler();
      addTearDown(scheduler.close);
      ForumRepository open() {
        db = DejavuDatabase(NativeDatabase(file));
        return ForumRepository(adapter: site, db: db, scheduler: scheduler);
      }

      final repo = open();
      ThreadNotice item(String name) => (
        title: '主题',
        author: name,
        threadId: '42',
        postId: null,
        time: '09:42',
        postedAtMs: null,
        isNew: true,
      );
      await repo.saveThreadNotices('1', [item('a'), item('b'), item('a')]);
      await db.close();
      final after = open();
      await CacheEvictor(db).clearPostCache();
      await HistoryPruner(db).prune(DateTime.now());
      final page = await after.loadCachedThreadNotices('1', limit: 1);
      expect(page.hasMore, isTrue);
      expect(page.items.single.author, 'b');
      expect(page.items.single.isNew, isTrue);
      final rest = await after.loadCachedThreadNotices(
        '1',
        after: page.items.single,
      );
      expect(rest.items.single.author, 'a');
      expect(rest.hasMore, isFalse);
      expect((await after.loadCachedThreadNotices('2')).items, isEmpty);
      expect(await after.unreadNoticeCount('1'), 2);
      await after.acknowledgeThreadNotices('2', '42', pendingHint: false);
      expect(await after.unreadNoticeCount('1'), 2);
      await after.acknowledgeThreadNotices('1', '42', pendingHint: false);
      await after.saveThreadNotices('1', [item('a')]);
      expect(await after.unreadNoticeCount('1'), 0);
      site.siteId = 'other';
      expect((await after.loadCachedThreadNotices('1')).items, isEmpty);
      expect(
        AgentSqlExecutor.validateSql('SELECT * FROM thread_notice').isValid,
        isFalse,
      );
      expect(
        () => StorageInspector(db).queryTableRows('thread_notice'),
        throwsArgumentError,
      );
      await db.close();
    },
  );
}
