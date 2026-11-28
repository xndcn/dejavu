import 'dart:async';
import 'dart:io';

import 'package:ai_core/ai_core.dart';
import 'package:discuz7_adapter/discuz7_adapter.dart';
import 'package:forum_core/forum_core.dart';
import 'package:test/test.dart';

class _InMemorySummaryStore implements SummaryStore {
  StoredSummary? current;

  @override
  Future<StoredSummary?> load(String siteId, String threadId) async => current;

  @override
  Stream<StoredSummary?> watch(String siteId, String threadId) =>
      Stream<StoredSummary?>.value(current);

  @override
  Future<void> save(StoredSummary summary) async {
    current = summary;
  }
}

class _InMemoryUsageLedger implements UsageLedger {
  final List<UsageRecord> records = <UsageRecord>[];
  double factor = 1.0;

  @override
  Future<void> record(UsageRecord entry) async => records.add(entry);

  @override
  Future<UsageTotals> sumRange(DateTime from, DateTime to) async {
    var p = 0;
    var c = 0;
    for (final r in records) {
      if (!r.timestamp.isBefore(from) && r.timestamp.isBefore(to)) {
        p += r.promptTokens;
        c += r.completionTokens;
      }
    }
    return UsageTotals(promptTokens: p, completionTokens: c);
  }

  @override
  Future<Map<AiFeature, UsageTotals>> sumByFeature(
    DateTime from,
    DateTime to,
  ) async => const <AiFeature, UsageTotals>{};

  @override
  Future<double> calibrationFactor(String provider, String model) async =>
      factor;

  @override
  Future<List<UsageRecord>> exportRecords({
    DateTime? fromInclusive,
    DateTime? toExclusive,
  }) async => records;
}

class _StubLlmProvider implements LlmProvider {
  _StubLlmProvider(this.onStream);

  final Stream<LlmChunk> Function(
    List<LlmMessage> messages,
    LlmOptions? opts,
    LlmCancelToken? cancelToken,
  )
  onStream;
  int calls = 0;

  @override
  String get id => 'stub';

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
  }) {
    calls++;
    return onStream(messages, opts, cancelToken);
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

Post _post(int id, String body, {String? replyToId}) {
  return Post(
    id: '$id',
    sortKey: id,
    floor: id,
    authorName: 'user$id',
    authorId: '$id',
    postedAt: DateTime.utc(2026, 11, 26, 10, id % 59),
    content: Content(<Block>[
      if (replyToId != null)
        QuoteBlock(
          <Block>[
            TextBlock(<Inline>[
              const TextRun('被引用的一段较长测试正文内容用来检查三十字符截断行为是否正常工作'),
            ]),
          ],
          authorName: 'user$replyToId',
          postId: replyToId,
        ),
      TextBlock(<Inline>[
        TextRun(body, href: id == 1 ? 'https://example.com' : null),
      ]),
    ]),
    rawHtml: '<p>$body</p>',
    contentHash: 'h$id',
  );
}

void main() {
  test('TokenEstimator & PostCompressor work on real 34-post fixture', () {
    final bytes = File(
      '../discuz7_adapter/test/fixtures/d-thread-3477894.html',
    ).readAsBytesSync();
    final html = decodeGbkResponse(bytes);
    final page = DiscuzThreadPageParser.parse(
      PageGuard.inspect(html).document,
      threadId: '3477894',
    );
    final compressed = PostCompressor.compress(page.posts);
    expect(compressed.units.length, page.posts.length);
    expect(compressed.postIdsBySequence[1], page.posts.first.id);
    expect(compressed.joinUnits(), contains('[1] '));
    expect(compressed.joinUnits(), contains('[图]'));

    const estimator = TokenEstimator(calibrationFactor: 1.1);
    final tokens = estimator.estimateText(compressed.joinUnits());
    expect(tokens, greaterThan(200));
    expect(
      TokenEstimator.availableInputBudget(
        contextWindow: 128000,
        maxOutputTokens: 800,
      ),
      114400,
    );
  });

  test(
    'single-pass streaming, cache hit, incremental update, and trade mode',
    () async {
      final store = _InMemorySummaryStore();
      final ledger = _InMemoryUsageLedger();
      final receivedPrompts = <String>[];
      final provider = _StubLlmProvider((messages, opts, cancelToken) async* {
        receivedPrompts.add(messages.map((m) => m.content).join('\n'));
        yield const LlmChunk(text: '## 概要\n核心总结。\n');
        yield const LlmChunk(text: '## 要点\n- 第一点 [1]\n## 分歧\n无');
        yield const LlmChunk(
          usage: LlmUsage(promptTokens: 80, completionTokens: 25),
          finishReason: 'stop',
        );
      });

      final service = ThreadSummaryService(
        provider: provider,
        summaryStore: store,
        usageLedger: ledger,
        model: 'gpt-6.1-terra',
        budget: const AiBudgetConfig(
          inputPricePerMillion: 2.0,
          outputPricePerMillion: 8.0,
        ),
      );

      final deltas = <String>[];
      final posts = <Post>[_post(1, '首楼内容'), _post(2, '回复内容', replyToId: '1')];
      final r1 = await service.summarize(
        siteId: '4d4y',
        threadId: '100',
        threadTitle: '测试主题',
        posts: posts,
        onTextDelta: deltas.add,
      );
      expect(r1.fromCache, isFalse);
      expect(deltas.join(), contains('## 概要'));
      expect(r1.summary.postIdsBySequence[1], '1');
      expect(r1.summary.postIdsBySequence[2], '2');
      expect(ledger.records.length, 1);
      expect(ledger.records.single.estimatedCost, greaterThan(0));

      // Exact cache hit -> 0 LLM calls.
      final r2 = await service.summarize(
        siteId: '4d4y',
        threadId: '100',
        threadTitle: '测试主题',
        posts: posts,
      );
      expect(r2.fromCache, isTrue);
      expect(provider.calls, 1);

      // New post -> incremental update sends only old summary + new post [3].
      final postsWithNew = <Post>[...posts, _post(3, '最新补充回复')];
      final r3 = await service.summarize(
        siteId: '4d4y',
        threadId: '100',
        threadTitle: '测试主题',
        posts: postsWithNew,
      );
      expect(r3.fromCache, isFalse);
      expect(r3.summary.coveredPostCount, 3);
      expect(r3.summary.postIdsBySequence[3], '3');
      expect(receivedPrompts.last, contains('已有总结'));
      expect(receivedPrompts.last, contains('[3]'));

      // Buy & Sell trade mode switches prompt template cleanly.
      final rTrade = await service.summarize(
        siteId: '4d4y',
        threadId: '100',
        threadTitle: '[出] ThinkPad X1 ¥4800',
        posts: postsWithNew,
        mode: SummaryMode.trade,
      );
      expect(rTrade.summary.mode, SummaryMode.trade);
      expect(receivedPrompts.last, contains('交易概况'));
    },
  );

  test(
    'chunked map-reduce, overflow fallback, budget guard, and truncated final merge',
    () async {
      final store = _InMemorySummaryStore();
      final ledger = _InMemoryUsageLedger();
      final stages = <String>[];

      final provider = _StubLlmProvider((messages, opts, cancelToken) async* {
        yield const LlmChunk(text: '## 概要\n合并摘要\n## 要点\n- 关键点 [1]\n## 分歧\n无');
        yield const LlmChunk(
          usage: LlmUsage(promptTokens: 50, completionTokens: 20),
          finishReason: 'stop',
        );
      });

      // 1) Direct chunked map-reduce when input exceeds contextWindow.
      final chunkedService = ThreadSummaryService(
        provider: provider,
        summaryStore: store,
        usageLedger: ledger,
        model: 'small-local',
        budget: const AiBudgetConfig(
          contextWindow: 1500,
          maxOutputTokens: 200,
          dailyTokenLimit: 10000,
        ),
      );

      final manyPosts = List<Post>.generate(
        10,
        (i) => _post(i + 1, '这是一段足够长的讨论正文内容用于测试分段摘要 ' * 6),
      );

      final res = await chunkedService.summarize(
        siteId: '4d4y',
        threadId: '200',
        threadTitle: '长帖测试',
        posts: manyPosts,
        onStageChange: stages.add,
      );
      expect(res.summary.summaryMd, contains('合并摘要'));
      expect(stages.any((s) => s.contains('正在分析第')), isTrue);

      // 2) Single-pass LlmContextOverflow falls back to chunked + sets suggestSmallerContext.
      var overflowCall = 0;
      final overflowProvider = _StubLlmProvider((
        messages,
        opts,
        cancelToken,
      ) async* {
        overflowCall++;
        if (overflowCall == 1) {
          throw const LlmContextOverflow('context_length_exceeded');
        }
        final isFinalMerge = messages.last.content.contains('合并最终总结');
        yield const LlmChunk(text: '## 概要\n溢出回退摘要\n## 要点\n- 点 [1]\n## 分歧\n无');
        yield LlmChunk(
          usage: const LlmUsage(promptTokens: 40, completionTokens: 15),
          finishReason: isFinalMerge ? 'length' : 'stop',
        );
      });
      final fallbackService = ThreadSummaryService(
        provider: overflowProvider,
        summaryStore: store,
        usageLedger: ledger,
        model: 'fallback-model',
        budget: const AiBudgetConfig(
          contextWindow: 4000,
          maxOutputTokens: 200,
          dailyTokenLimit: 10000,
        ),
      );
      final previous = store.current;
      await expectLater(
        fallbackService.summarize(
          siteId: '4d4y',
          threadId: '201',
          threadTitle: '溢出测试',
          posts: manyPosts.take(3).toList(),
        ),
        throwsA(
          isA<LlmOutputLimitException>()
              .having((e) => e.partialSummary, 'preview', contains('溢出回退摘要'))
              .having((e) => e.limit, 'requested limit', 200),
        ),
      );
      expect(store.current, same(previous));
      expect(ledger.records.last.completionTokens, 15);

      // 3) Budget exceeded throws LlmBudgetExceededException before calling provider.
      final cappedService = ThreadSummaryService(
        provider: provider,
        summaryStore: store,
        usageLedger: ledger,
        model: 'small-local',
        budget: const AiBudgetConfig(dailyTokenLimit: 10),
      );
      await expectLater(
        () => cappedService.summarize(
          siteId: '4d4y',
          threadId: '200',
          threadTitle: '长帖测试',
          posts: manyPosts,
          forceRegenerate: true,
        ),
        throwsA(isA<LlmBudgetExceededException>()),
      );
    },
  );
}
