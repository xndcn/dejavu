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
            auditSummary: '已查阅 1 次翻楼 · 0.6s',
            elapsedMs: 600,
            steps: const <AiStepEntry>[
              AiStepEntry(
                id: 'step_1',
                phase: AiRunPhase.tooling,
                title: '检索本帖楼层',
                status: AiStepStatus.done,
                toolName: 'search_thread_floors',
                detail: '命中 2 条楼层',
                durationMs: 120,
                artifacts: <String>['#2'],
              ),
              AiStepEntry(
                id: 'step_2',
                phase: AiRunPhase.streaming,
                title: '正在撰写回答',
                status: AiStepStatus.done,
                detail: '正文输出完成',
              ),
            ],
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
      expect(restored.turns.single.elapsedMs, 600);
      expect(restored.turns.single.steps, hasLength(2));
      expect(
        restored.turns.single.steps.first.toolName,
        'search_thread_floors',
      );
      expect(restored.turns.single.steps.first.artifacts, const <String>['#2']);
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

  test(
    'v7 to v8 migrates smoothly and persists citations, audit summaries, and local cache search',
    () async {
      final dir = await Directory.systemTemp.createTemp('dejavu_v8_migrate');
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/v7.sqlite');
      final v7 = DejavuDatabase(NativeDatabase(file));
      await v7.customStatement('DROP TABLE ai_summary');
      await v7.customStatement(
        'CREATE TABLE ai_summary (site_id TEXT, thread_id TEXT, covered_until_sort_key INTEGER, covered_post_count INTEGER, summary_md TEXT, post_ids_by_sequence_json TEXT, mode TEXT, model TEXT, prompt_hash TEXT, prompt_version INTEGER, created_at_ms INTEGER, PRIMARY KEY (site_id, thread_id))',
      );
      await v7.customStatement(
        'INSERT INTO ai_summary VALUES (?,?,?,?,?,?,?,?,?,?,?)',
        [
          '4d4y',
          't1',
          10,
          5,
          '旧摘要',
          '{"1":"p1"}',
          'standard',
          'gpt',
          'h',
          2,
          1000,
        ],
      );
      await v7.customStatement('DROP TABLE ai_daily_recap');
      await v7.customStatement(
        'CREATE TABLE ai_daily_recap (site_id TEXT, date_key TEXT, recap_md TEXT, read_highlights_json TEXT, missed_highlights_json TEXT, followup_alerts_json TEXT, stats_json TEXT, model TEXT, prompt_hash TEXT, created_at_ms INTEGER, PRIMARY KEY (site_id, date_key))',
      );
      await v7.customStatement(
        "INSERT INTO ai_daily_recap VALUES ('4d4y','2026-11-26','旧回顾','[]','[]','[]','{}','gpt','h',1000)",
      );
      await v7.customStatement('PRAGMA user_version=7');
      await v7.close();

      final db = DejavuDatabase(NativeDatabase(file));
      addTearDown(db.close);

      final summaryStore = DriftSummaryStore(db);
      final migratedSummary = await summaryStore.load('4d4y', 't1');
      expect(migratedSummary!.summaryMd, '旧摘要');
      expect(migratedSummary.citations, isEmpty);
      expect(migratedSummary.suggestedFollowups, isEmpty);
      expect(migratedSummary.auditSummary, isEmpty);

      const citation = AiCitationSource(
        key: 'W1',
        kind: AiCitationKind.web,
        label: 'dpreview.com',
        title: 'DPReview A7C2',
        excerpt: 'Battery lasts 560 shots.',
        url: 'https://www.dpreview.com/reviews/a7c2',
      );
      await summaryStore.save(
        StoredSummary(
          siteId: '4d4y',
          threadId: 't2',
          coveredUntilSortKey: 20,
          coveredPostCount: 10,
          summaryMd: '新摘要 [W1]',
          postIdsBySequence: const {1: 'p1'},
          citations: [citation],
          auditSummary: '查证 1 处外链 · 1.2s',
          mode: SummaryMode.standard,
          model: 'gpt',
          promptVersion: 2,
          createdAt: DateTime.utc(2026, 11, 27),
        ),
      );
      final savedSummary = await summaryStore.load('4d4y', 't2');
      expect(savedSummary!.citations.single.label, 'dpreview.com');
      expect(savedSummary.auditSummary, contains('1 处外链'));

      final recapStore = DriftDailyRecapStore(db);
      final migratedRecap = await recapStore.load('4d4y', '2026-11-26');
      expect(migratedRecap!.markdown, '旧回顾');
      expect(migratedRecap.webCitations, isEmpty);
      await recapStore.save(
        IntelligenceEdition(
          siteId: '4d4y',
          dateKey: '2026-11-27',
          markdown: '新回顾 [W1]',
          model: 'gpt',
          promptHash: 'h',
          createdAt: DateTime.utc(2026, 11, 27),
          webCitations: [citation],
          auditSummary: '联网查证 1 项 · 2.0s',
        ),
      );
      final savedRecap = await recapStore.load('4d4y', '2026-11-27');
      expect(savedRecap!.webCitations.single.key, 'W1');
      expect(savedRecap.auditSummary, contains('2.0s'));

      // Verify TopicBroadsheet & WatchlistBriefing webCitations + auditSummary round-trip
      final broadsheetStore = DriftTopicBroadsheetStore(db);
      await broadsheetStore.save(savedRecap);
      expect(
        (await broadsheetStore.load(
          '4d4y',
          '2026-11-27',
        ))!.webCitations.single.url,
        'https://www.dpreview.com/reviews/a7c2',
      );
      final watchStore = DriftWatchlistBriefingStore(db);
      await watchStore.save(savedRecap);
      expect(
        (await watchStore.load('4d4y', '2026-11-27'))!.auditSummary,
        contains('2.0s'),
      );
    },
  );

  test(
    'v8 to v9 migrates ai_summary.suggested_followups_json smoothly and normalizes saved followups',
    () async {
      final dir = await Directory.systemTemp.createTemp('dejavu_v9_migrate');
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/v8.sqlite');
      final v8 = DejavuDatabase(NativeDatabase(file));
      await v8.customStatement('DROP TABLE ai_summary');
      await v8.customStatement(
        "CREATE TABLE ai_summary (site_id TEXT, thread_id TEXT, covered_until_sort_key INTEGER, covered_post_count INTEGER, summary_md TEXT, post_ids_by_sequence_json TEXT, citations_json TEXT NOT NULL DEFAULT '[]', audit_summary TEXT NOT NULL DEFAULT '', mode TEXT NOT NULL DEFAULT 'standard', model TEXT, prompt_hash TEXT NOT NULL DEFAULT '', prompt_version INTEGER, created_at_ms INTEGER, PRIMARY KEY (site_id, thread_id))",
      );
      await v8.customStatement(
        'INSERT INTO ai_summary VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?)',
        [
          '4d4y',
          't_v8',
          10,
          5,
          'v8 旧摘要',
          '{"1":"p1"}',
          '[]',
          '已校勘',
          'standard',
          'gpt',
          'h',
          2,
          1000,
        ],
      );
      await v8.customStatement('PRAGMA user_version=8');
      await v8.close();

      final db = DejavuDatabase(NativeDatabase(file));
      addTearDown(db.close);
      expect(db.schemaVersion, 10);

      final store = DriftSummaryStore(db);
      final legacy = await store.load('4d4y', 't_v8');
      expect(legacy, isNotNull);
      expect(legacy!.summaryMd, 'v8 旧摘要');
      expect(legacy.suggestedFollowups, isEmpty);
      expect(legacy.steps, isEmpty);
      expect(legacy.elapsedMs, 0);

      const sampleSteps = <AiStepEntry>[
        AiStepEntry(
          id: 'step_1',
          phase: AiRunPhase.tooling,
          title: '核验外链内容',
          status: AiStepStatus.done,
          toolName: 'fetch_url',
          detail: '已提取正文 820 字',
          durationMs: 310,
          artifacts: <String>['W1'],
        ),
        AiStepEntry(
          id: 'step_2',
          phase: AiRunPhase.streaming,
          title: '正在撰写单帖总结',
          status: AiStepStatus.done,
        ),
      ];

      await store.save(
        StoredSummary(
          siteId: '4d4y',
          threadId: 't_v9',
          coveredUntilSortKey: 12,
          coveredPostCount: 6,
          summaryMd: '## 概要\n带追问摘要 [1]',
          postIdsBySequence: const {1: 'p1'},
          suggestedFollowups: const ['电池续航真实表现？ [2]', '有哪些常见翻车点？', '楼主最终买了哪款？'],
          auditSummary: '已查阅 1 处外链 · 1.4s',
          steps: sampleSteps,
          elapsedMs: 1400,
          mode: SummaryMode.standard,
          model: 'gpt',
          promptVersion: 2,
          createdAt: DateTime.utc(2026, 12, 3),
        ),
      );
      final saved = await store.load('4d4y', 't_v9');
      expect(saved!.suggestedFollowups, const [
        '电池续航真实表现？',
        '有哪些常见翻车点？',
        '楼主最终买了哪款？',
      ]);
      expect(saved.steps, hasLength(2));
      expect(saved.steps.first.toolName, 'fetch_url');
      expect(saved.elapsedMs, 1400);

      final edition = IntelligenceEdition(
        siteId: '4d4y',
        dateKey: '2026-12-03',
        markdown: '## 专题',
        model: 'gpt',
        promptHash: 'h',
        createdAt: DateTime.utc(2026, 12, 3),
        sources: const [EditionSource('1', '2', '测试帖')],
        auditSummary: '已完成生成 · 1.2s',
        steps: sampleSteps,
        elapsedMs: 1200,
      );
      await DriftDailyRecapStore(db).save(edition);
      final recapLoaded = await DriftDailyRecapStore(
        db,
      ).load('4d4y', '2026-12-03');
      expect(recapLoaded!.steps, hasLength(2));
      expect(recapLoaded.elapsedMs, 1200);

      await DriftTopicBroadsheetStore(db).save(edition);
      final broadsheetLoaded = await DriftTopicBroadsheetStore(
        db,
      ).load('4d4y', '2026-12-03');
      expect(broadsheetLoaded!.steps, hasLength(2));
      expect(broadsheetLoaded.elapsedMs, 1200);

      await DriftWatchlistBriefingStore(db).save(edition);
      final watchLoaded = await DriftWatchlistBriefingStore(
        db,
      ).load('4d4y', '2026-12-03');
      expect(watchLoaded!.steps, hasLength(2));
      expect(watchLoaded.elapsedMs, 1200);
    },
  );
}
