import 'dart:async';
import 'dart:convert';

import 'package:ai_core/ai_core.dart';
import 'package:forum_core/forum_core.dart';
import 'package:test/test.dart';

class _MemStore implements LivingArtifactStore {
  final Map<String, LivingArtifact> items = <String, LivingArtifact>{};

  @override
  Future<void> delete(String siteId, String id) async {
    items.remove('$siteId|$id');
  }

  @override
  Future<void> clearUnreadDelta(String siteId, String id) async {}

  @override
  Future<List<LivingArtifact>> listByKind(
    String siteId,
    LivingArtifactKind kind, {
    int limit = 30,
  }) async => items.values
      .where((a) => a.siteId == siteId && a.kind == kind)
      .take(limit)
      .toList();

  @override
  Future<LivingArtifact?> load(String siteId, String id) async =>
      items['$siteId|$id'];

  @override
  Future<LivingArtifact?> loadDaily(
    String siteId,
    String dateKey, {
    String? boardId,
  }) => load(siteId, LivingArtifact.dailyId(dateKey, boardId: boardId));
  @override
  Future<void> save(LivingArtifact artifact) async {
    items['${artifact.siteId}|${artifact.id}'] = artifact;
  }

  @override
  Stream<List<LivingArtifact>> watchByKind(
    String siteId,
    LivingArtifactKind kind, {
    int limit = 30,
  }) => Stream<List<LivingArtifact>>.value(
    items.values
        .where((a) => a.siteId == siteId && a.kind == kind)
        .take(limit)
        .toList(),
  );
}

class _MemLedger implements UsageLedger {
  final List<UsageRecord> records = <UsageRecord>[];
  int totalTokensToday = 0;

  @override
  Future<void> record(UsageRecord entry) async {
    records.add(entry);
    totalTokensToday += entry.promptTokens + entry.completionTokens;
  }

  @override
  Future<UsageTotals> sumRange(DateTime from, DateTime to) async =>
      UsageTotals(promptTokens: totalTokensToday, completionTokens: 0);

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

class _FakeProvider implements LlmProvider {
  _FakeProvider(this._handler);

  final Future<LlmChunk> Function(
    List<LlmMessage> messages,
    LlmCancelToken? cancelToken,
  )
  _handler;

  int callCount = 0;
  int activeCalls = 0;
  int maxConcurrentCalls = 0;
  final List<List<LlmMessage>> recordedCalls = <List<LlmMessage>>[];

  @override
  String get id => 'fake';

  @override
  Future<LlmResponse> chat(
    List<LlmMessage> messages, {
    LlmOptions? opts,
    LlmCancelToken? cancelToken,
  }) async {
    callCount++;
    recordedCalls.add(messages);
    activeCalls++;
    if (activeCalls > maxConcurrentCalls) maxConcurrentCalls = activeCalls;
    try {
      final chunk = await _handler(messages, cancelToken);
      return LlmResponse(
        text: chunk.text,
        usage:
            chunk.usage ??
            const LlmUsage(promptTokens: 50, completionTokens: 20),
        finishReason: chunk.finishReason ?? 'stop',
      );
    } finally {
      activeCalls--;
    }
  }

  @override
  Stream<LlmChunk> stream(
    List<LlmMessage> messages, {
    LlmOptions? opts,
    LlmCancelToken? cancelToken,
  }) async* {
    final res = await chat(messages, opts: opts, cancelToken: cancelToken);
    yield LlmChunk(
      text: res.text,
      usage: res.usage,
      finishReason: res.finishReason,
    );
  }

  @override
  Future<List<String>> listModels({LlmCancelToken? cancelToken}) async =>
      const <String>['test-model'];

  @override
  Future<Duration> testConnection({LlmCancelToken? cancelToken}) async =>
      Duration.zero;

  @override
  void close() {}
}

class _FakeForum extends AgentForumContext {
  _FakeForum({
    this.activeThreads = const <ThreadSummary>[],
    this.postsByTid = const <String, List<Post>>{},
    this.readCursors = const <String, ThreadReadCursor>{},
    this.footprints = const <AgentDailyFootprintDetail>[],
  });

  List<ThreadSummary> activeThreads;
  Map<String, List<Post>> postsByTid;
  Map<String, ThreadReadCursor> readCursors;
  Map<String, List<ThreadReplySnapshot>> snapshots =
      const <String, List<ThreadReplySnapshot>>{};
  List<AgentDailyFootprintDetail> footprints;

  int networkSyncCalls = 0;
  int networkPostFetchCalls = 0;
  final List<String> syncedBoards = <String>[];

  @override
  String get siteId => '4d4y';

  @override
  BoardCatalog get catalog => BoardCatalog(
    '4d4y',
    const <Board>[
      Board(id: '2', name: 'Discovery'),
      Board(id: '6', name: 'Buy & Sell'),
      Board(id: '9', name: 'OtherBoard'),
    ],
    intelligenceBoardIds: const <String>['2', '6'],
  );

  @override
  String? get currentThreadId => null;

  @override
  List<Post> get currentThreadPosts => const <Post>[];

  @override
  Map<int, String> get currentPostIdsBySequence => const <int, String>{};

  @override
  Future<bool> syncBoardWindow(
    String boardId, {
    required DateTime since,
    LlmCancelToken? cancelToken,
  }) async {
    cancelToken?.check();
    networkSyncCalls++;
    syncedBoards.add(boardId);
    return true;
  }

  @override
  Future<List<ThreadSummary>> loadThreadsActiveInWindow({
    required List<String> boardIds,
    required int fromMs,
    required int toMs,
    bool allowLaterActivity = false,
    int limit = 300,
  }) async {
    return activeThreads
        .where((t) {
          if (!((boardIds.isEmpty || boardIds.contains(t.boardId)) &&
              !t.isSticky)) {
            return false;
          }
          final lastMs = t.lastPostAt.toUtc().millisecondsSinceEpoch;
          if (allowLaterActivity) {
            return lastMs > fromMs &&
                t.createdDate.toUtc().millisecondsSinceEpoch <= toMs;
          }
          return lastMs > fromMs && lastMs <= toMs;
        })
        .take(limit)
        .toList();
  }

  @override
  Future<Map<String, List<ThreadReplySnapshot>>> loadThreadReplySnapshots(
    List<String> threadIds, {
    int? beforeOrAtMs,
  }) async => <String, List<ThreadReplySnapshot>>{
    for (final id in threadIds)
      if (snapshots.containsKey(id)) id: snapshots[id]!,
  };

  @override
  Future<Map<String, ThreadReadCursor>> loadThreadReadCursors(
    List<String> threadIds,
  ) async => <String, ThreadReadCursor>{
    for (final id in threadIds)
      if (readCursors.containsKey(id)) id: readCursors[id]!,
  };

  @override
  Future<List<Post>> loadCachedThreadPosts(String threadId) async =>
      postsByTid[threadId] ?? const <Post>[];

  @override
  Future<List<Post>> ensureThreadPostsForRange(
    String threadId, {
    int? sinceFloor,
    bool allowNetwork = true,
    LlmCancelToken? cancelToken,
  }) async {
    cancelToken?.check();
    if (allowNetwork) networkPostFetchCalls++;
    return postsByTid[threadId] ?? const <Post>[];
  }

  @override
  Future<List<AgentDailyFootprintDetail>> loadDailyFootprintDetails(
    String dateKey,
  ) async => footprints;

  @override
  Future<List<ThreadSummary>> listBoardThreads({
    required String boardId,
    required ThreadListSort sort,
    required int hours,
    bool unreadOnly = false,
    LlmCancelToken? cancelToken,
  }) async => activeThreads;

  @override
  Future<({ThreadSummary? meta, List<Post> posts, bool fromCache})> peekThread(
    String threadId, {
    bool includeTail = false,
    LlmCancelToken? cancelToken,
  }) async => (
    meta: activeThreads.where((t) => t.id == threadId).firstOrNull,
    posts: postsByTid[threadId] ?? const <Post>[],
    fromCache: true,
  );

  @override
  Future<List<Post>> readThreadPage(
    String threadId,
    int page, {
    LlmCancelToken? cancelToken,
  }) async => postsByTid[threadId] ?? const <Post>[];

  @override
  Future<
    ({
      List<DailyFootprint> reads,
      int activeSeconds,
      List<({ThreadSummary thread, int delta})> alerts,
    })
  >
  readingFootprint(String dateKey, {int minReplyDelta = 5}) async => (
    reads: const <DailyFootprint>[],
    activeSeconds: 900,
    alerts: const <({ThreadSummary thread, int delta})>[],
  );

  @override
  Future<List<ThreadSummary>> searchForumCache({
    required String query,
    String? boardId,
    bool soldOnly = false,
    int limit = 15,
  }) async => const <ThreadSummary>[];
}

ThreadSummary _t(
  String id, {
  String boardId = '2',
  String title = '合成讨论',
  required DateTime createdDate,
  required DateTime lastPostAt,
  int replyCount = 10,
  bool isSticky = false,
}) => ThreadSummary(
  id: id,
  boardId: boardId,
  title: title,
  authorName: 'op',
  authorId: 'u_op',
  createdDate: createdDate,
  replyCount: replyCount,
  viewCount: 300,
  lastPostAt: lastPostAt,
  lastPosterName: 'replier',
  isSticky: isSticky,
);

List<Post> _makePosts(
  String tid, {
  required int count,
  required DateTime baseTime,
  int startFloor = 1,
}) => <Post>[
  for (var i = 0; i < count; i++)
    Post(
      id: '${tid}_p${startFloor + i}',
      sortKey: startFloor + i,
      floor: startFloor + i,
      authorName: i == 0 ? 'op' : 'u$i',
      authorId: i == 0 ? 'u_op' : 'u$i',
      postedAt: baseTime.add(Duration(minutes: i + 1)),
      content: Content(<Block>[
        TextBlock(<Inline>[TextRun('第${startFloor + i}楼实测续航表现非常稳定可以连续使用十小时')]),
      ]),
      rawHtml: '第${startFloor + i}楼实测续航表现非常稳定可以连续使用十小时',
      contentHash: 'hash_${tid}_${startFloor + i}',
    ),
];

String _validCardJson(int f1, int f2) => jsonEncode(<String, Object?>{
  'verdict': 'substantive',
  'gist': '新楼层补充了续航实测数据',
  'points': <Map<String, Object?>>[
    <String, Object?>{
      'text': '有楼实测可连续使用十小时',
      'floors': <int>[f1],
    },
  ],
  'positions': <Map<String, Object?>>[
    <String, Object?>{
      'stance': '认可续航稳定',
      'floors': <int>[f1, f2],
      'quote': '实测续航表现非常稳定',
      'minority': false,
    },
  ],
  'turn': null,
  'jump_to': f1,
});

void main() {
  final now = DateTime(2026, 12, 11, 15, 0);

  group('ForumResearchAgent.runDailyCatchup (§4.1, §9.4)', () {
    test(
      'short-circuits with zero LLM calls when candidates empty or below threshold',
      () async {
        final store = _MemStore();
        final ledger = _MemLedger();
        final provider = _FakeProvider(
          (m, _) async => const LlmChunk(text: '{}'),
        );
        final forum = _FakeForum(
          activeThreads: <ThreadSummary>[
            _t(
              't1',
              createdDate: DateTime(2026, 12, 11, 10, 0),
              lastPostAt: DateTime(2026, 12, 11, 14, 0),
              replyCount: 5,
            ),
            _t(
              't2',
              createdDate: DateTime(2026, 12, 11, 11, 0),
              lastPostAt: DateTime(2026, 12, 11, 14, 30),
              replyCount: 4,
            ),
          ],
        );
        final agent = ForumResearchAgent(
          request: EditorialRequest(
            provider: provider,
            usageLedger: ledger,
            model: 'test-model',
            clock: () => now,
          ),
          store: store,
          forum: forum,
          clock: () => now,
        );

        final art = await agent.runDailyCatchup();
        expect(provider.callCount, 0);
        expect(art.payload.catchup?.editions.length, 1);
        expect(art.payload.catchup?.editions.first.kind, 'quiet');
        expect(
          art.payload.catchup?.editions.first.statusLine,
          contains('未达追平门槛'),
        );
        // seenUpToMs stays 0 (D2: only UI advances it)
        expect(art.payload.catchup?.seenUpToMs, 0);
      },
    );

    test(
      'forces following threads into cards, falls back on triage parse error, caps concurrency at 2, and handles single-card failure',
      () async {
        final store = _MemStore();
        final ledger = _MemLedger();
        final base = DateTime(2026, 12, 11, 10, 0);

        final threads = <ThreadSummary>[
          for (var i = 1; i <= 5; i++)
            _t(
              't$i',
              title: '讨论帖 $i',
              createdDate: base,
              lastPostAt: DateTime(2026, 12, 11, 14, i),
              replyCount: 10 + i,
            ),
        ];
        final posts = <String, List<Post>>{
          for (var i = 1; i <= 5; i++)
            't$i': _makePosts('t$i', count: 6, baseTime: base),
        };
        final forum = _FakeForum(
          activeThreads: threads,
          postsByTid: posts,
          readCursors: <String, ThreadReadCursor>{
            't1': ThreadReadCursor(
              lastOpenedAtMs: DateTime(
                2026,
                12,
                11,
                9,
                0,
              ).toUtc().millisecondsSinceEpoch,
              lastReadReplyCount: 1,
              lastReadFloor: 2,
            ),
          },
        );

        final provider = _FakeProvider((messages, cancel) async {
          final userText = messages.last.content;
          if (userText.contains('max_cards：')) {
            // Malformed triage -> should fall back deterministically!
            return const LlmChunk(text: 'NOT VALID JSON');
          }
          await Future<void>.delayed(const Duration(milliseconds: 15));
          if (userText.contains('讨论帖 3')) {
            return const LlmChunk(text: 'BROKEN CARD JSON');
          }
          return LlmChunk(text: _validCardJson(3, 4));
        });

        final streamedEditions = <CatchupEdition>[];
        final agent = ForumResearchAgent(
          request: EditorialRequest(
            provider: provider,
            usageLedger: ledger,
            model: 'test-model',
            clock: () => now,
          ),
          store: store,
          forum: forum,
          clock: () => now,
        );

        final art = await agent.runDailyCatchup(
          onEditionUpdate: streamedEditions.add,
        );
        final ed = art.payload.catchup!.editions.single;
        expect(ed.triageFellBack, isTrue);
        expect(provider.maxConcurrentCalls, lessThanOrEqualTo(2));
        expect(ed.cards.length, 5);
        // Following thread t1 is first and starts from floor 3 (after readCursorFloor 2)
        expect(ed.cards.first.threadId, 't1');
        expect(ed.cards.first.following, isTrue);
        expect(ed.cards.first.fromFloor, 3);
        // Single card failure does not abort the rest
        final failed = ed.cards.firstWhere((c) => c.threadId == 't3');
        expect(failed.status, 'failed');
        expect(ed.cards.where((c) => c.status == 'ok').length, 4);
        // Streamed incrementally as cards finished
        expect(streamedEditions.length, 5);
      },
    );

    test('reuses cached card with zero LLM calls on cache key hit', () async {
      final store = _MemStore();
      final ledger = _MemLedger();
      final base = DateTime(2026, 12, 11, 10, 0);
      final posts = _makePosts('t1', count: 5, baseTime: base);

      final promptResolved = await const PromptRegistry().resolve(
        AiPromptKey.dailyCatchupCard,
      );
      final expectedKey = computeCardCacheKey(
        siteId: '4d4y',
        threadId: 't1',
        fromFloor: 1,
        toFloor: 5,
        floorHashes: <({int floor, String contentHash})>[
          for (final p in posts) (floor: p.floor!, contentHash: p.contentHash),
        ],
        promptHash: promptResolved.promptHash,
      );

      // Pre-seed store with an edition containing a cached card with that key
      // (using an earlier window so the new run processes t1 again with same range/hashes)
      final earlierMs = DateTime(
        2026,
        12,
        11,
        9,
        0,
      ).toUtc().millisecondsSinceEpoch;
      await store.save(
        LivingArtifact(
          siteId: '4d4y',
          id: LivingArtifact.dailyId('2026-12-11'),
          kind: LivingArtifactKind.daily,
          dateKey: '2026-12-11',
          title: '2026-12-11 日报',
          watermarkMs: earlierMs,
          payload: LivingArtifactPayload(
            catchup: DailyCatchupPayload(
              editions: <CatchupEdition>[
                CatchupEdition(
                  id: 'old_ed',
                  fromMs: earlierMs - 3600000,
                  toMs: earlierMs,
                  createdAtMs: earlierMs,
                  kind: 'cards',
                  cards: <CatchupCard>[
                    CatchupCard(
                      id: 'other:1-5',
                      threadId: 'other_tid',
                      boardId: '2',
                      title: 'cached',
                      fromFloor: 1,
                      toFloor: 5,
                      windowReplies: 5,
                      cacheKey: expectedKey,
                      status: 'ok',
                      verdict: 'substantive',
                      gist: '命中缓存的旧要点',
                    ),
                  ],
                ),
              ],
            ),
          ),
          createdAtMs: earlierMs,
          updatedAtMs: earlierMs,
        ),
      );

      final forum = _FakeForum(
        activeThreads: <ThreadSummary>[
          _t(
            't1',
            createdDate: base,
            lastPostAt: DateTime(2026, 12, 11, 14, 0),
            replyCount:
                40, // >= 30 passes threshold with 1 candidate (skips triage!)
          ),
        ],
        postsByTid: <String, List<Post>>{'t1': posts},
      );
      final provider = _FakeProvider(
        (m, _) async => LlmChunk(text: _validCardJson(1, 2)),
      );
      final agent = ForumResearchAgent(
        request: EditorialRequest(
          provider: provider,
          usageLedger: ledger,
          model: 'test-model',
          clock: () => now,
        ),
        store: store,
        forum: forum,
        clock: () => now,
      );

      final art = await agent.runDailyCatchup();
      expect(provider.callCount, 0);
      final newEd = art.payload.catchup!.editions.last;
      expect(newEd.cacheHits, 1);
      expect(newEd.cards.single.gist, '命中缓存的旧要点');
    });

    test(
      'preserves partial edition on Stage 2 cancellation and discard rolls back watermark',
      () async {
        final store = _MemStore();
        final ledger = _MemLedger();
        final base = DateTime(2026, 12, 11, 10, 0);
        final token = LlmCancelToken();

        final threads = <ThreadSummary>[
          for (var i = 1; i <= 3; i++)
            _t(
              't$i',
              title: '帖 $i',
              createdDate: base,
              lastPostAt: DateTime(2026, 12, 11, 14, i),
              replyCount: 35,
            ),
        ];
        final forum = _FakeForum(
          activeThreads: threads,
          postsByTid: <String, List<Post>>{
            for (var i = 1; i <= 3; i++)
              't$i': _makePosts('t$i', count: 5, baseTime: base),
          },
        );

        var cardCalls = 0;
        final provider = _FakeProvider((m, cancel) async {
          cardCalls++;
          if (cardCalls == 1) {
            return LlmChunk(text: _validCardJson(2, 3));
          }
          await Future<void>.delayed(const Duration(milliseconds: 60));
          if (cancel?.isCancelled == true) throw const LlmCancelledException();
          return LlmChunk(text: _validCardJson(2, 3));
        });

        final agent = ForumResearchAgent(
          request: EditorialRequest(
            provider: provider,
            usageLedger: ledger,
            model: 'test-model',
            clock: () => now,
          ),
          store: store,
          forum: forum,
          clock: () => now,
        );

        final partialArt = await agent.runDailyCatchup(
          cancelToken: token,
          onEditionUpdate: (partialEd) {
            if (partialEd.cards.length == 1) {
              token.cancel();
            }
          },
        );
        final ed = partialArt.payload.catchup!.editions.single;
        expect(ed.partial, isTrue);
        expect(ed.cards.length, 1);
        expect(ed.rest.length, 2);
        final afterDiscard = await agent.discardCatchupEdition(
          dateKey: '2026-12-11',
          editionId: ed.id,
        );
        expect(afterDiscard?.payload.catchup?.editions, isEmpty);
        expect(afterDiscard?.watermarkMs, 0);
      },
    );

    test(
      'propagates budget exceeded & output truncation without corrupting stored artifact',
      () async {
        final store = _MemStore();
        final ledger = _MemLedger()..totalTokensToday = 100000;
        final base = DateTime(2026, 12, 11, 10, 0);
        final forum = _FakeForum(
          activeThreads: <ThreadSummary>[
            _t(
              't1',
              createdDate: base,
              lastPostAt: DateTime(2026, 12, 11, 14, 0),
              replyCount: 40,
            ),
          ],
          postsByTid: <String, List<Post>>{
            't1': _makePosts('t1', count: 5, baseTime: base),
          },
        );

        final budgetAgent = ForumResearchAgent(
          request: EditorialRequest(
            provider: _FakeProvider(
              (m, _) async => LlmChunk(text: _validCardJson(1, 2)),
            ),
            usageLedger: ledger,
            model: 'm',
            budget: const AiBudgetConfig(dailyTokenLimit: 1000),
            clock: () => now,
          ),
          store: store,
          forum: forum,
          clock: () => now,
        );
        await expectLater(
          budgetAgent.runDailyCatchup(),
          throwsA(isA<LlmBudgetExceededException>()),
        );
        expect(await store.loadDaily('4d4y', '2026-12-11'), isNull);

        final truncAgent = ForumResearchAgent(
          request: EditorialRequest(
            provider: _FakeProvider(
              (m, _) async => const LlmChunk(
                text: '{"verdict":"minor"',
                finishReason: 'length',
              ),
            ),
            usageLedger: _MemLedger(),
            model: 'm',
            clock: () => now,
          ),
          store: store,
          forum: forum,
          clock: () => now,
        );
        await expectLater(
          truncAgent.runDailyCatchup(),
          throwsA(isA<LlmOutputLimitException>()),
        );
        expect(await store.loadDaily('4d4y', '2026-12-11'), isNull);
      },
    );
  });

  group('ForumResearchAgent.runDayRecap (§4.2, D4, D5, D6)', () {
    test(
      'scopes missed strictly to footprint boards, marks card_seen, separates quiet reads, skips network > 7d, preserves frozen recap on regenerate error',
      () async {
        final store = _MemStore();
        final ledger = _MemLedger();
        const pastDate =
            '2026-12-01'; // 10 days before 2026-12-11 -> > 7d, NO network!
        final dayBase = DateTime(2026, 12, 1, 10, 0);

        // Seed a same-day catchup edition so missed thread m1 gets cardSeen: true (D5)
        await store.save(
          LivingArtifact(
            siteId: '4d4y',
            id: LivingArtifact.dailyId(pastDate),
            kind: LivingArtifactKind.daily,
            dateKey: pastDate,
            title: '$pastDate 日报',
            payload: LivingArtifactPayload(
              catchup: DailyCatchupPayload(
                editions: <CatchupEdition>[
                  CatchupEdition(
                    id: 'ed_1201',
                    fromMs: dayBase.toUtc().millisecondsSinceEpoch,
                    toMs: dayBase
                        .add(const Duration(hours: 4))
                        .toUtc()
                        .millisecondsSinceEpoch,
                    createdAtMs: dayBase
                        .add(const Duration(hours: 4))
                        .toUtc()
                        .millisecondsSinceEpoch,
                    kind: 'cards',
                    cards: const <CatchupCard>[
                      CatchupCard(
                        id: 'm1:1-10',
                        threadId: 'm1',
                        boardId: '2',
                        title: '同版块错过帖',
                        fromFloor: 1,
                        toFloor: 10,
                        windowReplies: 10,
                        status: 'ok',
                      ),
                    ],
                  ),
                ],
              ),
            ),
            createdAtMs: dayBase.toUtc().millisecondsSinceEpoch,
            updatedAtMs: dayBase.toUtc().millisecondsSinceEpoch,
          ),
        );

        final forum = _FakeForum(
          footprints: <AgentDailyFootprintDetail>[
            AgentDailyFootprintDetail(
              threadId: 'r_active',
              boardId: '2',
              title: '读后活跃足迹帖',
              firstOpenedAtMs: dayBase.toUtc().millisecondsSinceEpoch,
              lastOpenedAtMs: dayBase.toUtc().millisecondsSinceEpoch,
              lastReplyCountSeen: 1,
              currentReplyCount: 8,
            ),
            AgentDailyFootprintDetail(
              threadId: 'r_quiet',
              boardId: '2',
              title: '读后安静足迹帖',
              firstOpenedAtMs: dayBase
                  .add(const Duration(hours: 1))
                  .toUtc()
                  .millisecondsSinceEpoch,
              lastOpenedAtMs: dayBase
                  .add(const Duration(hours: 1))
                  .toUtc()
                  .millisecondsSinceEpoch,
              lastReplyCountSeen: 4,
              currentReplyCount: 5,
            ),
          ],
          activeThreads: <ThreadSummary>[
            _t(
              'm1',
              boardId: '2', // footprint board -> included
              title: '同版块错过帖',
              createdDate: dayBase,
              lastPostAt: dayBase.add(const Duration(hours: 5)),
              replyCount: 25,
            ),
            _t(
              'm_other_board',
              boardId: '6', // NOT a footprint board -> excluded by D4!
              title: '其他版块热帖',
              createdDate: dayBase,
              lastPostAt: dayBase.add(const Duration(hours: 5)),
              replyCount: 99,
            ),
            _t(
              'm_sticky',
              boardId: '2',
              title: '置顶公告',
              createdDate: dayBase,
              lastPostAt: dayBase.add(const Duration(hours: 5)),
              replyCount: 50,
              isSticky: true,
            ),
          ],
          postsByTid: <String, List<Post>>{
            'r_active': _makePosts('r_active', count: 8, baseTime: dayBase),
            'r_quiet': _makePosts('r_quiet', count: 5, baseTime: dayBase),
          },
        );

        var failNext = false;
        final provider = _FakeProvider((messages, cancel) async {
          if (failNext) throw StateError('simulated upstream error');
          final promptText = messages.last.content;
          // Verify D4: board 6 thread and sticky are absent from prompt
          expect(promptText, isNot(contains('其他版块热帖')));
          expect(promptText, isNot(contains('置顶公告')));
          // Verify D5: m1 carries [看过AI卡片]
          expect(promptText, contains('[看过AI卡片]'));
          // Verify quiet thread is NOT in ## 你走后 excerpts
          final afterIdx = promptText.indexOf('## 你走后');
          final missedIdx = promptText.indexOf('## 同版块你错过的');
          final afterSection = promptText.substring(afterIdx, missedIdx);
          expect(afterSection, contains('读后活跃足迹帖'));
          expect(afterSection, isNot(contains('读后安静足迹帖')));

          return LlmChunk(
            text: jsonEncode(<String, Object?>{
              'day_line': '上午浏览了两个 Discovery 讨论',
              'read_updates': <Map<String, Object?>>[
                <String, Object?>{
                  'ref': 'R1',
                  'verdict': 'substantive',
                  'after': '后续楼层补充了实测结果 [R1#4]',
                  'jump_to': 4,
                },
              ],
              'missed': <Map<String, Object?>>[
                <String, Object?>{
                  'ref': 'M1',
                  'evidence': 'title_only',
                  'why': '与 [R1] 同属 Discovery 讨论',
                  'angle': '据标题讨论同版块话题',
                },
              ],
              'tomorrow': <Map<String, Object?>>[],
            }),
          );
        });

        final agent = ForumResearchAgent(
          request: EditorialRequest(
            provider: provider,
            usageLedger: ledger,
            model: 'test-model',
            clock: () => now,
          ),
          store: store,
          forum: forum,
          clock: () => now,
        );

        final art = await agent.runDayRecap(dateKey: pastDate);
        // > 7 days ago -> zero network calls!
        expect(forum.networkSyncCalls, 0);
        expect(forum.networkPostFetchCalls, 0);

        final recap = art.payload.catchup!.recap!;
        expect(recap.dayLine, contains('Discovery'));
        expect(recap.readUpdates.single.threadId, 'r_active');
        expect(recap.quietReads.single.threadId, 'r_quiet');
        expect(recap.missed.single.threadId, 'm1');
        expect(recap.missed.single.cardSeen, isTrue);

        // Regenerate failure preserves previously frozen recap
        failNext = true;
        await expectLater(
          agent.runDayRecap(dateKey: pastDate),
          throwsA(isA<StateError>()),
        );
        final reloaded = await store.loadDaily('4d4y', pastDate);
        expect(reloaded?.payload.catchup?.recap?.dayLine, recap.dayLine);
      },
    );
  });

  test(
    'zeroToken card (< 3 new floors) and regenerateCatchupCard work end-to-end',
    () async {
      final store = _MemStore();
      final ledger = _MemLedger();
      final base = DateTime(2026, 12, 11, 10, 0);
      final forum = _FakeForum(
        activeThreads: <ThreadSummary>[
          _t(
            't_few',
            title: '只有两楼新回复的帖',
            createdDate: base,
            lastPostAt: DateTime(2026, 12, 11, 14, 0),
            replyCount: 35,
          ),
        ],
        postsByTid: <String, List<Post>>{
          't_few': _makePosts('t_few', count: 2, baseTime: base),
        },
      );
      final provider = _FakeProvider(
        (m, _) async => LlmChunk(text: _validCardJson(1, 2)),
      );
      final agent = ForumResearchAgent(
        request: EditorialRequest(
          provider: provider,
          usageLedger: ledger,
          model: 'm',
          clock: () => now,
        ),
        store: store,
        forum: forum,
        clock: () => now,
      );

      final art = await agent.runDailyCatchup();
      expect(provider.callCount, 0);
      final ed = art.payload.catchup!.editions.single;
      expect(ed.cards.single.status, 'zeroToken');

      // Add more posts so regenerateCatchupCard produces an 'ok' card.
      forum.postsByTid['t_few'] = _makePosts('t_few', count: 5, baseTime: base);
      final regen = await agent.regenerateCatchupCard(
        dateKey: '2026-12-11',
        editionId: ed.id,
        cardId: ed.cards.single.id,
      );
      expect(provider.callCount, 1);
      expect(regen.payload.catchup!.editions.single.cards.single.status, 'ok');
    },
  );

  group('Per-board Plan C catchup isolation & legacy compatibility', () {
    test(
      'LivingArtifact.dailyId, parseDailyId, and filterLegacyDailyForBoard round-trip',
      () {
        expect(LivingArtifact.dailyId('2026-12-11'), 'daily:2026-12-11');
        expect(
          LivingArtifact.dailyId('2026-12-11', boardId: '2'),
          'daily:2026-12-11:b:2',
        );
        expect(LivingArtifact.parseDailyId('daily:2026-12-11'), (
          dateKey: '2026-12-11',
          boardId: null,
        ));
        expect(LivingArtifact.parseDailyId('daily:2026-12-11:b:6'), (
          dateKey: '2026-12-11',
          boardId: '6',
        ));

        final catalog = BoardCatalog('4d4y', const <Board>[
          Board(id: '2', name: 'Discovery'),
          Board(id: '6', name: 'Buy & Sell'),
        ]);
        const legacy = LivingArtifact(
          siteId: '4d4y',
          id: 'daily:2026-12-10',
          kind: LivingArtifactKind.daily,
          dateKey: '2026-12-10',
          title: '2026-12-10 日报',
          payload: LivingArtifactPayload(
            catchup: DailyCatchupPayload(
              editions: <CatchupEdition>[
                CatchupEdition(
                  id: 'ed1',
                  fromMs: 1000,
                  toMs: 2000,
                  createdAtMs: 2000,
                  kind: 'normal',
                  cards: <CatchupCard>[
                    CatchupCard(
                      id: 'c_d',
                      threadId: 't_d',
                      boardId: '2',
                      title: 'D版讨论',
                      fromFloor: 1,
                      toFloor: 10,
                      windowReplies: 9,
                      status: 'ok',
                      gist: 'D版要点',
                    ),
                    CatchupCard(
                      id: 'c_bs',
                      threadId: 't_bs',
                      boardId: '6',
                      title: '出镜头',
                      fromFloor: 1,
                      toFloor: 5,
                      windowReplies: 4,
                      status: 'ok',
                      gist: 'BS行情',
                    ),
                  ],
                ),
              ],
            ),
          ),
          createdAtMs: 1000,
          updatedAtMs: 2000,
        );

        final onlyD = legacy.filterLegacyDailyForBoard('2', catalog);
        expect(onlyD, isNotNull);
        expect(onlyD!.payload.catchup!.editions.single.cards.single.id, 'c_d');

        final onlyBs = legacy.filterLegacyDailyForBoard('6', catalog);
        expect(onlyBs, isNotNull);
        expect(
          onlyBs!.payload.catchup!.editions.single.cards.single.id,
          'c_bs',
        );
      },
    );

    test(
      'runDailyCatchup(boardIds: [2]) syncs & filters ONLY fid=2 without touching fid=6',
      () async {
        final store = _MemStore();
        final ledger = _MemLedger();
        final base = DateTime(2026, 12, 11, 9, 0);
        final forum = _FakeForum(
          activeThreads: <ThreadSummary>[
            _t(
              't_d1',
              boardId: '2',
              title: 'Discovery 热帖',
              createdDate: base,
              lastPostAt: DateTime(2026, 12, 11, 13, 0),
              replyCount: 40,
            ),
            _t(
              't_bs1',
              boardId: '6',
              title: 'Buy & Sell 二手挂价',
              createdDate: base,
              lastPostAt: DateTime(2026, 12, 11, 13, 5),
              replyCount: 45,
            ),
          ],
          postsByTid: <String, List<Post>>{
            't_d1': _makePosts('t_d1', count: 5, baseTime: base),
            't_bs1': _makePosts('t_bs1', count: 5, baseTime: base),
          },
        );
        final provider = _FakeProvider(
          (m, _) async => LlmChunk(text: _validCardJson(1, 5)),
        );
        final agent = ForumResearchAgent(
          request: EditorialRequest(
            provider: provider,
            usageLedger: ledger,
            model: 'm',
            clock: () => now,
          ),
          store: store,
          forum: forum,
          clock: () => now,
        );

        final art = await agent.runDailyCatchup(boardIds: const <String>['2']);
        expect(forum.syncedBoards, const <String>['2']);
        expect(art.id, 'daily:2026-12-11:b:2');
        expect(art.boardScope.ids, const <String>{'2'});
        final ed = art.payload.catchup!.editions.single;
        expect(ed.cards.map((c) => c.threadId).toList(), const <String>[
          't_d1',
        ]);
        expect(
          await store.loadDaily('4d4y', '2026-12-11', boardId: '6'),
          isNull,
        );
      },
    );

    test(
      'runDayRecap(boardIds: [6]) isolates footprints and missed candidates to fid=6',
      () async {
        final store = _MemStore();
        final ledger = _MemLedger();
        const pastDate = '2026-11-20';
        final dayWin = dayWindowMsForDateKey(pastDate);
        final base = DateTime.fromMillisecondsSinceEpoch(
          dayWin.startMs + 3600000,
          isUtc: true,
        );
        final forum = _FakeForum(
          footprints: <AgentDailyFootprintDetail>[
            AgentDailyFootprintDetail(
              threadId: 'fp_d',
              boardId: '2',
              title: 'D版足迹',
              firstOpenedAtMs: dayWin.startMs + 3600000,
              lastOpenedAtMs: dayWin.startMs + 3700000,
              lastReplyCountSeen: 1,
              currentReplyCount: 10,
            ),
            AgentDailyFootprintDetail(
              threadId: 'fp_bs',
              boardId: '6',
              title: 'BS版足迹',
              firstOpenedAtMs: dayWin.startMs + 7200000,
              lastOpenedAtMs: dayWin.startMs + 7300000,
              lastReplyCountSeen: 1,
              currentReplyCount: 10,
            ),
          ],
          activeThreads: <ThreadSummary>[
            _t(
              'm_d',
              boardId: '2',
              title: 'D版错过帖',
              createdDate: base,
              lastPostAt: base.add(const Duration(hours: 2)),
              replyCount: 50,
            ),
            _t(
              'm_bs',
              boardId: '6',
              title: 'BS版错过帖',
              createdDate: base,
              lastPostAt: base.add(const Duration(hours: 2)),
              replyCount: 25,
            ),
          ],
          postsByTid: <String, List<Post>>{
            'fp_d': _makePosts('fp_d', count: 6, baseTime: base),
            'fp_bs': _makePosts('fp_bs', count: 6, baseTime: base),
            'm_bs': _makePosts('m_bs', count: 4, baseTime: base),
          },
        );
        String? capturedUserPrompt;
        final provider = _FakeProvider((msgs, _) async {
          capturedUserPrompt = msgs.last.content;
          return LlmChunk(
            text: jsonEncode(<String, Object?>{
              'day_line': '仅交易版回顾',
              'read_updates': <Object?>[
                <String, Object?>{
                  'ref': 'R1',
                  'after': '新增实拍成色说明',
                  'jump_to': 3,
                },
              ],
              'missed': <Object?>[
                <String, Object?>{
                  'ref': 'M1',
                  'angle': '二手好价',
                  'gist': '箱说全低价出',
                  'jump_to': 1,
                },
              ],
              'tomorrow': <Object?>[],
            }),
          );
        });
        final agent = ForumResearchAgent(
          request: EditorialRequest(
            provider: provider,
            usageLedger: ledger,
            model: 'm',
            clock: () => now,
          ),
          store: store,
          forum: forum,
          clock: () => now,
        );

        final art = await agent.runDayRecap(
          dateKey: pastDate,
          boardIds: const <String>['6'],
        );
        expect(art.id, 'daily:$pastDate:b:6');
        expect(capturedUserPrompt, isNot(contains('D版足迹')));
        expect(capturedUserPrompt, isNot(contains('D版错过帖')));
        expect(capturedUserPrompt, contains('BS版足迹'));
        expect(capturedUserPrompt, contains('BS版错过帖'));
        expect(
          art.payload.catchup!.recap!.readUpdates.single.threadId,
          'fp_bs',
        );
        expect(art.payload.catchup!.recap!.missed.single.threadId, 'm_bs');
      },
    );
  });
}
