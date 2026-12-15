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
  @override
  Future<({ThreadSummary? meta, List<Post> posts, bool fromCache})> peekThread(
    String threadId, {
    bool includeTail = false,
    LlmCancelToken? cancelToken,
  }) async {
    cancelToken?.check();
    final meta = await repository.cachedThread(threadId);
    if (includeTail && prePostCheck) {
      // Sparse cached pages may be neither the opening nor the latest page.
      final cachedFirst = await repository.cachedFirstPage(threadId);
      cancelToken?.check();
      final first =
          cachedFirst ??
          await repository.refreshThreadPage(
            threadId,
            const PageNumber(1),
            priority: RequestPriority.prefetch,
            cancellation: cancelToken,
          );
      cancelToken?.check();
      final live = first.posts.where((post) => !post.isDeleted).toList();
      final more =
          first.totalPages > 1 ||
          (meta != null && meta.replyCount + 1 > first.posts.length);
      if (more) {
        final last = await repository.refreshThreadPage(
          threadId,
          const LastPage(),
          priority: RequestPriority.prefetch,
          cancellation: cancelToken,
        );
        cancelToken?.check();
        if (last.page != first.page) {
          live.addAll(last.posts.where((post) => !post.isDeleted));
        }
      }
      return (
        meta: meta ?? await repository.cachedThread(threadId),
        posts: live,
        fromCache: cachedFirst != null && !more,
      );
    }
    final cachedPosts = await repository.loadCachedThreadPosts(threadId);
    if (cachedPosts.isNotEmpty) {
      if (!includeTail || cachedPosts.length <= 4) {
        return (meta: meta, posts: cachedPosts, fromCache: true);
      }
      final combined = <Post>[
        cachedPosts.first,
        ...cachedPosts.skip(cachedPosts.length - 3),
      ];
      return (meta: meta, posts: combined, fromCache: true);
    }

    // Fallback to polite page 1 fetch under the shared cancel token.
    cancelToken?.check();
    final page = await repository.refreshThreadPage(
      threadId,
      const PageNumber(1),
      priority: RequestPriority.prefetch,
      cancellation: cancelToken,
    );
    final resolvedMeta = meta ?? await repository.cachedThread(threadId);
    final live = page.posts.where((p) => !p.isDeleted).toList();
    return (meta: resolvedMeta, posts: live, fromCache: false);
  }

  @override
  Future<List<Post>> readThreadPage(
    String threadId,
    int page, {
    LlmCancelToken? cancelToken,
  }) async {
    cancelToken?.check();
    final clampedPage = page < 1 ? 1 : page;
    ThreadPage? result;
    await for (final tp in repository.watchThreadPage(
      threadId,
      PageNumber(clampedPage),
      cancellation: cancelToken,
    )) {
      result = tp;
      // Prefer cached page immediately if available without waiting on network.
      if (tp.posts.isNotEmpty) break;
    }
    if (result == null) {
      final fetched = await repository.refreshThreadPage(
        threadId,
        PageNumber(clampedPage),
        cancellation: cancelToken,
      );
      result = fetched;
    }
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
    cancelToken?.check();
    ThreadPage? result;
    await for (final tp in repository.watchThreadPage(
      threadId,
      const LastPage(),
      cancellation: cancelToken,
    )) {
      result = tp;
      if (tp.posts.isNotEmpty) break;
    }
    result ??= await repository.refreshThreadPage(
      threadId,
      const LastPage(),
      cancellation: cancelToken,
    );
    return (
      posts: result.posts.where((p) => !p.isDeleted).toList(),
      page: result.page,
      totalPages: result.totalPages,
    );
  }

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
    final effectiveSince = sincePostId ?? progress?.lastReadPostId;
    final meta = await repository.cachedThread(threadId);

    try {
      final landing = await repository.resolveReplyLanding(
        threadId,
        entry: progress,
        cancellation: cancelToken,
      );
      final cached = await repository.loadCachedThreadPosts(threadId);
      final all = cached.length >= landing.page.posts.length
          ? cached
          : landing.page.posts.where((p) => !p.isDeleted).toList();
      if (effectiveSince != null && effectiveSince.isNotEmpty) {
        final idx = all.indexWhere((p) => p.id == effectiveSince);
        if (idx >= 0 && idx + 1 < all.length) {
          return (
            meta: meta,
            posts: all.sublist(idx + 1),
            sincePostId: effectiveSince,
          );
        }
      }
      final newOnes = progress != null
          ? all.where(progress.isNewReply).toList()
          : all;
      return (
        meta: meta,
        posts: newOnes.isNotEmpty ? newOnes : landing.page.posts,
        sincePostId: effectiveSince,
      );
    } catch (e) {
      if (e is LlmCancelledException) rethrow;
      final cached = await repository.loadCachedThreadPosts(threadId);
      return (meta: meta, posts: cached, sincePostId: effectiveSince);
    }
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
  Future<AgentRemoteSearchResult> searchForumRemote({
    required String query,
    String? boardId,
    int days = 90,
    ThreadListSort sort = ThreadListSort.lastPost,
    String? pagePath,
    LlmCancelToken? cancelToken,
  }) async {
    cancelToken?.check();
    final trimmed = boardId?.trim();
    final resolvedBoard = trimmed == null || trimmed.isEmpty
        ? null
        : (catalog.resolveBoardId(trimmed) ?? trimmed);
    try {
      final res = await repository.searchRemoteThreads(
        ForumSearchQuery(
          keyword: query,
          boardId: resolvedBoard,
          days: days,
          sort: sort,
          pagePath: pagePath,
        ),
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
      final local = await repository.searchCachedThreads(
        query: query,
        boardId: resolvedBoard,
        limit: 15,
      );
      final secs = e.retryAfter?.inSeconds ?? 30;
      return AgentRemoteSearchResult(
        items: local,
        totalCount: local.length,
        remoteUsed: false,
        cooldownSeconds: secs,
        note: '触发论坛搜索冷却（需等待 $secs 秒），已自动回退并返回本地缓存匹配结果。',
      );
    } on ForumException catch (e) {
      cancelToken?.check();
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
  Future<Map<String, List<ThreadReplySnapshot>>> loadThreadReplySnapshots(
    List<String> threadIds, {
    int? beforeOrAtMs,
  }) async {
    if (threadIds.isEmpty) return const <String, List<ThreadReplySnapshot>>{};
    final sinceMs = beforeOrAtMs != null
        ? beforeOrAtMs - const Duration(days: 7).inMilliseconds
        : null;
    final raw = await repository.loadStatSnapshots(
      threadIds,
      lookback: const Duration(days: 7),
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
    return <String, ThreadReadCursor>{
      for (final e in rows.entries)
        e.key: ThreadReadCursor(
          lastOpenedAtMs: e.value.lastOpenedAtMs,
          lastReadPostId: e.value.lastReadPostId,
          lastReadSortKey: e.value.lastReadSortKey,
          lastReadReplyCount: e.value.lastReadReplyCount,
          activeSeconds: e.value.activeSeconds,
        ),
    };
  }

  @override
  Future<List<Post>> ensureThreadPostsForRange(
    String threadId, {
    int? sinceFloor,
    bool allowNetwork = true,
    LlmCancelToken? cancelToken,
  }) async {
    cancelToken?.check();
    var cached = await repository.loadCachedThreadPosts(threadId);
    if (!allowNetwork) {
      return cached.where((p) => !p.isDeleted).toList();
    }
    final meta = await repository.cachedThread(threadId);
    final expectedFloors = meta != null ? meta.replyCount + 1 : 0;
    final resolved = resolvePostFloors(cached);
    final hasOp = resolved.isNotEmpty && resolved.first.floor == 1;
    final maxFloor = resolved.isNotEmpty ? resolved.last.floor : 0;
    int? totalPages;
    var pageSize = 50;

    if (!hasOp) {
      try {
        final first = await repository.refreshThreadPage(
          threadId,
          const PageNumber(1),
          priority: RequestPriority.prefetch,
          cancellation: cancelToken,
        );
        totalPages = first.totalPages;
        if (first.posts.length >= 10) pageSize = first.posts.length;
      } catch (e) {
        if (e is LlmCancelledException || cancelToken?.isCancelled == true) {
          throw const LlmCancelledException();
        }
      }
    }
    if (expectedFloors > 0 && maxFloor < expectedFloors) {
      try {
        final last = await repository.refreshThreadPage(
          threadId,
          const LastPage(),
          priority: RequestPriority.prefetch,
          cancellation: cancelToken,
        );
        totalPages = last.totalPages;
      } catch (e) {
        if (e is LlmCancelledException || cancelToken?.isCancelled == true) {
          throw const LlmCancelledException();
        }
      }
    }

    // Polite intermediate page fill when a thread grew across >1 page within the window.
    if (totalPages != null && totalPages > 2) {
      final startFloor = sinceFloor ?? 1;
      final startPage = ((startFloor - 1) ~/ pageSize) + 1;
      final cachedPages = await repository.loadCachedThreadPages(threadId);
      var fetchedExtra = 0;
      for (var p = totalPages - 1; p >= startPage && p >= 2; p--) {
        if (fetchedExtra >= 3) break;
        if (cachedPages.containsKey(p)) continue;
        cancelToken?.check();
        try {
          await repository.refreshThreadPage(
            threadId,
            PageNumber(p),
            priority: RequestPriority.prefetch,
            cancellation: cancelToken,
          );
          fetchedExtra++;
        } catch (e) {
          if (e is LlmCancelledException || cancelToken?.isCancelled == true) {
            throw const LlmCancelledException();
          }
          break;
        }
      }
    }

    cached = await repository.loadCachedThreadPosts(threadId);
    return cached.where((p) => !p.isDeleted).toList();
  }

  @override
  Future<List<AgentDailyFootprintDetail>> loadDailyFootprintDetails(
    String dateKey,
  ) async {
    final rows = await repository.loadDailyReads(dateKey);
    if (rows.isEmpty) return const <AgentDailyFootprintDetail>[];
    final out = <AgentDailyFootprintDetail>[];
    for (final row in rows) {
      final meta = await repository.cachedThread(row.threadId);
      out.add(
        AgentDailyFootprintDetail(
          threadId: row.threadId,
          boardId: meta?.boardId ?? '',
          title: meta?.title ?? '主题 #${row.threadId}',
          firstOpenedAtMs: row.firstOpenedAtMs,
          lastOpenedAtMs: row.lastOpenedAtMs,
          lastReplyCountSeen: row.lastReplyCountSeen,
          lastReadPostId: row.lastReadPostId,
          currentReplyCount: meta?.replyCount,
          activeSeconds: row.activeSeconds,
        ),
      );
    }
    out.sort((a, b) => a.firstOpenedAtMs.compareTo(b.firstOpenedAtMs));
    return out;
  }
}
