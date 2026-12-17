import 'dart:io';
import 'package:ai_core/ai_core.dart';
import 'package:drift/native.dart';
import 'package:forum_store/forum_store.dart';
import 'package:test/test.dart';

StoredThreadGist gist(int count, int at) => StoredThreadGist(
  siteId: 's',
  threadId: '1',
  gist: '$count/$at',
  source: ThreadGistSource.dedicated,
  coveredReplyCount: count,
  createdAt: DateTime.fromMillisecondsSinceEpoch(at),
  updatedAt: DateTime.fromMillisecondsSinceEpoch(at),
);

void main() {
  test(
    'v22 migration and repeated upgrade protect gists from eviction',
    () async {
      final dir = await Directory.systemTemp.createTemp('dejavu-gists');
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/db');
      var db = DejavuDatabase(NativeDatabase(file));
      await db.customStatement('DROP TABLE ai_thread_gist');
      for (var attempt = 0; attempt < 2; attempt++) {
        await db.customStatement('PRAGMA user_version=22');
        await db.close();
        db = DejavuDatabase(NativeDatabase(file));
        expect(
          (await db
              .customSelect(
                "SELECT name FROM sqlite_master WHERE name='ai_thread_gist_updated_idx'",
              )
              .get()),
          hasLength(1),
        );
        expect(db.schemaVersion, 32);
        if (attempt == 0) await DriftThreadGistStore(db).save(gist(5, 10));
      }
      expect(kProtectedTables, contains('ai_thread_gist'));
      await CacheEvictor(db).clearPostCache();
      await HistoryPruner(db).prune(DateTime.now());
      expect((await DriftThreadGistStore(db).load('s', '1'))?.gist, '5/10');
      await db.close();
    },
  );
  test(
    'watch by site and ids, guard both time and coverage, explicit overwrite and delete',
    () async {
      final db = DejavuDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final store = DriftThreadGistStore(db);
      expect(await store.watchBatch('s', []).single, isEmpty);
      final event = store
          .watchBatch('s', ['1'])
          .firstWhere((map) => map.isNotEmpty);
      await store.saveAll([gist(50, 100)]);
      expect((await event)['1']?.gist, '50/100');
      await store.saveAll([gist(2, 3), gist(49, 120), gist(60, 99)]);
      expect((await store.load('s', '1'))?.gist, '50/100');
      expect(await store.loadBatch('other', ['1']), isEmpty);
      await store.save(gist(2, 3), forceOverwrite: true);
      expect((await store.load('s', '1'))?.gist, '2/3');
      await store.delete('s', '1');
      expect(await store.load('s', '1'), isNull);
    },
  );
  test(
    'summary and structured daily write through, historical backfill is idempotent',
    () async {
      final db = DejavuDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final store = DriftThreadGistStore(db);
      // A concurrent board sync already knows about 15 subsequent replies.
      await db.customStatement(
        "INSERT INTO thread_meta (site_id, thread_id, board_id, title, author_name, author_id, created_date_ms, reply_count, last_post_at_ms, last_poster_name, fetched_at_ms) VALUES ('s','1','2','标题','作者','9',0,35,1,'作者',2)",
      );
      await DriftSummaryStore(db).save(
        StoredSummary(
          siteId: 's',
          threadId: '1',
          coveredUntilSortKey: 123,
          coveredPostCount: 21,
          summaryMd: '## 概要\n**解决办法**',
          postIdsBySequence: {},
          mode: SummaryMode.standard,
          model: 'fake',
          promptVersion: 1,
          createdAt: DateTime.utc(2026),
        ),
      );
      final first = await store.load('s', '1');
      expect(first?.coveredReplyCount, 20);
      expect(first?.isStaleFor(35), isTrue);
      expect(first?.gist, '解决办法');
      expect(first?.source, ThreadGistSource.summary);
      const daily = LivingArtifact(
        siteId: 's',
        id: 'daily:d',
        kind: LivingArtifactKind.daily,
        title: '日报',
        createdAtMs: 1,
        updatedAtMs: 30,
        payload: LivingArtifactPayload(
          catchup: DailyCatchupPayload(
            editions: [
              CatchupEdition(
                id: 'a',
                kind: 'cards',
                fromMs: 1,
                toMs: 29,
                createdAtMs: 30,
                cards: [
                  CatchupCard(
                    id: 'c',
                    threadId: '2',
                    boardId: '2',
                    title: '标题',
                    fromFloor: 1,
                    toFloor: 22,
                    windowReplies: 21,
                    gist: '已有进展。',
                  ),
                  CatchupCard(
                    id: 'd',
                    threadId: '1',
                    boardId: '2',
                    title: '标题',
                    fromFloor: 1,
                    toFloor: 52,
                    windowReplies: 51,
                    gist: '旧报道。',
                  ),
                ],
              ),
            ],
          ),
        ),
      );
      await DriftLivingArtifactStore(db).save(daily);
      expect((await store.load('s', '2'))?.source, ThreadGistSource.dailyBrief);
      expect((await store.load('s', '1'))?.gist, '解决办法');
      await db.delete(db.aiThreadGistTable).go();
      for (var i = 0; i < 2; i++) {
        await store.backfillFromExistingSummariesAndBriefs('s');
      }
      expect((await store.load('s', '1'))?.gist, '解决办法');
      expect((await store.load('s', '2'))?.coveredReplyCount, 21);
    },
  );
}
