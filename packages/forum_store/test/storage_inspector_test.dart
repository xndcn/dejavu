import 'dart:async';
import 'package:drift/native.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:test/test.dart';

void main() {
  test(
    'inspection, literal searches and writes stay within the asset boundary',
    () async {
      final db = DejavuDatabase(NativeDatabase.memory()),
          inspect = StorageInspector(db);
      addTearDown(db.close);
      final now = DateTime.now().millisecondsSinceEpoch;
      for (final (site, id, tid) in [
        ('A', '1', 't'),
        ('A', '2', 't'),
        ('A', '3', 'u'),
        ('B', '1', 't'),
      ]) {
        await db.customStatement(
          'INSERT INTO post_cache(site_id,post_id,thread_id,sort_key,author_name,author_id,posted_at_ms,raw_html,content_json,parser_version,content_hash,fetched_at_ms) VALUES(?,?,?,1,?,?,0,?,?,1,?,0)',
          [
            site,
            id,
            tid,
            "O'Reilly",
            'a',
            '<p>100%</p>',
            ContentCodec.encode(Content([])),
            'old',
          ],
        );
      }
      await db.customStatement(
        "INSERT INTO thread_page VALUES ('A','t',1,1,2,2,?)",
        [now - 90000000],
      );
      await db.customStatement(
        "INSERT INTO read_state(site_id,thread_id,last_opened_at_ms) VALUES ('A','t',1)",
      );
      final stats = await inspect.listTableStats();
      expect(stats, hasLength(23));
      final gist = stats.singleWhere((t) => t.tableName == 'ai_thread_gist');
      expect(gist.category, 'protected');
      expect(gist.description, '列表微摘要缓存');
      expect(stats.where((t) => t.category == 'protected'), hasLength(17));
      expect(stats.first.estimatedBytes, greaterThan(0));
      final result = await inspect.queryTableRows(
        'post_cache',
        search: "O'Reilly",
        limit: 1,
        offset: 1,
      );
      expect(result.rows.single['post_id'], '2');
      expect(result.total, 4);
      expect(
        (await inspect.queryTableRows('post_cache', search: 'x%')).total,
        0,
      );
      for (final name in [
        ...kProtectedTables,
        'ai_prompt_override',
        'post_cache; delete from read_state',
      ]) {
        await expectLater(inspect.clearCacheTable(name), throwsArgumentError);
      }
      await expectLater(inspect.queryTableRows('other'), throwsArgumentError);
      await expectLater(
        inspect.queryTableRows('post_cache', limit: 0),
        throwsArgumentError,
      );
      expect((await inspect.inspectSwrFreshness('A')).single.stale, isTrue);
      expect((await inspect.cachedThreads('A')), hasLength(2));
      final parsed = ReparsedPost(content: Content([]), contentHash: 'new');
      await expectLater(
        inspect.applyReparsedPost('A', '1', parsed, 2, expectedHtml: 'changed'),
        throwsStateError,
      );
      await inspect.applyReparsedPost(
        'A',
        '1',
        parsed,
        2,
        expectedHtml: '<p>100%</p>',
      );
      final post = await inspect.loadPostForInspection('A', '1');
      expect(post!.storedPost.contentHash, 'new');
      expect(post.parserVersion, 2);
      expect(await inspect.threadPosts('A', 't'), hasLength(2));
      await inspect.clearThreadCache('A', 't');
      expect((await inspect.queryTableRows('thread_page')).total, 0);
      expect((await inspect.queryTableRows('post_cache')).total, 2);
      expect((await inspect.queryTableRows('read_state')).total, 1);
      expect(await inspect.clearCacheTable('post_cache'), 2);
    },
  );
  test(
    'scheduler broadcasts queue, launch, retry and idle without polling',
    () async {
      final s = RequestScheduler(
        maxConcurrent: 1,
        minSpacing: Duration.zero,
        maxSpacing: Duration.zero,
        baseBackoff: Duration.zero,
      );
      final snapshots = <SchedulerSnapshot>[];
      final sub = s.snapshots.listen(snapshots.add);
      final gate = Completer<void>();
      final a = s.schedule(() => gate.future);
      var tries = 0;
      final b = s.schedule(() async {
        if (tries++ == 0) throw const RateLimitedException();
        return ForumRequestContext.priority;
      }, priority: RequestPriority.prefetch);
      expect(s.snapshot.prefetchQueueLength, 1);
      gate.complete();
      await a;
      expect(await b, 'prefetch');
      await Future<void>.delayed(Duration.zero);
      expect(snapshots.last.activeCount, 0);
      expect(s.snapshot.rateLimitBackoffCount, 1);
      expect(s.snapshot.lastLaunchAt, isNotNull);
      s.close();
      await sub.cancel();
    },
  );
}
