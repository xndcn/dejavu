import 'dart:async';
import 'dart:io';

import 'package:ai_core/ai_core.dart';
import 'package:discuz7_adapter/discuz7_adapter.dart';
import 'package:forum_core/forum_core.dart';
import 'package:test/test.dart';

class _InMemorySummaryStore implements SummaryStore {
  final Map<String, StoredSummary> _byMode = <String, StoredSummary>{};

  StoredSummary? get current => _byMode.values.isEmpty
      ? null
      : (_byMode.values.toList()
              ..sort((a, b) => b.createdAt.compareTo(a.createdAt)))
            .first;

  @override
  Future<StoredSummary?> load(
    String siteId,
    String threadId, {
    SummaryMode? mode,
  }) async {
    if (mode != null) return _byMode['$siteId:$threadId:${mode.name}'];
    final matching =
        _byMode.values
            .where((s) => s.siteId == siteId && s.threadId == threadId)
            .toList()
          ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return matching.isEmpty ? null : matching.first;
  }

  @override
  Future<List<StoredSummary>> loadAll(String siteId, String threadId) async =>
      _byMode.values
          .where((s) => s.siteId == siteId && s.threadId == threadId)
          .toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

  @override
  Stream<StoredSummary?> watch(
    String siteId,
    String threadId, {
    SummaryMode? mode,
  }) => Stream<StoredSummary?>.fromFuture(load(siteId, threadId, mode: mode));

  @override
  Future<void> save(StoredSummary summary) async {
    _byMode['${summary.siteId}:${summary.threadId}:${summary.mode.name}'] =
        summary;
  }

  @override
  Future<void> delete(
    String siteId,
    String threadId, {
    SummaryMode? mode,
  }) async {
    if (mode != null) {
      _byMode.remove('$siteId:$threadId:${mode.name}');
      return;
    }
    _byMode.removeWhere((_, v) => v.siteId == siteId && v.threadId == threadId);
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
    expect(compressed.joinUnits(), contains('[图 #'));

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

      // A newer archive must not be overwritten with a partial response
      // fetched against the previous archive.
      final callsBefore = provider.calls;
      await expectLater(
        service.summarize(
          siteId: '4d4y',
          threadId: '100',
          threadTitle: '测试主题',
          posts: [_post(4, '已过时的增量输入')],
          requiredBase: r1.summary,
        ),
        throwsStateError,
      );
      expect(provider.calls, callsBefore);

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

      final ledgerSnaps = <AiStepLedgerSnapshot>[];
      final res = await chunkedService.summarize(
        siteId: '4d4y',
        threadId: '200',
        threadTitle: '长帖测试',
        posts: manyPosts,
        onStageChange: stages.add,
        onStepLedger: ledgerSnaps.add,
      );
      expect(res.summary.summaryMd, contains('合并摘要'));
      expect(stages.any((s) => s.contains('正在分析第')), isTrue);
      expect(
        ledgerSnaps.any(
          (snap) => snap.steps.any((s) => s.title.contains('分段归纳')),
        ),
        isTrue,
      );
      expect(res.summary.steps.any((s) => s.title.contains('合并最终总结')), isTrue);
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

  test(
    'ThreadSummaryService filters followup marker during streaming, persists parsed followups, and omits followup instruction from intermediate chunks',
    () async {
      final store = _InMemorySummaryStore();
      final ledger = _InMemoryUsageLedger();
      final seenSystems = <String>[];
      final streamed = StringBuffer();

      final provider = _StubLlmProvider((messages, opts, cancelToken) async* {
        seenSystems.add(messages.first.content);
        yield const LlmChunk(text: '## 概要\n核心脉络 [1]\n<!--DEJA');
        yield const LlmChunk(
          text:
              'VU_FOLLOWUPS-->\n'
              '- 电池续航真实表现？ [1]\n'
              '- 有哪些常见翻车点？\n'
              '- 楼主最终买了哪款？',
          usage: LlmUsage(promptTokens: 80, completionTokens: 45),
          finishReason: 'stop',
        );
      });

      final service = ThreadSummaryService(
        provider: provider,
        summaryStore: store,
        usageLedger: ledger,
        model: 'gpt-6.1-terra',
      );
      final res = await service.summarize(
        siteId: '4d4y',
        threadId: '301',
        threadTitle: '单帖自动追问测试',
        posts: <Post>[_post(1, '正文讨论细节')],
        onTextDelta: streamed.write,
      );

      expect(seenSystems.single, contains(followupMarker));
      expect(streamed.toString(), isNot(contains(followupMarker)));
      expect(streamed.toString(), isNot(contains('电池续航真实表现')));
      expect(res.summary.summaryMd, '## 概要\n核心脉络 [1]');
      expect(res.summary.suggestedFollowups, <String>[
        '电池续航真实表现？',
        '有哪些常见翻车点？',
        '楼主最终买了哪款？',
      ]);

      // Intermediate chunked prompts must NOT ask for followups, only final merge does.
      final chunkSystems = <({bool isFinal, String system})>[];
      final chunkProvider = _StubLlmProvider((
        messages,
        opts,
        cancelToken,
      ) async* {
        final isFinal = messages.last.content.contains('合并最终总结');
        chunkSystems.add((isFinal: isFinal, system: messages.first.content));
        yield LlmChunk(
          text: isFinal
              ? '## 概要\n合并完成 [1]\n$followupMarker\n- 关键差异？\n- 后续更新？\n- 备选方案？'
              : '分段要点 [1]',
          usage: const LlmUsage(promptTokens: 30, completionTokens: 15),
          finishReason: 'stop',
        );
      });
      final chunkedService = ThreadSummaryService(
        provider: chunkProvider,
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
      final chunkRes = await chunkedService.summarize(
        siteId: '4d4y',
        threadId: '302',
        threadTitle: '分段追问测试',
        posts: manyPosts,
      );
      final intermediateCalls = chunkSystems.where((c) => !c.isFinal).toList();
      final finalCalls = chunkSystems.where((c) => c.isFinal).toList();
      expect(intermediateCalls, isNotEmpty);
      expect(finalCalls, hasLength(1));
      for (final c in intermediateCalls) {
        expect(c.system, isNot(contains(followupMarker)));
        expect(
          c.system,
          isNot(
            contains(followupProtocolSuffix.split(followupMarker).first.trim()),
          ),
        );
      }
      expect(finalCalls.single.system, contains(followupProtocolSuffix));
      expect(chunkRes.summary.suggestedFollowups, <String>[
        '关键差异？',
        '后续更新？',
        '备选方案？',
      ]);
    },
  );
}
