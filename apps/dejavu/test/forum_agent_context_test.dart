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
