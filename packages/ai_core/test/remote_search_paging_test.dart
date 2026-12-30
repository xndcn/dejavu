import 'dart:async';

import 'package:ai_core/ai_core.dart';
import 'package:forum_core/forum_core.dart';
import 'package:test/test.dart';

/// Serves [pages] by cursor. `null` is the first page, `p2` the second.
class _PagedForum extends AgentForumContext {
  _PagedForum(this.pages, {this.visible});

  final Map<String?, FutureOr<AgentRemoteSearchResult> Function()> pages;
  final List<String>? visible;
  final requested = <String?>[];
  void Function(String? pagePath)? onRequest;

  @override
  String get siteId => '4d4y';
  @override
  BoardCatalog get catalog => siteBoardCatalog('4d4y');
  @override
  List<String>? get visibleBoardIds => visible;
  @override
  String? get currentThreadId => null;
  @override
  List<Post> get currentThreadPosts => const [];
  @override
  Map<int, String> get currentPostIdsBySequence => const {};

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
    requested.add(pagePath);
    onRequest?.call(pagePath);
    return pages[pagePath]!();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

ForumSearchPostHit _hit(int pid, {String board = '2'}) => ForumSearchPostHit(
  postId: '$pid',
  title: 'RE:长帖',
  snippet: '命中 $pid',
  boardId: board,
  boardName: '',
  authorName: 'u',
  authorId: '1',
  replyCount: 1,
  viewCount: 1,
  lastPostAt: DateTime.utc(2026, 12, 30),
);

AgentRemoteSearchResult Function() _hits(
  List<int> pids, {
  String? next,
  int total = 6,
  String board = '2',
}) =>
    () => AgentRemoteSearchResult(
      postHits: [for (final p in pids) _hit(p, board: board)],
      totalCount: total,
      nextPagePath: next,
      remoteUsed: true,
    );

void main() {
  (
    DejavuVfsToolset,
    Future<Map<String, dynamic>> Function(Map<String, dynamic>),
  )
  open(_PagedForum forum) {
    final toolset = DejavuVfsToolset(
      forum: forum,
      citations: AiCitationCollector(),
      cancelToken: LlmCancelToken(),
    );
    final tool = toolset.forumSyncTool();
    return (
      toolset,
      (args) async => (await tool({
        'action': 'search_remote',
        'search_type': 'fulltext',
        'query': '2000哥',
        ...args,
      })).output,
    );
  }

  Future<List<String>> savedPids(DejavuVfsToolset t, Object? path) async {
    final out = (await t.shTool()({'command': 'cat $path'})).output;
    return (out['stdout'] as String)
        .trim()
        .split('\n')
        .skip(1)
        .map((l) => l.split('\t').first)
        .toList();
  }

  Map<String?, AgentRemoteSearchResult Function()> three() => {
    null: _hits([9, 8], next: 'p2'),
    // A new reply shifted one row from page 1 onto page 2.
    'p2': _hits([8, 7], next: 'p3'),
    'p3': _hits([6, 5]),
  };

  test('first page says that more results exist and where to resume', () async {
    final forum = _PagedForum(three());
    final (_, search) = open(forum);
    final r = await search({'page': 1});
    expect(r['returned'], 2);
    expect(r['site_total'], 6);
    expect(r['has_more'], isTrue);
    expect(r['next_page'], 2);
    expect(r['stopped_reason'], 'requested');
    expect(r['note'], contains('page=2'));
    expect(r['note'], contains('已取 2 条，站内共 6 条'));
    expect(r.containsKey('total_count'), isFalse);
    expect(forum.requested, [null]);
  });

  test('later pages extend one deduplicated file without refetching', () async {
    final forum = _PagedForum(three());
    final (toolset, search) = open(forum);
    final first = await search({});
    final second = await search({'page': 2});
    expect(second['returned'], 1);
    expect(second['total_saved'], 3);
    expect(second['tsv_preview'], isNot(contains('命中 9')));
    expect(second['saved_to'], first['saved_to']);
    final all = await search({'page': 1, 'pages': 5});
    expect(forum.requested, [null, 'p2', 'p3']);
    expect(all['returned'], 5);
    expect(all['pages_read'], 3);
    expect(all['has_more'], isFalse);
    expect(all.containsKey('next_page'), isFalse);
    expect(all['stopped_reason'], 'end');
    expect(await savedPids(toolset, all['saved_to']), [
      '9',
      '8',
      '7',
      '6',
      '5',
    ]);
  });

  test('concurrent calls for one query share its pages', () async {
    final forum = _PagedForum(three());
    final (_, search) = open(forum);
    final out = await Future.wait([
      search({}),
      search({'page': 2}),
      search({'pages': 2}),
    ]);
    expect(forum.requested, [null, 'p2']);
    expect(out.map((r) => r['ok']), everyElement(isTrue));
  });

  test('a cooldown keeps earlier pages and can be resumed', () async {
    final pages = three();
    var cooling = true;
    final second = pages['p2']!;
    pages['p2'] = () => cooling
        ? const AgentRemoteSearchResult(cooldownSeconds: 18, note: '冷却')
        : second();
    final forum = _PagedForum(pages);
    final (toolset, search) = open(forum);
    final r = await search({'pages': 3});
    expect(r['ok'], isTrue);
    expect(r['returned'], 2);
    expect(r['stopped_reason'], 'cooldown');
    expect(r['cooldown_seconds'], 18);
    expect(r['next_page'], 2);
    final blocked = await search({'page': 2});
    expect(blocked['ok'], isFalse);
    expect(blocked['error'], contains('18 秒'));
    expect(blocked['next_page'], 2);
    expect(await savedPids(toolset, blocked['saved_to']), ['9', '8']);
    cooling = false;
    expect((await search({'page': 2, 'pages': 2}))['has_more'], isFalse);
  });

  test('a failed later page keeps the results already read', () async {
    final forum = _PagedForum({
      ...three(),
      'p2': () => throw const LlmNetworkException('TLS'),
    });
    final (_, search) = open(forum);
    final r = await search({'pages': 2});
    expect(r['returned'], 2);
    expect(r['stopped_reason'], 'error');
    expect(r['next_page'], 2);
  });

  test('a site that repeats a page does not loop', () async {
    final forum = _PagedForum({
      null: _hits([9, 8], next: 'p2'),
      'p2': _hits([9, 8], next: 'p2'),
    });
    final (_, search) = open(forum);
    final r = await search({'pages': 5});
    expect(forum.requested, [null, 'p2']);
    expect(r['stopped_reason'], 'repeated');
    expect(r['has_more'], isFalse);
    expect(r['note'], contains('重复'));
  });

  test('pages cannot be skipped or read past the end', () async {
    final forum = _PagedForum({
      null: _hits([9], next: 'p2'),
      'p2': _hits([8]),
    });
    final (_, search) = open(forum);
    final skipped = await search({'page': 4});
    expect(skipped['ok'], isFalse);
    expect(skipped['error'], contains('page=1'));
    expect(forum.requested, isEmpty);
    await search({'pages': 2});
    final past = await search({'page': 3});
    expect(past['ok'], isFalse);
    expect(past['error'], contains('共 2 页'));
    expect(forum.requested, hasLength(2));
  });

  test('hidden boards stay out of rows and totals', () async {
    final forum = _PagedForum(
      {
        null: () => AgentRemoteSearchResult(
          postHits: [
            _hit(9, board: '6'),
            _hit(8),
          ],
          totalCount: 90,
          nextPagePath: 'p2',
          remoteUsed: true,
        ),
      },
      visible: ['2'],
    );
    final (_, search) = open(forum);
    final everywhere = await search({});
    expect(everywhere['returned'], 1);
    expect(everywhere.containsKey('site_total'), isFalse);
    expect(everywhere['has_more'], isTrue);
    expect(everywhere['note'], contains('已取 1 条，站内总数未知'));
    expect((await search({'board_id': '2'}))['site_total'], 90);
  });

  test('allows 12 queries, 30 pages and 5 pages per call', () async {
    AgentRemoteSearchResult Function() endless(int n) =>
        _hits([1000 - n], next: 'p${n + 1}', total: 999);
    final forum = _PagedForum({
      null: endless(1),
      for (var i = 2; i <= 40; i++) 'p$i': endless(i),
    });
    final (_, search) = open(forum);
    final first = await search({'pages': 99});
    expect(first['pages_read'], 5);
    for (var i = 1; i < 12; i++) {
      expect((await search({'query': 'q$i'}))['ok'], isTrue);
    }
    final extra = await search({'query': 'q12'});
    expect(extra['ok'], isFalse);
    expect(extra['error'], contains('12 次'));
    // 5 + 11 pages are used, so 14 remain.
    await search({'page': 6, 'pages': 5});
    await search({'page': 11, 'pages': 5});
    final last = await search({'page': 16, 'pages': 5});
    expect(forum.requested, hasLength(30));
    expect(last['stopped_reason'], 'quota');
    expect(last['has_more'], isTrue);
  });

  test('title pages share the same paging contract', () async {
    ThreadSummary thread(String id) => ThreadSummary(
      id: id,
      boardId: '2',
      title: '主题 $id',
      authorName: 'u',
      authorId: '1',
      createdDate: DateTime.utc(2026, 12, 1),
      replyCount: 1,
      viewCount: 1,
      lastPostAt: DateTime.utc(2026, 12, 2),
      lastPosterName: 'u',
    );
    AgentRemoteSearchResult Function() titles(
      List<String> ids, [
      String? next,
    ]) =>
        () => AgentRemoteSearchResult(
          items: [for (final id in ids) thread(id)],
          totalCount: 3,
          nextPagePath: next,
          remoteUsed: true,
        );
    final forum = _PagedForum({
      null: titles(['1', '2'], 'p2'),
      'p2': titles(['2', '3']),
    });
    final (_, search) = open(forum);
    final r = await search({'search_type': 'title', 'pages': 2});
    expect(r['returned'], 3);
    expect(r['site_total'], 3);
    expect(r['has_more'], isFalse);
    expect(r['tsv_preview'], contains('主题 3'));
  });

  test('says so when the site lists only part of its results', () async {
    // The live site reports 8936 hits but serves at most 1000. The count itself
    // stays private while boards are restricted.
    final forum = _PagedForum(
      {
        null: _hits([9, 8], next: 'p2', total: 8936),
        'p2': _hits([7, 6], total: 8936),
      },
      visible: ['2'],
    );
    final (_, search) = open(forum);
    final r = await search({'pages': 5});
    expect(r['has_more'], isFalse);
    expect(r['stopped_reason'], 'truncated');
    expect(r['note'], contains('只列出了一部分'));
    expect(r['note'], contains('已取 4 条，站内总数未知'));
    expect(r['note'], isNot(contains('已取完')));
    expect('$r', isNot(contains('8936')));
  });

  test('page numbers sent as text still count', () async {
    final forum = _PagedForum(three());
    final (_, search) = open(forum);
    await search({});
    final second = await search({'page': '2', 'pages': '2'});
    expect(forum.requested, [null, 'p2', 'p3']);
    expect(second['tsv_preview'], contains('命中 7'));
    final bad = await search({'page': '下一页'});
    expect(bad['ok'], isFalse);
    expect(bad['error'], contains('整数'));
    expect(forum.requested, hasLength(3));
  });

  test('a hidden board is refused before any request', () async {
    final forum = _PagedForum(three(), visible: ['2']);
    final (_, search) = open(forum);
    final r = await search({'board_id': '6', 'pages': 5});
    expect(r['ok'], isFalse);
    expect(r['error'], contains('检索范围'));
    expect(forum.requested, isEmpty);
  });

  test('a failed later page passes on the reason', () async {
    final forum = _PagedForum({
      ...three(),
      'p2': () => const AgentRemoteSearchResult(note: '远端搜索受限（登录已失效）。'),
    });
    final (_, search) = open(forum);
    final r = await search({'pages': 2});
    expect(r['stopped_reason'], 'error');
    expect(r['note'], contains('登录已失效'));
  });

  test('skipping keeps the pages already read and stops paging', () async {
    final token = LlmCancelToken();
    final gate = Completer<AgentRemoteSearchResult>();
    final forum = _PagedForum({...three(), 'p2': () => gate.future});
    forum.onRequest = (path) {
      if (path != 'p2') return;
      token.skipForumSync();
      gate.completeError(StateError('request cancelled'));
    };
    final toolset = DejavuVfsToolset(
      forum: forum,
      citations: AiCitationCollector(),
      cancelToken: token,
    );
    final out = (await toolset.forumSyncTool()({
      'action': 'search_remote',
      'search_type': 'fulltext',
      'query': '2000哥',
      'pages': 5,
    })).output;
    expect(out['skipped'], isTrue);
    expect(out['reason'], contains('已取 1 页 2 条'));
    expect(out['reason'], contains('/tmp/remote_search_1.tsv'));
    expect(forum.requested, [null, 'p2']);
    expect(token.isCancelled, isFalse);
  });

  test('progress names the page being read and any forum wait', () async {
    final details = <String>[];
    final forum = _PagedForum(three());
    forum.onRequest = (path) {
      if (path == 'p2') {
        ForumRequestContext.onRateLimited?.call(const Duration(seconds: 30));
      }
    };
    final (_, search) = open(forum);
    await ToolStepDetail.run(details.add, () => search({'pages': 5}));
    expect(details, [
      '正在读第 1 页结果',
      '正在读第 2 页结果 · 已取 2 条',
      '论坛搜索冷却，30 秒后续读第 2 页 · 已取 2 条',
      '正在读第 3 页结果 · 已取 3 条',
    ]);
  });
}
