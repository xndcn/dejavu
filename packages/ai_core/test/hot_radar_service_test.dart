import 'package:ai_core/ai_core.dart';
import 'package:forum_core/forum_core.dart';
import 'package:test/test.dart';

class _MemRadarStore implements HotRadarStore {
  final latest = <(String, String), StoredHotRadar>{};

  @override
  Future<StoredHotRadar?> loadLatest(String siteId, String boardScope) async =>
      latest[(siteId, boardScope)];

  @override
  Stream<StoredHotRadar?> watchLatest(String siteId, String boardScope) =>
      Stream<StoredHotRadar?>.value(latest[(siteId, boardScope)]);

  @override
  Future<void> save(StoredHotRadar radar) async {
    latest[(radar.siteId, radar.boardScope)] = radar;
  }
}

class _MemLedger implements UsageLedger {
  final List<UsageRecord> records = <UsageRecord>[];

  @override
  Future<void> record(UsageRecord entry) async => records.add(entry);

  @override
  Future<UsageTotals> sumRange(DateTime from, DateTime to) async => UsageTotals(
    promptTokens: records.fold(0, (s, r) => s + r.promptTokens),
    completionTokens: records.fold(0, (s, r) => s + r.completionTokens),
  );

  @override
  Future<Map<AiFeature, UsageTotals>> sumByFeature(
    DateTime from,
    DateTime to,
  ) async => const <AiFeature, UsageTotals>{};

  @override
  Future<double> calibrationFactor(String provider, String model) async => 1.0;

  @override
  Future<List<UsageRecord>> exportRecords({
    DateTime? fromInclusive,
    DateTime? toExclusive,
  }) async => records;
}

class _FakeChatProvider implements LlmProvider {
  _FakeChatProvider(this.reply);

  final String reply;
  int calls = 0;

  @override
  String get id => 'fake';

  @override
  Future<LlmResponse> chat(
    List<LlmMessage> messages, {
    LlmOptions? opts,
    LlmCancelToken? cancelToken,
  }) async {
    calls++;
    return LlmResponse(
      text: reply,
      usage: const LlmUsage(promptTokens: 320, completionTokens: 110),
    );
  }

  @override
  Stream<LlmChunk> stream(
    List<LlmMessage> messages, {
    LlmOptions? opts,
    LlmCancelToken? cancelToken,
  }) => throw UnimplementedError();

  @override
  Future<List<String>> listModels({LlmCancelToken? cancelToken}) async =>
      const <String>[];

  @override
  Future<Duration> testConnection({LlmCancelToken? cancelToken}) async =>
      Duration.zero;

  @override
  void close() {}
}

void main() {
  test(
    'ranks locally with zero tokens and enriches clusters/pitches via LLM',
    () async {
      final now = DateTime.utc(2026, 11, 26, 14, 0);
      final store = _MemRadarStore();
      final ledger = _MemLedger();
      final provider = _FakeChatProvider(
        '```json\n[{"id":"T1","cluster":"数码硬件","pitch":"高增速讨论国产掌机续航实测"}]\n```',
      );

      final service = HotRadarService(
        store: store,
        provider: provider,
        usageLedger: ledger,
        model: 'gpt-6.1-terra',
        clock: () => now,
      );

      final threads = <ThreadSummary>[
        ThreadSummary(
          id: '1',
          boardId: '2',
          title: '置顶版规',
          authorName: 'admin',
          authorId: '1',
          createdDate: now,
          replyCount: 500,
          viewCount: 9999,
          lastPostAt: now,
          lastPosterName: 'admin',
          isSticky: true,
        ),
        ThreadSummary(
          id: '2',
          boardId: '2',
          title: '老帖子慢速回复',
          authorName: 'a',
          authorId: '2',
          createdDate: now.subtract(const Duration(days: 5)),
          replyCount: 10,
          viewCount: 100,
          lastPostAt: now.subtract(const Duration(hours: 20)),
          lastPosterName: 'b',
        ),
        ThreadSummary(
          id: '3',
          boardId: '2',
          title: '新款掌机续航深度横评',
          authorName: 'c',
          authorId: '3',
          createdDate: now.subtract(const Duration(hours: 3)),
          replyCount: 68,
          viewCount: 1200,
          lastPostAt: now.subtract(const Duration(minutes: 5)),
          lastPosterName: 'd',
        ),
        ThreadSummary(
          id: '4',
          boardId: '6',
          title: '[出] 99新 Mac mini M4 ¥3200',
          authorName: 'e',
          authorId: '4',
          createdDate: now.subtract(const Duration(hours: 2)),
          replyCount: 18,
          viewCount: 600,
          lastPostAt: now.subtract(const Duration(minutes: 10)),
          lastPosterName: 'f',
          tradeSignal: const TradeSignal(
            kind: TradeKind.sell,
            priceText: '¥3200',
          ),
        ),
      ];

      final snapshots = <String, List<VelocitySnapshot>>{
        '3': <VelocitySnapshot>[
          VelocitySnapshot(
            timestamp: now.subtract(const Duration(hours: 1)),
            replyCount: 30,
            viewCount: 500,
          ),
          VelocitySnapshot(timestamp: now, replyCount: 68, viewCount: 1200),
        ],
      };

      // Stage 1 local only -> 0 tokens, sticky filtered out, thread 3 wins #1.
      final local = await service.generate(
        siteId: '4d4y',
        boardScope: 'all',
        candidates: threads,
        snapshots: snapshots,
        nativeHotThreadIds: const <String>{'3'},
        useLlm: false,
      );
      expect(local.isLlmEnriched, isFalse);
      expect(local.items.length, 3);
      expect(local.items.first.threadId, '3');
      expect(local.items.first.repliesPerHour, 38.0);
      expect(provider.calls, 0);

      // Stage 2 LLM enrichment -> attaches cluster & editorialPitch, records usage.
      final enriched = await service.generate(
        siteId: '4d4y',
        boardScope: 'all',
        candidates: threads,
        snapshots: snapshots,
        nativeHotThreadIds: const <String>{'3'},
        useLlm: true,
      );
      expect(enriched.isLlmEnriched, isTrue);
      expect(enriched.items.first.cluster, '数码硬件');
      expect(enriched.items.first.editorialPitch, contains('掌机'));
      expect(ledger.records.single.feature, AiFeature.hotRadar);

      // Within 30-min cache TTL -> zero additional LLM calls.
      final cached = await service.generate(
        siteId: '4d4y',
        boardScope: 'all',
        candidates: threads,
        useLlm: true,
      );
      expect(cached.generatedAt, enriched.generatedAt);
      expect(provider.calls, 1);
      final marketOnly = await service.generate(
        siteId: '4d4y',
        boardScope: '6',
        candidates: threads,
        useLlm: false,
      );
      expect(marketOnly.items.map((item) => item.boardId), ['6']);
    },
  );
}
