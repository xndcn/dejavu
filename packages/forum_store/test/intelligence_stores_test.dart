import 'dart:io';
import 'package:ai_core/ai_core.dart';
import 'package:forum_core/forum_core.dart';
import 'package:drift/native.dart';
import 'package:forum_store/forum_store.dart';
import 'package:test/test.dart';

void main() {
  test(
    'v6 topics migrate to 4D4Y and identical IDs on another site stay independent',
    () async {
      final dir = await Directory.systemTemp.createTemp('dejavu_watch_sites');
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/archive.sqlite');
      final old = DejavuDatabase(NativeDatabase(file));
      await old.customStatement('DROP TABLE ai_watchlist_topic');
      await old.customStatement(
        'CREATE TABLE ai_watchlist_topic (id TEXT PRIMARY KEY,title TEXT,keywords_json TEXT,board_scope TEXT,enabled INTEGER,sort_order INTEGER,created_at_ms INTEGER)',
      );
      await old.customStatement(
        "INSERT INTO ai_watchlist_topic VALUES ('topic','旧关注','[]','6',1,0,0)",
      );
      await old.customStatement('PRAGMA user_version=6');
      await old.close();
      final db = DejavuDatabase(NativeDatabase(file));
      addTearDown(db.close);
      final original = DriftWatchlistStore(db, siteId: '4d4y');
      final other = DriftWatchlistStore(db, siteId: 'another');
      expect((await original.watch().first).single.scope.ids, {'6'});
      expect(await other.watch().first, isEmpty);
      await other.save(
        WatchlistTopic(
          id: 'topic',
          title: '园艺',
          keywords: ['花'],
          scope: BoardScope.only(['6', '63']),
          createdAt: DateTime.utc(2026),
        ),
      );
      expect((await original.watch().first).single.title, '旧关注');
      final saved = (await other.watch().first).single;
      expect(saved.title, '园艺');
      expect(saved.scope.ids, {'6', '63'});
      await other.remove('topic');
      expect((await original.watch().first).single.title, '旧关注');
    },
  );
  test(
    'user assets survive database reopen and whole-thread cache eviction',
    () async {
      final dir = await Directory.systemTemp.createTemp('dejavu_editions');
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/edition.sqlite');
      var db = DejavuDatabase(NativeDatabase(file));
      final now = DateTime.utc(2026, 11, 27);
      final edition = IntelligenceEdition(
        siteId: 'S',
        dateKey: '2026-11-26',
        markdown: '[T1]',
        model: 'm',
        promptHash: 'h',
        createdAt: now,
        read: [const EditionSource('1', '2', 'read')],
        sources: [const EditionSource('2', '6', 'match', cached: true)],
        alerts: [
          const EditionSource(
            '1',
            '2',
            'read',
            deltaReplies: 6,
            lastReadPostId: '3',
          ),
        ],
        stats: {'count': 1},
        cards: [
          const TopicClusterCard('主题', '正文', [1]),
        ],
      );
      await DriftDailyRecapStore(db).save(edition);
      await DriftTopicBroadsheetStore(db).save(edition);
      await DriftWatchlistBriefingStore(db).save(edition);
      await DriftPromptOverrideStore(db).save(
        const PromptOverride(
          AiPromptKey.threadQa,
          'editor',
          fullOverride: true,
          fullSystemPrompt: 'custom',
        ),
      );
      await DriftWatchlistStore(db).save(
        WatchlistTopic(
          id: 't',
          title: 'topic',
          keywords: ['nas'],
          createdAt: now,
        ),
      );
      final s = StoredThreadQaSession(
        siteId: 'S',
        threadId: 'T',
        turns: [
          ThreadQaTurn(
            question: 'Q',
            answer: 'A',
            id: 'i',
            createdAt: now,
            model: 'm',
            focusedFloor: 2,
            usage: const LlmUsage(promptTokens: 2, completionTokens: 1),
          ),
        ],
        postIdsBySequence: {1: 'pid'},
        suggestedFollowups: ['F [3]'],
        coveredUntilSortKey: 123,
        model: 'm',
        promptHash: 'h',
        updatedAt: now,
      );
      await DriftThreadQaStore(db).save(s, previousUpdate: null);
      await db.customStatement(
        "INSERT INTO daily_read_log VALUES('S','2026-11-26','T',1,2,3,'x')",
      );
      await db.customStatement(
        "INSERT INTO post_cache(site_id,post_id,thread_id,sort_key,author_name,author_id,posted_at_ms,raw_html,content_json,parser_version,content_hash,fetched_at_ms) VALUES('S','p','T',1,'a','a',1,'body','{}',1,'h',1)",
      );
      await db.close();
      db = DejavuDatabase(NativeDatabase(file));
      addTearDown(db.close);
      expect(await CacheEvictor(db, maxBytes: 0).evictIfNeeded(), 1);
      final qa = DriftThreadQaStore(db), restored = await qa.load('S', 'T');
      expect(restored!.turns.single.usage!.totalTokens, 3);
      expect(restored.postIdsBySequence, {1: 'pid'});
      expect(restored.suggestedFollowups, ['F']);
      await expectLater(qa.save(s, previousUpdate: null), throwsStateError);
      final recap = await DriftDailyRecapStore(db).load('S', '2026-11-26');
      expect(recap!.alerts.single.lastReadPostId, '3');
      expect(recap.stats, {'count': 1});
      expect(recap.read.single.title, 'read');
      expect(
        (await DriftTopicBroadsheetStore(
          db,
        ).load('S', '2026-11-26'))!.cards.single.references,
        [1],
      );
      expect(
        (await DriftWatchlistBriefingStore(
          db,
        ).load('S', ''))!.sources.single.cached,
        isTrue,
      );
      final watch = DriftWatchlistStore(db);
      expect((await watch.watch().first).single.keywords, ['nas']);
      await watch.remove('t');
      expect(await watch.watch().first, isEmpty);
      final prompts = DriftPromptOverrideStore(db);
      expect((await prompts.list()).single.fullSystemPrompt, 'custom');
      final registry = PromptRegistry(store: prompts);
      expect((await registry.resolve(AiPromptKey.threadQa)).text, 'custom');
      await prompts.reset(AiPromptKey.threadQa);
      expect(
        (await registry.resolve(AiPromptKey.threadQa)).text,
        contains(followupMarker),
      );
      expect((await db.select(db.dailyReadLogTable).get()).length, 1);
      await qa.clear('S', 'T');
      expect(await qa.load('S', 'T'), isNull);
    },
  );
}
