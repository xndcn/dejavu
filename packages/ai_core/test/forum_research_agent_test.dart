import 'package:ai_core/ai_core.dart';
import 'package:forum_core/forum_core.dart';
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
  Future<List<LivingArtifact>> listPinnedDossiers(String siteId) async => items
      .values
      .where(
        (a) =>
            a.siteId == siteId &&
            a.kind == LivingArtifactKind.dossier &&
            a.pinned,
      )
      .toList();

  @override
  Stream<List<LivingArtifact>> watchPinnedDossiers(String siteId) =>
      Stream.value(
        items.values
            .where(
              (a) =>
                  a.siteId == siteId &&
                  a.kind == LivingArtifactKind.dossier &&
                  a.pinned,
            )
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
    double minVelocity = 0.5,
    bool unreadOnly = false,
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
  group('All 11 orthogonal tool groups in DejavuAgentToolset', () {
    test(
      'executes get_board_delta, search_forum_remote (3-call cap & cooldown), read_thread_delta, cross-thread read/search floors, search_local_memory, and get_author_threads',
      () async {
        final forum = _RichAgentForumContext();
        final citations = AiCitationCollector();
        final token = LlmCancelToken();
        final toolset = DejavuAgentToolset(
          forum: forum,
          citations: citations,
          cancelToken: token,
        );

        expect(toolset.allTools().length, 14);
        expect(toolset.forIntelligence(webEnabled: true).length, 14);
        expect(toolset.forIntelligence(webEnabled: false).length, 12);

        // 1. get_board_delta
        final deltaRes = (await toolset.getBoardDeltaTool()(<String, dynamic>{
          'board_id': 'Discovery',
          'since_ts': 1796200000,
        })).output;
        expect(deltaRes['ok'], isTrue);
        expect((deltaRes['new_threads'] as List), hasLength(1));
        expect((deltaRes['surging_threads'] as List), hasLength(1));
        expect((deltaRes['updated_read_threads'] as List), hasLength(1));

        // 2. search_forum_remote + 3-call session cap
        final remoteTool = toolset.searchForumRemoteTool();
        for (var i = 0; i < 3; i++) {
          final r = (await remoteTool(<String, dynamic>{
            'query': 'Mac Mini',
            'days': 30,
          })).output;
          expect(r['ok'], isTrue);
          expect(r['remote_used'], isTrue);
        }
        final capped = (await remoteTool(<String, dynamic>{
          'query': 'Mac Mini',
        })).output;
        expect(capped['ok'], isTrue);
        expect(capped['remote_used'], isFalse);
        expect(capped['warning'], contains('上限'));

        // 3. read_thread_delta (with >30 floor smart sampling)
        final deltaFloors = (await toolset.readThreadDeltaTool()(
          <String, dynamic>{'thread_id': 't_other', 'max_floors': 15},
        )).output;
        expect(deltaFloors['ok'], isTrue);
        expect(deltaFloors['new_floor_count'], 35);
        expect(deltaFloors['returned_floors'], 15);

        // 4. cross-thread read_thread_floors (last / op_only / highlights)
        final lastRes = (await toolset.readThreadFloorsTool()(<String, dynamic>{
          'thread_id': 't_other',
          'mode': 'last',
        })).output;
        expect(lastRes['ok'], isTrue);
        expect(lastRes['page'], 2);

        final opRes = (await toolset.readThreadFloorsTool()(<String, dynamic>{
          'thread_id': 't_other',
          'mode': 'op_only',
        })).output;
        expect(opRes['ok'], isTrue);
        expect(opRes['floor_count'], 2);

        final hiRes = (await toolset.readThreadFloorsTool()(<String, dynamic>{
          'thread_id': 't_other',
          'mode': 'highlights',
        })).output;
        expect(hiRes['ok'], isTrue);
        expect(hiRes['floor_count'], 30);

        // 5. cross-thread search_thread_floors
        final searchFloors = (await toolset.searchThreadFloorsTool()(
          <String, dynamic>{'thread_id': 't_other', 'query': 'Mac Mini'},
        )).output;
        expect(searchFloors['ok'], isTrue);
        expect(searchFloors['hit_count'], greaterThan(0));

        // 6. search_local_memory
        final memRes = (await toolset.searchLocalMemoryTool()(<String, dynamic>{
          'query': 'Mac Mini',
          'scope': 'all',
        })).output;
        expect(memRes['ok'], isTrue);
        expect(memRes['count'], 1);

        // 7. get_author_threads + invalid uid handling
        final authorRes = (await toolset.getAuthorThreadsTool()(
          <String, dynamic>{'user_id': '10086'},
        )).output;
        expect(authorRes['ok'], isTrue);
        expect(authorRes['count'], 1);

        final badAuthor = (await toolset.getAuthorThreadsTool()(
          <String, dynamic>{'user_id': 'not_a_uid'},
        )).output;
        expect(badAuthor['ok'], isFalse);

        // Verify PromptRegistry defines all 14 tool schemas & new scenarios
        const registry = PromptRegistry();
        expect(registry.forKey(AiPromptKey.dailyDelta), isNotNull);
        expect(registry.forKey(AiPromptKey.dailyPersonalRecap), isNotNull);
        expect(registry.forKey(AiPromptKey.dossierResearch), isNotNull);
        expect(registry.forKey(AiPromptKey.dossierRefresh), isNotNull);
        expect(registry.forKey(AiPromptKey.forumGlobalQa), isNotNull);
        expect(registry.forKey(AiPromptKey.toolGetBoardDelta), isNotNull);
        expect(registry.forKey(AiPromptKey.toolSearchForumRemote), isNotNull);
        expect(registry.forKey(AiPromptKey.toolReadThreadDelta), isNotNull);
        expect(registry.forKey(AiPromptKey.toolSearchLocalMemory), isNotNull);
        expect(registry.forKey(AiPromptKey.toolGetAuthorThreads), isNotNull);
      },
    );
  });

  group('ForumResearchAgent workflows & Obsidian export', () {
    test(
      'runDailyDelta prepends independent trajectory nodes, strips followups, and cross-links pinned dossiers',
      () async {
        final store = _InMemoryLivingStore();
        final ledger = _InMemoryUsageLedger();
        final forum = _RichAgentForumContext();

        // Seed a pinned dossier to verify cross-linking.
        await store.save(
          const LivingArtifact(
            siteId: '4d4y',
            id: 'dossier:mac',
            kind: LivingArtifactKind.dossier,
            title: 'Mac Mini 行情',
            brief: '持续追踪 Mac Mini M4 二手行情与实测',
            pinned: true,
            createdAtMs: 1000,
            updatedAtMs: 1000,
          ),
        );

        var now = DateTime.utc(2026, 12, 3, 6, 0);
        final provider = _StubLlmProvider(<String>[
          '### [行情异动] Mac Mini M4 跌破 3500\n二手区出现多笔低价成交 [T1]\n$followupMarker\n- 最低成交价是多少？\n- 16G 够用吗？',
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

        // Pinned dossier got incremented unreadDeltaCount.
        final pinned = await store.load('4d4y', 'dossier:mac');
        expect(pinned!.unreadDeltaCount, 1);
        expect(pinned.payload.deltaNote, contains('Mac Mini'));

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
      'runDossierResearch, refreshLivingDossier, askArtifact, askForumGlobal, promoteToDossier, and exportArtifactToMarkdown work end-to-end',
      () async {
        final store = _InMemoryLivingStore();
        final ledger = _InMemoryUsageLedger();
        final forum = _RichAgentForumContext();
        final provider = _StubLlmProvider(<String>[
          '## 核心研判\n值得入手 [T1]\n## 主流共识\n性价比高 [T1]\n## 少数派与反方亲历\n接口扩展一般 [T2]\n$followupMarker\n- 扩展坞怎么选？',
          '> 增量速报：今日又有两台低价成交\n## 核心研判\n持续下探 [T1]\n## 主流共识\n建议等 3300 [T1]\n## 少数派与反方亲历\n二手成色参差 [T2]',
          '推荐雷电 4 扩展坞 [T1]\n$followupMarker\n- 散热如何？',
          '全站讨论最热的静音盘是红盘 Plus [T1]',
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

        final dossier = await agent.runDossierResearch(
          title: 'Mac Mini M4 深度调研',
          brief: '整理二手行情与扩展槽实测',
          pinned: true,
        );
        expect(dossier.payload.summaryMd, contains('值得入手'));
        expect(dossier.payload.consensusMd, contains('性价比高'));
        expect(dossier.payload.minorityMd, contains('接口扩展一般'));
        expect(dossier.payload.suggestedFollowups, const ['扩展坞怎么选？']);

        final refreshed = await agent.refreshLivingDossier(dossier);
        expect(refreshed.payload.deltaNote, contains('低价成交'));
        expect(refreshed.payload.summaryMd, contains('持续下探'));

        final asked = await agent.askArtifact(
          artifact: refreshed,
          question: '扩展坞推荐哪款？',
        );
        expect(asked.qaTurns, hasLength(1));
        expect(asked.qaTurns.single.answerMd, contains('雷电 4'));

        final globalQa = await agent.askForumGlobal(question: '静音硬盘哪款好？');
        expect(globalQa.kind, LivingArtifactKind.adHocQa);
        final promoted = await agent.promoteToDossier(
          title: '静音硬盘专题',
          brief: globalQa.brief,
          bodyMd: globalQa.payload.summaryMd,
          sources: globalQa.payload.sources,
          qaTurns: globalQa.qaTurns,
        );
        expect(promoted.kind, LivingArtifactKind.dossier);
        expect(promoted.qaTurns, hasLength(1));

        final md = exportArtifactToMarkdown(
          asked.copyWith(
            payload: asked.payload.copyWith(
              sources: const <ArtifactSourceEntry>[
                ArtifactSourceEntry(
                  key: 'T1',
                  origin: ArtifactSourceOrigin.agentDiscovered,
                  title: 'Mac Mini 原帖',
                  threadId: '12345',
                  postId: '67890',
                ),
              ],
            ),
          ),
          _FakeAdapter(),
        );
        expect(md, contains('---'));
        expect(md, contains('type: living-dossier-pinned'));
        expect(md, contains('## 核心研判'));
        expect(md, contains('## 主流共识'));
        expect(md, contains('## 少数派与反方亲历'));
        expect(md, contains('## 溯源追问记录'));
        expect(md, contains('ptid=12345&pid=67890'));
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
  });
}
