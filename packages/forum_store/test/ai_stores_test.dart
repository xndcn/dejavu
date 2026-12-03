import 'package:ai_core/ai_core.dart';
import 'package:drift/native.dart';
import 'package:forum_store/forum_store.dart';
import 'package:test/test.dart';

void main() {
  late DejavuDatabase db;

  setUp(() {
    db = DejavuDatabase(NativeDatabase.memory());
  });

  tearDown(() async {
    await db.close();
  });

  test(
    'DriftSummaryStore persists, watches, and round-trips sequence maps',
    () async {
      final store = DriftSummaryStore(db);
      final now = DateTime.utc(2026, 11, 26, 12, 0);

      expect(await store.load('4d4y', '100'), isNull);
      final summary = StoredSummary(
        siteId: '4d4y',
        threadId: '100',
        coveredUntilSortKey: 500,
        coveredPostCount: 12,
        summaryMd: '## 概要\n测试摘要',
        postIdsBySequence: const <int, String>{1: '401', 2: '402'},
        suggestedFollowups: const <String>[
          '成色细节如何？',
          '有没有暗病或维修记录？',
          '最终成交价是多少？',
        ],
        mode: SummaryMode.trade,
        model: 'gpt-6.1-terra',
        promptVersion: 2,
        createdAt: now,
      );
      await store.save(summary);

      final loaded = await store.load('4d4y', '100');
      expect(loaded?.summaryMd, '## 概要\n测试摘要');
      expect(loaded?.mode, SummaryMode.trade);
      expect(loaded?.postIdsBySequence[2], '402');
      expect(loaded?.suggestedFollowups, const <String>[
        '成色细节如何？',
        '有没有暗病或维修记录？',
        '最终成交价是多少？',
      ]);

      final watched = await store.watch('4d4y', '100').first;
      expect(watched?.coveredPostCount, 12);

      // Delete removes only the matching thread summary and notifies watchers.
      await store.save(
        StoredSummary(
          siteId: '4d4y',
          threadId: '101',
          coveredUntilSortKey: 100,
          coveredPostCount: 2,
          summaryMd: '另一帖摘要',
          postIdsBySequence: const <int, String>{1: '501'},
          mode: SummaryMode.standard,
          model: '外部归档 · DeepSeek',
          promptVersion: 2,
          createdAt: now,
        ),
      );
      await store.delete('4d4y', '100');
      expect(await store.load('4d4y', '100'), isNull);
      expect(await store.watch('4d4y', '100').first, isNull);
      expect((await store.load('4d4y', '101'))?.model, '外部归档 · DeepSeek');
    },
  );

  test(
    'DriftHotRadarStore & DriftDailyDigestStore persist and stream recent records',
    () async {
      final radarStore = DriftHotRadarStore(db);
      final digestStore = DriftDailyDigestStore(db);
      final now = DateTime.utc(2026, 11, 26, 14, 0);

      await radarStore.save(
        StoredHotRadar(
          siteId: '4d4y',
          boardScope: 'all',
          generatedAt: now,
          model: 'gpt-6.1-terra',
          items: const <HotRadarItem>[
            HotRadarItem(
              threadId: '300',
              boardId: '2',
              title: '掌机实测',
              authorName: 'alice',
              replyCount: 55,
              viewCount: 900,
              score: 42.5,
              repliesPerHour: 18.2,
              cluster: '数码硬件',
              editorialPitch: '社区高热度对比评测',
            ),
          ],
        ),
      );
      final latestRadar = await radarStore.loadLatest('4d4y', 'all');
      expect(latestRadar?.items.single.cluster, '数码硬件');
      expect(
        (await radarStore.watchLatest('4d4y', 'all').first)?.isLlmEnriched,
        isTrue,
      );

      await digestStore.save(
        StoredDailyDigest(
          siteId: '4d4y',
          dateKey: '2026-11-26',
          boardScope: 'all',
          digestMd: '## 今日头条\n- 测试',
          highlights: const <DigestHighlight>[
            DigestHighlight(
              index: 1,
              threadId: '300',
              boardId: '2',
              title: '掌机实测',
              headline: '掌机续航实测引热议',
              takeaway: '普遍认可续航升级',
              replyCount: 55,
            ),
          ],
          coveredThreadCount: 80,
          model: 'gpt-6.1-terra',
          createdAt: now,
        ),
      );
      expect(await digestStore.listDateKeys('4d4y', 'all'), <String>[
        '2026-11-26',
      ]);
      final loadedDigest = await digestStore.load('4d4y', '2026-11-26', 'all');
      expect(loadedDigest?.highlights.single.headline, '掌机续航实测引热议');
      expect((await digestStore.watchRecent('4d4y', 'all').first).length, 1);
    },
  );

  test(
    'DriftUsageLedger computes range totals, feature breakdown, calibration, and RFC 4180 CSV',
    () async {
      final ledger = DriftUsageLedger(db);
      final t1 = DateTime.utc(2026, 11, 26, 10, 0);
      final t2 = DateTime.utc(2026, 11, 26, 11, 0);

      expect(await ledger.calibrationFactor('openai', 'gpt-6.1-terra'), 1.0);

      await ledger.record(
        UsageRecord(
          timestamp: t1,
          siteId: '4d4y',
          provider: 'openai',
          model: 'gpt-6.1-terra',
          feature: AiFeature.threadSummary,
          estimatedPromptTokens: 100,
          promptTokens: 120,
          completionTokens: 40,
          cachedTokens: 20,
          estimatedCost: 0.0012,
        ),
      );
      await ledger.record(
        UsageRecord(
          timestamp: t2,
          siteId: '4d4y',
          provider: 'openai',
          model: 'gpt-6.1-terra',
          feature: AiFeature.dailyDigest,
          estimatedPromptTokens: 200,
          promptTokens: 280,
          completionTokens: 100,
          estimatedCost: 0.0034,
        ),
      );

      final dayStart = DateTime.utc(2026, 11, 26);
      final dayEnd = DateTime.utc(2026, 11, 27);
      final totals = await ledger.sumRange(dayStart, dayEnd);
      expect(totals.promptTokens, 400);
      expect(totals.completionTokens, 140);
      expect(totals.totalTokens, 540);
      expect(totals.cachedTokens, 20);
      expect(totals.requestCount, 2);

      final byFeature = await ledger.sumByFeature(dayStart, dayEnd);
      expect(byFeature[AiFeature.threadSummary]?.totalTokens, 160);
      expect(byFeature[AiFeature.dailyDigest]?.totalTokens, 380);

      // Calibration = AVG(120/100, 280/200) = AVG(1.2, 1.4) = 1.3
      expect(
        await ledger.calibrationFactor('openai', 'gpt-6.1-terra'),
        closeTo(1.3, 0.0001),
      );

      final exported = await ledger.exportRecords(
        fromInclusive: dayStart,
        toExclusive: dayEnd,
      );
      expect(exported.length, 2);
      final csv = encodeUsageCsv(<UsageRecord>[
        ...exported,
        UsageRecord(
          timestamp: t2,
          provider: 'custom,"p"',
          model: 'm1',
          feature: AiFeature.hotRadar,
          estimatedPromptTokens: 10,
          promptTokens: 10,
          completionTokens: 5,
        ),
      ]);
      expect(csv, contains('timestamp_utc,site_id,provider,model,feature'));
      expect(csv, contains('"custom,""p"""'));
    },
  );
}
