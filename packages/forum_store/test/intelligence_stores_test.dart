import 'dart:io';
import 'package:ai_core/ai_core.dart';
import 'package:drift/native.dart';
import 'package:forum_store/forum_store.dart';
import 'package:test/test.dart';

void main() {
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
