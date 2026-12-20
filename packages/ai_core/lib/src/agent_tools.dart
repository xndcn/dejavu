import 'dart:async';

import 'package:forum_core/forum_core.dart';

import 'citations.dart';
import 'intelligence_source.dart';
import 'daily_catchup.dart';
import 'llm_provider.dart';

/// Pure-Dart data provider contract backing Dejavu's VFS + Read-Only SQL +
/// Explicit Forum Sync (`DejavuVfsToolset`) agent runtime.
/// Implemented in the app layer over `ForumRepository` / `IntelligenceSource`
/// (`ForumAgentContext`), and easily mocked in unit tests.
final class AgentBoardDeltaResult {
  const AgentBoardDeltaResult({
    this.newThreads = const <ThreadSummary>[],
    this.surgingThreads =
        const <
          ({ThreadSummary thread, double repliesPerHour, bool measured})
        >[],
    this.updatedReadThreads =
        const <
          ({ThreadSummary thread, int deltaReplies, String? lastReadPostId})
        >[],
    this.offlineDegraded = false,
    int? totalScanned,
    int? totalNew,
    int? totalSurging,
    int? totalUpdatedRead,
    this.maxObservedTid,
    this.alreadyReportedThreadIds = const <String>{},
  }) : _totalScanned = totalScanned,
       _totalNew = totalNew,
       _totalSurging = totalSurging,
       _totalUpdatedRead = totalUpdatedRead;

  final List<ThreadSummary> newThreads;
  final List<({ThreadSummary thread, double repliesPerHour, bool measured})>
  surgingThreads;
  final List<({ThreadSummary thread, int deltaReplies, String? lastReadPostId})>
  updatedReadThreads;
  final bool offlineDegraded;
  final int? _totalScanned;
  final int? _totalNew;
  final int? _totalSurging;
  final int? _totalUpdatedRead;
  final int? maxObservedTid;
  final Set<String> alreadyReportedThreadIds;

  int get totalNew => _totalNew ?? newThreads.length;
  int get totalSurging => _totalSurging ?? surgingThreads.length;
  int get totalUpdatedRead => _totalUpdatedRead ?? updatedReadThreads.length;
  int get totalScanned =>
      _totalScanned ??
      <String>{
        for (final t in newThreads) t.id,
        for (final s in surgingThreads) s.thread.id,
        for (final u in updatedReadThreads) u.thread.id,
      }.length;
}

/// Formats a single thread into the high-density compact index line (~20-25 tok/thread):
/// `[T1] fid=2 tid=3477894 12-04 42回/1280阅 6.5/h [新] 标题... (价¥3200)`
String formatCompactDeltaLine({
  required String tag,
  required ThreadSummary thread,
  required String bucketLabel,
  double? repliesPerHour,
  int? deltaReplies,
  bool alreadyReported = false,
}) {
  final d = thread.createdDate.toLocal();
  final md =
      '${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  final rate = repliesPerHour != null
      ? ' ${repliesPerHour.toStringAsFixed(1)}/h'
      : '';
  final deltaTag = deltaReplies != null && deltaReplies > 0
      ? ' +$deltaReplies新回'
      : '';
  final price = thread.tradeSignal?.priceText;
  final sold = thread.tradeSignal?.kind == TradeKind.sold ? ' [已出]' : '';
  final pricePart = price != null && price.isNotEmpty ? ' (价$price)' : '';
  final reportedTag = alreadyReported ? ' [已报]' : '';
  final cleanTitle = thread.title.replaceAll(RegExp(r'\s+'), ' ').trim();
  return '[$tag] fid=${thread.boardId} tid=${thread.id} $md '
      '${thread.replyCount}回/${thread.viewCount}阅$rate$deltaTag '
      '[$bucketLabel]$reportedTag$sold $cleanTitle$pricePart';
}

final class AgentRemoteSearchResult {
  const AgentRemoteSearchResult({
    this.postHits = const <ForumSearchPostHit>[],
    this.items = const <ThreadSummary>[],
    this.totalCount = 0,
    this.nextPagePath,
    this.remoteUsed = false,
    this.cooldownSeconds,
    this.note,
  });

  final List<ForumSearchPostHit> postHits;
  final List<ThreadSummary> items;
  final int totalCount;
  final String? nextPagePath;
  final bool remoteUsed;
  final int? cooldownSeconds;
  final String? note;
}

final class AgentMemoryEntry {
  const AgentMemoryEntry({
    required this.sourceType,
    required this.title,
    required this.dateKey,
    required this.snippet,
    this.threadId,
    this.artifactId,
  });

  final String sourceType;
  final String title;
  final String dateKey;
  final String snippet;
  final String? threadId;
  final String? artifactId;
}

/// Pure-Dart representation of a cached member post exposed to agent tools
/// without coupling `ai_core` to `forum_store`.
final class AgentMemberCachedPost {
  const AgentMemberCachedPost({
    required this.postId,
    required this.threadId,
    required this.boardId,
    required this.boardName,
    required this.threadTitle,
    required this.floor,
    required this.role,
    required this.postedAt,
    this.editedAt,
    this.clientTag,
    required this.plainText,
    this.quotedAuthor,
    this.quotedExcerpt,
    required this.imageCount,
    required this.charCount,
  });

  final String postId;
  final String threadId;
  final String boardId;
  final String boardName;
  final String threadTitle;
  final int? floor;

  /// One of `'starterOp'`, `'opReply'`, `'otherReply'`.
  final String role;
  final DateTime postedAt;
  final DateTime? editedAt;
  final String? clientTag;
  final String plainText;
  final String? quotedAuthor;
  final String? quotedExcerpt;
  final int imageCount;
  final int charCount;
}

/// Per-board breakdown inside [AgentMemberActivityStats].
final class AgentMemberBoardStat {
  const AgentMemberBoardStat({
    required this.boardId,
    required this.boardName,
    required this.totalPosts,
    required this.starterOpCount,
    required this.replyCount,
  });

  final String boardId;
  final String boardName;
  final int totalPosts;
  final int starterOpCount;
  final int replyCount;
}

/// Top participated thread entry inside [AgentMemberActivityStats].
final class AgentMemberThreadStat {
  const AgentMemberThreadStat({
    required this.threadId,
    required this.boardId,
    required this.boardName,
    required this.threadTitle,
    required this.postCount,
    required this.latestPostAt,
    required this.isAuthorOp,
  });

  final String threadId;
  final String boardId;
  final String boardName;
  final String threadTitle;
  final int postCount;
  final DateTime latestPostAt;
  final bool isAuthorOp;
}

/// Pure-Dart local behavioral statistics summary for a forum member.
final class AgentMemberActivityStats {
  const AgentMemberActivityStats({
    required this.userId,
    this.profile,
    this.cachedTotalPosts = 0,
    this.starterOpCount = 0,
    this.opReplyCount = 0,
    this.otherReplyCount = 0,
    this.distinctThreadCount = 0,
    this.coverageRatio,
    this.earliestPostAt,
    this.latestPostAt,
    this.boardBreakdown = const <AgentMemberBoardStat>[],
    this.hourlyCounts = const <int>[],
    this.avgChars = 0,
    this.medianChars = 0,
    this.quoteReplyRatio = 0,
    this.imagePostRatio = 0,
    this.editRatio = 0,
    this.topClients = const <({String client, int count})>[],
    this.topParticipatedThreads = const <AgentMemberThreadStat>[],
    this.latestCachedPostAtMs = 0,
  });

  final String userId;
  final UserProfile? profile;
  final int cachedTotalPosts;
  final int starterOpCount;
  final int opReplyCount;
  final int otherReplyCount;
  final int distinctThreadCount;
  final double? coverageRatio;
  final DateTime? earliestPostAt;
  final DateTime? latestPostAt;
  final List<AgentMemberBoardStat> boardBreakdown;
  final List<int> hourlyCounts;
  final double avgChars;
  final int medianChars;
  final double quoteReplyRatio;
  final double imagePostRatio;
  final double editRatio;
  final List<({String client, int count})> topClients;
  final List<AgentMemberThreadStat> topParticipatedThreads;
  final int latestCachedPostAtMs;

  int get totalReplyCount => opReplyCount + otherReplyCount;
}

/// Result of executing a read-only SQL query against the site-scoped semantic
/// views (`v_threads`, `v_posts`, `v_favorites`, `v_notes`, `v_highlights`,
/// `v_reading_log`, `v_summaries`, `v_artifacts`, `v_thread_snapshots`,
/// `post_cache_fts`).
final class AgentSqlResult {
  const AgentSqlResult({
    required this.columns,
    required this.rows,
    this.truncated = false,
    this.elapsedMs = 0,
    this.error,
  });

  final List<String> columns;
  final List<List<Object?>> rows;
  final bool truncated;
  final int elapsedMs;
  final String? error;

  bool get ok => error == null;

  /// Formats the result set as a tab-separated table (header + rows).
  String toTsv({int? maxRows}) {
    if (columns.isEmpty) return '';
    final buf = StringBuffer()..writeln(columns.join('\t'));
    final limit = maxRows == null ? rows.length : rows.length.clamp(0, maxRows);
    for (var i = 0; i < limit; i++) {
      buf.writeln(rows[i].map(_escapeTsvCell).join('\t'));
    }
    return buf.toString();
  }

  static String _escapeTsvCell(Object? value) {
    if (value == null) return '';
    return value
        .toString()
        .replaceAll('\r\n', ' ')
        .replaceAll('\n', ' ')
        .replaceAll('\t', ' ');
  }
}

/// Pure-Dart favorite thread projection exposed to [ForumVfs].
final class AgentFavoriteThread {
  const AgentFavoriteThread({
    required this.threadId,
    required this.boardId,
    required this.boardName,
    required this.title,
    required this.replyCount,
    this.lastPostAt,
    this.lastPoster,
    this.syncedAt,
  });

  final String threadId;
  final String boardId;
  final String boardName;
  final String title;
  final int replyCount;
  final DateTime? lastPostAt;
  final String? lastPoster;
  final DateTime? syncedAt;
}

/// Pure-Dart local post note/bookmark projection exposed to [ForumVfs].
final class AgentLocalPostNote {
  const AgentLocalPostNote({
    required this.postId,
    required this.threadId,
    required this.boardId,
    required this.boardName,
    required this.threadTitle,
    required this.authorId,
    required this.authorName,
    required this.plainText,
    required this.noteText,
    required this.explicitBookmark,
    required this.savedAt,
    this.updatedAt,
    this.floor,
    this.isOp = false,
  });

  final String postId;
  final String threadId;
  final String boardId;
  final String boardName;
  final String threadTitle;
  final String authorId;
  final String authorName;
  final String plainText;
  final String noteText;
  final bool explicitBookmark;
  final DateTime savedAt;
  final DateTime? updatedAt;
  final int? floor;
  final bool isOp;
}

/// Pure-Dart inline post highlight projection exposed to [ForumVfs].
final class AgentLocalPostHighlight {
  const AgentLocalPostHighlight({
    required this.id,
    required this.threadId,
    required this.postId,
    required this.color,
    this.origin = 'user',
    required this.exactText,
    required this.createdAt,
    this.prefix = '',
    this.suffix = '',
    this.noteText = '',
  });

  final String id;
  final String threadId;
  final String postId;
  final String color;
  final String origin;
  final String exactText;
  final DateTime createdAt;
  final String prefix;
  final String suffix;
  final String noteText;
}

/// Pure-Dart cached AI summary record exposed to [ForumVfs].
final class AgentCachedSummary {
  const AgentCachedSummary({
    required this.threadId,
    required this.title,
    required this.mode,
    required this.coveredPostCount,
    required this.summaryMd,
    required this.createdAt,
  });

  final String threadId;
  final String title;
  final String mode;
  final int coveredPostCount;
  final String summaryMd;
  final DateTime createdAt;
}

/// Pure-Dart living artifact record exposed to [ForumVfs] under `/memory/`.
final class AgentLivingArtifactView {
  const AgentLivingArtifactView({
    required this.id,
    required this.kind,
    required this.title,
    required this.brief,
    required this.boardScope,
    required this.pinned,
    required this.updatedAt,
    required this.markdownBody,
  });

  final String id;
  final String kind;
  final String title;
  final String brief;
  final String boardScope;
  final bool pinned;
  final DateTime updatedAt;
  final String markdownBody;
}

/// Detailed daily reading footprint row exposed to [ForumResearchAgent.runDayRecap].
final class AgentDailyFootprintDetail {
  const AgentDailyFootprintDetail({
    required this.threadId,
    required this.boardId,
    required this.title,
    required this.firstOpenedAtMs,
    required this.lastOpenedAtMs,
    this.lastReplyCountSeen,
    this.lastReadPostId,
    this.currentReplyCount,
    this.activeSeconds = 0,
    this.origin = ReadOrigin.feed,
    this.fullSeconds = '',
    this.interacted = false,
  });

  final String threadId;
  final String boardId;
  final String title;
  final int firstOpenedAtMs;
  final int lastOpenedAtMs;
  final int? lastReplyCountSeen;
  final String? lastReadPostId;
  final int? currentReplyCount;
  final int activeSeconds;
  final ReadOrigin origin;
  final String fullSeconds;
  final bool interacted;
  ReadIntent get intent => classifyRead(
    origin: origin,
    seconds: activeSeconds,
    fullSeconds: fullSeconds,
    interacted: interacted,
  );
}

abstract class AgentForumContext {
  String get siteId;
  BoardCatalog get catalog;

  /// Optional user-configured visible root board IDs for this session.
  /// When non-null, VFS projections (`/VFS.md`, `/boards/`) and
  /// board-scoped tools restrict their catalog view to these boards and their
  /// subforums.
  List<String>? get visibleBoardIds => null;

  /// Explicit children never grant access to a parent or a sibling.
  Set<String>? expandedBoards(List<String>? ids) {
    if (ids == null) return null;
    final selected = <String>{};
    void add(String id) {
      if (!selected.add(id)) return;
      for (final b in catalog.children(id)) {
        add(b.id);
      }
    }

    for (final b in catalog.boards) {
      if (ids.contains(b.id)) add(b.id);
    }
    return selected;
  }

  String? get currentThreadId;
  List<Post> get currentThreadPosts;
  Map<int, String> get currentPostIdsBySequence;

  /// Reads cached posts for [threadId] (optionally fetching page 1 if allowed).
  Future<({ThreadSummary? meta, List<Post> posts, bool fromCache})> peekThread(
    String threadId, {
    bool includeTail = false,
    LlmCancelToken? cancelToken,
  });

  /// Reads a specific page (1-based) of posts for [threadId].
  Future<List<Post>> readThreadPage(
    String threadId,
    int page, {
    LlmCancelToken? cancelToken,
  });

  /// Reads the last page of [threadId] (defaults to page 1 fallback for stubs).
  Future<({List<Post> posts, int page, int totalPages})> readThreadLastPage(
    String threadId, {
    LlmCancelToken? cancelToken,
  }) async {
    final posts = await readThreadPage(threadId, 1, cancelToken: cancelToken);
    return (posts: posts, page: 1, totalPages: 1);
  }

  /// Pure-local load of all cached posts for any [threadId].
  Future<List<Post>> loadCachedThreadPosts(String threadId) async {
    if (threadId == currentThreadId) return currentThreadPosts;
    final peeked = await peekThread(threadId, includeTail: true);
    return peeked.posts;
  }

  /// Empty when the backing store has no original page index.
  Future<Map<int, List<Post>>> groupCachedThreadPages(
    String threadId,
    List<Post> posts,
  ) async => const {};

  /// Reads incremental new replies after [sincePostId] (or local read_state).
  Future<({ThreadSummary? meta, List<Post> posts, String? sincePostId})>
  readThreadDelta(
    String threadId, {
    String? sincePostId,
    LlmCancelToken? cancelToken,
  }) async {
    final res = await peekThread(
      threadId,
      includeTail: true,
      cancelToken: cancelToken,
    );
    return (meta: res.meta, posts: res.posts, sincePostId: sincePostId);
  }

  /// Lists board thread metadata (no post body) within [hours].
  Future<List<ThreadSummary>> listBoardThreads({
    required String boardId,
    required ThreadListSort sort,
    required int hours,
    bool unreadOnly = false,
    LlmCancelToken? cancelToken,
  });

  /// Computes board delta since [since] (new, surging, updated read threads).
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
    final threads = await listBoardThreads(
      boardId: boardId ?? 'all',
      sort: ThreadListSort.lastPost,
      hours: 24,
      unreadOnly: unreadOnly,
      cancelToken: cancelToken,
    );
    return AgentBoardDeltaResult(
      newThreads: threads,
      totalScanned: threads.length,
      totalNew: threads.length,
      offlineDegraded: true,
    );
  }

  /// Resolves one selected full-text hit and loads its containing page.
  Future<ThreadPage?> readSearchPost(
    String postId, {
    LlmCancelToken? cancelToken,
  }) async => null;

  /// Title search may merge local threads. Full-text hits are remote only.
  Future<AgentRemoteSearchResult> searchForumRemote({
    required String query,
    String? boardId,
    ForumSearchType searchType = ForumSearchType.title,
    int days = 0,
    ThreadListSort sort = ThreadListSort.lastPost,
    String? pagePath,
    LlmCancelToken? cancelToken,
  }) async {
    if (searchType == ForumSearchType.fulltext) {
      return const AgentRemoteSearchResult(note: '当前未配置站内全文搜索。');
    }
    final local = await searchForumCache(query: query, boardId: boardId);
    return AgentRemoteSearchResult(
      items: local,
      totalCount: local.length,
      remoteUsed: false,
      note: '远端检索未配置，已返回本地缓存结果。',
    );
  }

  /// Pure-local Drift cache search over historical threads.
  Future<List<ThreadSummary>> searchForumCache({
    required String query,
    String? boardId,
    bool soldOnly = false,
    int limit = 15,
  });

  /// Pure-local cross-time memory search (AI summaries, artifacts, footprints).
  Future<List<AgentMemoryEntry>> searchLocalMemory({
    required String query,
    String scope = 'all',
    int days = 60,
    int limit = 15,
  }) async => const <AgentMemoryEntry>[];

  /// Fetches authored threads for [userId] via `UserProfileAdapter` SWR cache.
  Future<List<UserThreadItem>> getAuthorThreads(
    String userId, {
    int limit = 10,
    LlmCancelToken? cancelToken,
  }) async => const <UserThreadItem>[];

  /// Pure-local reading footprint & reply-delta alerts for [dateKey].
  Future<
    ({
      List<DailyFootprint> reads,
      int activeSeconds,
      List<({ThreadSummary thread, int delta})> alerts,
    })
  >
  readingFootprint(String dateKey, {int minReplyDelta = 5});

  /// Pure-local member activity & behavioral statistics from cached posts.
  Future<AgentMemberActivityStats> getUserActivityStats(String userId) async =>
      AgentMemberActivityStats(userId: userId);

  /// Pure-local cached posts (OP + replies) authored by [userId].
  Future<List<AgentMemberCachedPost>> getUserCachedPosts(
    String userId, {
    String role = 'all',
    String? boardId,
    String sort = 'diverse',
    int limit = 15,
    int offset = 0,
  }) async => const <AgentMemberCachedPost>[];

  /// Pure-local keyword search across all cached posts authored by [userId].
  Future<List<AgentMemberCachedPost>> searchUserCachedPosts(
    String userId, {
    required String query,
    String? boardId,
    String role = 'all',
    int limit = 15,
  }) async => const <AgentMemberCachedPost>[];

  /// Executes a read-only SQL query against the site-scoped semantic views
  /// (`v_threads`, `v_posts`, `v_favorites`, `v_notes`, `v_highlights`,
  /// `v_reading_log`, `v_summaries`, `v_artifacts`, `v_thread_snapshots`,
  /// `post_cache_fts`). Implementations enforce query-only + view whitelist.
  Future<AgentSqlResult> executeReadOnlySql(
    String sql, {
    Set<String>? allowedBoardIds,
    int maxRows = 500,
    LlmCancelToken? cancelToken,
  }) async => const AgentSqlResult(
    columns: <String>[],
    rows: <List<Object?>>[],
    error: '当前运行环境未配置只读 SQL 执行器。',
  );

  /// Pure-local cached metadata for [threadId], or null when absent.
  Future<ThreadSummary?> loadCachedThreadMeta(String threadId) async {
    final peeked = await peekThread(threadId);
    return peeked.meta;
  }

  /// Pure-local favorite threads mirrored from 4D4Y.
  Future<List<AgentFavoriteThread>> loadFavoriteThreads({
    int limit = 200,
  }) async => const <AgentFavoriteThread>[];

  /// Pure-local post notes & bookmarks (optionally scoped to [threadId]).
  Future<List<AgentLocalPostNote>> loadLocalPostNotes({
    String? threadId,
    int limit = 200,
  }) async => const <AgentLocalPostNote>[];

  /// Pure-local inline post highlights (optionally scoped to [threadId]).
  Future<List<AgentLocalPostHighlight>> loadLocalPostHighlights({
    String? threadId,
    int limit = 300,
  }) async => const <AgentLocalPostHighlight>[];

  /// Pure-local AI summaries (optionally scoped to [threadId]).
  Future<List<AgentCachedSummary>> loadCachedSummaries({
    String? threadId,
    int limit = 100,
  }) async => const <AgentCachedSummary>[];

  /// Pure-local AI living artifacts (dailies, dossiers, member profiles).
  Future<List<AgentLivingArtifactView>> loadLivingArtifacts({
    String? kind,
    String? id,
    int limit = 100,
  }) async => const <AgentLivingArtifactView>[];

  /// Pure-local recent authored replies mirrored from 4D4Y (for Dreaming memory).
  Future<List<({String threadId, String threadTitle, String excerpt})>>
  loadMyRecentReplies({int limit = 20}) async =>
      const <({String threadId, String threadTitle, String excerpt})>[];

  /// Politely syncs a single board's recent thread list for catchup Stage 0.
  /// Returns `true` on network success, `false` when degraded to local cache.
  Future<bool> syncBoardWindow(
    String boardId, {
    required DateTime since,
    LlmCancelToken? cancelToken,
  }) async {
    if (cancelToken?.isCancelled == true) throw const LlmCancelledException();
    final res = await getBoardDelta(
      boardId: boardId,
      since: since,
      cancelToken: cancelToken,
    );
    return !res.offlineDegraded;
  }

  /// Pure-local query of non-sticky threads active in `(fromMs, toMs]`.
  /// When [allowLaterActivity] is true (used for past-day recaps), includes
  /// threads whose `lastPostAtMs > fromMs` and `createdDate <= toMs` even if
  /// newer replies arrived on later days after `toMs`.
  Future<List<ThreadSummary>> loadThreadsActiveInWindow({
    required List<String> boardIds,
    required int fromMs,
    required int toMs,
    bool allowLaterActivity = false,
    int limit = 300,
  }) async {
    final hours = ((toMs - fromMs) / 3600000).ceil().clamp(24, 336);
    final seen = <String, ThreadSummary>{};
    final targets = boardIds.isEmpty ? const <String>['all'] : boardIds;
    for (final b in targets) {
      final list = await listBoardThreads(
        boardId: b,
        sort: ThreadListSort.lastPost,
        hours: hours,
      );
      for (final t in list) {
        if (t.isSticky) continue;
        final ms = t.lastPostAt.toUtc().millisecondsSinceEpoch;
        final createdMs = t.createdDate.toUtc().millisecondsSinceEpoch;
        final inWindow = allowLaterActivity
            ? (ms > fromMs && createdMs <= toMs)
            : (ms > fromMs && ms <= toMs);
        if (inWindow) {
          seen[t.id] = t;
        }
      }
    }
    final sorted = seen.values.toList()
      ..sort((a, b) => b.lastPostAt.compareTo(a.lastPostAt));
    return sorted.take(limit).toList();
  }

  /// Pure-local metadata for candidates without a read cursor. Storage-backed
  /// contexts override this with a grouped query that never loads content.
  Future<Map<String, CatchupCacheStats>> loadCatchupCacheStats(
    List<String> threadIds, {
    required CatchupWindow window,
    required LlmCancelToken cancelToken,
  }) async {
    final result = <String, CatchupCacheStats>{};
    for (final id in threadIds) {
      if (cancelToken.isCancelled) throw const LlmCancelledException();
      final stats = CatchupCacheStats.fromPosts(
        await loadCachedThreadPosts(id),
        window,
      );
      if (stats != null) result[id] = stats;
    }
    return result;
  }

  /// Pure-local historical reply-count snapshots for [threadIds] used to estimate
  /// window reply deltas without fabricating counts.
  Future<Map<String, List<ThreadReplySnapshot>>> loadThreadReplySnapshots(
    List<String> threadIds, {
    int? beforeOrAtMs,
  }) async => const <String, List<ThreadReplySnapshot>>{};

  /// Pure-local read cursors (`read_state`) for [threadIds].
  Future<Map<String, ThreadReadCursor>> loadThreadReadCursors(
    List<String> threadIds,
  ) async => const <String, ThreadReadCursor>{};

  /// [sinceFloor] is exclusive. [startPageHint] suggests another page to
  /// sample, never a coverage or read cutoff. [includeOp] requests context.
  /// With [allowNetwork] disabled, read local posts only.
  Future<List<Post>> ensureThreadPostsForRange(
    String threadId, {
    int? sinceFloor,
    int? startPageHint,
    bool includeOp = true,
    bool allowNetwork = true,
    LlmCancelToken? cancelToken,
  }) async {
    if (cancelToken?.isCancelled == true) throw const LlmCancelledException();
    final cached = await loadCachedThreadPosts(threadId);
    if (!allowNetwork) return cached;
    if (cached.isNotEmpty) return cached;
    final delta = await readThreadDelta(threadId, cancelToken: cancelToken);
    return delta.posts;
  }

  /// Pure-local ordered reading footprints for [dateKey] (sorted by `firstOpenedAtMs` ASC).
  Future<List<AgentDailyFootprintDetail>> loadDailyFootprintDetails(
    String dateKey,
  ) async {
    final fp = await readingFootprint(dateKey, minReplyDelta: 0);
    final day = dayWindowMsForDateKey(dateKey);
    final out = <AgentDailyFootprintDetail>[];
    for (var i = 0; i < fp.reads.length; i++) {
      final r = fp.reads[i];
      final meta = await loadCachedThreadMeta(r.source.threadId);
      final openedMs = day.startMs + (i + 1) * 60000;
      out.add(
        AgentDailyFootprintDetail(
          threadId: r.source.threadId,
          boardId: r.source.boardId,
          title: r.source.title,
          firstOpenedAtMs: openedMs,
          lastOpenedAtMs: openedMs,
          lastReplyCountSeen: r.repliesSeen,
          lastReadPostId: r.source.lastReadPostId,
          origin: r.source.origin,
          activeSeconds: r.source.activeSeconds,
          fullSeconds: r.source.fullSeconds,
          interacted: r.source.interacted,
          currentReplyCount: meta?.replyCount,
        ),
      );
    }
    return out;
  }
}

/// Extracted link / embed item from Content IR (`TextRun.href` / `EmbedBlock.url`).
final class ThreadExtractedLink {
  const ThreadExtractedLink({
    required this.url,
    required this.title,
    required this.floor,
    required this.kind,
  });

  final String url;
  final String title;
  final int floor;
  final String kind;
}

/// Pure-local helper extracting external URLs and video embeds from Content IR.
List<ThreadExtractedLink> extractThreadLinks(
  List<Post> posts, {
  Map<String, int>? seqByPostId,
}) {
  final seen = <String>{};
  final out = <ThreadExtractedLink>[];

  void addLink(String url, String title, int floor, String kind) {
    final trimmed = url.trim();
    if (!trimmed.startsWith('http://') && !trimmed.startsWith('https://')) {
      return;
    }
    if (seen.add(trimmed)) {
      out.add(
        ThreadExtractedLink(
          url: trimmed,
          title: title.trim().isEmpty
              ? extractWebDomain(trimmed)
              : title.trim(),
          floor: floor,
          kind: kind,
        ),
      );
    }
  }

  void visitBlocks(List<Block> blocks, int floor) {
    for (final b in blocks) {
      switch (b) {
        case TextBlock(:final inlines):
          for (final inline in inlines) {
            if (inline is TextRun &&
                inline.href != null &&
                inline.href!.isNotEmpty) {
              addLink(inline.href!, inline.text, floor, 'link');
            }
          }
        case EmbedBlock(:final url, :final title, :final platform, :final kind):
          final embedLabel = platform?.name ?? kind.name;
          addLink(url, title ?? embedLabel, floor, 'embed:$embedLabel');
        case QuoteBlock(:final blocks):
          visitBlocks(blocks, floor);
        default:
          break;
      }
    }
  }

  for (var i = 0; i < posts.length; i++) {
    final p = posts[i];
    final seq = seqByPostId?[p.id] ?? p.floor ?? (i + 1);
    visitBlocks(p.content.blocks, seq);
  }
  return out;
}
