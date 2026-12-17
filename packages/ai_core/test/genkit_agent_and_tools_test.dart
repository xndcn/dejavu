import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:ai_core/ai_core.dart';
import 'package:enough_convert/enough_convert.dart';
import 'package:forum_core/forum_core.dart';
import 'package:genkit/genkit.dart' as gk;
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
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
    var cached = 0;
    var count = 0;
    for (final r in records) {
      if (!r.timestamp.isBefore(fromInclusive) &&
          r.timestamp.isBefore(toExclusive)) {
        p += r.promptTokens;
        c += r.completionTokens;
        cached += r.cachedTokens ?? 0;
        count++;
      }
    }
    return UsageTotals(
      promptTokens: p,
      completionTokens: c,
      cachedTokens: cached,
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

class _FakeAgentForum extends AgentForumContext {
  @override
  String get siteId => '4d4y';

  @override
  BoardCatalog get catalog => siteBoardCatalog('4d4y');

  @override
  String? get currentThreadId => 't100';

  final List<Post> posts = <Post>[
    Post(
      id: 'p1',
      sortKey: 1,
      floor: 1,
      authorName: 'alice',
      authorId: 'u1',
      postedAt: DateTime.utc(2026, 11, 26, 10, 0),
      rawHtml: '<p>op</p>',
      contentHash: 'h1',
      content: Content(<Block>[
        TextBlock(const <Inline>[
          TextRun('推荐这款相机评测 '),
          TextRun('dpreview', href: 'https://www.dpreview.com/reviews/a7c2'),
        ]),
        const EmbedBlock(
          kind: EmbedKind.video,
          platform: VideoPlatform.bilibili,
          url: 'https://www.bilibili.com/video/BV1xx411c7mD',
          title: '实测视频',
        ),
      ]),
    ),
    Post(
      id: 'p2',
      sortKey: 2,
      floor: 2,
      authorName: 'bob',
      authorId: 'u2',
      postedAt: DateTime.utc(2026, 11, 26, 10, 5),
      rawHtml: '<p>reply</p>',
      contentHash: 'h2',
      content: Content(<Block>[
        TextBlock(const <Inline>[TextRun('电池续航实测能拍 600 张，对焦很快')]),
      ]),
    ),
  ];

  @override
  List<Post> get currentThreadPosts => posts;

  @override
  Map<int, String> get currentPostIdsBySequence => const <int, String>{
    1: 'p1',
    2: 'p2',
  };

  @override
  Future<({ThreadSummary? meta, List<Post> posts, bool fromCache})> peekThread(
    String threadId, {
    bool includeTail = false,
    LlmCancelToken? cancelToken,
  }) async {
    return (
      meta: ThreadSummary(
        id: threadId,
        boardId: '6',
        title: '出索尼 A7C2 单机 ¥11800',
        authorName: 'seller',
        authorId: 'u9',
        createdDate: DateTime(2026, 11, 25),
        replyCount: 14,
        viewCount: 320,
        lastPostAt: DateTime.utc(2026, 11, 26, 12, 0),
        lastPosterName: 'buyer',
        tradeSignal: const TradeSignal(
          kind: TradeKind.sold,
          priceText: '¥11800',
        ),
      ),
      posts: posts,
      fromCache: true,
    );
  }

  @override
  Future<List<Post>> readThreadPage(
    String threadId,
    int page, {
    LlmCancelToken? cancelToken,
  }) async => posts;

  @override
  Future<List<ThreadSummary>> listBoardThreads({
    required String boardId,
    required ThreadListSort sort,
    required int hours,
    bool unreadOnly = false,
    LlmCancelToken? cancelToken,
  }) async => <ThreadSummary>[
    ThreadSummary(
      id: 't200',
      boardId: boardId,
      title: '冬季摄影器材讨论',
      authorName: 'carol',
      authorId: 'u3',
      createdDate: DateTime(2026, 11, 26),
      replyCount: 25,
      viewCount: 400,
      lastPostAt: DateTime.utc(2026, 11, 26, 14, 0),
      lastPosterName: 'dave',
    ),
  ];

  @override
  Future<List<ThreadSummary>> searchForumCache({
    required String query,
    String? boardId,
    bool soldOnly = false,
    int limit = 15,
  }) async => <ThreadSummary>[
    ThreadSummary(
      id: 't300',
      boardId: boardId ?? '6',
      title: 'A7C2 国行已出 ¥11500',
      authorName: 'old_seller',
      authorId: 'u8',
      createdDate: DateTime(2026, 11, 20),
      replyCount: 18,
      viewCount: 510,
      lastPostAt: DateTime.utc(2026, 11, 21, 9, 0),
      lastPosterName: 'old_seller',
      tradeSignal: const TradeSignal(kind: TradeKind.sold, priceText: '¥11500'),
    ),
  ];

  @override
  Future<
    ({
      List<DailyFootprint> reads,
      int activeSeconds,
      List<({ThreadSummary thread, int delta})> alerts,
    })
  >
  readingFootprint(String dateKey, {int minReplyDelta = 5}) async => (
    reads: <DailyFootprint>[
      (
        source: const EditionSource('t100', '2', '相机评测贴', excerpt: '首楼内容'),
        repliesSeen: 2,
      ),
    ],
    activeSeconds: 420,
    alerts: <({ThreadSummary thread, int delta})>[
      (
        thread: ThreadSummary(
          id: 't100',
          boardId: '2',
          title: '相机评测贴',
          authorName: 'alice',
          authorId: 'u1',
          createdDate: DateTime(2026, 11, 26),
          replyCount: 12,
          viewCount: 100,
          lastPostAt: DateTime.utc(2026, 11, 26, 15, 0),
          lastPosterName: 'bob',
        ),
        delta: 10,
      ),
    ],
  );
}

class _FlakyWebSearchEngine extends ClientWebSearchEngine {
  _FlakyWebSearchEngine({super.clientFactory, super.useIsolateParsing});
  int attempts = 0;
  @override
  Future<WebSearchResponse> search(
    String query, {
    required AiWebSearchConfig config,
    String? freshness,
    int maxResults = 5,
    LlmCancelToken? cancelToken,
  }) async {
    if (++attempts == 1) throw const HandshakeException('TLS');
    return super.search(
      query,
      config: config,
      freshness: freshness,
      maxResults: maxResults,
      cancelToken: cancelToken,
    );
  }
}

/// Real Genkit turns with deterministic model decisions and tool outcomes.
class _GuardrailScript implements GenkitCapableProvider {
  _GuardrailScript(
    this.turns, {
    this.reportedInput,
    this.onTool,
    this.toolName = 'lookup',
  });
  final String toolName;

  final List<List<String>> turns;
  final int? reportedInput;
  final Map<String, dynamic> Function(String query, int attempt)? onTool;
  final requests = <gk.ModelRequest>[];
  final calls = <String>[];
  final token = LlmCancelToken();
  final ledger = _MemUsageLedger();
  final trace = AiRunTraceController(
    observer: null,
    runId: 'run',
    feature: 'test',
    title: 'guardrails',
  );

  @override
  String get id => 'guardrails';
  @override
  LlmTraceObserver? get traceObserver => null;
  @override
  bool supportsNativeWebSearchFor({
    required AiWebSearchConfig config,
    required String modelName,
    required bool webSearchEnabled,
  }) => false;

  @override
  gk.Model<Map<String, dynamic>> createGenkitModel({
    String? modelOverride,
    AiCitationCollector? citationCollector,
    AiStepLedgerController? ledgerController,
    bool enableNativeWebSearch = false,
    LlmCancelToken? cancelToken,
    String? featureTag,
    String? runId,
    String? stageLabel,
    void Function(LlmTraceEvent event)? onTraceEvent,
  }) => gk.Model<Map<String, dynamic>>(
    name: 'test/guardrails',
    fn: (request, ctx) async {
      final turn = requests.length;
      requests.add(request);
      final done = turn >= turns.length || (request.tools?.isEmpty ?? true);
      return gk.ModelResponse(
        finishReason: gk.FinishReason.stop,
        usage: reportedInput == null
            ? null
            : gk.GenerationUsage(inputTokens: reportedInput, outputTokens: 10),
        message: gk.Message(
          role: gk.Role.model,
          content: [
            if (done)
              gk.TextPart(text: '成稿')
            else
              for (final (index, query) in turns[turn].indexed)
                gk.ToolRequestPart(
                  toolRequest: gk.ToolRequest(
                    name: toolName,
                    ref: 'call_${turn}_$index',
                    input: <String, dynamic>{
                      'args': [
                        if (turn.isEven)
                          {'q': query, 'limit': 1}
                        else
                          <Object?, Object?>{'limit': 1, 'q': query},
                      ],
                    },
                  ),
                ),
          ],
        ),
      );
    },
  );

  List<Map<String, dynamic>> get outputs => [
    for (final message in requests.last.messages)
      for (final part in message.content)
        if (part.isToolResponse)
          (part.toolResponse!.output as Map).cast<String, dynamic>(),
  ];

  Future<AgentRunResult> run({
    String prompt = '查',
    AiBudgetConfig budget = const AiBudgetConfig(),
    bool Function(String)? skip,
  }) =>
      GenkitAgentRunner(
        provider: this,
        usageLedger: ledger,
        modelName: 'm',
        budget: budget,
      ).run(
        siteId: '4d4y',
        feature: AiFeature.threadQa,
        systemPrompt: '编',
        messages: [LlmMessage.user(prompt)],
        cancelToken: token,
        runTraceController: trace,
        onToolSkipRequested: skip,
        tools: [
          gk.Tool<Map<String, dynamic>, Map<String, dynamic>>(
            name: toolName,
            description: '查阅',
            fn: (input, ctx) async {
              final query =
                  ((input['args'] as List).single as Map)['q'] as String;
              calls.add(query);
              return gk.ToolResult.response(
                onTool?.call(query, calls.length) ??
                    const <String, dynamic>{'ok': true},
              );
            },
          ),
        ],
      );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void _guardrailTests() {
  const small = AiBudgetConfig(contextWindow: 2000, maxOutputTokens: 200);
  test('seven distinct tool turns followed by an ordinary answer', () async {
    final script = _GuardrailScript([
      for (var i = 0; i < 7; i++) ['q$i'],
    ]);
    final result = await script.run();
    expect(kAgentSafetyMaxTurns, 30);
    expect(result.guardrailStopReason, isNull);
    expect(script.calls, hasLength(7));
    expect(script.requests, hasLength(8));
    expect(script.requests.last.tools, isNotEmpty);
    expect(result.text, '成稿');
  });

  test(
    'exact 75% hints only on a copy of tool output, no extra roles',
    () async {
      const original = <String, dynamic>{'ok': true};
      for (final length in [1184, 1185]) {
        final script = _GuardrailScript([
          ['a'],
        ], onTool: (_, _) => original);
        // 1600 usable, 1200 soft. System + framing = 12, {"ok":true} = 3 tokens.
        final result = await script.run(prompt: '查' * length, budget: small);
        expect(result.guardrailStopReason, isNull);
        expect(
          script.outputs.single['_guardrail_hint'],
          length == 1185 ? contains('75%') : isNull,
        );
        expect(script.requests.last.messages.map((m) => m.role), [
          gk.Role.system,
          gk.Role.user,
          gk.Role.model,
          gk.Role.tool,
        ]);
      }
      expect(original, isNot(contains('_guardrail_hint')));
    },
  );

  test(
    'mid-turn tool output crossing 75% hints immediately without one-turn lag',
    () async {
      final script = _GuardrailScript([
        ['big'],
      ], onTool: (_, _) => {'text': '文' * 450});
      // Initial prompt (~812 / 1600 = 51%) is well below 75%; tool payload pushes
      // projected input to ~1266 / 1600 (~79%) so the very next model turn sees the hint.
      final result = await script.run(prompt: '查' * 800, budget: small);
      expect(result.guardrailStopReason, isNull);
      expect(script.requests, hasLength(2));
      expect(script.outputs.single['_guardrail_hint'], contains('79%'));
    },
  );

  test(
    '88% never blocks turn zero, then synthesizes once with history',
    () async {
      final script = _GuardrailScript([
        ['a'],
        ['b'],
      ]);
      final result = await script.run(prompt: '查' * 1396, budget: small);
      expect(script.calls, ['a']);
      expect(script.requests, hasLength(2));
      expect(script.requests.first.tools, isNotEmpty);
      expect(script.requests.last.tools ?? [], isEmpty);
      expect(script.requests.last.config?['stageLabel'], '上下文上限收尾汇总');
      expect(script.outputs.single['_guardrail_hint'], contains('88%'));
      expect(result.text, '成稿');
      expect(
        result.guardrailStopReason,
        AgentGuardrailStopReason.contextWatermark,
      );
      expect(result.ledger.steps.last.title, contains('上下文接近上限'));
      expect(
        script.ledger.records.single.promptTokens,
        result.usage.promptTokens,
      );
    },
  );

  test(
    'reported input plus fresh tool payload crosses hard watermark',
    () async {
      final script = _GuardrailScript(
        [
          ['a'],
          ['b'],
        ],
        reportedInput: 1300,
        onTool: (_, _) => {'text': '文' * 110},
      );
      final result = await script.run(budget: small);
      expect(script.calls, ['a']);
      expect(
        result.guardrailStopReason,
        AgentGuardrailStopReason.contextWatermark,
      );
      expect(script.outputs.single['text'], '文' * 110);
      expect(result.usage.promptTokens, 2600);
    },
  );

  test(
    'nested key order and whitespace normalize, one strike can recover',
    () async {
      final script = _GuardrailScript([
        ['one two'],
        ['  one\n  two '],
        ['other'],
      ]);
      final result = await script.run();
      expect(script.calls, ['one two', 'other']);
      expect(script.outputs[1]['loop_detected'], true);
      expect(result.ledger.steps[1].status, AiStepStatus.skipped);
      expect(script.trace.snapshot.spans[1].status, 'skipped');
      expect(result.guardrailStopReason, isNull);
    },
  );

  test(
    'partial vision evidence allows one retry while complete batches stay deduplicated',
    () async {
      for (final partial in [true, false]) {
        final script = _GuardrailScript(
          [
            ['pair'],
            ['pair'],
            ['pair'],
          ],
          toolName: 'view_image',
          onTool: (_, attempt) => {
            'ok': true,
            'partial': partial && attempt == 1,
          },
        );
        await script.run();
        expect(script.calls, hasLength(partial ? 2 : 1));
        expect(script.outputs.last['loop_detected'], true);
      }
    },
  );

  test('two strikes on one or different signatures synthesize once', () async {
    for (final queries in [
      ['a', 'a', 'a'],
      ['a', 'a', 'b', 'b'],
    ]) {
      final script = _GuardrailScript([
        for (final query in queries) [query],
        ['unused'],
      ]);
      final result = await script.run();
      expect(script.calls, queries.toSet().toList());
      expect(
        script.outputs.where((m) => m['loop_detected'] == true),
        hasLength(2),
      );
      expect(script.requests.last.tools ?? [], isEmpty);
      expect(script.requests.last.config?['stageLabel'], '防循环收尾汇总');
      expect(result.ledger.steps.last.title, contains('检测到重复查阅'));
      expect(result.guardrailStopReason, AgentGuardrailStopReason.doomLoop);
    }
  });

  test(
    'TLS retry and one success in a mixed batch reset no-progress',
    () async {
      final script = _GuardrailScript(
        [
          ['a'],
          ['a', 'b'],
          ['c'],
          ['d'],
        ],
        onTool: (_, attempt) {
          if (attempt == 1) throw const HandshakeException('TLS');
          return {'ok': attempt == 2};
        },
      );
      final result = await script.run();
      expect(script.calls, ['a', 'a', 'b', 'c', 'd']);
      expect(script.outputs.first['ok'], false);
      expect(script.outputs[1]['ok'], true);
      expect(result.guardrailStopReason, isNull);
    },
  );

  test(
    'no-progress counts whole rounds, blocks a third failed attempt',
    () async {
      for (final same in [false, true]) {
        final script = _GuardrailScript([
          for (var i = 0; i < 4; i++)
            if (same) ['a'] else ['a$i', 'b$i'],
        ], onTool: (_, _) => {'ok': false});
        final result = await script.run();
        expect(script.calls, hasLength(same ? 2 : 6));
        if (same) expect(script.outputs.last['loop_detected'], true);
        expect(script.requests, hasLength(4));
        expect(script.requests.last.tools ?? [], isEmpty);
        expect(result.guardrailStopReason, AgentGuardrailStopReason.doomLoop);
      }
    },
  );

  test(
    'user skips are not progress and never hit the underlying tool',
    () async {
      final script = _GuardrailScript([
        ['a'],
        ['b'],
        ['c'],
      ]);
      final result = await script.run(skip: (_) => true);
      expect(script.calls, isEmpty);
      expect(result.guardrailStopReason, AgentGuardrailStopReason.doomLoop);
    },
  );

  test('old signatures expire after eight intervening calls', () async {
    final script = _GuardrailScript([
      ['a'],
      [for (var i = 0; i < 8; i++) 'b$i'],
      ['a'],
    ]);
    expect((await script.run()).guardrailStopReason, isNull);
    expect(script.calls, hasLength(10));
  });

  test('cancellation takes precedence over pending loop synthesis', () async {
    late final _GuardrailScript script;
    script = _GuardrailScript(
      [
        ['a'],
        ['a'],
        ['a', 'cancel'],
      ],
      onTool: (query, _) {
        if (query == 'cancel') script.token.cancel();
        return {'ok': true};
      },
    );
    await expectLater(script.run(), throwsA(isA<LlmCancelledException>()));
    expect(script.requests, hasLength(3));
    expect(script.requests.every((r) => r.tools?.isNotEmpty == true), true);
  });

  test(
    'forum NetworkException, RateLimitedException and http ClientException recover while AuthRequiredException rethrows',
    () async {
      for (final (err, expectedMsg) in [
        (const NetworkException('4d4y reset'), '网络请求失败'),
        (const RateLimitedException(), '请求过于频繁'),
        (http.ClientException('connection closed'), '网络请求失败'),
      ]) {
        final script = _GuardrailScript(
          [
            ['retry_me'],
            ['retry_me'],
          ],
          onTool: (_, attempt) {
            if (attempt == 1) throw err;
            return {'ok': true};
          },
        );
        final result = await script.run();
        expect(script.calls, ['retry_me', 'retry_me']);
        expect(script.outputs.first['ok'], isFalse);
        expect(script.outputs.first['error'], contains(expectedMsg));
        expect(script.outputs[1]['ok'], isTrue);
        expect(result.guardrailStopReason, isNull);
      }

      final authScript = _GuardrailScript([
        ['need_auth'],
      ], onTool: (_, _) => throw const AuthRequiredException());
      await expectLater(authScript.run(), throwsA(isA<LlmOtherException>()));
    },
  );
}

void main() {
  group('Agent guardrails', _guardrailTests);
  group('Genkit OpenAiCompatibleProvider & Middleware', () {
    late HttpServer server;
    late String baseUrl;
    late Future<void> Function(HttpRequest request) handler;

    setUp(() async {
      handler = (req) async {
        req.response.statusCode = 404;
        await req.response.close();
      };
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      baseUrl = 'http://${server.address.host}:${server.port}/v1';
      server.listen((req) => handler(req));
    });

    tearDown(() async {
      await server.close(force: true);
    });

    test(
      'multi-turn streaming tool calling accumulates usage across turns, replays DeepSeek reasoning_content, and emits Live Step Ledger',
      () async {
        final receivedBodies = <Map<String, dynamic>>[];
        var turn = 0;

        handler = (req) async {
          final body =
              jsonDecode(await utf8.decodeStream(req)) as Map<String, dynamic>;
          receivedBodies.add(body);
          turn++;
          req.response.headers.contentType = ContentType(
            'text',
            'event-stream',
            charset: 'utf-8',
          );
          if (turn == 1) {
            // Turn 1: stream reasoning_content + incremental tool_calls
            req.response.write(
              'data: ${jsonEncode(<String, Object?>{
                'id': 'c1',
                'object': 'chat.completion.chunk',
                'choices': [
                  {
                    'index': 0,
                    'delta': {
                      'reasoning_content': '先查历史成交价',
                      'tool_calls': [
                        {
                          'index': 0,
                          'id': 'call_1',
                          'type': 'function',
                          'function': {'name': 'sh', 'arguments': '{"command":'},
                        },
                      ],
                    },
                  },
                ],
              })}\n\n',
            );
            req.response.write(
              'data: ${jsonEncode(<String, Object?>{
                'id': 'c1',
                'object': 'chat.completion.chunk',
                'choices': [
                  {
                    'index': 0,
                    'delta': {
                      'tool_calls': [
                        {
                          'index': 0,
                          'function': {'arguments': '"cat /threads/t1/op.md"}'},
                        },
                      ],
                    },
                    'finish_reason': 'tool_calls',
                  },
                ],
                'usage': {'prompt_tokens': 100, 'completion_tokens': 30, 'total_tokens': 130},
              })}\n\n',
            );
            req.response.write('data: [DONE]\n\n');
            await req.response.close();
          } else {
            // Turn 2: stream final answer using tool result
            req.response.write(
              'data: ${jsonEncode(<String, Object?>{
                'id': 'c2',
                'object': 'chat.completion.chunk',
                'choices': [
                  {
                    'index': 0,
                    'delta': {'content': '近期已出成交价约 ¥11500 [T1]。'},
                    'finish_reason': 'stop',
                  },
                ],
                'usage': {'prompt_tokens': 220, 'completion_tokens': 45, 'total_tokens': 265},
              })}\n\n',
            );
            req.response.write('data: [DONE]\n\n');
            await req.response.close();
          }
        };

        final provider = OpenAiCompatibleProvider(
          apiKey: 'sk-secret',
          baseUrl: baseUrl,
          model: 'deepseek-reasoner',
          id: 'deepseek',
          apiMode: LlmApiMode.chatCompletions,
        );
        addTearDown(provider.close);

        final ledger = _MemUsageLedger();
        final collector = AiCitationCollector();
        final cancelToken = LlmCancelToken();
        final snapshots = <AiStepLedgerSnapshot>[];
        final ledgerCtrl = AiStepLedgerController(onSnapshot: snapshots.add);

        final toolset = DejavuVfsToolset(
          forum: _FakeAgentForum(),
          citations: collector,
          cancelToken: cancelToken,
        );

        final deltas = <String>[];
        final runner = GenkitAgentRunner(
          provider: provider,
          usageLedger: ledger,
          modelName: 'deepseek-reasoner',
          clock: () => DateTime.utc(2026, 12, 1),
        );

        final res = await runner.run(
          siteId: '4d4y',
          feature: AiFeature.threadQa,
          systemPrompt: '你是论坛助手',
          messages: const <LlmMessage>[LlmMessage.user('A7C2 二手什么价？')],
          tools: toolset.buildTools(webEnabled: false),
          citationCollector: collector,
          ledgerController: ledgerCtrl,
          cancelToken: cancelToken,
          onTextDelta: deltas.add,
        );

        expect(res.text, contains('¥11500'));
        expect(deltas.join(), contains('¥11500'));
        // Usage accumulated across BOTH turns: (100+220)=320 prompt, (30+45)=75 completion.
        expect(res.usage.promptTokens, 320);
        expect(res.usage.completionTokens, 75);
        expect(ledger.records.single.totalTokens, 395);

        // Verify DeepSeek reasoning_content replay in turn 2 assistant message!
        expect(receivedBodies.length, 2);
        final turn2Msgs = receivedBodies[1]['messages'] as List<dynamic>;
        final assistantMsg = turn2Msgs.cast<Map<String, dynamic>>().firstWhere(
          (m) => m['role'] == 'assistant',
        );
        expect(assistantMsg['reasoning_content'], '先查历史成交价');

        // Verify tool message & citations & ledger steps
        final toolMsg = turn2Msgs.cast<Map<String, dynamic>>().firstWhere(
          (m) => m['role'] == 'tool',
        );
        expect(toolMsg['tool_call_id'], 'call_1');
        expect(res.citations.any((c) => c.key == 'T1'), isTrue);
        expect(snapshots.last.steps.any((s) => s.toolName == 'sh'), isTrue);
        expect(snapshots.last.phase, AiRunPhase.completed);
        expect(snapshots.last.buildReceiptSummary(), contains('1 次 VFS 查阅'));
      },
    );

    test(
      'gracefully falls back without tools when endpoint returns 400 tools unsupported',
      () async {
        final seenToolsCounts = <int>[];
        handler = (req) async {
          final body =
              jsonDecode(await utf8.decodeStream(req)) as Map<String, dynamic>;
          final tools = body['tools'] as List?;
          seenToolsCounts.add(tools?.length ?? 0);
          if (tools != null && tools.isNotEmpty) {
            req.response.statusCode = 400;
            req.response.headers.contentType = ContentType.json;
            req.response.write(
              jsonEncode({
                'error': {'message': 'Model does not support tools'},
              }),
            );
            await req.response.close();
            return;
          }
          req.response.headers.contentType = ContentType(
            'text',
            'event-stream',
            charset: 'utf-8',
          );
          req.response.write(
            'data: ${jsonEncode({
              'id': 'c1',
              'choices': [
                {
                  'index': 0,
                  'delta': {'content': '降级标准生成成功'},
                  'finish_reason': 'stop',
                },
              ],
              'usage': {'prompt_tokens': 50, 'completion_tokens': 10, 'total_tokens': 60},
            })}\n\n',
          );
          req.response.write('data: [DONE]\n\n');
          await req.response.close();
        };

        final provider = OpenAiCompatibleProvider(
          apiKey: 'sk-test',
          baseUrl: baseUrl,
          model: 'legacy-model',
          apiMode: LlmApiMode.chatCompletions,
        );
        addTearDown(provider.close);

        final toolset = DejavuVfsToolset(
          forum: _FakeAgentForum(),
          citations: AiCitationCollector(),
          cancelToken: LlmCancelToken(),
        );
        final res =
            await GenkitAgentRunner(
              provider: provider,
              usageLedger: _MemUsageLedger(),
              modelName: 'legacy-model',
            ).run(
              siteId: '4d4y',
              feature: AiFeature.threadQa,
              systemPrompt: 'sys',
              messages: const [LlmMessage.user('hi')],
              tools: [toolset.shTool()],
              onTextDelta: (_) {},
            );

        expect(seenToolsCounts, [1, 0]);
        expect(res.fellBackWithoutTools, isTrue);
        expect(res.text, '降级标准生成成功');
      },
    );

    test(
      'Genkit cooperative cancel disconnects active HTTP stream immediately',
      () async {
        final streamClosed = Completer<void>();
        handler = (req) async {
          req.response.bufferOutput = false;
          req.response.headers.contentType = ContentType(
            'text',
            'event-stream',
            charset: 'utf-8',
          );
          req.response.write(
            'data: ${jsonEncode({
              'id': 'c1',
              'choices': [
                {
                  'index': 0,
                  'delta': {'content': '首字'},
                },
              ],
            })}\n\n',
          );
          await req.response.flush();
          await Future<void>.delayed(const Duration(seconds: 5));
          try {
            await req.response.close();
          } catch (_) {}
          if (!streamClosed.isCompleted) streamClosed.complete();
        };

        final provider = OpenAiCompatibleProvider(
          apiKey: 'sk-test',
          baseUrl: baseUrl,
          model: 'm',
        );
        addTearDown(provider.close);

        final cancelToken = LlmCancelToken();
        final watch = Stopwatch()..start();
        await expectLater(
          () =>
              GenkitAgentRunner(
                provider: provider,
                usageLedger: _MemUsageLedger(),
                modelName: 'm',
              ).run(
                siteId: '4d4y',
                feature: AiFeature.threadQa,
                systemPrompt: 'sys',
                messages: const [LlmMessage.user('hi')],
                cancelToken: cancelToken,
                onTextDelta: (_) => cancelToken.cancel(),
              ),
          throwsA(isA<LlmCancelledException>()),
        );
        expect(watch.elapsedMilliseconds, lessThan(1500));
      },
    );
  });

  group('Hybrid Web Search Policy, Tier 1, Tier 2 Waterfall & Tier 3 fetch_url', () {
    test(
      'Tier 1 vendor detection respects strict boundaries and extracts citations',
      () {
        expect(
          detectNativeWebSearchVendor(
            'https://dashscope.aliyuncs.com/compatible-mode/v1',
          ),
          NativeWebSearchVendor.dashscope,
        );
        expect(
          detectNativeWebSearchVendor('https://api.openai.com/v1'),
          NativeWebSearchVendor.openai,
        );
        expect(
          detectNativeWebSearchVendor('https://openrouter.ai/api/v1'),
          NativeWebSearchVendor.openrouter,
        );
        expect(
          detectNativeWebSearchVendor('https://api.perplexity.ai'),
          NativeWebSearchVendor.perplexity,
        );
        expect(
          detectNativeWebSearchVendor('https://api.x.ai/v1'),
          NativeWebSearchVendor.xai,
        );
        // Strict boundary: never send vendor fields to DeepSeek/Ollama/custom
        expect(
          detectNativeWebSearchVendor('https://api.deepseek.com'),
          NativeWebSearchVendor.none,
        );
        expect(
          detectNativeWebSearchVendor('http://localhost:11434/v1'),
          NativeWebSearchVendor.none,
        );
        expect(
          detectNativeWebSearchVendor('https://my-proxy.example.com/v1'),
          NativeWebSearchVendor.none,
        );

        final dsBody = <String, dynamic>{'model': 'qwen-plus'};
        decorateNativeWebSearchBody(dsBody, NativeWebSearchVendor.dashscope);
        expect(dsBody['enable_search'], isTrue);
        expect((dsBody['search_options'] as Map)['enable_citation'], isTrue);

        final orBody = <String, dynamic>{'model': 'openai/gpt-4o'};
        decorateNativeWebSearchBody(orBody, NativeWebSearchVendor.openrouter);
        expect((orBody['plugins'] as List).first, {
          'id': 'web',
          'max_results': 5,
        });

        final collector = AiCitationCollector();
        extractNativeWebCitations(<String, dynamic>{
          'search_info': {
            'search_results': [
              {
                'url': 'https://www.dpreview.com/news/1',
                'title': 'DPReview News',
                'snippet': 'Camera test',
              },
            ],
          },
          'citations': ['https://example.org/spec'],
          'choices': [
            {
              'message': {
                'annotations': [
                  {
                    'url_citation': {
                      'url': 'https://docs.flutter.dev/',
                      'title': 'Flutter Docs',
                      'content': 'UI toolkit',
                    },
                  },
                ],
              },
            },
          ],
        }, collector);
        expect(collector.sources.length, 3);
        expect(collector.sources.map((s) => s.key), ['W1', 'W2', 'W3']);

        expect(
          describeActiveWebSearchEngine(
            config: const AiWebSearchConfig(mode: AiWebSearchMode.auto),
            baseUrl: 'https://dashscope.aliyuncs.com/compatible-mode/v1',
          ),
          contains('通义原生联网'),
        );
        expect(
          describeActiveWebSearchEngine(
            config: const AiWebSearchConfig(mode: AiWebSearchMode.clientOnly),
            baseUrl: 'https://openrouter.ai/api/v1',
          ),
          contains('端侧免 Key'),
        );
      },
    );

    test(
      'Tier 2 waterfall short-circuits on 403/429/CAPTCHA and falls through to Wikipedia',
      () async {
        final visitedHosts = <String>[];
        final mockClient = MockClient((req) async {
          visitedHosts.add(req.url.host);
          if (req.url.host == 'searx.local') {
            return http.Response('rate limited', 429);
          }
          if (req.url.host == 'www.bing.com') {
            return http.Response(
              '<html><body>Please verify you are human cf-turnstile</body></html>',
              200,
            );
          }
          if (req.url.host == 'lite.duckduckgo.com') {
            return http.Response('forbidden', 403);
          }
          if (req.url.host == 'zh.wikipedia.org') {
            return http.Response(
              jsonEncode({
                'query': {
                  'search': [
                    {
                      'title': '索尼 α7C II',
                      'snippet':
                          '索尼推出的<span class="searchmatch">全画幅</span>微单相机',
                    },
                  ],
                },
              }),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }
          return http.Response('not found', 404);
        });

        final engine = ClientWebSearchEngine(
          clientFactory: () => mockClient,
          useIsolateParsing: false,
        );
        final resp = await engine.search(
          '索尼 A7C2 参数',
          config: const AiWebSearchConfig(
            mode: AiWebSearchMode.clientOnly,
            searxngUrl: 'https://searx.local',
          ),
        );
        expect(visitedHosts, [
          'searx.local',
          'www.bing.com',
          'lite.duckduckgo.com',
          'zh.wikipedia.org',
        ]);
        expect(resp.usedSource, 'Wikipedia');
        expect(resp.hits.single.title, '索尼 α7C II');
        expect(resp.hits.single.snippet, isNot(contains('<span')));
        expect(resp.notes.any((n) => n.contains('人机校验')), isTrue);
      },
    );

    test('Bing redirect unwrapping and DuckDuckGo Lite parsing work cleanly', () {
      final target = 'https://www.dpreview.com/reviews/sony-a7c-ii';
      final encoded = base64Url.encode(utf8.encode(target)).replaceAll('=', '');
      final bingHtml =
          '<ul><li class="b_algo"><h2><a href="https://www.bing.com/ck/a?u=a1$encoded">Sony A7C II Review</a></h2>'
          '<div class="b_caption"><p>Compact full-frame camera review.</p></div></li></ul>';
      final bingHits = parseBingSearchHtml(bingHtml, 5);
      expect(bingHits.single.url, target);
      expect(bingHits.single.domain, 'dpreview.com');

      final ddgHtml =
          '<table><tr><td><a class="result-link" href="//duckduckgo.com/l/?uddg=${Uri.encodeComponent(target)}">Sony A7C II</a></td></tr>'
          '<tr><td class="result-snippet">Detailed specs and review</td></tr></table>';
      final ddgHits = parseDuckDuckGoLiteHtml(ddgHtml, 5);
      expect(ddgHits.single.url, target);
      expect(ddgHits.single.snippet, contains('Detailed specs'));
    });

    test(
      'Tier 3 fetch_url blocks SSRF, decodes GBK, handles GitHub API and optional r.jina.ai',
      () async {
        final gbkHtml =
            '<html><head><meta charset="gbk"><title>中文GBK页面</title></head>'
            '<body><script>evil()</script><article>${'这是中文GBK测试正文内容。' * 15}</article></body></html>';
        final gbkBytes = const GbkCodec().encode(gbkHtml);

        var jinaCalled = false;
        final mockClient = MockClient((req) async {
          if (req.url.host == 'gbk.example.com') {
            return http.Response.bytes(
              gbkBytes,
              200,
              headers: {'content-type': 'text/html; charset=gbk'},
            );
          }
          if (req.url.host == 'api.github.com' &&
              req.url.path == '/repos/flutter/flutter') {
            return http.Response(
              jsonEncode({
                'full_name': 'flutter/flutter',
                'description': 'Flutter UI toolkit',
                'stargazers_count': 170000,
                'language': 'Dart',
              }),
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          if (req.url.host == 'spa.example.com') {
            return http.Response(
              '<html><body><div id="root"></div></body></html>',
              200,
            );
          }
          if (req.url.host == 'r.jina.ai') {
            jinaCalled = true;
            return http.Response('Rendered SPA content from Jina Reader', 200);
          }
          return http.Response('not found', 404);
        });

        final fetcher = ExternalUrlFetcher(
          clientFactory: () => mockClient,
          dnsLookup: (host) async => [InternetAddress('93.184.216.34')],
          useIsolateParsing: false,
        );

        // SSRF checks
        for (final blocked in const [
          'http://127.0.0.1/admin',
          'http://10.0.0.1/secret',
          'http://172.16.5.1/internal',
          'http://192.168.1.1/router',
          'http://169.254.169.254/latest/meta-data',
          'http://[::1]/local',
          'http://[fc00::1]/ula',
          'http://[fe80::1]/link',
          'file:///etc/passwd',
        ]) {
          final res = await fetcher.fetch(blocked);
          expect(res.ok, isFalse, reason: 'should block $blocked');
        }

        // GBK decoding + boilerplate stripping
        final gbkRes = await fetcher.fetch('https://gbk.example.com/post.html');
        expect(gbkRes.ok, isTrue);
        expect(gbkRes.title, '中文GBK页面');
        expect(gbkRes.content, contains('中文GBK测试正文内容'));
        expect(gbkRes.content, isNot(contains('evil()')));

        // GitHub repo API fast-path
        final ghRes = await fetcher.fetch('https://github.com/flutter/flutter');
        expect(ghRes.ok, isTrue);
        expect(ghRes.via, 'GitHub 公开 API');
        expect(ghRes.content, contains('170000'));

        // SPA page: r.jina.ai OFF by default
        final spaOff = await fetcher.fetch('https://spa.example.com/app');
        expect(spaOff.ok, isFalse);
        expect(jinaCalled, isFalse);

        // SPA page: r.jina.ai ON
        final spaOn = await fetcher.fetch(
          'https://spa.example.com/app',
          allowJinaReader: true,
        );
        expect(spaOn.ok, isTrue);
        expect(jinaCalled, isTrue);
        expect(spaOn.via, 'r.jina.ai 辅助读取');
      },
    );

    test(
      'VFS tools execute and respect web_search six-success session cap',
      () async {
        final collector = AiCitationCollector();
        final cancelToken = LlmCancelToken();
        final mockWeb = _FlakyWebSearchEngine(
          clientFactory: () => MockClient(
            (req) async => http.Response(
              jsonEncode({
                'results': [
                  {
                    'title': 'Result',
                    'url':
                        'https://example.com/${req.url.queryParameters['q']}',
                    'content': 'Snippet text',
                  },
                ],
              }),
              200,
            ),
          ),
          useIsolateParsing: false,
        );
        final mockFetch = ExternalUrlFetcher(
          clientFactory: () => MockClient(
            (_) async => http.Response.bytes(
              utf8.encode(
                '<html><head><title>Doc</title></head><body><article>${'正文内容' * 40}</article></body></html>',
              ),
              200,
              headers: {'content-type': 'text/html; charset=utf-8'},
            ),
          ),
          dnsLookup: (_) async => [InternetAddress('93.184.216.34')],
          useIsolateParsing: false,
        );

        final toolset = DejavuVfsToolset(
          forum: _FakeAgentForum(),
          citations: collector,
          cancelToken: cancelToken,
          focus: const ForumVfsFocus(currentThreadId: 't100'),
          webSearchConfig: const AiWebSearchConfig(
            mode: AiWebSearchMode.clientOnly,
            searxngUrl: 'https://searx.example.com',
          ),
          webSearchEngine: mockWeb,
          urlFetcher: mockFetch,
        );

        final all = toolset.allTools();
        expect(all.length, 5);

        final syncOut = (await toolset.forumSyncTool()({
          'action': 'fetch_thread',
          'thread_id': 't1',
          'mode': 'peek',
        })).output;
        expect(syncOut['ok'], isTrue);

        final opOut = (await toolset.shTool()({
          'command': 'cat /threads/t1/op.md',
        })).output;
        expect(opOut['ok'], isTrue);
        expect(opOut['stdout'], contains('cite: [T1]'));

        final grepFloorOut = (await toolset.shTool()({
          'command': 'grep -n 续航 /current/thread/posts.md',
        })).output;
        expect(grepFloorOut['ok'], isTrue);
        expect(grepFloorOut['stdout'], contains('续航'));

        final linksOut = (await toolset.shTool()({
          'command': 'cat /current/thread/links.tsv',
        })).output;
        expect(linksOut['ok'], isTrue);
        expect(linksOut['stdout'], contains('dpreview.com'));

        final boardOut = (await toolset.shTool()({
          'command': 'cat /boards/2/recent.tsv',
        })).output;
        expect(boardOut['ok'], isTrue);
        expect(boardOut['stdout'], contains('t200'));

        final fpOut = (await toolset.shTool()({
          'command': 'cat /me/footprints/2026-11-26.md',
        })).output;
        expect(fpOut['ok'], isTrue);
        expect(fpOut['stdout'], contains('7 分钟'));
        final fetchOut = (await toolset.fetchUrlTool()({
          'url': 'https://dpreview.com/a7c2',
        })).output;
        expect(fetchOut['ok'], isTrue);
        expect(fetchOut['citation_key'], '[W1]');

        final wsTool = toolset.webSearchTool();
        expect(wsTool.description, contains('上限 6 次调用'));
        await expectLater(
          wsTool({'query': 'q1'}),
          throwsA(isA<HandshakeException>()),
        );
        for (var i = 1; i <= 6; i++) {
          final r = (await wsTool({'query': 'q$i'})).output;
          expect((r['results'] as List).length, 1);
        }
        final cappedRes = (await wsTool({'query': 'q7'})).output;
        expect(cappedRes['ok'], isFalse);
        expect(cappedRes['warning'], contains('6 次上限'));
        expect(cappedRes['summary'], contains('6 次'));
        expect(mockWeb.attempts, 7);

        // Serialization round-trip for AiCitationSource & AiStepEntry
        final citeJson = collector.sources.first.toJson();
        expect(
          AiCitationSource.fromJson(citeJson).key,
          collector.sources.first.key,
        );
        const stepEntry = AiStepEntry(
          id: 's1',
          phase: AiRunPhase.tooling,
          title: '查证外链',
          status: AiStepStatus.done,
          toolName: 'fetch_url',
          detail: '已提取',
          durationMs: 120,
          artifacts: <String>['dpreview.com'],
        );
        expect(AiStepEntry.fromJson(stepEntry.toJson()).toolName, 'fetch_url');
        expect(
          const AiStepLedgerSnapshot(
            phase: AiRunPhase.completed,
            steps: <AiStepEntry>[stepEntry],
            elapsedMs: 2400,
          ).buildReceiptSummary(),
          contains('1 处外链'),
        );
        expect(
          const AiStepLedgerSnapshot(
            phase: AiRunPhase.completed,
            steps: <AiStepEntry>[stepEntry],
            elapsedMs: 2400,
            effortLabel: '深度',
          ).buildReceiptSummary(),
          allOf(contains('1 处外链'), contains('思考：深度')),
        );
        expect(LlmReasoningEffort.auto.explicitReceiptTag, isNull);
        expect(LlmReasoningEffort.high.explicitReceiptTag, '思考：深度');
        for (final name in const <String>[
          'sql',
          'sh',
          'forum_sync',
          'web_search',
          'fetch_url',
          'unknown',
        ]) {
          expect(
            defaultToolStartMeta(name, {
              'query': 'SELECT 1',
              'command': 'ls /',
              'action': 'fetch_thread',
              'url': 'https://a.com',
            }).runningTitle,
            isNotEmpty,
          );
          expect(
            defaultToolDoneMeta(name, null, {'skipped': true}).skipped,
            isTrue,
          );
        }
      },
    );

    test(
      'Genkit agent handles tool skipping, non-streaming mode, max_tokens fallback, and ThreadQaService agent path',
      () async {
        var rejectMaxTokens = true;
        var callCount = 0;
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => server.close(force: true));
        server.listen((req) async {
          final body =
              jsonDecode(await utf8.decodeStream(req)) as Map<String, dynamic>;
          callCount++;
          if (rejectMaxTokens && body.containsKey('max_tokens')) {
            rejectMaxTokens = false;
            req.response.statusCode = 400;
            req.response.headers.contentType = ContentType.json;
            req.response.write(
              jsonEncode({
                'error': {
                  'message':
                      "Unsupported parameter: 'max_tokens' is not supported with this model. Use 'max_completion_tokens' instead.",
                },
              }),
            );
            await req.response.close();
            return;
          }
          final isStream = body['stream'] == true;
          if (callCount == 2) {
            if (isStream) {
              req.response.headers.set(
                'content-type',
                'text/event-stream; charset=utf-8',
              );
              req.response.write(
                'data: ${jsonEncode({
                  'id': 'c1',
                  'object': 'chat.completion.chunk',
                  'model': 'm',
                  'choices': [
                    {
                      'index': 0,
                      'delta': {
                        'role': 'assistant',
                        'tool_calls': [
                          {
                            'index': 0,
                            'id': 'call_skip',
                            'type': 'function',
                            'function': {'name': 'forum_sync', 'arguments': '{"action":"fetch_thread","thread_id":"t1"}'},
                          },
                        ],
                      },
                      'finish_reason': null,
                    },
                  ],
                })}\n\n',
              );
              req.response.write(
                'data: ${jsonEncode({
                  'id': 'c1',
                  'object': 'chat.completion.chunk',
                  'model': 'm',
                  'choices': [
                    {'index': 0, 'delta': <String, dynamic>{}, 'finish_reason': 'tool_calls'},
                  ],
                  'usage': {'prompt_tokens': 40, 'completion_tokens': 10, 'total_tokens': 50},
                })}\n\n',
              );
              req.response.write('data: [DONE]\n\n');
            } else {
              req.response.headers.contentType = ContentType.json;
              req.response.write(
                jsonEncode({
                  'id': 'c1',
                  'object': 'chat.completion',
                  'model': 'm',
                  'choices': [
                    {
                      'index': 0,
                      'message': {
                        'role': 'assistant',
                        'content': null,
                        'tool_calls': [
                          {
                            'id': 'call_skip',
                            'type': 'function',
                            'function': {
                              'name': 'forum_sync',
                              'arguments':
                                  '{"action":"fetch_thread","thread_id":"t1"}',
                            },
                          },
                        ],
                      },
                      'finish_reason': 'tool_calls',
                    },
                  ],
                  'usage': {
                    'prompt_tokens': 40,
                    'completion_tokens': 10,
                    'total_tokens': 50,
                  },
                }),
              );
            }
          } else {
            final answerText = '总结回答 [1]。\n$followupMarker\n- 追问一？';
            if (isStream) {
              req.response.headers.set(
                'content-type',
                'text/event-stream; charset=utf-8',
              );
              req.response.write(
                'data: ${jsonEncode({
                  'id': 'c2',
                  'object': 'chat.completion.chunk',
                  'model': 'm',
                  'choices': [
                    {
                      'index': 0,
                      'delta': {'role': 'assistant', 'content': answerText},
                      'finish_reason': null,
                    },
                  ],
                })}\n\n',
              );
              req.response.write(
                'data: ${jsonEncode({
                  'id': 'c2',
                  'object': 'chat.completion.chunk',
                  'model': 'm',
                  'choices': [
                    {'index': 0, 'delta': <String, dynamic>{}, 'finish_reason': 'stop'},
                  ],
                  'usage': {'prompt_tokens': 60, 'completion_tokens': 20, 'total_tokens': 80},
                })}\n\n',
              );
              req.response.write('data: [DONE]\n\n');
            } else {
              req.response.headers.contentType = ContentType.json;
              req.response.write(
                jsonEncode({
                  'id': 'c2',
                  'object': 'chat.completion',
                  'model': 'm',
                  'choices': [
                    {
                      'index': 0,
                      'message': {'role': 'assistant', 'content': answerText},
                      'finish_reason': 'stop',
                    },
                  ],
                  'usage': {
                    'prompt_tokens': 60,
                    'completion_tokens': 20,
                    'total_tokens': 80,
                  },
                }),
              );
            }
          }
          await req.response.close();
        });

        final provider = OpenAiCompatibleProvider(
          apiKey: 'sk-test',
          baseUrl: 'http://${server.address.host}:${server.port}/v1',
          model: 'm',
          apiMode: LlmApiMode.chatCompletions,
        );
        addTearDown(provider.close);

        final ledger = _MemUsageLedger();
        final steps = <AiStepLedgerSnapshot>[];
        final qa = ThreadQaService(
          provider: provider,
          usageLedger: ledger,
          model: 'm',
          agentForum: _FakeAgentForum(),
        );
        final res = await qa.ask(
          siteId: '4d4y',
          threadId: 't100',
          threadTitle: '相机讨论',
          posts: _FakeAgentForum().posts,
          question: '电池怎么样？',
          onStepLedger: steps.add,
          onToolSkipRequested: (name) => name == 'forum_sync',
        );
        expect(res.answer, contains('[1]'));
        expect(
          steps.last.steps.any((s) => s.status == AiStepStatus.skipped),
          isTrue,
        );
        expect(ledger.records.single.totalTokens, 130);

        // Also exercise non-streaming GenkitAgentRunner path directly.
        final nonStreamRunner = GenkitAgentRunner(
          provider: provider,
          usageLedger: ledger,
          modelName: 'm',
        );
        final nonStreamRes = await nonStreamRunner.run(
          siteId: '4d4y',
          feature: AiFeature.threadQa,
          systemPrompt: 'sys',
          messages: const [LlmMessage.user('hello')],
        );
        expect(nonStreamRes.text, contains('总结回答'));
      },
    );

    test('ThreadSummaryService agent path & budget guard', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((req) async {
        final body =
            jsonDecode(await utf8.decodeStream(req)) as Map<String, dynamic>;
        final isStream = body['stream'] == true;
        const text = '今日要点 [1] 参考 [T1]。';
        if (isStream) {
          req.response.headers.set(
            'content-type',
            'text/event-stream; charset=utf-8',
          );
          req.response.write(
            'data: ${jsonEncode({
              'id': 's1',
              'object': 'chat.completion.chunk',
              'model': 'm',
              'choices': [
                {
                  'index': 0,
                  'delta': {'role': 'assistant', 'content': text},
                  'finish_reason': null,
                },
              ],
            })}\n\n',
          );
          req.response.write(
            'data: ${jsonEncode({
              'id': 's1',
              'object': 'chat.completion.chunk',
              'model': 'm',
              'choices': [
                {'index': 0, 'delta': <String, dynamic>{}, 'finish_reason': 'stop'},
              ],
              'usage': {'prompt_tokens': 30, 'completion_tokens': 12, 'total_tokens': 42},
            })}\n\n',
          );
          req.response.write('data: [DONE]\n\n');
        } else {
          req.response.headers.contentType = ContentType.json;
          req.response.write(
            jsonEncode({
              'id': 's1',
              'object': 'chat.completion',
              'model': 'm',
              'choices': [
                {
                  'index': 0,
                  'message': {'role': 'assistant', 'content': text},
                  'finish_reason': 'stop',
                },
              ],
              'usage': {
                'prompt_tokens': 30,
                'completion_tokens': 12,
                'total_tokens': 42,
              },
            }),
          );
        }
        await req.response.close();
      });

      final provider = OpenAiCompatibleProvider(
        apiKey: 'sk-test',
        baseUrl: 'http://${server.address.host}:${server.port}/v1',
        model: 'm',
      );
      addTearDown(provider.close);
      final ledger = _MemUsageLedger();
      final forum = _FakeAgentForum();

      final summarySvc = ThreadSummaryService(
        provider: provider,
        summaryStore: _MemSummaryStore(),
        usageLedger: ledger,
        model: 'm',
        agentForum: forum,
      );
      final summarySteps = <AiStepLedgerSnapshot>[];
      final summary = await summarySvc.summarize(
        siteId: '4d4y',
        threadId: 't100',
        threadTitle: 'A7C2 出售',
        posts: forum.posts,
        mode: SummaryMode.trade,
        onStepLedger: summarySteps.add,
      );
      expect(summary.summary.summaryMd, contains('[1]'));
      expect(summarySteps.last.phase, AiRunPhase.completed);

      // Budget guard check in BudgetAndUsageMiddleware
      final tinyBudgetRunner = GenkitAgentRunner(
        provider: provider,
        usageLedger: ledger,
        modelName: 'm',
        budget: const AiBudgetConfig(dailyTokenLimit: 1, monthlyTokenLimit: 1),
      );
      await expectLater(
        () => tinyBudgetRunner.run(
          siteId: '4d4y',
          feature: AiFeature.threadQa,
          systemPrompt: 's',
          messages: const [LlmMessage.user('u')],
        ),
        throwsA(isA<LlmBudgetExceededException>()),
      );
    });
  });

  group('Responses API & reasoning_effort auto-negotiation', () {
    setUp(OpenAiCompatibleProvider.clearNegotiatedCapabilities);

    test(
      'auto-upgrades to /v1/responses on gpt-6.1-terra tools+reasoning 400, replays reasoning items, and caches negotiation across providers',
      () async {
        final recordedPaths = <String>[];
        final recordedBodies = <Map<String, dynamic>>[];
        var responsesTurn = 0;

        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => server.close(force: true));
        server.listen((req) async {
          final body =
              jsonDecode(await utf8.decodeStream(req)) as Map<String, dynamic>;
          recordedPaths.add(req.uri.path);
          recordedBodies.add(body);

          if (req.uri.path.endsWith('/chat/completions')) {
            req.response.statusCode = 400;
            req.response.headers.contentType = ContentType.json;
            req.response.write(
              jsonEncode({
                'error': {
                  'message':
                      "Function tools with reasoning_effort are not supported for gpt-6.1-terra in /v1/chat/completions. To use function tools, use /v1/responses or set reasoning_effort to 'none'.",
                },
              }),
            );
            await req.response.close();
            return;
          }

          // /v1/responses streaming SSE
          responsesTurn++;
          req.response.headers.set(
            'content-type',
            'text/event-stream; charset=utf-8',
          );
          if (responsesTurn == 1) {
            final reasoningItem = <String, dynamic>{
              'type': 'reasoning',
              'id': 'rs_1',
              'summary': [
                {'type': 'summary_text', 'text': 'Need to search floors.'},
              ],
            };
            final fcItem = <String, dynamic>{
              'type': 'function_call',
              'id': 'fc_1',
              'call_id': 'call_r1',
              'name': 'sh',
              'arguments': '{"command":"grep -n 续航 /current/thread/posts.md"}',
            };
            req.response.write(
              'event: response.output_item.done\ndata: ${jsonEncode({'type': 'response.output_item.done', 'output_index': 0, 'item': reasoningItem})}\n\n',
            );
            req.response.write(
              'event: response.output_item.done\ndata: ${jsonEncode({'type': 'response.output_item.done', 'output_index': 1, 'item': fcItem})}\n\n',
            );
            req.response.write(
              'event: response.completed\ndata: ${jsonEncode({
                'type': 'response.completed',
                'response': {
                  'id': 'resp_1',
                  'object': 'response',
                  'created_at': 1000,
                  'status': 'completed',
                  'output': [reasoningItem, fcItem],
                  'usage': {
                    'input_tokens': 120,
                    'output_tokens': 30,
                    'total_tokens': 150,
                    'input_tokens_details': {'cached_tokens': 20},
                  },
                },
              })}\n\n',
            );
          } else {
            final msgItem = <String, dynamic>{
              'type': 'message',
              'id': 'msg_2',
              'role': 'assistant',
              'content': [
                {
                  'type': 'output_text',
                  'text': '实测续航 600 张 [2]，详见官网 [W1]。',
                  'annotations': [
                    {
                      'type': 'url_citation',
                      'start_index': 0,
                      'end_index': 5,
                      'url': 'https://sony.example.com/a7c2',
                      'title': 'Sony A7C2 Specs',
                    },
                  ],
                },
              ],
            };
            req.response.write(
              'event: response.output_text.delta\ndata: ${jsonEncode({'type': 'response.output_text.delta', 'output_index': 0, 'content_index': 0, 'delta': '实测续航 600 张 [2]，详见官网 [W1]。'})}\n\n',
            );
            req.response.write(
              'event: response.output_item.done\ndata: ${jsonEncode({'type': 'response.output_item.done', 'output_index': 0, 'item': msgItem})}\n\n',
            );
            req.response.write(
              'event: response.completed\ndata: ${jsonEncode({
                'type': 'response.completed',
                'response': {
                  'id': 'resp_2',
                  'object': 'response',
                  'created_at': 1001,
                  'status': 'completed',
                  'output': [msgItem],
                  'usage': {'input_tokens': 200, 'output_tokens': 40, 'total_tokens': 240},
                },
              })}\n\n',
            );
          }
          await req.response.close();
        });

        final baseUrl = 'http://${server.address.host}:${server.port}/v1';
        final negotiated = <LlmResolvedProtocol>[];
        final provider = OpenAiCompatibleProvider(
          apiKey: 'sk-test',
          baseUrl: baseUrl,
          model: 'gpt-6.1-terra',
          apiMode: LlmApiMode.auto,
          reasoningEffort: LlmReasoningEffort.medium,
          onProtocolNegotiated: (_, _, protocol) => negotiated.add(protocol),
        );
        addTearDown(provider.close);

        final ledger = _MemUsageLedger();
        final collector = AiCitationCollector();
        final tools = DejavuVfsToolset(
          forum: _FakeAgentForum(),
          citations: collector,
          cancelToken: LlmCancelToken(),
          focus: const ForumVfsFocus(currentThreadId: 't100'),
        ).buildTools(webEnabled: false);
        final streamed = StringBuffer();
        final runner = GenkitAgentRunner(
          provider: provider,
          usageLedger: ledger,
          modelName: 'gpt-6.1-terra',
        );
        final res = await runner.run(
          siteId: '4d4y',
          feature: AiFeature.threadQa,
          systemPrompt: '你是严谨编辑',
          messages: const [LlmMessage.user('电池续航如何？')],
          tools: tools,
          citationCollector: collector,
          onTextDelta: streamed.write,
        );

        expect(res.text, contains('600 张'));
        expect(streamed.toString(), contains('600 张'));
        // Responses-first auto mode hits /v1/responses directly on the very first turn!
        expect(recordedPaths, ['/v1/responses', '/v1/responses']);
        expect(negotiated, [LlmResolvedProtocol.responses]);
        expect(provider.resolvedProtocol, LlmResolvedProtocol.responses);
        // Second /v1/responses turn should replay reasoning item + function_call + function_call_output.
        final secondInput = recordedBodies[1]['input'] as List;
        expect(
          secondInput.any((i) => (i as Map)['type'] == 'reasoning'),
          isTrue,
        );
        expect(
          secondInput.any((i) => (i as Map)['type'] == 'function_call_output'),
          isTrue,
        );
        expect(recordedBodies[0]['reasoning'], {'effort': 'medium'});
        // Usage accumulated across both turns (150 + 240 = 390) & url_citation captured.
        expect(ledger.records.single.totalTokens, 390);
        expect(
          collector.sources.any(
            (c) => c.url == 'https://sony.example.com/a7c2',
          ),
          isTrue,
        );

        // A brand new provider for the same (baseUrl, model) stays on /v1/responses directly.
        recordedPaths.clear();
        final provider2 = OpenAiCompatibleProvider(
          apiKey: 'sk-test',
          baseUrl: baseUrl,
          model: 'gpt-6.1-terra',
          apiMode: LlmApiMode.auto,
        );
        addTearDown(provider2.close);
        final runner2 = GenkitAgentRunner(
          provider: provider2,
          usageLedger: ledger,
          modelName: 'gpt-6.1-terra',
        );
        await runner2.run(
          siteId: '4d4y',
          feature: AiFeature.threadQa,
          systemPrompt: 'sys',
          messages: const [LlmMessage.user('hi')],
          tools: tools,
          onTextDelta: (_) {},
        );
        expect(recordedPaths, ['/v1/responses']);
      },
    );

    test(
      'falls back to Chat Completions reasoning_effort=none when gateway returns 404 on /v1/responses',
      () async {
        final seenEffort = <Object?>[];
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => server.close(force: true));
        server.listen((req) async {
          final body =
              jsonDecode(await utf8.decodeStream(req)) as Map<String, dynamic>;
          if (req.uri.path.endsWith('/responses')) {
            req.response.statusCode = 404;
            req.response.headers.contentType = ContentType.json;
            req.response.write(
              jsonEncode({
                'error': {'message': 'Unknown URL /v1/responses'},
              }),
            );
            await req.response.close();
            return;
          }
          seenEffort.add(body['reasoning_effort']);
          if (body['reasoning_effort'] != 'none') {
            req.response.statusCode = 400;
            req.response.headers.contentType = ContentType.json;
            req.response.write(
              jsonEncode({
                'error': {
                  'message':
                      "Function tools with reasoning_effort are not supported for gpt-6.1-terra in /v1/chat/completions. To use function tools, use /v1/responses or set reasoning_effort to 'none'.",
                },
              }),
            );
            await req.response.close();
            return;
          }
          req.response.headers.contentType = ContentType.json;
          req.response.write(
            jsonEncode({
              'id': 'c_ok',
              'object': 'chat.completion',
              'model': 'gpt-6.1-terra',
              'choices': [
                {
                  'index': 0,
                  'message': {'role': 'assistant', 'content': '已自动回退成功'},
                  'finish_reason': 'stop',
                },
              ],
              'usage': {
                'prompt_tokens': 20,
                'completion_tokens': 10,
                'total_tokens': 30,
              },
            }),
          );
          await req.response.close();
        });

        final provider = OpenAiCompatibleProvider(
          apiKey: 'sk-test',
          baseUrl: 'http://${server.address.host}:${server.port}/v1',
          model: 'gpt-6.1-terra',
          apiMode: LlmApiMode.auto,
        );
        addTearDown(provider.close);

        final tools = DejavuVfsToolset(
          forum: _FakeAgentForum(),
          citations: AiCitationCollector(),
          cancelToken: LlmCancelToken(),
        ).buildTools(webEnabled: false);
        final runner = GenkitAgentRunner(
          provider: provider,
          usageLedger: _MemUsageLedger(),
          modelName: 'gpt-6.1-terra',
        );
        final res = await runner.run(
          siteId: '4d4y',
          feature: AiFeature.threadQa,
          systemPrompt: 'sys',
          messages: const [LlmMessage.user('hi')],
          tools: tools,
        );
        expect(res.text, '已自动回退成功');
        expect(seenEffort, [null, 'none']);
      },
    );

    test(
      'explicit LlmApiMode.responses supports direct chat, stream, incomplete max_output_tokens, and omits unsupported reasoning_effort',
      () async {
        var mode = 'chat';
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => server.close(force: true));
        server.listen((req) async {
          final body =
              jsonDecode(await utf8.decodeStream(req)) as Map<String, dynamic>;
          if (mode == 'reject_reasoning' &&
              body.containsKey('reasoning_effort')) {
            req.response.statusCode = 400;
            req.response.headers.contentType = ContentType.json;
            req.response.write(
              jsonEncode({
                'error': {
                  'message': "Unsupported parameter: 'reasoning_effort'",
                },
              }),
            );
            await req.response.close();
            return;
          }
          if (req.uri.path.endsWith('/responses')) {
            if (body['stream'] == true) {
              req.response.headers.set(
                'content-type',
                'text/event-stream; charset=utf-8',
              );
              req.response.write(
                'event: response.output_text.delta\ndata: ${jsonEncode({'type': 'response.output_text.delta', 'output_index': 0, 'content_index': 0, 'delta': '片段'})}\n\n',
              );
              req.response.write(
                'event: response.incomplete\ndata: ${jsonEncode({
                  'type': 'response.incomplete',
                  'response': {
                    'id': 'r_inc',
                    'object': 'response',
                    'created_at': 1000,
                    'status': 'incomplete',
                    'incomplete_details': {'reason': 'max_output_tokens'},
                    'output': <Object>[],
                    'usage': {'input_tokens': 10, 'output_tokens': 16, 'total_tokens': 26},
                  },
                })}\n\n',
              );
            } else {
              req.response.headers.contentType = ContentType.json;
              req.response.write(
                jsonEncode({
                  'id': 'r_chat',
                  'object': 'response',
                  'created_at': 1000,
                  'status': 'completed',
                  'output': [
                    {
                      'type': 'message',
                      'id': 'm1',
                      'role': 'assistant',
                      'content': [
                        {'type': 'output_text', 'text': 'OK'},
                      ],
                    },
                  ],
                  'usage': {
                    'input_tokens': 8,
                    'output_tokens': 2,
                    'total_tokens': 10,
                  },
                }),
              );
            }
          } else {
            req.response.headers.contentType = ContentType.json;
            req.response.write(
              jsonEncode({
                'id': 'c_ok',
                'object': 'chat.completion',
                'model': 'm',
                'choices': [
                  {
                    'index': 0,
                    'message': {'role': 'assistant', 'content': 'plain'},
                    'finish_reason': 'stop',
                  },
                ],
                'usage': {
                  'prompt_tokens': 5,
                  'completion_tokens': 2,
                  'total_tokens': 7,
                },
              }),
            );
          }
          await req.response.close();
        });

        final baseUrl = 'http://${server.address.host}:${server.port}/v1';
        final respProvider = OpenAiCompatibleProvider(
          apiKey: 'sk-test',
          baseUrl: baseUrl,
          model: 'gpt-6.1-terra',
          apiMode: LlmApiMode.responses,
          reasoningEffort: LlmReasoningEffort.low,
        );
        addTearDown(respProvider.close);

        final chatRes = await respProvider.chat(const [
          LlmMessage.system('sys'),
          LlmMessage.user('hi'),
        ], opts: const LlmOptions(maxTokens: 64));
        expect(chatRes.text, 'OK');
        expect(chatRes.usage?.totalTokens, 10);

        final chunks = await respProvider.stream(const [
          LlmMessage.user('hi'),
        ], opts: const LlmOptions(maxTokens: 16)).toList();
        expect(chunks.map((c) => c.text).join(), '片段');
        expect(chunks.last.finishReason, 'length');

        // Also test Chat Completions omitting unsupported reasoning_effort gracefully.
        mode = 'reject_reasoning';
        final chatProvider = OpenAiCompatibleProvider(
          apiKey: 'sk-test',
          baseUrl: baseUrl,
          model: 'legacy-model',
          apiMode: LlmApiMode.chatCompletions,
          reasoningEffort: LlmReasoningEffort.high,
        );
        addTearDown(chatProvider.close);
        final legacyRes = await chatProvider.chat(const [
          LlmMessage.user('hi'),
        ]);
        expect(legacyRes.text, 'plain');
      },
    );
  });

  group('Real-behavior edge cases for tools, Tier 1 native search & agent loop', () {
    setUp(OpenAiCompatibleProvider.clearNegotiatedCapabilities);

    test(
      'Tier 1 native search strips client web_search tool, sends DashScope enable_search, extracts search_info citations, and falls back when vendor rejects enable_search',
      () async {
        final seenBodies = <Map<String, dynamic>>[];
        var rejectSearchOnce = true;

        final mockHttp = MockClient((req) async {
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          seenBodies.add(body);
          if (rejectSearchOnce && body['enable_search'] == true) {
            rejectSearchOnce = false;
            return http.Response(
              jsonEncode({
                'error': {
                  'message': 'Unsupported parameter: enable_search is disabled',
                },
              }),
              400,
              headers: {'content-type': 'application/json'},
            );
          }
          return http.Response(
            jsonEncode({
              'id': 'ds_1',
              'object': 'chat.completion',
              'model': 'qwen-plus',
              'choices': [
                {
                  'index': 0,
                  'message': {'role': 'assistant', 'content': '原生联网验证结果 [W1]。'},
                  'finish_reason': 'stop',
                },
              ],
              'search_info': {
                'search_results': [
                  {
                    'url': 'https://www.sony.com.cn/a7c2',
                    'title': '索尼官网 A7C2',
                    'snippet': '官方电池续航 530 张',
                  },
                ],
              },
              'usage': {
                'prompt_tokens': 50,
                'completion_tokens': 20,
                'total_tokens': 70,
              },
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        });

        final provider = OpenAiCompatibleProvider(
          apiKey: 'sk-dash',
          baseUrl: 'https://dashscope.aliyuncs.com/compatible-mode/v1',
          model: 'qwen-plus',
          apiMode: LlmApiMode.chatCompletions,
          clientFactory: () => mockHttp,
        );
        addTearDown(provider.close);

        final collector = AiCitationCollector();
        final toolset = DejavuVfsToolset(
          forum: _FakeAgentForum(),
          citations: collector,
          cancelToken: LlmCancelToken(),
          webSearchConfig: const AiWebSearchConfig(mode: AiWebSearchMode.auto),
        );
        final runner = GenkitAgentRunner(
          provider: provider,
          usageLedger: _MemUsageLedger(),
          modelName: 'qwen-plus',
          webSearchConfig: const AiWebSearchConfig(mode: AiWebSearchMode.auto),
        );

        final res = await runner.run(
          siteId: '4d4y',
          feature: AiFeature.threadQa,
          systemPrompt: '你是助手',
          messages: const [LlmMessage.user('官网标称续航多少？')],
          tools: toolset.buildTools(webEnabled: true),
          webSearchEnabled: true,
          citationCollector: collector,
        );

        expect(res.text, contains('原生联网验证结果'));
        expect(seenBodies.length, 2);
        // Attempt 1 decorated with DashScope Tier 1 fields and stripped client `web_search` tool
        expect(seenBodies[0]['enable_search'], isTrue);
        final sentToolNames = (seenBodies[0]['tools'] as List)
            .map((t) => ((t as Map)['function'] as Map)['name'])
            .toList();
        expect(sentToolNames, isNot(contains('web_search')));
        expect(sentToolNames, contains('fetch_url'));
        // Attempt 2 retried cleanly without `enable_search` after 400
        expect(seenBodies[1].containsKey('enable_search'), isFalse);
        expect(
          res.citations.any((c) => c.url == 'https://www.sony.com.cn/a7c2'),
          isTrue,
        );
      },
    );

    test(
      'Tier 1 native web_search tool is injected on OpenAI Responses API when webSearchEnabled',
      () async {
        final seenBodies = <Map<String, dynamic>>[];
        final mockHttp = MockClient((req) async {
          seenBodies.add(jsonDecode(req.body) as Map<String, dynamic>);
          return http.Response(
            jsonEncode({
              'id': 'resp_web_1',
              'object': 'response',
              'created_at': 1000,
              'status': 'completed',
              'output': [
                {
                  'type': 'message',
                  'id': 'm1',
                  'role': 'assistant',
                  'content': [
                    {
                      'type': 'output_text',
                      'text': '最新价格约 12999 [W1]。',
                      'annotations': [
                        {
                          'type': 'url_citation',
                          'start_index': 0,
                          'end_index': 10,
                          'url': 'https://www.dpreview.com/a7c2-price',
                          'title': 'DPReview Price',
                        },
                      ],
                    },
                  ],
                },
              ],
              'usage': {
                'input_tokens': 40,
                'output_tokens': 15,
                'total_tokens': 55,
              },
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        });

        final provider = OpenAiCompatibleProvider(
          apiKey: 'sk-openai',
          baseUrl: 'https://api.openai.com/v1',
          model: 'gpt-4o',
          apiMode: LlmApiMode.responses,
          clientFactory: () => mockHttp,
        );
        addTearDown(provider.close);

        final collector = AiCitationCollector();
        final toolset = DejavuVfsToolset(
          forum: _FakeAgentForum(),
          citations: collector,
          cancelToken: LlmCancelToken(),
        );
        final res =
            await GenkitAgentRunner(
              provider: provider,
              usageLedger: _MemUsageLedger(),
              modelName: 'gpt-4o',
              webSearchConfig: const AiWebSearchConfig(
                mode: AiWebSearchMode.auto,
              ),
            ).run(
              siteId: '4d4y',
              feature: AiFeature.threadQa,
              systemPrompt: 'sys',
              messages: const [LlmMessage.user('最新价格？')],
              tools: toolset.buildTools(webEnabled: true),
              webSearchEnabled: true,
              citationCollector: collector,
            );

        expect(res.text, contains('12999'));
        final tools = (seenBodies.single['tools'] as List)
            .cast<Map<String, dynamic>>();
        final webTool = tools.firstWhere((t) => t['type'] == 'web_search');
        expect((webTool['user_location'] as Map?)?['country'], 'CN');
        expect(tools.any((t) => t['name'] == 'web_search'), isFalse);
        expect(
          seenBodies.single['include'],
          contains('web_search_call.action.sources'),
        );
        expect(
          res.citations.any(
            (c) => c.url == 'https://www.dpreview.com/a7c2-price',
          ),
          isTrue,
        );
      },
    );

    test(
      'Streaming OpenAI Responses native web_search_call events drive StepLedger, auditSummary, and citations',
      () async {
        final sseEvents = <String>[
          'data: ${jsonEncode({
            'type': 'response.created',
            'sequence_number': 0,
            'response': {'id': 'resp_ws_1', 'object': 'response', 'created_at': 1000, 'status': 'in_progress', 'output': <Object?>[]},
          })}',
          'data: ${jsonEncode({'type': 'response.web_search_call.in_progress', 'item_id': 'ws_1', 'output_index': 0, 'sequence_number': 1})}',
          'data: ${jsonEncode({'type': 'response.web_search_call.searching', 'item_id': 'ws_1', 'output_index': 0, 'sequence_number': 2})}',
          'data: ${jsonEncode({'type': 'response.web_search_call.completed', 'item_id': 'ws_1', 'output_index': 0, 'sequence_number': 3})}',
          'data: ${jsonEncode({
            'type': 'response.output_item.done',
            'output_index': 0,
            'sequence_number': 4,
            'item': {
              'id': 'ws_1',
              'type': 'web_search_call',
              'status': 'completed',
              'action': {
                'type': 'search',
                'queries': ['Sony A7C2 官方售价 2026'],
                'sources': [
                  {'type': 'url', 'url': 'https://www.sonystyle.com.cn/a7c2'},
                ],
              },
            },
          })}',
          'data: ${jsonEncode({'type': 'response.output_text.delta', 'item_id': 'msg_1', 'output_index': 1, 'content_index': 0, 'delta': '联网核实报价 10,699 元 ([sonystyle.com.cn](https://www.sonystyle.com.cn/a7c2))。', 'sequence_number': 5})}',
          'data: ${jsonEncode({
            'type': 'response.output_text.annotation.added',
            'item_id': 'msg_1',
            'output_index': 1,
            'content_index': 0,
            'annotation_index': 0,
            'sequence_number': 6,
            'annotation': {'type': 'url_citation', 'start_index': 10, 'end_index': 55, 'url': 'https://www.sonystyle.com.cn/a7c2', 'title': '索尼中国在线商城'},
          })}',
          'data: ${jsonEncode({
            'type': 'response.completed',
            'sequence_number': 7,
            'response': {
              'id': 'resp_ws_1',
              'object': 'response',
              'created_at': 1000,
              'status': 'completed',
              'output': [
                {
                  'id': 'ws_1',
                  'type': 'web_search_call',
                  'status': 'completed',
                  'action': {
                    'type': 'search',
                    'queries': ['Sony A7C2 官方售价 2026'],
                    'sources': [
                      {'type': 'url', 'url': 'https://www.sonystyle.com.cn/a7c2'},
                    ],
                  },
                },
                {
                  'id': 'msg_1',
                  'type': 'message',
                  'role': 'assistant',
                  'content': [
                    {
                      'type': 'output_text',
                      'text': '联网核实报价 10,699 元 ([sonystyle.com.cn](https://www.sonystyle.com.cn/a7c2))。',
                      'annotations': [
                        {'type': 'url_citation', 'start_index': 10, 'end_index': 55, 'url': 'https://www.sonystyle.com.cn/a7c2', 'title': '索尼中国在线商城'},
                      ],
                    },
                  ],
                },
              ],
              'usage': {'input_tokens': 80, 'output_tokens': 30, 'total_tokens': 110},
            },
          })}',
        ];
        final nl = String.fromCharCode(10);
        final sseBytes = utf8.encode('${sseEvents.join('$nl$nl')}$nl$nl');

        final mockHttp = MockClient.streaming((req, _) async {
          return http.StreamedResponse(
            Stream<List<int>>.value(sseBytes),
            200,
            headers: {'content-type': 'text/event-stream; charset=utf-8'},
          );
        });

        final provider = OpenAiCompatibleProvider(
          apiKey: 'sk-openai',
          baseUrl: 'https://api.openai.com/v1',
          model: 'gpt-6.1-terra',
          apiMode: LlmApiMode.responses,
          clientFactory: () => mockHttp,
        );
        addTearDown(provider.close);

        final snapshots = <AiStepLedgerSnapshot>[];
        final qa = ThreadQaService(
          provider: provider,
          usageLedger: _MemUsageLedger(),
          model: 'gpt-6.1-terra',
          webSearchConfig: const AiWebSearchConfig(mode: AiWebSearchMode.auto),
          agentForum: _FakeAgentForum(),
        );
        final res = await qa.ask(
          siteId: '4d4y',
          threadId: 't100',
          threadTitle: 'Sony A7C2 咨询',
          posts: _FakeAgentForum().posts,
          question: '请帮我联网查一下官方售价',
          webSearchEnabled: true,
          onStepLedger: snapshots.add,
          onTextDelta: (_) {},
        );

        expect(res.answer, contains('10,699'));
        expect(
          res.citations.any(
            (c) => c.url == 'https://www.sonystyle.com.cn/a7c2',
          ),
          isTrue,
        );
        expect(
          res.ledger!.steps.any(
            (s) =>
                s.toolName == 'web_search' &&
                s.status == AiStepStatus.done &&
                s.title.contains('Sony A7C2') &&
                s.artifacts.contains('sonystyle.com.cn'),
          ),
          isTrue,
        );
        expect(res.ledger!.buildReceiptSummary(), contains('实时联网检索'));
        expect(
          snapshots.any(
            (snap) => snap.steps.any(
              (s) =>
                  s.toolName == 'web_search' &&
                  s.status == AiStepStatus.running,
            ),
          ),
          isTrue,
        );
      },
    );

    test(
      'OpenAI Chat Completions mode keeps client-side web_search tool for general models and buildAgentToolSystemPrompt adapts evidence priority',
      () async {
        final seenBodies = <Map<String, dynamic>>[];
        final mockHttp = MockClient.streaming((req, bodyStream) async {
          final rawBody = await bodyStream.bytesToString();
          seenBodies.add(jsonDecode(rawBody) as Map<String, dynamic>);
          final nl = String.fromCharCode(10);
          final sse = [
            'data: ${jsonEncode({
              'id': 'chat_1',
              'object': 'chat.completion.chunk',
              'created': 1000,
              'model': 'gpt-6.1-terra',
              'choices': [
                {
                  'index': 0,
                  'delta': {'role': 'assistant', 'content': '已完成回答 [1]。'},
                  'finish_reason': 'stop',
                },
              ],
              'usage': {'prompt_tokens': 50, 'completion_tokens': 20, 'total_tokens': 70},
            })}',
            'data: [DONE]',
          ].join('$nl$nl');
          return http.StreamedResponse(
            Stream<List<int>>.value(utf8.encode('$sse$nl$nl')),
            200,
            headers: {'content-type': 'text/event-stream; charset=utf-8'},
          );
        });

        final provider = OpenAiCompatibleProvider(
          apiKey: 'sk-openai',
          baseUrl: 'https://api.openai.com/v1',
          model: 'gpt-6.1-terra',
          apiMode: LlmApiMode.chatCompletions,
          clientFactory: () => mockHttp,
        );
        addTearDown(provider.close);

        expect(
          provider.supportsNativeWebSearchFor(
            config: const AiWebSearchConfig(mode: AiWebSearchMode.auto),
            modelName: 'gpt-6.1-terra',
            webSearchEnabled: true,
          ),
          isFalse,
        );

        final qa = ThreadQaService(
          provider: provider,
          usageLedger: _MemUsageLedger(),
          model: 'gpt-6.1-terra',
          webSearchConfig: const AiWebSearchConfig(mode: AiWebSearchMode.auto),
          agentForum: _FakeAgentForum(),
        );
        await qa.ask(
          siteId: '4d4y',
          threadId: 't100',
          threadTitle: '测试帖',
          posts: _FakeAgentForum().posts,
          question: '最新行情？',
          webSearchEnabled: true,
        );

        final body = seenBodies.single;
        expect(body.containsKey('web_search_options'), isFalse);
        final toolNames = (body['tools'] as List)
            .map((t) => ((t as Map)['function'] as Map)['name'])
            .toList();
        expect(toolNames, contains('web_search'));
        final sysContent =
            ((body['messages'] as List).first as Map)['content'] as String;
        expect(sysContent, contains('联网检索已开启'));
        expect(sysContent, contains('自动放宽'));
        expect(sysContent, contains('[W#]'));

        final nativePrompt = buildAgentToolSystemPrompt(
          basePrompt: '基础提示',
          webSearchEnabled: true,
          useNativeWebSearch: true,
        );
        expect(nativePrompt, contains('不要凭空编造未返回的 `[W#]`'));
      },
    );

    test(
      'GenkitAgentRunner maxTurns exhaustion triggers final no-tool synthesis and reports safetyMaxTurns',
      () async {
        final receivedToolCounts = <int>[];
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => server.close(force: true));
        server.listen((req) async {
          final body =
              jsonDecode(await utf8.decodeStream(req)) as Map<String, dynamic>;
          final tools = body['tools'] as List?;
          receivedToolCounts.add(tools?.length ?? 0);
          req.response.headers.contentType = ContentType.json;
          if (tools != null && tools.isNotEmpty) {
            // Always request another tool call to exhaust maxTurns = 2.
            req.response.write(
              jsonEncode({
                'id': 'c_${receivedToolCounts.length}',
                'object': 'chat.completion',
                'model': 'm',
                'choices': [
                  {
                    'index': 0,
                    'message': {
                      'role': 'assistant',
                      'content': null,
                      'tool_calls': [
                        {
                          'id': 'call_${receivedToolCounts.length}',
                          'type': 'function',
                          'function': {
                            'name': 'sh',
                            'arguments':
                                '{"command":"echo ${receivedToolCounts.length}"}',
                          },
                        },
                      ],
                    },
                    'finish_reason': 'tool_calls',
                  },
                ],
                'usage': {
                  'prompt_tokens': 30,
                  'completion_tokens': 10,
                  'total_tokens': 40,
                },
              }),
            );
          } else {
            // Synthesis turn with no tools.
            req.response.write(
              jsonEncode({
                'id': 'c_synth',
                'object': 'chat.completion',
                'model': 'm',
                'choices': [
                  {
                    'index': 0,
                    'message': {
                      'role': 'assistant',
                      'content': '已根据前面收集的证据完成最终总结 [T1]。',
                    },
                    'finish_reason': 'stop',
                  },
                ],
                'usage': {
                  'prompt_tokens': 80,
                  'completion_tokens': 25,
                  'total_tokens': 105,
                },
              }),
            );
          }
          await req.response.close();
        });

        final provider = OpenAiCompatibleProvider(
          apiKey: 'sk-test',
          baseUrl: 'http://${server.address.host}:${server.port}/v1',
          model: 'm',
          apiMode: LlmApiMode.chatCompletions,
        );
        addTearDown(provider.close);

        final snapshots = <AiStepLedgerSnapshot>[];
        final ledgerCtrl = AiStepLedgerController(onSnapshot: snapshots.add);
        final toolset = DejavuVfsToolset(
          forum: _FakeAgentForum(),
          citations: AiCitationCollector(),
          cancelToken: LlmCancelToken(),
        );
        final res =
            await GenkitAgentRunner(
              provider: provider,
              usageLedger: _MemUsageLedger(),
              modelName: 'm',
            ).run(
              siteId: '4d4y',
              feature: AiFeature.threadQa,
              systemPrompt: 'sys',
              messages: const [LlmMessage.user('请查行情')],
              tools: [toolset.shTool()],
              maxTurns: 2,
              ledgerController: ledgerCtrl,
            );

        expect(res.text, contains('最终总结'));
        expect(
          res.guardrailStopReason,
          AgentGuardrailStopReason.safetyMaxTurns,
        );
        // Two tool turns + one no-tool synthesis turn.
        expect(receivedToolCounts, [1, 1, 0]);
        expect(
          snapshots.last.steps.any((s) => s.title.contains('达到查阅步数上限')),
          isTrue,
        );
        expect(snapshots.last.phase, AiRunPhase.completed);
      },
    );

    test(
      'DejavuVfsToolset guards: forum_sync concurrency <= 2, sh floor sequence updates, fetch_url errors & byte cap, extractThreadLinks dedup',
      () async {
        final concurrencyForum = _ConcurrencyTrackingForum();
        final collector = AiCitationCollector();
        final updatedMaps = <Map<int, String>>[];
        final bigPayload = List<int>.filled(4096, 65); // 4 KiB > 512B cap
        final fetcher = ExternalUrlFetcher(
          maxBytes: 512,
          clientFactory: () => MockClient((req) async {
            if (req.url.host == 'timeout.example.com') {
              throw TimeoutException('slow');
            }
            if (req.url.host == 'rate.example.com') {
              return http.Response('too many', 429);
            }
            if (req.url.host == 'big.example.com') {
              return http.Response.bytes(
                bigPayload,
                200,
                headers: {'content-type': 'text/plain; charset=utf-8'},
              );
            }
            return http.Response('not found', 404);
          }),
          dnsLookup: (_) async => [InternetAddress('93.184.216.34')],
          useIsolateParsing: false,
        );
        final toolset = DejavuVfsToolset(
          forum: concurrencyForum,
          citations: collector,
          cancelToken: LlmCancelToken(),
          focus: const ForumVfsFocus(currentThreadId: 't100'),
          urlFetcher: fetcher,
          onFloorSequencesUpdated: updatedMaps.add,
        );

        // 1. forum_sync enforces max 2 concurrent fetches + missing thread_id guard.
        final missingId = (await toolset.forumSyncTool()({
          'action': 'fetch_thread',
          'thread_id': '',
        })).output;
        expect(missingId['ok'], isFalse);

        final syncTool = toolset.forumSyncTool();
        await syncTool({
          'action': 'fetch_thread',
          'thread_ids': <String>['t1', 't2', 't3', 't4'],
        });
        expect(
          concurrencyForum.maxObservedConcurrentPeeks,
          lessThanOrEqualTo(2),
        );
        expect(concurrencyForum.totalPeekCalls, 4);

        // 2. Reading /current/thread/posts.md via sh updates floor sequence mapping.
        final postsOut = (await toolset.shTool()({
          'command': 'grep -in -C 2 bob /current/thread/posts.md',
        })).output;
        expect(postsOut['ok'], isTrue);
        expect(postsOut['stdout'], contains('600'));
        expect(updatedMaps, isNotEmpty);

        // 3. fetch_url error surfaces (429, timeout) + byte cap enforcement.
        final rateRes = (await toolset.fetchUrlTool()({
          'url': 'https://rate.example.com/item',
        })).output;
        expect(rateRes['ok'], isFalse);
        expect(rateRes['error'], contains('429'));

        final timeoutRes = (await toolset.fetchUrlTool()({
          'url': 'https://timeout.example.com/item',
        })).output;
        expect(timeoutRes['ok'], isFalse);
        expect(timeoutRes['error'], contains('超时'));

        final cappedRes = (await toolset.fetchUrlTool()({
          'url': 'https://big.example.com/huge.txt',
        })).output;
        expect(cappedRes['ok'], isTrue);
        expect((cappedRes['content'] as String).length, lessThanOrEqualTo(512));

        // 4. extractThreadLinks traverses nested QuoteBlock and deduplicates URLs.
        final links = extractThreadLinks(concurrencyForum.currentThreadPosts);
        expect(
          links.map((l) => l.url),
          contains('https://quoted.example.com/spec'),
        );
        expect(
          links
              .where((l) => l.url == 'https://www.dpreview.com/reviews/a7c2')
              .length,
          1,
        );
      },
    );

    test(
      'VFS agent tools resolve human board names, [T#] aliases, actionable errors, and fail status in step ledger',
      () async {
        final forum = _AliasAndErrorForum();
        final collector = AiCitationCollector();
        final readSources = <EditionSource>[
          const EditionSource('3478290', '2', '正确的历史记忆', excerpt: '首楼摘录'),
        ];
        final candidateSources = <EditionSource>[
          const EditionSource('3473854', '2', '做了个想了许久其实难度不大的东西'),
        ];
        final aliases = <String, String>{
          ...registerEditionSources(forum.catalog, collector, readSources),
          ...registerEditionSources(
            forum.catalog,
            collector,
            candidateSources,
            start: readSources.length + 1,
          ),
        };
        final formatted = numberedSources(
          forum.catalog,
          candidateSources,
          start: 2,
        );
        expect(formatted, contains('[T2] (thread_id=3473854, board_id=2)'));

        final toolset = DejavuVfsToolset(
          forum: forum,
          citations: collector,
          cancelToken: LlmCancelToken(),
          threadAliases: aliases,
        );

        // 1. forum_sync resolves T2 -> 3473854 and preserves [T2] citation key!
        final syncByAlias = (await toolset.forumSyncTool()({
          'action': 'fetch_thread',
          'thread_id': 'T2',
          'mode': 'peek',
        })).output;
        expect(syncByAlias['ok'], isTrue);
        expect(forum.peekedThreadIds, contains('3473854'));

        final opByTid = (await toolset.shTool()({
          'command': 'cat /threads/3473854/op.md',
        })).output;
        expect(opByTid['ok'], isTrue);
        expect(opByTid['stdout'], contains('cite: [T2]'));

        // 2. Unknown [T99] alias returns actionable ok=false error without hitting forum.peekThread.
        final badAlias = (await toolset.forumSyncTool()({
          'action': 'fetch_thread',
          'thread_id': 'T99',
        })).output;
        expect(badAlias['ok'], isFalse);
        expect(forum.peekedThreadIds, isNot(contains('T99')));

        // 3. forum_sync resolves human board names ("Discovery" -> "2")
        //    and rejects unknown non-numeric board names.
        final deltaByName = (await toolset.forumSyncTool()({
          'action': 'board_delta',
          'board_id': 'Discovery',
          'hours': 48,
        })).output;
        expect(deltaByName['ok'], isTrue);
        expect(forum.lastListedBoardId, '2');

        final deltaBadBoard = (await toolset.forumSyncTool()({
          'action': 'board_delta',
          'board_id': 'MarsBoard',
        })).output;
        expect(deltaBadBoard['ok'], isFalse);

        // 4. defaultToolDoneMeta marks ok=false responses as failed so audit summary excludes them.
        final metaFail = defaultToolDoneMeta('forum_sync', null, badAlias);
        expect(metaFail.failed, isTrue);
        expect(metaFail.skipped, isFalse);
        final ledgerCtrl = AiStepLedgerController();
        final sId = ledgerCtrl.startStep(
          phase: AiRunPhase.tooling,
          toolName: 'forum_sync',
          title: '远端同步',
        );
        ledgerCtrl.updateStep(
          sId,
          status: metaFail.failed ? AiStepStatus.failed : AiStepStatus.done,
          detail: metaFail.doneDetail,
        );
        expect(
          ledgerCtrl.snapshot.buildReceiptSummary(),
          isNot(contains('次远端同步')),
        );
      },
    );

    test(
      'AiStepLedgerController fraction is strictly monotonic non-decreasing as steps grow',
      () {
        final fractions = <double>[];
        final ctrl = AiStepLedgerController(
          onSnapshot: (s) => fractions.add(s.fraction),
        );
        final s1 = ctrl.startStep(
          phase: AiRunPhase.tooling,
          title: '查阅虚拟文件',
          toolName: 'sh',
        );
        ctrl.updateStep(s1, status: AiStepStatus.done, durationMs: 120);
        final s2 = ctrl.startStep(
          phase: AiRunPhase.tooling,
          title: '联网核实参数',
          toolName: 'web_search',
        );
        final s3 = ctrl.startStep(
          phase: AiRunPhase.tooling,
          title: '抓取网页正文',
          toolName: 'fetch_url',
        );
        ctrl.updateStep(s2, status: AiStepStatus.done, durationMs: 250);
        ctrl.updateStep(s3, status: AiStepStatus.done, durationMs: 310);
        ctrl.setPhase(AiRunPhase.streaming, headline: '撰写回答', fraction: 0.4);
        ctrl.complete();

        expect(fractions.length, greaterThanOrEqualTo(6));
        for (var i = 1; i < fractions.length; i++) {
          expect(
            fractions[i],
            greaterThanOrEqualTo(fractions[i - 1]),
            reason: 'fraction regressed at index $i: $fractions',
          );
        }
        expect(fractions.last, 1.0);
      },
    );
  });
}

class _AliasAndErrorForum extends _FakeAgentForum {
  final List<String> peekedThreadIds = <String>[];
  String? lastListedBoardId;
  String? lastSearchedBoardId;

  @override
  Future<({ThreadSummary? meta, List<Post> posts, bool fromCache})> peekThread(
    String threadId, {
    bool includeTail = false,
    LlmCancelToken? cancelToken,
  }) async {
    peekedThreadIds.add(threadId);
    if (threadId == 'empty_thread') {
      return (meta: null, posts: const <Post>[], fromCache: false);
    }
    if (threadId == 'boom_thread') {
      throw const ForbiddenException('HTTP 404');
    }
    return super.peekThread(
      threadId,
      includeTail: includeTail,
      cancelToken: cancelToken,
    );
  }

  @override
  Future<List<ThreadSummary>> listBoardThreads({
    required String boardId,
    required ThreadListSort sort,
    required int hours,
    bool unreadOnly = false,
    LlmCancelToken? cancelToken,
  }) {
    lastListedBoardId = boardId;
    return super.listBoardThreads(
      boardId: boardId,
      sort: sort,
      hours: hours,
      unreadOnly: unreadOnly,
      cancelToken: cancelToken,
    );
  }

  @override
  Future<List<ThreadSummary>> searchForumCache({
    required String query,
    String? boardId,
    bool soldOnly = false,
    int limit = 15,
  }) {
    lastSearchedBoardId = boardId;
    return super.searchForumCache(
      query: query,
      boardId: boardId,
      soldOnly: soldOnly,
      limit: limit,
    );
  }
}

class _ConcurrencyTrackingForum extends _FakeAgentForum {
  int _inFlight = 0;
  int maxObservedConcurrentPeeks = 0;
  int totalPeekCalls = 0;
  ThreadListSort? lastListSort;

  @override
  Future<List<ThreadSummary>> listBoardThreads({
    required String boardId,
    required ThreadListSort sort,
    required int hours,
    bool unreadOnly = false,
    LlmCancelToken? cancelToken,
  }) {
    lastListSort = sort;
    return super.listBoardThreads(
      boardId: boardId,
      sort: sort,
      hours: hours,
      unreadOnly: unreadOnly,
      cancelToken: cancelToken,
    );
  }

  @override
  List<Post> get currentThreadPosts => <Post>[
    ...super.posts,
    Post(
      id: 'p_deleted',
      sortKey: 3,
      floor: 3,
      authorName: 'ghost',
      authorId: 'u_del',
      postedAt: DateTime.utc(2026, 11, 26, 10, 10),
      rawHtml: '<p>已删除内容</p>',
      contentHash: 'h_del',
      isDeleted: true,
      content: Content(<Block>[
        TextBlock(const <Inline>[TextRun('已删除内容')]),
      ]),
    ),
    Post(
      id: 'p_quote',
      sortKey: 4,
      floor: 4,
      authorName: 'carol',
      authorId: 'u4',
      postedAt: DateTime.utc(2026, 11, 26, 10, 12),
      rawHtml: '<blockquote>quote</blockquote>',
      contentHash: 'h_q',
      content: Content(<Block>[
        QuoteBlock(<Block>[
          TextBlock(const <Inline>[
            TextRun('重复链接', href: 'https://www.dpreview.com/reviews/a7c2'),
            TextRun('引用规格', href: 'https://quoted.example.com/spec'),
          ]),
        ], authorName: 'alice'),
      ]),
    ),
  ];

  @override
  Future<({ThreadSummary? meta, List<Post> posts, bool fromCache})> peekThread(
    String threadId, {
    bool includeTail = false,
    LlmCancelToken? cancelToken,
  }) async {
    totalPeekCalls++;
    _inFlight++;
    if (_inFlight > maxObservedConcurrentPeeks) {
      maxObservedConcurrentPeeks = _inFlight;
    }
    try {
      await Future<void>.delayed(const Duration(milliseconds: 50));
      return await super.peekThread(
        threadId,
        includeTail: includeTail,
        cancelToken: cancelToken,
      );
    } finally {
      _inFlight--;
    }
  }

  @override
  Future<List<Post>> readThreadPage(
    String threadId,
    int page, {
    LlmCancelToken? cancelToken,
  }) async {
    if (page == 2) {
      return <Post>[
        Post(
          id: 'p3',
          sortKey: 5,
          floor: 5,
          authorName: 'dave',
          authorId: 'u5',
          postedAt: DateTime.utc(2026, 11, 26, 10, 20),
          rawHtml: '<p>page2</p>',
          contentHash: 'h3',
          content: Content(<Block>[
            TextBlock(const <Inline>[TextRun('第二页补充实测')]),
          ]),
        ),
      ];
    }
    return super.readThreadPage(threadId, page, cancelToken: cancelToken);
  }
}

class _MemSummaryStore implements SummaryStore {
  final Map<String, StoredSummary> _map = <String, StoredSummary>{};

  @override
  Future<StoredSummary?> load(
    String siteId,
    String threadId, {
    SummaryMode? mode,
  }) async {
    if (mode != null) return _map['$siteId:$threadId:${mode.name}'];
    final list = await loadAll(siteId, threadId);
    return list.isEmpty ? null : list.first;
  }

  @override
  Future<List<StoredSummary>> loadAll(String siteId, String threadId) async =>
      _map.values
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
    _map['${summary.siteId}:${summary.threadId}:${summary.mode.name}'] =
        summary;
  }

  @override
  Future<void> delete(
    String siteId,
    String threadId, {
    SummaryMode? mode,
  }) async {
    if (mode != null) {
      _map.remove('$siteId:$threadId:${mode.name}');
      return;
    }
    _map.removeWhere((_, v) => v.siteId == siteId && v.threadId == threadId);
  }
}
