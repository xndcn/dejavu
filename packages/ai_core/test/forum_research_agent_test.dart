import 'dart:io';

import 'package:ai_core/ai_core.dart';
import 'package:ai_core/src/llm_trace.dart' show LlmTraceRecorder;
import 'package:discuz7_adapter/discuz7_adapter.dart';
import 'package:forum_core/forum_core.dart';
import 'package:genkit/genkit.dart' as gk;
import 'package:html/parser.dart' as html_parser;
import 'package:test/test.dart';

class _InMemoryLivingStore implements LivingArtifactStore {
  final Map<String, LivingArtifact> items = <String, LivingArtifact>{};

  String _k(String siteId, String id) => '$siteId::$id';

  @override
  Future<LivingArtifact?> load(String siteId, String id) async =>
      items[_k(siteId, id)];

  @override
  Future<LivingArtifact?> loadDaily(String siteId, String dateKey) =>
      load(siteId, LivingArtifact.dailyId(dateKey));

  @override
  Future<List<LivingArtifact>> listByKind(
    String siteId,
    LivingArtifactKind kind, {
    int limit = 50,
  }) async => items.values
      .where((a) => a.siteId == siteId && a.kind == kind)
      .take(limit)
      .toList();

  @override
  Stream<List<LivingArtifact>> watchByKind(
    String siteId,
    LivingArtifactKind kind, {
    int limit = 50,
  }) => Stream.value(
    items.values
        .where((a) => a.siteId == siteId && a.kind == kind)
        .take(limit)
        .toList(),
  );

  @override
  Future<void> save(LivingArtifact artifact) async {
    items[_k(artifact.siteId, artifact.id)] = artifact;
  }

  @override
  Future<void> delete(String siteId, String id) async {
    items.remove(_k(siteId, id));
  }

  @override
  Future<void> clearUnreadDelta(String siteId, String id) async {
    final cur = items[_k(siteId, id)];
    if (cur != null) {
      items[_k(siteId, id)] = cur.copyWith(unreadDeltaCount: 0);
    }
  }
}

class _InMemoryUsageLedger implements UsageLedger {
  final List<UsageRecord> records = <UsageRecord>[];

  @override
  Future<void> record(UsageRecord entry) async => records.add(entry);

  @override
  Future<UsageTotals> sumRange(DateTime from, DateTime to) async =>
      const UsageTotals(promptTokens: 0, completionTokens: 0);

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

class _StubLlmProvider implements LlmProvider {
  _StubLlmProvider(this.responses, {this.finishReason});

  final List<String> responses;
  final String? finishReason;
  int calls = 0;

  @override
  String get id => 'stub';

  @override
  Future<LlmResponse> chat(
    List<LlmMessage> messages, {
    LlmOptions? opts,
    LlmCancelToken? cancelToken,
  }) async {
    if (cancelToken?.isCancelled == true) throw const LlmCancelledException();
    final text = responses[(calls++).clamp(0, responses.length - 1)];
    return LlmResponse(
      text: text,
      usage: const LlmUsage(promptTokens: 50, completionTokens: 40),
      finishReason: finishReason,
    );
  }

  @override
  Stream<LlmChunk> stream(
    List<LlmMessage> messages, {
    LlmOptions? opts,
    LlmCancelToken? cancelToken,
  }) async* {
    if (cancelToken?.isCancelled == true) throw const LlmCancelledException();
    final text = responses[(calls++).clamp(0, responses.length - 1)];
    yield LlmChunk(
      text: text,
      usage: const LlmUsage(promptTokens: 50, completionTokens: 40),
      finishReason: finishReason,
    );
  }

  @override
  Future<List<String>> listModels({LlmCancelToken? cancelToken}) async =>
      const <String>['stub-model'];

  @override
  Future<Duration> testConnection({LlmCancelToken? cancelToken}) async =>
      const Duration(milliseconds: 5);

  @override
  Future<void> close() async {}
}

class _RichAgentForumContext extends AgentForumContext {
  _RichAgentForumContext({this.hasFootprint = true});

  bool hasFootprint;
  int remoteSearchCalls = 0;
  int? simulatedCooldown;

  @override
  String get siteId => '4d4y';

  @override
  BoardCatalog get catalog => siteBoardCatalog('4d4y');

  @override
  String? get currentThreadId => 't100';

  @override
  List<Post> get currentThreadPosts => _samplePosts('t100');

  @override
  Map<int, String> get currentPostIdsBySequence => const <int, String>{
    1: 'p1',
    2: 'p2',
  };

  List<Post> _samplePosts(String tid) => <Post>[
    for (var i = 1; i <= 35; i++)
      Post(
        id: '${tid}_p$i',
        sortKey: i,
        floor: i,
        authorName: i == 1 || i == 12 ? 'op_author' : 'user_$i',
        authorId: i == 1 || i == 12 ? 'u_op' : 'u_$i',
        postedAt: DateTime.utc(2026, 12, 3, 8, i),
        content: Content(<Block>[
          if (i % 5 == 0)
            QuoteBlock(<Block>[
              TextBlock(<Inline>[const TextRun('quoted content')]),
            ], authorName: 'op_author'),
          TextBlock(<Inline>[TextRun('帖子 $tid 第 $i 楼 Mac Mini 实测体验')]),
        ]),
        rawHtml: '<p>p$i</p>',
        contentHash: 'h_$i',
      ),
  ];

  ThreadSummary _sampleThread(String id, String title, {int replies = 25}) =>
      ThreadSummary(
        id: id,
        boardId: '2',
        title: title,
        authorName: 'op_author',
        authorId: '10086',
        createdDate: DateTime.utc(2026, 12, 2),
        replyCount: replies,
        viewCount: 300,
        lastPostAt: DateTime.utc(2026, 12, 3, 10),
        lastPosterName: 'bob',
      );

  @override
  Future<({ThreadSummary? meta, List<Post> posts, bool fromCache})> peekThread(
    String threadId, {
    bool includeTail = false,
    LlmCancelToken? cancelToken,
  }) async => (
    meta: _sampleThread(threadId, 'Mac Mini M4 深度评测'),
    posts: _samplePosts(threadId),
    fromCache: true,
  );

  @override
  Future<List<Post>> readThreadPage(
    String threadId,
    int page, {
    LlmCancelToken? cancelToken,
  }) async => _samplePosts(threadId);

  @override
  Future<({List<Post> posts, int page, int totalPages})> readThreadLastPage(
    String threadId, {
    LlmCancelToken? cancelToken,
  }) async =>
      (posts: _samplePosts(threadId).skip(25).toList(), page: 2, totalPages: 2);

  @override
  Future<List<Post>> loadCachedThreadPosts(String threadId) async =>
      _samplePosts(threadId);

  @override
  Future<({ThreadSummary? meta, List<Post> posts, String? sincePostId})>
  readThreadDelta(
    String threadId, {
    String? sincePostId,
    LlmCancelToken? cancelToken,
  }) async => (
    meta: _sampleThread(threadId, 'Mac Mini M4 深度评测'),
    posts: _samplePosts(threadId),
    sincePostId: sincePostId ?? 'p1',
  );

  @override
  Future<List<ThreadSummary>> listBoardThreads({
    required String boardId,
    required ThreadListSort sort,
    required int hours,
    bool unreadOnly = false,
    LlmCancelToken? cancelToken,
  }) async => <ThreadSummary>[_sampleThread('t1', 'Mac Mini M4 深度评测')];

  @override
  Future<AgentBoardDeltaResult> getBoardDelta({
    String? boardId,
    required DateTime since,
    double minVelocity = 1.5,
    bool unreadOnly = false,
    int? prevMaxTid,
    Map<String, int> previouslyReportedReplyCounts = const <String, int>{},
    int limit = 250,
    LlmCancelToken? cancelToken,
  }) async => AgentBoardDeltaResult(
    newThreads: <ThreadSummary>[_sampleThread('t_new', '新爆热帖 Mac Mini')],
    surgingThreads:
        <({ThreadSummary thread, double repliesPerHour, bool measured})>[
          (
            thread: _sampleThread('t_surge', '飙升帖 NAS 选型', replies: 60),
            repliesPerHour: 18.5,
            measured: true,
          ),
        ],
    updatedReadThreads:
        <({ThreadSummary thread, int deltaReplies, String? lastReadPostId})>[
          (
            thread: _sampleThread('t_read', '已读追更帖', replies: 42),
            deltaReplies: 12,
            lastReadPostId: 'p10',
          ),
        ],
  );

  @override
  Future<AgentRemoteSearchResult> searchForumRemote({
    required String query,
    String? boardId,
    int days = 90,
    ThreadListSort sort = ThreadListSort.lastPost,
    String? pagePath,
    LlmCancelToken? cancelToken,
  }) async {
    remoteSearchCalls++;
    if (simulatedCooldown != null) {
      return AgentRemoteSearchResult(
        items: <ThreadSummary>[_sampleThread('t_local', '本地缓存 $query')],
        totalCount: 1,
        remoteUsed: false,
        cooldownSeconds: simulatedCooldown,
        note: '搜索冷却中，已返回本地缓存。',
      );
    }
    return AgentRemoteSearchResult(
      items: <ThreadSummary>[_sampleThread('t_remote', '远端命中 $query')],
      totalCount: 1,
      nextPagePath: 'search.php?searchid=88&page=2',
      remoteUsed: true,
    );
  }

  @override
  Future<List<ThreadSummary>> searchForumCache({
    required String query,
    String? boardId,
    bool soldOnly = false,
    int limit = 15,
  }) async => <ThreadSummary>[_sampleThread('t_cache', '本地历史 $query')];

  @override
  Future<List<AgentMemoryEntry>> searchLocalMemory({
    required String query,
    String scope = 'all',
    int days = 60,
    int limit = 15,
  }) async => <AgentMemoryEntry>[
    AgentMemoryEntry(
      sourceType: 'summary',
      title: '历史摘要：$query',
      dateKey: '2026-12-01',
      snippet: '曾总结过该主题的关键参数',
      threadId: 't_mem',
    ),
  ];

  @override
  Future<List<UserThreadItem>> getAuthorThreads(
    String userId, {
    int limit = 10,
    LlmCancelToken? cancelToken,
  }) async => <UserThreadItem>[
    UserThreadItem(
      threadId: 't_author_1',
      title: '出闲置 Mac Mini M4 3200包邮',
      boardId: '6',
      boardName: 'Buy & Sell',
      authorId: userId,
      authorName: 'op_author',
      createdDate: DateTime.utc(2026, 11, 20),
      replyCount: 14,
      viewCount: 280,
      lastPostAt: DateTime.utc(2026, 12, 1),
      lastPosterName: 'buyer',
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
  readingFootprint(String dateKey, {int minReplyDelta = 5}) async {
    if (!hasFootprint) {
      return (
        reads: const <DailyFootprint>[],
        activeSeconds: 0,
        alerts: const <({ThreadSummary thread, int delta})>[],
      );
    }
    return (
      reads: <DailyFootprint>[
        (
          source: const EditionSource(
            't_read',
            '2',
            '昨日已读长帖',
            excerpt: '首楼摘录',
            lastReadPostId: 'p10',
          ),
          repliesSeen: 20,
        ),
      ],
      activeSeconds: 900,
      alerts: <({ThreadSummary thread, int delta})>[
        (thread: _sampleThread('t_read', '昨日已读长帖', replies: 35), delta: 15),
      ],
    );
  }
}

final class _FakeAdapter implements ForumAdapter {
  @override
  String get siteId => '4d4y';
  @override
  String get displayName => '4D4Y';
  @override
  Set<ForumCapability> get capabilities => const {};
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
  Uri threadWebUri(String threadId, {String? postId}) => postId != null
      ? Uri.parse(
          'https://www.4d4y.com/forum/redirect.php?goto=findpost&ptid=$threadId&pid=$postId',
        )
      : Uri.parse('https://www.4d4y.com/forum/viewthread.php?tid=$threadId');
  @override
  Uri? avatarUri(String userId) => null;
  @override
  Future<void> close() async {}
}

void main() {
  group('Unified 5-tool DejavuVfsToolset & PromptRegistry cutover', () {
    test(
      'exposes 5 orthogonal tools (sql, sh, forum_sync, web_search, fetch_url), enforces 3-call remote search cap, and resolves VFS paths',
      () async {
        final forum = _RichAgentForumContext();
        final citations = AiCitationCollector();
        final token = LlmCancelToken();
        final toolset = DejavuVfsToolset(
          forum: forum,
          citations: citations,
          cancelToken: token,
        );

        expect(toolset.allTools().length, 5);
        expect(toolset.buildTools(webEnabled: true).length, 5);
        expect(toolset.buildTools(webEnabled: false).length, 3);
        expect(
          toolset
              .buildTools(webEnabled: false, remoteForumEnabled: false)
              .length,
          2,
        );

        // 1. forum_sync(board_delta)
        final deltaRes = (await toolset.forumSyncTool()(<String, dynamic>{
          'action': 'board_delta',
          'board_id': 'Discovery',
          'hours': 24,
        })).output;
        expect(deltaRes['ok'], isTrue);
        expect(deltaRes['saved_to'], '/tmp/board_delta.tsv');

        // 2. forum_sync(search_remote) + 3-call session cap
        final syncTool = toolset.forumSyncTool();
        for (var i = 0; i < 3; i++) {
          final r = (await syncTool(<String, dynamic>{
            'action': 'search_remote',
            'query': 'Mac Mini',
          })).output;
          expect(r['ok'], isTrue);
          expect(r['remote_used'], isTrue);
        }
        final capped = (await syncTool(<String, dynamic>{
          'action': 'search_remote',
          'query': 'Mac Mini',
        })).output;
        expect(capped['ok'], isFalse);
        expect(capped['error'], contains('上限'));

        // 3. forum_sync(fetch_thread, delta) -> materializes into /threads/t_other/
        final deltaFetch = (await syncTool(<String, dynamic>{
          'action': 'fetch_thread',
          'thread_id': 't_other',
          'mode': 'delta',
        })).output;
        expect(deltaFetch['ok'], isTrue);

        final shRes = (await toolset.shTool()(<String, dynamic>{
          'command': 'cat /threads/t_other/op.md',
        })).output;
        expect(shRes['ok'], isTrue);
        expect(shRes['stdout'], contains('cite: [T'));

        // 4. forum_sync(fetch_author) + invalid uid handling
        final authorRes = (await syncTool(<String, dynamic>{
          'action': 'fetch_author',
          'user_id': '10086',
        })).output;
        expect(authorRes['ok'], isTrue);
        expect(authorRes['count'], 1);

        final badAuthor = (await syncTool(<String, dynamic>{
          'action': 'fetch_author',
          'user_id': 'not_a_uid',
        })).output;
        expect(badAuthor['ok'], isFalse);

        // Verify PromptRegistry defines all 5 VFS/Web tool schemas & scenarios
        const registry = PromptRegistry();
        expect(registry.forKey(AiPromptKey.dailyDelta), isNotNull);
        expect(registry.forKey(AiPromptKey.dailyTriage), isNotNull);
        expect(registry.forKey(AiPromptKey.dailyPersonalRecap), isNotNull);
        expect(registry.forKey(AiPromptKey.forumGlobalQa), isNotNull);
        expect(registry.forKey(AiPromptKey.agentVfsToolGuide), isNotNull);
        expect(registry.forKey(AiPromptKey.toolSql), isNotNull);
        expect(registry.forKey(AiPromptKey.toolSh), isNotNull);
        expect(registry.forKey(AiPromptKey.toolForumSync), isNotNull);
        expect(registry.forKey(AiPromptKey.toolWebSearch), isNotNull);
        expect(registry.forKey(AiPromptKey.toolFetchUrl), isNotNull);
      },
    );
  });

  group('ForumResearchAgent workflows & Obsidian export', () {
    test(
      'runDailyDelta prepends independent trajectory nodes and strips followups',
      () async {
        final store = _InMemoryLivingStore();
        final ledger = _InMemoryUsageLedger();
        final forum = _RichAgentForumContext();

        var now = DateTime.utc(2026, 12, 3, 6, 0);
        final provider = _StubLlmProvider(<String>[
          '{"selected":["t_new","t_surge","t_read"],"deep_read_ids":["t_new"],"clusters":[{"topic":"Mac Mini","ids":["t_new"],"reason":"低价成交"}]}',
          '### [行情异动] Mac Mini M4 跌破 3500\n二手区出现多笔低价成交 [T1]\n$followupMarker\n- 最低成交价是多少？\n- 16G 够用吗？',
          '{"selected":["t_surge"],"deep_read_ids":["t_surge"],"clusters":[{"topic":"NAS","ids":["t_surge"],"reason":"实测反转"}]}',
          '### [剧情反转] NAS 静音硬盘实测反转\n原帖楼主更新了噪音曲线 [T2]',
        ]);

        final agent = ForumResearchAgent(
          request: EditorialRequest(
            provider: provider,
            usageLedger: ledger,
            model: 'stub-model',
            clock: () => now,
          ),
          store: store,
          forum: forum,
          clock: () => now,
        );

        final streamed = StringBuffer();
        final first = await agent.runDailyDelta(
          dateKey: '2026-12-03',
          onDelta: streamed.write,
        );
        expect(streamed.toString(), isNot(contains(followupMarker)));
        expect(first.payload.timelineEntries, hasLength(1));
        expect(first.payload.timelineEntries.first.items.single.tag, '行情异动');
        expect(first.payload.suggestedFollowups, hasLength(2));

        // Run a second delta later in the day; first node & its steps remain intact.
        now = DateTime.utc(2026, 12, 3, 13, 0);
        final second = await agent.runDailyDelta(dateKey: '2026-12-03');
        expect(second.payload.timelineEntries, hasLength(2));
        expect(second.payload.timelineEntries[0].items.single.tag, '剧情反转');
        expect(second.payload.timelineEntries[1].items.single.tag, '行情异动');
        expect(
          second.payload.timelineEntries[0].id,
          isNot(second.payload.timelineEntries[1].id),
        );
      },
    );

    test(
      'runHistoricalDaily conditionally builds PersonalRecap when footprint exists and omits it otherwise',
      () async {
        final store = _InMemoryLivingStore();
        final ledger = _InMemoryUsageLedger();
        final forum = _RichAgentForumContext(hasFootprint: true);
        final provider = _StubLlmProvider(<String>[
          '### [新爆热帖] 昨日社区讨论\n社区热议硬盘降价 [T1]',
          '## 当日阅读脉络\n昨日集中关注硬件评测。\n## 已读更新 · 剧情续报\n昨日已读长帖 新增结论。\n## 未读补看 · 遗珠精选\n推荐补看。',
          '### [新爆热帖] 无足迹日讨论\n补课版时间轴 [T1]',
        ]);

        final agent = ForumResearchAgent(
          request: EditorialRequest(
            provider: provider,
            usageLedger: ledger,
            model: 'stub-model',
          ),
          store: store,
          forum: forum,
        );

        final withFootprint = await agent.runHistoricalDaily(
          dateKey: '2026-12-02',
        );
        expect(withFootprint.payload.recap, isNotNull);
        expect(withFootprint.payload.recap!.readCount, 1);
        expect(withFootprint.payload.recap!.followups, hasLength(1));
        expect(withFootprint.payload.recap!.rawFootprints, hasLength(1));

        forum.hasFootprint = false;
        final withoutFootprint = await agent.runHistoricalDaily(
          dateKey: '2026-12-01',
        );
        expect(withoutFootprint.payload.recap, isNull);
        expect(withoutFootprint.payload.timelineEntries, hasLength(1));
      },
    );

    test(
      'askArtifact, askForumGlobal (local vs remote + multi-turn), cancel safety, and exportArtifactToMarkdown work end-to-end',
      () async {
        final store = _InMemoryLivingStore();
        final ledger = _InMemoryUsageLedger();
        final forum = _RichAgentForumContext();
        final provider = _StubLlmProvider(<String>[
          '推荐雷电 4 扩展坞 [T1]\n$followupMarker\n- 散热如何？',
          '纯本地缓存显示静音盘推荐红盘 Plus [T1]\n$followupMarker\n- 噪音实测多少分贝？',
          '补充远端查证：社区最新讨论也推荐红盘 Plus [T1]\n$followupMarker\n- 价格区间是多少？',
        ]);

        final agent = ForumResearchAgent(
          request: EditorialRequest(
            provider: provider,
            usageLedger: ledger,
            model: 'stub-model',
          ),
          store: store,
          forum: forum,
        );

        const daily = LivingArtifact(
          siteId: '4d4y',
          id: 'daily:2026-12-03',
          kind: LivingArtifactKind.daily,
          dateKey: '2026-12-03',
          title: '今日活版时间轴',
          payload: LivingArtifactPayload(
            timelineEntries: <TimelineDeltaEntry>[
              TimelineDeltaEntry(
                id: 'd1',
                windowLabel: '08:00 → 12:00',
                createdAtMs: 1000,
                watermarkFromMs: 500,
                watermarkToMs: 1000,
                markdown: '### [行情异动] Mac Mini M4 降价 [T1]',
              ),
            ],
            sources: <ArtifactSourceEntry>[
              ArtifactSourceEntry(
                key: 'T1',
                origin: ArtifactSourceOrigin.agentDiscovered,
                title: 'Mac Mini 原帖',
                threadId: '12345',
                postId: '67890',
              ),
            ],
          ),
          createdAtMs: 1000,
          updatedAtMs: 1000,
        );
        await store.save(daily);

        final asked = await agent.askArtifact(
          artifact: daily,
          question: '扩展坞推荐哪款？',
        );
        expect(asked.qaTurns, hasLength(1));
        expect(asked.qaTurns.single.answerMd, contains('雷电 4'));

        // 1. Pure-local AI Search (default includeRemoteForum: false)
        final localQa = await agent.askForumGlobal(
          question: '静音硬盘哪款好？',
          includeRemoteForum: false,
        );
        expect(localQa.kind, LivingArtifactKind.adHocQa);
        expect(localQa.qaTurns, hasLength(1));
        expect(localQa.qaTurns.single.isGlobalAsk, isFalse);
        expect(localQa.payload.suggestedFollowups, const ['噪音实测多少分贝？']);

        // 2. Multi-turn follow-up on the same adHocQa session with remote enabled
        final remoteFollowup = await agent.askForumGlobal(
          question: '帮我查全站最新口碑',
          existingSession: localQa,
          includeRemoteForum: true,
        );
        expect(remoteFollowup.id, localQa.id);
        expect(remoteFollowup.qaTurns, hasLength(2));
        expect(remoteFollowup.qaTurns.last.isGlobalAsk, isTrue);
        expect(remoteFollowup.qaTurns.last.answerMd, contains('红盘 Plus'));

        // 3. Cancellation preserves existing adHocQa session untouched
        final cancelled = LlmCancelToken()..cancel();
        await expectLater(
          () => agent.askForumGlobal(
            question: '被取消的问题',
            existingSession: remoteFollowup,
            cancelToken: cancelled,
          ),
          throwsA(isA<LlmCancelledException>()),
        );
        final persisted = await store.load('4d4y', localQa.id);
        expect(persisted?.qaTurns, hasLength(2));

        // 4. Obsidian Markdown export for Daily & AI Search
        final dailyMd = exportArtifactToMarkdown(asked, _FakeAdapter());
        expect(dailyMd, contains('---'));
        expect(dailyMd, contains('type: daily-chronicle'));
        expect(dailyMd, contains('## 溯源追问记录'));
        expect(dailyMd, contains('ptid=12345&pid=67890'));

        final qaMd = exportArtifactToMarkdown(remoteFollowup, _FakeAdapter());
        expect(qaMd, contains('type: ai-search-qa'));
      },
    );

    test(
      'askForumGlobal physically removes forum_sync tool when includeRemoteForum is false and enables it when true',
      () async {
        final capturedToolNames = <List<String>>[];
        final store = _InMemoryLivingStore();
        final ledger = _InMemoryUsageLedger();
        final forum = _RichAgentForumContext();
        final provider = _ToolCapturingGenkitProvider(
          onTools: (names) => capturedToolNames.add(names),
        );
        final agent = ForumResearchAgent(
          request: EditorialRequest(
            provider: provider,
            usageLedger: ledger,
            model: 'stub-genkit',
          ),
          store: store,
          forum: forum,
        );

        await agent.askForumGlobal(
          question: '仅查本地笔记',
          includeRemoteForum: false,
        );
        await agent.askForumGlobal(question: '查全站帖子', includeRemoteForum: true);

        expect(capturedToolNames, hasLength(2));
        expect(capturedToolNames[0], containsAll(<String>['sql', 'sh']));
        expect(capturedToolNames[0], isNot(contains('forum_sync')));
        expect(
          capturedToolNames[1],
          containsAll(<String>['sql', 'sh', 'forum_sync']),
        );
      },
    );

    test(
      'preserves old artifact on LlmOutputLimitException and LlmCancelledException',
      () async {
        final store = _InMemoryLivingStore();
        final ledger = _InMemoryUsageLedger();
        final forum = _RichAgentForumContext();

        const oldArtifact = LivingArtifact(
          siteId: '4d4y',
          id: 'daily:2026-12-03',
          kind: LivingArtifactKind.daily,
          dateKey: '2026-12-03',
          title: '保留旧版',
          payload: LivingArtifactPayload(
            timelineEntries: <TimelineDeltaEntry>[
              TimelineDeltaEntry(
                id: 'old_1',
                windowLabel: '旧节点',
                createdAtMs: 100,
                watermarkFromMs: 50,
                watermarkToMs: 100,
                markdown: '旧正文',
              ),
            ],
          ),
          createdAtMs: 100,
          updatedAtMs: 100,
        );
        await store.save(oldArtifact);

        final truncatedAgent = ForumResearchAgent(
          request: EditorialRequest(
            provider: _StubLlmProvider(const <String>[
              '被截断的正文',
            ], finishReason: 'length'),
            usageLedger: ledger,
            model: 'stub-model',
          ),
          store: store,
          forum: forum,
        );

        await expectLater(
          truncatedAgent.runDailyDelta(dateKey: '2026-12-03'),
          throwsA(isA<LlmOutputLimitException>()),
        );
        expect(ledger.records, hasLength(1));
        final stillOld = await store.loadDaily('4d4y', '2026-12-03');
        expect(stillOld!.payload.timelineEntries.single.id, 'old_1');

        final cancelled = LlmCancelToken()..cancel();
        await expectLater(
          truncatedAgent.runDailyDelta(
            dateKey: '2026-12-03',
            cancelToken: cancelled,
          ),
          throwsA(isA<LlmCancelledException>()),
        );
        expect(
          (await store.loadDaily(
            '4d4y',
            '2026-12-03',
          ))!.payload.timelineEntries.single.id,
          'old_1',
        );
      },
    );

    test(
      'Plan B 2-stage funnel: 100% title coverage across fid=2 & fid=6 sharding (>150), JSON parse fallback, quiet short-circuit, dual-stage ledger & scannedCatalog persistence',
      () async {
        final store = _InMemoryLivingStore();
        final ledger = _InMemoryUsageLedger();
        final seenPrompts = <String>[];

        final shardedForum = _BulkDeltaForumContext(
          fid2Count: 105,
          fid6Count: 75,
        );
        final recordingProvider = _RecordingStubLlmProvider(
          responses: <String>[
            // Shard 1 (fid=2, 105 threads) valid JSON selecting a 0-reply gem
            r'''```json
{"selected":["20001","20002"],"deep_read_ids":["20001"],"clusters":[{"topic":"硬件实测","ids":["20001"],"reason":"0回复高价值新帖"}]}
```''',
            // Shard 2 (fid=6, 75 threads) valid JSON
            '{"selected":["60001"],"deep_read_ids":["60001"],"clusters":[{"topic":"交易好价","ids":["60001"],"reason":"高性价比二手"}]}',
            // Stage 2 chief editor prose
            '''### [新爆热帖] 实测 0 回复新帖 [T1]
正文引用 [T1] 与交易帖 [T106]。''',
          ],
          onMessages: (msgs) => seenPrompts.add(
            msgs.map((m) => m.content).join(String.fromCharCode(10)),
          ),
        );

        final agent = ForumResearchAgent(
          request: EditorialRequest(
            provider: recordingProvider,
            usageLedger: ledger,
            model: 'stub-model',
          ),
          store: store,
          forum: shardedForum,
        );

        final artifact = await agent.runDailyDelta(dateKey: '2026-12-04');
        // 2 Stage 1 shards + 1 Stage 2 editorial call = 3 usage ledger entries
        expect(ledger.records, hasLength(3));
        // Every single thread ID across fid=2 and fid=6 appeared in Stage 1 prompts (100% title coverage)
        final stage1Combined = seenPrompts
            .take(2)
            .join(String.fromCharCode(10));
        expect(stage1Combined, contains('tid=20001'));
        expect(stage1Combined, contains('tid=20105'));
        expect(stage1Combined, contains('tid=60001'));
        expect(stage1Combined, contains('tid=60075'));
        // Watermark max tid persisted
        expect(artifact.watermarkMaxTid, 60075);
        // Zero-token scannedCatalog persisted with all 180 threads
        final entry = artifact.payload.timelineEntries.first;
        expect(entry.scannedCatalog, hasLength(180));
        expect(
          entry.scannedCatalog.where((e) => e.featured).length,
          greaterThanOrEqualTo(1),
        );
        expect(entry.runId, isNotNull);

        // Fallback test: when Stage 1 returns malformed JSON, local heuristic fallback keeps Stage 2 running cleanly
        final fallbackProvider = _RecordingStubLlmProvider(
          responses: <String>[
            'not valid json at all',
            'not valid json either',
            '''### [新爆热帖] 降级兜底成稿
成功基于启发式候选完成撰写 [T1]''',
          ],
          onMessages: (_) {},
        );
        final fallbackAgent = ForumResearchAgent(
          request: EditorialRequest(
            provider: fallbackProvider,
            usageLedger: ledger,
            model: 'stub-model',
          ),
          store: store,
          forum: shardedForum,
        );
        final fallbackArtifact = await fallbackAgent.runDailyDelta(
          dateKey: '2026-12-05',
        );
        expect(
          fallbackArtifact.payload.timelineEntries.first.markdown,
          contains('降级兜底成稿'),
        );

        // Quiet window short-circuit: 0 candidates consumes 0 LLM calls
        final quietForum = _BulkDeltaForumContext(fid2Count: 0, fid6Count: 0);
        final ledgerBeforeQuiet = ledger.records.length;
        final quietAgent = ForumResearchAgent(
          request: EditorialRequest(
            provider: fallbackProvider,
            usageLedger: ledger,
            model: 'stub-model',
          ),
          store: store,
          forum: quietForum,
        );
        final quietArtifact = await quietAgent.runDailyDelta(
          dateKey: '2026-12-06',
        );
        expect(ledger.records.length, ledgerBeforeQuiet);
        expect(
          quietArtifact.payload.timelineEntries.first.markdown,
          contains('暂无显著新增或异动'),
        );
      },
    );

    test(
      'AiRunTraceController aggregates stages, LLM turns, tool calls, reasoning, per-message bounded structuredMessages, and redacts secrets',
      () {
        final observer = _CapturingRunObserver();
        final ctrl = AiRunTraceController(
          observer: observer,
          runId: 'run_test_1',
          feature: 'dailyChronicle',
          title: '今日活版增量 · 16:00',
          model: 'deepseek-reasoner',
          scrub: (s) => s.replaceAll('my-secret-token', '[REDACTED]'),
        );

        ctrl.recordStage(
          name: 'Stage 0 · 扫描',
          durationMs: 42,
          summary: '扫入 140 帖',
          metrics: const {'totalScanned': 140},
        );
        ctrl.recordToolCall(
          toolName: 'read_thread_delta',
          input: {'thread_id': '3477894', 'api_key': 'sk-secret12345'},
          output: {'ok': true, 'body': 'Bearer my-secret-token hello'},
          durationMs: 120,
          status: 'ok',
          summary: '读取 12 楼',
        );

        final recorder = LlmTraceRecorder(
          observer,
          'deepseek',
          'deepseek-reasoner',
          'genkitStream',
          'dailyChronicle',
          <LlmMessage>[
            const LlmMessage.system('System prompt with sk-secret12345'),
            LlmMessage.user('A' * 30000),
          ],
          'responses',
          (s) => s.replaceAll('my-secret-token', '[REDACTED]'),
          runId: 'run_test_1',
          stageLabel: 'Stage 2',
          protocol: 'responses',
          onFinished: ctrl.recordLlmTurn,
        );
        recorder.addReasoning('Thinking step with my-secret-token');
        recorder.addToolCall(
          id: 'call_1',
          name: 'read_thread_delta',
          arguments: '{"thread_id":"3477894"}',
        );
        recorder.add('Final editorial output');
        recorder.usage = const LlmUsage(
          promptTokens: 500,
          completionTokens: 150,
          cachedTokens: 200,
        );
        recorder.finish(null);

        ctrl.finish(
          status: 'completed',
          finalOutputPreview: 'Final editorial output',
        );

        expect(observer.started, hasLength(1));
        expect(observer.spans, hasLength(3));
        expect(observer.finished, hasLength(1));
        final run = observer.finished.single;
        expect(run.llmTurnCount, 1);
        expect(run.toolCallCount, 1);
        expect(run.totalPromptTokens, 500);
        expect(run.totalCompletionTokens, 150);
        expect(run.totalCachedTokens, 200);
        expect(run.protocol, 'responses');

        final llmSpan = run.spans.last;
        expect(
          llmSpan.llmEvent!.reasoningPreview,
          isNot(contains('my-secret-token')),
        );
        expect(llmSpan.llmEvent!.toolCalls.single.name, 'read_thread_delta');
        expect(llmSpan.llmEvent!.structuredMessages, hasLength(2));
        expect(llmSpan.llmEvent!.structuredMessages[0].truncated, isFalse);
        expect(llmSpan.llmEvent!.structuredMessages[1].truncated, isTrue);

        final jsonStr = run.toJson().toString();
        expect(jsonStr, isNot(contains('my-secret-token')));
        expect(jsonStr, isNot(contains('sk-secret12345')));
      },
    );

    test(
      'Plan B funnel on real scrubbed d-fid2.html + d-fid6.html fixtures covers 100% non-sticky titles and preserves cross-edition sources',
      () async {
        final fid2Bytes = await File(
          '../discuz7_adapter/test/fixtures/d-fid2.html',
        ).readAsBytes();
        final fid6Bytes = await File(
          '../discuz7_adapter/test/fixtures/d-fid6.html',
        ).readAsBytes();
        final fid2Page = DiscuzThreadListParser.parse(
          html_parser.parse(decodeGbkResponse(fid2Bytes)),
          boardId: '2',
          requestedPage: 1,
          mode: ThreadListMode.latest,
        );
        final fid6Page = DiscuzThreadListParser.parse(
          html_parser.parse(decodeGbkResponse(fid6Bytes)),
          boardId: '6',
          requestedPage: 1,
          mode: ThreadListMode.latest,
          isBuySellSection: true,
        );
        final realThreads = <ThreadSummary>[
          ...fid2Page.threads.where((t) => !t.isSticky),
          ...fid6Page.threads.where((t) => !t.isSticky),
        ];
        expect(realThreads.length, greaterThan(40));

        final store = _InMemoryLivingStore();
        final ledger = _InMemoryUsageLedger();
        final capturedUserPrompts = <String>[];
        final firstId = realThreads.first.id;
        final secondId = realThreads[1].id;
        final provider = _RecordingStubLlmProvider(
          responses: <String>[
            '{"selected":["$firstId","$secondId"],"deep_read_ids":["$firstId"],"clusters":[{"topic":"真实样本直通","ids":["$firstId"],"reason":"真帖验证"}]}',
            '### [新爆热帖] 真实样本首刊报道\n围绕真实版面样本展开 [¶ T1·#1]。',
          ],
          onMessages: (msgs) => capturedUserPrompts.add(msgs.last.content),
        );
        final forum = _FixtureDeltaForumContext(realThreads);
        final agent = ForumResearchAgent(
          request: EditorialRequest(
            provider: provider,
            usageLedger: ledger,
            model: 'stub-model',
          ),
          store: store,
          forum: forum,
        );

        final artifact = await agent.runDailyDelta(dateKey: '2026-12-07');
        final entry = artifact.payload.timelineEntries.single;
        expect(entry.scannedCatalog.length, realThreads.length);
        // 100% of real fixture thread IDs appear in Stage 1 triage prompt.
        for (final t in realThreads) {
          expect(capturedUserPrompts.first, contains('tid=${t.id}'));
        }
        // Compound citation [¶ T1·#1] marks firstId as featured.
        expect(
          entry.scannedCatalog
              .firstWhere((e) => e.threadId == firstId)
              .featured,
          isTrue,
        );
        expect(artifact.watermarkMaxTid, isNotNull);
        expect(
          artifact.payload.sources.map((s) => s.threadId),
          contains(firstId),
        );

        // Second edition referencing a different thread must NOT overwrite Edition 1's source.
        final provider2 = _RecordingStubLlmProvider(
          responses: <String>[
            '{"selected":["$secondId"],"deep_read_ids":[],"clusters":[]}',
            '### [新爆热帖] 二刊新动态\n跟进第二篇 [T1]。',
          ],
          onMessages: (_) {},
        );
        final agent2 = ForumResearchAgent(
          request: EditorialRequest(
            provider: provider2,
            usageLedger: ledger,
            model: 'stub-model',
          ),
          store: store,
          forum: _FixtureDeltaForumContext([realThreads[1]]),
        );
        final artifact2 = await agent2.runDailyDelta(dateKey: '2026-12-07');
        expect(
          artifact2.payload.sources.map((s) => s.threadId),
          containsAll(<String>[firstId, secondId]),
        );
      },
    );

    test(
      'Daily Stage 1 semantic triage honors configured budget.maxOutputTokens instead of clamping to 900',
      () async {
        final store = _InMemoryLivingStore();
        final ledger = _InMemoryUsageLedger();
        final seenMaxTokens = <int?>[];
        final provider = _MaxTokensCapturingProvider(
          responses: const <({String text, String? finishReason})>[
            (
              text:
                  '{"selected":["20001"],"deep_read_ids":["20001"],"clusters":[]}',
              finishReason: 'stop',
            ),
            (text: '### [新爆热帖] 首篇动态\n测试内容 [T1]。', finishReason: 'stop'),
          ],
          onMaxTokens: seenMaxTokens.add,
        );
        final agent = ForumResearchAgent(
          request: EditorialRequest(
            provider: provider,
            usageLedger: ledger,
            model: 'stub-reasoning-model',
            budget: const AiBudgetConfig(maxOutputTokens: 3200),
          ),
          store: store,
          forum: _BulkDeltaForumContext(fid2Count: 3, fid6Count: 0),
        );

        await agent.runDailyDelta(dateKey: '2026-12-07');
        expect(seenMaxTokens, isNotEmpty);
        expect(seenMaxTokens.first, 3200);

        // When Stage 1 itself hits length truncation, the thrown exception must
        // report the user's actual configured limit (3200), never a hardcoded 900.
        final truncatingProvider = _MaxTokensCapturingProvider(
          responses: const <({String text, String? finishReason})>[
            (text: '{"selected":["20001"', finishReason: 'length'),
          ],
          onMaxTokens: (_) {},
        );
        final truncatingAgent = ForumResearchAgent(
          request: EditorialRequest(
            provider: truncatingProvider,
            usageLedger: ledger,
            model: 'stub-reasoning-model',
            budget: const AiBudgetConfig(maxOutputTokens: 3200),
          ),
          store: _InMemoryLivingStore(),
          forum: _BulkDeltaForumContext(fid2Count: 3, fid6Count: 0),
        );
        await expectLater(
          () => truncatingAgent.runDailyDelta(dateKey: '2026-12-07'),
          throwsA(
            isA<LlmOutputLimitException>().having(
              (e) => e.limit,
              'limit',
              3200,
            ),
          ),
        );
      },
    );

    test(
      'member profile tools validate inputs, register idempotent [P#], and runMemberProfile handles Stage 0, zero-cache short-circuit, sparse hint, cancellation, and multi-turn QA',
      () async {
        final citations = AiCitationCollector();
        final p1 = citations.registerMemberPost(
          postId: 'post_10',
          threadId: 't_10',
          threadTitle: '咖啡机评测',
          floor: 4,
          excerpt: '辣妈 Micra 预热很快',
          meta: 'Discovery · 他帖回帖 · 2026-12-01',
        );
        final p1Again = citations.registerMemberPost(
          postId: 'post_10',
          threadId: 't_10',
          threadTitle: '咖啡机评测',
          floor: 4,
          excerpt: '辣妈 Micra 预热很快，而且蒸汽强劲',
          meta: 'Discovery · 他帖回帖 · 2026-12-01',
        );
        expect(p1.key, 'P1');
        expect(p1Again.key, 'P1');
        expect(p1Again.excerpt, contains('蒸汽强劲'));

        final forum = _MemberProfileForumContext(
          stats: AgentMemberActivityStats(
            userId: '141634',
            profile: UserProfile(
              userId: '141634',
              username: 'hummer',
              fetchedAt: DateTime.utc(2026, 12, 8),
              postCount: 200,
              digestCount: 3,
              postLevelTitle: '老司机',
            ),
            cachedTotalPosts: 8,
            starterOpCount: 2,
            opReplyCount: 1,
            otherReplyCount: 5,
            distinctThreadCount: 4,
            coverageRatio: 0.04,
            earliestPostAt: DateTime.utc(2026, 10, 1),
            latestPostAt: DateTime.utc(2026, 12, 7),
            boardBreakdown: const <AgentMemberBoardStat>[
              AgentMemberBoardStat(
                boardId: '2',
                boardName: 'Discovery',
                totalPosts: 6,
                starterOpCount: 2,
                replyCount: 4,
              ),
            ],
            hourlyCounts: List<int>.generate(24, (h) => h == 22 ? 5 : 0),
            avgChars: 120,
            medianChars: 96,
            quoteReplyRatio: 0.5,
            imagePostRatio: 0.25,
            editRatio: 0.125,
            topClients: const <({String client, int count})>[
              (client: 'iPhone', count: 6),
            ],
            latestCachedPostAtMs: DateTime.utc(
              2026,
              12,
              7,
            ).millisecondsSinceEpoch,
          ),
          posts: <AgentMemberCachedPost>[
            AgentMemberCachedPost(
              postId: 'mp_1',
              threadId: 't_coffee',
              boardId: '2',
              boardName: 'Discovery',
              threadTitle: '家用半自动咖啡机推荐',
              floor: 12,
              role: 'otherReply',
              postedAt: DateTime.utc(2026, 12, 7, 22, 0),
              plainText: '用了两年辣妈，维护省心但价格偏贵。',
              quotedAuthor: 'op_user',
              quotedExcerpt: '预算两万以内推荐哪款？',
              imageCount: 0,
              charCount: 18,
            ),
          ],
        );

        final vfsCitations = AiCitationCollector();
        final toolset = DejavuVfsToolset(
          forum: forum,
          citations: vfsCitations,
          cancelToken: LlmCancelToken(),
          focus: const ForumVfsFocus(currentMemberId: '141634'),
        );
        final profileOut = (await toolset.shTool()(<String, dynamic>{
          'command':
              'cat /current/member/profile.md && cat /current/member/posts.tsv',
        })).output;
        expect(profileOut['ok'], isTrue);
        expect(profileOut['stdout'], contains('hummer'));
        expect(profileOut['stdout'], contains('[P1]'));
        expect(vfsCitations.sources.any((c) => c.key == 'P1'), isTrue);
        // 1. Run normal Stage 0 member profile generation
        final store = _InMemoryLivingStore();
        final ledger = _InMemoryUsageLedger();
        final provider = _StubLlmProvider(<String>[
          '> **一句话侧写**：偏爱咖啡与实测分享的温和理性老友。\n\n'
              '## 活跃领域与关注焦点\n'
              '长期活跃于 Discovery 版块，热衷讨论咖啡器具体验 [P1]。\n\n'
              '## 样本边界说明\n'
              '基于本地 8 条缓存发言分析。\n'
              '$followupMarker\n'
              '- TA推荐过哪些咖啡器具\n'
              '- TA在交易区风格如何\n'
              '- TA还关注哪些数码话题',
          '根据 [P1]，TA 认为辣妈用起来省心但价格偏贵。\n'
              '$followupMarker\n'
              '- TA还聊过磨豆机吗\n'
              '- TA对国产咖啡机怎么看\n'
              '- TA有出过闲置吗',
        ]);
        final agent = ForumResearchAgent(
          request: EditorialRequest(
            provider: provider,
            usageLedger: ledger,
            model: 'stub-model',
          ),
          store: store,
          forum: forum,
        );
        final deltas = <String>[];
        final profileArt = await agent.runMemberProfile(
          userId: '141634',
          username: 'hummer',
          onDelta: deltas.add,
        );
        expect(profileArt.id, 'member:141634');
        expect(profileArt.kind, LivingArtifactKind.memberProfile);
        expect(profileArt.payload.portraitOneLiner, '偏爱咖啡与实测分享的温和理性老友。');
        expect(profileArt.payload.suggestedFollowups, hasLength(3));
        expect(profileArt.payload.sources.any((s) => s.key == 'P1'), isTrue);
        expect(profileArt.watermarkMs, forum.stats.latestCachedPostAtMs);
        expect(deltas.join(), isNot(contains(followupMarker)));

        // 2. Follow-up Q&A preserves main profile & appends qaTurn
        final qaArt = await agent.runMemberProfileQa(
          userId: '141634',
          username: 'hummer',
          question: 'TA 对辣妈咖啡机评价如何？',
          existingProfile: profileArt,
        );
        expect(qaArt.qaTurns, hasLength(1));
        expect(qaArt.payload.summaryMd, profileArt.payload.summaryMd);
        expect(qaArt.qaTurns.single.answerMd, contains('[P1]'));

        // 3. Cancellation preserves existing artifact untouched
        final cancelledToken = LlmCancelToken()..cancel();
        await expectLater(
          () => agent.runMemberProfile(
            userId: '141634',
            username: 'hummer',
            cancelToken: cancelledToken,
          ),
          throwsA(isA<LlmCancelledException>()),
        );
        final storedAfterCancel = await store.load('4d4y', 'member:141634');
        expect(storedAfterCancel?.qaTurns.length, 1);

        // 4. Zero-cache + zero-remote short-circuits at zero tokens
        final emptyForum = _MemberProfileForumContext(
          stats: const AgentMemberActivityStats(userId: '7777'),
          posts: const <AgentMemberCachedPost>[],
          remoteThreads: const <UserThreadItem>[],
        );
        final zeroCallsBefore = provider.calls;
        final emptyAgent = ForumResearchAgent(
          request: EditorialRequest(
            provider: provider,
            usageLedger: ledger,
            model: 'stub-model',
          ),
          store: store,
          forum: emptyForum,
        );
        final emptyArt = await emptyAgent.runMemberProfile(
          userId: '7777',
          username: 'ghost',
        );
        expect(provider.calls, zeroCallsBefore);
        expect(emptyArt.payload.summaryMd, contains('暂无足够公开记录'));

        // 5. Full prompt preview for memberProfile & memberProfileQa
        final preview = composeFullSystemPromptPreview(
          registry: const PromptRegistry(),
          scenarioKey: AiPromptKey.memberProfile,
        );
        expect(
          preview.tools.map((t) => t.name),
          containsAll(<String>['sql', 'sh', 'forum_sync']),
        );
      },
    );
  });
}

class _MaxTokensCapturingProvider implements LlmProvider {
  _MaxTokensCapturingProvider({
    required this.responses,
    required this.onMaxTokens,
  });

  final List<({String text, String? finishReason})> responses;
  final void Function(int? maxTokens) onMaxTokens;
  int _idx = 0;

  @override
  String get id => 'max-tokens-stub';

  @override
  Future<LlmResponse> chat(
    List<LlmMessage> messages, {
    LlmOptions? opts,
    LlmCancelToken? cancelToken,
  }) async {
    onMaxTokens(opts?.maxTokens);
    final next =
        responses[_idx < responses.length ? _idx++ : responses.length - 1];
    return LlmResponse(
      text: next.text,
      finishReason: next.finishReason,
      usage: const LlmUsage(promptTokens: 40, completionTokens: 20),
    );
  }

  @override
  Stream<LlmChunk> stream(
    List<LlmMessage> messages, {
    LlmOptions? opts,
    LlmCancelToken? cancelToken,
  }) async* {
    onMaxTokens(opts?.maxTokens);
    final next =
        responses[_idx < responses.length ? _idx++ : responses.length - 1];
    yield LlmChunk(
      text: next.text,
      finishReason: next.finishReason,
      usage: const LlmUsage(promptTokens: 40, completionTokens: 20),
    );
  }

  @override
  Future<List<String>> listModels({LlmCancelToken? cancelToken}) async =>
      const <String>['stub-reasoning-model'];

  @override
  Future<Duration> testConnection({LlmCancelToken? cancelToken}) async =>
      const Duration(milliseconds: 5);

  @override
  void close() {}
}

class _FixtureDeltaForumContext extends _RichAgentForumContext {
  _FixtureDeltaForumContext(this.threads);
  final List<ThreadSummary> threads;

  @override
  Future<AgentBoardDeltaResult> getBoardDelta({
    String? boardId,
    required DateTime since,
    double minVelocity = 1.5,
    bool unreadOnly = false,
    int? prevMaxTid,
    Map<String, int> previouslyReportedReplyCounts = const <String, int>{},
    int limit = 250,
    LlmCancelToken? cancelToken,
  }) async {
    int? maxTid;
    for (final t in threads) {
      final parsed = int.tryParse(t.id);
      if (parsed != null && (maxTid == null || parsed > maxTid)) {
        maxTid = parsed;
      }
    }
    return AgentBoardDeltaResult(
      newThreads: threads,
      surgingThreads: const [],
      updatedReadThreads: const [],
      totalScanned: threads.length,
      totalNew: threads.length,
      totalSurging: 0,
      totalUpdatedRead: 0,
      maxObservedTid: maxTid,
    );
  }
}

class _CapturingRunObserver implements AiRunTraceObserver {
  final List<AiRunTrace> started = <AiRunTrace>[];
  final List<AiTraceSpan> spans = <AiTraceSpan>[];
  final List<AiRunTrace> finished = <AiRunTrace>[];
  final List<LlmTraceEvent> events = <LlmTraceEvent>[];

  @override
  void onTrace(LlmTraceEvent event) => events.add(event);

  @override
  void onRunStart(AiRunTrace run) => started.add(run);

  @override
  void onRunSpan(String runId, AiTraceSpan span) => spans.add(span);

  @override
  void onRunFinish(AiRunTrace run) => finished.add(run);
}

class _RecordingStubLlmProvider extends _StubLlmProvider {
  _RecordingStubLlmProvider({
    required List<String> responses,
    required this.onMessages,
  }) : super(responses);

  final void Function(List<LlmMessage> messages) onMessages;

  @override
  Future<LlmResponse> chat(
    List<LlmMessage> messages, {
    LlmOptions? opts,
    LlmCancelToken? cancelToken,
  }) {
    onMessages(messages);
    return super.chat(messages, opts: opts, cancelToken: cancelToken);
  }

  @override
  Stream<LlmChunk> stream(
    List<LlmMessage> messages, {
    LlmOptions? opts,
    LlmCancelToken? cancelToken,
  }) {
    onMessages(messages);
    return super.stream(messages, opts: opts, cancelToken: cancelToken);
  }
}

class _BulkDeltaForumContext extends _RichAgentForumContext {
  _BulkDeltaForumContext({required this.fid2Count, required this.fid6Count});

  final int fid2Count;
  final int fid6Count;

  @override
  Future<AgentBoardDeltaResult> getBoardDelta({
    String? boardId,
    required DateTime since,
    double minVelocity = 1.5,
    bool unreadOnly = false,
    int? prevMaxTid,
    Map<String, int> previouslyReportedReplyCounts = const <String, int>{},
    int limit = 250,
    LlmCancelToken? cancelToken,
  }) async {
    final threads = <ThreadSummary>[
      for (var i = 1; i <= fid2Count; i++)
        ThreadSummary(
          id: '${20000 + i}',
          boardId: '2',
          title: 'Discovery 新帖 #$i${i == 1 ? '（0回复干货）' : ''}',
          authorName: 'u_$i',
          authorId: '$i',
          createdDate: DateTime.utc(2026, 12, 4),
          replyCount: i == 1 ? 0 : i % 20,
          viewCount: 100 + i,
          lastPostAt: DateTime.utc(2026, 12, 4, 10),
          lastPosterName: 'b',
        ),
      for (var i = 1; i <= fid6Count; i++)
        ThreadSummary(
          id: '${60000 + i}',
          boardId: '6',
          title: '出闲置显卡 #$i 3200包邮',
          authorName: 'seller_$i',
          authorId: '${100 + i}',
          createdDate: DateTime.utc(2026, 12, 4),
          replyCount: i % 10,
          viewCount: 80 + i,
          lastPostAt: DateTime.utc(2026, 12, 4, 11),
          lastPosterName: 'buyer',
          tradeSignal: const TradeSignal(
            kind: TradeKind.sell,
            priceText: '¥3200',
          ),
        ),
    ];
    final maxTid = threads.isEmpty ? null : 60000 + fid6Count;
    return AgentBoardDeltaResult(
      newThreads: threads,
      totalScanned: threads.length,
      totalNew: threads.length,
      totalSurging: 0,
      totalUpdatedRead: 0,
      maxObservedTid: maxTid,
    );
  }
}

class _MemberProfileForumContext extends _RichAgentForumContext {
  _MemberProfileForumContext({
    required this.stats,
    required this.posts,
    this.remoteThreads,
  });

  final AgentMemberActivityStats stats;
  final List<AgentMemberCachedPost> posts;
  final List<UserThreadItem>? remoteThreads;

  @override
  Future<AgentMemberActivityStats> getUserActivityStats(String userId) async =>
      stats;

  @override
  Future<List<AgentMemberCachedPost>> getUserCachedPosts(
    String userId, {
    String role = 'all',
    String? boardId,
    String sort = 'diverse',
    int limit = 15,
    int offset = 0,
  }) async => posts.skip(offset).take(limit).toList();

  @override
  Future<List<AgentMemberCachedPost>> searchUserCachedPosts(
    String userId, {
    required String query,
    String? boardId,
    String role = 'all',
    int limit = 15,
  }) async {
    final q = query.toLowerCase();
    return posts
        .where(
          (p) =>
              p.threadTitle.toLowerCase().contains(q) ||
              p.plainText.toLowerCase().contains(q),
        )
        .take(limit)
        .toList();
  }

  @override
  Future<List<UserThreadItem>> getAuthorThreads(
    String userId, {
    int limit = 10,
    LlmCancelToken? cancelToken,
  }) async => remoteThreads ?? super.getAuthorThreads(userId, limit: limit);
}

class _ToolCapturingGenkitProvider implements GenkitCapableProvider {
  _ToolCapturingGenkitProvider({required this.onTools});

  final void Function(List<String> toolNames) onTools;

  @override
  String get id => 'tool-capturing-genkit';

  @override
  String get baseUrl => 'https://example.invalid/v1';

  @override
  String get defaultModel => 'stub-genkit';

  @override
  AiWebSearchConfig get webSearchConfig => const AiWebSearchConfig();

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
  }) {
    return gk.Model<Map<String, dynamic>>(
      name: 'stub/${modelOverride ?? defaultModel}',
      fn: (req, ctx) async {
        final names = (req.tools ?? const <gk.ToolDefinition>[])
            .map((t) => t.name)
            .toList();
        onTools(names);
        return gk.ModelResponse(
          finishReason: gk.FinishReason.stop,
          usage: gk.GenerationUsage(inputTokens: 30, outputTokens: 15),
          message: gk.Message(
            role: gk.Role.model,
            content: <gk.Part>[gk.TextPart(text: '已核验回答 [T1]')],
          ),
        );
      },
    );
  }

  @override
  Future<List<String>> listModels({LlmCancelToken? cancelToken}) async =>
      const <String>['stub-genkit'];

  @override
  Future<Duration> testConnection({LlmCancelToken? cancelToken}) async =>
      Duration.zero;

  @override
  Future<LlmResponse> chat(
    List<LlmMessage> messages, {
    LlmOptions? opts,
    LlmCancelToken? cancelToken,
  }) async => const LlmResponse(
    text: '已核验回答 [T1]',
    usage: LlmUsage(promptTokens: 30, completionTokens: 15),
  );

  @override
  Stream<LlmChunk> stream(
    List<LlmMessage> messages, {
    LlmOptions? opts,
    LlmCancelToken? cancelToken,
  }) async* {
    yield const LlmChunk(
      text: '已核验回答 [T1]',
      usage: LlmUsage(promptTokens: 30, completionTokens: 15),
      finishReason: 'stop',
    );
  }

  @override
  void close() {}
}
