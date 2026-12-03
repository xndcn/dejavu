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
      expect(db.schemaVersion, 11);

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

  test(
    'v10 to v11 migrates enabled watchlist topics into pinned living dossiers, survives reopen & eviction, and supports loadBoardDelta & searchLocalMemory',
    () async {
      final dir = await Directory.systemTemp.createTemp('dejavu_v11_migrate');
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/v10.sqlite');

      // Seed a v10 database (without ai_living_artifact) containing enabled & disabled watchlist topics.
      final v10 = DejavuDatabase(NativeDatabase(file));
      await v10.customStatement('DROP TABLE ai_living_artifact');
      await v10.customStatement(
        '''INSERT INTO ai_watchlist_topic VALUES ('4d4y','w1','NAS 存储','["NAS","群晖"]','2',1,0,1700000000000)''',
      );
      await v10.customStatement(
        '''INSERT INTO ai_watchlist_topic VALUES ('4d4y','w2','停用主题','["停用"]','all',0,1,1700000001000)''',
      );
      await v10.customStatement('PRAGMA user_version=10');
      await v10.close();

      // Upgrade to v11.
      var db = DejavuDatabase(NativeDatabase(file));
      expect(db.schemaVersion, 11);
      final artifactStore = DriftLivingArtifactStore(db);
      final migrated = await artifactStore.listPinnedDossiers('4d4y');
      expect(migrated, hasLength(1));
      expect(migrated.single.id, 'dossier:wl_w1');
      expect(migrated.single.title, 'NAS 存储');
      expect(migrated.single.pinned, isTrue);
      expect(migrated.single.boardScope.ids, const {'2'});
      expect(migrated.single.brief, contains('NAS'));
      expect(migrated.single.brief, contains('群晖'));

      // Persist a LivingArtifact with multiple timeline entries (independent steps) + QA turns.
      final daily = LivingArtifact(
        siteId: '4d4y',
        id: LivingArtifact.dailyId('2026-12-03'),
        kind: LivingArtifactKind.daily,
        dateKey: '2026-12-03',
        title: '今日活版时间轴',
        watermarkMs: 1796280000000,
        payload: const LivingArtifactPayload(
          timelineEntries: <TimelineDeltaEntry>[
            TimelineDeltaEntry(
              id: 'delta_2',
              windowLabel: '14:00 → 21:05 · 晚间增量',
              createdAtMs: 1796280000000,
              watermarkFromMs: 1796254800000,
              watermarkToMs: 1796280000000,
              markdown: '## 晚间新增\nMac Mini 行情反转 [T1]',
              items: <TimelineDeltaItem>[
                TimelineDeltaItem(
                  headline: 'Mac Mini 行情反转',
                  body: '价格跌破 3500',
                  tag: '行情异动',
                  citationKeys: <String>['T1'],
                  promoteTopicHint: 'Mac Mini M4 二手行情追踪',
                ),
              ],
              steps: <AiStepEntry>[
                AiStepEntry(
                  id: 's1',
                  phase: AiRunPhase.tooling,
                  title: '拉取版块增量',
                  status: AiStepStatus.done,
                  toolName: 'get_board_delta',
                  durationMs: 420,
                ),
              ],
              elapsedMs: 1850,
              auditSummary: '已查阅 1 组增量 · 1.9s',
              model: 'gpt-test',
            ),
            TimelineDeltaEntry(
              id: 'delta_1',
              windowLabel: '08:00 → 14:00 · 午间增量',
              createdAtMs: 1796254800000,
              watermarkFromMs: 1796233200000,
              watermarkToMs: 1796254800000,
              markdown: '## 午间新增\n讨论 NAS 硬盘静音 [T2]',
              steps: <AiStepEntry>[
                AiStepEntry(
                  id: 's0',
                  phase: AiRunPhase.tooling,
                  title: '检索本地记忆',
                  status: AiStepStatus.done,
                  toolName: 'search_local_memory',
                  durationMs: 90,
                ),
              ],
              elapsedMs: 900,
              auditSummary: '已完成生成 · 0.9s',
              model: 'gpt-test',
            ),
          ],
          sources: <ArtifactSourceEntry>[
            ArtifactSourceEntry(
              key: 'T1',
              origin: ArtifactSourceOrigin.agentDiscovered,
              title: 'Mac Mini M4 降价讨论',
              threadId: '1001',
              boardId: '6',
            ),
          ],
          suggestedFollowups: <String>['Mac Mini 最低成交价是多少？'],
        ),
        qaTurns: const <ArtifactQaTurn>[
          ArtifactQaTurn(
            id: 'q1',
            question: '硬盘静音推荐哪款？',
            answerMd: '西数红盘 Plus [T2]',
            elapsedMs: 650,
            model: 'gpt-test',
          ),
        ],
        createdAtMs: 1796254800000,
        updatedAtMs: 1796280000000,
      );
      await artifactStore.save(daily);

      // Add post_cache + run full eviction + reopen DB to verify zero loss.
      await db.customStatement(
        "INSERT INTO post_cache(site_id,post_id,thread_id,sort_key,author_name,author_id,posted_at_ms,raw_html,content_json,parser_version,content_hash,fetched_at_ms) VALUES('4d4y','p99','1001',1,'a','1',1,'body','{}',1,'h',1)",
      );
      await db.close();

      db = DejavuDatabase(NativeDatabase(file));
      addTearDown(db.close);
      expect(await CacheEvictor(db, maxBytes: 0).evictIfNeeded(), 1);
      await HistoryPruner(db).prune(DateTime.utc(2027, 1, 1));

      final reloadedStore = DriftLivingArtifactStore(db);
      final restoredDaily = await reloadedStore.loadDaily('4d4y', '2026-12-03');
      expect(restoredDaily, isNotNull);
      expect(restoredDaily!.payload.timelineEntries, hasLength(2));
      expect(
        restoredDaily.payload.timelineEntries[0].steps.single.toolName,
        'get_board_delta',
      );
      expect(
        restoredDaily.payload.timelineEntries[1].steps.single.toolName,
        'search_local_memory',
      );
      expect(restoredDaily.qaTurns.single.question, '硬盘静音推荐哪款？');
      expect(
        (await reloadedStore
                .watchByKind('4d4y', LivingArtifactKind.dossier)
                .first)
            .single
            .id,
        'dossier:wl_w1',
      );
      await reloadedStore.save(
        migrated.single.copyWith(
          unreadDeltaCount: 3,
          updatedAtMs: 1796280000000,
        ),
      );
      expect(
        (await reloadedStore.load('4d4y', 'dossier:wl_w1'))!.unreadDeltaCount,
        3,
      );
      await reloadedStore.clearUnreadDelta('4d4y', 'dossier:wl_w1');
      expect(
        (await reloadedStore.load('4d4y', 'dossier:wl_w1'))!.unreadDeltaCount,
        0,
      );

      // Verify ForumRepository.loadBoardDelta & searchLocalMemory.
      final now = DateTime.utc(2026, 12, 3, 12, 0);
      final repo = ForumRepository(
        adapter: _StubSearchAdapter(),
        db: db,
        scheduler: RequestScheduler(
          minSpacing: Duration.zero,
          maxSpacing: Duration.zero,
        ),
        clock: () => now,
      );
      await db.customStatement(
        "INSERT INTO thread_meta(site_id,thread_id,board_id,title,author_name,author_id,created_date_ms,reply_count,view_count,last_post_at_ms,last_poster_name,fetched_at_ms) VALUES('4d4y','t_new','2','Mac Mini M4 深度评测','alice','1',?,?,?,?,'bob',?)",
        [
          now.subtract(const Duration(hours: 2)).millisecondsSinceEpoch,
          30,
          500,
          now.subtract(const Duration(minutes: 10)).millisecondsSinceEpoch,
          now.millisecondsSinceEpoch,
        ],
      );
      await db.customStatement(
        "INSERT INTO thread_stat_snapshot VALUES('4d4y','t_new',?,10,200)",
        [now.subtract(const Duration(hours: 1)).millisecondsSinceEpoch],
      );
      await db.customStatement(
        "INSERT INTO thread_stat_snapshot VALUES('4d4y','t_new',?,30,500)",
        [now.millisecondsSinceEpoch],
      );
      await db.customStatement(
        "INSERT INTO read_state(site_id,thread_id,last_read_post_id,last_opened_at_ms,last_read_reply_count) VALUES('4d4y','t_new','p10',?,12)",
        [now.subtract(const Duration(hours: 1)).millisecondsSinceEpoch],
      );

      final delta = await repo.loadBoardDelta(
        boardIds: const <String>['2'],
        since: now.subtract(const Duration(hours: 4)),
      );
      expect(delta.newThreads.map((t) => t.id), contains('t_new'));
      expect(delta.surgingThreads.first.measured, isTrue);
      expect(delta.surgingThreads.first.repliesPerHour, closeTo(20.0, 0.5));
      expect(delta.updatedReadThreads.single.deltaReplies, 18);

      // Seed summary & daily read log and verify searchLocalMemory across all scopes.
      await DriftSummaryStore(db).save(
        StoredSummary(
          siteId: '4d4y',
          threadId: 't_new',
          coveredUntilSortKey: 10,
          coveredPostCount: 5,
          summaryMd: 'Mac Mini M4 功耗极低适合做静音主机',
          postIdsBySequence: const <int, String>{1: 'p1'},
          mode: SummaryMode.standard,
          model: 'gpt',
          promptVersion: 2,
          createdAt: now,
        ),
      );
      await db.customStatement(
        "INSERT INTO daily_read_log VALUES('4d4y','2026-12-03','t_new',?,?,12,'p10')",
        [
          now.subtract(const Duration(hours: 1)).millisecondsSinceEpoch,
          now.millisecondsSinceEpoch,
        ],
      );

      final allHits = await repo.searchLocalMemory(query: 'Mac Mini');
      expect(allHits.map((h) => h.sourceType).toSet(), {
        'summary',
        'artifact',
        'footprint',
      });

      final remoteRes = await repo.searchRemoteThreads(
        const ForumSearchQuery(keyword: 'Mac Mini'),
      );
      expect(remoteRes.remoteUsed, isTrue);
      expect(remoteRes.page.items.map((t) => t.id), contains('remote_1'));
      expect(remoteRes.page.items.map((t) => t.id), contains('t_new'));

      await reloadedStore.delete('4d4y', 'dossier:wl_w1');
      expect(await reloadedStore.load('4d4y', 'dossier:wl_w1'), isNull);
    },
  );
}

final class _StubSearchAdapter implements SearchForumAdapter {
  @override
  String get siteId => '4d4y';
  @override
  String get displayName => '4D4Y';
  @override
  Set<ForumCapability> get capabilities => const {ForumCapability.search};
  @override
  Stream<SessionState> get sessionChanges => const Stream.empty();
  @override
  Future<Session> login(LoginRequest request) => throw UnimplementedError();
  @override
  Future<Session?> restoreSession() async => null;
  @override
  Future<void> logout() async {}
  @override
  Future<List<Board>> fetchBoards() async => const [];
  @override
  Future<ThreadListPage> fetchThreadList(
    String boardId, {
    int page = 1,
    ThreadListMode mode = ThreadListMode.latest,
    ThreadListTimeQuery? timeQuery,
    ForumCancellation? cancellation,
    TransferProgressCallback? onProgress,
  }) => throw UnimplementedError();
  @override
  Future<ThreadPage> fetchThreadPage(
    String threadId,
    PageLocator at, {
    ForumCancellation? cancellation,
  }) => throw UnimplementedError();
  @override
  Future<ForumSearchPage> searchThreads(
    ForumSearchQuery query, {
    ForumCancellation? cancellation,
  }) async {
    return ForumSearchPage(
      items: <ThreadSummary>[
        ThreadSummary(
          id: 'remote_1',
          boardId: '2',
          title: '远端命中 ${query.keyword}',
          authorName: 'remote_user',
          authorId: '99',
          createdDate: DateTime.utc(2026, 12, 1),
          replyCount: 15,
          viewCount: 120,
          lastPostAt: DateTime.utc(2026, 12, 3),
          lastPosterName: 'remote_user',
        ),
      ],
      totalCount: 1,
    );
  }

  @override
  Uri threadWebUri(String threadId, {String? postId}) =>
      Uri.parse('https://www.4d4y.com/forum/viewthread.php?tid=$threadId');
  @override
  Uri? avatarUri(String userId) => null;
  @override
  Future<void> close() async {}
}
