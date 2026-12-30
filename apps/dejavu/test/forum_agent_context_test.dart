import 'dart:convert';
import 'dart:io';

import 'package:ai_core/ai_core.dart';
import 'package:dejavu/features/ai_studio/forum_agent_context.dart';
import 'package:dejavu/features/ai_studio/forum_intelligence_source.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';

class _BriefProvider implements LlmProvider {
  String input = '';
  @override
  String get id => 'local-test';

  @override
  Stream<LlmChunk> stream(
    List<LlmMessage> messages, {
    LlmOptions? opts,
    LlmCancelToken? cancelToken,
  }) async* {
    cancelToken?.check();
    input = messages.last.content;
    yield LlmChunk(
      text: jsonEncode({
        'pulse': '长帖有新进展。',
        'follow_updates': [
          {
            'ref': 'T1',
            'update': '第一个新回复有实测数据 [T1#30001]。',
            'jump_floor': 30001,
          },
        ],
        'quiet_follows': <Object?>[],
        'lead_stories': <Object?>[],
        'quick_scan': <Object?>[],
        'serendipity': <Object?>[],
      }),
      finishReason: 'stop',
      usage: const LlmUsage(promptTokens: 100, completionTokens: 30),
    );
  }

  @override
  Future<LlmResponse> chat(
    List<LlmMessage> messages, {
    LlmOptions? opts,
    LlmCancelToken? cancelToken,
  }) => throw StateError('Expected streaming');
  @override
  void close() {}
  @override
  Future<List<String>> listModels({LlmCancelToken? cancelToken}) async => [
    'test',
  ];
  @override
  Future<Duration> testConnection({LlmCancelToken? cancelToken}) async =>
      Duration.zero;
}

class _AgentTestAdapter implements ForumAdapter {
  int listCalls = 0;
  int pageCalls = 0;

  Future<ThreadListPage> Function(
    String boardId,
    int page,
    ThreadListMode mode,
    ThreadListTimeQuery? timeQuery,
  )?
  onList;

  Future<ThreadPage> Function(String threadId, PageLocator at)? onPage;

  @override
  String get siteId => '4d4y';
  @override
  String get displayName => '4D4Y';
  @override
  Set<ForumCapability> get capabilities => const <ForumCapability>{};
  @override
  Stream<SessionState> get sessionChanges => const Stream<SessionState>.empty();
  @override
  Future<Session> login(LoginRequest request) => throw UnimplementedError();
  @override
  Future<Session?> restoreSession() async => null;
  @override
  Future<void> logout() async {}
  @override
  Future<List<Board>> fetchBoards() async => const <Board>[];

  @override
  Future<ThreadListPage> fetchThreadList(
    String boardId, {
    int page = 1,
    ThreadListMode mode = ThreadListMode.latest,
    ThreadListTimeQuery? timeQuery,
    ForumCancellation? cancellation,
    TransferProgressCallback? onProgress,
  }) async {
    listCalls++;
    return onList!(boardId, page, mode, timeQuery);
  }

  @override
  Future<ThreadPage> fetchThreadPage(
    String threadId,
    PageLocator at, {
    ForumCancellation? cancellation,
  }) async {
    pageCalls++;
    return onPage!(threadId, at);
  }

  @override
  Uri threadWebUri(String threadId, {String? postId}) =>
      Uri.parse('https://www.4d4y.com/forum/viewthread.php?tid=$threadId');
  @override
  Uri? avatarUri(String userId) => null;
  @override
  Future<void> close() async {}
}

final class _SearchTestAdapter extends _AgentTestAdapter
    implements SearchForumAdapter {
  ForumException? failure;

  @override
  Future<ForumSearchPage> searchThreads(
    ForumSearchQuery query, {
    ForumCancellation? cancellation,
  }) async {
    if (failure case final error?) throw error;
    return const ForumSearchPage(items: [], totalCount: 0);
  }

  @override
  Future<({String threadId, int? page})?> resolvePostLocation(
    String postId, {
    ForumCancellation? cancellation,
  }) async => null;
}

Post _post(
  int pid,
  String text, {
  int? floor,
  String author = 'alice',
  String authorId = 'u1',
  bool isDeleted = false,
  DateTime? postedAt,
  List<Inline>? extraInlines,
}) {
  return Post(
    id: '$pid',
    sortKey: pid,
    floor: floor ?? pid,
    authorName: author,
    authorId: authorId,
    postedAt: postedAt ?? DateTime.utc(2026, 11, 26, 10, pid % 60),
    content: Content(<Block>[
      TextBlock(<Inline>[TextRun(text), ...?extraInlines]),
    ]),
    rawHtml: '<p>$text</p>',
    contentHash: 'h_${pid}_$text',
    isDeleted: isDeleted,
  );
}

ThreadSummary _thread(
  String id, {
  required String boardId,
  required String title,
  required DateTime lastPostAt,
  String author = 'alice',
  int replies = 10,
  int views = 100,
  DateTime? createdDate,
}) {
  return ThreadSummary(
    id: id,
    boardId: boardId,
    title: title,
    authorName: author,
    authorId: 'u_$id',
    createdDate: createdDate ?? DateTime.utc(2026, 11, 25),
    replyCount: replies,
    viewCount: views,
    lastPostAt: lastPostAt,
    lastPosterName: author,
  );
}

class _CountingContext extends ForumAgentContext {
  _CountingContext({
    required super.repository,
    required super.intelligenceSource,
  });
  int reads = 0, rows = 0;
  @override
  Future<List<Post>> loadCachedThreadPosts(String threadId) async {
    final posts = await super.loadCachedThreadPosts(threadId);
    reads++;
    rows += posts.length;
    return posts;
  }
}

void main() {
  group('ForumAgentContext & DejavuVfsToolset real Drift integration', () {
    late DejavuDatabase db;
    late RequestScheduler scheduler;
    late _AgentTestAdapter adapter;
    late ForumRepository repo;
    late ForumIntelligenceSource source;
    late DateTime now;

    setUp(() {
      now = DateTime.utc(2026, 11, 26, 15, 0);
      db = DejavuDatabase(NativeDatabase.memory());
      scheduler = RequestScheduler(
        minSpacing: Duration.zero,
        maxSpacing: Duration.zero,
      );
      adapter = _AgentTestAdapter();
      repo = ForumRepository(
        adapter: adapter,
        db: db,
        scheduler: scheduler,
        clock: () => now,
      );
      source = ForumIntelligenceSource(
        repo,
        DriftSummaryStore(db),
        DriftHotRadarStore(db),
        () {
          final catalog = siteBoardCatalog('4d4y');
          return BoardIntelligence(catalog, [
            TradeIntelligence(TradeExtension(catalog)),
          ]);
        },
      );
    });

    tearDown(() async {
      scheduler.close();
      await db.close();
    });

    Future<void> seedListing(int replies) async {
      adapter.onList = (board, page, mode, _) async => ThreadListPage(
        boardId: board,
        page: 1,
        totalPages: 1,
        threads: [
          _thread(
            'long',
            boardId: board,
            title: '长帖',
            lastPostAt: now,
            replies: replies,
          ),
        ],
      );
      await repo.refreshThreadList('2', page: 1);
    }

    ThreadPage part(int page, int total, {int? end}) => ThreadPage(
      threadId: 'long',
      title: '长帖',
      boardId: '2',
      page: page,
      totalPages: total,
      posts: [
        for (var n = (page - 1) * 50 + 1; n <= (end ?? page * 50); n++)
          _post(n, '正文$n', postedAt: now),
      ],
    );

    test('a failed later title page never returns local matches', () async {
      await seedListing(3);
      final search = _SearchTestAdapter();
      // The scheduler otherwise waits out each cooldown before giving up.
      final impatient = RequestScheduler(
        minSpacing: Duration.zero,
        maxSpacing: Duration.zero,
        maxRateLimitRetries: 0,
      );
      addTearDown(impatient.close);
      final searchRepo = ForumRepository(
        adapter: search,
        db: db,
        scheduler: impatient,
        clock: () => now,
      );
      final context = ForumAgentContext(
        repository: searchRepo,
        intelligenceSource: source,
      );
      for (final failure in <ForumException>[
        const RateLimitedException('冷却', Duration(seconds: 18)),
        const NetworkException('离线'),
      ]) {
        search.failure = failure;
        final first = await context.searchForumRemote(query: '长帖');
        expect(first.items.single.id, 'long');
        final later = await context.searchForumRemote(
          query: '长帖',
          pagePath: 'page=2',
        );
        expect(later.items, isEmpty);
        expect(later.remoteUsed, isFalse);
        expect(
          later.cooldownSeconds,
          failure is RateLimitedException ? 18 : isNull,
        );
      }
    });

    for (final snap in [true, false]) {
      test(
        'Stage 0 skips cached bodies for 1000 posts, prior snapshot=$snap',
        () async {
          now = DateTime(2026, 11, 25, 18).toUtc();
          if (snap) await seedListing(49999);
          adapter.onPage = (_, loc) async =>
              part((loc as PageNumber).page, 1000);
          for (var n = 1; n <= 20; n++) {
            await repo.refreshThreadPage('long', PageNumber(n));
          }
          final cached = await db
              .customSelect(
                "SELECT COUNT(*) AS n FROM post_cache WHERE thread_id = 'long'",
              )
              .getSingle();
          expect(cached.read<int>('n'), 1000);
          now = DateTime(2026, 11, 26, 14).toUtc();
          await seedListing(50000);
          final ctx = _CountingContext(
            repository: repo,
            intelligenceSource: source,
          );
          final baseline = await ctx.loadThreadReplySnapshots([
            'long',
          ], beforeOrAtMs: DateTime(2026, 11, 26).millisecondsSinceEpoch);
          final earlier = (baseline['long'] ?? [])
              .where(
                (s) => s.tsMs <= DateTime(2026, 11, 26).millisecondsSinceEpoch,
              )
              .map((s) => s.replyCount)
              .toList();
          final before = adapter.pageCalls;
          final provider = _BriefProvider();
          final art = await ForumResearchAgent(
            request: EditorialRequest(
              provider: provider,
              usageLedger: DriftUsageLedger(db),
              model: 'test',
              clock: () => now,
            ),
            store: DriftLivingArtifactStore(db),
            forum: ctx,
            clock: () => now,
          ).runDailyCatchup(boardIds: ['2']);
          final e = art.payload.catchup!.editions.single;
          expect(e.candidateCount, 1);
          expect(e.kind, 'quiet');
          expect(earlier.isNotEmpty, snap);
          expect(e.newThreadCount, 0);
          expect(e.repliedThreadCount, 1);
          expect(e.rest.single.windowReplies, snap ? 1 : null);
          expect(ctx.rows, 0);
          expect(ctx.reads, 0);
          expect(adapter.pageCalls, before);
          expect(provider.input, isEmpty);
        },
      );
    }
    test(
      'daily catchup receives both ends of a sparse update without consuming the bookmark',
      () async {
        now = DateTime(2026, 11, 26, 14).toUtc();
        await seedListing(29999);
        final requests = <int>[];
        adapter.onPage = (_, loc) async {
          final n = loc is PageNumber ? loc.page : 1000;
          requests.add(n);
          return part(n, 1000);
        };
        // Simulate the older read_state row with a count, no cached bookmark.
        await repo.saveReadProgress(
          threadId: 'long',
          lastReadPostId: '30000',
          lastReadReplyCount: 29999,
        );
        final list = await db.select(db.boardListPageTable).get();
        final before = await db.select(db.readStateTable).get();
        now = now.add(const Duration(hours: 1));
        await repo.refreshThreadPage('long', const LastPage());
        requests.clear();
        adapter.onList = (board, number, mode, _) async => ThreadListPage(
          boardId: board,
          page: 1,
          totalPages: 1,
          threads: [
            _thread(
              'long',
              boardId: board,
              title: '长帖',
              lastPostAt: now,
              replies: 49999,
            ),
          ],
        );
        final provider = _BriefProvider();
        final context = ForumAgentContext(
          repository: repo,
          intelligenceSource: source,
        );
        final agent = ForumResearchAgent(
          request: EditorialRequest(
            provider: provider,
            usageLedger: DriftUsageLedger(db),
            model: 'test',
            clock: () => now,
          ),
          store: DriftLivingArtifactStore(db),
          forum: context,
          clock: () => now,
        );
        final result = await agent.runDailyCatchup(boardIds: ['2']);
        expect(requests, contains(601));
        expect(requests, hasLength(lessThanOrEqualTo(4)));
        expect(provider.input, contains('正文30001'));
        expect(provider.input, contains('正文50000'));
        expect(provider.input, isNot(contains('正文30000')));
        expect(
          result
              .payload
              .catchup!
              .editions
              .single
              .brief!
              .followUpdates
              .single
              .jumpFloor,
          30001,
        );
        expect(await db.select(db.readStateTable).get(), before);
        expect(await db.select(db.boardListPageTable).get(), list);
      },
    );

    test(
      'AI range fills the first unread page even with a fresh thousand-page tail',
      () async {
        final ctx = ForumAgentContext(
          repository: repo,
          intelligenceSource: source,
        );
        await seedListing(49999);
        final requested = <int>[];
        adapter.onPage = (_, loc) async {
          final n = loc is PageNumber ? loc.page : 1000;
          requested.add(n);
          return part(n, 1000);
        };
        await repo.refreshThreadPage('long', const PageNumber(1));
        await repo.refreshThreadPage('long', const LastPage());
        final list = await db.select(db.boardListPageTable).get();
        requested.clear();
        final posts = await ctx.ensureThreadPostsForRange(
          'long',
          sinceFloor: 30000,
        );
        expect(requested.first, 601);
        expect(requested, hasLength(lessThanOrEqualTo(3)));
        expect(posts.map((p) => p.floor), containsAll([1, 30001, 50000]));
        final calls = requested.length;
        await ctx.ensureThreadPostsForRange('long', sinceFloor: 30000);
        expect(requested, hasLength(calls));
        expect(await db.select(db.readStateTable).get(), isEmpty);
        expect(await db.select(db.boardListPageTable).get(), list);
      },
    );

    test(
      'AI range does not infer page size from a former single-page cache',
      () async {
        final ctx = ForumAgentContext(
          repository: repo,
          intelligenceSource: source,
        );
        await seedListing(37);
        adapter.onPage = (_, _) async => part(1, 1, end: 38);
        await repo.refreshThreadPage('long', const PageNumber(1));
        await seedListing(49999);
        final requests = <int>[];
        adapter.onPage = (_, loc) async {
          final n = loc is PageNumber ? loc.page : 1000;
          requests.add(n);
          return part(n, 1000);
        };
        await repo.refreshThreadPage('long', const LastPage());
        requests.clear();
        final posts = await ctx.ensureThreadPostsForRange(
          'long',
          sinceFloor: 30000,
        );
        expect(requests.first, 601);
        expect(posts.map((p) => p.floor), contains(30001));
      },
    );

    test(
      'AI range refreshes a partial old tail and never downloads a single page twice',
      () async {
        final ctx = ForumAgentContext(
          repository: repo,
          intelligenceSource: source,
        );
        await seedListing(2);
        adapter.onPage = (_, _) async => part(1, 1, end: 3);
        await ctx.ensureThreadPostsForRange('long');
        expect(adapter.pageCalls, 1);
        await seedListing(287);
        adapter.onPage = (_, _) async => part(6, 6, end: 288);
        await repo.refreshThreadPage('long', const LastPage());
        await seedListing(320);
        final requested = <int>[];
        adapter.onPage = (_, loc) async {
          final n = loc is PageNumber ? loc.page : 7;
          requested.add(n);
          return part(n, 7, end: n == 7 ? 321 : null);
        };
        final updated = await ctx.ensureThreadPostsForRange(
          'long',
          sinceFloor: 288,
        );
        expect(requested, [6, 7]);
        expect(updated.map((p) => p.floor), containsAll([289, 300, 301, 321]));
      },
    );

    test(
      'AI range stays offline and cancellation stops adjacent requests',
      () async {
        final ctx = ForumAgentContext(
          repository: repo,
          intelligenceSource: source,
        );
        await seedListing(49999);
        expect(
          await ctx.ensureThreadPostsForRange(
            'long',
            sinceFloor: 30000,
            allowNetwork: false,
          ),
          isEmpty,
        );
        expect(adapter.pageCalls, 0);
        final token = LlmCancelToken();
        adapter.onPage = (_, loc) async {
          token.cancel();
          return part(1, 1000);
        };
        await expectLater(
          ctx.ensureThreadPostsForRange(
            'long',
            sinceFloor: 30000,
            cancelToken: token,
          ),
          throwsA(isA<LlmCancelledException>()),
        );
        expect(adapter.pageCalls, 1);
      },
    );

    test(
      'AI sync really reads page 601 and preserves sparse VFS page numbers',
      () async {
        final ctx = ForumAgentContext(
          repository: repo,
          intelligenceSource: source,
        );
        final tools = DejavuVfsToolset(
          forum: ctx,
          citations: AiCitationCollector(),
          cancelToken: LlmCancelToken(),
        );
        final requested = <int>[];
        adapter.onPage = (_, loc) async {
          final n = (loc as PageNumber).page;
          requested.add(n);
          return part(n, 1000);
        };
        final response = (await tools.forumSyncTool()({
          'action': 'fetch_thread',
          'mode': 'page',
          'page': 601,
          'thread_id': 'long',
        })).output;
        expect(response['ok'], isTrue);
        expect(requested, [601]);
        final vfs = tools.vfs;
        expect(await vfs.stat('/threads/long/pages/p01.md'), isNull);
        expect(
          await vfs.readFile('/threads/long/pages/p601.md'),
          contains('正文30001'),
        );
        expect(
          await vfs.readFile('/threads/long/op.md'),
          isNot(contains('正文30001')),
        );
        expect(requested, [601]);
      },
    );

    test(
      'AI tail consumes refreshed replies, and an empty delta never returns old posts',
      () async {
        final ctx = ForumAgentContext(
          repository: repo,
          intelligenceSource: source,
        );
        await seedListing(287);
        adapter.onPage = (_, _) async => part(6, 6, end: 288);
        await repo.refreshThreadPage('long', const LastPage());
        await repo.saveReadProgress(
          threadId: 'long',
          lastReadPostId: '288',
          lastReadReplyCount: 287,
        );
        now = now.add(const Duration(minutes: 1));
        await seedListing(293);
        adapter.onPage = (_, _) async => part(6, 6, end: 294);
        final tail = await ctx.readThreadLastPage('long');
        expect(tail.posts.last.floor, 294);
        expect(
          (await ctx.readThreadDelta('long', sincePostId: '294')).posts,
          isEmpty,
        );
        expect(
          (await ctx.readThreadDelta(
            'long',
            sincePostId: '288',
          )).posts.map((p) => p.floor),
          [289, 290, 291, 292, 293, 294],
        );
      },
    );

    test(
      'AI peek checks the real OP and tail instead of an arbitrary middle page',
      () async {
        final ctx = ForumAgentContext(
          repository: repo,
          intelligenceSource: source,
        );
        await seedListing(49999);
        adapter.onPage = (_, loc) async =>
            part(loc is PageNumber ? loc.page : 1000, 1000);
        await repo.refreshThreadPage('long', const PageNumber(600));
        final result = await ctx.peekThread('long', includeTail: true);
        expect(result.posts.first.floor, 1);
        expect(result.posts.last.floor, 50000);
        expect(result.fromCache, isFalse);
        expect(adapter.pageCalls, 3);
        expect(
          (await ctx.peekThread('long', includeTail: true)).fromCache,
          isTrue,
        );
        expect(adapter.pageCalls, 3);
      },
    );

    test(
      'composer peek verifies actual first and last page under one cancellation',
      () async {
        final context = ForumAgentContext(
          repository: repo,
          intelligenceSource: source,
          prePostCheck: true,
        );
        final token = LlmCancelToken();
        adapter.onPage = (tid, at) async {
          final first = at is PageNumber;
          return ThreadPage(
            threadId: tid,
            title: '实测',
            page: first ? 1 : 3,
            totalPages: 3,
            boardId: '2',
            posts: [_post(first ? 1 : 101, first ? '问题' : '解决方法')],
          );
        };
        expect(
          await context.listBoardThreads(
            boardId: '2',
            sort: ThreadListSort.lastPost,
            hours: 24,
          ),
          isEmpty,
        );
        expect(adapter.listCalls, 0);
        expect(await context.getAuthorThreads('1'), isEmpty);
        final result = await context.peekThread(
          '124',
          includeTail: true,
          cancelToken: token,
        );
        expect(adapter.pageCalls, 2);
        expect(result.posts.map((p) => p.floor), [1, 101]);
        expect(result.fromCache, isFalse);
        token.cancel();
        await expectLater(
          context.peekThread('124', includeTail: true, cancelToken: token),
          throwsA(isA<LlmCancelledException>()),
        );
        expect(adapter.pageCalls, 2);
      },
    );

    test(
      'search_forum_cache, peek_thread, read_thread_floors, list_board_threads, and get_reading_footprint run end-to-end against real Drift storage',
      () async {
        // Seed board 6 (Buy & Sell) and board 2 (Discovery) via real repository writes.
        final board6 = <ThreadSummary>[
          _thread(
            't_sold_1',
            boardId: '6',
            title: '【已出】索尼 A7C2 银色单机 11600元',
            author: 'OldSeller',
            replies: 22,
            views: 680,
            lastPostAt: now.subtract(const Duration(hours: 1)),
          ),
          _thread(
            't_sell_2',
            boardId: '6',
            title: '出 Sony A7C2 黑色套机 ¥13800',
            author: 'NewSeller',
            replies: 8,
            views: 210,
            lastPostAt: now.subtract(const Duration(minutes: 20)),
          ),
        ];
        final board2 = <ThreadSummary>[
          _thread(
            't_hot',
            boardId: '2',
            title: 'A7C2 续航与散热深度体验',
            author: 'TechOP',
            replies: 45,
            views: 920,
            lastPostAt: now.subtract(const Duration(hours: 3)),
            createdDate: DateTime.utc(2026, 11, 26),
          ),
          _thread(
            't_quiet',
            boardId: '2',
            title: '冬季咖啡豆推荐',
            author: 'Barista',
            replies: 12,
            views: 300,
            lastPostAt: now.subtract(const Duration(minutes: 10)),
            createdDate: DateTime.utc(2026, 11, 25),
          ),
        ];

        adapter.onList = (boardId, page, mode, timeQuery) async =>
            ThreadListPage(
              boardId: boardId,
              page: page,
              totalPages: 1,
              threads: boardId == '6' ? board6 : board2,
            );
        await repo.refreshThreadList('6');
        await repo.refreshThreadList('2');

        // Seed cached multi-post thread 't_hot' (6 posts) and remote-only 't_remote'.
        adapter.onPage = (tid, at) async {
          if (tid == 't_hot') {
            final pageNum = at is PageNumber ? at.page : 1;
            if (pageNum == 1) {
              return ThreadPage(
                threadId: tid,
                title: 'A7C2 续航与散热深度体验',
                page: 1,
                totalPages: 2,
                boardId: '2',
                posts: <Post>[
                  _post(
                    1,
                    '首楼开箱评测',
                    floor: 1,
                    author: 'TechOP',
                    authorId: 'op',
                  ),
                  _post(2, '二楼路过', floor: 2, author: 'u2', authorId: 'u2'),
                  _post(3, '三楼围观', floor: 3, author: 'u3', authorId: 'u3'),
                  _post(
                    4,
                    '四楼实测 580 张',
                    floor: 4,
                    author: 'u4',
                    authorId: 'u4',
                  ),
                  _post(
                    5,
                    '五楼散热正常',
                    floor: 5,
                    author: 'TechOP',
                    authorId: 'op',
                  ),
                  _post(6, '六楼总结收尾', floor: 6, author: 'u6', authorId: 'u6'),
                ],
              );
            }
            return ThreadPage(
              threadId: tid,
              title: 'A7C2 续航与散热深度体验',
              page: 2,
              totalPages: 2,
              boardId: '2',
              posts: <Post>[
                _post(7, '第二页补充数据', floor: 7, author: 'TechOP', authorId: 'op'),
                _post(8, '第二页路人回复', floor: 8, author: 'u8', authorId: 'u8'),
              ],
            );
          }
          if (tid == 't_remote') {
            return ThreadPage(
              threadId: tid,
              title: '远端首楼帖',
              page: 1,
              totalPages: 1,
              boardId: '2',
              posts: <Post>[
                _post(101, '远端实时拉取的首楼内容', floor: 1, author: 'RemoteOP'),
              ],
            );
          }
          throw StateError('Unexpected thread $tid');
        };
        await repo.refreshThreadPage('t_hot', const PageNumber(1));

        // Record reading footprint for 't_hot' (repliesSeen=10 -> now 45, delta=35 >= 5)
        // and 't_quiet' (repliesSeen=12 -> now 12, delta=0, fully read).
        final todayKey = ProfileStatsStore.formatLocalDateKey(now);
        final statsStore = ProfileStatsStore(db, clock: () => now);
        await repo.saveReadProgress(
          threadId: 't_hot',
          lastReadPostId: '2',
          lastReadSortKey: 2,
          lastReadReplyCount: 10,
        );
        await repo.saveReadProgress(
          threadId: 't_quiet',
          lastReadPostId: '1',
          lastReadSortKey: 1,
          lastReadReplyCount: 12,
        );
        await statsStore.recordReadingActivity(
          siteId: '4d4y',
          at: now,
          openedDelta: 2,
          activeSecondsDelta: 420,
        );

        final currentPosts = await repo.loadCachedThreadPosts('t_hot');
        final forumCtx = ForumAgentContext(
          repository: repo,
          intelligenceSource: source,
          currentThreadId: 't_hot',
          currentThreadPosts: currentPosts,
          currentPostIdsBySequence: const <int, String>{
            1: '1',
            2: '2',
            3: '3',
            4: '4',
            5: '5',
            6: '6',
          },
        );
        final collector = AiCitationCollector();
        final cancelToken = LlmCancelToken();
        final toolset = DejavuVfsToolset(
          forum: forumCtx,
          citations: collector,
          cancelToken: cancelToken,
          focus: const ForumVfsFocus(currentThreadId: 't_hot'),
        );

        // 1. sql -> real Drift v_threads query over cached trade threads
        final soldSql = (await toolset.sqlTool()({
          'query':
              "SELECT tid, board_id, title FROM v_threads WHERE board_id = '6' AND title LIKE '%A7C2%' AND title LIKE '%已出%'",
        })).output;
        expect(soldSql['ok'], isTrue);
        expect(soldSql['row_count'], 1);
        expect(soldSql['tsv_preview'], contains('t_sold_1'));
        expect(soldSql['tsv_preview'], contains('11600'));
        expect(
          collector.sources.any(
            (c) => c.key == 'T1' && c.threadId == 't_sold_1',
          ),
          isTrue,
        );

        final allA7c2Sql = (await toolset.sqlTool()({
          'query': "SELECT tid FROM v_threads WHERE LOWER(title) LIKE '%a7c2%'",
        })).output;
        expect(allA7c2Sql['ok'], isTrue);
        expect(allA7c2Sql['row_count'], 3);

        // 2. sh -> cached /threads/t_hot/posts.md reads zero network and exposes all 6 floors
        final pageCallsBeforeRead = adapter.pageCalls;
        final cachedRead = (await toolset.shTool()({
          'command': 'cat /threads/t_hot/posts.md',
        })).output;
        expect(adapter.pageCalls, pageCallsBeforeRead);
        expect(cachedRead['ok'], isTrue);
        expect(cachedRead['stdout'], contains('首楼开箱评测'));
        expect(cachedRead['stdout'], contains('六楼总结收尾'));

        // 2b. forum_sync -> cache miss fetches remote page 1 politely and materializes into VFS
        final remoteSync = (await toolset.forumSyncTool()({
          'action': 'fetch_thread',
          'thread_id': 't_remote',
          'mode': 'peek',
        })).output;
        expect(remoteSync['ok'], isTrue);
        expect(adapter.pageCalls, pageCallsBeforeRead + 1);

        final remoteOp = (await toolset.shTool()({
          'command': 'cat /threads/t_remote/op.md',
        })).output;
        expect(remoteOp['ok'], isTrue);
        expect(remoteOp['stdout'], contains('远端实时拉取的首楼内容'));

        // 3. forum_sync(page=2) fetches page 2 and materializes /threads/t_hot/op.md (OP-only view)
        final syncP2 = (await toolset.forumSyncTool()({
          'action': 'fetch_thread',
          'thread_id': 't_hot',
          'mode': 'page',
          'page': 2,
        })).output;
        expect(syncP2['ok'], isTrue);
        final opOnly = (await toolset.shTool()({
          'command': 'cat /threads/t_hot/op.md',
        })).output;
        expect(opOnly['ok'], isTrue);
        expect(opOnly['stdout'], contains('第二页补充数据'));
        expect(opOnly['stdout'], isNot(contains('第二页路人回复')));

        // 4. sh /boards/2/recent.tsv & sql v_threads unread_reply_delta
        final boardRecent = (await toolset.shTool()({
          'command': 'cat /boards/2/recent.tsv',
        })).output;
        expect(boardRecent['ok'], isTrue);
        expect(boardRecent['stdout'], contains('t_hot'));
        expect(boardRecent['stdout'], contains('t_quiet'));

        // 5. sh /me/footprints/<today>.md returns real reading footprint & reply-delta alerts
        final fpOut = (await toolset.shTool()({
          'command': 'cat /me/footprints/$todayKey.md',
        })).output;
        expect(fpOut['ok'], isTrue);
        expect(fpOut['stdout'], contains('7 分钟'));
        expect(fpOut['stdout'], contains('t_hot'));
      },
    );

    test(
      'GenkitAgentRunner multi-turn tool call hits real Drift SQL view via DejavuVfsToolset',
      () async {
        adapter.onList = (boardId, page, mode, timeQuery) async =>
            ThreadListPage(
              boardId: boardId,
              page: 1,
              totalPages: 1,
              threads: <ThreadSummary>[
                _thread(
                  't_real_sold',
                  boardId: '6',
                  title: '出 Mac mini M4 16+256 已出 ¥3200',
                  author: 'FruitFan',
                  replies: 19,
                  lastPostAt: now.subtract(const Duration(hours: 2)),
                ),
                _thread(
                  't_real_selling',
                  boardId: '6',
                  title: '出 Mac mini M4 16+256 ¥3600',
                  author: 'OtherUser',
                  replies: 3,
                  lastPostAt: now.subtract(const Duration(hours: 1)),
                ),
              ],
            );
        await repo.refreshThreadList('6');

        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => server.close(force: true));
        Map<String, dynamic>? observedToolOutput;
        var turn = 0;
        server.listen((req) async {
          final body =
              jsonDecode(await utf8.decodeStream(req)) as Map<String, dynamic>;
          turn++;
          req.response.headers.contentType = ContentType.json;
          if (turn == 1) {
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
                          'id': 'call_cache_1',
                          'type': 'function',
                          'function': {
                            'name': 'sql',
                            'arguments':
                                '{"query":"SELECT tid, title FROM v_threads WHERE board_id = \'6\' AND LOWER(title) LIKE \'%mac mini%\' AND title LIKE \'%已出%\'"}',
                          },
                        },
                      ],
                    },
                    'finish_reason': 'tool_calls',
                  },
                ],
                'usage': {
                  'prompt_tokens': 50,
                  'completion_tokens': 15,
                  'total_tokens': 65,
                },
              }),
            );
          } else {
            final msgs = (body['messages'] as List)
                .cast<Map<String, dynamic>>();
            final toolMsg = msgs.firstWhere((m) => m['role'] == 'tool');
            observedToolOutput =
                jsonDecode(toolMsg['content'] as String)
                    as Map<String, dynamic>;
            req.response.write(
              jsonEncode({
                'id': 'c2',
                'object': 'chat.completion',
                'model': 'm',
                'choices': [
                  {
                    'index': 0,
                    'message': {
                      'role': 'assistant',
                      'content': '历史已出成交价为 ¥3200 [T1]。',
                    },
                    'finish_reason': 'stop',
                  },
                ],
                'usage': {
                  'prompt_tokens': 110,
                  'completion_tokens': 25,
                  'total_tokens': 135,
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

        final forumCtx = ForumAgentContext(
          repository: repo,
          intelligenceSource: source,
        );
        final collector = AiCitationCollector();
        final cancelToken = LlmCancelToken();
        final toolset = DejavuVfsToolset(
          forum: forumCtx,
          citations: collector,
          cancelToken: cancelToken,
        );
        final runner = GenkitAgentRunner(
          provider: provider,
          usageLedger: DriftUsageLedger(db),
          modelName: 'm',
          clock: () => now,
        );

        final res = await runner.run(
          siteId: '4d4y',
          feature: AiFeature.threadQa,
          systemPrompt: '你是买卖估价助手',
          messages: const <LlmMessage>[LlmMessage.user('Mac mini M4 二手已出什么价？')],
          tools: toolset.buildTools(webEnabled: false),
          citationCollector: collector,
          cancelToken: cancelToken,
        );

        expect(res.text, contains('¥3200'));
        expect(observedToolOutput, isNotNull);
        expect(observedToolOutput!['ok'], isTrue);
        expect(observedToolOutput!['row_count'], 1);
        expect(observedToolOutput!['tsv_preview'], contains('t_real_sold'));
        expect(observedToolOutput!['tsv_preview'], contains('3200'));
        expect(
          res.citations.any(
            (c) => c.key == 'T1' && c.threadId == 't_real_sold',
          ),
          isTrue,
        );
      },
    );
  });
}
