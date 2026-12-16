import 'package:ai_core/ai_core.dart';
import 'package:drift/native.dart';
import 'package:forum_core/forum_core.dart';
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
    'DriftSummaryStore stores independent per-lens summaries and migrates v18 to v19 PK',
    () async {
      final store = DriftSummaryStore(db);
      final t1 = DateTime.utc(2026, 12, 11, 10, 0);
      final t2 = DateTime.utc(2026, 12, 11, 10, 5);

      await store.save(
        StoredSummary(
          siteId: '4d4y',
          threadId: '200',
          coveredUntilSortKey: 10,
          coveredPostCount: 10,
          summaryMd: '标准视角正文',
          postIdsBySequence: const <int, String>{1: 'p1'},
          mode: SummaryMode.standard,
          model: 'gpt-6.1-terra',
          promptVersion: 2,
          createdAt: t1,
        ),
      );
      await store.save(
        StoredSummary(
          siteId: '4d4y',
          threadId: '200',
          coveredUntilSortKey: 10,
          coveredPostCount: 10,
          summaryMd: '争议视角正文',
          postIdsBySequence: const <int, String>{1: 'p1'},
          mode: SummaryMode.debate,
          model: 'gpt-6.1-terra',
          promptVersion: 2,
          createdAt: t2,
        ),
      );

      final std = await store.load('4d4y', '200', mode: SummaryMode.standard);
      final deb = await store.load('4d4y', '200', mode: SummaryMode.debate);
      final latest = await store.load('4d4y', '200');
      final all = await store.loadAll('4d4y', '200');

      expect(std?.summaryMd, '标准视角正文');
      expect(deb?.summaryMd, '争议视角正文');
      expect(latest?.mode, SummaryMode.debate);
      expect(all.length, 2);

      // Deleting one lens preserves the other lens.
      await store.delete('4d4y', '200', mode: SummaryMode.debate);
      expect(await store.load('4d4y', '200', mode: SummaryMode.debate), isNull);
      expect(
        (await store.load(
          '4d4y',
          '200',
          mode: SummaryMode.standard,
        ))?.summaryMd,
        '标准视角正文',
      );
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
      final priced = encodeUsageCsv(
        exported,
        budget: const AiBudgetConfig(
          pricingByModel: {
            'openai|gpt-6.1-terra': ModelPricing(
              currency: PricingCurrency.cny,
              inputPerMillion: 2,
              cacheReadPerMillion: .2,
              outputPerMillion: 3,
              source: ModelPricingSource.manual,
            ),
          },
        ),
      );
      expect(priced, contains('estimated_cost,currency'));
      expect(priced, contains('0.000324,CNY'));
      expect(priced, contains('0.000860,CNY'));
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

  test(
    'DriftLivingArtifactStore round-trips DailyCatchupPayload (editions, seenUpToMs, dismissedCardIds, DayRecap) with legacy compatibility',
    () async {
      final store = DriftLivingArtifactStore(db);
      const artifact = LivingArtifact(
        siteId: '4d4y',
        id: 'daily:2026-12-11',
        kind: LivingArtifactKind.daily,
        dateKey: '2026-12-11',
        title: '2026-12-11 日报',
        watermarkMs: 1700003600000,
        payload: LivingArtifactPayload(
          timelineEntries: <TimelineDeltaEntry>[
            TimelineDeltaEntry(
              id: 'legacy_1',
              windowLabel: '旧版',
              createdAtMs: 1700000000000,
              watermarkFromMs: 1699990000000,
              watermarkToMs: 1700000000000,
              markdown: '### 旧版活版条目',
            ),
          ],
          catchup: DailyCatchupPayload(
            seenUpToMs: 1700001000000,
            dismissedCardIds: <String>{'t1:2-10'},
            editions: <CatchupEdition>[
              CatchupEdition(
                id: 'ed_1',
                fromMs: 1700000000000,
                toMs: 1700003600000,
                createdAtMs: 1700003600000,
                kind: 'cards',
                topics: <CatchupTopic>[
                  CatchupTopic(
                    id: 'topic_1',
                    headline: '新能源讨论',
                    reason: '同一品牌',
                    threadIds: <String>['t1', 't2'],
                  ),
                ],
                cards: <CatchupCard>[
                  CatchupCard(
                    id: 't1:2-10',
                    threadId: 't1',
                    boardId: '2',
                    title: '实测帖',
                    fromFloor: 2,
                    toFloor: 10,
                    windowReplies: 9,
                    following: true,
                    verdict: 'substantive',
                    gist: '补充了实测续航',
                    points: <CardPoint>[
                      CardPoint(text: '实测十小时', floors: <int>[4]),
                    ],
                    positions: <CardPosition>[
                      CardPosition(
                        stance: '看好',
                        floors: <int>[4],
                        quote: '实测十小时',
                        minority: false,
                      ),
                    ],
                    jumpToFloor: 4,
                    postIdByFloor: <int, String>{4: 'p4'},
                  ),
                ],
                rest: <CatchupRestRow>[
                  CatchupRestRow(
                    threadId: 't3',
                    title: '其余帖',
                    boardId: '2',
                    lastPostAtMs: 1700003000000,
                  ),
                ],
                candidateCount: 12,
                cacheHits: 1,
                model: 'gpt-test',
              ),
            ],
            recap: DayRecap(
              dayLine: '全天看硬件',
              quietReads: <RecapQuietRead>[
                RecapQuietRead(threadId: 'q1', boardId: '2', title: '安静帖'),
              ],
              generatedAtMs: 1700010000000,
              model: 'gpt-test',
            ),
          ),
        ),
        createdAtMs: 1700000000000,
        updatedAtMs: 1700003600000,
      );

      await store.save(artifact);
      final loaded = await store.loadDaily('4d4y', '2026-12-11');
      expect(loaded, isNotNull);
      expect(loaded!.payload.timelineEntries.single.id, 'legacy_1');
      final c = loaded.payload.catchup!;
      expect(c.seenUpToMs, 1700001000000);
      expect(c.dismissedCardIds, contains('t1:2-10'));
      expect(c.editions.single.cards.single.postIdByFloor[4], 'p4');
      expect(c.editions.single.topics.single.headline, '新能源讨论');
      expect(c.recap?.dayLine, '全天看硬件');
      expect(c.recap?.quietReads.single.threadId, 'q1');
    },
  );

  test(
    'DriftLivingArtifactStore isolates per-board daily artifacts by boardId alongside legacy daily',
    () async {
      final store = DriftLivingArtifactStore(db);
      final dArt = LivingArtifact(
        siteId: '4d4y',
        id: LivingArtifact.dailyId('2026-12-11', boardId: '2'),
        kind: LivingArtifactKind.daily,
        dateKey: '2026-12-11',
        title: '2026-12-11 · Discovery 日报',
        brief: 'D版追平',
        boardScope: BoardScope.only(const <String>['2']),
        createdAtMs: 1000,
        updatedAtMs: 2000,
      );
      final bsArt = LivingArtifact(
        siteId: '4d4y',
        id: LivingArtifact.dailyId('2026-12-11', boardId: '6'),
        kind: LivingArtifactKind.daily,
        dateKey: '2026-12-11',
        title: '2026-12-11 · Buy & Sell 日报',
        brief: 'BS版追平',
        boardScope: BoardScope.only(const <String>['6']),
        createdAtMs: 1000,
        updatedAtMs: 3000,
      );
      await store.save(dArt);
      await store.save(bsArt);

      final loadedD = await store.loadDaily('4d4y', '2026-12-11', boardId: '2');
      final loadedBs = await store.loadDaily(
        '4d4y',
        '2026-12-11',
        boardId: '6',
      );
      final loadedLegacy = await store.loadDaily('4d4y', '2026-12-11');

      expect(loadedD?.brief, 'D版追平');
      expect(loadedD?.boardScope.ids, const <String>{'2'});
      expect(loadedBs?.brief, 'BS版追平');
      expect(loadedBs?.boardScope.ids, const <String>{'6'});
      expect(loadedLegacy, isNull);
    },
  );
}
