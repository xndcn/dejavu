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
    'same board number across sites activates only bound AI contributions',
    () async {
      final market = siteBoardCatalog('4d4y');
      final garden = BoardCatalog('garden', const [Board(id: '6', name: '园艺')]);
      final on = BoardIntelligence(market, [
        TradeIntelligence(TradeExtension(market)),
      ]);
      final off = BoardIntelligence(market, const []);
      final ordinary = BoardIntelligence(garden, [
        TradeIntelligence(TradeExtension(garden)),
      ]);
      expect(on.defaultLens('63'), SummaryMode.trade);
      expect(
        on.availablePrompts.map((d) => d.key),
        contains(AiPromptKey.summaryTrade),
      );
      for (final ai in [off, ordinary]) {
        expect(ai.lenses('6'), SummaryMode.general);
        expect(
          ai.availablePrompts.map((d) => d.key),
          isNot(contains(AiPromptKey.summaryTrade)),
        );
        expect(ai.starterQuestions('6'), isEmpty);
      }
      const posts = [
        EditionSource('a', '6', '镜头 A'),
        EditionSource('b', '63', '镜头 B'),
      ];
      Future<String> prompt(
        BoardIntelligence ai,
        AiPromptKey key,
        List<EditionSource> items,
      ) async => (await const PromptRegistry().resolve(
        key,
        variables: editionVariables(
          '2026-12-01',
          [],
          extension: ai,
          key: key,
          sources: items,
        ),
      )).text;
      for (final ai in [off, ordinary]) {
        expect(
          await prompt(ai, AiPromptKey.watchlistRadar, posts),
          isNot(contains('对比标价')),
        );
        expect(
          await prompt(ai, AiPromptKey.topicBroadsheet, posts),
          isNot(contains('市场切面')),
        );
      }
      expect(
        await prompt(on, AiPromptKey.watchlistRadar, posts),
        contains('对比标价'),
      );
      expect(
        await prompt(on, AiPromptKey.watchlistRadar, [posts.first]),
        isNot(contains('对比标价')),
      );
      expect(
        await prompt(on, AiPromptKey.topicBroadsheet, posts),
        contains('市场切面'),
      );
      expect(
        await prompt(on, AiPromptKey.topicBroadsheet, const [
          EditionSource('a', '2', '技术'),
        ]),
        isNot(contains('市场切面')),
      );
    },
  );
  _editorialTests();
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
        ThreadQaService.suggestedQuestions(
          contributed: TradeIntelligence(
            TradeExtension(siteBoardCatalog('4d4y')),
          ).starterQuestions('6'),
        ).first,
        contains('谈价'),
      );
      expect(ThreadQaService.suggestedQuestions().first, contains('反对意见'));

      final lead = ThreadSummaryService.extractLeadBrief(
        '## 概要\n**核心结论**：这是一台非常安静的 `ARM` 迷你主机 [1]。\n## 要点\n- 功耗仅 15W [2]',
      );
      expect(lead, contains('核心结论：这是一台非常安静的 ARM 迷你主机 [1]。'));
      expect(lead, isNot(contains('##')));
    },
  );
}

class _MemPromptOverrideStore implements PromptOverrideStore {
  _MemPromptOverrideStore(this.items);
  final Map<AiPromptKey, PromptOverride> items;
  @override
  Future<PromptOverride?> load(AiPromptKey key) async => items[key];
  @override
  Future<List<PromptOverride>> list() async => items.values.toList();
  @override
  Future<void> save(PromptOverride value) async => items[value.key] = value;
  @override
  Future<void> reset(AiPromptKey key) async => items.remove(key);
}

class _QaStore implements ThreadQaStore {
  StoredThreadQaSession? value;
  @override
  Future<StoredThreadQaSession?> load(String siteId, String threadId) async =>
      value;
  @override
  Future<void> save(
    StoredThreadQaSession session, {
    required DateTime? previousUpdate,
  }) async {
    value = session;
  }

  @override
  Future<void> clear(String siteId, String threadId) async {
    value = null;
  }
}

class _Editions
    implements DailyRecapStore, WatchlistBriefingStore, TopicBroadsheetStore {
  IntelligenceEdition? value;
  @override
  Future<void> save(IntelligenceEdition edition) async {
    value = edition;
  }

  @override
  Future<IntelligenceEdition?> load(String siteId, String dateKey) async =>
      value;
}

class _Forum implements IntelligenceSource {
  final now = DateTime(2026, 11, 27, 10);
  final calls = <String>[];
  int peeks = 0;
  bool noReads = false;
  @override
  String get siteId => 'forum';
  @override
  BoardIntelligence get intelligence => BoardIntelligence(
    tradeExtension.catalog,
    [TradeIntelligence(tradeExtension)],
  );
  final tradeExtension = TradeExtension(
    BoardCatalog(
      'forum',
      const [Board(id: '2', name: '讨论'), Board(id: '6', name: '交易')],
      intelligenceBoardIds: const ['2', '6'],
      bindings: const {
        TradeExtension.id: {'6'},
      },
    ),
  );
  ThreadSummary thread(int i) => ThreadSummary(
    id: '$i',
    boardId: i.isEven ? '2' : '6',
    title: 'NAS $i',
    authorName: 'A',
    authorId: '1',
    createdDate: DateTime(2026, 11, 26),
    replyCount: 20 + i,
    viewCount: 100,
    lastPostAt: now.subtract(const Duration(hours: 15)),
    lastPosterName: 'B',
    tradeSignal: i.isOdd
        ? const TradeSignal(priceText: '¥800', kind: TradeKind.sell)
        : null,
  );
  @override
  Future<List<ThreadSummary>> cachedCandidates({
    List<String>? boardIds,
  }) async => List.generate(
    8,
    thread,
  ).where((t) => boardIds == null || boardIds.contains(t.boardId)).toList();
  @override
  Future<int> activeSeconds(String date) async => 120;
  @override
  Future<Set<String>> unread(List<ThreadSummary> pool) async => {'1', '3'};
  @override
  Future<List<DailyFootprint>> reads(String date) async => noReads
      ? []
      : [
          (
            source: const EditionSource('0', '2', '昨日帖', lastReadPostId: 'p2'),
            repliesSeen: 10,
          ),
        ];
  @override
  Future<ThreadSummary?> metadata(String id) async => thread(int.parse(id));
  @override
  Future<List<ThreadSummary>> fetch(
    String board,
    int seconds,
    ThreadListSort sort,
    LlmCancelToken token,
  ) async {
    calls.add('$board/$seconds/${sort.name}');
    return [thread(1)];
  }

  @override
  Future<List<Post>> firstPage(String id, {LlmCancelToken? peek}) async {
    if (peek != null) peeks++;
    if (id == '6' && peek != null) throw StateError('offline');
    return [_makePost(1, 'p1', 'a', '物品已出')];
  }

  @override
  Future<Map<String, double>> velocities(List<ThreadSummary> pool) async => {
    '1': 12,
  };
}

void _editorialTests() {
  test(
    'truncated editions keep the previous publication and account for all billed tokens',
    () async {
      final source = _Forum(), store = _Editions(), ledger = _MemUsageLedger();
      bool truncated = false;
      final provider = _FakeQaProvider((_, _) async* {
        yield LlmChunk(
          text: truncated
              ? '## 不完整'
              : '## 存储专题\n来源 [T1]。\n## Buy & Sell 市场切面\n行情 [T2]。',
        );
        yield LlmChunk(
          finishReason: truncated ? 'length' : 'stop',
          usage: const LlmUsage(promptTokens: 40, completionTokens: 20),
        );
      });
      final service = TopicBroadsheetService(
        source,
        EditorialRequest(
          provider: provider,
          usageLedger: ledger,
          model: 'm',
          clock: () => source.now,
        ),
        store,
      );
      final old = await service.generate(
        '2026-11-27',
        cancelToken: LlmCancelToken(),
      );
      truncated = true;
      await expectLater(
        service.generate('2026-11-27', cancelToken: LlmCancelToken()),
        throwsA(
          isA<LlmOutputLimitException>().having(
            (e) => e.limit,
            'current limit',
            3200,
          ),
        ),
      );
      expect(store.value, same(old));
      expect(ledger.records.length, 2);
      expect(ledger.records.last.completionTokens, 20);
    },
  );
  test(
    'all workshop definitions render isolated overrides, variables, unknown-variable checks, and stable hashes',
    () async {
      const registry = PromptRegistry(userInterests: 'NAS');
      expect(registry.definitions.length, 41);
      for (final definition in registry.definitions) {
        expect(definition.description, isNotEmpty);
        expect(definition.group, isNotEmpty);
        expect(
          definition.supportedVariables.containsKey('user_interests'),
          isTrue,
        );
        final prompt = await registry.resolve(definition.key);
        if (definition.hasProtocolGuard) {
          expect(prompt.text, contains(definition.protocolGuard));
        }
        if (definition.isToolSchema) {
          final parsed = PromptRegistry.parseToolSchemaJson(
            definition.defaultSchemaJson ?? '',
            values: const {'board_list': '2 (Discovery)'},
          );
          expect(
            parsed.error,
            isNull,
            reason: 'invalid defaultSchemaJson for ${definition.key.name}',
          );
          expect(parsed.schema, isNotNull);
        }
        if (definition.defaultInstruction.contains('{{user_interests}}')) {
          expect(prompt.text, contains('NAS'));
        }
        expect(prompt.text, isNot(contains('{{')));
        final custom = PromptOverride(
          definition.key,
          '按 {{board_name}} 分析\n{{missing}}',
        );
        final changed = registry.assemble(
          definition.key,
          custom,
          variables: {'board_name': '交易'},
        );
        final expectedChanged = definition.hasProtocolGuard
            ? '按 交易 分析\n\n${definition.protocolGuard}'
            : '按 交易 分析';
        expect(changed.text, expectedChanged);
        expect(changed.promptHash, isNot(prompt.promptHash));
        expect(
          registry.assemble(definition.key, null).promptHash,
          prompt.promptHash,
        );
        expect(
          PromptRegistry.findUnknownVariables(
            definition,
            '{{user_interests}} {{unknown_var}}',
          ),
          ['unknown_var'],
        );
        if (definition.supportsFullOverride) {
          expect(
            registry
                .assemble(
                  definition.key,
                  PromptOverride(
                    definition.key,
                    'A',
                    fullOverride: true,
                    fullSystemPrompt: '{{user_interests}}',
                  ),
                )
                .text,
            'NAS',
          );
        } else {
          final assembled = registry.assemble(
            definition.key,
            PromptOverride(
              definition.key,
              '仅修改指令 {{user_interests}}',
              fullOverride: true,
              fullSystemPrompt: 'SHOULD_BE_IGNORED',
            ),
          );
          expect(assembled.text, contains('仅修改指令 NAS'));
          expect(assembled.text, isNot(contains('SHOULD_BE_IGNORED')));
        }
      }
    },
  );
  test(
    'newly exposed workshop prompts customize followup refresh, floor explain, trade addenda, and web search policies',
    () async {
      final overrides = <AiPromptKey, PromptOverride>{
        AiPromptKey.threadQaFollowups: const PromptOverride(
          AiPromptKey.threadQaFollowups,
          '只提价格与售后相关问题。{{user_interests}}',
        ),
        AiPromptKey.floorExplainQuestion: const PromptOverride(
          AiPromptKey.floorExplainQuestion,
          '请拆解 {{floor}} {{author_name}} 的逻辑漏洞',
        ),
        AiPromptKey.tradeWatchlistAddendum: const PromptOverride(
          AiPromptKey.tradeWatchlistAddendum,
          '请输出表格对比二手价格与成色。',
        ),
        AiPromptKey.tradeBroadsheetAddendum: const PromptOverride(
          AiPromptKey.tradeBroadsheetAddendum,
          '在 ## 市场切面 中只统计已出成交价。',
        ),
        AiPromptKey.agentWebThreadPolicy: const PromptOverride(
          AiPromptKey.agentWebThreadPolicy,
          '优先联网核实官方最新固件与价格。',
        ),
        AiPromptKey.agentWebEditionPolicy: const PromptOverride(
          AiPromptKey.agentWebEditionPolicy,
          '对科技新品事件补充官方发布日期。',
        ),
      };
      final store = _MemPromptOverrideStore(overrides);
      final market = siteBoardCatalog('4d4y');
      final intelligence = BoardIntelligence(market, [
        TradeIntelligence(TradeExtension(market)),
      ]);
      final registry = intelligence.prompts(
        store: store,
        userInterests: '摄影器材',
      );

      final floorQuestion = await registry.resolveInstruction(
        AiPromptKey.floorExplainQuestion,
        variables: {'floor': '#8', 'author_name': '老王', 'board_name': '交易'},
      );
      expect(floorQuestion, '请拆解 #8 老王 的逻辑漏洞');

      const tradePosts = [
        EditionSource('a', '6', '镜头 A'),
        EditionSource('b', '63', '镜头 B'),
      ];
      final radarVars = await resolveEditionVariables(
        '2026-12-03',
        const [],
        extension: intelligence,
        key: AiPromptKey.watchlistRadar,
        sources: tradePosts,
        prompts: registry,
      );
      expect(radarVars['extension_instruction'], '请输出表格对比二手价格与成色。');
      final broadsheetVars = await resolveEditionVariables(
        '2026-12-03',
        const [],
        extension: intelligence,
        key: AiPromptKey.topicBroadsheet,
        sources: tradePosts,
        prompts: registry,
      );
      expect(broadsheetVars['extension_instruction'], '在 ## 市场切面 中只统计已出成交价。');

      final seenFollowupSystems = <String>[];
      final qaStore = _QaStore();
      qaStore.value = StoredThreadQaSession(
        siteId: 's',
        threadId: 't',
        turns: [
          ThreadQaTurn(
            id: '1',
            createdAt: DateTime.utc(2026),
            model: 'm',
            question: '成色如何？',
            answer: '95新 [1]',
          ),
        ],
        postIdsBySequence: const {1: 'p1'},
        suggestedFollowups: const ['原追问'],
        coveredUntilSortKey: 1,
        model: 'm',
        promptHash: 'h',
        updatedAt: DateTime.utc(2026),
      );
      final qaService = ThreadQaService(
        provider: _FakeQaProvider((messages, _) async* {
          seenFollowupSystems.add(messages.first.content);
          yield const LlmChunk(text: '保修还剩多久？\n发票还在吗？\n支持当面验机吗？');
        }),
        usageLedger: _MemUsageLedger(),
        model: 'm',
        store: qaStore,
        prompts: registry,
      );
      final refreshed = await qaService.refreshFollowups(
        's',
        't',
        title: '出镜头',
        boardName: 'Buy & Sell',
      );
      expect(seenFollowupSystems.single, contains('只提价格与售后相关问题。摄影器材'));
      expect(seenFollowupSystems.single, contains('每行一问，每问最多16字'));
      expect(refreshed.suggestedFollowups, hasLength(3));

      final threadPolicy = await registry.resolveInstruction(
        AiPromptKey.agentWebThreadPolicy,
      );
      final builtThread = buildAgentToolSystemPrompt(
        basePrompt: '基础提示',
        webSearchEnabled: true,
        useNativeWebSearch: false,
        isThreadScope: true,
        customWebPolicy: threadPolicy,
      );
      expect(builtThread, contains('优先联网核实官方最新固件与价格。'));
      expect(builtThread, contains('[W#]'));

      final editionPolicy = await registry.resolveInstruction(
        AiPromptKey.agentWebEditionPolicy,
      );
      final builtEdition = buildAgentToolSystemPrompt(
        basePrompt: '情报提示',
        webSearchEnabled: true,
        useNativeWebSearch: true,
        isThreadScope: false,
        customWebPolicy: editionPolicy,
      );
      expect(builtEdition, contains('对科技新品事件补充官方发布日期。'));
      expect(builtEdition, contains('【论坛工具调用规范】'));
      expect(builtEdition, contains('不要凭空编造未返回的 `[W#]`'));

      // 5. Internal control overrides & tool schema overrides
      final internalOverrides = <AiPromptKey, PromptOverride>{
        AiPromptKey.agentEditionToolGuide: const PromptOverride(
          AiPromptKey.agentEditionToolGuide,
          '- 优先使用自定义工具调用规范。',
        ),
        AiPromptKey.agentWebCitationNative: const PromptOverride(
          AiPromptKey.agentWebCitationNative,
          '- 自定义原生引用规则。',
        ),
        AiPromptKey.agentWebCitationClient: const PromptOverride(
          AiPromptKey.agentWebCitationClient,
          '- 自定义端侧引用规则。',
        ),
        AiPromptKey.agentOfflineCitationHint: const PromptOverride(
          AiPromptKey.agentOfflineCitationHint,
          '自定义离线关联帖提示 [T#]。',
        ),
        AiPromptKey.toolSearchForumCache: const PromptOverride(
          AiPromptKey.toolSearchForumCache,
          '自定义历史检索说明 · {{board_list}}',
          fullOverride: true,
          fullSystemPrompt:
              '{"type":"object","properties":{"query":{"type":"string","description":"自定义词"},"board_id":{"type":"string","description":"版块：{{board_list}}"}},"required":["query"]}',
        ),
      };
      final internalRegistry = intelligence.prompts(
        store: _MemPromptOverrideStore(internalOverrides),
      );
      final resolvedNative = await resolveAgentToolSystemPrompt(
        prompts: internalRegistry,
        basePrompt: 'BASE',
        webSearchEnabled: true,
        useNativeWebSearch: true,
        isThreadScope: false,
      );
      expect(resolvedNative, contains('优先使用自定义工具调用规范'));
      expect(resolvedNative, contains('自定义原生引用规则'));
      final resolvedOffline = await resolveAgentToolSystemPrompt(
        prompts: internalRegistry,
        basePrompt: 'BASE',
        webSearchEnabled: false,
        useNativeWebSearch: false,
        isThreadScope: true,
      );
      expect(resolvedOffline, contains('自定义离线关联帖提示 [T#]。'));

      // Tool schema validation & fallback
      expect(
        PromptRegistry.parseToolSchemaJson('not json').error,
        contains('JSON 语法错误'),
      );
      expect(
        PromptRegistry.parseToolSchemaJson('{"type":"array"}').error,
        contains('"type": "object"'),
      );
      expect(
        PromptRegistry.parseToolSchemaJson('{"type":"object"}').error,
        contains('"properties"'),
      );
      expect(
        PromptRegistry.parseToolSchemaJson(
          '{"type":"object","properties":{},"required":[1]}',
        ).error,
        contains('"required"'),
      );

      final toolSpec = await internalRegistry.resolveToolSpec(
        AiPromptKey.toolSearchForumCache,
        variables: const {'board_list': '2 (Discovery)、6 (Buy & Sell)'},
      );
      expect(toolSpec, isNotNull);
      expect(toolSpec!.description, '自定义历史检索说明 · 2 (Discovery)、6 (Buy & Sell)');
      final props = toolSpec.schema['properties'] as Map<String, Object?>;
      expect(
        (props['board_id'] as Map<String, Object?>)['description'],
        '版块：2 (Discovery)、6 (Buy & Sell)',
      );
      // Invalid custom schema gracefully falls back to defaultSchemaJson
      final brokenSpec = internalRegistry.assembleToolSpec(
        internalRegistry.forKey(AiPromptKey.toolPeekThread)!,
        const PromptOverride(
          AiPromptKey.toolPeekThread,
          '自定义预窥描述',
          fullOverride: true,
          fullSystemPrompt: '{invalid',
        ),
      );
      expect(brokenSpec.description, '自定义预窥描述');
      expect(brokenSpec.schema['type'], 'object');
      expect(
        (brokenSpec.schema['properties'] as Map<String, Object?>).containsKey(
          'thread_id',
        ),
        isTrue,
      );

      // 6. Full system prompt preview composes base + guard + extension + tool guide + web policy + citation + tools
      final fullBroadsheet = composeFullSystemPromptPreview(
        registry: internalRegistry,
        scenarioKey: AiPromptKey.topicBroadsheet,
        overrides: internalOverrides,
        webMode: FullPromptPreviewWebMode.nativeWeb,
        variables: const {
          'date': '2026-12-03',
          'watchlist_topics': '数码硬件',
          'board_list': '2 (Discovery)、6 (Buy & Sell)',
        },
      );
      expect(fullBroadsheet.systemPrompt, contains('按事件聚合成 3–5 个专题'));
      expect(fullBroadsheet.systemPrompt, contains('## 市场切面'));
      expect(fullBroadsheet.systemPrompt, contains('优先使用自定义工具调用规范'));
      expect(fullBroadsheet.systemPrompt, contains('自定义原生引用规则'));
      expect(
        fullBroadsheet.tools.map((t) => t.name),
        containsAll(['list_board_threads', 'search_forum_cache', 'fetch_url']),
      );
      expect(
        fullBroadsheet.tools.map((t) => t.name),
        isNot(contains('web_search')),
      );

      final fullQaClient = composeFullSystemPromptPreview(
        registry: internalRegistry,
        scenarioKey: AiPromptKey.threadQa,
        overrides: internalOverrides,
        webMode: FullPromptPreviewWebMode.clientWeb,
      );
      expect(fullQaClient.systemPrompt, contains('【联网检索已开启 · 证据优先级】'));
      expect(fullQaClient.systemPrompt, contains('自定义端侧引用规则'));
      expect(fullQaClient.systemPrompt, isNot(contains('3. ')));
      expect(fullQaClient.tools.map((t) => t.name), contains('web_search'));
    },
  );
  test(
    'hidden suffix is never emitted at any chunk boundary; inline suggestions are bounded',
    () {
      const answer = '事实见 [1]。\n',
          tail = '$followupMarker\n- 怎么验证？\n1. 有什么反例？\n* 下一步呢？\n- 怎么验证？';
      final raw = answer + tail;
      for (var i = 0; i <= raw.length; i++) {
        final f = FollowupStreamFilter();
        expect(
          f.add(raw.substring(0, i)) + f.add(raw.substring(i)) + f.finish(),
          answer,
        );
      }
      final f = FollowupStreamFilter();
      expect(raw.split('').map(f.add).join(), answer);
      expect(parseAnswerAndFollowups(raw).followups, [
        '怎么验证？',
        '有什么反例？',
        '下一步呢？',
      ]);
      expect(parseAnswerAndFollowups('事实<!--').answer, '事实');
      expect(parseFollowups('- 如何验证？ [2] [5]\n- 如何验证？[1]\n- [2] 楼的依据呢？'), [
        '如何验证？',
        '[2] 楼的依据呢？',
      ]);
      expect(parseFollowups('- 重复\n- 重复\n${'字' * 24}'), ['重复']);
    },
  );
  test(
    'excerpt caps OP, prioritizes seller updates, omits quotes and water replies',
    () {
      final posts = [
        _makePost(1, 'op', 'seller', '首' * 500).copyWith(
          content: Content([
            QuoteBlock([
              TextBlock([const TextRun('嵌套引用')]),
            ]),
            TextBlock([TextRun('首' * 500)]),
          ]),
        ),
        _makePost(2, 'water', '谁', '帮顶'),
        _makePost(1, 'update', 'seller', '已出'),
        for (var i = 3; i < 10; i++) _makePost(i, 'p$i', 'reply', '长' * 200),
      ];
      final excerpt = PostExcerptBuilder.build(posts);
      expect(excerpt.runes.length, lessThanOrEqualTo(700));
      expect(excerpt, startsWith('${'首' * 260}\n#1 seller 已出'));
      expect(excerpt, isNot(contains('帮顶')));
      expect(excerpt, isNot(contains('嵌套引用')));
    },
  );
  test(
    'Q1 restores, retries, branches, refreshes with bounded input, then clears',
    () async {
      var truncate = false;
      final store = _QaStore(),
          ledger = _MemUsageLedger(),
          p = _FakeQaProvider((_, _) async* {
            if (truncate) {
              yield const LlmChunk(text: '部分问题', finishReason: 'length');
              return;
            }
            for (final s in [
              '答 [1]。',
              '<!--DEJA',
              'VU_FOLLOWUPS-->\n- 验证？\n* 反例？\n1. 下一步？',
            ]) {
              yield LlmChunk(text: s);
            }
          });
      ThreadQaService service() => ThreadQaService(
        provider: p,
        usageLedger: ledger,
        model: 'm',
        store: store,
      );
      final posts = [
            _makePost(1, 'p1', 'A', 'secret body'),
            _makePost(2, 'p2', 'B', '详情'),
          ],
          deltas = <String>[];
      final result = await service().ask(
        siteId: 's',
        threadId: 't',
        threadTitle: 'T',
        posts: posts,
        question: '起因',
        onTextDelta: deltas.add,
      );
      expect(deltas.join(), '答 [1]。');
      expect(result.session!.suggestedFollowups.length, 3);
      posts.add(_makePost(3, 'p3', 'C', '新回复'));
      await service().ask(
        siteId: 's',
        threadId: 't',
        threadTitle: 'T',
        posts: posts,
        question: '后续',
      );
      expect(store.value!.coveredUntilSortKey, 3);
      expect(store.value!.turns.length, 2);
      await service().regenerateTurn(
        1,
        siteId: 's',
        threadId: 't',
        threadTitle: 'T',
        posts: posts,
      );
      await service().editAndReaskFrom(
        0,
        '新问题',
        siteId: 's',
        threadId: 't',
        threadTitle: 'T',
        posts: posts,
      );
      expect(store.value!.turns.single.question, '新问题');
      await service().refreshFollowups('s', 't', title: '帖子');
      expect(p.calls.last.last.content, isNot(contains('secret body')));
      expect(ledger.records.length, 5);
      expect(p.calls.last.first.content, isNot(contains(followupMarker)));
      final previous = store.value;
      truncate = true;
      await expectLater(
        service().refreshFollowups('s', 't', title: '帖子'),
        throwsA(
          isA<LlmOutputLimitException>().having(
            (e) => e.message,
            'task limit',
            contains('专用的 150 Token'),
          ),
        ),
      );
      expect(store.value, same(previous));
      expect(ledger.records.length, 6);
      await expectLater(
        service().ask(
          siteId: 's',
          threadId: 't',
          threadTitle: 'T',
          posts: posts,
          question: '取消',
          cancelToken: LlmCancelToken()..cancel(),
        ),
        throwsA(isA<LlmCancelledException>()),
      );
      expect(store.value!.turns.single.question, '新问题');
      await service().clearSession('s', 't');
      expect(await service().loadSession('s', 't'), isNull);
    },
  );
  test(
    'recap reports four stages, computes floor alerts, skips peek and preserves successful edition on cancel',
    () async {
      final source = _Forum(), store = _Editions(), ledger = _MemUsageLedger();
      final provider = _FakeQaProvider((_, _) async* {
        yield const LlmChunk(text: '## 昨日已读脉络\n[T1]');
      });
      final request = EditorialRequest(
        provider: provider,
        usageLedger: ledger,
        model: 'm',
        clock: () => source.now,
      );
      final service = DailyRecapService(source, request, store),
          progress = <AiStageProgress>[];
      final result = await service.generate(
        dateKey: '2026-11-26',
        cancelToken: LlmCancelToken(),
        skipPeek: LlmCancelToken(),
        onProgress: progress.add,
      );
      expect(progress.map((p) => p.stepIndex).toSet(), {1, 2, 3, 4});
      expect(progress.last.fraction, 1);
      expect(result.alerts.single.deltaReplies, 10);
      expect(result.alerts.single.lastReadPostId, 'p2');
      expect(result.stats['seconds'], 120);
      expect(source.peeks, 6);
      expect(result.sources.any((s) => s.cached), isTrue);
      expect(source.calls, [
        '2/172800/replies',
        '2/172800/dateline',
        '6/172800/replies',
        '6/172800/dateline',
      ]);
      source.noReads = true;
      final skip = LlmCancelToken();
      await service.generate(
        dateKey: '2026-11-26',
        cancelToken: LlmCancelToken(),
        skipPeek: skip,
        onProgress: (p) {
          if (p.canSkip) skip.cancel();
        },
      );
      expect(source.peeks, 6);
      expect(provider.calls.last.last.content, contains('昨日未上线'));
      final old = store.value;
      final token = LlmCancelToken();
      await expectLater(
        service.generate(
          dateKey: '2026-11-26',
          cancelToken: token,
          skipPeek: LlmCancelToken(),
          onProgress: (p) {
            if (p.stepIndex == 4) token.cancel();
          },
        ),
        throwsA(isA<LlmCancelledException>()),
      );
      expect(store.value, same(old));
    },
  );
  test(
    'watchlist matches scoped OR terms with zero calls; editions use citations and separate ledger categories',
    () async {
      final source = _Forum(), store = _Editions(), ledger = _MemUsageLedger();
      final provider = _FakeQaProvider((_, _) async* {
        yield const LlmChunk(
          text: '## 家用存储\n共识 [T1] 与质疑 [T2]\n## Buy & Sell 市场切面\n价格 [T2]',
        );
      });
      final request = EditorialRequest(
        provider: provider,
        usageLedger: ledger,
        model: 'm',
        clock: () => source.now,
      );
      final topics = [
        WatchlistTopic(
          id: '1',
          title: '存储',
          keywords: ['SSD，nas'],
          scope: BoardScope.only(['6']),
          createdAt: source.now,
        ),
      ];
      final radar = WatchlistRadarService(source),
          pool = await source.cachedCandidates();
      final hits = await radar.match(topics, pool, now: source.now);
      expect(hits.first.thread.id, '1');
      expect(hits.where((h) => h.isUnread).length, 2);
      expect(provider.calls, isEmpty);
      await radar.generate(
        request,
        store,
        topics,
        cancelToken: LlmCancelToken(),
        onProgress: (_) {},
      );
      expect(provider.calls.single.last.content, contains('¥800'));
      expect(ledger.records.last.feature, AiFeature.watchlistRadar);
      final edition = await TopicBroadsheetService(source, request, store)
          .generate(
            '2026-11-27',
            cancelToken: LlmCancelToken(),
            onProgress: (_) {},
          );
      expect(edition.cards.single.references, [1, 2]);
      expect(ledger.records.last.feature, AiFeature.topicBroadsheet);
    },
  );
}
