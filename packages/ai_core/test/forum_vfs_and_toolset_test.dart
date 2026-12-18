import 'package:ai_core/ai_core.dart';
import 'package:forum_core/forum_core.dart';
import 'package:test/test.dart';

void main() {
  test(
    'SQL tid placeholder becomes the VFS title on thread and floor chips',
    () async {
      final citations = AiCitationCollector();
      final tools = DejavuVfsToolset(
        forum: _FakeVfsForumContext(),
        citations: citations,
        cancelToken: LlmCancelToken(),
      );
      final sql = (await tools.sqlTool()({
        'query': 'SELECT tid, floor FROM v_posts',
      })).output;
      expect((sql['thread_citations'] as Map)['202'], '[T2]');
      expect(citations.byKey['T2']!.label, '帖子 #202');
      await tools.shTool()({
        'command': 'cat /threads/202/meta.md /threads/202/posts.md',
      });
      final source = citations.byKey['T2']!;
      expect(source.title, '不连续缓存帖');
      expect(source.label, source.title);
      expect(source.excerpt, contains('第49楼'));
      final legacy = AiCitationSource.fromJson({
        ...source.toJson(),
        'label': '帖子 #202',
      });
      expect(legacy.label, source.title);
    },
  );

  test(
    'thread titles upgrade independently of excerpt length and preserve custom labels',
    () {
      final c = AiCitationCollector();
      const tid = '3481122';
      const title = '一个包含很多文字的真实标题';
      c.registerThread(threadId: tid, title: '帖子 #3481122', excerpt: '之前的摘录');
      final full = c.registerThread(threadId: tid, title: title);
      expect(full.title, title);
      expect(full.label, '一个包含很多文字的真…');
      expect(full.excerpt, '之前的摘录');
      final longer = c.registerThread(
        threadId: tid,
        title: '帖子 #3481122',
        excerpt: '更新的更长的摘录',
      );
      expect(longer.title, title);
      expect(longer.label, full.label);
      expect(longer.excerpt, '更新的更长的摘录');
      c.registerThread(threadId: '203', title: '帖子 #203', label: '自定义');
      expect(c.registerThread(threadId: '203', title: title).label, '自定义');
    },
  );

  test(
    'failed and partial sync receipts distinguish readable threads',
    () async {
      final tool = DejavuVfsToolset(
        forum: _FakeVfsForumContext(),
        citations: AiCitationCollector(),
        cancelToken: LlmCancelToken(),
      ).forumSyncTool();
      Future<Map<String, dynamic>> fetch(List<String> ids) async =>
          (await tool({
            'action': 'fetch_thread',
            'thread_ids': ids,
            'mode': 'page',
            'page': 1,
          })).output;
      final failed = await fetch(['404']);
      expect(failed['ok'], false);
      expect(failed['summary'], isNot(contains('直接阅读')));
      expect(failed['summary'], contains('未能同步'));
      final mixed = await fetch(['101', '404']);
      expect(mixed['ok'], true);
      expect(mixed['summary'], contains('失败 1'));
    },
  );

  group('ForumVfs projection, policy, and auto citation hooks', () {
    late _FakeVfsForumContext forum;
    late AiCitationCollector citations;
    late ForumVfs vfs;
    late VirtualShell shell;

    setUp(() {
      forum = _FakeVfsForumContext();
      citations = AiCitationCollector();
      vfs = ForumVfs(
        forum: forum,
        citations: citations,
        focus: const ForumVfsFocus(
          taskTitle: '测试专题调研',
          dateKey: '2026-12-10',
          currentThreadId: '101',
          currentMemberId: 'u1',
          candidatesTsv: 'tid\ttitle\n101\t测试主帖\n',
        ),
        clock: () => DateTime.utc(2026, 12, 10, 12),
      );
      shell = VirtualShell(vfs: vfs);
    });

    test(
      'renders dynamic /VFS.md, /current/, /boards/, /threads/, /me/, /members/, /memory/',
      () async {
        final guide = await vfs.readFile('/VFS.md');
        expect(guide, contains('v_threads'));
        expect(guide, contains('v_highlights'));
        expect(guide, contains('Discovery'));
        expect(guide, contains('[T1#4]'));
        expect(guide, contains('never cite bare'));

        final ctxMd = await vfs.readFile('/current/context.md');
        expect(ctxMd, contains('current_thread_id: 101'));
        expect(await vfs.readFile('/current/candidates.tsv'), contains('测试主帖'));

        // /current/thread symlink maps directly to /threads/101
        final metaMd = await vfs.readFile('/current/thread/meta.md');
        expect(metaMd, contains('<!-- cite: [T1] tid=101 -->'));
        expect(metaMd, contains('is_favorite: true'));
        expect(metaMd, contains('local_notes: 1'));
        expect(metaMd, contains('local_highlights: 1'));
        expect(metaMd, contains('has_ai_summary: true'));
        expect(
          citations.sources.any((c) => c.key == 'T1' && c.threadId == '101'),
          isTrue,
        );

        final opMd = await vfs.readFile('/threads/101/op.md');
        expect(opMd, contains('主楼内容'));
        expect(opMd, isNot(contains('二楼反驳意见')));

        final postsMd = await vfs.readFile('/threads/101/posts.md');
        expect(postsMd, contains('[#1 pid=p1] [1] Alice |'));
        expect(postsMd, contains('二楼反驳意见'));

        final p1 = await vfs.readFile('/threads/101/pages/p01.md');
        expect(p1, contains('主楼内容'));

        final linksTsv = await vfs.readFile('/threads/101/links.tsv');
        expect(linksTsv, contains('https://example.org/ref'));

        final notesMd = await vfs.readFile('/threads/101/notes.md');
        expect(notesMd, contains('我的楼层批注'));
        expect(notesMd, contains('关键划线原文'));

        final summaryMd = await vfs.readFile('/threads/101/summary.md');
        expect(summaryMd, contains('既有摘要正文'));

        // Personal /me tree
        final favs = await vfs.readFile('/me/favorites.tsv');
        expect(favs, contains('101'));
        final hlAll = await vfs.readFile('/me/highlights/all.md');
        expect(hlAll, contains('关键划线原文'));
        expect(hlAll, contains('[T1]'));
        final fpMd = await vfs.readFile('/me/footprints/2026-12-10.md');
        expect(fpMd, contains('活跃时长'));

        // Member tree & auto [P#] citation registration
        final profMd = await vfs.readFile('/members/u1/profile.md');
        expect(profMd, contains('版块分布'));
        final memberPosts = await vfs.readFile('/members/u1/posts.tsv');
        expect(memberPosts, contains('[P1]'));
        expect(
          citations.sources.any((c) => c.key == 'P1' && c.postId == 'p1'),
          isTrue,
        );

        // Memory tree (dailies & summaries; /memory/dossiers removed)
        final dailiesIdx = await vfs.readFile('/memory/dailies/index.tsv');
        expect(dailiesIdx, contains('2026-12-10'));
        final dailyMd = await vfs.readFile('/memory/dailies/2026-12-10.md');
        expect(dailyMd, contains('今日日报'));
        expect(await vfs.stat('/memory/dossiers'), isNull);
        final sumIdx = await vfs.readFile('/memory/summaries.tsv');
        expect(sumIdx, contains('101'));
      },
    );

    test(
      'recap thread files exclude later cached replies and their citations',
      () async {
        final vfs = ForumVfs(
          forum: _FakeVfsForumContext(),
          citations: AiCitationCollector(),
          focus: ForumVfsFocus(
            postCutoffMs: DateTime.utc(
              2026,
              12,
              10,
              9,
              2,
            ).millisecondsSinceEpoch,
          ),
        );
        final md = await vfs.readFile('/threads/202/posts.md');
        expect(md, contains('pid=p202_50'));
        expect(md, isNot(contains('pid=p202_51')));
        expect(
          vfs.renderedPostIds('202'),
          unorderedEquals(['p202_49', 'p202_50']),
        );
      },
    );

    test(
      'non-current no-image threads preserve real floor numbers across posts.md, op.md and pages',
      () async {
        final forum = _FakeVfsForumContext();
        final citations = AiCitationCollector();
        final vfs = ForumVfs(
          forum: forum,
          citations: citations,
          focus: const ForumVfsFocus(currentThreadId: '101'),
          pageSize: 10,
          clock: () => DateTime.utc(2026, 12, 10, 12),
        );

        final postsMd = await vfs.readFile('/threads/202/posts.md');
        final opMd = await vfs.readFile('/threads/202/op.md');
        final p2 = await vfs.readFile('/threads/202/pages/p02.md');
        for (final md in [postsMd, opMd, p2]) {
          expect(md, isNot(contains('] [49]')));
          expect(md, isNot(matches(RegExp(r'\] \[\d+\]|\[#\d+ pid='))));
        }
        for (final md in [postsMd, opMd]) {
          expect(md, contains('[T1#49 pid=p202_49] Carol |'));
          expect(md, contains('[T1#51 pid=p202_51] Carol |'));
        }
        expect(postsMd, contains('[T1#50 pid=p202_50] Dave |'));
        expect(opMd, isNot(contains('p202_50')));
        for (final md in [postsMd, p2]) {
          expect(md, contains('[T1#59 pid=p202_59] Carol |'));
          expect(md, contains('[T1#60 pid=p202_60] Dave |'));
        }
        expect(p2, isNot(contains('p202_49')));
      },
    );

    test(
      'supports stat, listDir, accelerated board search, /boards, /me subtrees, and /members/threads.tsv',
      () async {
        for (final dir in <String>[
          '/',
          '/current',
          '/boards',
          '/boards/2',
          '/threads',
          '/threads/101',
          '/threads/101/pages',
          '/me',
          '/me/notes',
          '/me/highlights',
          '/me/footprints',
          '/members',
          '/members/u1',
          '/memory',
          '/memory/dailies',
          '/memory/profiles',
        ]) {
          final st = await vfs.stat(dir);
          expect(st, isNotNull, reason: 'stat($dir)');
          expect(st!.isDirectory, isTrue, reason: 'isDirectory($dir)');
          final entries = await vfs.listDir(dir);
          expect(entries, isA<List<VfsEntry>>());
        }

        for (final file in <String>[
          '/VFS.md',
          '/current/context.md',
          '/current/candidates.tsv',
          '/boards/index.tsv',
          '/boards/2/info.md',
          '/boards/2/recent.tsv',
          '/threads/101/meta.md',
          '/threads/101/pages/p01.md',
          '/threads/101/summary.md',
          '/threads/101/notes.md',
          '/me/favorites.tsv',
          '/me/notes/index.tsv',
          '/me/notes/101.md',
          '/me/highlights/index.tsv',
          '/me/highlights/all.md',
          '/me/footprints/recent.tsv',
          '/me/footprints/2026-12-10.md',
          '/members/u1/profile.md',
          '/members/u1/threads.tsv',
          '/members/u1/posts.tsv',
          '/memory/reader_profile.md',
          '/memory/dailies/index.tsv',
          '/memory/dailies/2026-12-10.md',
          '/memory/summaries.tsv',
        ]) {
          final st = await vfs.stat(file);
          expect(st, isNotNull, reason: 'stat($file)');
          expect(st!.isFile, isTrue, reason: 'isFile($file)');
          final content = await vfs.readFile(file);
          expect(content, isNotEmpty, reason: 'readFile($file)');
        }

        // Accelerated search under /boards via grep -rF
        final boardGrep = await shell.execute('grep -rF NAS /boards/2');
        expect(boardGrep.ok, isTrue);
        expect(boardGrep.stdout, contains('/threads/101/meta.md'));

        // Missing paths return null / ENOENT cleanly
        expect(await vfs.stat('/unknown'), isNull);
        expect(await vfs.stat('/threads/999999/meta.md'), isNull);
        await expectLater(
          vfs.readFile('/threads/101/pages/p99.md'),
          throwsA(isA<VfsException>()),
        );

        // Writable /tmp overlay via ForumVfs directly
        await vfs.mkdir('/tmp/sub', recursive: true);
        await vfs.writeFile('/tmp/sub/a.txt', 'hello');
        expect(await vfs.readFile('/tmp/sub/a.txt'), 'hello');
        await vfs.remove('/tmp/sub', recursive: true);
        expect(await vfs.stat('/tmp/sub'), isNull);
      },
    );

    test('refuses overly broad recursive walk on / and /threads', () async {
      final rootGrep = await shell.execute('grep -r foo /');
      expect(rootGrep.ok, isFalse);
      expect(rootGrep.stderr, contains('Refused broad recursive'));

      final threadsFind = await shell.execute('find /threads -name "*.md"');
      expect(threadsFind.ok, isFalse);
      expect(threadsFind.stderr, contains('Refused broad recursive'));
    });

    test(
      'ForumVfs restricts /VFS.md, /boards/index.tsv, and /current/context.md to scopedBoardIds',
      () async {
        final scopedVfs = ForumVfs(
          forum: forum,
          citations: AiCitationCollector(),
          focus: const ForumVfsFocus(
            taskTitle: 'AI 搜索（仅 Discovery）',
            dateKey: '2026-12-11',
            scopedBoardIds: <String>['2'],
          ),
          clock: () => DateTime.utc(2026, 12, 11, 12),
        );
        final guide = await scopedVfs.readFile('/VFS.md');
        expect(guide, contains('2=Discovery'));
        expect(guide, isNot(contains('Buy & Sell')));

        final boardsTsv = await scopedVfs.readFile('/boards/index.tsv');
        expect(boardsTsv, contains('2\tDiscovery'));
        expect(boardsTsv, isNot(contains('Buy & Sell')));

        final boardDirs = await scopedVfs.listDir('/boards');
        expect(boardDirs.any((e) => e.name == '2'), isTrue);
        expect(boardDirs.any((e) => e.name == '6'), isFalse);

        final ctxMd = await scopedVfs.readFile('/current/context.md');
        expect(ctxMd, contains('Scoped boards: 2 (Discovery)'));
      },
    );
  });

  group('DejavuVfsToolset (sql, sh, forum_sync) & PromptRegistry integration', () {
    test(
      'registers 5 orthogonal tools, executes sql+save_to+sh pipeline, and honors overrides',
      () async {
        final forum = _FakeVfsForumContext();
        final citations = AiCitationCollector();
        final toolset = DejavuVfsToolset(
          forum: forum,
          citations: citations,
          cancelToken: LlmCancelToken(),
          clock: () => DateTime.utc(2026, 12, 11),
          promptOverrides: const <AiPromptKey, PromptOverride>{
            AiPromptKey.toolSql: PromptOverride(
              AiPromptKey.toolSql,
              '自定义 SQL 说明：{{board_list}}',
            ),
          },
        );

        final toolsOnline = toolset.buildTools(webEnabled: true);
        expect(toolsOnline.map((t) => t.name).toList(), <String>[
          'sql',
          'sh',
          'forum_sync',
          'web_search',
          'fetch_url',
        ]);
        expect(toolsOnline.first.description, contains('自定义 SQL 说明'));

        final toolsOffline = toolset.buildTools(
          webEnabled: false,
          remoteForumEnabled: false,
        );
        expect(toolsOffline.map((t) => t.name).toList(), <String>['sql', 'sh']);

        // 1. Run `sql` with `save_to` -> writes /tmp/out.tsv and registers [T#]
        final sqlTool = toolset.sqlTool();
        final sqlOut = (await sqlTool(<String, dynamic>{
          'query': 'SELECT tid, title FROM v_threads',
          'save_to': '/tmp/out.tsv',
        })).output;
        expect(sqlOut['ok'], isTrue);
        expect(sqlOut['saved_to'], '/tmp/out.tsv');
        expect((sqlOut['thread_citations'] as Map)['101'], '[T1]');

        // 2. Run `sh` over the materialized /tmp/out.tsv
        final shTool = toolset.shTool();
        final shOut = (await shTool(<String, dynamic>{
          'command': 'cat /tmp/out.tsv | grep 101',
        })).output;
        expect(shOut['ok'], isTrue);
        expect(shOut['stdout'], contains('测试主帖'));

        // 3. Run `forum_sync` fetch_thread + search_remote + board_delta
        final syncTool = toolset.forumSyncTool();
        final fetchOut = (await syncTool(<String, dynamic>{
          'action': 'fetch_thread',
          'thread_ids': <String>['[T1]'],
          'mode': 'peek',
        })).output;
        expect(fetchOut['ok'], isTrue);
        expect(fetchOut['fetched'], 1);

        final searchOut = (await syncTool(<String, dynamic>{
          'action': 'search_remote',
          'query': 'NAS',
        })).output;
        expect(searchOut['ok'], isTrue);
        expect(searchOut['saved_to'], '/tmp/remote_search_1.tsv');
        expect(searchOut['days'], 0);
        // An older thread whose latest reply is exactly on the boundary.
        final recent = (await syncTool(<String, dynamic>{
          'action': 'search_remote',
          'query': 'NAS',
          'days': 1,
        })).output;
        expect(recent['returned'], 1);
        expect(recent['tsv_preview'], contains('date\tlast_post'));
        expect(recent['tsv_preview'], contains('\t2026-12-09\t'));

        final deltaOut = (await syncTool(<String, dynamic>{
          'action': 'board_delta',
          'hours': 24,
        })).output;
        expect(deltaOut['ok'], isTrue);
        expect(deltaOut['saved_to'], '/tmp/board_delta.tsv');
        // StepLedger telemetry labels
        final sqlMeta = defaultToolStartMeta('sql', {
          'query': 'SELECT * FROM v_threads',
        });
        expect(sqlMeta.runningTitle, contains('SQL'));
        expect(sqlMeta.canSkip, isFalse);
        final syncMeta = defaultToolStartMeta('forum_sync', {
          'action': 'search_remote',
          'query': 'M4',
        });
        expect(syncMeta.canSkip, isTrue);
        expect(syncMeta.runningTitle, contains('M4'));
      },
    );

    test(
      'composeFullSystemPromptPreview exposes view_image for search and single thread',
      () {
        const registry = PromptRegistry();
        final offline = composeFullSystemPromptPreview(
          registry: registry,
          scenarioKey: AiPromptKey.forumGlobalQa,
          webMode: FullPromptPreviewWebMode.offline,
        );
        expect(
          offline.includedPromptKeys,
          contains(AiPromptKey.agentVfsToolGuide),
        );
        expect(offline.tools.map((t) => t.name), <String>[
          'sql',
          'sh',
          'view_image',
          'forum_sync',
        ]);

        final summaryOffline = composeFullSystemPromptPreview(
          registry: registry,
          scenarioKey: AiPromptKey.summaryStandard,
          webMode: FullPromptPreviewWebMode.offline,
        );
        expect(summaryOffline.tools.map((t) => t.name), <String>[
          'sql',
          'sh',
          'view_image',
        ]);

        final tax = measureSchemaTax(registry: registry);
        expect(tax.vfsToolCount, 4);
        expect(tax.vfsSchemaTokens, greaterThan(0));
        expect(tax.totalFixedTokensPerTurn, greaterThan(tax.vfsSchemaTokens));
      },
    );
  });
}

final class _FakeVfsForumContext extends AgentForumContext {
  @override
  String get siteId => '4d4y';

  @override
  BoardCatalog get catalog => siteBoardCatalog('4d4y');

  @override
  String? get currentThreadId => '101';

  final ThreadSummary _thread = ThreadSummary(
    id: '101',
    boardId: '2',
    title: '测试主帖 · NAS 探讨',
    authorName: 'Alice',
    authorId: 'u1',
    createdDate: DateTime.utc(2026, 12, 9),
    replyCount: 5,
    viewCount: 200,
    lastPostAt: DateTime.utc(2026, 12, 10),
    lastPosterName: 'Bob',
  );

  late final List<Post> _posts = <Post>[
    Post(
      id: 'p1',
      authorName: 'Alice',
      authorId: 'u1',
      postedAt: DateTime.utc(2026, 12, 9, 10),
      content: Content(<Block>[
        TextBlock(<Inline>[
          const TextRun('主楼内容参考 '),
          const TextRun('文档', href: 'https://example.org/ref'),
        ]),
      ]),
      rawHtml: '<p>主楼内容参考</p>',
      floor: 1,
      sortKey: 1,
      contentHash: 'h1',
    ),
    Post(
      id: 'p2',
      authorName: 'Bob',
      authorId: 'u2',
      postedAt: DateTime.utc(2026, 12, 9, 11),
      content: Content(<Block>[
        TextBlock(<Inline>[const TextRun('二楼反驳意见：功耗高')]),
      ]),
      rawHtml: '<p>二楼反驳意见：功耗高</p>',
      floor: 2,
      sortKey: 2,
      contentHash: 'h2',
    ),
  ];

  final ThreadSummary _discontinuousThread = ThreadSummary(
    id: '202',
    boardId: '2',
    title: '不连续缓存帖',
    authorName: 'Carol',
    authorId: 'u3',
    createdDate: DateTime.utc(2026, 12, 9),
    replyCount: 52,
    viewCount: 300,
    lastPostAt: DateTime.utc(2026, 12, 10),
    lastPosterName: 'Dave',
  );

  late final List<Post> _discontinuousPosts = <Post>[
    for (var floor = 49; floor <= 60; floor++)
      Post(
        id: 'p202_$floor',
        authorName: floor.isOdd ? 'Carol' : 'Dave',
        authorId: floor.isOdd ? 'u3' : 'u4',
        postedAt: DateTime.utc(2026, 12, 10, 9, floor - 48),
        content: Content(<Block>[
          TextBlock(<Inline>[TextRun('第$floor楼实测记录')]),
        ]),
        rawHtml: '<p>第$floor楼实测记录</p>',
        floor: floor,
        sortKey: floor,
        contentHash: 'h202_$floor',
      ),
  ];

  @override
  List<Post> get currentThreadPosts => _posts;

  @override
  Map<int, String> get currentPostIdsBySequence => const <int, String>{
    1: 'p1',
    2: 'p2',
  };

  @override
  Future<AgentSqlResult> executeReadOnlySql(
    String sql, {
    Set<String>? allowedBoardIds,
    int maxRows = 500,
    LlmCancelToken? cancelToken,
  }) async => sql == 'SELECT tid, floor FROM v_posts'
      ? const AgentSqlResult(
          columns: ['tid', 'floor'],
          rows: [
            ['101', 1],
            ['202', 49],
          ],
        )
      : const AgentSqlResult(
          columns: <String>['tid', 'title'],
          rows: <List<Object?>>[
            <Object?>['101', '测试主帖 · NAS 探讨'],
          ],
          elapsedMs: 2,
        );

  @override
  Future<ThreadSummary?> loadCachedThreadMeta(String threadId) async =>
      switch (threadId) {
        '101' => _thread,
        '202' => _discontinuousThread,
        _ => null,
      };

  @override
  Future<List<Post>> loadCachedThreadPosts(String threadId) async =>
      switch (threadId) {
        '101' => _posts,
        '202' => _discontinuousPosts,
        _ => const <Post>[],
      };

  @override
  Future<({ThreadSummary? meta, List<Post> posts, bool fromCache})> peekThread(
    String threadId, {
    bool includeTail = false,
    LlmCancelToken? cancelToken,
  }) async => (meta: _thread, posts: _posts, fromCache: true);

  @override
  Future<List<Post>> readThreadPage(
    String threadId,
    int page, {
    LlmCancelToken? cancelToken,
  }) async {
    if (threadId == '404') throw const ForbiddenException();
    return _posts;
  }

  @override
  Future<List<ThreadSummary>> listBoardThreads({
    required String boardId,
    required ThreadListSort sort,
    required int hours,
    bool unreadOnly = false,
    LlmCancelToken? cancelToken,
  }) async => <ThreadSummary>[_thread];

  @override
  Future<List<ThreadSummary>> searchForumCache({
    required String query,
    String? boardId,
    bool soldOnly = false,
    int limit = 15,
  }) async => <ThreadSummary>[_thread];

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
    activeSeconds: 600,
    alerts: <({ThreadSummary thread, int delta})>[(thread: _thread, delta: 8)],
  );

  @override
  Future<AgentMemberActivityStats> getUserActivityStats(String userId) async =>
      const AgentMemberActivityStats(
        userId: 'u1',
        cachedTotalPosts: 10,
        starterOpCount: 3,
        distinctThreadCount: 4,
        boardBreakdown: <AgentMemberBoardStat>[
          AgentMemberBoardStat(
            boardId: '2',
            boardName: 'Discovery',
            totalPosts: 10,
            starterOpCount: 3,
            replyCount: 7,
          ),
        ],
      );

  @override
  Future<List<AgentMemberCachedPost>> getUserCachedPosts(
    String userId, {
    String role = 'all',
    String? boardId,
    String sort = 'diverse',
    int limit = 15,
    int offset = 0,
  }) async => <AgentMemberCachedPost>[
    AgentMemberCachedPost(
      postId: 'p1',
      threadId: '101',
      boardId: '2',
      boardName: 'Discovery',
      threadTitle: _thread.title,
      floor: 1,
      role: 'starterOp',
      postedAt: DateTime.utc(2026, 12, 9),
      plainText: '主楼内容参考',
      imageCount: 0,
      charCount: 6,
    ),
  ];

  @override
  Future<List<AgentFavoriteThread>> loadFavoriteThreads({
    int limit = 200,
  }) async => <AgentFavoriteThread>[
    const AgentFavoriteThread(
      threadId: '101',
      boardId: '2',
      boardName: 'Discovery',
      title: '测试主帖 · NAS 探讨',
      replyCount: 5,
    ),
  ];

  @override
  Future<List<AgentLocalPostNote>> loadLocalPostNotes({
    String? threadId,
    int limit = 200,
  }) async => <AgentLocalPostNote>[
    AgentLocalPostNote(
      postId: 'p1',
      threadId: '101',
      boardId: '2',
      boardName: 'Discovery',
      threadTitle: '测试主帖 · NAS 探讨',
      authorId: 'u1',
      authorName: 'Alice',
      plainText: '主楼内容参考',
      noteText: '我的楼层批注',
      explicitBookmark: true,
      savedAt: DateTime.utc(2026, 12, 9),
      floor: 1,
      isOp: true,
    ),
  ];

  @override
  Future<List<AgentLocalPostHighlight>> loadLocalPostHighlights({
    String? threadId,
    int limit = 300,
  }) async => <AgentLocalPostHighlight>[
    AgentLocalPostHighlight(
      id: 'hl1',
      threadId: '101',
      postId: 'p1',
      color: 'vermilion',
      exactText: '关键划线原文',
      noteText: '待核查',
      createdAt: DateTime.utc(2026, 12, 9),
    ),
  ];

  @override
  Future<List<AgentCachedSummary>> loadCachedSummaries({
    String? threadId,
    int limit = 100,
  }) async => <AgentCachedSummary>[
    AgentCachedSummary(
      threadId: '101',
      title: '测试主帖 · NAS 探讨',
      mode: 'standard',
      coveredPostCount: 2,
      summaryMd: '既有摘要正文',
      createdAt: DateTime.utc(2026, 12, 10),
    ),
  ];

  @override
  Future<List<AgentLivingArtifactView>> loadLivingArtifacts({
    String? kind,
    String? id,
    int limit = 100,
  }) async => <AgentLivingArtifactView>[
    AgentLivingArtifactView(
      id: 'daily:2026-12-10',
      kind: 'daily',
      title: '今日日报 · 2026-12-10',
      brief: '当日活版时间轴',
      boardScope: 'all',
      pinned: false,
      updatedAt: DateTime.utc(2026, 12, 10),
      markdownBody: '# 今日日报\n内容',
    ),
  ];
}
