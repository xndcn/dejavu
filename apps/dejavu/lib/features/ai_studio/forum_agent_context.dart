import 'package:ai_core/ai_core.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'forum_intelligence_source.dart';

/// App-layer adapter implementing [AgentForumContext] over [ForumRepository]
/// and [ForumIntelligenceSource], keeping `ai_core` purely Dart and decoupled
/// from Drift/Flutter.
class ForumAgentContext extends AgentForumContext {
  ForumAgentContext({
    required this.repository,
    required this.intelligenceSource,
    this.profileStatsStore,
    this.visibleBoardIds,
    this.currentThreadId,
    this.prePostCheck = false,
    this.currentThreadPosts = const <Post>[],
    this.currentPostIdsBySequence = const <int, String>{},
  });

  final ForumRepository repository;
  final bool prePostCheck;
  final ForumIntelligenceSource intelligenceSource;
  final ProfileStatsStore? profileStatsStore;
  @override
  final List<String>? visibleBoardIds;
  @override
  final String? currentThreadId;

  @override
  final List<Post> currentThreadPosts;

  @override
  final Map<int, String> currentPostIdsBySequence;

  @override
  String get siteId => repository.siteId;

  @override
  BoardCatalog get catalog => repository.catalog;

  Future<ThreadPage> _page(
    String threadId,
    PageLocator at,
    LlmCancelToken? token, {
    bool force = false,
    void Function()? onRefresh,
  }) async {
    token?.check();
    try {
      final page = await repository.loadThreadPage(
        threadId,
        at,
        force: force,
        priority: RequestPriority.prefetch,
        cancellation: token,
        allowStale: !prePostCheck,
        onRefresh: onRefresh,
      );
      token?.check();
      return page;
    } on RequestCancelledException {
      throw const LlmCancelledException();
    }
  }

  @override
  Future<({ThreadSummary? meta, List<Post> posts, bool fromCache})> peekThread(
    String threadId, {
    bool includeTail = false,
    LlmCancelToken? cancelToken,
  }) async {
    cancelToken?.check();
    final meta = await repository.cachedThread(threadId);
    var refreshed = false;
    void onRefresh() => refreshed = true;
    final first = await _page(
      threadId,
      const PageNumber(1),
      cancelToken,
      onRefresh: onRefresh,
    );
    final live = first.posts.where((p) => !p.isDeleted).toList();
    if (includeTail &&
        (first.totalPages > 1 ||
            (!refreshed &&
                meta != null &&
                meta.replyCount + 1 > first.posts.length))) {
      final last = await _page(
        threadId,
        const LastPage(),
        cancelToken,
        force: prePostCheck,
        onRefresh: onRefresh,
      );
      if (last.page == first.page) live.clear();
      final ids = live.map((p) => p.id).toSet();
      live.addAll(
        last.posts.where((post) => !post.isDeleted && ids.add(post.id)),
      );
    }
    cancelToken?.check();
    final posts = includeTail && !prePostCheck && live.length > 4
        ? [live.first, ...live.skip(live.length - 3)]
        : live;
    return (
      meta: meta ?? await repository.cachedThread(threadId),
      posts: posts,
      fromCache: !refreshed,
    );
  }

  @override
  Future<List<Post>> readThreadPage(
    String threadId,
    int page, {
    LlmCancelToken? cancelToken,
  }) async {
    final result = await _page(
      threadId,
      PageNumber(page < 1 ? 1 : page),
      cancelToken,
    );
    return result.posts.where((p) => !p.isDeleted).toList();
  }

  @override
  Future<List<ThreadSummary>> listBoardThreads({
    required String boardId,
    required ThreadListSort sort,
    required int hours,
    bool unreadOnly = false,
    LlmCancelToken? cancelToken,
  }) async {
    cancelToken?.check();
    final clampedHours = hours.clamp(1, 336);
    final allowedBoards =
        (visibleBoardIds != null && visibleBoardIds!.isNotEmpty)
        ? visibleBoardIds!
        : catalog.intelligenceBoardIds;
    final trimmedBoard = boardId.trim();
    final resolvedBoard = trimmedBoard.isEmpty || trimmedBoard == 'all'
        ? null
        : (catalog.resolveBoardId(trimmedBoard) ?? trimmedBoard);
    final targetBoards = resolvedBoard == null
        ? allowedBoards
        : <String>[resolvedBoard];

    final cached = await repository.loadRecentCachedThreads(
      boardIds: targetBoards,
      since: Duration(hours: clampedHours),
      limit: 60,
    );
    var items = List<ThreadSummary>.from(cached);
    // Shell projections do not carry the explicit forum_sync token.
    if (items.isEmpty &&
        targetBoards.isNotEmpty &&
        (!prePostCheck || cancelToken != null)) {
      try {
        final fetched = await repository.fetchThreadsInTimeWindow(
          targetBoards.first,
          filterSeconds: clampedHours * 3600,
          sort: sort,
          cancellation: cancelToken,
        );
        items = List<ThreadSummary>.from(fetched.threads);
      } catch (_) {
        // Degrade gracefully to empty list when offline.
      }
    }
    if (unreadOnly && items.isNotEmpty) {
      final unreadIds = await intelligenceSource.unread(items);
      items = items.where((t) => unreadIds.contains(t.id)).toList();
    }
    switch (sort) {
      case ThreadListSort.replies:
        items.sort((a, b) => b.replyCount.compareTo(a.replyCount));
      case ThreadListSort.views:
        items.sort((a, b) => b.viewCount.compareTo(a.viewCount));
      case ThreadListSort.lastPost:
        items.sort((a, b) => b.lastPostAt.compareTo(a.lastPostAt));
      case ThreadListSort.dateline:
        items.sort((a, b) => b.createdDate.compareTo(a.createdDate));
    }
    return items.take(40).toList();
  }

  @override
  Future<List<ThreadSummary>> searchForumCache({
    required String query,
    String? boardId,
    bool soldOnly = false,
    int limit = 15,
  }) {
    final trimmed = boardId?.trim();
    final resolvedBoard = trimmed == null || trimmed.isEmpty
        ? null
        : (catalog.resolveBoardId(trimmed) ?? trimmed);
    return repository.searchCachedThreads(
      query: query,
      boardId: resolvedBoard,
      soldOnly: soldOnly,
      limit: limit,
    );
  }

  @override
  Future<
    ({
      List<DailyFootprint> reads,
      int activeSeconds,
      List<({ThreadSummary thread, int delta})> alerts,
    })
  >
  readingFootprint(String dateKey, {int minReplyDelta = 5}) async {
    final reads = await intelligenceSource.reads(dateKey);
    final activeSeconds = await intelligenceSource.activeSeconds(dateKey);
    final alerts = <({ThreadSummary thread, int delta})>[];
    for (final r in reads) {
      final seen = r.repliesSeen;
      if (seen == null) continue;
      final meta = await repository.cachedThread(r.source.threadId);
      if (meta == null) continue;
      final delta = meta.replyCount - seen;
      if (delta >= minReplyDelta) {
        alerts.add((thread: meta, delta: delta));
      }
    }
    alerts.sort((a, b) => b.delta.compareTo(a.delta));
    return (reads: reads, activeSeconds: activeSeconds, alerts: alerts);
  }

  @override
  Future<({List<Post> posts, int page, int totalPages})> readThreadLastPage(
    String threadId, {
    LlmCancelToken? cancelToken,
  }) async {
    final result = await _page(threadId, const LastPage(), cancelToken);
    return (
      posts: result.posts.where((p) => !p.isDeleted).toList(),
      page: result.page,
      totalPages: result.totalPages,
    );
  }

  @override
  Future<Map<int, List<Post>>> groupCachedThreadPages(
    String threadId,
    List<Post> posts,
  ) => repository.groupCachedThreadPages(threadId, posts);

  @override
  Future<List<Post>> loadCachedThreadPosts(String threadId) async {
    final dbPosts = await repository.loadCachedThreadPosts(threadId);
    if (threadId == currentThreadId && currentThreadPosts.isNotEmpty) {
      if (dbPosts.length <= currentThreadPosts.length) {
        final dbIds = dbPosts.map((p) => p.id).toSet();
        if (currentThreadPosts.every((p) => dbIds.contains(p.id))) {
          return dbPosts;
        }
        final byId = <String, Post>{
          for (final p in currentThreadPosts) p.id: p,
          for (final p in dbPosts) p.id: p,
        };
        final merged = byId.values.toList()
          ..sort((a, b) => a.sortKey.compareTo(b.sortKey));
        return merged;
      }
      return dbPosts;
    }
    return dbPosts;
  }

  @override
  Future<({ThreadSummary? meta, List<Post> posts, String? sincePostId})>
  readThreadDelta(
    String threadId, {
    String? sincePostId,
    LlmCancelToken? cancelToken,
  }) async {
    cancelToken?.check();
    final progress = await repository.loadReadProgress(threadId);
    final explicit = sincePostId != null && sincePostId.isNotEmpty;
    final effectiveSince = explicit ? sincePostId : progress?.lastReadPostId;
    try {
      if (explicit) {
        final anchor = await _page(
          threadId,
          ContainingPost(sincePostId),
          cancelToken,
          force: true,
        );
        if (anchor.page < anchor.totalPages &&
            anchor.posts.lastOrNull?.id == sincePostId) {
          await _page(threadId, PageNumber(anchor.page + 1), cancelToken);
        }
      } else {
        await repository.resolveReplyLanding(
          threadId,
          entry: progress,
          refreshTail: true,
          cancellation: cancelToken,
        );
      }
    } on RequestCancelledException {
      throw const LlmCancelledException();
    } on ForumException {
      // An offline fallback must still obey the same cursor.
      cancelToken?.check();
    }
    cancelToken?.check();
    final cached = await repository.loadCachedThreadPosts(threadId);
    final index = cached.indexWhere((p) => p.id == effectiveSince);
    final List<Post> delta;
    if (explicit) {
      delta = index < 0 ? const [] : cached.sublist(index + 1);
    } else if (progress != null) {
      delta = cached.where(progress.isNewReply).toList();
    } else {
      delta = cached;
    }
    cancelToken?.check();
    return (
      meta: await repository.cachedThread(threadId),
      posts: delta,
      sincePostId: effectiveSince,
    );
  }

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
    cancelToken?.check();
    final allowedBoards =
        (visibleBoardIds != null && visibleBoardIds!.isNotEmpty)
        ? visibleBoardIds!
        : catalog.intelligenceBoardIds;
    final trimmed = boardId?.trim() ?? '';
    final targetBoards = trimmed.isEmpty || trimmed.toLowerCase() == 'all'
        ? allowedBoards
        : <String>[catalog.resolveBoardId(trimmed) ?? trimmed];

    final elapsedSeconds = repository.now
        .toUtc()
        .difference(since.toUtc())
        .inSeconds;
    final filterSeconds = _alignWindowFilterSeconds(elapsedSeconds);

    var offlineDegraded = false;

    // Polite concurrency: process up to 2 boards in parallel, each fetching
    // dateline (true new threads), replies (hot threads), and lastpost page 1
    // (latest activity). Any single-board failure degrades smoothly to Drift cache.
    const maxConcurrentBoards = 2;
    for (var i = 0; i < targetBoards.length; i += maxConcurrentBoards) {
      cancelToken?.check();
      final batch = targetBoards.skip(i).take(maxConcurrentBoards).toList();
      final results = await Future.wait<bool>([
        for (final b in batch)
          _syncBoardForDelta(
            b,
            filterSeconds: filterSeconds,
            cancelToken: cancelToken,
          ),
      ]);
      if (results.any((ok) => !ok)) {
        offlineDegraded = true;
      }
    }

    cancelToken?.check();
    final snapshot = await repository.loadBoardDelta(
      boardIds: targetBoards.isEmpty ? null : targetBoards,
      since: since,
      unreadOnly: unreadOnly,
      minVelocity: minVelocity,
      prevMaxTid: prevMaxTid,
      previouslyReportedReplyCounts: previouslyReportedReplyCounts,
      limit: limit,
    );
    return AgentBoardDeltaResult(
      newThreads: snapshot.newThreads,
      surgingThreads:
          <({ThreadSummary thread, double repliesPerHour, bool measured})>[
            for (final s in snapshot.surgingThreads)
              (
                thread: s.thread,
                repliesPerHour: s.repliesPerHour,
                measured: s.measured,
              ),
          ],
      updatedReadThreads:
          <({ThreadSummary thread, int deltaReplies, String? lastReadPostId})>[
            for (final u in snapshot.updatedReadThreads)
              (
                thread: u.thread,
                deltaReplies: u.deltaReplies,
                lastReadPostId: u.lastReadPostId,
              ),
          ],
      offlineDegraded: offlineDegraded,
      totalScanned: snapshot.totalScanned,
      totalNew: snapshot.totalNew,
      totalSurging: snapshot.totalSurging,
      totalUpdatedRead: snapshot.totalUpdatedRead,
      maxObservedTid: snapshot.maxObservedTid,
      alreadyReportedThreadIds: snapshot.alreadyReportedThreadIds,
    );
  }

  static int _alignWindowFilterSeconds(int elapsedSeconds) {
    if (elapsedSeconds <= 43200) return 43200; // >= 12h
    if (elapsedSeconds <= 86400) return 86400; // 24h
    if (elapsedSeconds <= 172800) return 172800; // 48h
    return 604800; // 7d cap for Discuz filter
  }

  Future<bool> _syncBoardForDelta(
    String boardId, {
    required int filterSeconds,
    LlmCancelToken? cancelToken,
  }) async {
    var ok = true;
    Future<void> runStep(Future<void> Function() fn) async {
      cancelToken?.check();
      try {
        await fn();
      } catch (e) {
        if (e is LlmCancelledException || cancelToken?.isCancelled == true) {
          throw const LlmCancelledException();
        }
        ok = false;
      }
    }

    await runStep(
      () => repository.fetchThreadsInTimeWindow(
        boardId,
        filterSeconds: filterSeconds,
        sort: ThreadListSort.dateline,
        scope: 'daily_delta',
        cancellation: cancelToken,
      ),
    );
    if (!ok) return false;
    await runStep(
      () => repository.fetchThreadsInTimeWindow(
        boardId,
        filterSeconds: filterSeconds,
        sort: ThreadListSort.replies,
        scope: 'daily_delta',
        cancellation: cancelToken,
      ),
    );
    if (!ok) return false;
    await runStep(
      () => repository.refreshThreadList(
        boardId,
        page: 1,
        priority: RequestPriority.prefetch,
        scope: 'daily_delta',
        cancellation: cancelToken,
        updateListCache: false,
      ),
    );
    return ok;
  }

  @override
  Future<ThreadPage?> readSearchPost(
    String postId, {
    LlmCancelToken? cancelToken,
  }) async {
    cancelToken?.check();
    final location = await repository.resolveRemotePostLocation(
      postId,
      cancellation: cancelToken,
    );
    cancelToken?.check();
    if (location == null) return null;
    final number = location.page;
    return _page(
      location.threadId,
      number != null && number > 0
          ? PageNumber(number)
          : ContainingPost(postId),
      cancelToken,
    );
  }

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
    cancelToken?.check();
    final trimmed = boardId?.trim();
    final resolvedBoard = trimmed == null || trimmed.isEmpty
        ? null
        : (catalog.resolveBoardId(trimmed) ?? trimmed);
    final request = ForumSearchQuery(
      keyword: query,
      boardId: resolvedBoard,
      days: days,
      searchType: searchType,
      sort: sort,
      pagePath: pagePath,
    );
    // Local matches can stand in for a first title page, never a later one.
    final remoteOnly =
        searchType == ForumSearchType.fulltext || (pagePath ?? '').isNotEmpty;
    try {
      if (searchType == ForumSearchType.fulltext) {
        // The title path merges local thread summaries, losing PID-only hits.
        final page = await repository.searchForumRemoteOnly(
          request,
          cancellation: cancelToken,
        );
        cancelToken?.check();
        if (page.searchType != searchType || page.items.isNotEmpty) {
          return const AgentRemoteSearchResult(note: '论坛未返回全文搜索结果页。');
        }
        return AgentRemoteSearchResult(
          postHits: page.postHits,
          totalCount: page.totalCount,
          nextPagePath: page.nextPagePath,
          remoteUsed: true,
        );
      }
      final res = await repository.searchRemoteThreads(
        request,
        cancellation: cancelToken,
      );
      return AgentRemoteSearchResult(
        items: res.page.items,
        totalCount: res.page.totalCount,
        nextPagePath: res.page.nextPagePath,
        remoteUsed: res.remoteUsed,
        note: res.fallbackNote,
      );
    } on RateLimitedException catch (e) {
      cancelToken?.check();
      final secs = e.retryAfter?.inSeconds ?? 30;
      if (remoteOnly) {
        return AgentRemoteSearchResult(
          cooldownSeconds: secs,
          note: '论坛搜索冷却中，需等待 $secs 秒。请先查本地缓存。',
        );
      }
      final local = await repository.searchCachedThreads(
        query: query,
        boardId: resolvedBoard,
        limit: 15,
      );
      return AgentRemoteSearchResult(
        items: local,
        totalCount: local.length,
        remoteUsed: false,
        cooldownSeconds: secs,
        note: '触发论坛搜索冷却（需等待 $secs 秒），已自动回退并返回本地缓存匹配结果。',
      );
    } on ForumException catch (e) {
      cancelToken?.check();
      if (remoteOnly) {
        return AgentRemoteSearchResult(note: '远端搜索受限（${e.message}），请改查本地缓存。');
      }
      final local = await repository.searchCachedThreads(
        query: query,
        boardId: resolvedBoard,
        limit: 15,
      );
      return AgentRemoteSearchResult(
        items: local,
        totalCount: local.length,
        remoteUsed: false,
        note: '远端搜索受限（${e.message}），已退回本地缓存结果。',
      );
    }
  }

  @override
  Future<List<AgentMemoryEntry>> searchLocalMemory({
    required String query,
    String scope = 'all',
    int days = 60,
    int limit = 15,
  }) async {
    final hits = await repository.searchLocalMemory(
      query: query,
      scope: scope,
      days: days,
      limit: limit,
    );
    return <AgentMemoryEntry>[
      for (final h in hits)
        AgentMemoryEntry(
          sourceType: h.sourceType,
          title: h.title,
          dateKey: h.dateKey,
          snippet: h.snippet,
          threadId: h.threadId,
          artifactId: h.artifactId,
        ),
    ];
  }

  @override
  Future<List<UserThreadItem>> getAuthorThreads(
    String userId, {
    int limit = 10,
    LlmCancelToken? cancelToken,
  }) async {
    cancelToken?.check();
    final cached = await repository.cachedMemberTopics(userId);
    cancelToken?.check();
    if ((prePostCheck && cancelToken == null) ||
        (cached.pages.isNotEmpty && cached.fresh)) {
      return cached.pages.expand((p) => p.items).take(limit).toList();
    }
    try {
      final page = await repository.refreshMemberTopics(
        userId,
        page: 1,
        cancellation: cancelToken,
      );
      cancelToken?.check();
      return page.items.take(limit).toList();
    } catch (e) {
      cancelToken?.check();
      if (e is LlmCancelledException) rethrow;
      if (cached.pages.isNotEmpty) {
        return cached.pages.expand((p) => p.items).take(limit).toList();
      }
      rethrow;
    }
  }

  @override
  Future<AgentMemberActivityStats> getUserActivityStats(String userId) async {
    final store = profileStatsStore;
    if (store == null) return AgentMemberActivityStats(userId: userId);
    final stats = await store.loadMemberActivityStats(siteId, userId);
    return AgentMemberActivityStats(
      userId: stats.userId,
      profile: stats.profile,
      cachedTotalPosts: stats.cachedTotalPosts,
      starterOpCount: stats.starterOpCount,
      opReplyCount: stats.opReplyCount,
      otherReplyCount: stats.otherReplyCount,
      distinctThreadCount: stats.distinctThreadCount,
      coverageRatio: stats.coverageRatio,
      earliestPostAt: stats.earliestPostAt,
      latestPostAt: stats.latestPostAt,
      boardBreakdown: <AgentMemberBoardStat>[
        for (final b in stats.boardBreakdown)
          AgentMemberBoardStat(
            boardId: b.boardId,
            boardName: b.boardName,
            totalPosts: b.totalPosts,
            starterOpCount: b.starterOpCount,
            replyCount: b.replyCount,
          ),
      ],
      hourlyCounts: stats.hourlyCounts,
      avgChars: stats.avgChars,
      medianChars: stats.medianChars,
      quoteReplyRatio: stats.quoteReplyRatio,
      imagePostRatio: stats.imagePostRatio,
      editRatio: stats.editRatio,
      topClients: stats.topClients,
      topParticipatedThreads: <AgentMemberThreadStat>[
        for (final t in stats.topParticipatedThreads)
          AgentMemberThreadStat(
            threadId: t.threadId,
            boardId: t.boardId,
            boardName: t.boardName,
            threadTitle: t.threadTitle,
            postCount: t.postCount,
            latestPostAt: t.latestPostAt,
            isAuthorOp: t.isAuthorOp,
          ),
      ],
      latestCachedPostAtMs: stats.latestCachedPostAtMs,
    );
  }

  @override
  Future<List<AgentMemberCachedPost>> getUserCachedPosts(
    String userId, {
    String role = 'all',
    String? boardId,
    String sort = 'diverse',
    int limit = 15,
    int offset = 0,
  }) async {
    final store = profileStatsStore;
    if (store == null) return const <AgentMemberCachedPost>[];
    final roleFilter = switch (role) {
      'op' => MemberPostRoleFilter.op,
      'reply' => MemberPostRoleFilter.reply,
      _ => MemberPostRoleFilter.all,
    };
    final sortMode = switch (sort) {
      'recent' => MemberPostSort.recent,
      'longest' => MemberPostSort.longest,
      _ => MemberPostSort.diverse,
    };
    final posts = await store.loadMemberCachedPosts(
      siteId,
      userId,
      role: roleFilter,
      boardId: boardId,
      sort: sortMode,
      limit: limit,
      offset: offset,
    );
    return _mapMemberPosts(posts);
  }

  @override
  Future<List<AgentMemberCachedPost>> searchUserCachedPosts(
    String userId, {
    required String query,
    String? boardId,
    String role = 'all',
    int limit = 15,
  }) async {
    final store = profileStatsStore;
    if (store == null) return const <AgentMemberCachedPost>[];
    final roleFilter = switch (role) {
      'op' => MemberPostRoleFilter.op,
      'reply' => MemberPostRoleFilter.reply,
      _ => MemberPostRoleFilter.all,
    };
    final posts = await store.loadMemberCachedPosts(
      siteId,
      userId,
      role: roleFilter,
      boardId: boardId,
      sort: MemberPostSort.recent,
      query: query,
      limit: limit,
    );
    return _mapMemberPosts(posts);
  }

  static List<AgentMemberCachedPost> _mapMemberPosts(
    List<CachedMemberPost> posts,
  ) => <AgentMemberCachedPost>[
    for (final p in posts)
      AgentMemberCachedPost(
        postId: p.postId,
        threadId: p.threadId,
        boardId: p.boardId,
        boardName: p.boardName,
        threadTitle: p.threadTitle,
        floor: p.floor,
        role: p.role.name,
        postedAt: p.postedAt,
        editedAt: p.editedAt,
        clientTag: p.clientTag,
        plainText: p.plainText,
        quotedAuthor: p.quotedAuthor,
        quotedExcerpt: p.quotedExcerpt,
        imageCount: p.imageCount,
        charCount: p.charCount,
      ),
  ];

  late final AgentSqlExecutor _sqlExecutor = AgentSqlExecutor(
    repository.db,
    siteId: siteId,
    catalog: catalog,
    clock: () => repository.now,
  );

  @override
  Future<AgentSqlResult> executeReadOnlySql(
    String sql, {
    Set<String>? allowedBoardIds,
    int maxRows = 500,
    LlmCancelToken? cancelToken,
  }) => _sqlExecutor.execute(
    sql,
    allowedBoardIds: allowedBoardIds ?? expandedBoards(visibleBoardIds),
    maxRows: maxRows,
    cancelToken: cancelToken,
  );

  @override
  Future<ThreadSummary?> loadCachedThreadMeta(String threadId) =>
      repository.cachedThread(threadId);

  @override
  Future<List<AgentFavoriteThread>> loadFavoriteThreads({int limit = 200}) =>
      _sqlExecutor.loadFavoriteThreads(limit: limit);

  @override
  Future<List<AgentLocalPostNote>> loadLocalPostNotes({
    String? threadId,
    int limit = 200,
  }) => _sqlExecutor.loadLocalPostNotes(threadId: threadId, limit: limit);

  @override
  Future<List<AgentLocalPostHighlight>> loadLocalPostHighlights({
    String? threadId,
    int limit = 300,
  }) => _sqlExecutor.loadLocalPostHighlights(threadId: threadId, limit: limit);

  @override
  Future<List<AgentCachedSummary>> loadCachedSummaries({
    String? threadId,
    int limit = 100,
  }) => _sqlExecutor.loadCachedSummaries(threadId: threadId, limit: limit);

  @override
  Future<List<AgentLivingArtifactView>> loadLivingArtifacts({
    String? kind,
    String? id,
    int limit = 100,
  }) => _sqlExecutor.loadLivingArtifacts(kind: kind, id: id, limit: limit);

  @override
  Future<List<({String threadId, String threadTitle, String excerpt})>>
  loadMyRecentReplies({int limit = 20}) =>
      repository.loadRecentMyReplies(limit: limit);

  @override
  Future<bool> syncBoardWindow(
    String boardId, {
    required DateTime since,
    LlmCancelToken? cancelToken,
  }) async {
    cancelToken?.check();
    final elapsedSeconds = repository.now
        .toUtc()
        .difference(since.toUtc())
        .inSeconds;
    final filterSeconds = _alignWindowFilterSeconds(elapsedSeconds);
    return _syncBoardForDelta(
      boardId,
      filterSeconds: filterSeconds,
      cancelToken: cancelToken,
    );
  }

  @override
  Future<List<ThreadSummary>> loadThreadsActiveInWindow({
    required List<String> boardIds,
    required int fromMs,
    required int toMs,
    bool allowLaterActivity = false,
    int limit = 300,
  }) => repository.loadThreadsActiveInWindow(
    boardIds: boardIds,
    fromMs: fromMs,
    toMs: toMs,
    allowLaterActivity: allowLaterActivity,
    limit: limit,
  );
  @override
  Future<Map<String, CatchupCacheStats>> loadCatchupCacheStats(
    List<String> threadIds, {
    required CatchupWindow window,
    required LlmCancelToken cancelToken,
  }) async {
    final current = currentThreadId;
    final includeCurrent =
        current != null &&
        currentThreadPosts.isNotEmpty &&
        threadIds.contains(current);
    final stats = await repository.loadCatchupCacheStats(
      includeCurrent
          ? threadIds.where((id) => id != current).toList()
          : threadIds,
      window: window,
      checkCancelled: cancelToken.check,
    );
    // Preserve the reader's merged in-memory and persisted view.
    if (includeCurrent) {
      stats.addAll(
        await super.loadCatchupCacheStats(
          [current],
          window: window,
          cancelToken: cancelToken,
        ),
      );
    }
    return stats;
  }

  @override
  Future<Map<String, List<ThreadReplySnapshot>>> loadThreadReplySnapshots(
    List<String> threadIds, {
    int? beforeOrAtMs,
  }) async {
    if (threadIds.isEmpty) return const <String, List<ThreadReplySnapshot>>{};
    final sinceMs = beforeOrAtMs != null
        ? beforeOrAtMs - kCatchupSnapshotLookback.inMilliseconds
        : null;
    final raw = await repository.loadStatSnapshots(
      threadIds,
      lookback: kCatchupSnapshotLookback,
      sinceMs: sinceMs,
    );
    return <String, List<ThreadReplySnapshot>>{
      for (final e in raw.entries)
        e.key: <ThreadReplySnapshot>[
          for (final pt in e.value)
            ThreadReplySnapshot(
              tsMs: pt.timestamp.toUtc().millisecondsSinceEpoch,
              replyCount: pt.replyCount,
            ),
        ],
    };
  }

  @override
  Future<Map<String, ThreadReadCursor>> loadThreadReadCursors(
    List<String> threadIds,
  ) async {
    final rows = await repository.loadReadStatesForThreads(threadIds);
    final interacted = await repository.interactedThreads(rows.keys);
    return <String, ThreadReadCursor>{
      for (final e in rows.entries)
        e.key: ThreadReadCursor(
          lastOpenedAtMs: e.value.lastOpenedAtMs,
          lastReadPostId: e.value.lastReadPostId,
          lastReadSortKey: e.value.lastReadSortKey,
          lastReadReplyCount: e.value.lastReadReplyCount,
          lastTailPage: e.value.lastTailPage,
          activeSeconds: e.value.activeSeconds,
          origin: ReadOrigin.fromWire(e.value.origin),
          fullSeconds: e.value.fullSeconds,
          interacted: interacted.contains(e.key),
        ),
    };
  }

  @override
  Future<List<Post>> ensureThreadPostsForRange(
    String threadId, {
    int? sinceFloor,
    int? startPageHint,
    bool includeOp = true,
    bool allowNetwork = true,
    LlmCancelToken? cancelToken,
  }) async {
    cancelToken?.check();
    final cached = await repository.loadCachedThreadPosts(threadId);
    cancelToken?.check();
    if (!allowNetwork) return cached;
    final pages = Map.of(
      await repository.groupCachedThreadPages(threadId, cached),
    );
    var total = await repository.cachedThreadPageCount(threadId);
    final meta = await repository.cachedThread(threadId);
    final expected = (meta?.replyCount ?? 0) + 1;
    final checked = <int>{};
    var changed = false;
    var offline = false;

    // Keep OP and tail available for context. Spend the three interior-page
    // slots on the start of the requested range, then sample the remaining gap.
    Future<void> check(PageLocator locator, {bool force = false}) async {
      cancelToken?.check();
      if (offline) return;
      final number = locator is PageNumber ? locator.page : total;
      if (number != null && !checked.add(number)) return;
      try {
        final result = await _page(
          threadId,
          locator,
          cancelToken,
          force: force,
          onRefresh: () => changed = true,
        );
        checked.add(result.page);
        total = result.totalPages;
        pages[result.page] = result.posts;
      } on ForumException catch (e) {
        cancelToken?.check();
        // A sparse replay can lack a particular page. Don't keep trying on
        // a disconnected, expired or rate-limited session.
        offline = e is! ForbiddenException && e is! ParseException;
      }
    }

    if (includeOp && !pages.containsKey(1)) {
      await check(const PageNumber(1));
    }
    // A cached first page can have been the entire thread when it was
    // fetched. Use its length only with evidence that it was a full page.
    var size = 50;
    final first = pages[1];
    if (first != null &&
        (total ?? 1) > 1 &&
        first.length >= 10 &&
        first.first.floor == 1 &&
        first.last.floor == first.length &&
        (checked.contains(1) ||
            pages.entries.any(
              (e) =>
                  e.key > 1 &&
                  e.value.firstOrNull?.floor == (e.key - 1) * first.length + 1,
            ))) {
      size = first.length;
    }
    // sinceFloor is exclusive: #50 is followed by #51 on page 2.
    final start = sinceFloor != null && sinceFloor > 0
        ? sinceFloor ~/ size + 1
        : null;
    final hints = <int>{
      ?start,
      if (startPageHint != null && startPageHint >= (start ?? 1)) startPageHint,
    };
    for (final n in hints) {
      final limit = total;
      if (limit != null && n > limit && (n - 1) * size >= expected) continue;
      final last = pages[n]?.lastOrNull?.floor;
      final partial = last != null && last < n * size && last < expected;
      await check(PageNumber(n), force: partial);
    }
    final tail = total;
    if (tail == null || !checked.contains(tail)) {
      await check(const LastPage());
    }
    final end = total;
    if (end != null && end > 2 && !offline) {
      final from = (start ?? startPageHint ?? 1).clamp(1, end);
      final targets = <int>{
        if (from < end && (sinceFloor ?? 0) % size >= size - 2) from + 1,
        (from + end) ~/ 2,
        end - 1,
        from + 1,
      };
      var slots = 3 - checked.where((n) => n > 1 && n < end).length;
      for (final n in targets) {
        if (slots <= 0 || offline) break;
        if (n <= 1 || n < from || n >= end || checked.contains(n)) continue;
        // A cached sample still occupies its slot. Repeating this request
        // must not gradually download an entire long thread.
        slots--;
        if (!pages.containsKey(n)) await check(PageNumber(n));
      }
    }
    cancelToken?.check();
    final result = changed
        ? await repository.loadCachedThreadPosts(threadId)
        : cached;
    cancelToken?.check();
    return result;
  }

  @override
  Future<List<AgentDailyFootprintDetail>> loadDailyFootprintDetails(
    String dateKey,
  ) async {
    final rows = await repository.loadDailyReads(dateKey);
    if (rows.isEmpty) return const <AgentDailyFootprintDetail>[];
    final out = <AgentDailyFootprintDetail>[];
    final interacted = await repository.interactedThreads(
      rows.map((e) => e.threadId),
    );
    final metadata = await repository.footprintMetadata(
      rows.map((r) => r.threadId),
    );
    for (final row in rows) {
      final meta = metadata[row.threadId];
      out.add(
        AgentDailyFootprintDetail(
          threadId: row.threadId,
          boardId: meta?.boardId ?? '',
          title: meta?.title ?? '主题 #${row.threadId}',
          firstOpenedAtMs: row.firstOpenedAtMs,
          lastOpenedAtMs: row.lastOpenedAtMs,
          lastReplyCountSeen: row.lastReplyCountSeen,
          lastReadPostId: row.lastReadPostId,
          origin: ReadOrigin.fromWire(row.origin),
          fullSeconds: row.fullSeconds,
          interacted: interacted.contains(row.threadId),
          currentReplyCount: meta?.replyCount,
          activeSeconds: row.activeSeconds,
        ),
      );
    }
    out.sort((a, b) => a.firstOpenedAtMs.compareTo(b.firstOpenedAtMs));
    return out;
  }
}
