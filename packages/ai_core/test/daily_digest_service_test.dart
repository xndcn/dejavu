import 'package:ai_core/ai_core.dart';
import 'package:forum_core/forum_core.dart';
import 'package:test/test.dart';

class _MemDigestStore implements DailyDigestStore {
  final Map<String, StoredDailyDigest> byKey = <String, StoredDailyDigest>{};

  @override
  Future<StoredDailyDigest?> load(
    String siteId,
    String dateKey,
    String boardScope,
  ) async => byKey['$siteId:$dateKey:$boardScope'];

  @override
  Future<List<String>> listDateKeys(
    String siteId,
    String boardScope, {
    int limit = 14,
  }) async => byKey.values.map((e) => e.dateKey).toList();

  @override
  Stream<List<StoredDailyDigest>> watchRecent(
    String siteId,
    String boardScope, {
    int limit = 14,
  }) => Stream<List<StoredDailyDigest>>.value(byKey.values.toList());

  @override
  Future<void> save(StoredDailyDigest digest) async {
    byKey['${digest.siteId}:${digest.dateKey}:${digest.boardScope}'] = digest;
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

class _FakeStreamProvider implements LlmProvider {
  String lastInput = '';
  int calls = 0;

  @override
  String get id => 'fake';

  @override
  Future<LlmResponse> chat(
    List<LlmMessage> messages, {
    LlmOptions? opts,
    LlmCancelToken? cancelToken,
  }) => throw UnimplementedError();

  @override
  Stream<LlmChunk> stream(
    List<LlmMessage> messages, {
    LlmOptions? opts,
    LlmCancelToken? cancelToken,
  }) async* {
    lastInput = messages.last.content;
    calls++;
    yield const LlmChunk(
      text:
          '## 今日头条\n'
          '- **[T1] 掌机续航实测引发热议**：社区对比了三款主流掌机，普遍认为 OLED 版待机提升明显。\n'
          '## Discovery 风向\n'
          '- 科技数码与生活体验占主导。\n'
          '## Buy & Sell 行情雷达\n'
          '- **[T2] Mac mini M4 好价**：¥3200 诚意明盘，关注度高。\n',
    );
    yield const LlmChunk(
      usage: LlmUsage(promptTokens: 210, completionTokens: 95),
      finishReason: 'stop',
    );
  }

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
    'generates streaming daily digest, extracts clickable highlights, and caches by dateKey',
    () async {
      final now = DateTime.utc(2026, 11, 26, 10, 0);
      final store = _MemDigestStore();
      final ledger = _MemLedger();
      final provider = _FakeStreamProvider();

      final service = DailyDigestService(
        provider: provider,
        store: store,
        usageLedger: ledger,
        model: 'gpt-6.1-terra',
        clock: () => now,
      );

      final threads = <ThreadSummary>[
        ThreadSummary(
          id: '101',
          boardId: '2',
          title: '三款掌机续航实测对比',
          authorName: 'alice',
          authorId: '1',
          createdDate: now,
          replyCount: 88,
          viewCount: 1500,
          lastPostAt: now,
          lastPosterName: 'bob',
        ),
        ThreadSummary(
          id: '102',
          boardId: '6',
          title: '[出] Mac mini M4 ¥3200',
          authorName: 'carol',
          authorId: '2',
          createdDate: now,
          replyCount: 22,
          viewCount: 600,
          lastPostAt: now,
          lastPosterName: 'dave',
          tradeSignal: const TradeSignal(
            kind: TradeKind.sell,
            priceText: '¥3200',
          ),
        ),
      ];

      final deltas = <String>[];
      final digest = await service.generate(
        siteId: '4d4y',
        dateKey: '2026-11-26',
        threads: threads,
        opSnippetsByThreadId: const <String, String>{'101': '连续实测 6 小时续航表现…'},
        onTextDelta: deltas.add,
      );

      expect(deltas.join(), contains('## 今日头条'));
      expect(digest.dateKey, '2026-11-26');
      expect(digest.coveredThreadCount, 2);
      expect(digest.highlights.length, 2);
      expect(digest.highlights[0].threadId, '101');
      expect(digest.highlights[0].headline, '掌机续航实测引发热议');
      expect(digest.highlights[1].threadId, '102');
      expect(digest.highlights[1].priceText, '¥3200');
      expect(ledger.records.single.feature, AiFeature.dailyDigest);

      // Same dateKey returns cached digest without calling LLM.
      final cached = await service.generate(
        siteId: '4d4y',
        dateKey: '2026-11-26',
        threads: threads,
      );
      expect(cached.digestMd, digest.digestMd);
      expect(provider.calls, 1);
      final mixed = [
        ...threads,
        ThreadSummary(
          id: 'closed',
          boardId: '63',
          title: '已归档相机',
          authorName: 'A',
          authorId: 'a',
          createdDate: now,
          replyCount: 1,
          viewCount: 4,
          lastPostAt: now,
          lastPosterName: 'A',
        ),
      ];
      await service.generate(
        siteId: '4d4y',
        threads: mixed,
        boardScope: '6',
        force: true,
      );
      expect(provider.lastInput, contains('=== Buy & Sell ==='));
      expect(provider.lastInput, isNot(contains('已归档相机')));
      await service.generate(
        siteId: '4d4y',
        threads: mixed,
        boardScope: BoardScope.only(['6', '63']).encode(),
        force: true,
      );
      expect(provider.lastInput, contains('=== Buy & Sell ==='));
      expect(provider.lastInput, contains('=== 已完成交易 ==='));
      expect(provider.lastInput, isNot(contains('=== Discovery ===')));

      expect(await service.loadForDate('4d4y', '2026-11-26'), isNotNull);
      expect(DailyDigestService.formatDateKey(now), isNotEmpty);
    },
  );
}
