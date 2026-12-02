import 'package:ai_core/ai_core.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';

import 'forum_intelligence_source.dart';

/// App-layer adapter implementing [AgentForumContext] over [ForumRepository]
/// and [ForumIntelligenceSource], keeping `ai_core` purely Dart and decoupled
/// from Drift/Flutter.
class ForumAgentContext implements AgentForumContext {
  ForumAgentContext({
    required this.repository,
    required this.intelligenceSource,
    this.currentThreadId,
    this.currentThreadPosts = const <Post>[],
    this.currentPostIdsBySequence = const <int, String>{},
  });

  final ForumRepository repository;
  final ForumIntelligenceSource intelligenceSource;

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
    final allowedBoards = catalog.intelligenceBoardIds;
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
    if (items.isEmpty && targetBoards.isNotEmpty) {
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
}
