import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart' show RequestCancelledException;

import 'snapshot.dart';

enum RemoteOperation { board, thread, search, author, profile, locate }

typedef RemoteCall = ({
  RemoteOperation operation,
  String target,
  String detail,
  DateTime at,
});

/// The only forum transport in a trial. Never instantiate a live adapter.
final class SimulatedRemote
    implements SearchForumAdapter, UserProfileAdapter, BoardCatalogSource {
  SimulatedRemote(
    this.snapshot, {
    DateTime? at,
    this.profiles = const {},
    this.latency = Duration.zero,
  }) : _now = at?.toUtc() ?? snapshot.lastInstant {
    if (_now.isBefore(snapshot.from) || !_now.isBefore(snapshot.until)) {
      throw const FormatException('Start time outside snapshot window');
    }
  }

  @override
  final catalog = siteBoardCatalog('4d4y');
  @override
  String get siteId => catalog.siteId;
  @override
  String get displayName => 'Simulated 4D4Y';
  @override
  Set<ForumCapability> get capabilities => const {ForumCapability.search};

  final ForumSnapshot snapshot;
  final Map<String, UserProfile> profiles;
  final Duration latency;
  static const listSize = 75;

  /// Rows on one page of the forum's search results.
  static const searchSize = 50;

  /// Results past this page stay behind the search cooldown.
  int? searchPageLimit;
  DateTime _now;
  DateTime clock() => _now;
  late Map<String, SnapshotTopic> _topics = snapshot.at(_now);
  Map<String, SnapshotTopic> get topics => _topics;
  bool offline = false;
  bool _closed = false;
  final _calls = <RemoteCall>[];
  List<RemoteCall> get calls => List.unmodifiable(_calls);
  final _failures = <(RemoteOperation, String), ForumException>{};

  /// Apply the next version on the server only. The client must still sync.
  void advance(Duration duration) {
    if (duration.isNegative) throw ArgumentError.value(duration);
    _now = _now.add(duration);
    _topics = snapshot.at(_now);
  }

  /// Match by operation and entity, independently of other concurrent calls.
  void failNext(
    RemoteOperation operation,
    String target,
    ForumException error,
  ) {
    _failures[(operation, target)] = error;
  }

  Future<void> _request(
    RemoteOperation op,
    String target,
    String detail, [
    ForumCancellation? token,
  ]) async {
    if (_closed) throw StateError('Simulated forum is closed');
    if (token?.isCancelled == true) throw const RequestCancelledException();
    _calls.add((operation: op, target: target, detail: detail, at: _now));
    if (latency > Duration.zero) {
      await Future<void>.delayed(latency);
      if (token?.isCancelled == true) throw const RequestCancelledException();
    }
    if (offline) throw const NetworkException('模拟论坛离线');
    final failure = _failures.remove((op, target));
    if (failure != null) throw failure;
  }

  @override
  Future<ThreadPage> fetchThreadPage(
    String threadId,
    PageLocator at, {
    ForumCancellation? cancellation,
  }) async {
    await _request(RemoteOperation.thread, threadId, switch (at) {
      PageNumber(:final page) => 'page=$page',
      LastPage() => 'tail',
      ContainingPost(:final postId) => 'pid=$postId',
    }, cancellation);
    final topic = topics[threadId];
    if (topic == null) throw const ForbiddenException();
    final total = topic.pages.keys.last;
    final page = switch (at) {
      PageNumber(:final page) => page,
      LastPage() => total,
      ContainingPost(:final postId) => _postPage(topic, postId) ?? 0,
    };
    final posts = topic.pages[page];
    if (posts == null) throw const ForbiddenException('此页不在快照内');
    return ThreadPage(
      threadId: threadId,
      boardId: topic.summary.boardId,
      title: topic.summary.title,
      page: page,
      totalPages: total,
      posts: posts,
      typeLabel: topic.summary.typeLabel,
    );
  }

  int _pageCount(int count, [int size = listSize]) =>
      count == 0 ? 1 : (count + size - 1) ~/ size;
  int? _postPage(SnapshotTopic topic, String postId) {
    for (final page in topic.pages.entries) {
      if (page.value.any((p) => p.id == postId)) return page.key;
    }
    return null;
  }

  List<T> _slice<T>(List<T> rows, int page, [int size = listSize]) {
    if (page < 1 || page > _pageCount(rows.length, size)) {
      throw const ForbiddenException('模拟页不存在');
    }
    return rows.skip((page - 1) * size).take(size).toList(growable: false);
  }

  String? _next(int page, int count, [int size = listSize]) =>
      page < _pageCount(count, size) ? 'page=${page + 1}' : null;
  int _page(String? path) {
    if (path == null || path.isEmpty) return 1;
    final match = RegExp(r'^page=(\d+)$').firstMatch(path);
    if (match == null) throw const ParseException('模拟分页游标无效');
    return int.parse(match[1]!);
  }

  List<ThreadSummary> _list({
    bool stickyFirst = false,
    String? boardId,
    ThreadListSort sort = ThreadListSort.lastPost,
    Duration? age,
  }) {
    int rank(ThreadSummary t) => switch (sort) {
      ThreadListSort.replies => t.replyCount,
      ThreadListSort.views => t.viewCount,
      ThreadListSort.lastPost => t.lastPostAt.millisecondsSinceEpoch,
      ThreadListSort.dateline => t.createdDate.millisecondsSinceEpoch,
    };
    final rows = topics.values.map((t) => t.summary).where((t) {
      if (boardId != null && t.boardId != boardId) return false;
      final time = sort == ThreadListSort.dateline
          ? t.createdDate
          : t.lastPostAt;
      return age == null || !time.isBefore(_now.subtract(age));
    }).toList();
    rows.sort((a, b) {
      if (stickyFirst && a.isSticky != b.isSticky) return a.isSticky ? -1 : 1;
      final c = rank(b).compareTo(rank(a));
      return c == 0 ? a.id.compareTo(b.id) : c;
    });
    return rows;
  }

  @override
  Future<ThreadListPage> fetchThreadList(
    String boardId, {
    int page = 1,
    ThreadListMode mode = ThreadListMode.latest,
    ThreadListTimeQuery? timeQuery,
    ForumCancellation? cancellation,
    TransferProgressCallback? onProgress,
  }) async {
    final number = timeQuery?.page ?? page;
    final sort =
        timeQuery?.sort ??
        (mode == ThreadListMode.hot
            ? ThreadListSort.replies
            : ThreadListSort.lastPost);
    await _request(
      RemoteOperation.board,
      boardId,
      '${mode.name}/${sort.name}/$number/${timeQuery?.filterSeconds ?? 0}',
      cancellation,
    );
    if (!catalog.boards.any((b) => b.id == boardId)) {
      throw const ForbiddenException();
    }
    final rows = _list(
      boardId: boardId,
      stickyFirst: mode == ThreadListMode.latest && timeQuery == null,
      sort: sort,
      age: timeQuery == null
          ? null
          : Duration(seconds: timeQuery.filterSeconds),
    );
    if (mode == ThreadListMode.digest) rows.removeWhere((t) => !t.isDigest);
    return ThreadListPage(
      boardId: boardId,
      page: number,
      totalPages: _pageCount(rows.length),
      mode: mode,
      threads: _slice(rows, number),
    );
  }

  @override
  Future<ForumSearchPage> searchThreads(
    ForumSearchQuery query, {
    ForumCancellation? cancellation,
  }) async {
    final page = _page(query.pagePath);
    await _request(
      RemoteOperation.search,
      query.keyword,
      '${query.searchType.name}/${query.boardId ?? "all"}/$page/days=${query.days}',
      cancellation,
    );
    if (page > (searchPageLimit ?? page)) {
      throw const RateLimitedException('模拟搜索冷却', Duration(seconds: 30));
    }
    // As on the forum, every word separated by a space has to match.
    final words = query.keyword.trim().toLowerCase().split(RegExp(r'\s+'));
    bool matches(String text) {
      final lower = text.toLowerCase();
      return words.every(lower.contains);
    }

    final rows =
        _list(
          boardId: query.boardId,
          sort: query.sort,
          age: query.days > 0 ? Duration(days: query.days) : null,
        )..removeWhere(
          (t) =>
              (query.filter == ForumSearchFilter.digest && !t.isDigest) ||
              (query.filter == ForumSearchFilter.top && !t.isSticky),
        );
    if (query.searchType == ForumSearchType.fulltext) {
      // Like gotopost.php cards, a hit need not expose the tid or floor.
      final hits = <ForumSearchPostHit>[];
      for (final t in rows) {
        for (final post in topics[t.id]!.posts) {
          if (post.isDeleted ||
              query.authorName != null && post.authorName != query.authorName) {
            continue;
          }
          final body = post.content.plainText();
          if (!matches(body)) continue;
          hits.add(
            ForumSearchPostHit(
              postId: post.id,
              title: t.title,
              snippet: body,
              boardId: t.boardId,
              boardName: catalog.label(t.boardId),
              authorName: post.authorName,
              authorId: post.authorId,
              replyCount: t.replyCount,
              viewCount: t.viewCount,
              lastPostAt: t.lastPostAt,
            ),
          );
        }
      }
      // The live page lists newest posts first, across threads.
      hits.sort((a, b) => int.parse(b.postId).compareTo(int.parse(a.postId)));
      return ForumSearchPage(
        searchType: query.searchType,
        items: const [],
        postHits: _slice(hits, page, searchSize),
        totalCount: hits.length,
        nextPagePath: _next(page, hits.length, searchSize),
      );
    }
    rows.removeWhere(
      (t) =>
          !matches(t.title) ||
          (query.authorName != null && t.authorName != query.authorName),
    );
    return ForumSearchPage(
      items: _slice(rows, page, searchSize),
      totalCount: rows.length,
      nextPagePath: _next(page, rows.length, searchSize),
    );
  }

  @override
  Future<({String threadId, int? page})?> resolvePostLocation(
    String postId, {
    ForumCancellation? cancellation,
  }) async {
    await _request(RemoteOperation.locate, postId, '', cancellation);
    for (final t in topics.values) {
      final page = _postPage(t, postId);
      if (page != null) return (threadId: t.summary.id, page: page);
    }
    return null;
  }

  @override
  Future<UserThreadsPage> fetchUserThreads(
    String userId, {
    String? pagePath,
    ForumCancellation? cancellation,
  }) async {
    final page = _page(pagePath);
    await _request(RemoteOperation.author, userId, 'page=$page', cancellation);
    final rows = _list()..removeWhere((t) => t.authorId != userId);
    return UserThreadsPage(
      userId: userId,
      page: page,
      totalPages: _pageCount(rows.length),
      totalCount: rows.length,
      nextPagePath: _next(page, rows.length),
      items: [
        for (final t in _slice(rows, page))
          UserThreadItem(
            threadId: t.id,
            title: t.title,
            boardId: t.boardId,
            boardName: catalog.label(t.boardId),
            authorId: userId,
            authorName: t.authorName,
            createdDate: t.createdDate,
            replyCount: t.replyCount,
            viewCount: t.viewCount,
            lastPostAt: t.lastPostAt,
            lastPosterName: t.lastPosterName,
            tradeSignal: t.tradeSignal,
          ),
      ],
    );
  }

  @override
  Future<UserProfile> fetchUserProfile(String userId) async {
    await _request(RemoteOperation.profile, userId, '');
    if (profiles[userId] case final UserProfile profile) return profile;
    throw const ForbiddenException('未采集用户资料');
  }

  @override
  Future<List<Board>> fetchBoards() async => catalog.roots;
  @override
  Uri threadWebUri(String threadId, {String? postId}) => Uri.https(
    'offline.invalid',
    '/forum/viewthread.php',
    {'tid': threadId, 'pid': ?postId},
  );
  @override
  Uri userProfileWebUri(String userId) =>
      Uri.https('offline.invalid', '/forum/space.php', {'uid': userId});
  @override
  Uri? avatarUri(String userId) => null;
  @override
  Future<Session> login(LoginRequest request) =>
      throw UnsupportedError('模拟论坛无需登录');
  @override
  Future<Session?> restoreSession() async => null;
  @override
  Stream<SessionState> get sessionChanges => const Stream.empty();
  @override
  Future<void> logout() async {}
  @override
  Future<void> close() async {
    _closed = true;
  }
}
