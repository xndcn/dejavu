part of 'vfs_toolset.dart';

typedef _SearchSpec = ({
  String query,
  String? boardId,
  ForumSearchType type,
  int days,
});

/// Why a paged search returned. Sent to the model as `stopped_reason`.
enum _SearchStop { requested, end, truncated, repeated, quota, cooldown, error }

/// Pages already read for one query. Later pages extend the same file.
final class _RemoteSearchSession {
  _RemoteSearchSession(this.spec);

  final _SearchSpec spec;
  String path = '';
  final rows = <String>[];

  /// Index in [rows] where each page begins.
  final pageStarts = <int>[];

  /// Every result received, including hidden boards.
  final seen = <String>{};
  int siteTotal = 0;

  /// Rows received twice. Each stands for a new reply that moved the pages.
  int shifted = 0;
  int users = 0;
  String? nextPath;
  bool repeated = false;
  Future<void> _tail = Future<void>.value();

  int get pages => pageStarts.length;
  bool get hasMore => nextPath != null;

  /// The site counts more results than its pages list.
  bool get truncated => !hasMore && siteTotal - seen.length > shifted;

  /// Each page needs the previous page's cursor, so calls run in order.
  Future<T> exclusive<T>(Future<T> Function() run) async {
    final previous = _tail;
    final done = Completer<void>();
    _tail = done.future;
    await previous;
    try {
      return await run();
    } finally {
      done.complete();
    }
  }
}

final class _RemoteSearchDelegation {
  _RemoteSearchDelegation(this.tools);

  static const maxQueries = 12;
  static const maxPages = 30;
  static const maxPagesPerCall = 5;
  static const _days = ForumSearchQuery.supportedDays;
  static const _titleHeader =
      'cite\ttid\tfid\tdate\tlast_post\treplies\tauthor\ttitle';
  static const _fulltextHeader =
      'pid\tfid\tthread_last_post\tauthor\ttitle\tsnippet';

  final DejavuVfsToolset tools;
  final _sessions = <_SearchSpec, _RemoteSearchSession>{};

  // Only a visible hit from this session may trigger a PID lookup.
  final postHits = <String, ForumSearchPostHit>{};
  int _files = 0;

  /// Reserved before each request and returned when it brings no page.
  int _pagesUsed = 0;
  bool searchedRemote = false;

  ForumVfs get _vfs => tools.vfs;

  Future<Map<String, dynamic>> run(
    Map<String, dynamic> input,
    LlmCancelToken token,
  ) async {
    final query = input['query']?.toString().trim() ?? '';
    if (query.isEmpty) return _fail('search_remote 缺少 query 关键词。');
    final type = switch (input['search_type']) {
      null || 'title' => ForumSearchType.title,
      'fulltext' => ForumSearchType.fulltext,
      _ => null,
    };
    if (type == null) return _fail('search_type 仅支持 title 或 fulltext。');
    if (type == ForumSearchType.fulltext && tools.focus.postCutoffMs != null) {
      return _fail('历史回顾不支持检索当前全文。');
    }
    final days = input.containsKey('days') ? input['days'] : 0;
    if (days is! int || !_days.contains(days)) {
      return _fail('days 仅支持整数 ${_days.join('、')}，省略或 0 不限时间。');
    }
    final rawBoard = input['board_id']?.toString().trim();
    final boardId = rawBoard == null || rawBoard.isEmpty || rawBoard == 'all'
        ? null
        : (tools.forum.catalog.resolveBoardId(rawBoard) ?? rawBoard);
    if (boardId != null && !_visible(boardId)) {
      return _fail('版块 $rawBoard 不在当前检索范围内。');
    }
    final page = _int(input['page']);
    final pages = _int(input['pages']);
    if (page == null || pages == null) return _fail('page 与 pages 须为整数。');
    final first = math.max(1, page);
    final count = pages.clamp(1, maxPagesPerCall);

    final key = (
      query: query.toLowerCase(),
      boardId: boardId,
      type: type,
      days: days,
    );
    // Each entry reserves exactly one query, pending or successful.
    if (!_sessions.containsKey(key) && _sessions.length >= maxQueries) {
      return _fail(
        '本轮会话远端 search_remote 已达上限（$maxQueries 次），请改用本地 sql 检索或复查 /tmp/ 中已有搜索结果。',
      );
    }
    final session = _sessions[key] ??= _RemoteSearchSession((
      query: query,
      boardId: boardId,
      type: type,
      days: days,
    ));
    session.users++;
    try {
      return await session.exclusive(() => _read(session, first, count, token));
    } finally {
      // Offline fallbacks and failures must not mask a later online retry
      // or count towards the successful query limit.
      if (--session.users == 0 && session.pages == 0) _sessions.remove(key);
    }
  }

  /// Models sometimes send numbers as text. Omitted values mean 1.
  static int? _int(Object? value) => switch (value) {
    null => 1,
    final num n => n.toInt(),
    final String s => int.tryParse(s.trim()),
    _ => null,
  };

  /// Where pages already read remain after the reader skips a search.
  String get savedNote => [
    for (final s in _sessions.values)
      if (s.pages > 0)
        '${_label(s.spec)}：已取 ${s.pages} 页 ${s.rows.length} ${_unit(s.spec)}，在 ${s.path}。',
  ].join();

  static Map<String, dynamic> _fail(String error) => {
    'ok': false,
    'error': error,
  };

  Future<Map<String, dynamic>> _read(
    _RemoteSearchSession session,
    int first,
    int count,
    LlmCancelToken token,
  ) async {
    token.check();
    final spec = session.spec;
    if (first > session.pages) {
      if (session.pages > 0 && !session.hasMore) {
        return {
          ..._fail('该搜索共 ${session.pages} 页，没有第 $first 页。'),
          'has_more': false,
          'saved_to': session.path,
        };
      }
      if (first > session.pages + 1) {
        return _fail(
          '结果页须依次读取，请从 page=${session.pages + 1} 开始，可用 pages 一次取多页。',
        );
      }
    }

    final last = first + count - 1;
    var stop = _SearchStop.requested;
    int? cooldown;
    String? failure;
    while (session.pages < last) {
      if (session.pages > 0 && !session.hasMore) break;
      if (_pagesUsed >= maxPages) {
        stop = _SearchStop.quota;
        break;
      }
      final AgentRemoteSearchResult result;
      try {
        result = await _request(session, token);
      } on LlmCancelledException {
        rethrow;
      } catch (error) {
        if (session.pages == 0 || token.isCancelled) rethrow;
        failure = '${error.runtimeType}';
        stop = _SearchStop.error;
        break;
      }
      if (!result.remoteUsed) {
        if (session.pages == 0) return _offline(result, spec);
        cooldown = result.cooldownSeconds;
        failure = result.note;
        stop = cooldown == null ? _SearchStop.error : _SearchStop.cooldown;
        break;
      }
      await _addPage(session, result);
      token.check();
    }
    if (session.pages > 0 && !session.hasMore) {
      stop = session.repeated
          ? _SearchStop.repeated
          : session.truncated
          ? _SearchStop.truncated
          : _SearchStop.end;
    }
    return _receipt(session, first, last, stop, cooldown, failure);
  }

  Future<AgentRemoteSearchResult> _request(
    _RemoteSearchSession session,
    LlmCancelToken token,
  ) async {
    final spec = session.spec;
    _pagesUsed++;
    var received = false;
    final page = session.pages + 1;
    final saved = session.pages == 0
        ? ''
        : ' · 已取 ${session.rows.length} ${_unit(spec)}';
    ToolStepDetail.report('正在读第 $page 页结果$saved');
    try {
      final result = await ForumRequestContext.run(
        () => tools.forum.searchForumRemote(
          query: spec.query,
          boardId: spec.boardId,
          searchType: spec.type,
          days: spec.days,
          pagePath: session.nextPath,
          cancelToken: token,
        ),
        onRateLimited: (wait) => ToolStepDetail.report(
          '论坛搜索冷却，${wait.inSeconds} 秒后续读第 $page 页$saved',
        ),
      );
      token.check();
      received = result.remoteUsed;
      return result;
    } finally {
      if (!received) _pagesUsed--;
    }
  }

  Future<void> _addPage(
    _RemoteSearchSession session,
    AgentRemoteSearchResult result,
  ) async {
    final spec = session.spec;
    searchedRemote = true;
    if (session.pages == 0) session.path = _newPath();
    final next = result.nextPagePath?.trim();
    session
      ..nextPath = next == null || next.isEmpty ? null : next
      ..siteTotal = math.max(session.siteTotal, result.totalCount)
      ..pageStarts.add(session.rows.length);

    // Paging repeats the search, so new replies can push rows onto the
    // following page. Keep the first copy.
    final before = session.seen.length;
    final hits = <ForumSearchPostHit>[];
    if (spec.type == ForumSearchType.fulltext) {
      hits.addAll(result.postHits.where((h) => session.seen.add(h.postId)));
      session.rows.addAll(_fulltextRows(hits));
    } else {
      session.rows.addAll(
        _titleRows(result.items.where((t) => session.seen.add(t.id)), spec),
      );
    }
    final received = spec.type == ForumSearchType.fulltext
        ? result.postHits.length
        : result.items.length;
    session.shifted += received - (session.seen.length - before);
    if (session.hasMore && session.seen.length == before) {
      session
        ..nextPath = null
        ..repeated = session.pages > 1;
    }
    await _write(session.path, spec.type, session.rows);
    for (final hit in hits) {
      if (_visible(hit.boardId)) postHits[hit.postId] = hit;
    }
  }

  String _newPath() => '/tmp/remote_search_${++_files}.tsv';

  static String _header(ForumSearchType type) =>
      type == ForumSearchType.fulltext ? _fulltextHeader : _titleHeader;

  Future<void> _write(String path, ForumSearchType type, List<String> rows) =>
      _vfs.writeFile(path, '${[_header(type), ...rows].join('\n')}\n');

  bool _visible(String boardId) =>
      _vfs.allowedBoardIds?.contains(boardId) != false;

  static String _day(DateTime time) => time.toIso8601String().split('T').first;

  Iterable<String> _fulltextRows(List<ForumSearchPostHit> hits) => [
    for (final h in hits)
      if (_visible(h.boardId))
        '${h.postId}\t${h.boardId}\t${_day(h.lastPostAt.toLocal())}\t${DejavuVfsToolset._tsvCell(h.authorName)}\t${DejavuVfsToolset._clipRunes(h.title, 120)}\t${DejavuVfsToolset._clipRunes(h.snippet, 240)}',
  ];

  List<String> _titleRows(Iterable<ThreadSummary> threads, _SearchSpec spec) {
    // Title results can include unfiltered cache entries, even when online.
    final since = spec.days == 0
        ? null
        : tools._clock().subtract(Duration(days: spec.days));
    final rows = <String>[];
    for (final t in threads) {
      if (!_visible(t.boardId) ||
          (since != null && t.lastPostAt.isBefore(since))) {
        continue;
      }
      tools._threadSummaries[t.id] = t;
      final cite = tools.citations.registerThread(
        threadId: t.id,
        title: t.title,
        meta: tools.forum.catalog.label(t.boardId),
      );
      _vfs.markThreadActive(t.id, aliasKey: cite.key);
      // Discuz creation dates are date-only markers, not instants.
      rows.add(
        '[${cite.key}]\t${t.id}\t${t.boardId}\t${_day(t.createdDate)}\t${_day(t.lastPostAt.toLocal())}\t${t.replyCount}\t${DejavuVfsToolset._tsvCell(t.authorName)}\t${DejavuVfsToolset._tsvCell(t.title)}',
      );
    }
    return rows;
  }

  static String _preview(ForumSearchType type, Iterable<String> rows) => [
    _header(type),
    ...rows.take(type == ForumSearchType.fulltext ? 10 : 24),
  ].join('\n');

  static String _label(_SearchSpec spec) =>
      '${spec.type == ForumSearchType.fulltext ? '站内全文检索' : '标题搜索'}「${spec.query}」'
      ' · ${spec.days == 0 ? '不限时间' : '近 ${spec.days} 天'}';

  static String _unit(_SearchSpec spec) =>
      spec.type == ForumSearchType.fulltext ? '条' : '帖';

  /// The first page was unavailable. Titles can still use local matches.
  Future<Map<String, dynamic>> _offline(
    AgentRemoteSearchResult result,
    _SearchSpec spec,
  ) async {
    final base = <String, dynamic>{
      'action': 'search_remote',
      'search_type': spec.type.name,
      'days': spec.days,
      'remote_used': false,
      'cooldown_seconds': ?result.cooldownSeconds,
    };
    if (spec.type == ForumSearchType.fulltext) {
      return {..._fail(result.note ?? '未完成远端全文检索，请改查本地缓存。'), ...base};
    }
    final rows = _titleRows(result.items, spec);
    final path = _newPath();
    await _write(path, spec.type, rows);
    return {
      'ok': true,
      ...base,
      'query': spec.query,
      'returned': rows.length,
      'saved_to': path,
      'tsv_preview': _preview(spec.type, rows),
      'note':
          '${result.note ?? '未连到论坛，仅含本地匹配。'}date 为发帖日，last_post 为末回日。引用前核对原楼时间。',
      'summary': '${_label(spec)} · 命中 ${rows.length} 帖（本地退化） · 已写入 $path',
      'artifacts': <String>['${rows.length} 帖', path],
    };
  }

  Map<String, dynamic> _receipt(
    _RemoteSearchSession session,
    int first,
    int last,
    _SearchStop stop,
    int? cooldown,
    String? failure,
  ) {
    final spec = session.spec;
    final next = session.pages + 1;
    final reason = switch (stop) {
      _SearchStop.quota => '本轮站内搜索已用完 $maxPages 页额度，作答时说明结果未取完。',
      _SearchStop.cooldown => '论坛搜索冷却中，约 $cooldown 秒后可续取第 $next 页。',
      _SearchStop.error => '第 $next 页读取失败：${failure ?? '原因未知'}',
      _SearchStop.truncated => '站方只列出了一部分结果，其余无法翻到，作答时说明结果不全。',
      _SearchStop.repeated => '第 ${session.pages} 页与已取结果重复，无法继续翻页，结果可能不全。',
      _ => '',
    };
    if (first > session.pages) {
      return {
        ..._fail(
          '$reason${session.pages > 0 ? '已取结果仍在 ${session.path}。' : ''}',
        ),
        'stopped_reason': stop.name,
        'cooldown_seconds': ?cooldown,
        if (session.pages > 0) ...{
          'has_more': session.hasMore,
          'next_page': next,
          'saved_to': session.path,
        },
      };
    }

    final end = last < session.pages
        ? session.pageStarts[last]
        : session.rows.length;
    final rows = session.rows.sublist(session.pageStarts[first - 1], end);
    // Hits on hidden boards must not leak through the site's own count.
    final allowed = _vfs.allowedBoardIds;
    final total =
        allowed == null ||
            (spec.boardId != null && allowed.contains(spec.boardId))
        ? session.siteTotal
        : null;
    final unit = _unit(spec);
    // Unfinished searches state the gap, so an answer can state it too.
    final counts =
        '已取 ${session.rows.length} $unit${spec.type == ForumSearchType.title ? '（含本地匹配）' : ''}，'
        '${total == null ? '站内总数未知' : '站内共 $total $unit'}。';
    final coverage = session.hasMore
        ? '已取 ${session.pages} 页，后面还有结果。$counts${stop == _SearchStop.requested ? '需要覆盖整段时间或归纳全貌时，用相同条件传 page=$next 续取。' : ''}'
        : stop == _SearchStop.end
        ? '站方结果已取完。'
        : counts;
    final range = stop == _SearchStop.end
        ? '全部 ${session.pages} 页'
        : session.pages == 1
        ? '首页'
        : '前 ${session.pages} 页';
    return {
      'ok': true,
      'action': 'search_remote',
      'query': spec.query,
      'search_type': spec.type.name,
      'days': spec.days,
      'remote_used': true,
      'pages_read': session.pages,
      'returned': rows.length,
      'total_saved': session.rows.length,
      'site_total': ?total,
      'has_more': session.hasMore,
      if (session.hasMore) 'next_page': next,
      'stopped_reason': stop.name,
      'cooldown_seconds': ?cooldown,
      'saved_to': session.path,
      'tsv_preview': _preview(spec.type, rows),
      'note':
          '$coverage$reason${spec.type == ForumSearchType.fulltext ? '摘要是未核实的线索，按 pid 从新到旧。thread_last_post 是整帖末回日，不是该楼发帖日。用 fetch_thread(post_id="命中的pid") 定位，再用 sh 读返回路径。pid 不是 tid 或楼号。' : '首页已合并本地匹配。date 为发帖日，last_post 为末回日。引用前核对原楼时间。'}',
      'summary':
          '${_label(spec)} · $range ${session.rows.length} $unit${session.hasMore ? '，还有后续页' : ''} · 已写入 ${session.path}',
      'artifacts': <String>['${session.rows.length} $unit', session.path],
    };
  }
}
