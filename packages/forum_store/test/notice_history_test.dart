import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:test/test.dart';

class _Offline implements ForumAdapter {
  @override
  String get siteId => '4d4y';
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late DejavuDatabase db;
  late ForumRepository repo;
  setUp(() async {
    db = DejavuDatabase(NativeDatabase.memory());
    repo = ForumRepository(
      adapter: _Offline(),
      db: db,
      scheduler: RequestScheduler(),
    );
    addTearDown(db.close);
    addTearDown(repo.scheduler.close);
    await repo.saveThreadNotices('1', [
      for (var i = 1; i <= 101; i++)
        (
          threadId: '42',
          postId: '$i',
          title: '相机',
          author: 'river$i',
          time: '2026-12-16 09:42',
          postedAtMs: i * 1000,
          isNew: i == 101,
        ),
    ]);
    for (final i in [1, 2, 3, 101]) {
      await db
          .into(db.postCacheTable)
          .insert(
            PostCacheTableCompanion.insert(
              siteId: '4d4y',
              threadId: i == 2 ? '43' : '42',
              postId: '$i',
              authorName: '作者',
              authorId: '7',
              sortKey: i,
              floor: Value(i + 2),
              postedAtMs: 1,
              rawHtml: '',
              contentJson: '[]',
              contentHash: 'h',
              parserVersion: 3,
              fetchedAtMs: 1,
              isDeleted: Value(i == 3),
              plainText: Value('Old  巷子 100% _ $i'),
            ),
          );
    }
  });
  test(
    'counts across pages, limits preview and excludes missing, wrong and deleted posts',
    () async {
      final groups = await repo.loadNoticeGroups('1');
      final g = groups.items.single;
      expect(g.total, 101);
      expect(g.unread, 1);
      expect(g.preview.single.floor, 103);
      expect(g.preview.single.excerpt, 'Old 巷子 100% _ 101');
      expect((await repo.loadNoticeGroups('2')).items, isEmpty);
      expect((await repo.loadNoticeHistory('2', '42')).total, 0);
      expect((await repo.loadNoticeHistory('1', '43')).total, 0);
      final seen = await repo.loadNoticeHistory(
        '1',
        '42',
        filter: NoticeFilter.read,
        page: 9,
      );
      expect(seen.page, 5);
      expect(seen.total, 100);
      expect(seen.items, hasLength(20));
      expect(seen.items.last.notice.postId, '1');
      expect(seen.items[18].floor, isNull);
      expect(seen.items[17].excerpt, isEmpty);
      final fresh = await repo.loadNoticeHistory(
        '1',
        '42',
        filter: NoticeFilter.unread,
      );
      expect(fresh.items.single.notice.isNew, isTrue);
      final old = await repo.loadNoticeHistory(
        '1',
        '42',
        oldestFirst: true,
        anchorKey: fresh.items.single.notice.noticeKey,
      );
      expect(old.page, 6);
      expect(old.items.single.notice.postId, '101');
      await repo.acknowledgeThreadNotices('1', '42', pendingHint: false);
      expect((await repo.loadNoticeGroups('1', onlyNew: true)).items, isEmpty);
      expect((await repo.loadNoticeGroups('1')).items.single.preview.length, 2);
    },
  );
  test('literal search has privacy and eviction boundaries', () async {
    for (final q in ['巷子', 'OLD', '%', '_']) {
      expect((await repo.loadNoticeHistory('1', '42', query: q)).total, 2);
    }
    expect(
      (await repo.loadNoticeHistory('1', '42', query: 'RIVER101')).total,
      1,
    );
    for (final q in ['巷子', 'river', '#103']) {
      expect(
        (await repo.loadNoticeHistory(
          '1',
          '42',
          query: q,
          privacy: true,
        )).total,
        0,
      );
    }
    expect(
      (await repo.loadNoticeHistory(
        '1',
        '42',
        query: '09:42',
        privacy: true,
      )).total,
      101,
    );
    await CacheEvictor(db).clearPostCache();
    expect(
      (await repo.loadNoticeGroups('1')).items.single.preview.single.excerpt,
      isEmpty,
    );
    expect((await repo.loadNoticeHistory('1', '42', query: '巷子')).total, 0);
    expect(await repo.unreadNoticeCount('1'), 1);
  });
}
