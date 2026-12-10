import 'dart:async';

import 'package:forum_core/forum_core.dart';
import 'package:genkit/lite.dart' as gk;
import 'package:schemantic/schemantic.dart';

import 'citations.dart';
import 'intelligence_source.dart';
import 'llm_provider.dart';
import 'post_compressor.dart';
import 'post_excerpt_builder.dart';
import 'prompt_registry.dart';
import 'web_search_policy.dart';
import 'web_tools.dart';

/// Pure-Dart data provider interface backing all 11 orthogonal agent tool groups.
/// Implemented in the app layer over `ForumRepository` / `IntelligenceSource`,
/// and easily mocked in unit tests.
///
/// New v5 methods (`getBoardDelta`, `searchForumRemote`, `readThreadDelta`,
/// `loadCachedThreadPosts`, `readThreadLastPage`, `searchLocalMemory`,
/// `getAuthorThreads`) have sensible defaults or are implemented by
/// `ForumAgentContext`.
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
    this.items = const <ThreadSummary>[],
    this.totalCount = 0,
    this.nextPagePath,
    this.remoteUsed = false,
    this.cooldownSeconds,
    this.note,
  });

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

abstract class AgentForumContext {
  String get siteId;
  BoardCatalog get catalog;

  /// Optional current thread context (set during Thread QA / Thread Summary).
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

  /// Reads the last page of [threadId] (defaults to page 1 fallback for legacy stubs).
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

  /// Searches remote forum `search.php` merged with local cache.
  Future<AgentRemoteSearchResult> searchForumRemote({
    required String query,
    String? boardId,
    int days = 90,
    ThreadListSort sort = ThreadListSort.lastPost,
    String? pagePath,
    LlmCancelToken? cancelToken,
  }) async {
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

/// Builds the 9 pure-Dart Genkit tools with concurrency guards, per-session
/// call caps, shared [LlmCancelToken], and [AiCitationCollector] registration.
class DejavuAgentToolset {
  DejavuAgentToolset({
    required this.forum,
    required this.citations,
    required this.cancelToken,
    this.webSearchConfig = const AiWebSearchConfig(),
    ClientWebSearchEngine? webSearchEngine,
    ExternalUrlFetcher? urlFetcher,
    this.onFloorSequencesUpdated,
    Map<String, String> threadAliases = const <String, String>{},
    this.prompts = const PromptRegistry(),
    Map<AiPromptKey, PromptOverride> promptOverrides =
        const <AiPromptKey, PromptOverride>{},
  }) : _webSearchEngine = webSearchEngine ?? ClientWebSearchEngine(),
       _urlFetcher = urlFetcher ?? ExternalUrlFetcher(),
       _promptOverrides = promptOverrides,
       _threadAliases = <String, String>{
         for (final e in threadAliases.entries)
           _normalizeThreadAlias(e.key): e.value.trim(),
       };

  final AgentForumContext forum;
  final AiCitationCollector citations;
  final LlmCancelToken cancelToken;
  final AiWebSearchConfig webSearchConfig;
  final PromptRegistry prompts;
  final Map<AiPromptKey, PromptOverride> _promptOverrides;
  final ClientWebSearchEngine _webSearchEngine;
  final ExternalUrlFetcher _urlFetcher;
  final void Function(Map<int, String> postIdsBySequence)?
  onFloorSequencesUpdated;
  final Map<String, String> _threadAliases;

  static String _normalizeThreadAlias(String raw) => raw
      .trim()
      .replaceAll(RegExp(r'^\[|\]$'), '')
      .replaceFirst(RegExp(r'^#'), '')
      .trim()
      .toUpperCase();

  /// Resolves a `thread_id` argument that may be a real ID (`"3473854"`) or a
  /// prompt material alias (`"T4"` / `"[T4]"`). Returns an actionable error
  /// when a `[T#]` alias is unknown instead of firing a 404 network request.
  ({String? threadId, String? error}) _resolveThreadId(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      return (threadId: null, error: '缺少 thread_id，请提供帖子 ID 或材料编号（如 T4）。');
    }
    final normalizedAlias = _normalizeThreadAlias(trimmed);
    final mapped = _threadAliases[normalizedAlias];
    if (mapped != null && mapped.isNotEmpty) {
      return (threadId: mapped, error: null);
    }
    final isBracketedCitation = RegExp(
      r'^\[T\d+\]$',
      caseSensitive: false,
    ).hasMatch(trimmed);
    final isUpperAlias = RegExp(r'^T\d+$').hasMatch(trimmed);
    if (isBracketedCitation || (_threadAliases.isNotEmpty && isUpperAlias)) {
      final hint = _threadAliases.isEmpty
          ? '当前上下文未提供 [$normalizedAlias] 映射，请先调用 list_board_threads 或 search_forum_cache 获取真实 thread_id。'
          : '未找到材料编号 [$normalizedAlias]，请使用材料中标注的真实 thread_id（如 thread_id=...）或有效材料编号。';
      return (threadId: null, error: hint);
    }
    final strippedTid = trimmed.replaceFirst(
      RegExp(r'^(tid=|thread_id=|#)', caseSensitive: false),
      '',
    );
    return (threadId: strippedTid.trim(), error: null);
  }

  /// Resolves a board argument that may be a canonical ID (`"2"`), a human
  /// board name (`"Discovery"` / `"Buy & Sell"`), or `"all"`.
  ({String? boardId, String? error}) _resolveBoardId(
    String raw, {
    required bool allowEmpty,
    bool allowAll = false,
  }) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      return allowEmpty
          ? (boardId: null, error: null)
          : (
              boardId: forum.catalog.intelligenceBoardIds.firstOrNull ?? '',
              error: null,
            );
    }
    if (allowAll &&
        const <String>{'all', '全部', '*'}.contains(trimmed.toLowerCase())) {
      return (boardId: 'all', error: null);
    }
    final resolved = forum.catalog.resolveBoardId(trimmed);
    if (resolved != null) {
      return (boardId: resolved, error: null);
    }
    // Keep numeric / unknown IDs working when the catalog hasn't discovered a
    // subforum yet (e.g. fid=7 / fid=59), but reject obvious mistyped names.
    if (RegExp(r'^\d+$').hasMatch(trimmed)) {
      return (boardId: trimmed, error: null);
    }
    return (
      boardId: null,
      error:
          '未知版块「$trimmed」。可用版块：${_boardCatalogSummary()}（请传入数字 board_id 或上述版块名${allowAll ? '，或 "all"' : '，也可省略以搜索全部版块'}）。',
    );
  }

  String _boardCatalogSummary() {
    final boards = forum.catalog.boards.toList();
    if (boards.isEmpty) return '当前无已注册版块';
    return boards.map((b) => '${b.id}=${b.name}').join('、');
  }

  List<String> _boardIdExamples() => [
    for (final b in forum.catalog.boards) '${b.id} (${b.name})',
  ];

  int _activePeeks = 0;
  int _webSearchCalls = 0;
  int _remoteSearchCalls = 0;
  static const int _maxConcurrentPeeks = 2;
  static const int _maxWebSearchCallsPerSession = 3;
  static const int _maxRemoteSearchCallsPerSession = 3;

  final Map<int, String> _seqToPostId = <int, String>{};
  final Map<String, int> _postIdToSeq = <String, int>{};

  void _syncSequenceMap() {
    if (_seqToPostId.isEmpty && forum.currentPostIdsBySequence.isNotEmpty) {
      _seqToPostId.addAll(forum.currentPostIdsBySequence);
      for (final e in _seqToPostId.entries) {
        _postIdToSeq[e.value] = e.key;
      }
    }
  }

  /// Tools assembled for Single-Thread Q&A (`ThreadQaService`).
  /// Also benefits from cross-thread `read_thread_floors`, `search_thread_floors`,
  /// `get_author_threads`, and `search_local_memory`.
  List<gk.Tool<dynamic, dynamic>> forThreadQa({required bool webEnabled}) => [
    readThreadFloorsTool(),
    searchThreadFloorsTool(),
    getThreadLinksTool(),
    searchForumCacheTool(),
    searchLocalMemoryTool(),
    getAuthorThreadsTool(),
    getUserActivityStatsTool(),
    getUserCachedPostsTool(),
    searchUserCachedPostsTool(),
    peekThreadTool(),
    if (webEnabled) fetchUrlTool(),
    if (webEnabled) webSearchTool(),
  ];

  /// Tools assembled for Single-Thread Summary (`ThreadSummaryService`) when
  /// long-thread / external link / trade cross-check assistance is enabled.
  List<gk.Tool<dynamic, dynamic>> forThreadSummary({
    required bool webEnabled,
    required bool includeForumCache,
  }) => [
    getThreadLinksTool(),
    if (includeForumCache) searchForumCacheTool(),
    if (includeForumCache) searchLocalMemoryTool(),
    if (webEnabled) fetchUrlTool(),
    if (webEnabled) webSearchTool(),
  ];

  /// Full orthogonal toolset assembled for unified `ForumResearchAgent`
  /// (Daily Chronicle, Historical Recap, Living Dossiers, Global Forum Q&A).
  List<gk.Tool<dynamic, dynamic>> forIntelligence({required bool webEnabled}) =>
      [
        getBoardDeltaTool(),
        searchForumRemoteTool(),
        readThreadDeltaTool(),
        readThreadFloorsTool(),
        searchThreadFloorsTool(),
        searchLocalMemoryTool(),
        getAuthorThreadsTool(),
        getUserActivityStatsTool(),
        getUserCachedPostsTool(),
        searchUserCachedPostsTool(),
        getReadingFootprintTool(),
        searchForumCacheTool(),
        listBoardThreadsTool(),
        peekThreadTool(),
        getThreadLinksTool(),
        if (webEnabled) webSearchTool(),
        if (webEnabled) fetchUrlTool(),
      ];

  /// Focused toolset assembled for Member Dossier AI Profile & Q&A.
  List<gk.Tool<dynamic, dynamic>> forMemberProfile({
    required bool webEnabled,
  }) => [
    getUserActivityStatsTool(),
    getUserCachedPostsTool(),
    searchUserCachedPostsTool(),
    getAuthorThreadsTool(),
    peekThreadTool(),
    readThreadFloorsTool(),
    searchLocalMemoryTool(),
    if (webEnabled) webSearchTool(),
    if (webEnabled) fetchUrlTool(),
  ];

  /// All registered orthogonal tools (useful for testing & inspection).
  List<gk.Tool<dynamic, dynamic>> allTools() => [
    getBoardDeltaTool(),
    searchForumRemoteTool(),
    readThreadDeltaTool(),
    readThreadFloorsTool(),
    searchThreadFloorsTool(),
    searchLocalMemoryTool(),
    getAuthorThreadsTool(),
    getUserActivityStatsTool(),
    getUserCachedPostsTool(),
    searchUserCachedPostsTool(),
    getReadingFootprintTool(),
    searchForumCacheTool(),
    listBoardThreadsTool(),
    peekThreadTool(),
    getThreadLinksTool(),
    webSearchTool(),
    fetchUrlTool(),
  ];

  static SchemanticType<Map<String, dynamic>> _schemaFromMap(
    Map<String, Object?> jsonSchema,
  ) {
    return SchemanticType.from<Map<String, dynamic>>(
      jsonSchema: jsonSchema,
      parse: (json) => json is Map
          ? json.cast<String, dynamic>()
          : const <String, dynamic>{},
    );
  }

  ({String description, SchemanticType<Map<String, dynamic>> schema}) _toolSpec(
    AiPromptKey key,
    String fallbackDescription,
    Map<String, Object?> fallbackProperties, {
    List<String> required = const <String>[],
  }) {
    final def = prompts.forKey(key);
    final boardListText = _boardIdExamples().join('、');
    if (def != null && def.isToolSchema) {
      final assembled = prompts.assembleToolSpec(
        def,
        _promptOverrides[key],
        variables: <String, String>{'board_list': boardListText},
      );
      return (
        description: assembled.description.isNotEmpty
            ? assembled.description
            : fallbackDescription,
        schema: _schemaFromMap(assembled.schema),
      );
    }
    return (
      description: fallbackDescription,
      schema: _schemaFromMap(<String, Object?>{
        'type': 'object',
        'properties': fallbackProperties,
        if (required.isNotEmpty) 'required': required,
      }),
    );
  }

  // 1. peek_thread(thread_id, include_tail?)
  gk.Tool<Map<String, dynamic>, Map<String, dynamic>> peekThreadTool() {
    final spec = _toolSpec(
      AiPromptKey.toolPeekThread,
      '预窥帖子首楼（可选附带最新 3 楼），优先读本地缓存，截断 ≤ 600 字，产出 [T#] 引用证据。'
      '仅在材料缺少正文摘录或需核实最新楼层进展时调用；请直接传入材料中的 thread_id（如 3473854）或材料编号（如 T4）。',
      <String, Object?>{
        'thread_id': <String, Object?>{
          'type': 'string',
          'description':
              '目标帖子真实 thread_id（优先使用材料中标注的 thread_id=...，也兼容材料编号如 T4）',
        },
        'include_tail': <String, Object?>{
          'type': 'boolean',
          'description': '是否附带最新 3 楼进展（需要看楼内讨论进展时设为 true）',
        },
      },
      required: const <String>['thread_id'],
    );
    return gk.Tool<Map<String, dynamic>, Map<String, dynamic>>(
      name: 'peek_thread',
      description: spec.description,
      inputSchema: spec.schema,
      fn: (input, ctx) async {
        cancelToken.throwIfCancelled();
        final rawThreadId = input['thread_id']?.toString() ?? '';
        final resolved = _resolveThreadId(rawThreadId);
        if (resolved.error != null || resolved.threadId == null) {
          return gk.ToolResult.response(<String, dynamic>{
            'ok': false,
            'error': resolved.error ?? '缺少 thread_id',
            'summary': resolved.error ?? '缺少 thread_id',
          });
        }
        final threadId = resolved.threadId!;
        final includeTail = input['include_tail'] == true;
        while (_activePeeks >= _maxConcurrentPeeks) {
          cancelToken.throwIfCancelled();
          await Future<void>.delayed(const Duration(milliseconds: 30));
        }
        _activePeeks++;
        try {
          final ({ThreadSummary? meta, List<Post> posts, bool fromCache}) res;
          try {
            res = await forum.peekThread(
              threadId,
              includeTail: includeTail,
              cancelToken: cancelToken,
            );
          } catch (e) {
            if (e is LlmCancelledException) rethrow;
            return gk.ToolResult.response(<String, dynamic>{
              'ok': false,
              'thread_id': threadId,
              'error':
                  '无法读取帖子 #$threadId（$e）。请确认 thread_id 来自材料或 list_board_threads 返回结果，不要猜测 ID。',
              'summary': '无法读取帖子 #$threadId',
            });
          }
          final title = res.meta?.title ?? '帖子 #$threadId';
          final posts = res.posts;
          if (posts.isEmpty) {
            return gk.ToolResult.response(<String, dynamic>{
              'ok': false,
              'thread_id': threadId,
              'title': title,
              'from_cache': res.fromCache,
              'excerpt': '',
              'error': '帖子 #$threadId 暂无可用正文（未命中缓存或远端无有效楼层），请勿臆测楼内进展。',
              'summary': '未取到帖子 #$threadId 正文',
            });
          }
          final opText = _clipRunes(
            PostExcerptBuilder.build([posts.first]),
            420,
          );
          final tailPosts = includeTail && posts.length > 1
              ? posts.skip(posts.length > 4 ? posts.length - 3 : 1).toList()
              : const <Post>[];
          final tailText = [
            for (final p in tailPosts)
              '#${p.floor ?? '?'} ${p.authorName}: ${_clipRunes(p.content.plainText(), 90)}',
          ].join(' | ');
          final combined = _clipRunes(
            [opText, if (tailText.isNotEmpty) '最新进展：$tailText'].join(' '),
            600,
          );
          final boardLabel = res.meta != null
              ? forum.catalog.label(res.meta!.boardId)
              : '';
          final citation = citations.registerThread(
            threadId: threadId,
            title: title,
            excerpt: _clipRunes(combined, 180),
            meta: [
              if (boardLabel.isNotEmpty) boardLabel,
              if (res.meta != null) '${res.meta!.replyCount} 回复',
              if (res.fromCache) '本地缓存',
            ].join(' · '),
          );
          return gk.ToolResult.response(<String, dynamic>{
            'ok': true,
            'citation_key': '[${citation.key}]',
            'thread_id': threadId,
            'title': title,
            'board': boardLabel,
            'from_cache': res.fromCache,
            'excerpt': combined,
            'summary':
                '${res.fromCache ? "命中本地缓存" : "已拉取首楼"}，已登记 [${citation.key}]',
            'artifacts': <String>[title],
          });
        } finally {
          _activePeeks--;
        }
      },
    );
  }

  // 2. read_thread_floors(thread_id?, page?, mode?, author_only?)
  gk.Tool<Map<String, dynamic>, Map<String, dynamic>> readThreadFloorsTool() {
    final spec = _toolSpec(
      AiPromptKey.toolReadThreadFloors,
      '支持任意 thread_id 读取压缩楼层（mode 支持 page / op_only / last / highlights，单次上限 30 楼），复用稳定楼层编号，产出 [#n] 证据。',
      <String, Object?>{
        'thread_id': <String, Object?>{'type': 'string'},
        'page': <String, Object?>{'type': 'integer', 'minimum': 1},
        'mode': <String, Object?>{
          'type': 'string',
          'enum': ['page', 'op_only', 'last', 'highlights'],
        },
        'author_only': <String, Object?>{'type': 'boolean'},
      },
    );
    return gk.Tool<Map<String, dynamic>, Map<String, dynamic>>(
      name: 'read_thread_floors',
      description: spec.description,
      inputSchema: spec.schema,
      fn: (input, ctx) async {
        cancelToken.throwIfCancelled();
        _syncSequenceMap();
        final rawThreadId = input['thread_id']?.toString() ?? '';
        String threadId;
        if (rawThreadId.trim().isNotEmpty) {
          final resolved = _resolveThreadId(rawThreadId);
          if (resolved.error != null || resolved.threadId == null) {
            return gk.ToolResult.response(<String, dynamic>{
              'ok': false,
              'error': resolved.error ?? '缺少 thread_id',
            });
          }
          threadId = resolved.threadId!;
        } else {
          threadId = forum.currentThreadId ?? '';
        }
        if (threadId.isEmpty) {
          return gk.ToolResult.response(<String, dynamic>{
            'ok': false,
            'error': '缺少 thread_id，请指定目标帖子 ID 或材料编号（如 T1）。',
          });
        }
        final mode = (input['mode']?.toString().trim().toLowerCase() ?? '');
        final page = ((input['page'] as num?)?.toInt() ?? 1).clamp(1, 500);
        final authorOnly = input['author_only'] == true || mode == 'op_only';

        while (_activePeeks >= _maxConcurrentPeeks) {
          cancelToken.throwIfCancelled();
          await Future<void>.delayed(const Duration(milliseconds: 30));
        }
        _activePeeks++;
        try {
          List<Post> posts;
          var effectivePage = page;
          if (mode == 'last') {
            final last = await forum.readThreadLastPage(
              threadId,
              cancelToken: cancelToken,
            );
            posts = last.posts;
            effectivePage = last.page;
          } else if (mode == 'highlights') {
            final p1 = await forum.readThreadPage(
              threadId,
              1,
              cancelToken: cancelToken,
            );
            final cached = await forum.loadCachedThreadPosts(threadId);
            final pool = cached.length > p1.length ? cached : p1;
            posts = _sampleHighlightPosts(pool, maxFloors: 30);
          } else {
            posts = await forum.readThreadPage(
              threadId,
              page,
              cancelToken: cancelToken,
            );
          }
          posts = posts.where((p) => !p.isDeleted).toList();
          if (authorOnly && posts.isNotEmpty) {
            final opId =
                (threadId == forum.currentThreadId
                    ? forum.currentThreadPosts.firstOrNull?.authorId
                    : null) ??
                posts.first.authorId;
            posts = posts.where((p) => p.authorId == opId).toList();
          }
          final capped = posts.take(30).toList();
          final isCurrentThread = threadId == forum.currentThreadId;
          final compressed = PostCompressor.compress(
            capped,
            existingSeqByPostId: isCurrentThread ? _postIdToSeq : const {},
            reuseSequences: isCurrentThread,
          );
          if (isCurrentThread) {
            _seqToPostId.addAll(compressed.postIdsBySequence);
            for (final e in compressed.postIdsBySequence.entries) {
              _postIdToSeq[e.value] = e.key;
            }
            onFloorSequencesUpdated?.call(
              Map<int, String>.unmodifiable(_seqToPostId),
            );
          }
          for (var i = 0; i < capped.length; i++) {
            final p = capped[i];
            final seq = isCurrentThread
                ? (_postIdToSeq[p.id] ?? p.floor ?? (i + 1))
                : (p.floor ?? (i + 1));
            citations.registerFloor(
              sequence: seq,
              postId: p.id,
              authorName: p.authorName,
              excerpt: _clipRunes(p.content.plainText(), 160),
              meta: '第 $effectivePage 页 · #${p.floor ?? seq} 楼',
              threadId: threadId,
            );
          }
          return gk.ToolResult.response(<String, dynamic>{
            'ok': true,
            'thread_id': threadId,
            'page': effectivePage,
            'mode': mode.isEmpty ? 'page' : mode,
            'floor_count': capped.length,
            'content': compressed.joinUnits(),
            'summary':
                '已读取帖子 #$threadId 第 $effectivePage 页共 ${capped.length} 楼',
            'artifacts': <String>[
              '#$threadId P$effectivePage (${capped.length} 楼)',
            ],
          });
        } catch (e) {
          if (e is LlmCancelledException) rethrow;
          return gk.ToolResult.response(<String, dynamic>{
            'ok': false,
            'thread_id': threadId,
            'error': '读取帖子 #$threadId 楼层失败（$e）。',
            'summary': '读取帖子 #$threadId 失败',
          });
        } finally {
          _activePeeks--;
        }
      },
    );
  }

  // 3. search_thread_floors(thread_id?, query, limit?)
  gk.Tool<Map<String, dynamic>, Map<String, dynamic>> searchThreadFloorsTool() {
    final spec = _toolSpec(
      AiPromptKey.toolSearchThreadFloors,
      '在指定 thread_id（或当前帖）已缓存/已加载楼层中纯本地关键词或作者检索（上限 12 条），精准定位观点并产出 [#n] 证据。',
      <String, Object?>{
        'thread_id': <String, Object?>{'type': 'string'},
        'query': <String, Object?>{'type': 'string'},
        'limit': <String, Object?>{
          'type': 'integer',
          'minimum': 1,
          'maximum': 12,
        },
      },
      required: const <String>['query'],
    );
    return gk.Tool<Map<String, dynamic>, Map<String, dynamic>>(
      name: 'search_thread_floors',
      description: spec.description,
      inputSchema: spec.schema,
      fn: (input, ctx) async {
        cancelToken.throwIfCancelled();
        _syncSequenceMap();
        final query = input['query']?.toString().trim() ?? '';
        if (query.isEmpty) {
          return gk.ToolResult.response(<String, dynamic>{
            'ok': true,
            'matches': const <Object?>[],
          });
        }
        final rawTid = input['thread_id']?.toString() ?? '';
        String? targetThreadId;
        if (rawTid.trim().isNotEmpty) {
          final resolved = _resolveThreadId(rawTid);
          if (resolved.error != null || resolved.threadId == null) {
            return gk.ToolResult.response(<String, dynamic>{
              'ok': false,
              'error': resolved.error ?? '无效 thread_id',
            });
          }
          targetThreadId = resolved.threadId;
        } else {
          targetThreadId = forum.currentThreadId;
        }
        final limit = ((input['limit'] as num?)?.toInt() ?? 12).clamp(1, 12);
        final terms = query
            .toLowerCase()
            .split(RegExp(r'\s+'))
            .where((t) => t.isNotEmpty)
            .toList();
        final isCurrent =
            targetThreadId == null || targetThreadId == forum.currentThreadId;
        final posts = isCurrent
            ? forum.currentThreadPosts
            : await forum.loadCachedThreadPosts(targetThreadId);
        final hits = <Post>[];
        for (final p in posts) {
          if (p.isDeleted) continue;
          final hay = '${p.authorName} ${p.content.plainText()}'.toLowerCase();
          if (terms.every(hay.contains)) {
            hits.add(p);
            if (hits.length >= limit) break;
          }
        }
        final compressed = PostCompressor.compress(
          hits,
          existingSeqByPostId: isCurrent ? _postIdToSeq : const {},
          reuseSequences: isCurrent,
        );
        if (isCurrent) {
          _seqToPostId.addAll(compressed.postIdsBySequence);
          for (final e in compressed.postIdsBySequence.entries) {
            _postIdToSeq[e.value] = e.key;
          }
          onFloorSequencesUpdated?.call(
            Map<int, String>.unmodifiable(_seqToPostId),
          );
        }
        final floorTags = <String>[];
        for (var i = 0; i < hits.length; i++) {
          final p = hits[i];
          final seq = isCurrent
              ? (_postIdToSeq[p.id] ?? p.floor ?? (i + 1))
              : (p.floor ?? (i + 1));
          floorTags.add('#$seq ${p.authorName}');
          citations.registerFloor(
            sequence: seq,
            postId: p.id,
            authorName: p.authorName,
            excerpt: _clipRunes(p.content.plainText(), 160),
            meta: '楼层缓存检索命中 · #${p.floor ?? seq} 楼',
            threadId: targetThreadId,
          );
        }
        return gk.ToolResult.response(<String, dynamic>{
          'ok': true,
          'thread_id': ?targetThreadId,
          'query': query,
          'hit_count': hits.length,
          'content': compressed.joinUnits(),
          'summary': hits.isEmpty ? '缓存楼层未命中「$query」' : '命中 ${hits.length} 条楼层',
          'artifacts': floorTags.take(4).toList(),
        });
      },
    );
  }

  // 4. get_thread_links(thread_id)
  gk.Tool<Map<String, dynamic>, Map<String, dynamic>> getThreadLinksTool() {
    final spec = _toolSpec(
      AiPromptKey.toolGetThreadLinks,
      '纯本地从 Content IR 提取本帖所有外链与视频清单，供按需挑选后调用 fetch_url 直读。',
      <String, Object?>{
        'thread_id': <String, Object?>{'type': 'string'},
      },
    );
    return gk.Tool<Map<String, dynamic>, Map<String, dynamic>>(
      name: 'get_thread_links',
      description: spec.description,
      inputSchema: spec.schema,
      fn: (input, ctx) async {
        cancelToken.throwIfCancelled();
        _syncSequenceMap();
        final links = extractThreadLinks(
          forum.currentThreadPosts,
          seqByPostId: _postIdToSeq,
        );
        return gk.ToolResult.response(<String, dynamic>{
          'count': links.length,
          'links': [
            for (final l in links.take(30))
              <String, dynamic>{
                'floor': l.floor,
                'kind': l.kind,
                'title': l.title,
                'url': l.url,
                'domain': extractWebDomain(l.url),
              },
          ],
          'summary': links.isEmpty
              ? '本帖未包含外链或视频'
              : '提取到 ${links.length} 条外链/视频',
          'artifacts': links
              .map((l) => extractWebDomain(l.url))
              .toSet()
              .take(4)
              .toList(),
        });
      },
    );
  }

  // 5. list_board_threads(board_id, sort, hours, unread_only?)
  gk.Tool<Map<String, dynamic>, Map<String, dynamic>> listBoardThreadsTool() {
    final boardListText = _boardIdExamples().join('、');
    final spec = _toolSpec(
      AiPromptKey.toolListBoardThreads,
      '按版块、排序与时间窗返回帖子目录元数据（不含正文，最多 40 条）。'
      '当上下文已给出足够候选目录时无需重复调用；如需补充某版块帖子，board_id 可填数字 ID、版块名或 "all"。'
      '${boardListText.isNotEmpty ? '当前可用版块：$boardListText。' : ''}',
      <String, Object?>{
        'board_id': <String, Object?>{
          'type': 'string',
          'description':
              '目标版块 ID、版块名称或 "all"${boardListText.isNotEmpty ? '（例如：$boardListText）' : ''}',
        },
        'sort': <String, Object?>{
          'type': 'string',
          'enum': ['replies', 'dateline', 'lastpost'],
          'description': '排序方式：replies=回复数、dateline=发帖时间、lastpost=最后回复',
        },
        'hours': <String, Object?>{
          'type': 'integer',
          'minimum': 1,
          'maximum': 168,
          'description': '回溯时间窗（小时，1–168）',
        },
        'unread_only': <String, Object?>{
          'type': 'boolean',
          'description': '是否仅返回未读或有新回复的帖子',
        },
      },
      required: const <String>['board_id'],
    );
    return gk.Tool<Map<String, dynamic>, Map<String, dynamic>>(
      name: 'list_board_threads',
      description: spec.description,
      inputSchema: spec.schema,
      fn: (input, ctx) async {
        cancelToken.throwIfCancelled();
        final requestedBoard = input['board_id']?.toString() ?? '';
        final resolvedBoard = _resolveBoardId(
          requestedBoard,
          allowEmpty: false,
          allowAll: true,
        );
        if (resolvedBoard.error != null || resolvedBoard.boardId == null) {
          return gk.ToolResult.response(<String, dynamic>{
            'ok': false,
            'count': 0,
            'threads': const <Object?>[],
            'error': resolvedBoard.error,
            'summary': '无效版块参数「${requestedBoard.trim()}」',
          });
        }
        final boardId = resolvedBoard.boardId!;
        final sortRaw = input['sort']?.toString() ?? 'replies';
        final sort = switch (sortRaw) {
          'dateline' => ThreadListSort.dateline,
          'lastpost' => ThreadListSort.lastPost,
          'replies' => ThreadListSort.replies,
          _ => ThreadListSort.replies,
        };
        final hours = ((input['hours'] as num?)?.toInt() ?? 24).clamp(1, 168);
        final unreadOnly = input['unread_only'] == true;
        final threads = await forum.listBoardThreads(
          boardId: boardId,
          sort: sort,
          hours: hours,
          unreadOnly: unreadOnly,
          cancelToken: cancelToken,
        );
        final capped = threads.take(40).toList();
        final boardName = boardId == 'all'
            ? '全部取材版块'
            : forum.catalog.label(boardId);
        return gk.ToolResult.response(<String, dynamic>{
          'ok': true,
          'board_id': boardId,
          'board_name': boardName,
          'count': capped.length,
          'threads': [
            for (final t in capped)
              <String, dynamic>{
                'thread_id': t.id,
                'board_id': t.boardId,
                'title': t.title,
                'author': t.authorName,
                'replies': t.replyCount,
                'views': t.viewCount,
                if (t.tradeSignal?.priceText != null)
                  'price': t.tradeSignal!.priceText,
                if (t.tradeSignal?.kind == TradeKind.sold) 'sold': true,
              },
          ],
          'summary': '$boardName 共 ${capped.length} 篇候选帖',
          'artifacts': <String>[boardName],
        });
      },
    );
  }

  // 6. search_forum_cache(query, board_id?, sold_only?)
  gk.Tool<Map<String, dynamic>, Map<String, dynamic>> searchForumCacheTool() {
    final boardListText = _boardIdExamples().join('、');
    final spec = _toolSpec(
      AiPromptKey.toolSearchForumCache,
      '纯本地 Drift 历史帖标题/作者关键词检索（支持 Buy & Sell 仅看已出成交价），产出 [T#] 证据。'
      '适合用 1–2 个核心词跨帖检索（如产品型号、主题词）；请勿粘贴整句长标题，也不要用于获取已知 thread_id 帖子的正文（读正文请直接调用 peek_thread）。'
      '${boardListText.isNotEmpty ? '可用版块：$boardListText（可省略以检索全站缓存）。' : ''}',
      <String, Object?>{
        'query': <String, Object?>{
          'type': 'string',
          'description': '简短检索关键词（建议 1–2 个词，多词按空格 AND 匹配标题或作者）',
        },
        'board_id': <String, Object?>{
          'type': 'string',
          'description':
              '可选版块 ID 或版块名称，省略则全站检索${boardListText.isNotEmpty ? '（例如：$boardListText）' : ''}',
        },
        'sold_only': <String, Object?>{
          'type': 'boolean',
          'description': '是否仅返回已出/已成交的交易帖',
        },
      },
      required: const <String>['query'],
    );
    return gk.Tool<Map<String, dynamic>, Map<String, dynamic>>(
      name: 'search_forum_cache',
      description: spec.description,
      inputSchema: spec.schema,
      fn: (input, ctx) async {
        cancelToken.throwIfCancelled();
        final query = input['query']?.toString().trim() ?? '';
        if (query.isEmpty) {
          return gk.ToolResult.response(<String, dynamic>{
            'ok': false,
            'count': 0,
            'results': const <Object?>[],
            'error': '缺少 query 关键词，请提供 1–2 个简短检索词。',
            'summary': '缺少检索关键词',
          });
        }
        final rawBoard = input['board_id']?.toString() ?? '';
        final resolvedBoard = _resolveBoardId(
          rawBoard,
          allowEmpty: true,
          allowAll: true,
        );
        if (resolvedBoard.error != null) {
          return gk.ToolResult.response(<String, dynamic>{
            'ok': false,
            'query': query,
            'count': 0,
            'results': const <Object?>[],
            'error': resolvedBoard.error,
            'summary': '无效版块参数「${rawBoard.trim()}」',
          });
        }
        final boardId = resolvedBoard.boardId == 'all'
            ? null
            : resolvedBoard.boardId;
        final soldOnly = input['sold_only'] == true;
        final matches = await forum.searchForumCache(
          query: query,
          boardId: boardId,
          soldOnly: soldOnly,
        );
        final results = <Map<String, dynamic>>[];
        final artifacts = <String>[];
        for (final t in matches.take(12)) {
          final bLabel = forum.catalog.label(t.boardId);
          final price = t.tradeSignal?.priceText;
          final soldTag = t.tradeSignal?.kind == TradeKind.sold ? '已出' : null;
          final excerpt = [
            if (price != null) '标价 $price',
            ?soldTag,
            '作者 ${t.authorName}',
            '${t.replyCount} 回复',
          ].join(' · ');
          final cite = citations.registerThread(
            threadId: t.id,
            title: t.title,
            excerpt: excerpt,
            meta: '$bLabel · 本地历史缓存',
          );
          if (artifacts.length < 3) artifacts.add(t.title);
          results.add(<String, dynamic>{
            'citation_key': '[${cite.key}]',
            'thread_id': t.id,
            'board_id': t.boardId,
            'board': bLabel,
            'title': t.title,
            'replies': t.replyCount,
            'price': ?price,
            if (soldTag != null) 'sold': true,
          });
        }
        return gk.ToolResult.response(<String, dynamic>{
          'ok': true,
          'query': query,
          'board_id': ?boardId,
          'count': results.length,
          'results': results,
          if (results.isEmpty)
            'hint':
                '未命中时可缩短为 1 个核心词或省略 board_id 重试；若已知 thread_id，请直接调用 peek_thread。',
          'summary': results.isEmpty
              ? '本地历史缓存未找到「$query」'
              : '命中 ${results.length} 篇本地历史帖',
          'artifacts': artifacts,
        });
      },
    );
  }

  // 7. get_reading_footprint(date, min_reply_delta?)
  gk.Tool<Map<String, dynamic>, Map<String, dynamic>>
  getReadingFootprintTool() {
    final spec = _toolSpec(
      AiPromptKey.toolGetReadingFootprint,
      '纯本地读取指定日期的阅读足迹、停留时长与回复增量达标的追更列表。'
      '若上下文已明确提供当前刊期日期的阅读足迹，则无需重复查询同一日期，仅在需要对照其他日期足迹时调用。',
      <String, Object?>{
        'date': <String, Object?>{
          'type': 'string',
          'description': '本地日期 YYYY-MM-DD（精确匹配目标日，不要自行减一天）',
        },
        'min_reply_delta': <String, Object?>{
          'type': 'integer',
          'minimum': 1,
          'description': '追更最小回复增量阈值（默认 5）',
        },
      },
      required: const <String>['date'],
    );
    return gk.Tool<Map<String, dynamic>, Map<String, dynamic>>(
      name: 'get_reading_footprint',
      description: spec.description,
      inputSchema: spec.schema,
      fn: (input, ctx) async {
        cancelToken.throwIfCancelled();
        final date = input['date']?.toString().trim() ?? '';
        final minDelta = ((input['min_reply_delta'] as num?)?.toInt() ?? 5)
            .clamp(1, 500);
        final fp = await forum.readingFootprint(date, minReplyDelta: minDelta);
        return gk.ToolResult.response(<String, dynamic>{
          'date': date,
          'active_seconds': fp.activeSeconds,
          'read_count': fp.reads.length,
          'reads': [
            for (final r in fp.reads.take(30))
              <String, dynamic>{
                'thread_id': r.source.threadId,
                'board': forum.catalog.label(r.source.boardId),
                'title': r.source.title,
                'excerpt': _clipRunes(r.source.excerpt, 160),
              },
          ],
          'followup_alerts': [
            for (final a in fp.alerts.take(15))
              <String, dynamic>{
                'thread_id': a.thread.id,
                'title': a.thread.title,
                'delta_replies': a.delta,
              },
          ],
          'summary':
              '读取 $date 足迹 ${fp.reads.length} 篇、追更 ${fp.alerts.length} 篇',
          'artifacts': <String>['$date (${fp.reads.length} 篇)'],
        });
      },
    );
  }

  // 8. web_search(query, freshness?, max_results?)
  gk.Tool<Map<String, dynamic>, Map<String, dynamic>> webSearchTool() {
    final spec = _toolSpec(
      AiPromptKey.toolWebSearch,
      '端侧免 Key 联网检索工具，单次上限 5 条摘要（≤ 160 字/条）、单轮会话上限 3 次调用，产出 [W#] 证据。',
      <String, Object?>{
        'query': <String, Object?>{'type': 'string'},
        'freshness': <String, Object?>{
          'type': 'string',
          'enum': ['day', 'week', 'month', 'year'],
        },
        'max_results': <String, Object?>{
          'type': 'integer',
          'minimum': 1,
          'maximum': 5,
        },
      },
      required: const <String>['query'],
    );
    return gk.Tool<Map<String, dynamic>, Map<String, dynamic>>(
      name: 'web_search',
      description: spec.description,
      inputSchema: spec.schema,
      fn: (input, ctx) async {
        cancelToken.throwIfCancelled();
        if (_webSearchCalls >= _maxWebSearchCallsPerSession) {
          return gk.ToolResult.response(<String, dynamic>{
            'results': const <Object?>[],
            'warning': '本轮会话联网检索已达 3 次上限，请基于已有证据作答。',
            'summary': '已达本轮 3 次联网检索上限',
          });
        }
        _webSearchCalls++;
        final query = input['query']?.toString().trim() ?? '';
        final freshness = input['freshness']?.toString();
        final maxResults = ((input['max_results'] as num?)?.toInt() ?? 5).clamp(
          1,
          5,
        );
        final resp = await _webSearchEngine.search(
          query,
          config: webSearchConfig,
          freshness: freshness,
          maxResults: maxResults,
          cancelToken: cancelToken,
        );
        final items = <Map<String, dynamic>>[];
        final domains = <String>[];
        for (final hit in resp.hits) {
          final cite = citations.registerWeb(
            url: hit.url,
            title: hit.title,
            excerpt: hit.snippet,
            meta: '端侧免 Key 检索 · ${hit.source}',
          );
          if (!domains.contains(hit.domain) && domains.length < 4) {
            domains.add(hit.domain);
          }
          items.add(<String, dynamic>{
            'id': cite.key,
            'citation_key': '[${cite.key}]',
            'title': hit.title,
            'url': hit.url,
            'domain': hit.domain,
            'snippet': hit.snippet,
          });
        }
        return gk.ToolResult.response(<String, dynamic>{
          'source': resp.usedSource,
          'results': items,
          if (resp.notes.isNotEmpty) 'notes': resp.notes,
          'summary': items.isEmpty
              ? '未检索到结果（${resp.notes.join('；')}）'
              : '通过 ${resp.usedSource} 检索到 ${items.length} 条结果',
          'artifacts': domains,
        });
      },
    );
  }

  // 9. fetch_url(url, focus_hint?)
  gk.Tool<Map<String, dynamic>, Map<String, dynamic>> fetchUrlTool() {
    final spec = _toolSpec(
      AiPromptKey.toolFetchUrl,
      '直读帖内外链或网页正文（受 SSRF 防护与大小限流保护），产出 [W#] 证据。',
      <String, Object?>{
        'url': <String, Object?>{'type': 'string'},
        'focus_hint': <String, Object?>{'type': 'string'},
      },
      required: const <String>['url'],
    );
    return gk.Tool<Map<String, dynamic>, Map<String, dynamic>>(
      name: 'fetch_url',
      description: spec.description,
      inputSchema: spec.schema,
      fn: (input, ctx) async {
        cancelToken.throwIfCancelled();
        final url = input['url']?.toString().trim() ?? '';
        final res = await _urlFetcher.fetch(
          url,
          allowJinaReader: webSearchConfig.allowJinaReader,
          cancelToken: cancelToken,
        );
        if (!res.ok) {
          return gk.ToolResult.response(<String, dynamic>{
            'ok': false,
            'url': url,
            'error': res.error ?? '读取失败',
            'summary': res.error ?? '外链无法读取',
            'artifacts': <String>[extractWebDomain(url)],
          });
        }
        final cite = citations.registerWeb(
          url: res.url,
          title: res.title,
          excerpt: res.excerpt,
          meta: res.via,
        );
        return gk.ToolResult.response(<String, dynamic>{
          'ok': true,
          'id': cite.key,
          'citation_key': '[${cite.key}]',
          'title': res.title,
          'url': res.url,
          'domain': res.domain,
          'via': res.via,
          'content': res.content,
          'summary': '已提取 ${res.domain} 正文 (${res.via})',
          'artifacts': <String>[res.domain],
        });
      },
    );
  }

  // 10. get_board_delta(board_id?, since_ts, min_velocity?, unread_only?, bucket?, offset?, limit?)
  gk.Tool<Map<String, dynamic>, Map<String, dynamic>> getBoardDeltaTool() {
    final spec = _toolSpec(
      AiPromptKey.toolGetBoardDelta,
      '按水位时间戳获取版块增量变化：返回真实命中总数与高密度紧凑目录（支持按 bucket / offset / limit 钻取），离线自动退化为本地快照对比。',
      <String, Object?>{
        'board_id': <String, Object?>{'type': 'string'},
        'since_ts': <String, Object?>{'type': 'integer'},
        'min_velocity': <String, Object?>{'type': 'number'},
        'unread_only': <String, Object?>{'type': 'boolean'},
        'bucket': <String, Object?>{
          'type': 'string',
          'enum': ['all', 'new', 'surging', 'updated_read'],
        },
        'offset': <String, Object?>{'type': 'integer', 'minimum': 0},
        'limit': <String, Object?>{
          'type': 'integer',
          'minimum': 1,
          'maximum': 120,
        },
      },
      required: const <String>['since_ts'],
    );
    return gk.Tool<Map<String, dynamic>, Map<String, dynamic>>(
      name: 'get_board_delta',
      description: spec.description,
      inputSchema: spec.schema,
      fn: (input, ctx) async {
        cancelToken.throwIfCancelled();
        final rawBoard = input['board_id']?.toString() ?? 'all';
        final resolvedBoard = _resolveBoardId(
          rawBoard,
          allowEmpty: true,
          allowAll: true,
        );
        if (resolvedBoard.error != null) {
          return gk.ToolResult.response(<String, dynamic>{
            'ok': false,
            'error': resolvedBoard.error,
          });
        }
        final sinceTs = (input['since_ts'] as num?)?.toInt();
        final since = sinceTs != null && sinceTs > 0
            ? DateTime.fromMillisecondsSinceEpoch(sinceTs * 1000, isUtc: true)
            : DateTime.now().toUtc().subtract(const Duration(hours: 12));
        final minVelocity = ((input['min_velocity'] as num?)?.toDouble() ?? 1.5)
            .clamp(0.0, 500.0);
        final unreadOnly = input['unread_only'] == true;
        final bucket =
            (input['bucket']?.toString().trim().toLowerCase() ?? 'all');
        final offset = ((input['offset'] as num?)?.toInt() ?? 0).clamp(0, 2000);
        final pageLimit = ((input['limit'] as num?)?.toInt() ?? 60).clamp(
          1,
          120,
        );

        final delta = await forum.getBoardDelta(
          boardId: resolvedBoard.boardId == 'all'
              ? null
              : resolvedBoard.boardId,
          since: since,
          minVelocity: minVelocity,
          unreadOnly: unreadOnly,
          limit: 250,
          cancelToken: cancelToken,
        );

        final compactLines = <String>[];
        final newEntries = <Map<String, dynamic>>[];
        final surgingEntries = <Map<String, dynamic>>[];
        final updatedEntries = <Map<String, dynamic>>[];

        ({String citeKey, Map<String, dynamic> meta}) registerAndEncode(
          ThreadSummary t, {
          double? rph,
          int? deltaReplies,
        }) {
          final bLabel = forum.catalog.label(t.boardId);
          final cite = citations.registerThread(
            threadId: t.id,
            title: t.title,
            excerpt: [
              '作者 ${t.authorName}',
              '${t.replyCount} 回复',
              if (rph != null) '${rph.toStringAsFixed(1)} 回/时',
              if (deltaReplies != null) '+$deltaReplies 新回',
              if (t.tradeSignal?.priceText != null)
                '标价 ${t.tradeSignal!.priceText}',
            ].join(' · '),
            meta: bLabel,
          );
          _threadAliases[_normalizeThreadAlias(cite.key)] = t.id;
          return (
            citeKey: cite.key,
            meta: <String, dynamic>{
              'citation_key': '[${cite.key}]',
              'thread_id': t.id,
              'board_id': t.boardId,
              'board': bLabel,
              'title': t.title,
              'author': t.authorName,
              'replies': t.replyCount,
              'views': t.viewCount,
              if (rph != null)
                'replies_per_hour': double.parse(rph.toStringAsFixed(1)),
              'delta_replies': ?deltaReplies,
              if (t.tradeSignal?.priceText != null)
                'price': t.tradeSignal!.priceText,
            },
          );
        }

        final combined =
            <
              ({
                String bucketKind,
                String bucketLabel,
                ThreadSummary thread,
                double? rph,
                int? deltaReplies,
              })
            >[];

        final seenIds = <String>{};
        void addUnique({
          required String bucketKind,
          required String bucketLabel,
          required ThreadSummary thread,
          double? rph,
          int? deltaReplies,
        }) {
          if (bucket == 'all' && !seenIds.add(thread.id)) return;
          combined.add((
            bucketKind: bucketKind,
            bucketLabel: bucketLabel,
            thread: thread,
            rph: rph,
            deltaReplies: deltaReplies,
          ));
        }

        if (bucket == 'all' || bucket == 'updated_read') {
          for (final u in delta.updatedReadThreads) {
            addUnique(
              bucketKind: 'updated_read',
              bucketLabel: '追更',
              thread: u.thread,
              deltaReplies: u.deltaReplies,
            );
          }
        }
        if (bucket == 'all' || bucket == 'surging') {
          for (final s in delta.surgingThreads) {
            addUnique(
              bucketKind: 'surging',
              bucketLabel: '飙升',
              thread: s.thread,
              rph: s.repliesPerHour,
            );
          }
        }
        if (bucket == 'all' || bucket == 'new') {
          for (final t in delta.newThreads) {
            addUnique(bucketKind: 'new', bucketLabel: '新', thread: t);
          }
        }

        final pageSlice = combined.skip(offset).take(pageLimit).toList();
        for (final item in pageSlice) {
          final encoded = registerAndEncode(
            item.thread,
            rph: item.rph,
            deltaReplies: item.deltaReplies,
          );
          compactLines.add(
            formatCompactDeltaLine(
              tag: encoded.citeKey,
              thread: item.thread,
              bucketLabel: item.bucketLabel,
              repliesPerHour: item.rph,
              deltaReplies: item.deltaReplies,
              alreadyReported: delta.alreadyReportedThreadIds.contains(
                item.thread.id,
              ),
            ),
          );
          switch (item.bucketKind) {
            case 'new':
              newEntries.add(encoded.meta);
            case 'surging':
              surgingEntries.add(encoded.meta);
            case 'updated_read':
              updatedEntries.add(encoded.meta);
          }
        }

        final hasMore = offset + pageSlice.length < combined.length;
        final summaryText =
            '扫入 ${delta.totalScanned} 帖 · 真新 ${delta.totalNew} · 飙升 ${delta.totalSurging} · 追更 ${delta.totalUpdatedRead}${delta.offlineDegraded ? '（离线快照）' : ''}';

        return gk.ToolResult.response(<String, dynamic>{
          'ok': true,
          'offline_degraded': delta.offlineDegraded,
          'total_scanned': delta.totalScanned,
          'total_new': delta.totalNew,
          'total_surging': delta.totalSurging,
          'total_updated_read': delta.totalUpdatedRead,
          'bucket': bucket,
          'offset': offset,
          'returned_count': pageSlice.length,
          'has_more': hasMore,
          'catalog': compactLines.join(String.fromCharCode(10)),
          'new_threads': newEntries,
          'surging_threads': surgingEntries,
          'updated_read_threads': updatedEntries,
          'summary': summaryText,
          'artifacts': <String>[
            '扫入 ${delta.totalScanned}',
            '真新 ${delta.totalNew}',
            '飙升 ${delta.totalSurging}',
            '追更 ${delta.totalUpdatedRead}',
          ],
        });
      },
    );
  }

  // 11. search_forum_remote(query, board_id?, days?, sort?, page_path?)
  gk.Tool<Map<String, dynamic>, Map<String, dynamic>> searchForumRemoteTool() {
    final spec = _toolSpec(
      AiPromptKey.toolSearchForumRemote,
      '调用论坛远端 search.php 检索并与本地缓存合并去重，单轮会话上限 3 次，触发冷却自动降级返回本地结果。',
      <String, Object?>{
        'query': <String, Object?>{'type': 'string'},
        'board_id': <String, Object?>{'type': 'string'},
        'days': <String, Object?>{
          'type': 'integer',
          'minimum': 1,
          'maximum': 3650,
        },
        'sort': <String, Object?>{
          'type': 'string',
          'enum': ['lastpost', 'replies', 'dateline', 'views'],
        },
        'page_path': <String, Object?>{'type': 'string'},
      },
      required: const <String>['query'],
    );
    return gk.Tool<Map<String, dynamic>, Map<String, dynamic>>(
      name: 'search_forum_remote',
      description: spec.description,
      inputSchema: spec.schema,
      fn: (input, ctx) async {
        cancelToken.throwIfCancelled();
        final query = input['query']?.toString().trim() ?? '';
        final pagePath = input['page_path']?.toString().trim();
        if (query.isEmpty && (pagePath == null || pagePath.isEmpty)) {
          return gk.ToolResult.response(<String, dynamic>{
            'ok': false,
            'error': '缺少 query 检索关键词，请提供 1–2 个核心词。',
          });
        }
        final rawBoard = input['board_id']?.toString() ?? '';
        final resolvedBoard = _resolveBoardId(
          rawBoard,
          allowEmpty: true,
          allowAll: true,
        );
        if (resolvedBoard.error != null) {
          return gk.ToolResult.response(<String, dynamic>{
            'ok': false,
            'error': resolvedBoard.error,
          });
        }
        final boardId = resolvedBoard.boardId == 'all'
            ? null
            : resolvedBoard.boardId;

        if (_remoteSearchCalls >= _maxRemoteSearchCallsPerSession) {
          final local = await forum.searchForumCache(
            query: query,
            boardId: boardId,
          );
          final items = _registerSearchThreads(local, '本地缓存（远端限次）');
          return gk.ToolResult.response(<String, dynamic>{
            'ok': true,
            'remote_used': false,
            'warning':
                '本轮会话远端搜索已达 $_maxRemoteSearchCallsPerSession 次上限，已返回本地缓存结果。',
            'count': items.length,
            'results': items,
            'summary': '已达远端搜索上限，本地命中 ${items.length} 篇',
          });
        }
        _remoteSearchCalls++;

        final days = ((input['days'] as num?)?.toInt() ?? 90).clamp(1, 3650);
        final sortRaw = input['sort']?.toString().toLowerCase() ?? 'lastpost';
        final sort = switch (sortRaw) {
          'replies' => ThreadListSort.replies,
          'dateline' => ThreadListSort.dateline,
          'views' => ThreadListSort.views,
          _ => ThreadListSort.lastPost,
        };

        final res = await forum.searchForumRemote(
          query: query,
          boardId: boardId,
          days: days,
          sort: sort,
          pagePath: pagePath?.isNotEmpty == true ? pagePath : null,
          cancelToken: cancelToken,
        );
        final items = _registerSearchThreads(
          res.items,
          res.remoteUsed ? '论坛远端检索' : '本地缓存降级',
        );
        return gk.ToolResult.response(<String, dynamic>{
          'ok': true,
          'query': query,
          'remote_used': res.remoteUsed,
          'total_count': res.totalCount,
          'count': items.length,
          if (res.nextPagePath != null) 'next_page_path': res.nextPagePath,
          if (res.cooldownSeconds != null)
            'cooldown_seconds': res.cooldownSeconds,
          if (res.note != null && res.note!.isNotEmpty) 'note': res.note,
          'results': items,
          'summary': res.cooldownSeconds != null
              ? '触发搜索冷却 ${res.cooldownSeconds}s，已合并本地 ${items.length} 篇'
              : '${res.remoteUsed ? "远端+本地" : "本地缓存"}命中 ${items.length} 篇',
          'artifacts': items
              .take(3)
              .map((e) => e['title']?.toString() ?? '')
              .where((s) => s.isNotEmpty)
              .toList(),
        });
      },
    );
  }

  List<Map<String, dynamic>> _registerSearchThreads(
    List<ThreadSummary> threads,
    String sourceLabel,
  ) {
    final results = <Map<String, dynamic>>[];
    for (final t in threads.take(15)) {
      final bLabel = forum.catalog.label(t.boardId);
      final price = t.tradeSignal?.priceText;
      final cite = citations.registerThread(
        threadId: t.id,
        title: t.title,
        excerpt: [
          if (price != null) '标价 $price',
          '作者 ${t.authorName}',
          '${t.replyCount} 回复',
        ].join(' · '),
        meta: '$bLabel · $sourceLabel',
      );
      results.add(<String, dynamic>{
        'citation_key': '[${cite.key}]',
        'thread_id': t.id,
        'board_id': t.boardId,
        'board': bLabel,
        'title': t.title,
        'author': t.authorName,
        'author_id': t.authorId,
        'replies': t.replyCount,
        'price': ?price,
      });
    }
    return results;
  }

  // 12. read_thread_delta(thread_id, since_post_id?, max_floors?)
  gk.Tool<Map<String, dynamic>, Map<String, dynamic>> readThreadDeltaTool() {
    final spec = _toolSpec(
      AiPromptKey.toolReadThreadDelta,
      '读取帖子自上次阅读位置之后的新增回复楼层，超出上限自动抽样高引用楼层 + 楼主追更 + 最新 8 楼。',
      <String, Object?>{
        'thread_id': <String, Object?>{'type': 'string'},
        'since_post_id': <String, Object?>{'type': 'string'},
        'max_floors': <String, Object?>{
          'type': 'integer',
          'minimum': 1,
          'maximum': 50,
        },
      },
      required: const <String>['thread_id'],
    );
    return gk.Tool<Map<String, dynamic>, Map<String, dynamic>>(
      name: 'read_thread_delta',
      description: spec.description,
      inputSchema: spec.schema,
      fn: (input, ctx) async {
        cancelToken.throwIfCancelled();
        final rawTid = input['thread_id']?.toString() ?? '';
        final resolved = _resolveThreadId(rawTid);
        if (resolved.error != null || resolved.threadId == null) {
          return gk.ToolResult.response(<String, dynamic>{
            'ok': false,
            'error': resolved.error ?? '缺少 thread_id',
          });
        }
        final threadId = resolved.threadId!;
        final sincePostId = input['since_post_id']?.toString().trim();
        final maxFloors = ((input['max_floors'] as num?)?.toInt() ?? 30).clamp(
          1,
          50,
        );

        while (_activePeeks >= _maxConcurrentPeeks) {
          cancelToken.throwIfCancelled();
          await Future<void>.delayed(const Duration(milliseconds: 30));
        }
        _activePeeks++;
        try {
          final res = await forum.readThreadDelta(
            threadId,
            sincePostId: sincePostId?.isNotEmpty == true ? sincePostId : null,
            cancelToken: cancelToken,
          );
          final live = res.posts.where((p) => !p.isDeleted).toList();
          if (live.isEmpty) {
            return gk.ToolResult.response(<String, dynamic>{
              'ok': true,
              'thread_id': threadId,
              'new_floor_count': 0,
              'content': '',
              'summary': '帖子 #$threadId 暂无新增回复',
            });
          }
          final sampled = live.length <= maxFloors
              ? live
              : _sampleHighlightPosts(live, maxFloors: maxFloors);
          final compressed = PostCompressor.compress(sampled);
          final title = res.meta?.title ?? '帖子 #$threadId';
          final threadCite = citations.registerThread(
            threadId: threadId,
            title: title,
            excerpt: _clipRunes(sampled.last.content.plainText(), 160),
            meta: '新增 ${live.length} 楼',
          );
          for (final p in sampled) {
            final floorNum = p.floor ?? 0;
            if (floorNum > 0) {
              citations.registerFloor(
                sequence: floorNum,
                postId: p.id,
                authorName: p.authorName,
                excerpt: _clipRunes(p.content.plainText(), 160),
                meta: '[${threadCite.key}] · #$floorNum 楼',
                threadId: threadId,
              );
            }
          }
          return gk.ToolResult.response(<String, dynamic>{
            'ok': true,
            'citation_key': '[${threadCite.key}]',
            'thread_id': threadId,
            'title': title,
            'since_post_id': ?res.sincePostId,
            'new_floor_count': live.length,
            'returned_floors': sampled.length,
            'content': compressed.joinUnits(),
            'summary':
                '读取帖子 #$threadId 新增 ${live.length} 楼（取样 ${sampled.length} 楼）',
            'artifacts': <String>['[${threadCite.key}] +${live.length}楼'],
          });
        } catch (e) {
          if (e is LlmCancelledException) rethrow;
          return gk.ToolResult.response(<String, dynamic>{
            'ok': false,
            'thread_id': threadId,
            'error': '读取帖子 #$threadId 增量回复失败（$e）。',
          });
        } finally {
          _activePeeks--;
        }
      },
    );
  }

  // 13. search_local_memory(query, scope?, days?)
  gk.Tool<Map<String, dynamic>, Map<String, dynamic>> searchLocalMemoryTool() {
    final spec = _toolSpec(
      AiPromptKey.toolSearchLocalMemory,
      '纯本地零网络检索历史 AI 摘要、既有活档案与阅读足迹。',
      <String, Object?>{
        'query': <String, Object?>{'type': 'string'},
        'scope': <String, Object?>{
          'type': 'string',
          'enum': ['all', 'summaries', 'editions', 'footprint'],
        },
        'days': <String, Object?>{
          'type': 'integer',
          'minimum': 1,
          'maximum': 3650,
        },
      },
      required: const <String>['query'],
    );
    return gk.Tool<Map<String, dynamic>, Map<String, dynamic>>(
      name: 'search_local_memory',
      description: spec.description,
      inputSchema: spec.schema,
      fn: (input, ctx) async {
        cancelToken.throwIfCancelled();
        final query = input['query']?.toString().trim() ?? '';
        if (query.isEmpty) {
          return gk.ToolResult.response(<String, dynamic>{
            'ok': false,
            'error': '缺少 query 检索关键词。',
          });
        }
        final scope = input['scope']?.toString().trim() ?? 'all';
        final days = ((input['days'] as num?)?.toInt() ?? 60).clamp(1, 3650);
        final hits = await forum.searchLocalMemory(
          query: query,
          scope: scope,
          days: days,
        );
        final items = <Map<String, dynamic>>[];
        for (final h in hits.take(15)) {
          String? citeKey;
          if (h.threadId != null && h.threadId!.isNotEmpty) {
            final c = citations.registerThread(
              threadId: h.threadId!,
              title: h.title,
              excerpt: h.snippet,
              meta: '本地记忆 · ${h.dateKey}',
            );
            citeKey = '[${c.key}]';
          }
          items.add(<String, dynamic>{
            'source_type': h.sourceType,
            'title': h.title,
            'date': h.dateKey,
            'snippet': h.snippet,
            'thread_id': ?h.threadId,
            'artifact_id': ?h.artifactId,
            'citation_key': ?citeKey,
          });
        }
        return gk.ToolResult.response(<String, dynamic>{
          'ok': true,
          'query': query,
          'scope': scope,
          'count': items.length,
          'results': items,
          'summary': items.isEmpty
              ? '本地历史记忆未命中「$query」'
              : '命中 ${items.length} 条本地历史记忆',
          'artifacts': items
              .take(3)
              .map((e) => e['title']?.toString() ?? '')
              .where((s) => s.isNotEmpty)
              .toList(),
        });
      },
    );
  }

  // 14. get_author_threads(user_id, limit?)
  gk.Tool<Map<String, dynamic>, Map<String, dynamic>> getAuthorThreadsTool() {
    final spec = _toolSpec(
      AiPromptKey.toolGetAuthorThreads,
      '读取指定用户的历史发帖列表（复用 SWR 缓存），用于核验交易信誉或追溯连续剧作者。',
      <String, Object?>{
        'user_id': <String, Object?>{'type': 'string'},
        'limit': <String, Object?>{
          'type': 'integer',
          'minimum': 1,
          'maximum': 30,
        },
      },
      required: const <String>['user_id'],
    );
    return gk.Tool<Map<String, dynamic>, Map<String, dynamic>>(
      name: 'get_author_threads',
      description: spec.description,
      inputSchema: spec.schema,
      fn: (input, ctx) async {
        cancelToken.throwIfCancelled();
        final userId = input['user_id']?.toString().trim() ?? '';
        if (userId.isEmpty || int.tryParse(userId) == null) {
          return gk.ToolResult.response(<String, dynamic>{
            'ok': false,
            'error': '无效 user_id，请传入坛友数字 UID。',
          });
        }
        final limit = ((input['limit'] as num?)?.toInt() ?? 10).clamp(1, 30);
        try {
          final threads = await forum.getAuthorThreads(
            userId,
            limit: limit,
            cancelToken: cancelToken,
          );
          final items = <Map<String, dynamic>>[];
          for (final t in threads.take(limit)) {
            final cite = citations.registerThread(
              threadId: t.threadId,
              title: t.title,
              excerpt: [
                t.boardName,
                '${t.replyCount} 回复',
                if (t.tradeSignal?.priceText != null)
                  '标价 ${t.tradeSignal!.priceText}',
              ].join(' · '),
              meta: '作者 ${t.authorName} 历史主题',
            );
            items.add(<String, dynamic>{
              'citation_key': '[${cite.key}]',
              'thread_id': t.threadId,
              'board_id': t.boardId,
              'board': t.boardName,
              'title': t.title,
              'replies': t.replyCount,
              'views': t.viewCount,
              if (t.tradeSignal?.priceText != null)
                'price': t.tradeSignal!.priceText,
              if (t.tradeSignal?.kind == TradeKind.sold) 'sold': true,
            });
          }
          return gk.ToolResult.response(<String, dynamic>{
            'ok': true,
            'user_id': userId,
            'count': items.length,
            'threads': items,
            'summary': '已读取作者 #$userId 共 ${items.length} 篇历史主题',
            'artifacts': <String>['UID $userId (${items.length} 帖)'],
          });
        } catch (e) {
          if (e is LlmCancelledException) rethrow;
          return gk.ToolResult.response(<String, dynamic>{
            'ok': false,
            'user_id': userId,
            'error': '获取作者 #$userId 发帖历史失败（$e）。',
          });
        }
      },
    );
  }

  // 15. get_user_activity_stats(user_id)
  gk.Tool<Map<String, dynamic>, Map<String, dynamic>>
  getUserActivityStatsTool() {
    final spec = _toolSpec(
      AiPromptKey.toolGetUserActivityStats,
      '纯本地零网络统计指定坛友在本地缓存中的完整发言与行为基线（含开帖/楼主自回/他帖回帖构成、版块分布、24h 活跃时段、字数中位数、引用互动率、带图率、编辑率与常驻主题）。',
      <String, Object?>{
        'user_id': <String, Object?>{
          'type': 'string',
          'description': '目标坛友数字 UID',
        },
      },
      required: const <String>['user_id'],
    );
    return gk.Tool<Map<String, dynamic>, Map<String, dynamic>>(
      name: 'get_user_activity_stats',
      description: spec.description,
      inputSchema: spec.schema,
      fn: (input, ctx) async {
        cancelToken.throwIfCancelled();
        final userId = input['user_id']?.toString().trim() ?? '';
        if (userId.isEmpty || int.tryParse(userId) == null) {
          return gk.ToolResult.response(<String, dynamic>{
            'ok': false,
            'error': '无效 user_id，请传入坛友数字 UID。',
          });
        }
        final stats = await forum.getUserActivityStats(userId);
        final topHours = _topActiveHours(stats.hourlyCounts);
        return gk.ToolResult.response(<String, dynamic>{
          'ok': true,
          'user_id': userId,
          if (stats.profile != null)
            'profile': <String, dynamic>{
              'username': stats.profile!.username,
              if (stats.profile!.displayTitle != null)
                'title': stats.profile!.displayTitle,
              if (stats.profile!.userGroup != null)
                'group': stats.profile!.userGroup,
              if (stats.profile!.postCount > 0)
                'total_posts': stats.profile!.postCount,
              if (stats.profile!.digestCount > 0)
                'digest_count': stats.profile!.digestCount,
              if (stats.profile!.registeredAt != null)
                'registered_at': _ymd(stats.profile!.registeredAt!),
            },
          'cached_total_posts': stats.cachedTotalPosts,
          'starter_op_count': stats.starterOpCount,
          'op_reply_count': stats.opReplyCount,
          'other_reply_count': stats.otherReplyCount,
          'distinct_thread_count': stats.distinctThreadCount,
          if (stats.coverageRatio != null)
            'coverage_ratio': double.parse(
              stats.coverageRatio!.toStringAsFixed(4),
            ),
          if (stats.earliestPostAt != null)
            'earliest_post_at': _ymd(stats.earliestPostAt!.toLocal()),
          if (stats.latestPostAt != null)
            'latest_post_at': _ymd(stats.latestPostAt!.toLocal()),
          'avg_chars': stats.avgChars.round(),
          'median_chars': stats.medianChars,
          'quote_reply_ratio': double.parse(
            stats.quoteReplyRatio.toStringAsFixed(3),
          ),
          'image_post_ratio': double.parse(
            stats.imagePostRatio.toStringAsFixed(3),
          ),
          'edit_ratio': double.parse(stats.editRatio.toStringAsFixed(3)),
          'peak_hours': topHours,
          'boards': <Map<String, dynamic>>[
            for (final b in stats.boardBreakdown.take(8))
              <String, dynamic>{
                'board_id': b.boardId,
                'board': b.boardName,
                'total': b.totalPosts,
                'op': b.starterOpCount,
                'reply': b.replyCount,
              },
          ],
          'top_clients': <Map<String, dynamic>>[
            for (final c in stats.topClients)
              <String, dynamic>{'client': c.client, 'count': c.count},
          ],
          'top_threads': <Map<String, dynamic>>[
            for (final t in stats.topParticipatedThreads.take(6))
              <String, dynamic>{
                'thread_id': t.threadId,
                'board': t.boardName,
                'title': t.threadTitle,
                'posts': t.postCount,
                'is_op': t.isAuthorOp,
              },
          ],
          'summary':
              '本地统计 UID $userId：共 ${stats.cachedTotalPosts} 条发言（${stats.starterOpCount} 主题 + ${stats.totalReplyCount} 回帖，跨 ${stats.distinctThreadCount} 帖）',
          'artifacts': <String>[
            '${stats.cachedTotalPosts}条发言',
            '跨${stats.distinctThreadCount}帖',
          ],
        });
      },
    );
  }

  // 16. get_user_cached_posts(user_id, role?, board_id?, sort?, limit?, offset?, include_quotes?)
  gk.Tool<Map<String, dynamic>, Map<String, dynamic>> getUserCachedPostsTool() {
    final spec = _toolSpec(
      AiPromptKey.toolGetUserCachedPosts,
      '纯本地零网络读取指定坛友的缓存发言（支持全量/仅回帖/仅主题、跨帖分层抽样 diverse / 最新 recent / 最长 longest 排序），返回压缩正文、原帖标题、楼层与引用摘录，并登记 [P#] 与 [T#] 证据。可用版块：{{board_list}}。',
      <String, Object?>{
        'user_id': <String, Object?>{
          'type': 'string',
          'description': '目标坛友数字 UID',
        },
        'role': <String, Object?>{
          'type': 'string',
          'enum': ['all', 'reply', 'op'],
          'description': '发言角色筛选：all=全部、reply=仅回帖、op=仅主题首楼',
        },
        'board_id': <String, Object?>{
          'type': 'string',
          'description': '可选版块 ID 或版块名称（例如：{{board_list}}）',
        },
        'sort': <String, Object?>{
          'type': 'string',
          'enum': ['diverse', 'recent', 'longest'],
          'description': '抽样/排序方式：diverse=跨帖轮询均衡抽样、recent=最新优先、longest=长文优先',
        },
        'limit': <String, Object?>{
          'type': 'integer',
          'minimum': 1,
          'maximum': 30,
          'description': '单次返回条数（1–30，默认 15）',
        },
        'offset': <String, Object?>{
          'type': 'integer',
          'minimum': 0,
          'description': '分页偏移量（默认 0）',
        },
        'include_quotes': <String, Object?>{
          'type': 'boolean',
          'description': '是否附带所引用的上文摘录（默认 true）',
        },
      },
      required: const <String>['user_id'],
    );
    return gk.Tool<Map<String, dynamic>, Map<String, dynamic>>(
      name: 'get_user_cached_posts',
      description: spec.description,
      inputSchema: spec.schema,
      fn: (input, ctx) async {
        cancelToken.throwIfCancelled();
        final userId = input['user_id']?.toString().trim() ?? '';
        if (userId.isEmpty || int.tryParse(userId) == null) {
          return gk.ToolResult.response(<String, dynamic>{
            'ok': false,
            'error': '无效 user_id，请传入坛友数字 UID。',
          });
        }
        final rawRole = (input['role']?.toString().trim() ?? 'all')
            .toLowerCase();
        final role = const <String>{'all', 'reply', 'op'}.contains(rawRole)
            ? rawRole
            : 'all';
        final rawSort = (input['sort']?.toString().trim() ?? 'diverse')
            .toLowerCase();
        final sort =
            const <String>{'diverse', 'recent', 'longest'}.contains(rawSort)
            ? rawSort
            : 'diverse';
        final boardRes = _resolveBoardId(
          input['board_id']?.toString() ?? '',
          allowEmpty: true,
        );
        if (boardRes.error != null) {
          return gk.ToolResult.response(<String, dynamic>{
            'ok': false,
            'error': boardRes.error,
          });
        }
        final limit = ((input['limit'] as num?)?.toInt() ?? 15).clamp(1, 30);
        final offset = ((input['offset'] as num?)?.toInt() ?? 0).clamp(
          0,
          10000,
        );
        final includeQuotes = input['include_quotes'] != false;

        final posts = await forum.getUserCachedPosts(
          userId,
          role: role,
          boardId: boardRes.boardId,
          sort: sort,
          limit: limit,
          offset: offset,
        );
        final items = _encodeMemberPostsWithCitations(
          posts,
          includeQuotes: includeQuotes,
        );
        return gk.ToolResult.response(<String, dynamic>{
          'ok': true,
          'user_id': userId,
          'role': role,
          'sort': sort,
          'count': items.length,
          'posts': items,
          'summary': items.isEmpty
              ? '未找到符合条件的本地缓存发言'
              : '已读取 ${items.length} 条本地发言（$sort · $role）',
          'artifacts': <String>[
            if (items.isNotEmpty) '${items.length}条发言($sort)',
          ],
        });
      },
    );
  }

  // 17. search_user_cached_posts(user_id, query, board_id?, role?, limit?)
  gk.Tool<Map<String, dynamic>, Map<String, dynamic>>
  searchUserCachedPostsTool() {
    final spec = _toolSpec(
      AiPromptKey.toolSearchUserCachedPosts,
      '按关键词（多词空格 AND）纯本地零网络检索指定坛友的全部缓存发言（匹配原帖标题、正文与引用摘录），返回 [P#] 证据用于跨帖双重印证。可用版块：{{board_list}}。',
      <String, Object?>{
        'user_id': <String, Object?>{
          'type': 'string',
          'description': '目标坛友数字 UID',
        },
        'query': <String, Object?>{
          'type': 'string',
          'description': '检索关键词（支持多词空格 AND 匹配标题、正文和引文）',
        },
        'board_id': <String, Object?>{
          'type': 'string',
          'description': '可选版块 ID 或版块名称（例如：{{board_list}}）',
        },
        'role': <String, Object?>{
          'type': 'string',
          'enum': ['all', 'reply', 'op'],
          'description': '发言角色筛选：all=全部、reply=仅回帖、op=仅主题首楼',
        },
        'limit': <String, Object?>{
          'type': 'integer',
          'minimum': 1,
          'maximum': 30,
          'description': '最多返回条数（1–30，默认 15）',
        },
      },
      required: const <String>['user_id', 'query'],
    );
    return gk.Tool<Map<String, dynamic>, Map<String, dynamic>>(
      name: 'search_user_cached_posts',
      description: spec.description,
      inputSchema: spec.schema,
      fn: (input, ctx) async {
        cancelToken.throwIfCancelled();
        final userId = input['user_id']?.toString().trim() ?? '';
        if (userId.isEmpty || int.tryParse(userId) == null) {
          return gk.ToolResult.response(<String, dynamic>{
            'ok': false,
            'error': '无效 user_id，请传入坛友数字 UID。',
          });
        }
        final query = input['query']?.toString().trim() ?? '';
        if (query.isEmpty) {
          return gk.ToolResult.response(<String, dynamic>{
            'ok': false,
            'error': '缺少 query 检索关键词。',
          });
        }
        final rawRole = (input['role']?.toString().trim() ?? 'all')
            .toLowerCase();
        final role = const <String>{'all', 'reply', 'op'}.contains(rawRole)
            ? rawRole
            : 'all';
        final boardRes = _resolveBoardId(
          input['board_id']?.toString() ?? '',
          allowEmpty: true,
        );
        if (boardRes.error != null) {
          return gk.ToolResult.response(<String, dynamic>{
            'ok': false,
            'error': boardRes.error,
          });
        }
        final limit = ((input['limit'] as num?)?.toInt() ?? 15).clamp(1, 30);

        final posts = await forum.searchUserCachedPosts(
          userId,
          query: query,
          boardId: boardRes.boardId,
          role: role,
          limit: limit,
        );
        final items = _encodeMemberPostsWithCitations(
          posts,
          includeQuotes: true,
        );
        return gk.ToolResult.response(<String, dynamic>{
          'ok': true,
          'user_id': userId,
          'query': query,
          'count': items.length,
          'posts': items,
          'summary': items.isEmpty
              ? '该用户本地发言未命中「$query」'
              : '命中 ${items.length} 条含「$query」的本地发言',
          'artifacts': <String>[
            if (items.isNotEmpty) '「$query」(${items.length}条)',
          ],
        });
      },
    );
  }

  List<Map<String, dynamic>> _encodeMemberPostsWithCitations(
    List<AgentMemberCachedPost> posts, {
    required bool includeQuotes,
  }) {
    final items = <Map<String, dynamic>>[];
    for (final p in posts) {
      final dateStr = _ymd(p.postedAt.toLocal());
      final roleTag = switch (p.role) {
        'starterOp' => '主题首楼',
        'opReply' => '楼主自回',
        _ => '他帖回帖',
      };
      final quoteLine = (p.quotedExcerpt != null && p.quotedExcerpt!.isNotEmpty)
          ? '↪ ${p.quotedAuthor != null ? '@${p.quotedAuthor}：' : ''}${p.quotedExcerpt}'
          : '';
      final citeExcerpt = quoteLine.isNotEmpty
          ? '$quoteLine\n${_clipRunes(p.plainText, 220)}'
          : _clipRunes(p.plainText, 240);
      final meta = '${p.boardName} · $roleTag · $dateStr';
      final postCite = citations.registerMemberPost(
        postId: p.postId,
        threadId: p.threadId,
        threadTitle: p.threadTitle,
        floor: p.floor,
        excerpt: citeExcerpt,
        meta: meta,
      );
      final threadCite = citations.registerThread(
        threadId: p.threadId,
        title: p.threadTitle,
        excerpt: _clipRunes(p.plainText, 140),
        meta: p.boardName,
      );
      _threadAliases[_normalizeThreadAlias(threadCite.key)] = p.threadId;
      items.add(<String, dynamic>{
        'citation_key': '[${postCite.key}]',
        'thread_citation': '[${threadCite.key}]',
        'post_id': p.postId,
        'thread_id': p.threadId,
        'board': p.boardName,
        'thread_title': p.threadTitle,
        'floor': p.floor,
        'role': p.role,
        'date': dateStr,
        'chars': p.charCount,
        if (p.imageCount > 0) 'images': p.imageCount,
        if (includeQuotes && quoteLine.isNotEmpty) 'reply_to': quoteLine,
        'content': _clipRunes(p.plainText, 420),
      });
    }
    return items;
  }

  static List<String> _topActiveHours(List<int> hourlyCounts) {
    if (hourlyCounts.length != 24) return const <String>[];
    final indexed = <({int hour, int count})>[
      for (var h = 0; h < 24; h++)
        if (hourlyCounts[h] > 0) (hour: h, count: hourlyCounts[h]),
    ]..sort((a, b) => b.count.compareTo(a.count));
    return indexed
        .take(3)
        .map((e) => '${e.hour.toString().padLeft(2, '0')}:00 (${e.count})')
        .toList();
  }

  static String _ymd(DateTime dt) {
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  /// Smart floor sampling for long threads / large deltas:
  /// keeps OP + author updates + high-quote replies + latest 8 floors.
  static List<Post> _sampleHighlightPosts(
    List<Post> posts, {
    int maxFloors = 30,
  }) {
    if (posts.length <= maxFloors) return posts;
    final picked = <String, Post>{};
    final opAuthorId = posts.first.authorId;
    picked[posts.first.id] = posts.first;

    // Latest 8 floors
    for (final p in posts.skip(posts.length - 8)) {
      picked[p.id] = p;
    }
    // Author follow-ups
    for (final p in posts) {
      if (picked.length >= maxFloors) break;
      if (p.authorId == opAuthorId) picked[p.id] = p;
    }
    // Quote-heavy / substantial replies
    final remaining = posts.where((p) => !picked.containsKey(p.id)).toList()
      ..sort((a, b) {
        final aQuotes = a.content.blocks.whereType<QuoteBlock>().length;
        final bQuotes = b.content.blocks.whereType<QuoteBlock>().length;
        if (aQuotes != bQuotes) return bQuotes.compareTo(aQuotes);
        return b.content.plainText().length.compareTo(
          a.content.plainText().length,
        );
      });
    for (final p in remaining) {
      if (picked.length >= maxFloors) break;
      picked[p.id] = p;
    }
    final ordered = picked.values.toList()
      ..sort((a, b) => a.sortKey.compareTo(b.sortKey));
    return ordered;
  }
}

extension _CheckCancel on LlmCancelToken {
  void throwIfCancelled() {
    if (isCancelled) throw const LlmCancelledException();
  }
}

String _clipRunes(String text, int maxRunes) {
  final clean = text.replaceAll(RegExp(r'\s+'), ' ').trim();
  final runes = clean.runes.toList();
  if (runes.length <= maxRunes) return clean;
  return '${String.fromCharCodes(runes.take(maxRunes))}…';
}
