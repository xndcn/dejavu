import 'dart:convert';
import 'dart:io';

import 'package:ai_core/ai_core.dart';
import 'package:dejavu/features/ai_studio/forum_agent_context.dart';
import 'package:dejavu/features/ai_studio/forum_intelligence_source.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';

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

void main() {
  group('ForumAgentContext & DejavuAgentToolset real Drift integration', () {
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
        final toolset = DejavuAgentToolset(
          forum: forumCtx,
          citations: collector,
          cancelToken: cancelToken,
        );

        // 1. search_forum_cache -> real Drift searchCachedThreads with sold_only & board_id
        final soldRes = (await toolset.searchForumCacheTool()({
          'query': 'a7c2',
          'board_id': '6',
          'sold_only': true,
        })).output;
        expect(soldRes['count'], 1);
        final soldItem = (soldRes['results'] as List).single as Map;
        expect(soldItem['thread_id'], 't_sold_1');
        expect(soldItem['price'], '¥11600');
        expect(soldItem['sold'], isTrue);
        expect(soldItem['citation_key'], '[T1]');

        final allA7c2 = (await toolset.searchForumCacheTool()({
          'query': 'a7c2',
        })).output;
        expect(allA7c2['count'], 3);

        // 1b. search_forum_cache & list_board_threads resolve human board names ("Discovery" -> "2", "Buy & Sell" -> "6").
        final soldByName = (await toolset.searchForumCacheTool()({
          'query': 'a7c2',
          'board_id': 'Buy & Sell',
          'sold_only': true,
        })).output;
        expect(soldByName['ok'], isTrue);
        expect(soldByName['board_id'], '6');
        expect(soldByName['count'], 1);

        final discoveryByName = (await toolset.listBoardThreadsTool()({
          'board_id': 'Discovery',
          'sort': 'replies',
          'hours': 24,
        })).output;
        expect(discoveryByName['ok'], isTrue);
        expect(discoveryByName['board_id'], '2');
        expect(discoveryByName['count'], greaterThanOrEqualTo(2));

        // 2. peek_thread -> cache hit with include_tail returns OP + last 3 floors without network!
        final pageCallsBeforePeek = adapter.pageCalls;
        final cachedPeek = (await toolset.peekThreadTool()({
          'thread_id': 't_hot',
          'include_tail': true,
        })).output;
        expect(adapter.pageCalls, pageCallsBeforePeek);
        expect(cachedPeek['from_cache'], isTrue);
        expect(cachedPeek['excerpt'], contains('首楼开箱评测'));
        expect(cachedPeek['excerpt'], contains('六楼总结收尾'));
        expect(cachedPeek['excerpt'], isNot(contains('二楼路过')));

        // 2b. peek_thread -> cache miss falls back to polite page 1 fetch.
        final remotePeek = (await toolset.peekThreadTool()({
          'thread_id': 't_remote',
        })).output;
        expect(remotePeek['from_cache'], isFalse);
        expect(remotePeek['excerpt'], contains('远端实时拉取的首楼内容'));
        expect(adapter.pageCalls, pageCallsBeforePeek + 1);

        // 3. read_thread_floors -> cached page 1 hits zero network, page 2 fetches & filters author_only.
        final callsBeforePage1 = adapter.pageCalls;
        final p1Out = (await toolset.readThreadFloorsTool()({
          'page': 1,
        })).output;
        expect(adapter.pageCalls, callsBeforePage1);
        expect(p1Out['floor_count'], 6);

        final p2AuthorOnly = (await toolset.readThreadFloorsTool()({
          'page': 2,
          'author_only': true,
        })).output;
        expect(p2AuthorOnly['floor_count'], 1);
        expect(p2AuthorOnly['content'], contains('第二页补充数据'));
        expect(p2AuthorOnly['content'], isNot(contains('第二页路人回复')));

        // 4. list_board_threads -> sorts by replies, lastpost, & filters unreadOnly via real read states.
        // Note: `t_remote` was cached into board 2 during step 2b above with 0 replies and newest lastPostAt.
        final boardAll = (await toolset.listBoardThreadsTool()({
          'board_id': '2',
          'sort': 'replies',
          'hours': 24,
        })).output;
        final allIds = (boardAll['threads'] as List)
            .map((e) => (e as Map)['thread_id'])
            .toList();
        expect(allIds, <String>['t_hot', 't_quiet', 't_remote']);

        final boardByLastPost = (await toolset.listBoardThreadsTool()({
          'board_id': '2',
          'sort': 'lastpost',
          'hours': 24,
        })).output;
        final lastPostIds = (boardByLastPost['threads'] as List)
            .map((e) => (e as Map)['thread_id'])
            .toList();
        expect(lastPostIds, <String>['t_quiet', 't_hot', 't_remote']);

        final boardUnread = (await toolset.listBoardThreadsTool()({
          'board_id': '2',
          'sort': 'replies',
          'hours': 24,
          'unread_only': true,
        })).output;
        final unreadIds = (boardUnread['threads'] as List)
            .map((e) => (e as Map)['thread_id'])
            .toList();
        expect(unreadIds, <String>['t_hot', 't_remote']);

        // 5. list_board_threads -> cache miss triggers network fetch; offline error degrades cleanly to empty.
        adapter.onList = (boardId, page, mode, timeQuery) async {
          if (boardId == '7') {
            return ThreadListPage(
              boardId: '7',
              page: 1,
              totalPages: 1,
              threads: <ThreadSummary>[
                _thread(
                  't_geek_live',
                  boardId: '7',
                  title: '极客区新贴',
                  lastPostAt: now,
                ),
              ],
            );
          }
          throw const NetworkException('offline');
        };
        final fetchedBoard = (await toolset.listBoardThreadsTool()({
          'board_id': '7',
          'sort': 'dateline',
          'hours': 24,
        })).output;
        expect(fetchedBoard['count'], 1);
        expect(
          ((fetchedBoard['threads'] as List).single as Map)['thread_id'],
          't_geek_live',
        );

        final offlineBoard = (await toolset.listBoardThreadsTool()({
          'board_id': '59',
          'sort': 'replies',
          'hours': 24,
        })).output;
        expect(offlineBoard['count'], 0);

        // 6. get_reading_footprint -> returns real activeSeconds, reads, and reply-delta alerts >= min_reply_delta.
        final fpOut = (await toolset.getReadingFootprintTool()({
          'date': todayKey,
          'min_reply_delta': 5,
        })).output;
        expect(fpOut['active_seconds'], 420);
        expect(fpOut['read_count'], 2);
        final alerts = (fpOut['followup_alerts'] as List)
            .cast<Map<String, dynamic>>();
        expect(alerts.length, 1);
        expect(alerts.single['thread_id'], 't_hot');
        expect(alerts.single['delta_replies'], 35);
      },
    );

    test(
      'GenkitAgentRunner multi-turn tool call hits real Drift search_forum_cache via ForumAgentContext',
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
                            'name': 'search_forum_cache',
                            'arguments':
                                '{"query":"mac mini m4","board_id":"6","sold_only":true}',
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
        final toolset = DejavuAgentToolset(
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
          tools: toolset.forThreadQa(webEnabled: false),
          citationCollector: collector,
          cancelToken: cancelToken,
        );

        expect(res.text, contains('¥3200'));
        expect(observedToolOutput, isNotNull);
        expect(observedToolOutput!['count'], 1);
        final hit = (observedToolOutput!['results'] as List).single as Map;
        expect(hit['thread_id'], 't_real_sold');
        expect(hit['price'], '¥3200');
        expect(hit['sold'], isTrue);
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
