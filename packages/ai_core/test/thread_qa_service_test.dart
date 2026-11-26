import 'package:ai_core/ai_core.dart';
import 'package:forum_core/forum_core.dart';
import 'package:test/test.dart';

class _MemUsageLedger implements UsageLedger {
  final List<UsageRecord> records = <UsageRecord>[];

  @override
  Future<void> record(UsageRecord entry) async => records.add(entry);

  @override
  Future<UsageTotals> sumRange(
    DateTime fromInclusive,
    DateTime toExclusive,
  ) async {
    var p = 0;
    var c = 0;
    var count = 0;
    for (final r in records) {
      if (!r.timestamp.isBefore(fromInclusive) &&
          r.timestamp.isBefore(toExclusive)) {
        p += r.promptTokens;
        c += r.completionTokens;
        count++;
      }
    }
    return UsageTotals(
      promptTokens: p,
      completionTokens: c,
      requestCount: count,
    );
  }

  @override
  Future<Map<AiFeature, UsageTotals>> sumByFeature(
    DateTime fromInclusive,
    DateTime toExclusive,
  ) async => const <AiFeature, UsageTotals>{};

  @override
  Future<double> calibrationFactor(String provider, String model) async => 1.0;

  @override
  Future<List<UsageRecord>> exportRecords({
    DateTime? fromInclusive,
    DateTime? toExclusive,
  }) async => records;
}

class _FakeQaProvider implements LlmProvider {
  _FakeQaProvider(this.onStream);

  final Stream<LlmChunk> Function(
    List<LlmMessage> messages,
    LlmCancelToken? cancelToken,
  )
  onStream;
  final List<List<LlmMessage>> calls = <List<LlmMessage>>[];

  @override
  String get id => 'fake-qa';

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
    calls.add(messages);
    return onStream(messages, cancelToken);
  }

  @override
  Future<Duration> testConnection({LlmCancelToken? cancelToken}) async =>
      Duration.zero;

  @override
  Future<List<String>> listModels({LlmCancelToken? cancelToken}) async =>
      const <String>[];

  @override
  void close() {}
}

Post _makePost(int floor, String id, String author, String text) {
  return Post(
    id: id,
    sortKey: floor,
    floor: floor,
    authorName: author,
    authorId: 'u$floor',
    postedAt: DateTime.utc(2026, 11, 27, 8, floor),
    rawHtml: '<p>$text</p>',
    contentHash: 'h$floor',
    content: Content(<Block>[
      TextBlock(<Inline>[TextRun(text)]),
    ]),
  );
}

void main() {
  test(
    'ThreadQaService streams grounded citations, includes multi-turn history, and logs AiFeature.threadQa',
    () async {
      final ledger = _MemUsageLedger();
      final provider = _FakeQaProvider((messages, cancel) async* {
        yield const LlmChunk(text: '反方观点认为散热一般 [2]，');
        yield const LlmChunk(
          text: '但楼主实测连续两小时未降频 [1]。',
          usage: LlmUsage(promptTokens: 180, completionTokens: 42),
          finishReason: 'stop',
        );
      });

      final service = ThreadQaService(
        provider: provider,
        usageLedger: ledger,
        model: 'gpt-6.1-terra',
        clock: () => DateTime.utc(2026, 11, 27, 9, 0),
      );

      final posts = <Post>[
        _makePost(1, 'p1', 'alice', '实测两小时游戏没降频'),
        _makePost(2, 'p2', 'bob', '我这台风扇声音大散热一般'),
      ];

      final deltas = <String>[];
      final res = await service.ask(
        siteId: '4d4y',
        threadTitle: '迷你主机评测',
        posts: posts,
        question: '正反方怎么看散热？',
        focusedPostId: 'p2',
        history: const <ThreadQaTurn>[
          ThreadQaTurn(question: '这台多少钱？', answer: '首发 2999 元 [1]。'),
        ],
        onTextDelta: deltas.add,
      );

      expect(deltas.length, 2);
      expect(res.answer, contains('[2]'));
      expect(res.postIdsBySequence[1], 'p1');
      expect(res.postIdsBySequence[2], 'p2');
      expect(res.truncatedContext, isFalse);
      expect(ledger.records.single.feature, AiFeature.threadQa);
      expect(ledger.records.single.totalTokens, 222);

      // Verify history & focused post hint were sent in messages
      final sent = provider.calls.single;
      expect(sent.any((m) => m.content.contains('首发 2999 元')), isTrue);
      expect(sent.last.content, contains('重点参考 [2] 楼'));
    },
  );

  test(
    'ThreadQaService enforces daily budget and truncates huge threads cleanly',
    () async {
      final ledger = _MemUsageLedger();
      final provider = _FakeQaProvider((messages, cancel) async* {
        yield const LlmChunk(
          text: '已保留关键楼层回答 [1]。',
          usage: LlmUsage(promptTokens: 500, completionTokens: 30),
        );
      });

      final service = ThreadQaService(
        provider: provider,
        usageLedger: ledger,
        model: 'gpt-6.1-terra',
        budget: const AiBudgetConfig(
          contextWindow: 3000,
          maxOutputTokens: 400,
          dailyTokenLimit: 500,
        ),
        clock: () => DateTime.utc(2026, 11, 27, 9, 0),
      );

      final hugePosts = List<Post>.generate(
        40,
        (i) => _makePost(
          i + 1,
          'p${i + 1}',
          'user$i',
          '这是一段非常详细的技术讨论与测试数据记录，用于验证超长帖上下文窗口预算裁切机制。' * 8,
        ),
      );

      final res = await service.ask(
        siteId: '4d4y',
        threadTitle: '超长技术讨论',
        posts: hugePosts,
        question: '结论是什么？',
      );
      expect(res.truncatedContext, isTrue);

      // Second call hits dailyTokenLimit (530 >= 500)
      await expectLater(
        () => service.ask(
          siteId: '4d4y',
          threadTitle: '超长技术讨论',
          posts: hugePosts,
          question: '再问一句',
        ),
        throwsA(isA<LlmBudgetExceededException>()),
      );
    },
  );

  test(
    'suggestedQuestions adapts to Discovery vs Buy & Sell and extractLeadBrief strips markdown',
    () {
      expect(
        ThreadQaService.suggestedQuestions(boardId: '6').first,
        contains('谈价'),
      );
      expect(
        ThreadQaService.suggestedQuestions(boardId: '2').first,
        contains('反对意见'),
      );

      final lead = ThreadSummaryService.extractLeadBrief(
        '## 概要\n**核心结论**：这是一台非常安静的 `ARM` 迷你主机 [1]。\n## 要点\n- 功耗仅 15W [2]',
      );
      expect(lead, contains('核心结论：这是一台非常安静的 ARM 迷你主机 [1]。'));
      expect(lead, isNot(contains('##')));
    },
  );
}
