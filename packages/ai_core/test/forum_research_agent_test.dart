import 'dart:async';

import 'package:ai_core/ai_core.dart';
import 'package:ai_core/src/llm_trace.dart' show LlmTraceRecorder;
import 'package:forum_core/forum_core.dart';
import 'package:genkit/genkit.dart' as gk;
import 'package:test/test.dart';

class _InMemoryLivingStore implements LivingArtifactStore {
  final Map<String, LivingArtifact> items = <String, LivingArtifact>{};

  String _k(String siteId, String id) => '$siteId::$id';

  @override
  Future<LivingArtifact?> load(String siteId, String id) async =>
      items[_k(siteId, id)];

  @override
  Future<LivingArtifact?> loadDaily(
    String siteId,
    String dateKey, {
    String? boardId,
  }) => load(siteId, LivingArtifact.dailyId(dateKey, boardId: boardId));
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
  _StubLlmProvider(this.responses);

  final List<String> responses;
  final String? finishReason = null;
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
  _RichAgentForumContext();

  Completer<LlmCancelToken>? pendingSearch;
  int peeks = 0;
  int peekReplies = 25;
  @override
  Future<AgentSqlResult> executeReadOnlySql(
    String sql, {
    Set<String>? allowedBoardIds,
    int maxRows = 500,
    LlmCancelToken? cancelToken,
  }) async => const AgentSqlResult(columns: ['tid', 'title'], rows: []);
  bool hasFootprint = true;
  int remoteSearchCalls = 0;
  bool failSearch = false;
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
  }) async {
    if (includeTail) peeks++;
    return (
      meta: _sampleThread(threadId, 'Mac Mini M4 深度评测', replies: peekReplies),
      posts: _samplePosts(threadId),
      fromCache: true,
    );
  }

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
    ForumSearchType searchType = ForumSearchType.title,
    int days = 0,
    ThreadListSort sort = ThreadListSort.lastPost,
    String? pagePath,
    LlmCancelToken? cancelToken,
  }) async {
    remoteSearchCalls++;
    if (pendingSearch case final pending?) {
      pendingSearch = null;
      final stopped = Completer<void>();
      cancelToken!.addListener(stopped.complete);
      pending.complete(cancelToken);
      await stopped.future;
      cancelToken.check();
    }
    if (failSearch) throw const LlmNetworkException('TLS');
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
  group('pre-post duplicate check', () {
    late _RichAgentForumContext forum;
    late _InMemoryUsageLedger usage;
    late _InMemoryLivingStore store;
    late ForumResearchAgent agent;
    late List<String> tools;
    var turn = 0;
    var local = false;
    var output = '';
    setUp(() {
      turn = 0;
      local = false;
      output =
          '{"has_duplicates":true,"verdict":"找到讨论","matches":[{"ref":"T1","thread_id":"t_remote","title":"假标题","reason":"实测可用","jump_floor":2},{"ref":"T1","thread_id":"bogus","title":"编造","reason":"假","jump_floor":1},{"ref":"T9","thread_id":"bogus","title":"假","reason":"假","jump_floor":1}]}';
      forum = _RichAgentForumContext();
      usage = _InMemoryUsageLedger();
      store = _InMemoryLivingStore();
      final provider = _ToolCapturingGenkitProvider(
        onTools: (names) => tools = names,
        script: () {
          turn++;
          gk.Part tool(String name, Map<String, dynamic> input) =>
              gk.ToolRequestPart(
                toolRequest: gk.ToolRequest(
                  name: name,
                  ref: 'call_$turn',
                  input: input,
                ),
              );
          if (turn == 1) {
            return tool('sql', {'query': 'select tid, title from v_threads'});
          }
          if (!local && turn <= 3) {
            return tool('forum_sync', {
              'action': 'search_remote',
              'query': turn == 2 ? 'Mac' : 'Mini',
            });
          }
          if (!local && turn == 4) {
            return tool('forum_sync', {
              'action': 'fetch_thread',
              'thread_id': 'T1',
              'mode': 'peek',
            });
          }
          return gk.TextPart(text: output);
        },
      );
      agent = ForumResearchAgent(
        request: EditorialRequest(
          provider: provider,
          usageLedger: usage,
          model: 'test',
        ),
        forum: forum,
        store: store,
      );
    });

    test(
      'local SQL, repeated remote searches, peek, grounded handoff without save',
      () async {
        final snapshots = <AiStepLedgerSnapshot>[];
        final stages = <AiStageProgress>[];
        final r = await agent.checkDuplicateBeforePost(
          boardId: '2',
          subject: 'Mac Mini',
          body: '实测',
          onLedger: snapshots.add,
          onProgress: stages.add,
        );
        expect(tools, unorderedEquals(['sql', 'sh', 'forum_sync']));
        expect(forum.remoteSearchCalls, 2);
        expect(forum.peeks, 1);
        expect(r.matches.single.threadId, 't_remote');
        expect(r.matches.single.title, 'Mac Mini M4 深度评测');
        expect(r.sources.single.replyCount, 25);
        expect(r.artifact.qaTurns.single.answerMd, contains('[T1#2]'));
        expect(r.artifact.kind, LivingArtifactKind.adHocQa);
        expect(store.items, isEmpty);
        expect(usage.records.last.feature, AiFeature.prePostDuplicateCheck);
        expect(
          snapshots
              .expand((s) => s.steps)
              .any((s) => s.canSkip && s.toolName == 'forum_sync'),
          isTrue,
        );
        expect(stages.map((s) => s.stepIndex), [1, 2, 3]);
      },
    );
    test(
      'all invented ids or malformed envelopes cannot produce a clean bill',
      () async {
        for (final bad in [
          'not JSON',
          '{"has_duplicates":true,"verdict":"重复","matches":[]}',
          '{"has_duplicates":true,"verdict":"重复","matches":[{"ref":"T1","thread_id":"unknown","title":"臆造","reason":"无依据","jump_floor":1}]}',
        ]) {
          turn = 0;
          output = bad;
          await expectLater(
            agent.checkDuplicateBeforePost(boardId: '2', subject: 'Mac Mini'),
            throwsA(isA<LlmOtherException>()),
          );
          expect(store.items, isEmpty);
        }
      },
    );

    test('a page without list metadata preserves remote reply count', () async {
      forum.peekReplies = 0;
      final result = await agent.checkDuplicateBeforePost(
        boardId: '2',
        subject: 'Mac Mini',
      );
      expect(result.matches.single.thread.replyCount, 25);
      expect(result.sources.single.replyCount, 25);
    });

    test('local-only is explicit, empty result is honest', () async {
      local = true;
      output = '{"has_duplicates":false,"verdict":"未发现重合","matches":[]}';
      final r = await agent.checkDuplicateBeforePost(
        boardId: '2',
        subject: 'Mac Mini',
        includeRemoteForum: false,
      );
      expect(tools, unorderedEquals(['sql', 'sh']));
      expect(r.hasDuplicates, isFalse);
      expect(r.verdict, contains('仅查本地缓存'));
      expect(forum.remoteSearchCalls, 0);
    });
    for (final skip in [true, false]) {
      test('in-flight remote tool skip=$skip', () async {
        final parent = LlmCancelToken();
        final pending = forum.pendingSearch = Completer<LlmCancelToken>();
        final result = agent.checkDuplicateBeforePost(
          boardId: '2',
          subject: 'Mac Mini',
          cancelToken: parent,
        );
        final child = await pending.future;
        if (skip) {
          parent.skipForumSync();
          expect(child.isCancelled, isTrue);
          expect(
            (await result).artifact.payload.steps.any(
              (s) => s.status == AiStepStatus.skipped,
            ),
            isTrue,
          );
          expect(parent.isCancelled, isFalse);
        } else {
          parent.cancel();
          expect(child.isCancelled, isTrue);
          await expectLater(result, throwsA(isA<LlmCancelledException>()));
        }
        expect(store.items, isEmpty);
      });
    }
  });
  group('Unified 5-tool DejavuVfsToolset & PromptRegistry cutover', () {
    test(
      'exposes 5 orthogonal tools (sql, sh, forum_sync, web_search, fetch_url), caches searches and allows twelve successful remote queries, and resolves VFS paths',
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

        // A failed request is neither cached nor charged. Even a full
        // session can reuse an earlier query on the same board.
        final syncTool = toolset.forumSyncTool();
        Future<Map<String, dynamic>> search(
          String query, [
          String? board,
        ]) async => (await syncTool({
          'action': 'search_remote',
          'query': query,
          'board_id': ?board,
        })).output;
        forum.failSearch = true;
        await expectLater(
          search('Mac Mini'),
          throwsA(isA<LlmNetworkException>()),
        );
        forum.failSearch = false;
        final pair = await Future.wait([
          search('Mac Mini'),
          search('mac mini'),
        ]);
        expect(pair.last, pair.first);
        expect(pair.first['saved_to'], '/tmp/remote_search_1.tsv');
        expect((await search(' MAC MINI ', 'all')), pair.first);
        expect(forum.remoteSearchCalls, 2);
        expect(
          (await search('Mac Mini', '2'))['saved_to'],
          '/tmp/remote_search_2.tsv',
        );
        for (var i = 3; i <= 12; i++) {
          final r = await search('Mac Mini $i');
          expect(r['ok'], isTrue);
          expect(r['remote_used'], isTrue);
        }
        final capped = await search('Mac Mini 13');
        expect(capped['ok'], isFalse);
        expect(capped['error'], contains('12 次'));
        expect(await search('Mac Mini'), pair.first);
        expect(forum.remoteSearchCalls, 13);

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
        expect(registry.forKey(AiPromptKey.dailyCatchupTriage), isNotNull);
        expect(registry.forKey(AiPromptKey.dailyCatchupCard), isNotNull);
        expect(registry.forKey(AiPromptKey.dailyDayRecap), isNotNull);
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

    test(
      'askForumGlobal & askArtifact tail-mount Core <reader_memory> while memberProfile & memberProfileQa stay objective',
      () async {
        final store = _InMemoryLivingStore();
        final ledger = _InMemoryUsageLedger();
        final seenSystems = <String>[];
        final provider = _SystemCapturingProvider(seenSystems);
        final memberForum = _MemberProfileForumContext(
          stats: const AgentMemberActivityStats(
            userId: '501',
            cachedTotalPosts: 6,
            distinctThreadCount: 3,
          ),
          posts: <AgentMemberCachedPost>[
            AgentMemberCachedPost(
              postId: 'p1',
              threadId: 't1',
              threadTitle: '硬件评测',
              boardId: '2',
              boardName: 'Discovery',
              floor: 1,
              role: 'starterOp',
              plainText: '这是一篇详细的参数对比评测正文。',
              postedAt: DateTime.utc(2026, 12, 10),
              imageCount: 0,
              charCount: 16,
            ),
          ],
        );
        final agent = ForumResearchAgent(
          request: EditorialRequest(
            provider: provider,
            usageLedger: ledger,
            model: 'stub-model',
          ),
          store: store,
          forum: memberForum,
        );
        await agent.saveReaderMemoryProfile(
          const ReaderMemoryProfile(
            pinnedInterests: <String>['数码硬件与 NAS'],
            stableInterests: <MemoryStableInterest>[
              MemoryStableInterest(id: 's1', topic: '离线工具', why: '深读'),
            ],
            explorationEdges: <MemoryExplorationEdge>[
              MemoryExplorationEdge(id: 'e1', direction: '独立出版', bridge: '延伸'),
            ],
            muteSignals: <MemoryMuteSignal>[
              MemoryMuteSignal(id: 'm1', pattern: '纯水帖', reason: '秒关'),
            ],
          ),
        );

        final qaArt = await agent.askForumGlobal(question: '帮我查查 NAS 讨论');
        expect(seenSystems.last, endsWith('</reader_memory>'));
        expect(seenSystems.last, contains('数码硬件与 NAS'));
        expect(seenSystems.last, contains('离线工具'));
        expect(seenSystems.last, isNot(contains('独立出版')));
        expect(seenSystems.last, isNot(contains('纯水帖')));

        await agent.askArtifact(artifact: qaArt, question: '有没有静音型号？');
        expect(seenSystems.last, endsWith('</reader_memory>'));
        expect(seenSystems.last, contains('数码硬件与 NAS'));
        expect(seenSystems.last, isNot(contains('独立出版')));

        final memberArt = await agent.runMemberProfile(
          userId: '501',
          username: 'alice',
        );
        expect(seenSystems.last, isNot(contains('<reader_memory>')));
        expect(seenSystems.last, isNot(contains('数码硬件与 NAS')));

        await agent.runMemberProfileQa(
          userId: '501',
          username: 'alice',
          question: 'TA 对 NAS 的观点如何？',
          existingProfile: memberArt,
        );
        expect(seenSystems.last, isNot(contains('<reader_memory>')));
      },
    );
  });
}

class _SystemCapturingProvider implements LlmProvider {
  _SystemCapturingProvider(this.seenSystems);

  final List<String> seenSystems;

  @override
  String get id => 'system-capturing';

  @override
  Future<LlmResponse> chat(
    List<LlmMessage> messages, {
    LlmOptions? opts,
    LlmCancelToken? cancelToken,
  }) async {
    if (messages.isNotEmpty) seenSystems.add(messages.first.content);
    return const LlmResponse(
      text: '> **一句话侧写**：客观克制的评测作者。\n\n## 活跃领域与关注焦点\n硬件评测 [P1]',
      usage: LlmUsage(promptTokens: 20, completionTokens: 20),
    );
  }

  @override
  Stream<LlmChunk> stream(
    List<LlmMessage> messages, {
    LlmOptions? opts,
    LlmCancelToken? cancelToken,
  }) async* {
    if (messages.isNotEmpty) seenSystems.add(messages.first.content);
    yield const LlmChunk(
      text: '> **一句话侧写**：客观克制的评测作者。\n\n## 活跃领域与关注焦点\n硬件评测 [P1]',
      usage: LlmUsage(promptTokens: 20, completionTokens: 20),
      finishReason: 'stop',
    );
  }

  @override
  Future<List<String>> listModels({LlmCancelToken? cancelToken}) async =>
      const <String>['stub-model'];

  @override
  Future<Duration> testConnection({LlmCancelToken? cancelToken}) async =>
      Duration.zero;

  @override
  void close() {}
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
  _ToolCapturingGenkitProvider({required this.onTools, this.script});
  final gk.Part Function()? script;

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
            content: <gk.Part>[
              script?.call() ?? gk.TextPart(text: '已核验回答 [T1]'),
            ],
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
