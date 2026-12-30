import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:isolate';

import 'package:ai_core/ai_core.dart'
    show
        ThreadGistInput,
        ReaderMemoryEdits,
        SerendipityRead,
        CatchupWindow,
        CatchupCacheStats,
        kCatchupSnapshotLookback,
        dayWindowMsForDateKey,
        isNewCatchupThread;
import 'package:drift/drift.dart';
import 'package:forum_core/forum_core.dart';

import 'database.dart';
import 'ai_stores.dart';
import 'page_reconciler.dart';
import 'profile_stats_store.dart';
import 'reparser.dart';
import 'request_scheduler.dart';
import 'memory_cache.dart';
import 'single_flight.dart';
import 'revalidation_policy.dart';

/// Only the issuing repository can construct an undo receipt.
final class PeekReadReceipt {
  PeekReadReceipt._(this.before, this.dayBefore, this.after, this.dayAfter);
  final ReadStateRow? before;
  final DailyReadLogRow? dayBefore;
  final ReadStateRow after;
  final DailyReadLogRow dayAfter;
  String get threadId => after.threadId;
  bool _restored = false;
}

final class ReadProgress {
  const ReadProgress({
    required this.siteId,
    required this.threadId,
    required this.lastOpenedAt,
    this.lastReadPostId,
    this.lastReadSortKey,
    this.lastReadReplyCount,
    this.lastTailPage,
    this.lastTailPostId,
    this.origin = ReadOrigin.feed,
    this.readVersion = 0,
    this.markedUnread = false,
  });

  final String siteId;
  final String threadId;
  final String? lastReadPostId;
  final int? lastReadSortKey;
  final DateTime lastOpenedAt;
  final int? lastReadReplyCount;

  // Thread extent at the last read, independent of the visible floor.
  final int? lastTailPage;
  final String? lastTailPostId;
  final ReadOrigin origin;
  final int readVersion;
  final bool markedUnread;

  bool caughtUpAt(int lastMs) =>
      !markedUnread && lastOpenedAt.millisecondsSinceEpoch >= lastMs;

  factory ReadProgress._fromRow(ReadStateRow row) => ReadProgress(
    siteId: row.siteId,
    threadId: row.threadId,
    lastReadPostId: row.lastReadPostId,
    lastReadSortKey: row.lastReadSortKey,
    lastOpenedAt: DateTime.fromMillisecondsSinceEpoch(
      row.lastOpenedAtMs,
      isUtc: true,
    ),
    lastReadReplyCount: row.lastReadReplyCount,
    lastTailPage: row.lastTailPage,
    lastTailPostId: row.lastTailPostId,
    origin: ReadOrigin.fromWire(row.origin),
    readVersion: row.readVersion,
    markedUnread: row.markedUnread,
  );

  // A read-time hint only. 4D4Y counts replies without the original post,
  // so 49 replies still fit on page 1 and 50 start page 2.
  int? get _replyStartPage {
    final saved = lastTailPage;
    if (saved != null && saved > 0) return saved;
    final replies = lastReadReplyCount;
    if (replies == null || replies < 0) return null;
    const postsPerPage = 50;
    return replies ~/ postsPerPage + 1;
  }

  bool isNewReply(Post post) =>
      !post.isDeleted && post.floor != 1 && post.postedAt.isAfter(lastOpenedAt);
}

final class RecentReadEntry {
  const RecentReadEntry({
    required this.threadId,
    required this.boardId,
    required this.title,
    required this.authorName,
    required this.lastOpenedAt,
    this.lastReadPostId,
    this.replyCount = 0,
  });

  final String threadId;
  final String boardId;
  final String title;
  final String authorName;
  final DateTime lastOpenedAt;
  final String? lastReadPostId;
  final int replyCount;
}

final class ThreadStatPoint {
  const ThreadStatPoint({
    required this.threadId,
    required this.timestamp,
    required this.replyCount,
    required this.viewCount,
  });

  final String threadId;
  final DateTime timestamp;
  final int replyCount;
  final int viewCount;
}

/// Velocity-annotated thread entry returned by [ForumRepository.loadBoardDelta].
final class SurgingThreadEntry {
  const SurgingThreadEntry({
    required this.thread,
    required this.repliesPerHour,
    required this.measured,
  });

  final ThreadSummary thread;
  final double repliesPerHour;
  final bool measured;
}

/// Previously read thread with significant new replies since last read.
final class UpdatedReadThreadEntry {
  const UpdatedReadThreadEntry({
    required this.thread,
    required this.deltaReplies,
    this.lastReadPostId,
  });

  final ThreadSummary thread;
  final int deltaReplies;
  final String? lastReadPostId;
}

/// Structured board delta computed locally against a watermark timestamp.
final class BoardDeltaSnapshot {
  const BoardDeltaSnapshot({
    required this.newThreads,
    required this.surgingThreads,
    required this.updatedReadThreads,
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
  final List<SurgingThreadEntry> surgingThreads;
  final List<UpdatedReadThreadEntry> updatedReadThreads;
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

/// Pure-local memory hit across AI summaries, living artifacts, and reading logs.
final class LocalMemoryHit {
  const LocalMemoryHit({
    required this.sourceType,
    required this.title,
    required this.dateKey,
    required this.snippet,
    this.threadId,
    this.artifactId,
  });

  /// One of `'summary'`, `'artifact'`, `'footprint'`.
  final String sourceType;
  final String title;
  final String dateKey;
  final String snippet;
  final String? threadId;
  final String? artifactId;
}

/// Pure-local cached snapshot for an internal thread link card (zero network I/O).
final class CachedThreadLinkMeta {
  const CachedThreadLinkMeta({
    required this.threadId,
    required this.title,
    required this.boardId,
    required this.authorName,
    required this.replyCount,
    this.opExcerpt,
    this.lastReadPostId,
    this.lastReadFloor,
  });

  final String threadId;
  final String title;
  final String boardId;
  final String authorName;
  final int replyCount;
  final String? opExcerpt;
  final String? lastReadPostId;
  final int? lastReadFloor;
}

typedef _CachedList = ({ThreadListPage page, DateTime? fetchedAt});

/// A single navigation from login to the feed. No process-wide response cache:
/// a later visit, manual refresh or another account cannot replay this pair.
final class ForumEntry {
  ForumEntry._(
    this._repo,
    this._preferred,
    Future<_CachedList?> local,
    this._remote,
  ) {
    // Both the login route and the feed consume this future. A failed cache
    // read must not prevent the feed from taking the authenticated response.
    _local = local.onError((_, _) => null).then((value) => _ready = value);
    _remote.ignore();
  }

  final ForumRepository _repo;
  final String _preferred;
  final Future<RestoredEntry?> _remote;
  late final Future<_CachedList?> _local;
  _CachedList? _ready;
  bool _used = false;

  Future<Session?> get session async => (await _remote)?.session;
  Future<String?> get cachedBoard async => (await _local)?.page.boardId;

  /// The feed can paint this synchronously when disk won the race.
  ThreadListPage? readyPage(String boardId) =>
      _ready?.page.boardId == boardId ? _ready?.page : null;

  bool _claim(ForumRepository repo, String boardId) {
    if (_used || !identical(_repo, repo)) return false;
    if (_preferred != boardId && readyPage(boardId) == null) return false;
    _used = true;
    return true;
  }

  Future<_CachedList?> _cachedFor(String boardId) async {
    final cached = await _local;
    return cached?.page.boardId == boardId ? cached : null;
  }

  Future<ThreadListPage?> _networkPage() async {
    final restored = await _remote;
    if (restored == null) throw const AuthRequiredException();
    final page = restored.page;
    if (page == null ||
        page.boardId != _preferred ||
        page.page != 1 ||
        page.mode != ThreadListMode.latest) {
      return null;
    }
    return page;
  }
}

/// Local-first SWR + Drift-reactive repository for threads, posts, read states, and snapshots.
class ForumRepository {
  ForumRepository({
    required this.adapter,
    required this.db,
    required this.scheduler,
    BoardCatalog? catalog,
    this.tradeEnabled,
    this.reparser,
    this.policy = const RevalidationPolicy(),
    this.backgroundDecodeThreshold = 300,
    DateTime Function()? clock,
  }) : catalog =
           catalog ??
           (adapter is BoardCatalogSource
               ? (adapter as BoardCatalogSource).catalog
               : siteBoardCatalog(adapter.siteId)),
       _clock = clock ?? _defaultClock;
  final BoardCatalog catalog;
  final bool Function()? tradeEnabled;
  Future<void> Function()? persistCatalog;
  Future<void> _registerBoards(ThreadListPage page) async {
    // The adapter may already have registered this response.
    if (page.subforums.isEmpty) return;
    catalog.register(page.subforums);
    await persistCatalog?.call();
  }

  /// Page used to complete an anti-bot challenge in an embedded browser.
  Uri get challengeWebUri {
    final source = adapter;
    if (source is ChallengeBrowserAdapter) {
      return (source as ChallengeBrowserAdapter).challengeWebUri;
    }
    return Uri.parse('https://www.4d4y.com/forum/');
  }

  /// Imports anti-bot clearance cookies obtained from the embedded browser.
  Future<void> importChallengeCookies(Map<String, String> cookies) async {
    final source = adapter;
    if (source is ChallengeBrowserAdapter) {
      await (source as ChallengeBrowserAdapter).importChallengeCookies(cookies);
    }
  }

  /// Reads login page metadata (formhash and security question options).
  Future<LoginForm> fetchLoginForm() async {
    final source = adapter;
    if (source is LoginFormAdapter) {
      return (source as LoginFormAdapter).fetchLoginForm();
    }
    return const LoginForm();
  }

  /// Never retry the credentials POST as part of a scheduled read.
  Future<({Session session, ForumEntry? entry})> login(
    LoginRequest request,
    String boardId,
  ) async {
    final source = adapter;
    if (source is! EntryForumAdapter) {
      return (session: await source.login(request), entry: null);
    }
    final result = await source.loginWithPage(request, boardId);
    final entry = ForumEntry._(
      this,
      boardId,
      _readCachedThreadList(boardId, 1),
      Future.value(result),
    );
    return (session: result.session, entry: entry);
  }

  ForumEntry openEntry(String preferred, {Set<String>? allowedRootIds}) {
    final local = _readEntry(preferred, allowedRootIds);
    final source = adapter;
    final remote = scheduler.schedule<RestoredEntry?>(() async {
      if (source is EntryForumAdapter) {
        return source.restoreSessionWithPage(preferred);
      }
      final session = await source.restoreSession();
      return session == null ? null : (session: session, page: null);
    });
    return ForumEntry._(this, preferred, local, remote);
  }

  Future<String?> cachedEntryBoard(
    String preferred, {
    Set<String>? allowedRootIds,
  }) async => (await _readEntry(preferred, allowedRootIds))?.page.boardId;

  Future<_CachedList?> _readEntry(
    String preferred,
    Set<String>? allowedRootIds,
  ) async {
    bool isAllowed(String boardId) =>
        allowedRootIds == null ||
        allowedRootIds.isEmpty ||
        allowedRootIds.contains(catalog.rootOf(boardId));

    if (isAllowed(preferred)) {
      final cached = await _readCachedThreadList(preferred, 1);
      if (cached != null) return cached;
    }
    // Project IDs only. Fetching JSON for every hidden board can be expensive.
    final snapshots = db.boardListPageTable;
    final meta = db.threadMetaTable;
    final seen = {preferred};
    for (final (query, site, board, page, time) in [
      (
        db.selectOnly(snapshots),
        snapshots.siteId,
        snapshots.boardId,
        snapshots.page,
        snapshots.fetchedAtMs,
      ),
      (
        db.selectOnly(meta),
        meta.siteId,
        meta.boardId,
        meta.listPage,
        meta.listFetchedAtMs,
      ),
    ]) {
      final latest = time.max();
      query
        ..addColumns([board, latest])
        ..where(site.equals(siteId) & page.equals(1))
        ..groupBy([board])
        ..orderBy([OrderingTerm.desc(latest)]);
      for (final row in await query.get()) {
        final id = row.read(board)!;
        if (!seen.add(id) || !isAllowed(id)) continue;
        final cached = await _readCachedThreadList(id, 1);
        if (cached != null) return cached;
      }
    }
    return null;
  }

  static DateTime _defaultClock() => DateTime.now().toUtc();

  final ForumAdapter adapter;
  final DejavuDatabase db;
  final RequestScheduler scheduler;
  final RawHtmlReparser? reparser;
  final RevalidationPolicy policy;

  /// Overview reads ([loadCachedThreadOutline]) of at least this many floors
  /// decode content in a background isolate. Smaller reads decode inline,
  /// where an isolate hop would cost more than it saves.
  final int backgroundDecodeThreshold;
  final DateTime Function() _clock;

  final Map<String, int> _listWriteGeneration = <String, int>{};

  /// One network request per thread page locator, shared by the reader,
  /// prefetcher, AI tasks and previews.
  final SingleFlight<String, ThreadPage> _threadPageFlights =
      SingleFlight<String, ThreadPage>();
  int _threadPageDispatchSeq = 0;

  /// Highest dispatch sequence committed per thread and *returned* page
  /// number while flights overlap. Keyed by the physical page, so `LastPage`
  /// and `PageNumber(n)` responses for the same page are ordered together and
  /// a superseded older response never overwrites a newer one.
  final Map<String, Map<int, int>> _threadPageCommittedSeq =
      <String, Map<int, int>>{};
  final Map<String, int> _threadPageActiveFlights = <String, int>{};

  /// Last server page count seen per thread (responses and meta reads).
  /// Only steers request sharing between `LastPage` and `PageNumber(n)`;
  /// every shared response is checked before it is accepted.
  final LinkedHashMap<String, int> _knownTotalPages =
      LinkedHashMap<String, int>();
  static const int _knownTotalPagesLimit = 512;

  void _rememberTotalPages(String threadId, int? totalPages) {
    if (totalPages == null || totalPages < 1) return;
    _knownTotalPages
      ..remove(threadId)
      ..[threadId] = totalPages;
    while (_knownTotalPages.length > _knownTotalPagesLimit) {
      _knownTotalPages.remove(_knownTotalPages.keys.first);
    }
  }

  /// Board list fetches shared by the feed, SWR revalidation, the latest
  /// check, velocity sampling and AI sync. Each caller keeps its own write
  /// policy (`updateListCache`, generation guard) on the shared response.
  final SingleFlight<String, ThreadListPage> _threadListFlights =
      SingleFlight<String, ThreadListPage>();

  final SingleFlight<String, UserThreadsPage> _memberTopicFlights =
      SingleFlight<String, UserThreadsPage>();

  static String _threadListKey(String boardId, ThreadListMode mode, int page) =>
      'list:$boardId:${mode.name}:$page';

  /// Raises a queued board list request (typically speculative pagination)
  /// to user priority once the reader is visibly waiting for it. Sends
  /// nothing new and adds no write. Returns whether a request was found.
  bool promoteThreadListRequest(
    String boardId, {
    required int page,
    ThreadListMode mode = ThreadListMode.latest,
  }) => _threadListFlights.promote(_threadListKey(boardId, mode, page));

  /// Remote search is flood-controlled by the forum. Identical queries within
  /// the TTL reuse the last successful page.
  late final ExpiringMemoryCache<String, ForumSearchPage> _remoteSearchCache =
      ExpiringMemoryCache<String, ForumSearchPage>(
        ttl: const Duration(minutes: 3),
        clock: _clock,
        maxEntries: 32,
      );
  final SingleFlight<String, ForumSearchPage> _remoteSearchFlights =
      SingleFlight<String, ForumSearchPage>();

  /// A post never moves to another thread, so a resolved location is kept.
  late final ExpiringMemoryCache<String, ({String threadId, int? page})?>
  _postLocationCache =
      ExpiringMemoryCache<String, ({String threadId, int? page})?>(
        ttl: const Duration(hours: 6),
        clock: _clock,
        maxEntries: 256,
      );
  final SingleFlight<String, ({String threadId, int? page})?>
  _postLocationFlights =
      SingleFlight<String, ({String threadId, int? page})?>();

  /// Runs one scheduled network call per [key] through [flights].
  ///
  /// The scheduled task carries the flight's shared cancellation and priority
  /// promotion; [scope] only releases this caller while the task is queued.
  Future<V> _coalesce<V>(
    SingleFlight<String, V> flights,
    String key,
    Future<V> Function(ForumCancellation cancellation) fetch, {
    RequestPriority priority = RequestPriority.user,
    String? scope,
    ForumCancellation? cancellation,
    bool joinDispatched = true,
    Future<V> Function(Future<V> response, FlightContext flight)? within,
    Future<V?> Function()? reuse,
  }) => flights.run(
    key,
    (flight) async {
      if (reuse != null) {
        // Already dispatched by openEntry. Forced callers must take a new flight.
        flight.markDispatched();
        final value = await reuse();
        if (value != null) return value;
      }
      final response = scheduler.schedule(
        () {
          flight.markDispatched();
          return fetch(flight.cancellation);
        },
        // Scope only retires callers. The shared task outlives one scope.
        priority: priority,
        cancellation: flight.cancellation,
        promotion: flight.promotion,
      );
      return within == null ? response : within(response, flight);
    },
    priority: priority,
    cancellation: cancellation,
    queuedCancellation: scope == null ? null : scheduler.scopeSignal(scope),
    joinDispatched: joinDispatched,
  );

  /// Whether a network request for this page is queued or running.
  bool isThreadPageInFlight(String threadId, PageLocator locator) =>
      _threadPageFlights.isInFlight(_threadPageKey(threadId, locator));

  String get siteId => adapter.siteId;

  /// Current UTC timestamp according to the repository's configured clock.
  DateTime get now => _clock();

  Future<bool> hasCachedThreadList(String boardId) async {
    final snapshots = db.boardListPageTable;
    final meta = db.threadMetaTable;
    for (final (query, site, board, page) in [
      (
        db.selectOnly(snapshots),
        snapshots.siteId,
        snapshots.boardId,
        snapshots.page,
      ),
      (db.selectOnly(meta), meta.siteId, meta.boardId, meta.listPage),
    ]) {
      query
        ..addColumns([board])
        ..where(site.equals(siteId) & board.equals(boardId) & page.equals(1))
        ..limit(1);
      if (await query.getSingleOrNull() != null) return true;
    }
    return false;
  }

  /// The cache contains only ordered pages actually returned by member search.
  Future<({List<UserThreadsPage> pages, bool fresh})> cachedMemberTopics(
    String userId,
  ) async {
    final rows =
        await (db.select(db.memberTopicPageTable)
              ..where((t) => t.siteId.equals(siteId) & t.userId.equals(userId))
              ..orderBy([(t) => OrderingTerm.asc(t.page)]))
            .get();
    final pages = <UserThreadsPage>[];
    for (final row in rows) {
      if (row.page != pages.length + 1) break;
      pages.add(
        UserThreadsPage.fromJson(
          jsonDecode(row.resultJson) as Map<String, Object?>,
        ),
      );
    }
    final fresh =
        rows.isNotEmpty &&
        _clock().difference(
              DateTime.fromMillisecondsSinceEpoch(
                rows.first.fetchedAtMs,
                isUtc: true,
              ),
            ) <=
            policy.listFirstPageTtl;
    return (pages: pages, fresh: fresh);
  }

  final _conversations = SingleFlight<String, InboxPage<ConversationSummary>>();
  final _notices = SingleFlight<String, InboxPage<ThreadNotice>>();
  final _systemNotices = SingleFlight<String, SystemNoticePage>();
  final _messages = SingleFlight<String, PrivateConversation>();
  InboxForumAdapter get _inbox => adapter as InboxForumAdapter;

  Future<InboxPage<ConversationSummary>> loadConversations(
    String owner, {
    int page = 1,
    ForumCancellation? cancellation,
    bool refresh = false,
  }) => _coalesce(
    _conversations,
    '$owner:$page',
    (shared) =>
        _inbox.fetchConversations(owner, page: page, cancellation: shared),
    cancellation: cancellation,
    joinDispatched: !refresh,
  );

  Future<InboxPage<ThreadNotice>> loadCachedThreadNotices(
    String owner, {
    ThreadNotice? after,
    int limit = 50,
  }) async {
    final query = db.select(db.threadNoticeTable)
      ..where((t) {
        final account = t.siteId.equals(siteId) & t.owner.equals(owner);
        if (after == null) return account;
        final time = after.postedAtMs ?? 0;
        return account &
            (t.sortKey.isSmallerThanValue(time) |
                (t.sortKey.equals(time) &
                    t.noticeKey.isSmallerThanValue(after.noticeKey)));
      })
      ..orderBy([
        (t) => OrderingTerm.desc(t.sortKey),
        (t) => OrderingTerm.desc(t.noticeKey),
      ])
      ..limit(limit + 1);
    final rows = await query.get();
    return (
      items: [
        for (final row in rows.take(limit))
          (
            threadId: row.threadId,
            postId: row.postId,
            title: row.title,
            author: row.author,
            time: row.timeLabel,
            postedAtMs: row.sortKey == 0 ? null : row.sortKey,
            isNew: row.isNew,
          ),
      ],
      hasMore: rows.length > limit,
    );
  }

  Future<int> unreadNoticeCount(String owner) async {
    final t = db.threadNoticeTable;
    final count = t.noticeKey.count();
    final query = db.selectOnly(t)
      ..addColumns([count])
      ..where(t.siteId.equals(siteId) & t.owner.equals(owner) & t.isNew);
    return (await query.getSingle()).read(count) ?? 0;
  }

  /// Opening the reader is the only acknowledgement. A menu count alone
  /// cannot identify which thread changed. Reconcile those visits when the
  /// user explicitly fetches the list, without consuming it speculatively.
  Future<int> acknowledgeThreadNotices(
    String owner,
    String threadId, {
    required bool pendingHint,
  }) => db.transaction(() async {
    if (pendingHint) {
      await db
          .into(db.pendingNoticeVisitTable)
          .insertOnConflictUpdate(
            PendingNoticeVisit(
              siteId: siteId,
              owner: owner,
              threadId: threadId,
              openedAtMs: now.millisecondsSinceEpoch,
            ),
          );
    }
    await (db.update(db.threadNoticeTable)..where(
          (t) =>
              t.siteId.equals(siteId) &
              t.owner.equals(owner) &
              t.isNew &
              t.threadId.equals(threadId),
        ))
        .write(const ThreadNoticeTableCompanion(isNew: Value(false)));
    return unreadNoticeCount(owner);
  });

  Future<List<ThreadNotice>> saveThreadNotices(
    String owner,
    List<ThreadNotice> items, {
    bool lastPage = false,
  }) => db.transaction(() async {
    final existing = <String, bool>{};
    final opened = <String, int>{};
    final duplicates = {for (final i in items) ?i.duplicateKey};
    if (items.isNotEmpty) {
      final t = db.threadNoticeTable;
      final query = db.selectOnly(t)
        ..addColumns([t.noticeKey, t.isNew])
        ..where(
          t.siteId.equals(siteId) &
              t.owner.equals(owner) &
              t.noticeKey.isIn([
                ...items.map((i) => i.noticeKey),
                ...duplicates,
              ]),
        );
      for (final row in await query.get()) {
        existing[row.read(t.noticeKey)!] = row.read(t.isNew)!;
      }
      final visits = db.select(db.pendingNoticeVisitTable)
        ..where(
          (v) =>
              v.siteId.equals(siteId) &
              v.owner.equals(owner) &
              v.threadId.isIn(items.map((i) => i.threadId)),
        );
      for (final v in await visits.get()) {
        opened[v.threadId] = v.openedAtMs;
      }
    }
    final merged = <ThreadNotice>[];
    for (final item in items) {
      final visit = opened[item.threadId];
      final time = item.postedAtMs;
      final alreadyOpened = visit != null && time != null && time <= visit;
      // NEW seeds an unseen identity exactly once. Repeated server rows
      // can neither clear an unread item nor resurrect a read one.
      final known = existing.putIfAbsent(
        item.noticeKey,
        () => item.isNew && !alreadyOpened,
      );
      // The duplicate held the NEW flag, its pid twin never did.
      final fresh = known || (existing[item.duplicateKey] ?? false);
      merged.add(item.withNew(fresh));
    }
    if (merged.isNotEmpty) {
      if (duplicates.any(existing.containsKey)) {
        await (db.delete(db.threadNoticeTable)..where(
              (t) =>
                  t.siteId.equals(siteId) &
                  t.owner.equals(owner) &
                  t.noticeKey.isIn(duplicates),
            ))
            .go();
      }
      await db.batch((batch) {
        batch.insertAllOnConflictUpdate(db.threadNoticeTable, [
          for (final item in merged)
            ThreadNoticeRow(
              siteId: siteId,
              owner: owner,
              noticeKey: item.noticeKey,
              threadId: item.threadId,
              postId: item.postId,
              title: item.title,
              author: item.author,
              timeLabel: item.time,
              sortKey: item.postedAtMs ?? 0,
              isNew: item.isNew,
            ),
        ]);
      });
    }
    if (lastPage) {
      await (db.delete(
        db.pendingNoticeVisitTable,
      )..where((v) => v.siteId.equals(siteId) & v.owner.equals(owner))).go();
    }
    return merged;
  });

  Future<InboxPage<ThreadNotice>> loadThreadNotices(
    String owner, {
    int page = 1,
    ForumCancellation? cancellation,
    bool refresh = false,
  }) => _coalesce(
    _notices,
    '$owner:$page',
    (shared) =>
        _inbox.fetchThreadNotices(owner, page: page, cancellation: shared),
    cancellation: cancellation,
    joinDispatched: !refresh,
  );

  Future<SystemNoticePage> loadSystemNotices(
    String owner, {
    int page = 1,
    ForumCancellation? cancellation,
    bool refresh = false,
  }) => _coalesce(
    _systemNotices,
    '$owner:$page',
    (shared) =>
        _inbox.fetchSystemNotices(owner, page: page, cancellation: shared),
    cancellation: cancellation,
    joinDispatched: !refresh,
  );

  Future<PrivateConversation> loadConversation(
    String owner,
    String uid, {
    int page = 1,
    ForumCancellation? cancellation,
    bool refresh = false,
  }) => _coalesce(
    _messages,
    '$owner:$uid:$page',
    (shared) =>
        _inbox.fetchConversation(owner, uid, page: page, cancellation: shared),
    cancellation: cancellation,
    joinDispatched: !refresh,
  );

  Future<PrivateMessage> sendPrivateMessage(
    PrivateReplyTarget target,
    String markdown, {
    ForumCancellation? cancellation,
  }) => scheduler.schedule(() async {
    try {
      return await _inbox.sendPrivateMessage(
        target,
        markdown,
        cancellation: cancellation,
      );
    } on RateLimitedException {
      // A write can have reached the server. Never replay it in the scheduler.
      throw const NetworkException('发送受限，请核对会话');
    }
  }, cancellation: cancellation);

  Future<UserThreadsPage> refreshMemberTopics(
    String userId, {
    required int page,
    String? path,
    bool restart = false,
    String? scope,
    ForumCancellation? cancellation,
  }) async {
    final source = adapter;
    if (source is! UserProfileAdapter) {
      throw UnsupportedError('Member topics are unavailable');
    }
    final key = 'member:$userId';
    final generation = page == 1
        ? (_listWriteGeneration[key] ?? 0) + 1
        : _listWriteGeneration[key] ?? 0;
    if (page == 1) _listWriteGeneration[key] = generation;
    // The feed's member view and AI tools can ask for the same result page.
    final result = await _coalesce(
      _memberTopicFlights,
      'member:$userId:$page:${path ?? ''}',
      (shared) =>
          source.fetchUserThreads(userId, pagePath: path, cancellation: shared),
      cancellation: cancellation,
      scope: scope,
      joinDispatched: !restart,
    );
    await db.transaction(() async {
      if ((_listWriteGeneration[key] ?? 0) != generation) return;
      final table = db.memberTopicPageTable;
      if (page == 1) {
        final old =
            await (db.select(table)..where(
                  (t) =>
                      t.siteId.equals(siteId) &
                      t.userId.equals(userId) &
                      t.page.equals(1),
                ))
                .getSingleOrNull();
        if (restart ||
            old == null ||
            !result.hasSameMembership(
              UserThreadsPage.fromJson(
                jsonDecode(old.resultJson) as Map<String, Object?>,
              ),
            )) {
          await (db.delete(table)..where(
                (t) =>
                    t.siteId.equals(siteId) &
                    t.userId.equals(userId) &
                    t.page.isBiggerThanValue(1),
              ))
              .go();
        }
      } else {
        final previous =
            await (db.select(table)..where(
                  (t) =>
                      t.siteId.equals(siteId) &
                      t.userId.equals(userId) &
                      t.page.equals(page - 1),
                ))
                .getSingleOrNull();
        if (previous == null ||
            (jsonDecode(previous.resultJson)
                    as Map<String, Object?>)['nextPagePath'] !=
                path) {
          return;
        }
      }
      await db
          .into(table)
          .insertOnConflictUpdate(
            MemberTopicPageTableCompanion.insert(
              siteId: siteId,
              userId: userId,
              page: page,
              resultJson: jsonEncode(result.toJson()),
              fetchedAtMs: _clock().millisecondsSinceEpoch,
            ),
          );
    });
    return result;
  }

  /// SWR stream for a board's thread list page.
  /// - `latest`: yields cached page immediately (if present), then revalidates per TTL.
  /// - `hot` / `digest`: network-only, never writes into default list cache.
  Stream<ThreadListPage> watchThreadList(
    String boardId, {
    int page = 1,
    ThreadListMode mode = ThreadListMode.latest,
    bool force = false,
    String? scope,
    TransferProgressCallback? onProgress,
    bool deferRevalidationCommit = false,
    ForumEntry? entry,
  }) async* {
    if (mode != ThreadListMode.latest) {
      yield await refreshThreadList(
        boardId,
        page: page,
        mode: mode,
        scope: scope,
        onProgress: onProgress,
      );
      return;
    }

    final startup =
        !force && page == 1 && entry != null && entry._claim(this, boardId)
        ? entry
        : null;
    final cached = startup == null
        ? await _readCachedThreadList(boardId, page)
        : await startup._cachedFor(boardId);
    final reuse =
        startup != null &&
            startup._preferred == boardId &&
            adapter is EntryForumAdapter
        ? startup._networkPage
        : null;
    if (cached != null) {
      yield cached.page;
    }

    final shouldFetch = policy.shouldRevalidateListPage(
      page: page,
      cachedAt: cached?.fetchedAt,
      now: _clock(),
      force: force,
      missingSubforumNavigation:
          page == 1 && (cached?.page.subforums.isEmpty ?? true),
    );
    if (!shouldFetch && reuse == null) return;

    final isRevalidation = cached != null;
    final updateListCache =
        force || !isRevalidation || !deferRevalidationCommit;
    final fresh = await ForumRequestContext.run(
      () => _refreshThreadList(
        boardId,
        reuse: reuse,
        page: page,
        mode: mode,
        scope: scope,
        onProgress: onProgress,
        updateListCache: updateListCache,
        joinDispatched: !force,
      ),
      revalidation: isRevalidation,
    );
    yield fresh;
  }

  /// Persists a previously buffered [ThreadListPage] (e.g. when the user
  /// accepts the non-disruptive SWR update pill) into `board_list_page_cache`
  /// and `thread_meta` list slots without overwriting fresher `thread_meta`
  /// stats or recording duplicate `thread_stat_snapshot` samples.
  Future<void> commitThreadListPage(ThreadListPage page) async {
    if (page.mode != ThreadListMode.latest) return;
    final genKey = '${page.boardId}:${page.page}';
    final generation = (_listWriteGeneration[genKey] ?? 0) + 1;
    _listWriteGeneration[genKey] = generation;
    await _registerBoards(page);
    if (_listWriteGeneration[genKey] != generation) return;
    await _saveThreadListPage(page, commitOnly: true);
  }

  Future<ThreadListPage> refreshThreadList(
    String boardId, {
    int page = 1,
    ThreadListMode mode = ThreadListMode.latest,
    RequestPriority priority = RequestPriority.user,
    String? scope,
    ForumCancellation? cancellation,
    TransferProgressCallback? onProgress,
    bool updateListCache = true,
    bool joinDispatched = true,
  }) => _refreshThreadList(
    boardId,
    page: page,
    mode: mode,
    priority: priority,
    scope: scope,
    cancellation: cancellation,
    onProgress: onProgress,
    updateListCache: updateListCache,
    joinDispatched: joinDispatched,
  );

  Future<ThreadListPage> _refreshThreadList(
    String boardId, {
    required int page,
    required ThreadListMode mode,
    required bool updateListCache,
    required bool joinDispatched,
    RequestPriority priority = RequestPriority.user,
    String? scope,
    ForumCancellation? cancellation,
    TransferProgressCallback? onProgress,
    Future<ThreadListPage?> Function()? reuse,
  }) async {
    final genKey = '$boardId:$page';
    int? generation;
    if (updateListCache && mode == ThreadListMode.latest) {
      generation = (_listWriteGeneration[genKey] ?? 0) + 1;
      _listWriteGeneration[genKey] = generation;
    }

    // Only the leader's onProgress observes transfer progress.
    final fresh = await _coalesce(
      _threadListFlights,
      _threadListKey(boardId, mode, page),
      (shared) => adapter.fetchThreadList(
        boardId,
        page: page,
        mode: mode,
        cancellation: shared,
        onProgress: onProgress,
      ),
      priority: priority,
      scope: scope,
      cancellation: cancellation,
      joinDispatched: joinDispatched,
      reuse: reuse,
    );

    await _registerBoards(fresh);
    if (mode == ThreadListMode.latest) {
      if (updateListCache) {
        if (_listWriteGeneration[genKey] == generation) {
          await _saveThreadListPage(fresh);
        }
      } else {
        await _saveThreadListPage(fresh, filtered: true);
      }
    }
    return fresh;
  }

  Future<ThreadListPage> fetchThreadsInTimeWindow(
    String boardId, {
    required int filterSeconds,
    ThreadListSort sort = ThreadListSort.replies,
    int page = 1,
    String? scope,
    ForumCancellation? cancellation,
    TransferProgressCallback? onProgress,
  }) async {
    final result = await _coalesce(
      _threadListFlights,
      'window:$boardId:$filterSeconds:${sort.name}:$page',
      (shared) => adapter.fetchThreadList(
        boardId,
        cancellation: shared,
        timeQuery: ThreadListTimeQuery(
          filterSeconds: filterSeconds,
          sort: sort,
          page: page,
        ),
        onProgress: onProgress,
      ),
      scope: scope,
      cancellation: cancellation,
    );
    await _registerBoards(result);
    await _saveThreadListPage(result, filtered: true);
    return result;
  }

  Future<ThreadPage?> cachedFirstPage(String threadId) async =>
      (await _readCachedThreadPage(threadId, const PageNumber(1)))?.page;

  /// The server page count is independent of which body pages survived eviction.
  Future<int?> cachedThreadPageCount(String threadId) async =>
      (await _readThreadMeta(threadId))?.totalPages;

  /// Consumers that need a final result must not stop on the cached SWR event.
  Future<ThreadPage> loadThreadPage(
    String threadId,
    PageLocator locator, {
    bool force = false,
    RequestPriority priority = RequestPriority.user,
    String? scope,
    ForumCancellation? cancellation,
    bool allowStale = false,
    void Function()? onRefresh,
  }) async {
    ThreadPage? result;
    try {
      await for (final page in watchThreadPage(
        threadId,
        locator,
        force: force,
        priority: priority,
        scope: scope,
        cancellation: cancellation,
        onRefresh: onRefresh,
      )) {
        result = page;
      }
    } on NetworkException {
      if (!allowStale || result == null) rethrow;
    }
    if (cancellation?.isCancelled == true || result == null) {
      throw RequestCancelledException(scope);
    }
    return result;
  }

  /// Brings one thread page up to date without reading it: the
  /// prefetcher's entry point.
  ///
  /// Applies the same cache policy as [watchThreadPage], but decides from the
  /// cached page's index rows and last floor only, so a fresh page costs two
  /// small queries and no body decode on the main isolate. A stale or missing
  /// page joins the shared flight like [watchThreadPage] does.
  Future<void> warmThreadPage(
    String threadId,
    PageLocator locator, {
    RequestPriority priority = RequestPriority.prefetch,
    String? scope,
    ForumCancellation? cancellation,
  }) async {
    final meta = await _readThreadMeta(threadId);
    _rememberTotalPages(threadId, meta?.totalPages);
    final head = await _readCachedPageHead(threadId, locator, meta);
    if (cancellation?.isCancelled == true ||
        !_needsRevalidation(locator, meta, head, force: false)) {
      return;
    }
    await ForumRequestContext.run(
      () => refreshThreadPage(
        threadId,
        locator,
        scope: scope,
        priority: priority,
        cancellation: cancellation,
      ),
      revalidation: head != null,
    );
  }

  /// SWR stream for a thread page.
  Stream<ThreadPage> watchThreadPage(
    String threadId,
    PageLocator locator, {
    bool force = false,
    RequestPriority priority = RequestPriority.user,
    String? scope,
    ForumCancellation? cancellation,
    void Function()? onRefresh,
  }) async* {
    // One meta read serves both the cached page and the revalidation check.
    final meta = await _readThreadMeta(threadId);
    final cached = await _readCachedThreadPage(threadId, locator, meta: meta);
    if (cancellation?.isCancelled == true) return;
    if (cached != null) {
      yield cached.page;
    }

    _rememberTotalPages(threadId, meta?.totalPages);
    final lastPost = cached?.page.posts.lastOrNull;
    final shouldFetch = _needsRevalidation(
      locator,
      meta,
      cached == null
          ? null
          : (
              page: cached.page.page,
              fetchedAt: cached.fetchedAt,
              lastFloor: lastPost?.floor,
              lastPostAt: lastPost?.postedAt,
            ),
      force: force,
    );
    if (!shouldFetch || cancellation?.isCancelled == true) return;

    try {
      onRefresh?.call();
      final fresh = await ForumRequestContext.run(
        () => refreshThreadPage(
          threadId,
          locator,
          scope: scope,
          priority: priority,
          cancellation: cancellation,
          joinDispatched: !force,
        ),
        revalidation: cached != null,
      );
      if (cancellation?.isCancelled != true) yield fresh;
    } catch (_) {
      // async* forwards an in-flight failure to subscription.cancel() when the
      // listener has gone. Only consume it for an explicitly retired request.
      if (cancellation?.isCancelled != true) rethrow;
    }
  }

  /// Network-only fetch of one thread page, persisted before it resolves.
  ///
  /// Concurrent callers for the same locator share a single flight: a user
  /// caller promotes a queued prefetch, each caller can leave through its own
  /// [cancellation], and the request is aborted only when nobody waits.
  /// [scope] cancellation releases a caller only while the request is queued.
  /// With [joinDispatched] false (forced refresh) the caller never receives a
  /// response to a request sent before it asked.
  ///
  /// UI code should normally use [watchThreadPage] (local-first SWR) instead.
  Future<ThreadPage> refreshThreadPage(
    String threadId,
    PageLocator locator, {
    RequestPriority priority = RequestPriority.user,
    String? scope,
    ForumCancellation? cancellation,
    bool joinDispatched = true,
  }) =>
      _joinEquivalentThreadPage(
        threadId,
        locator,
        priority: priority,
        scope: scope,
        cancellation: cancellation,
        joinDispatched: joinDispatched,
      ) ??
      _refreshThreadPageFlight(
        threadId,
        locator,
        priority: priority,
        scope: scope,
        cancellation: cancellation,
        joinDispatched: joinDispatched,
      );

  /// `LastPage` and `PageNumber(lastKnownTotal)` usually name the same page.
  /// Join the other form's in-flight request instead of downloading twice.
  ///
  /// The request is not rewritten: `LastPage` still means "the last page
  /// now". If the shared response turns out to be another page (the thread
  /// grew or shrank), this caller falls back to its own request.
  Future<ThreadPage>? _joinEquivalentThreadPage(
    String threadId,
    PageLocator locator, {
    required RequestPriority priority,
    required String? scope,
    required ForumCancellation? cancellation,
    required bool joinDispatched,
  }) {
    final total = _knownTotalPages[threadId];
    if (total == null) return null;
    final PageLocator alias;
    final bool Function(ThreadPage page) fits;
    switch (locator) {
      case PageNumber(:final page) when page == total:
        alias = const LastPage();
        fits = (shared) => shared.page == page;
      case LastPage():
        alias = PageNumber(total);
        fits = (shared) => shared.page >= shared.totalPages;
      default:
        return null;
    }
    final joined = _threadPageFlights.tryJoin(
      _threadPageKey(threadId, alias),
      priority: priority,
      cancellation: cancellation,
      queuedCancellation: scope == null ? null : scheduler.scopeSignal(scope),
      joinDispatched: joinDispatched,
    );
    return joined?.then(
      (shared) => fits(shared)
          ? shared
          : _refreshThreadPageFlight(
              threadId,
              locator,
              priority: priority,
              scope: scope,
              cancellation: cancellation,
              joinDispatched: joinDispatched,
            ),
    );
  }

  Future<ThreadPage> _refreshThreadPageFlight(
    String threadId,
    PageLocator locator, {
    required RequestPriority priority,
    required String? scope,
    required ForumCancellation? cancellation,
    required bool joinDispatched,
  }) {
    var seq = 0;
    return _coalesce(
      _threadPageFlights,
      _threadPageKey(threadId, locator),
      (shared) {
        seq = ++_threadPageDispatchSeq;
        return adapter.fetchThreadPage(threadId, locator, cancellation: shared);
      },
      priority: priority,
      scope: scope,
      cancellation: cancellation,
      joinDispatched: joinDispatched,
      // One write per flight. Overlapping flights commit in dispatch order.
      within: (response, _) => _commitThreadPage(threadId, response, () => seq),
    );
  }

  static String _threadPageKey(String threadId, PageLocator locator) =>
      switch (locator) {
        PageNumber(:final page) => '$threadId:p:$page',
        LastPage() => '$threadId:last',
        ContainingPost(:final postId) => '$threadId:post:$postId',
      };

  Future<ThreadPage> _commitThreadPage(
    String threadId,
    Future<ThreadPage> response,
    int Function() dispatchSeq,
  ) async {
    _threadPageActiveFlights[threadId] =
        (_threadPageActiveFlights[threadId] ?? 0) + 1;
    try {
      final fresh = await response;
      final seq = dispatchSeq();
      final committed = _threadPageCommittedSeq.putIfAbsent(
        threadId,
        () => <int, int>{},
      );
      if ((committed[fresh.page] ?? 0) > seq) {
        // A later request already committed this page. Serve the newer copy.
        final newer = await _readCachedThreadPage(
          threadId,
          PageNumber(fresh.page),
        );
        return newer?.page ?? fresh;
      }
      committed[fresh.page] = seq;
      _rememberTotalPages(threadId, fresh.totalPages);
      return await _saveThreadPage(fresh);
    } finally {
      final active = (_threadPageActiveFlights[threadId] ?? 1) - 1;
      if (active <= 0) {
        _threadPageActiveFlights.remove(threadId);
        _threadPageCommittedSeq.remove(threadId);
      } else {
        _threadPageActiveFlights[threadId] = active;
      }
    }
  }

  /// Only reads or reconciles body pages. Never commits a board list snapshot.
  Future<ThreadGistInput> loadThreadPostsForGist(
    String threadId, {
    ForumCancellation? cancellation,
    bool forceRefreshTail = false,
    void Function(String)? onStage,
  }) async {
    void check() {
      if (cancellation?.isCancelled == true) {
        throw const RequestCancelledException();
      }
    }

    Future<ThreadPage> fetch(PageLocator locator) {
      check();
      onStage?.call(locator is LastPage ? '拉取末页' : '拉取首楼');
      return refreshThreadPage(
        threadId,
        locator,
        priority: RequestPriority.prefetch,
        cancellation: cancellation,
      );
    }

    check();
    const first = PageNumber(1);
    final headCache = await _readCachedThreadPage(threadId, first);
    final hasHead = headCache?.page.posts.isNotEmpty == true;
    final head = hasHead ? headCache!.page : await fetch(first);
    check();
    final meta = await _readThreadMeta(threadId);
    var tail = head;
    if (head.totalPages > 1 || hasHead) {
      final cached = head.totalPages == 1
          ? headCache
          : await _readCachedThreadPage(threadId, const LastPage());
      final last = cached?.page.posts.lastOrNull;
      final refresh =
          last == null ||
          policy.shouldRevalidateThreadPage(
            isLastPage: true,
            cachedAt: cached?.fetchedAt,
            now: _clock(),
            force: forceRefreshTail,
            listReplyCount: meta?.replyCount,
            cachedLastFloor: last.floor,
            listLastPostAt: meta == null
                ? null
                : DateTime.fromMillisecondsSinceEpoch(
                    meta.lastPostAtMs,
                    isUtc: true,
                  ),
            cachedLastPostAt: last.postedAt,
          );
      tail = refresh ? await fetch(const LastPage()) : cached!.page;
    }
    check();
    final start = (tail.page == 1 ? tail : head).posts.where(
      (p) => !p.isDeleted,
    );
    final op = start.firstOrNull;
    final end = tail.posts.where((p) => !p.isDeleted).toList();
    if (op == null || (op.floor != null && op.floor != 1) || end.isEmpty) {
      throw const ParseException('未能取得首楼或末页');
    }
    final last = end.last;
    return (
      title: head.title,
      opPost: op,
      headPosts: start.skip(1).take(3).toList(),
      tailPosts: end.reversed
          .where((p) => p.id != op.id)
          .take(15)
          .toList()
          .reversed
          .toList(),
      totalReplyCount: last.floor != null
          ? last.floor! - 1
          : meta?.replyCount ?? end.length - 1,
      latestSortKey: last.sortKey,
    );
  }

  /// Last readable local page, even if only a sparse prefix is cached.
  Future<ThreadPage?> loadCachedReplyTail(String threadId) async {
    final pages =
        await (db.select(db.threadPageTable)
              ..where(
                (t) => t.siteId.equals(siteId) & t.threadId.equals(threadId),
              )
              ..orderBy([(t) => OrderingTerm.desc(t.page)]))
            .get();
    for (final row in pages) {
      final page = (await _readCachedThreadPage(
        threadId,
        PageNumber(row.page),
      ))?.page;
      if (page != null && page.posts.any((post) => !post.isDeleted)) {
        return page;
      }
    }
    return null;
  }

  // Missing timestamps alone cannot establish a boundary. The exact post
  // recorded at the previous tail is still known to have existed then.
  ({String? firstNew, bool hasOld}) _replyBoundary(
    ThreadPage page,
    ReadProgress? entry,
  ) {
    var hasOld = false;
    if (entry != null) {
      for (final post in page.posts) {
        if (post.isDeleted) continue;
        final isOp =
            post.floor == 1 ||
            (page.page == 1 && post.floor == null && post == page.posts.first);
        if (!isOp && entry.isNewReply(post)) {
          return (firstNew: post.id, hasOld: hasOld);
        }
        if (post.id == entry.lastTailPostId ||
            (!isOp && post.postedAt.millisecondsSinceEpoch > 0)) {
          hasOld = true;
        }
      }
    }
    return (firstNew: null, hasOld: hasOld);
  }

  /// Start at the previous visit's tail, not the end of the current thread.
  /// A legacy or stale checkpoint can still use chronological search.
  Future<({ThreadPage page, String postId, ForumException? refreshError})>
  resolveReplyLanding(
    String threadId, {
    required ReadProgress? entry,
    bool force = false,
    bool refreshTail = false,
    String? scope,
    ForumCancellation? cancellation,
  }) async {
    ForumException? refreshError;
    final checkpoint = entry?._replyStartPage;

    void checkCancelled() {
      if (cancellation?.isCancelled == true) {
        throw RequestCancelledException(scope);
      }
    }

    Future<ThreadPage?> read(PageLocator locator, {bool tail = false}) async {
      checkCancelled();
      ThreadPage? result;
      if (refreshError != null) {
        result = (await _readCachedThreadPage(threadId, locator))?.page;
      } else {
        try {
          await for (final page in watchThreadPage(
            threadId,
            locator,
            force: force || (tail && (refreshTail || checkpoint != null)),
            scope: scope,
            cancellation: cancellation,
          )) {
            result = page;
          }
        } on ForumException catch (error) {
          refreshError = error;
        }
      }
      checkCancelled();
      return result;
    }

    final known = checkpoint ?? (await _readThreadMeta(threadId))?.totalPages;
    final locator = known != null && known > 0
        ? PageNumber(known)
        : const LastPage();
    var page = await read(locator, tail: true);
    if (refreshError is NetworkException) {
      // One alternate route, never retry authorization / throttling failures.
      final failed = refreshError;
      refreshError = null;
      final alternate = await read(
        locator is LastPage ? const PageNumber(1) : const LastPage(),
        tail: true,
      );
      if (refreshError == null) {
        page = alternate;
      } else if (refreshError is NetworkException) {
        refreshError = failed;
      }
    }
    // A request past the end may be clamped to the last page or sent
    // back to the first page. Trust the actual pagination in the response.
    final shrank =
        checkpoint != null && page != null && page.totalPages < checkpoint;
    var fromCheckpoint = checkpoint != null && page?.page == checkpoint;
    if (fromCheckpoint &&
        refreshError == null &&
        page != null &&
        page.page < page.totalPages) {
      final boundary = _replyBoundary(page, entry);
      if (boundary.firstNew == null && (boundary.hasOld || page.page == 1)) {
        // A full previous tail puts the first new reply on the next page.
        final next = await read(PageNumber(page.page + 1), tail: true);
        if (next != null && next.page == page.page + 1) {
          final first = _replyBoundary(next, entry).firstNew;
          if (first != null) {
            return (page: next, postId: first, refreshError: refreshError);
          }
          page = next;
        }
      }
      // If both pages predate the visit, the saved page count was stale.
      // With an all-new page, deletions may have moved the boundary earlier.
      fromCheckpoint = boundary.firstNew != null;
    }
    ThreadPage? previousTail;
    if (!fromCheckpoint &&
        refreshError == null &&
        page != null &&
        page.page < page.totalPages) {
      previousTail = page;
      page = await read(PageNumber(page.totalPages), tail: true);
      if (refreshError == null && page != null && page.page < page.totalPages) {
        page = await read(const LastPage(), tail: true);
      }
    }
    if (shrank) fromCheckpoint = true;
    if (refreshError != null && page == null) {
      page = await loadCachedReplyTail(threadId);
      checkCancelled();
    }

    ({ThreadPage page, String postId})? latest;
    ({ThreadPage page, String postId})? firstNew;
    var older = 0;
    var step = 1;
    final undated = <int>{};
    while (page != null) {
      final livePosts = page.posts.where((post) => !post.isDeleted);
      final lastPost = livePosts.lastOrNull;
      if (latest == null && lastPost != null) {
        latest = (page: page, postId: lastPost.id);
      }
      if (entry == null && latest != null) break;

      final boundary = _replyBoundary(page, entry);
      final newId = boundary.firstNew;
      if (newId != null) {
        firstNew = (page: page, postId: newId);
        if (boundary.hasOld) break;
      } else if (boundary.hasOld) {
        if (firstNew == null) break;
        older = page.page;
      } else {
        undated.add(page.page);
      }

      // Recheck consecutive pages when deletions could have moved the
      // boundary. Only legacy/stale checkpoints need exponential search.
      final upper = firstNew?.page.page ?? page.page;
      if (upper <= older + 1) break;
      int next;
      if (fromCheckpoint || refreshError != null || undated.isNotEmpty) {
        next = upper - 1;
        while (undated.contains(next)) {
          next--;
        }
        if (next <= older) break;
      } else if (older > 0) {
        next = (older + upper) ~/ 2;
      } else {
        next = (upper - step).clamp(1, upper - 1);
        step *= 2;
      }
      var before = previousTail?.page == next
          ? previousTail
          : await read(PageNumber(next), tail: fromCheckpoint);
      if (refreshError != null && next < upper - 1 && undated.isEmpty) {
        // A failed distant probe says nothing about the intervening cache.
        next = upper - 1;
        before = await read(PageNumber(next));
      }
      if (before == null || before.page != next) break;
      page = before;
    }

    final landing = firstNew ?? latest;
    if (landing == null) {
      throw refreshError ?? const ParseException('未找到可阅读的楼层');
    }
    return (
      page: landing.page,
      postId: landing.postId,
      refreshError: refreshError,
    );
  }

  /// Loads cached posts for a thread ordered by `sortKey` ascending (excluding deleted if requested).
  Future<List<Post>> loadCachedThreadPosts(
    String threadId, {
    bool includeDeleted = false,
  }) async {
    final query = db.select(db.postCacheTable)
      ..where((t) {
        final base = t.siteId.equals(siteId) & t.threadId.equals(threadId);
        return includeDeleted ? base : base & t.isDeleted.equals(false);
      })
      ..orderBy([(t) => OrderingTerm.asc(t.sortKey)]);
    return _rowsToPosts(await query.get());
  }

  /// Loads all locally cached pages of [threadId] grouped by page number in
  /// ascending order without performing any network I/O.
  ///
  /// Overlapping page boundaries resolve in favor of the strictly fresher
  /// `thread_page` record, mirroring `_readCachedThreadPage`.
  Future<Map<int, List<Post>>> loadCachedThreadPages(
    String threadId, {
    bool includeDeleted = false,
  }) async {
    final posts = await loadCachedThreadPosts(
      threadId,
      includeDeleted: includeDeleted,
    );
    return groupCachedThreadPages(threadId, posts);
  }

  /// Every cached live floor of [threadId] grouped by page, for overview UIs
  /// such as the reader minimap. No network I/O.
  ///
  /// Built to run beside the visible page without slowing it down. It skips
  /// `raw_html`, author previews and edit metadata, and never reparses or
  /// writes: an older parser's content is good enough for an overview, and the
  /// page read reparses the floors it shows. Rows arrive in keyset chunks of
  /// [outlineChunkSize]; a chunk of at least [backgroundDecodeThreshold] floors
  /// decodes in a background isolate.
  ///
  /// The returned posts have an empty `rawHtml`. Do not use them for editing,
  /// quoting, export or AI input; use [loadCachedThreadPages] there.
  Future<Map<int, List<Post>>> loadCachedThreadOutline(String threadId) async {
    final posts = await loadCachedThreadOutlinePosts(threadId);
    if (posts.isEmpty) return const <int, List<Post>>{};
    return groupCachedThreadPages(threadId, posts);
  }

  /// [loadCachedThreadOutline] without page grouping: every cached live floor
  /// in `sort_key` order, including floors no `thread_page` row covers. For
  /// counts and floor indexes. Same restrictions on the returned posts.
  Future<List<Post>> loadCachedThreadOutlinePosts(String threadId) async {
    final posts = <Post>[];
    ({int sortKey, String postId})? after;
    while (true) {
      final chunk = await _readOutlineChunk(threadId, after);
      posts.addAll(chunk);
      if (chunk.length < outlineChunkSize) break;
      after = (sortKey: chunk.last.sortKey, postId: chunk.last.id);
    }
    return posts;
  }

  /// Rows per [loadCachedThreadOutline] query. Keyset pages bound how long
  /// the main isolate spends materializing one result.
  static const int outlineChunkSize = 400;

  /// Keyset on `(sort_key, post_id)`: `sort_key` alone is not declared
  /// unique, and an offset scan would grow slower with every chunk.
  Future<List<Post>> _readOutlineChunk(
    String threadId,
    ({int sortKey, String postId})? after,
  ) async {
    final t = db.postCacheTable;
    var filter =
        t.siteId.equals(siteId) &
        t.threadId.equals(threadId) &
        t.isDeleted.equals(false);
    if (after != null) {
      filter =
          filter &
          (t.sortKey.isBiggerThanValue(after.sortKey) |
              (t.sortKey.equals(after.sortKey) &
                  t.postId.isBiggerThanValue(after.postId)));
    }
    final query = db.selectOnly(t)
      ..addColumns(<Expression<Object>>[
        t.postId,
        t.sortKey,
        t.floor,
        t.authorName,
        t.authorId,
        t.postedAtMs,
        t.contentJson,
        t.contentHash,
      ])
      ..where(filter)
      ..orderBy(<OrderingTerm>[
        OrderingTerm.asc(t.sortKey),
        OrderingTerm.asc(t.postId),
      ])
      ..limit(outlineChunkSize);
    final rows = await query.get();
    if (rows.isEmpty) return const <Post>[];
    final json = <String>[for (final row in rows) row.read(t.contentJson)!];
    final contents = rows.length >= backgroundDecodeThreshold
        ? await _decodeContentsInBackground(json)
        : _decodeContents(json);
    return <Post>[
      for (var i = 0; i < rows.length; i++)
        Post(
          id: rows[i].read(t.postId)!,
          sortKey: rows[i].read(t.sortKey)!,
          floor: rows[i].read(t.floor),
          authorName: rows[i].read(t.authorName)!,
          authorId: rows[i].read(t.authorId)!,
          postedAt: DateTime.fromMillisecondsSinceEpoch(
            rows[i].read(t.postedAtMs)!,
            isUtc: true,
          ),
          content: contents[i],
          rawHtml: '',
          contentHash: rows[i].read(t.contentHash)!,
        ),
    ];
  }

  /// Kept static so the isolate closure captures only [json], never `this`.
  static Future<List<Content>> _decodeContentsInBackground(List<String> json) =>
      Isolate.run(() => _decodeContents(json));

  /// A malformed row renders as an empty floor instead of failing the whole
  /// overview.
  static List<Content> _decodeContents(List<String> json) => <Content>[
    for (final source in json) _tryDecodeContent(source),
  ];

  static Content _tryDecodeContent(String source) {
    try {
      return ContentCodec.decode(source);
    } on FormatException {
      return Content(const <Block>[]);
    } on TypeError {
      return Content(const <Block>[]);
    }
  }

  /// Reuse already decoded posts. Sparse pages keep their actual page numbers.
  Future<Map<int, List<Post>>> groupCachedThreadPages(
    String threadId,
    List<Post> posts,
  ) async {
    if (posts.isEmpty) return const {};
    final rows =
        await (db.select(db.threadPageTable)
              ..where(
                (t) => t.siteId.equals(siteId) & t.threadId.equals(threadId),
              )
              ..orderBy([(t) => OrderingTerm.desc(t.fetchedAtMs)]))
            .get();
    // Page timestamps are monotonic. Assign each post to its newest covering
    // interval. Binary search avoids a full thread scan for each cached page.
    final sorted = posts.toList()
      ..sort((a, b) => a.sortKey.compareTo(b.sortKey));
    final assigned = <String>{};
    final pages = <int, List<Post>>{};
    for (final row in rows) {
      var lo = 0;
      var hi = sorted.length;
      while (lo < hi) {
        final mid = (lo + hi) ~/ 2;
        if (sorted[mid].sortKey < row.firstSortKey) {
          lo = mid + 1;
        } else {
          hi = mid;
        }
      }
      final page = <Post>[];
      for (
        var i = lo;
        i < sorted.length && sorted[i].sortKey <= row.lastSortKey;
        i++
      ) {
        if (assigned.add(sorted[i].id)) page.add(sorted[i]);
      }
      if (page.isNotEmpty) pages[row.page] = List<Post>.unmodifiable(page);
    }
    return {for (final n in pages.keys.toList()..sort()) n: pages[n]!};
  }

  /// Only quote a unique, live floor. Never infer a floor from a sparse page.
  Future<String> cachedFloorExcerpt(String threadId, int floor) async {
    if (floor < 1) return '';
    final rows = await db
        .customSelect(
          '''SELECT substr(plain_text, 1, 240) AS excerpt FROM post_cache
         WHERE site_id = ? AND thread_id = ? AND floor = ? AND is_deleted = 0
         LIMIT 2''',
          variables: [Variable(siteId), Variable(threadId), Variable(floor)],
        )
        .get();
    return rows.singleOrNull?.read<String>('excerpt') ?? '';
  }

  /// The cached floor number of [postId], from one column. No body decode.
  Future<int?> cachedPostFloor(String threadId, String postId) async {
    final posts = db.postCacheTable;
    final row =
        await (db.selectOnly(posts)
              ..addColumns(<Expression<Object>>[posts.floor])
              ..where(
                posts.siteId.equals(siteId) &
                    posts.threadId.equals(threadId) &
                    posts.postId.equals(postId),
              ))
            .getSingleOrNull();
    return row?.read(posts.floor);
  }

  /// Reads individual cached floors, including deletion markers, without network I/O.
  Future<Map<String, Post>> loadCachedPostsByIds(
    String threadId,
    Iterable<String> postIds,
  ) async {
    final ids = postIds.toSet().toList();
    final posts = <String, Post>{};
    const batchSize =
        900; // Leave room for the site and thread bind parameters.
    for (var offset = 0; offset < ids.length; offset += batchSize) {
      final rows =
          await (db.select(db.postCacheTable)..where(
                (t) =>
                    t.siteId.equals(siteId) &
                    t.threadId.equals(threadId) &
                    t.postId.isIn(ids.skip(offset).take(batchSize)),
              ))
              .get();
      for (final post in await _rowsToPosts(rows)) {
        posts[post.id] = post;
      }
    }
    return posts;
  }

  Stream<Map<String, int>> watchThreadActivity(List<String> ids) {
    return db
        .customSelect('SELECT 1 AS activity', readsFrom: {db.threadMetaTable})
        .watch()
        .asyncMap((_) async {
          final result = <String, int>{};
          final table = db.threadMetaTable;
          for (var i = 0; i < ids.length; i += 800) {
            final part = ids.sublist(i, (i + 800).clamp(0, ids.length));
            final query = db.selectOnly(table)
              ..addColumns([table.threadId, table.lastPostAtMs])
              ..where(table.siteId.equals(siteId) & table.threadId.isIn(part));
            for (final row in await query.get()) {
              result[row.read(table.threadId)!] = row.read(table.lastPostAtMs)!;
            }
          }
          return result;
        });
  }

  /// Reactive stream of read states for live cross-pane synchronization.
  Stream<Map<String, ReadProgress>> watchReadStates(List<String> threadIds) {
    if (threadIds.isEmpty) {
      return Stream<Map<String, ReadProgress>>.value(
        const <String, ReadProgress>{},
      );
    }
    if (threadIds.length > 800) {
      return db
          .customSelect('SELECT 1', readsFrom: {db.readStateTable})
          .watch()
          .asyncMap((_) async {
            final rows = await loadReadStatesForThreads(threadIds);
            return {
              for (final e in rows.entries)
                e.key: ReadProgress._fromRow(e.value),
            };
          });
    }
    final query = db.select(db.readStateTable)
      ..where((t) => t.siteId.equals(siteId) & t.threadId.isIn(threadIds));
    return query.watch().map((rows) {
      return <String, ReadProgress>{
        for (final row in rows) row.threadId: ReadProgress._fromRow(row),
      };
    });
  }

  Future<ReadProgress?> loadReadProgress(String threadId) async {
    final row = await _readRow(threadId);
    return row == null ? null : ReadProgress._fromRow(row);
  }

  Future<void> markThreadRead(
    ThreadSummary topic, {
    ReadOrigin origin = ReadOrigin.feed,
  }) => db.transaction(() async {
    // Search and hot/digest results can be marked before a board or reader
    // has ever cached this topic. Keep list-page membership owned by the board.
    await db
        .into(db.threadMetaTable)
        .insert(
          ThreadMetaTableCompanion.insert(
            siteId: siteId,
            threadId: topic.id,
            boardId: topic.boardId,
            title: topic.title,
            typeLabel: Value(topic.typeLabel),
            authorName: topic.authorName,
            authorId: topic.authorId,
            createdDateMs: topic.createdDate.millisecondsSinceEpoch,
            replyCount: Value(topic.replyCount),
            viewCount: Value(topic.viewCount),
            lastPostAtMs: topic.lastPostAt.millisecondsSinceEpoch,
            lastPosterName: topic.lastPosterName,
            isSticky: Value(topic.isSticky),
            hasImage: Value(topic.hasImage),
            hasAttachment: Value(topic.hasAttachment),
            isDigest: Value(topic.isDigest),
            isRated: Value(topic.isRated),
            titleStyleJson: Value(_encodeTitleStyle(topic.titleStyle)),
            fetchedAtMs: _clock().millisecondsSinceEpoch,
          ),
          mode: InsertMode.insertOrIgnore,
        );
    await saveReadProgress(
      threadId: topic.id,
      lastReadReplyCount: topic.replyCount,
      origin: origin,
    );
  });

  Future<void> saveReadProgress({
    required String threadId,
    String? lastReadPostId,
    int? lastReadSortKey,
    int? lastReadReplyCount,
    int activeSecondsDelta = 0,
    ReadOrigin origin = ReadOrigin.feed,
    String? topic,
  }) => db.transaction(() async {
    final saved = await _writeRead(
      threadId: threadId,
      origin: origin,
      now: _clock().toLocal(),
      lastReadPostId: lastReadPostId,
      lastReadSortKey: lastReadSortKey,
      lastReadReplyCount: lastReadReplyCount,
      activeSecondsDelta: activeSecondsDelta,
    );
    if (origin == ReadOrigin.dailySerendipity &&
        classifyRead(
          origin: origin,
          fullSeconds: saved.dayAfter.fullSeconds,
        ).serendipityHit) {
      final meta = await _readThreadMeta(threadId);
      if (meta != null) {
        final read = SerendipityRead(
          saved.dayAfter.dateKey,
          threadId,
          meta.boardId,
          shortReadTopic(topic, meta.title),
          '完整阅读满 45 秒',
        );
        await DriftLivingArtifactStore(db).editMemory(
          siteId,
          saved.after.lastOpenedAtMs,
          (p) => p.recordDiscovery(read),
        );
      }
    }
  });

  Future<ReadStateRow?> _readRow(String tid) =>
      (db.select(db.readStateTable)
            ..where((t) => t.siteId.equals(siteId) & t.threadId.equals(tid)))
          .getSingleOrNull();
  Future<DailyReadLogRow?> _dayRow(String tid, String day) =>
      (db.select(db.dailyReadLogTable)..where(
            (t) =>
                t.siteId.equals(siteId) &
                t.threadId.equals(tid) &
                t.dateKey.equals(day),
          ))
          .getSingleOrNull();

  bool _checkpointMatches(
    String tid,
    ReadStateRow? row,
    ReadProgress? expected,
  ) {
    if (row == null || expected == null) return row == null && expected == null;
    return expected.siteId == siteId &&
        expected.threadId == tid &&
        row.readVersion == expected.readVersion &&
        row.markedUnread == expected.markedUnread &&
        row.lastOpenedAtMs == expected.lastOpenedAt.millisecondsSinceEpoch &&
        row.lastReadPostId == expected.lastReadPostId &&
        row.lastReadSortKey == expected.lastReadSortKey &&
        row.lastReadReplyCount == expected.lastReadReplyCount &&
        row.lastTailPage == expected.lastTailPage &&
        row.lastTailPostId == expected.lastTailPostId;
  }

  /// A historical read has no live receipt. Keep the real visit, day log and
  /// resume position intact, and invalidate pending undo in other windows.
  Future<bool> markThreadUnread(ReadProgress expected) =>
      db.transaction(() async {
        final id = expected.threadId;
        final row = await _readRow(id);
        if (row == null || !_checkpointMatches(id, row, expected)) return false;
        if (row.markedUnread) return true;
        final changed =
            await (db.update(db.readStateTable)..where(
                  (t) =>
                      t.siteId.equals(siteId) &
                      t.threadId.equals(id) &
                      t.readVersion.equals(expected.readVersion),
                ))
                .write(
                  ReadStateTableCompanion(
                    markedUnread: const Value(true),
                    readVersion: Value(row.readVersion + 1),
                  ),
                );
        return changed == 1;
      });

  Future<PeekReadReceipt?> markPeekRead({
    required String threadId,
    required ReadProgress? expected,
    required int replyCount,
    ReadOrigin origin = ReadOrigin.peek,
    Post? coveredTail,
    int? lastActivityMs,
  }) => db.transaction(() async {
    final state = await _readRow(threadId);
    if (!_checkpointMatches(threadId, state, expected) ||
        lastActivityMs != null &&
            expected?.caughtUpAt(lastActivityMs) == true) {
      return null;
    }
    final meta = await _readThreadMeta(threadId);
    if (replyCount < 0 ||
        (meta != null &&
            (meta.replyCount > replyCount ||
                lastActivityMs != null &&
                    meta.lastPostAtMs > lastActivityMs))) {
      return null;
    }
    if (coveredTail != null &&
        (coveredTail.isDeleted || coveredTail.floor != replyCount + 1)) {
      return null;
    }
    return _writeRead(
      threadId: threadId,
      origin: origin.preview,
      now: _clock().toLocal(),
      preview: true,
      lastReadReplyCount: replyCount,
      lastReadPostId: coveredTail?.id,
      lastReadSortKey: coveredTail?.sortKey,
    );
  });

  Future<bool> restoreReadSnapshot(PeekReadReceipt receipt) => db
      .transaction(() async {
        if (receipt.after.siteId != siteId) return false;
        if (receipt._restored) return true;
        final id = receipt.threadId;
        final day = receipt.dayAfter.dateKey;
        if (await _readRow(id) != receipt.after ||
            await _dayRow(id, day) != receipt.dayAfter) {
          return false;
        }
        if (receipt.before case final row?) {
          await db.update(db.readStateTable).replace(row);
        } else {
          await db.delete(db.readStateTable).delete(receipt.after);
        }
        if (receipt.dayBefore case final row?) {
          await db.update(db.dailyReadLogTable).replace(row);
        } else {
          await db.delete(db.dailyReadLogTable).delete(receipt.dayAfter);
        }
        return true;
      })
      .then((ok) {
        if (ok) receipt._restored = true;
        return ok;
      });

  Future<PeekReadReceipt> _writeRead({
    required String threadId,
    required ReadOrigin origin,
    required DateTime now,
    bool preview = false,
    String? lastReadPostId,
    int? lastReadSortKey,
    int? lastReadReplyCount,
    int activeSecondsDelta = 0,
  }) async {
    final nowMs = now.millisecondsSinceEpoch;
    final safeDelta = activeSecondsDelta.clamp(0, 7200);
    // Freeze the known extent only on a read. A later prefetch may advance
    // thread_meta or evict the cached page before the next visit.
    final tail = await db
        .customSelect(
          '''
      SELECT m.reply_count, m.total_pages, p.post_id
      FROM thread_meta m
      LEFT JOIN thread_page t ON t.site_id = m.site_id
        AND t.thread_id = m.thread_id AND t.page = m.total_pages
      LEFT JOIN post_cache p ON p.site_id = t.site_id
        AND p.thread_id = t.thread_id AND p.sort_key = t.last_sort_key
        AND p.is_deleted = 0
      WHERE m.site_id = ? AND m.thread_id = ?
    ''',
          variables: [Variable(siteId), Variable(threadId)],
        )
        .getSingleOrNull();
    final seen = lastReadReplyCount ?? tail?.read<int>('reply_count');
    final existing = await _readRow(threadId);
    final date = now.toIso8601String().substring(0, 10);
    final daily = await _dayRow(threadId, date);
    final previous = daily == null ? null : ReadOrigin.fromWire(daily.origin);
    final merged = previous?.mergeHigherIntent(origin) ?? origin;
    final times = daily == null
        ? <String, int>{}
        : fullReadSeconds(daily.fullSeconds, previous!, daily.activeSeconds);
    if (!preview && origin != ReadOrigin.peek) {
      times.update(
        origin.wire,
        (n) => n + safeDelta,
        ifAbsent: () => safeDelta,
      );
    }
    final evidence = jsonEncode(times);
    final version = (existing?.readVersion ?? 0) + 1;
    final freeze = preview && lastReadPostId == null;
    final state = ReadStateRow(
      siteId: siteId,
      threadId: threadId,
      origin: merged.wire,
      fullSeconds: evidence,
      readVersion: version,
      markedUnread: false,
      lastReadPostId: lastReadPostId ?? existing?.lastReadPostId,
      lastReadSortKey: lastReadSortKey ?? existing?.lastReadSortKey,
      lastOpenedAtMs: nowMs,
      lastReadReplyCount: seen ?? existing?.lastReadReplyCount,
      lastTailPage: freeze
          ? existing?.lastTailPage
          : tail?.readNullable<int>('total_pages'),
      lastTailPostId: freeze
          ? existing?.lastTailPostId
          : preview
          ? lastReadPostId
          : tail?.readNullable<String>('post_id'),
      activeSeconds: (existing?.activeSeconds ?? 0) + safeDelta,
    );
    final log = DailyReadLogRow(
      siteId: siteId,
      threadId: threadId,
      dateKey: date,
      origin: merged.wire,
      fullSeconds: evidence,
      readVersion: version,
      firstOpenedAtMs: daily?.firstOpenedAtMs ?? nowMs,
      lastOpenedAtMs: nowMs,
      lastReplyCountSeen: state.lastReadReplyCount,
      lastReadPostId: state.lastReadPostId,
      activeSeconds: (daily?.activeSeconds ?? 0) + safeDelta,
    );
    // Typed writes notify both Drift streams, including on rollback/restore.
    await db
        .into(db.readStateTable)
        .insertOnConflictUpdate(state.toCompanion(false));
    await db
        .into(db.dailyReadLogTable)
        .insertOnConflictUpdate(log.toCompanion(false));
    return PeekReadReceipt._(existing, daily, state, log);
  }

  Future<List<DailyReadLogRow>> loadDailyReads(String dateKey) async {
    final rows = await (db.select(
      db.dailyReadLogTable,
    )..where((t) => t.siteId.equals(siteId) & t.dateKey.equals(dateKey))).get();
    if (rows.isNotEmpty) return rows;
    final day = DateTime.parse(dateKey);
    final next = DateTime(day.year, day.month, day.day + 1);
    final legacy =
        await (db.select(db.readStateTable)..where(
              (t) =>
                  t.siteId.equals(siteId) &
                  t.lastOpenedAtMs.isBetweenValues(
                    day.millisecondsSinceEpoch,
                    next.millisecondsSinceEpoch - 1,
                  ),
            ))
            .get();
    return [
      for (final row in legacy)
        DailyReadLogRow(
          siteId: siteId,
          dateKey: dateKey,
          threadId: row.threadId,
          firstOpenedAtMs: row.lastOpenedAtMs,
          origin: row.origin,
          fullSeconds: row.fullSeconds,
          readVersion: row.readVersion,
          lastOpenedAtMs: row.lastOpenedAtMs,
          lastReplyCountSeen: row.lastReadReplyCount,
          lastReadPostId: row.lastReadPostId,
          activeSeconds: row.activeSeconds,
        ),
    ];
  }

  /// Loads recent mirrored replies authored by the current user (pure local).
  Future<List<({String threadId, String threadTitle, String excerpt})>>
  loadRecentMyReplies({int limit = 20}) async {
    final rows =
        await (db.select(db.myPostMirrorTable)
              ..where((t) => t.siteId.equals(siteId))
              ..orderBy([(t) => OrderingTerm.asc(t.pageOrder)])
              ..limit(limit))
            .get();
    return <({String threadId, String threadTitle, String excerpt})>[
      for (final r in rows)
        (threadId: r.threadId, threadTitle: r.threadTitle, excerpt: r.excerpt),
    ];
  }

  /// Recent read entries joined with `thread_meta` (for Desktop Idle Editorial Cover).
  Future<List<RecentReadEntry>> loadRecentReadEntries({int limit = 5}) async {
    final items = await ProfileStatsStore(
      db,
      catalog: catalog,
    ).loadFootprint(siteId, limit: limit);
    return [
      for (final item in items)
        RecentReadEntry(
          threadId: item.threadId,
          boardId: item.boardId,
          title: item.title,
          authorName: item.authorName,
          lastReadPostId: item.lastReadPostId,
          lastOpenedAt: item.lastOpenedAt,
          replyCount: item.replyCount,
        ),
    ];
  }

  /// Loads cached recent threads across boards (powers Hot Radar & Daily Digest).
  Future<List<ThreadSummary>> loadRecentCachedThreads({
    List<String>? boardIds,
    Duration? since,
    int limit = 200,
  }) async {
    final query = db.select(db.threadMetaTable)
      ..where((t) {
        Expression<bool> expr = t.siteId.equals(siteId);
        if (boardIds != null) {
          expr = expr & t.boardId.isIn(boardIds);
        }
        if (since != null) {
          final cutoff = _clock().subtract(since).millisecondsSinceEpoch;
          expr = expr & t.lastPostAtMs.isBiggerOrEqualValue(cutoff);
        }
        return expr;
      })
      ..orderBy([(t) => OrderingTerm.desc(t.lastPostAtMs)])
      ..limit(limit);
    final rows = await query.get();
    return rows.map(_metaRowToSummary).toList();
  }

  /// Pure-local search over cached thread titles/authors for agent tool `search_forum_cache`.
  Future<List<ThreadSummary>> searchCachedThreads({
    required String query,
    String? boardId,
    bool soldOnly = false,
    int limit = 15,
  }) async {
    final terms = query
        .trim()
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .where((t) => t.isNotEmpty)
        .toList();
    if (terms.isEmpty || limit <= 0) return const <ThreadSummary>[];
    final normalizedBoard = boardId?.trim();
    final q = db.select(db.threadMetaTable)
      ..where((t) {
        Expression<bool> expr = t.siteId.equals(siteId);
        if (normalizedBoard != null && normalizedBoard.isNotEmpty) {
          expr = expr & t.boardId.equals(normalizedBoard);
        }
        // Push literal case-insensitive substring filters into SQLite so older
        // matching threads beyond the most-recent N rows are never missed.
        for (final term in terms) {
          final inTitle = t.title.lower().contains(term);
          final inAuthor = t.authorName.lower().contains(term);
          expr = expr & (inTitle | inAuthor);
        }
        return expr;
      })
      ..orderBy([(t) => OrderingTerm.desc(t.lastPostAtMs)]);
    if (!soldOnly) {
      q.limit(limit);
    }
    final rows = await q.get();
    final matched = <ThreadSummary>[];
    for (final row in rows) {
      final haystack = '${row.title} ${row.authorName}'.toLowerCase();
      if (!terms.every(haystack.contains)) continue;
      final summary = _metaRowToSummary(row);
      if (soldOnly && summary.tradeSignal?.kind != TradeKind.sold) continue;
      matched.add(summary);
      if (matched.length >= limit) break;
    }
    return matched;
  }

  /// Computes incremental board changes since [since] by combining `thread_meta`,
  /// `thread_stat_snapshot` reply velocity, and `read_state`.
  ///
  /// - Always skips sticky threads (`isSticky == true`).
  /// - Distinguishes true new threads from bumped old threads via monotonic Discuz
  ///   `tid > prevMaxTid` (intraday) or `createdDate >= sinceLocalDayStart` (first edition).
  /// - Treats any 2-snapshot interval (`spanHours >= 0.08`) as measured even when
  ///   `delta == 0` (velocity `0.0`), never falling back to age-based estimation.
  /// - Removes the 7-day `ageHours` cap on fallback estimation and applies gravity
  ///   decay + `replyCount >= 5` so ancient mega-threads never trigger false surges.
  /// - Supports cross-edition deduplication via [previouslyReportedReplyCounts].
  Future<BoardDeltaSnapshot> loadBoardDelta({
    List<String>? boardIds,
    required DateTime since,
    bool unreadOnly = false,
    double minVelocity = 1.5,
    int minReadDelta = 5,
    int minSurgingReplies = 5,
    int minReportedDelta = 10,
    int? prevMaxTid,
    Map<String, int> previouslyReportedReplyCounts = const <String, int>{},
    int limit = 250,
  }) async {
    final sinceUtc = since.toUtc();
    // Discuz! 7.2 date-only `createdDate` is stored as UTC midnight for the
    // forum calendar day (UTC+8). Compare in UTC calendar-day space so western
    // local timezones never shift `createdDate` back a day.
    final sinceForumDay = sinceUtc.add(const Duration(hours: 8));
    final sinceDayStartUtc = DateTime.utc(
      sinceForumDay.year,
      sinceForumDay.month,
      sinceForumDay.day,
    );
    final sinceMs = sinceUtc.millisecondsSinceEpoch;
    final sinceDayMs = sinceDayStartUtc.millisecondsSinceEpoch;
    final nowUtc = _clock().toUtc();

    final rows =
        await (db.select(db.threadMetaTable)
              ..where((t) {
                Expression<bool> expr =
                    t.siteId.equals(siteId) &
                    t.isSticky.equals(false) &
                    (t.lastPostAtMs.isBiggerOrEqualValue(sinceMs) |
                        t.createdDateMs.isBiggerOrEqualValue(sinceDayMs));
                if (boardIds != null && boardIds.isNotEmpty) {
                  expr = expr & t.boardId.isIn(boardIds);
                }
                return expr;
              })
              ..orderBy([(t) => OrderingTerm.desc(t.lastPostAtMs)])
              ..limit(600))
            .get();

    if (rows.isEmpty) {
      return const BoardDeltaSnapshot(
        newThreads: <ThreadSummary>[],
        surgingThreads: <SurgingThreadEntry>[],
        updatedReadThreads: <UpdatedReadThreadEntry>[],
        totalScanned: 0,
        totalNew: 0,
        totalSurging: 0,
        totalUpdatedRead: 0,
      );
    }

    final summaries = <ThreadSummary>[];
    int? maxTid = prevMaxTid;
    for (final row in rows) {
      final summary = _metaRowToSummary(row);
      if (summary.isSticky) continue;
      summaries.add(summary);
      final parsedTid = int.tryParse(summary.id);
      if (parsedTid != null && (maxTid == null || parsedTid > maxTid)) {
        maxTid = parsedTid;
      }
    }

    if (summaries.isEmpty) {
      return BoardDeltaSnapshot(
        newThreads: const <ThreadSummary>[],
        surgingThreads: const <SurgingThreadEntry>[],
        updatedReadThreads: const <UpdatedReadThreadEntry>[],
        totalScanned: 0,
        totalNew: 0,
        totalSurging: 0,
        totalUpdatedRead: 0,
        maxObservedTid: maxTid,
      );
    }

    final ids = summaries.map((t) => t.id).toList();
    final readRows = await (db.select(
      db.readStateTable,
    )..where((t) => t.siteId.equals(siteId) & t.threadId.isIn(ids))).get();
    final readById = <String, ReadStateRow>{
      for (final r in readRows) r.threadId: r,
    };
    final snapshots = await loadStatSnapshots(
      ids,
      lookback: const Duration(hours: 24),
    );

    final newThreads = <ThreadSummary>[];
    final surging = <SurgingThreadEntry>[];
    final updatedRead = <UpdatedReadThreadEntry>[];
    final alreadyReported = <String>{};

    for (final t in summaries) {
      final read = readById[t.id];
      final isUnread =
          read == null ||
          (read.lastReadReplyCount != null &&
              t.replyCount > read.lastReadReplyCount!);

      final prevReportedReplies = previouslyReportedReplyCounts[t.id];
      final reportedWithoutSignificantDelta =
          prevReportedReplies != null &&
          (t.replyCount - prevReportedReplies) < minReportedDelta;
      if (reportedWithoutSignificantDelta) {
        alreadyReported.add(t.id);
      }

      final tid = int.tryParse(t.id);
      final createdUtc = t.createdDate.toUtc();
      final createdDayUtc = DateTime.utc(
        createdUtc.year,
        createdUtc.month,
        createdUtc.day,
      );
      final isTrueNew = prevMaxTid != null && prevMaxTid > 0 && tid != null
          ? tid > prevMaxTid
          : !createdDayUtc.isBefore(sinceDayStartUtc);

      if (isTrueNew && (!unreadOnly || isUnread)) {
        newThreads.add(t);
      }

      if (read != null &&
          read.lastReadReplyCount != null &&
          !reportedWithoutSignificantDelta) {
        final delta = t.replyCount - read.lastReadReplyCount!;
        if (delta >= minReadDelta) {
          updatedRead.add(
            UpdatedReadThreadEntry(
              thread: t,
              deltaReplies: delta,
              lastReadPostId: read.lastReadPostId,
            ),
          );
        }
      }

      if (unreadOnly && !isUnread) continue;
      if (reportedWithoutSignificantDelta) continue;

      final pts = snapshots[t.id];
      double rph = 0;
      var measured = false;
      if (pts != null && pts.length >= 2) {
        final first = pts.first;
        final last = pts.last;
        final spanHours =
            last.timestamp.difference(first.timestamp).inSeconds / 3600.0;
        if (spanHours >= 0.08) {
          final delta = last.replyCount - first.replyCount;
          rph = delta > 0 ? delta / spanHours : 0.0;
          measured = true;
        }
      }
      if (!measured && t.replyCount >= minSurgingReplies) {
        final rawAgeHours =
            nowUtc.difference(t.createdDate.toUtc()).inMinutes / 60.0;
        final ageHours = rawAgeHours < 0.5 ? 0.5 : rawAgeHours;
        // True uncapped thread age with gentle time decay so multi-month /
        // multi-year mega-threads never falsely appear as "surging".
        final gravityDecay = ageHours <= 24.0
            ? 1.0
            : 24.0 / (24.0 + (ageHours - 24.0) * 1.5);
        rph = (t.replyCount / ageHours) * gravityDecay;
      }
      if (rph >= minVelocity && t.replyCount >= minSurgingReplies) {
        surging.add(
          SurgingThreadEntry(
            thread: t,
            repliesPerHour: rph,
            measured: measured,
          ),
        );
      }
    }

    int compareTidDesc(ThreadSummary a, ThreadSummary b) {
      final aRep = alreadyReported.contains(a.id) ? 1 : 0;
      final bRep = alreadyReported.contains(b.id) ? 1 : 0;
      if (aRep != bRep) return aRep.compareTo(bRep);
      final ta = int.tryParse(a.id);
      final tb = int.tryParse(b.id);
      if (ta != null && tb != null && ta != tb) return tb.compareTo(ta);
      return b.lastPostAt.compareTo(a.lastPostAt);
    }

    newThreads.sort(compareTidDesc);
    surging.sort((a, b) => b.repliesPerHour.compareTo(a.repliesPerHour));
    updatedRead.sort((a, b) => b.deltaReplies.compareTo(a.deltaReplies));

    final effectiveLimit = limit <= 0 ? 250 : limit;
    return BoardDeltaSnapshot(
      newThreads: newThreads.take(effectiveLimit).toList(),
      surgingThreads: surging.take(effectiveLimit).toList(),
      updatedReadThreads: updatedRead.take(effectiveLimit).toList(),
      totalScanned: summaries.length,
      totalNew: newThreads.length,
      totalSurging: surging.length,
      totalUpdatedRead: updatedRead.length,
      maxObservedTid: maxTid,
      alreadyReportedThreadIds: Set<String>.unmodifiable(alreadyReported),
    );
  }

  /// Pure-local cross-time memory search over `ai_summary`, `ai_living_artifact`,
  /// and `daily_read_log` (zero network I/O).
  Future<List<LocalMemoryHit>> searchLocalMemory({
    required String query,
    String scope = 'all',
    int days = 60,
    int limit = 15,
  }) async {
    final terms = query
        .trim()
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .where((t) => t.isNotEmpty)
        .toList();
    if (terms.isEmpty || limit <= 0) return const <LocalMemoryHit>[];
    final cutoffMs = _clock()
        .toUtc()
        .subtract(Duration(days: days.clamp(1, 3650)))
        .millisecondsSinceEpoch;
    final normalizedScope = scope.trim().toLowerCase();
    final hits = <LocalMemoryHit>[];

    bool matches(String text) {
      final lower = text.toLowerCase();
      return terms.every(lower.contains);
    }

    String snippetFor(String text) {
      final clean = text.replaceAll(RegExp(r'\s+'), ' ').trim();
      final runes = clean.runes.toList();
      if (runes.length <= 180) return clean;
      return '${String.fromCharCodes(runes.take(180))}…';
    }

    String formatDate(int ms) => DateTime.fromMillisecondsSinceEpoch(
      ms,
      isUtc: true,
    ).toLocal().toIso8601String().substring(0, 10);

    if (normalizedScope == 'all' || normalizedScope == 'summaries') {
      final rows =
          await (db.select(db.aiSummaryTable)
                ..where(
                  (t) =>
                      t.siteId.equals(siteId) &
                      t.createdAtMs.isBiggerOrEqualValue(cutoffMs),
                )
                ..orderBy([(t) => OrderingTerm.desc(t.createdAtMs)])
                ..limit(120))
              .get();
      for (final row in rows) {
        final meta = await _readThreadMeta(row.threadId);
        final title = meta?.title ?? '帖子 #${row.threadId}';
        if (!matches('$title ${row.summaryMd}')) continue;
        hits.add(
          LocalMemoryHit(
            sourceType: 'summary',
            title: title,
            dateKey: formatDate(row.createdAtMs),
            snippet: snippetFor(row.summaryMd),
            threadId: row.threadId,
          ),
        );
        if (hits.length >= limit) return hits;
      }
    }

    if (normalizedScope == 'all' || normalizedScope == 'editions') {
      final rows =
          await (db.select(db.aiLivingArtifactTable)
                ..where(
                  (t) =>
                      t.siteId.equals(siteId) &
                      t.updatedAtMs.isBiggerOrEqualValue(cutoffMs),
                )
                ..orderBy([(t) => OrderingTerm.desc(t.updatedAtMs)])
                ..limit(120))
              .get();
      for (final row in rows) {
        if (!matches('${row.title} ${row.brief} ${row.payloadJson}')) continue;
        var snippet = row.brief;
        try {
          final decoded = jsonDecode(row.payloadJson);
          if (decoded is Map) {
            final summary = decoded['summaryMd']?.toString() ?? '';
            if (summary.isNotEmpty) {
              snippet = summary;
            } else if (decoded['timelineEntries'] is List &&
                (decoded['timelineEntries'] as List).isNotEmpty) {
              final first = (decoded['timelineEntries'] as List).first;
              if (first is Map && first['markdown'] is String) {
                snippet = first['markdown'] as String;
              }
            }
          }
        } catch (_) {}
        hits.add(
          LocalMemoryHit(
            sourceType: 'artifact',
            title: row.title,
            dateKey: row.dateKey ?? formatDate(row.updatedAtMs),
            snippet: snippetFor(snippet),
            artifactId: row.id,
          ),
        );
        if (hits.length >= limit) return hits;
      }
    }

    if (normalizedScope == 'all' || normalizedScope == 'footprint') {
      final rows =
          await (db.select(db.dailyReadLogTable)
                ..where(
                  (t) =>
                      t.siteId.equals(siteId) &
                      t.lastOpenedAtMs.isBiggerOrEqualValue(cutoffMs),
                )
                ..orderBy([(t) => OrderingTerm.desc(t.lastOpenedAtMs)])
                ..limit(200))
              .get();
      final seenThreads = <String>{};
      for (final row in rows) {
        if (!seenThreads.add(row.threadId)) continue;
        final meta = await _readThreadMeta(row.threadId);
        if (meta == null) continue;
        if (!matches('${meta.title} ${meta.authorName}')) continue;
        hits.add(
          LocalMemoryHit(
            sourceType: 'footprint',
            title: meta.title,
            dateKey: row.dateKey,
            snippet: '作者 ${meta.authorName} · ${meta.replyCount} 回复',
            threadId: row.threadId,
          ),
        );
        if (hits.length >= limit) return hits;
      }
    }

    return hits;
  }

  /// Searches remote forum threads when the adapter implements [SearchForumAdapter],
  /// merging and deduplicating with local cache; degrades transparently to local
  /// [searchCachedThreads] when the adapter lacks remote search.
  Future<({ForumSearchPage page, bool remoteUsed, String? fallbackNote})>
  searchRemoteThreads(
    ForumSearchQuery query, {
    ForumCancellation? cancellation,
  }) async {
    final source = adapter;
    if (source is! SearchForumAdapter) {
      final local = await searchCachedThreads(
        query: query.keyword,
        boardId: query.boardId,
        limit: 20,
      );
      return (
        page: ForumSearchPage(items: local, totalCount: local.length),
        remoteUsed: false,
        fallbackNote: '当前论坛适配器未启用远端搜索，已自动切换本地缓存结果。',
      );
    }

    final remotePage = await _searchRemote(
      source,
      query,
      cancellation: cancellation,
    );
    // Local matches join the first page only. Later pages are the forum's own.
    final local =
        query.keyword.trim().isEmpty || (query.pagePath ?? '').isNotEmpty
        ? const <ThreadSummary>[]
        : await searchCachedThreads(
            query: query.keyword,
            boardId: query.boardId,
            limit: 15,
          );
    final merged = <ThreadSummary>[];
    final seen = <String>{};
    for (final t in <ThreadSummary>[...remotePage.items, ...local]) {
      if (seen.add(t.id)) {
        merged.add(t);
      }
    }
    return (
      page: ForumSearchPage(
        items: List<ThreadSummary>.unmodifiable(merged),
        totalCount: remotePage.totalCount,
        nextPagePath: remotePage.nextPagePath,
      ),
      remoteUsed: true,
      fallbackNote: null,
    );
  }

  /// preserving explicit separation between the local and remote tracks in UI.
  Future<ForumSearchPage> searchForumRemoteOnly(
    ForumSearchQuery query, {
    ForumCancellation? cancellation,
    bool force = false,
  }) async {
    final source = adapter;
    if (source is! SearchForumAdapter) {
      throw const ParseException('当前论坛适配器暂不支持远端搜索');
    }
    return _searchRemote(
      source,
      query,
      cancellation: cancellation,
      force: force,
    );
  }

  /// Identical queries share one request and reuse a recent success, which
  /// also keeps repeated searches clear of the forum's flood control.
  /// [force] (an explicit search) skips the memo and in-flight responses.
  Future<ForumSearchPage> _searchRemote(
    SearchForumAdapter source,
    ForumSearchQuery query, {
    ForumCancellation? cancellation,
    bool force = false,
  }) async {
    final key = [
      query.keyword.trim(),
      query.boardId,
      query.days,
      query.sort.name,
      query.searchType.name,
      query.filter.name,
      query.authorName,
      query.pagePath,
    ].join('\u0001');
    final cached = force ? null : _remoteSearchCache.get(key);
    if (cached != null) return cached;
    final page = await _coalesce(
      _remoteSearchFlights,
      key,
      (shared) => source.searchThreads(query, cancellation: shared),
      cancellation: cancellation,
      joinDispatched: !force,
    );
    _remoteSearchCache.put(key, page);
    return page;
  }

  /// Resolves a remote post ID (`gotopost.php?pid=...`) into `(threadId, page)`.
  Future<({String threadId, int? page})?> resolveRemotePostLocation(
    String postId, {
    ForumCancellation? cancellation,
  }) async {
    // Fast-path: check local post_cache first (zero network).
    final cached =
        await (db.select(db.postCacheTable)
              ..where((t) => t.siteId.equals(siteId) & t.postId.equals(postId)))
            .getSingleOrNull();
    if (cached != null) {
      return (threadId: cached.threadId, page: null);
    }
    final source = adapter;
    if (source is! SearchForumAdapter) return null;
    final known = _postLocationCache.get(postId);
    if (known != null) return known;
    final resolved = await _coalesce(
      _postLocationFlights,
      postId,
      (shared) => source.resolvePostLocation(postId, cancellation: shared),
      cancellation: cancellation,
    );
    if (resolved != null) _postLocationCache.put(postId, resolved);
    return resolved;
  }

  /// Batch-loads local-only metadata, OP excerpt, and reading breakpoint for
  /// referenced thread IDs (strictly zero network requests).
  Future<Map<String, CachedThreadLinkMeta>> loadCachedThreadLinkMetas(
    Iterable<String> threadIds,
  ) async {
    final allIds = threadIds
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toSet()
        .toList(growable: false);
    if (allIds.isEmpty) return const <String, CachedThreadLinkMeta>{};
    // Cap batch size well below SQLITE_MAX_VARIABLE_NUMBER (999) for safety.
    final ids = allIds.length > 100 ? allIds.sublist(0, 100) : allIds;

    final metaRows = await (db.select(
      db.threadMetaTable,
    )..where((t) => t.siteId.equals(siteId) & t.threadId.isIn(ids))).get();
    if (metaRows.isEmpty) return const <String, CachedThreadLinkMeta>{};

    final foundIds = metaRows.map((r) => r.threadId).toList(growable: false);
    final readRows = await (db.select(
      db.readStateTable,
    )..where((t) => t.siteId.equals(siteId) & t.threadId.isIn(foundIds))).get();
    final readByTid = <String, ReadStateRow>{
      for (final row in readRows) row.threadId: row,
    };

    // Fetch OP post plain_text (floor == 1) and any referenced lastReadPostId floor.
    final wantedLastPostIds = readRows
        .map((r) => r.lastReadPostId)
        .whereType<String>()
        .where((id) => id.isNotEmpty)
        .toSet();

    final opRows =
        await (db.select(db.postCacheTable)..where(
              (t) =>
                  t.siteId.equals(siteId) &
                  t.threadId.isIn(foundIds) &
                  t.floor.equals(1) &
                  t.isDeleted.equals(false),
            ))
            .get();
    final opExcerptByTid = <String, String>{};
    for (final row in opRows) {
      final raw = row.plainText.isNotEmpty
          ? row.plainText
          : ContentCodec.decode(row.contentJson).plainText();
      final clean = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (clean.isNotEmpty) {
        final runes = clean.runes.toList();
        opExcerptByTid[row.threadId] = runes.length <= 120
            ? clean
            : '${String.fromCharCodes(runes.take(120))}…';
      }
    }

    final lastReadFloorByPostId = <String, int>{};
    if (wantedLastPostIds.isNotEmpty) {
      final postRows =
          await (db.select(db.postCacheTable)..where(
                (t) =>
                    t.siteId.equals(siteId) &
                    t.postId.isIn(wantedLastPostIds.toList(growable: false)),
              ))
              .get();
      for (final row in postRows) {
        if (row.floor != null) {
          lastReadFloorByPostId[row.postId] = row.floor!;
        }
      }
    }

    final out = <String, CachedThreadLinkMeta>{};
    for (final row in metaRows) {
      final read = readByTid[row.threadId];
      final lastPid = read?.lastReadPostId;
      out[row.threadId] = CachedThreadLinkMeta(
        threadId: row.threadId,
        title: row.title,
        boardId: row.boardId,
        authorName: row.authorName,
        replyCount: row.replyCount,
        opExcerpt: opExcerptByTid[row.threadId],
        lastReadPostId: lastPid,
        lastReadFloor: lastPid == null ? null : lastReadFloorByPostId[lastPid],
      );
    }
    return out;
  }

  /// Loads stat snapshots for velocity calculation in Hot Radar & Daily Catchup.
  Future<Map<String, List<ThreadStatPoint>>> loadStatSnapshots(
    List<String> threadIds, {
    Duration lookback = const Duration(hours: 24),
    int? sinceMs,
  }) async {
    if (threadIds.isEmpty) return const <String, List<ThreadStatPoint>>{};
    final cutoff =
        sinceMs ?? _clock().subtract(lookback).millisecondsSinceEpoch;
    final rows =
        await (db.select(db.threadStatSnapshotTable)
              ..where(
                (t) =>
                    t.siteId.equals(siteId) &
                    t.threadId.isIn(threadIds) &
                    t.tsMs.isBiggerOrEqualValue(cutoff),
              )
              ..orderBy([(t) => OrderingTerm.asc(t.tsMs)]))
            .get();
    final map = <String, List<ThreadStatPoint>>{};
    for (final row in rows) {
      map
          .putIfAbsent(row.threadId, () => <ThreadStatPoint>[])
          .add(
            ThreadStatPoint(
              threadId: row.threadId,
              timestamp: DateTime.fromMillisecondsSinceEpoch(
                row.tsMs,
                isUtc: true,
              ),
              replyCount: row.replyCount,
              viewCount: row.viewCount,
            ),
          );
    }
    return map;
  }

  /// Pure-local query of non-sticky threads active in `(fromMs, toMs]`.
  /// When [allowLaterActivity] is true, includes threads with
  /// `lastPostAtMs > fromMs` and `createdAtMs <= toMs` so past-day recaps do
  /// not lose threads that also received replies on subsequent days.
  /// A non-positive [limit] includes all matching threads.
  Future<List<ThreadSummary>> loadThreadsActiveInWindow({
    required List<String> boardIds,
    required int fromMs,
    required int toMs,
    bool allowLaterActivity = false,
    int limit = 300,
  }) async {
    final query = db.select(db.threadMetaTable)
      ..where((t) {
        Expression<bool> expr =
            t.siteId.equals(siteId) &
            t.isSticky.equals(false) &
            t.lastPostAtMs.isBiggerThanValue(fromMs);
        if (allowLaterActivity) {
          expr = expr & t.createdDateMs.isSmallerOrEqualValue(toMs);
        } else {
          expr = expr & t.lastPostAtMs.isSmallerOrEqualValue(toMs);
        }
        if (boardIds.isNotEmpty) {
          expr = expr & t.boardId.isIn(boardIds);
        }
        return expr;
      })
      ..orderBy([(t) => OrderingTerm.desc(t.lastPostAtMs)]);
    if (limit > 0) query.limit(limit);
    final rows = await query.get();
    return rows.map(_metaRowToSummary).toList();
  }

  /// Stage 0 and the local activity bar share the same window boundaries.
  /// Project only timestamps and counts, never the post content or raw HTML.
  Future<Map<String, CatchupCacheStats>> loadCatchupCacheStats(
    List<String> threadIds, {
    required CatchupWindow window,
    void Function()? checkCancelled,
  }) async {
    final posts = db.postCacheTable;
    final earlier = posts.postedAtMs.count(
      filter: posts.postedAtMs.isBetweenValues(1, window.fromMs),
    );
    final op = posts.postedAtMs.min(
      filter: posts.floor.equals(1) & posts.postedAtMs.isBiggerThanValue(0),
    );
    final count = posts.postedAtMs.count(
      filter:
          posts.postedAtMs.isBiggerThanValue(window.fromMs) &
          posts.postedAtMs.isSmallerOrEqualValue(window.toMs),
    );
    final result = <String, CatchupCacheStats>{};
    for (var start = 0; start < threadIds.length; start += 400) {
      checkCancelled?.call();
      final query = db.selectOnly(posts)
        ..addColumns([posts.threadId, earlier, op, count])
        ..where(
          posts.siteId.equals(siteId) &
              posts.isDeleted.equals(false) &
              posts.threadId.isIn(threadIds.skip(start).take(400)),
        )
        ..groupBy([posts.threadId]);
      for (final row in await query.get()) {
        result[row.read(posts.threadId)!] = CatchupCacheStats(
          opMs: row.read(op),
          hasPriorPost: row.read(earlier)! > 0,
          windowPostCount: row.read(count)!,
        );
      }
    }
    return result;
  }

  /// Read only local metadata and timestamp aggregates, never decode post IR.
  Future<({int newCount, int repliedCount})> countLocalWindowActivityBreakdown({
    required List<String> boardIds,
    required int fromMs,
    required int toMs,
    required String todayDateKey,
    int? prevMaxTid,
    Set<String> previouslyCovered = const {},
  }) async {
    final window = CatchupWindow(
      dateKey: todayDateKey,
      fromMs: fromMs,
      toMs: toMs,
      todayStartMs: dayWindowMsForDateKey(todayDateKey).startMs,
    );
    final threads = await loadThreadsActiveInWindow(
      boardIds: boardIds,
      fromMs: fromMs,
      toMs: toMs,
      limit: 0,
    );
    final ids = threads.map((t) => t.id).toList();
    final stats = await loadCatchupCacheStats(ids, window: window);
    // Match the catchup pipeline's snapshot lookback. Only project IDs here,
    // not every velocity sample, and exclude snapshots written during sync.
    final prior = <String>{};
    final snapshots = db.threadStatSnapshotTable;
    final since = fromMs - kCatchupSnapshotLookback.inMilliseconds;
    for (var start = 0; start < ids.length; start += 400) {
      final query = db.selectOnly(snapshots, distinct: true)
        ..addColumns([snapshots.threadId])
        ..where(
          snapshots.siteId.equals(siteId) &
              snapshots.threadId.isIn(ids.skip(start).take(400)) &
              snapshots.tsMs.isBetweenValues(since < 1 ? 1 : since, fromMs),
        );
      prior.addAll(await query.map((r) => r.read(snapshots.threadId)!).get());
    }
    final fresh = threads
        .where(
          (t) => isNewCatchupThread(
            thread: t,
            window: window,
            hasPriorPost: stats[t.id]?.hasPriorPost ?? false,
            hasPriorSnapshot: prior.contains(t.id),
            opMs: stats[t.id]?.opMs,
            prevMaxTid: prevMaxTid,
            previouslyCovered: previouslyCovered.contains(t.id),
          ),
        )
        .length;
    return (newCount: fresh, repliedCount: threads.length - fresh);
  }

  /// Pure-local count of non-sticky threads with `lastPostAtMs ∈ (fromMs, toMs]`.
  Future<int> countLocalActiveThreadsInWindow({
    required List<String> boardIds,
    required int fromMs,
    required int toMs,
  }) async {
    final countExpr = db.threadMetaTable.threadId.count();
    final query = db.selectOnly(db.threadMetaTable)
      ..addColumns([countExpr])
      ..where(
        db.threadMetaTable.siteId.equals(siteId) &
            db.threadMetaTable.isSticky.equals(false) &
            db.threadMetaTable.lastPostAtMs.isBiggerThanValue(fromMs) &
            db.threadMetaTable.lastPostAtMs.isSmallerOrEqualValue(toMs) &
            (boardIds.isNotEmpty
                ? db.threadMetaTable.boardId.isIn(boardIds)
                : const Constant<bool>(true)),
      );
    final row = await query.getSingle();
    return row.read(countExpr) ?? 0;
  }

  /// Footprint labels never need a post body or a full thread summary.
  Future<Map<String, ({String title, String boardId, int replyCount})>>
  footprintMetadata(Iterable<String> ids) async {
    final result = <String, ({String title, String boardId, int replyCount})>{};
    final keys = ids.toSet().toList();
    final table = db.threadMetaTable;
    for (var i = 0; i < keys.length; i += 800) {
      final part = keys.sublist(i, (i + 800).clamp(0, keys.length));
      final query = db.selectOnly(table)
        ..addColumns([
          table.threadId,
          table.boardId,
          table.title,
          table.replyCount,
        ])
        ..where(table.siteId.equals(siteId) & table.threadId.isIn(part));
      for (final row in await query.get()) {
        result[row.read(table.threadId)!] = (
          title: row.read(table.title)!,
          boardId: row.read(table.boardId)!,
          replyCount: row.read(table.replyCount)!,
        );
      }
    }
    return result;
  }

  Future<Set<String>> interactedThreads(Iterable<String> ids) async {
    final result = <String>{};
    final all = ids.toSet().toList();
    for (var i = 0; i < all.length; i += 150) {
      final part = all.sublist(i, (i + 150).clamp(0, all.length));
      const tables = [
        'forum_favorite_thread',
        'local_post_note',
        'local_post_highlight',
        'my_post_mirror',
        'authored_post_source',
      ];
      final placeholders = List.filled(part.length, '?').join(',');
      final rows = await db
          .customSelect(
            tables
                .map(
                  (name) =>
                      'SELECT thread_id FROM $name WHERE site_id=? AND thread_id IN ($placeholders)',
                )
                .join(' UNION '),
            variables: [
              for (final _ in tables) ...[
                Variable(siteId),
                for (final id in part) Variable(id),
              ],
            ],
          )
          .get();
      result.addAll(rows.map((row) => row.read<String>('thread_id')));
    }
    return result;
  }

  /// Pure-local batch lookup of `read_state` rows for [threadIds].
  Future<Map<String, ReadStateRow>> loadReadStatesForThreads(
    List<String> threadIds,
  ) async {
    if (threadIds.isEmpty) return const <String, ReadStateRow>{};
    if (threadIds.length > 800) {
      final result = <String, ReadStateRow>{};
      for (var i = 0; i < threadIds.length; i += 800) {
        result.addAll(
          await loadReadStatesForThreads(
            threadIds.sublist(i, (i + 800).clamp(0, threadIds.length)),
          ),
        );
      }
      return result;
    }
    final rows =
        await (db.select(db.readStateTable)..where(
              (t) => t.siteId.equals(siteId) & t.threadId.isIn(threadIds),
            ))
            .get();
    return <String, ReadStateRow>{for (final r in rows) r.threadId: r};
  }

  /// Reactive stream of thread IDs that currently have an AI summary.
  Stream<Set<String>> watchSummarizedThreadIds(List<String> threadIds) {
    if (threadIds.isEmpty) {
      return Stream<Set<String>>.value(const <String>{});
    }
    final query = db.select(db.aiSummaryTable)
      ..where((t) => t.siteId.equals(siteId) & t.threadId.isIn(threadIds));
    return query.watch().map((rows) => rows.map((r) => r.threadId).toSet());
  }

  Future<_CachedList?> _readCachedThreadList(String boardId, int page) async {
    final snapshot =
        await (db.select(db.boardListPageTable)..where(
              (t) =>
                  t.siteId.equals(siteId) &
                  t.boardId.equals(boardId) &
                  t.page.equals(page),
            ))
            .getSingleOrNull();
    if (snapshot != null) {
      final decoded = _decodeBoardListPage(snapshot.resultJson);
      if (decoded != null &&
          decoded.boardId == boardId &&
          decoded.page == page &&
          decoded.mode == ThreadListMode.latest) {
        final trade = TradeExtension(
          catalog,
          enabled: tradeEnabled?.call() ?? true,
        );
        final subforums = catalog.children(boardId).toList();
        return (
          page: ThreadListPage(
            boardId: decoded.boardId,
            page: decoded.page,
            totalPages: decoded.totalPages,
            mode: decoded.mode,
            subforums: subforums.isNotEmpty ? subforums : decoded.subforums,
            threads: <ThreadSummary>[
              for (final t in decoded.threads)
                ThreadSummary(
                  id: t.id,
                  boardId: t.boardId,
                  title: t.title,
                  typeLabel: t.typeLabel,
                  authorName: t.authorName,
                  authorId: t.authorId,
                  createdDate: t.createdDate,
                  replyCount: t.replyCount,
                  viewCount: t.viewCount,
                  lastPostAt: t.lastPostAt,
                  lastPosterName: t.lastPosterName,
                  isSticky: t.isSticky,
                  hasImage: t.hasImage,
                  hasAttachment: t.hasAttachment,
                  isDigest: t.isDigest,
                  isRated: t.isRated,
                  titleStyle: t.titleStyle,
                  tradeSignal: trade.signal(
                    t.boardId,
                    t.title,
                    parsed: t.tradeSignal,
                  ),
                ),
            ],
          ),
          fetchedAt: DateTime.fromMillisecondsSinceEpoch(
            snapshot.fetchedAtMs,
            isUtc: true,
          ),
        );
      }
    }
    final rows =
        await (db.select(db.threadMetaTable)
              ..where(
                (t) =>
                    t.siteId.equals(siteId) &
                    t.boardId.equals(boardId) &
                    t.listPage.equals(page),
              )
              ..orderBy([
                (t) => OrderingTerm.desc(t.isSticky),
                (t) => OrderingTerm.desc(t.lastPostAtMs),
              ]))
            .get();
    if (rows.isEmpty) return null;

    var totalPages = page;
    int? latestFetchedMs;
    for (final row in rows) {
      if (row.listTotalPages != null && row.listTotalPages! > totalPages) {
        totalPages = row.listTotalPages!;
      }
      if (row.listFetchedAtMs != null &&
          (latestFetchedMs == null || row.listFetchedAtMs! > latestFetchedMs)) {
        latestFetchedMs = row.listFetchedAtMs!;
      }
    }

    final fallbackPage = ThreadListPage(
      boardId: boardId,
      page: page,
      totalPages: totalPages,
      subforums: catalog.children(boardId).toList(),
      threads: rows.map(_metaRowToSummary).toList(),
    );
    final fetchedAtMs = latestFetchedMs ?? _clock().millisecondsSinceEpoch;
    await db
        .into(db.boardListPageTable)
        .insertOnConflictUpdate(
          BoardListPageTableCompanion.insert(
            siteId: siteId,
            boardId: boardId,
            page: page,
            resultJson: jsonEncode(fallbackPage.toJson()),
            fetchedAtMs: fetchedAtMs,
          ),
        );
    return (
      page: fallbackPage,
      fetchedAt: latestFetchedMs == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(latestFetchedMs, isUtc: true),
    );
  }

  Future<void> _saveThreadListPage(
    ThreadListPage page, {
    bool filtered = false,
    bool commitOnly = false,
  }) async {
    final nowMs = _clock().millisecondsSinceEpoch;
    await db.transaction(() async {
      if (!filtered) {
        await _writeBoardListPageSnapshot(page, nowMs: nowMs);
        // Detach previous members of this list page without deleting thread_meta.
        await (db.update(db.threadMetaTable)..where(
              (t) =>
                  t.siteId.equals(siteId) &
                  t.boardId.equals(page.boardId) &
                  t.listPage.equals(page.page),
            ))
            .write(const ThreadMetaTableCompanion(listPage: Value<int?>(-1)));
      }
      await db.batch((batch) {
        for (final thread in page.threads) {
          final row = ThreadMetaTableCompanion.insert(
            siteId: siteId,
            threadId: thread.id,
            boardId: thread.boardId,
            title: thread.title,
            typeLabel: Value<String?>(thread.typeLabel),
            authorName: thread.authorName,
            authorId: thread.authorId,
            createdDateMs: thread.createdDate.toUtc().millisecondsSinceEpoch,
            replyCount: Value<int>(thread.replyCount),
            viewCount: Value<int>(thread.viewCount),
            lastPostAtMs: thread.lastPostAt.toUtc().millisecondsSinceEpoch,
            lastPosterName: thread.lastPosterName,
            isSticky: Value<bool>(thread.isSticky),
            hasImage: Value<bool>(thread.hasImage),
            hasAttachment: Value<bool>(thread.hasAttachment),
            isDigest: Value<bool>(thread.isDigest),
            isRated: Value<bool>(thread.isRated),
            titleStyleJson: Value<String?>(
              _encodeTitleStyle(thread.titleStyle),
            ),
            listPage: filtered ? const Value.absent() : Value<int?>(page.page),
            listTotalPages: filtered
                ? const Value.absent()
                : Value<int?>(page.totalPages),
            listFetchedAtMs: filtered
                ? const Value.absent()
                : Value<int?>(nowMs),
            fetchedAtMs: nowMs,
          );
          // Preserve detail-page freshness and page count. Applying a buffered
          // view must not regress newer global stats or sample velocity twice.
          batch.insert(
            db.threadMetaTable,
            row,
            onConflict: DoUpdate(
              (_) => commitOnly
                  ? ThreadMetaTableCompanion(
                      listPage: row.listPage,
                      listTotalPages: row.listTotalPages,
                      listFetchedAtMs: row.listFetchedAtMs,
                    )
                  : row.copyWith(fetchedAtMs: const Value.absent()),
            ),
          );
          if (commitOnly) continue;
          batch.insert(
            db.threadStatSnapshotTable,
            ThreadStatSnapshotTableCompanion.insert(
              siteId: siteId,
              threadId: thread.id,
              tsMs: nowMs,
              replyCount: thread.replyCount,
              viewCount: thread.viewCount,
            ),
            mode: InsertMode.insertOrReplace,
          );
        }
      });
    });
  }

  Future<void> _writeBoardListPageSnapshot(
    ThreadListPage page, {
    required int nowMs,
  }) async {
    if (page.page == 1) {
      await (db.delete(db.boardListPageTable)..where(
            (t) =>
                t.siteId.equals(siteId) &
                t.boardId.equals(page.boardId) &
                t.page.isBiggerThanValue(1),
          ))
          .go();
    }
    await db
        .into(db.boardListPageTable)
        .insertOnConflictUpdate(
          BoardListPageTableCompanion.insert(
            siteId: siteId,
            boardId: page.boardId,
            page: page.page,
            resultJson: jsonEncode(page.toJson()),
            fetchedAtMs: nowMs,
          ),
        );
  }

  ThreadListPage? _decodeBoardListPage(String rawJson) {
    try {
      final decoded = jsonDecode(rawJson);
      if (decoded is Map<String, Object?>) {
        return ThreadListPage.fromJson(decoded);
      }
    } catch (_) {
      // Fall back to thread_meta query if cached JSON is malformed.
    }
    return null;
  }

  /// Finds the cached `thread_page` interval for [locator] and the strictly
  /// fresher overlapping intervals whose floors it must not claim. Reads only
  /// small index rows, never post bodies.
  Future<({ThreadPageRow target, List<ThreadPageRow> fresher})?>
  _locateCachedPage(
    String threadId,
    PageLocator locator,
    ThreadMetaRow? meta,
  ) async {
    final allPages =
        await (db.select(db.threadPageTable)..where(
              (t) => t.siteId.equals(siteId) & t.threadId.equals(threadId),
            ))
            .get();
    if (allPages.isEmpty) return null;

    ThreadPageRow? targetPage;
    switch (locator) {
      case PageNumber(:final page):
        targetPage = allPages.where((row) => row.page == page).firstOrNull;
      case LastPage():
        final total = meta?.totalPages;
        if (total != null) {
          targetPage = allPages.where((row) => row.page == total).firstOrNull;
        }
      case ContainingPost(:final postId):
        final posts = db.postCacheTable;
        final sortKeyRow =
            await (db.selectOnly(posts)
                  ..addColumns(<Expression<Object>>[posts.sortKey])
                  ..where(
                    posts.siteId.equals(siteId) &
                        posts.threadId.equals(threadId) &
                        posts.postId.equals(postId),
                  ))
                .getSingleOrNull();
        final sortKey = sortKeyRow?.read(posts.sortKey);
        if (sortKey != null) {
          final covering =
              allPages
                  .where(
                    (p) =>
                        p.firstSortKey <= sortKey && sortKey <= p.lastSortKey,
                  )
                  .toList()
                ..sort((a, b) => b.fetchedAtMs.compareTo(a.fetchedAtMs));
          targetPage = covering.firstOrNull;
        }
    }
    if (targetPage == null) return null;
    final target = targetPage;
    return (
      target: target,
      fresher: <ThreadPageRow>[
        for (final p in allPages)
          if (p.page != target.page && p.fetchedAtMs > target.fetchedAtMs) p,
      ],
    );
  }

  static bool _ownedByFresherPage(int sortKey, List<ThreadPageRow> fresher) =>
      fresher.any((p) => p.firstSortKey <= sortKey && sortKey <= p.lastSortKey);

  Future<({ThreadPage page, DateTime fetchedAt})?> _readCachedThreadPage(
    String threadId,
    PageLocator locator, {
    ThreadMetaRow? meta,
  }) async {
    meta ??= await _readThreadMeta(threadId);
    final located = await _locateCachedPage(threadId, locator, meta);
    if (located == null) return null;
    final targetPage = located.target;

    final postRows =
        await (db.select(db.postCacheTable)
              ..where(
                (t) =>
                    t.siteId.equals(siteId) &
                    t.threadId.equals(threadId) &
                    t.sortKey.isBetweenValues(
                      targetPage.firstSortKey,
                      targetPage.lastSortKey,
                    ),
              )
              ..orderBy([(t) => OrderingTerm.asc(t.sortKey)]))
            .get();

    // Suppress posts already owned by a strictly fresher overlapping page.
    final posts = await _rowsToPosts(<PostCacheRow>[
      for (final row in postRows)
        if (!_ownedByFresherPage(row.sortKey, located.fresher)) row,
    ]);

    if (posts.isEmpty) return null;

    return (
      page: ThreadPage(
        threadId: threadId,
        title: meta?.title ?? '',
        page: targetPage.page,
        totalPages: meta?.totalPages ?? targetPage.page,
        posts: posts,
        boardId: meta?.boardId.isEmpty == true ? null : meta?.boardId,
        typeLabel: meta?.typeLabel,
      ),
      fetchedAt: DateTime.fromMillisecondsSinceEpoch(
        targetPage.fetchedAtMs,
        isUtc: true,
      ),
    );
  }

  /// What the revalidation policy needs from a cached page: same page choice
  /// and fresher-page rules as [_readCachedThreadPage], but only integer
  /// columns of the page's last floor are read. No body decode.
  Future<_CachedPageHead?> _readCachedPageHead(
    String threadId,
    PageLocator locator,
    ThreadMetaRow? meta,
  ) async {
    final located = await _locateCachedPage(threadId, locator, meta);
    if (located == null) return null;
    final target = located.target;
    final posts = db.postCacheTable;
    final rows =
        await (db.selectOnly(posts)
              ..addColumns(<Expression<Object>>[
                posts.sortKey,
                posts.floor,
                posts.postedAtMs,
              ])
              ..where(
                posts.siteId.equals(siteId) &
                    posts.threadId.equals(threadId) &
                    posts.sortKey.isBetweenValues(
                      target.firstSortKey,
                      target.lastSortKey,
                    ),
              )
              ..orderBy(<OrderingTerm>[OrderingTerm.desc(posts.sortKey)]))
            .get();
    for (final row in rows) {
      if (_ownedByFresherPage(row.read(posts.sortKey)!, located.fresher)) {
        continue;
      }
      return (
        page: target.page,
        fetchedAt: DateTime.fromMillisecondsSinceEpoch(
          target.fetchedAtMs,
          isUtc: true,
        ),
        lastFloor: row.read(posts.floor),
        lastPostAt: DateTime.fromMillisecondsSinceEpoch(
          row.read(posts.postedAtMs)!,
          isUtc: true,
        ),
      );
    }
    return null;
  }

  bool _needsRevalidation(
    PageLocator locator,
    ThreadMetaRow? meta,
    _CachedPageHead? cached, {
    required bool force,
  }) {
    final total = meta?.totalPages;
    return policy.shouldRevalidateThreadPage(
      isLastPage:
          locator is LastPage ||
          (cached != null && total != null && cached.page >= total),
      cachedAt: cached?.fetchedAt,
      now: _clock(),
      force: force,
      listReplyCount: meta?.replyCount,
      cachedLastFloor: cached?.lastFloor,
      listLastPostAt: meta != null
          ? DateTime.fromMillisecondsSinceEpoch(meta.lastPostAtMs, isUtc: true)
          : null,
      cachedLastPostAt: cached?.lastPostAt,
    );
  }

  Future<ThreadPage> _saveThreadPage(ThreadPage page) async {
    final now = _clock();
    final nowMs = now.millisecondsSinceEpoch;
    final activeReparser = reparser;
    final parserVersion = activeReparser?.currentParserVersion ?? 1;

    late List<Post> persistedPosts;
    await db.transaction(() async {
      // Only this page's interval can contain deletions. Match incoming
      // IDs separately as an edit can also move a post across an interval.
      final freshById = {for (final post in page.posts) post.id: post};
      if (freshById.isEmpty) throw const ParseException('帖子页没有楼层');
      var lo = page.posts.first.sortKey;
      var hi = lo;
      for (final post in page.posts) {
        if (post.sortKey < lo) lo = post.sortKey;
        if (post.sortKey > hi) hi = post.sortKey;
      }
      final existingRows =
          await (db.select(db.postCacheTable)..where(
                (t) =>
                    t.siteId.equals(siteId) &
                    t.threadId.equals(page.threadId) &
                    (t.sortKey.isBetweenValues(lo, hi) |
                        t.postId.isIn(freshById.keys)),
              ))
              .get();

      final snapshots = <CachedPostSnapshot>[];
      for (final row in existingRows) {
        final fresh = freshById[row.postId];
        var hash = row.contentHash;
        // A prefetch can receive v2 content before the first local cache read.
        // Compare both versions using the active parser to detect actual edits.
        if (fresh != null &&
            activeReparser != null &&
            row.parserVersion < parserVersion) {
          hash = row.rawHtml == fresh.rawHtml
              ? fresh.contentHash
              : (await activeReparser.reparse(row.rawHtml)).contentHash;
        }
        snapshots.add(
          CachedPostSnapshot(
            postId: row.postId,
            sortKey: row.sortKey,
            contentHash: hash,
            changedAt: row.changedAtMs == null
                ? null
                : DateTime.fromMillisecondsSinceEpoch(
                    row.changedAtMs!,
                    isUtc: true,
                  ),
            isDeleted: row.isDeleted,
          ),
        );
      }

      final reconciliation = PageReconciler.reconcile(
        freshPosts: page.posts,
        existingInThread: snapshots,
        now: now,
      );

      for (final deletedId in reconciliation.deletedPostIds) {
        await (db.update(db.postCacheTable)..where(
              (t) => t.siteId.equals(siteId) & t.postId.equals(deletedId),
            ))
            .write(const PostCacheTableCompanion(isDeleted: Value<bool>(true)));
        // Anti-rot snapshot contract: never overwrite or delete saved snapshot
        // content/note; only mark live_status = 'deleted'.
        await (db.update(db.localPostNoteTable)..where(
              (t) => t.siteId.equals(siteId) & t.postId.equals(deletedId),
            ))
            .write(
              LocalPostNoteTableCompanion(
                liveStatus: const Value<String>('deleted'),
                liveCheckedAtMs: Value<int?>(nowMs),
              ),
            );
      }

      // Check saved local_post_note rows in this thread for hash divergence
      // without ever mutating saved snapshot content_json / plain_text / note_text.
      final savedNotesInThread =
          await (db.select(db.localPostNoteTable)..where(
                (t) =>
                    t.siteId.equals(siteId) & t.threadId.equals(page.threadId),
              ))
              .get();
      final savedNoteByPostId = <String, LocalPostNoteRow>{
        for (final n in savedNotesInThread) n.postId: n,
      };

      persistedPosts = <Post>[];
      for (final item in reconciliation.postsToUpsert) {
        final post = item.post;
        persistedPosts.add(post);
        final savedNote = savedNoteByPostId[post.id];
        if (savedNote != null) {
          var savedHash = savedNote.contentHash;
          if (activeReparser != null &&
              savedNote.rawHtml.isNotEmpty &&
              savedNote.parserVersion < parserVersion) {
            savedHash = savedNote.rawHtml == post.rawHtml
                ? post.contentHash
                : (await activeReparser.reparse(savedNote.rawHtml)).contentHash;
          }
          final nextStatus = savedHash != post.contentHash ? 'edited' : 'ok';
          if (savedNote.liveStatus != nextStatus ||
              savedNote.liveCheckedAtMs == null) {
            await (db.update(db.localPostNoteTable)..where(
                  (t) => t.siteId.equals(siteId) & t.postId.equals(post.id),
                ))
                .write(
                  LocalPostNoteTableCompanion(
                    liveStatus: Value<String>(nextStatus),
                    liveCheckedAtMs: Value<int?>(nowMs),
                  ),
                );
          }
        }
        await db
            .into(db.postCacheTable)
            .insertOnConflictUpdate(
              PostCacheTableCompanion.insert(
                siteId: siteId,
                postId: post.id,
                threadId: page.threadId,
                sortKey: post.sortKey,
                floor: Value<int?>(post.floor),
                authorName: post.authorName,
                authorId: post.authorId,
                postedAtMs: post.postedAt.toUtc().millisecondsSinceEpoch,
                editedAtMs: Value<int?>(
                  post.editedAt?.toUtc().millisecondsSinceEpoch,
                ),
                editNote: Value<String?>(post.editNote),
                clientTag: Value<String?>(post.clientTag),
                clientTagUrl: Value<String?>(post.clientTagUrl),
                authorPreviewJson: post.authorPreview == null
                    ? const Value.absent()
                    : Value(jsonEncode(post.authorPreview!.toJson())),
                rawHtml: post.rawHtml,
                contentJson: ContentCodec.encode(post.content),
                plainText: Value<String>(post.content.plainText()),
                parserVersion: parserVersion,
                contentHash: post.contentHash,
                changedAtMs: Value<int?>(
                  item.changedAt?.toUtc().millisecondsSinceEpoch,
                ),
                isDeleted: const Value<bool>(false),
                canEdit: Value<bool>(post.canEdit),
                fetchedAtMs: nowMs,
              ),
            );
      }

      // Ensure monotonic page fetchedAtMs for unambiguous overlap resolution.
      final existingPages =
          await (db.select(db.threadPageTable)..where(
                (t) =>
                    t.siteId.equals(siteId) & t.threadId.equals(page.threadId),
              ))
              .get();
      var pageFetchedMs = nowMs;
      for (final p in existingPages) {
        if (p.fetchedAtMs >= pageFetchedMs) {
          pageFetchedMs = p.fetchedAtMs + 1;
        }
      }

      await db
          .into(db.threadPageTable)
          .insertOnConflictUpdate(
            ThreadPageTableCompanion.insert(
              siteId: siteId,
              threadId: page.threadId,
              page: page.page,
              firstSortKey: reconciliation.firstSortKey,
              lastSortKey: reconciliation.lastSortKey,
              postCount: page.posts.length,
              fetchedAtMs: pageFetchedMs,
            ),
          );

      // Remove stale page records beyond shrunk totalPages.
      await (db.delete(db.threadPageTable)..where(
            (t) =>
                t.siteId.equals(siteId) &
                t.threadId.equals(page.threadId) &
                t.page.isBiggerThanValue(page.totalPages),
          ))
          .go();

      final existingMeta = await _readThreadMeta(page.threadId);
      final firstPost = page.posts.first;
      final original =
          page.posts.where((post) => post.floor == 1).firstOrNull ??
          (page.page == 1 && firstPost.floor == null ? firstPost : null);
      final lastPost = page.posts.last;
      await db
          .into(db.threadMetaTable)
          .insertOnConflictUpdate(
            ThreadMetaTableCompanion.insert(
              siteId: siteId,
              threadId: page.threadId,
              boardId: existingMeta?.boardId.isNotEmpty == true
                  ? existingMeta!.boardId
                  : (page.boardId ?? ''),
              title: page.title.isNotEmpty
                  ? page.title
                  : (existingMeta?.title ?? ''),
              typeLabel: Value<String?>(
                page.typeLabel ?? existingMeta?.typeLabel,
              ),
              authorName:
                  original?.authorName ?? existingMeta?.authorName ?? '',
              authorId: original?.authorId ?? existingMeta?.authorId ?? '',
              createdDateMs:
                  existingMeta?.createdDateMs ??
                  firstPost.postedAt.toUtc().millisecondsSinceEpoch,
              replyCount: Value<int>(existingMeta?.replyCount ?? 0),
              viewCount: Value<int>(existingMeta?.viewCount ?? 0),
              lastPostAtMs:
                  existingMeta?.lastPostAtMs ??
                  lastPost.postedAt.toUtc().millisecondsSinceEpoch,
              lastPosterName:
                  existingMeta?.lastPosterName ?? lastPost.authorName,
              isSticky: Value<bool>(existingMeta?.isSticky ?? false),
              hasImage: Value<bool>(existingMeta?.hasImage ?? false),
              hasAttachment: Value<bool>(existingMeta?.hasAttachment ?? false),
              isDigest: Value<bool>(existingMeta?.isDigest ?? false),
              isRated: Value<bool>(existingMeta?.isRated ?? false),
              titleStyleJson: Value<String?>(existingMeta?.titleStyleJson),
              totalPages: Value<int?>(page.totalPages),
              listPage: Value<int?>(existingMeta?.listPage),
              listTotalPages: Value<int?>(existingMeta?.listTotalPages),
              listFetchedAtMs: Value<int?>(existingMeta?.listFetchedAtMs),
              fetchedAtMs: nowMs,
            ),
          );
    });

    return ThreadPage(
      threadId: page.threadId,
      title: page.title,
      page: page.page,
      totalPages: page.totalPages,
      posts: persistedPosts,
      boardId: page.boardId,
      typeLabel: page.typeLabel,
    );
  }

  Future<({int count, int highest, int newFloors})> cachedFloorCounts(
    String threadId, {
    required int after,
  }) async {
    final row = await db
        .customSelect(
          'SELECT COUNT(*) AS total, COALESCE(MAX(sort_key),0) AS highest, COUNT(CASE WHEN sort_key > ? THEN 1 END) AS added FROM post_cache WHERE site_id=? AND thread_id=? AND is_deleted=0',
          variables: [
            Variable.withInt(after),
            Variable.withString(siteId),
            Variable.withString(threadId),
          ],
        )
        .getSingle();
    return (
      count: row.read<int>('total'),
      highest: row.read<int>('highest'),
      newFloors: row.read<int>('added'),
    );
  }

  /// Older caches may contain a later page's first author in provisional metadata.
  /// A board listing or the original floor establishes the thread's author.
  Future<String?> cachedOriginalPosterId(String threadId) async {
    final meta = await _readThreadMeta(threadId);
    if (meta?.listFetchedAtMs != null &&
        meta!.authorId.isNotEmpty &&
        meta.authorId != '0') {
      return meta.authorId;
    }
    final posts = db.postCacheTable;
    final query = db.selectOnly(posts)
      ..addColumns([posts.authorId])
      ..where(
        posts.siteId.equals(siteId) &
            posts.threadId.equals(threadId) &
            posts.floor.equals(1),
      )
      ..limit(1);
    return (await query.getSingleOrNull())?.read(posts.authorId);
  }

  Future<ThreadSummary?> cachedThread(String id) async {
    final row = await _readThreadMeta(id);
    return row == null ? null : _metaRowToSummary(row);
  }

  Future<int> dailyActiveSeconds(String dateKey) async {
    final table = db.readingActivityTable;
    final sum = table.activeSeconds.sum();
    final query = db.selectOnly(table)
      ..addColumns([sum])
      ..where(table.siteId.equals(siteId) & table.dateKey.equals(dateKey));
    return (await query.getSingle()).read(sum) ?? 0;
  }

  Future<ThreadMetaRow?> _readThreadMeta(String threadId) {
    return (db.select(db.threadMetaTable)
          ..where((t) => t.siteId.equals(siteId) & t.threadId.equals(threadId)))
        .getSingleOrNull();
  }

  /// Decodes cached rows. Rows written by an older parser are reparsed as one
  /// batch: a single isolate hop and a single write transaction per call,
  /// instead of one of each per floor on the reader's open path.
  Future<List<Post>> _rowsToPosts(List<PostCacheRow> rows) async {
    final activeReparser = reparser;
    final stale = activeReparser == null
        ? const <PostCacheRow>[]
        : <PostCacheRow>[
            for (final row in rows)
              if (row.parserVersion < activeReparser.currentParserVersion) row,
          ];
    final reparsedById = stale.isEmpty
        ? const <String, ReparsedPost>{}
        : await _reparseStaleRows(activeReparser!, stale);
    return <Post>[
      for (final row in rows) _decodeRow(row, reparsedById[row.postId]),
    ];
  }

  Future<Map<String, ReparsedPost>> _reparseStaleRows(
    RawHtmlReparser activeReparser,
    List<PostCacheRow> rows,
  ) async {
    final List<ReparsedPost> results;
    if (activeReparser is BatchRawHtmlReparser) {
      results = await activeReparser.reparseAll(<String>[
        for (final row in rows) row.rawHtml,
      ]);
      if (results.length != rows.length) {
        throw StateError('reparseAll returned ${results.length} results');
      }
    } else {
      results = <ReparsedPost>[
        for (final row in rows) await activeReparser.reparse(row.rawHtml),
      ];
    }
    final version = activeReparser.currentParserVersion;
    await db.transaction(() async {
      for (var i = 0; i < rows.length; i++) {
        final row = rows[i];
        final reparsed = results[i];
        // Guarded on raw_html and version: a concurrent page write wins.
        await (db.update(db.postCacheTable)..where(
              (t) =>
                  t.siteId.equals(row.siteId) &
                  t.threadId.equals(row.threadId) &
                  t.postId.equals(row.postId) &
                  t.rawHtml.equals(row.rawHtml) &
                  t.parserVersion.equals(row.parserVersion),
            ))
            .write(
              PostCacheTableCompanion(
                contentJson: Value<String>(
                  ContentCodec.encode(reparsed.content),
                ),
                plainText: Value<String>(reparsed.content.plainText()),
                contentHash: Value<String>(reparsed.contentHash),
                parserVersion: Value<int>(version),
                editedAtMs: Value<int?>(
                  reparsed.editedAt?.toUtc().millisecondsSinceEpoch,
                ),
                editNote: Value<String?>(reparsed.editNote),
                clientTag: Value<String?>(reparsed.clientTag),
                clientTagUrl: Value<String?>(reparsed.clientTagUrl),
              ),
            );
      }
    });
    return <String, ReparsedPost>{
      for (var i = 0; i < rows.length; i++) rows[i].postId: results[i],
    };
  }

  Post _decodeRow(PostCacheRow row, ReparsedPost? reparsed) {
    final json = row.authorPreviewJson;
    final preview = json == null
        ? null
        : AuthorPreview.fromJson(jsonDecode(json) as Map<String, Object?>);
    return Post(
      id: row.postId,
      sortKey: row.sortKey,
      floor: row.floor,
      authorName: row.authorName,
      authorId: row.authorId,
      authorPreview: preview,
      postedAt: DateTime.fromMillisecondsSinceEpoch(
        row.postedAtMs,
        isUtc: true,
      ),
      editedAt: reparsed != null
          ? reparsed.editedAt
          : row.editedAtMs == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(row.editedAtMs!, isUtc: true),
      editNote: reparsed != null ? reparsed.editNote : row.editNote,
      content: reparsed?.content ?? ContentCodec.decode(row.contentJson),
      clientTag: reparsed != null ? reparsed.clientTag : row.clientTag,
      clientTagUrl: reparsed != null ? reparsed.clientTagUrl : row.clientTagUrl,
      rawHtml: row.rawHtml,
      contentHash: reparsed?.contentHash ?? row.contentHash,
      changedAt: row.changedAtMs == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(row.changedAtMs!, isUtc: true),
      isDeleted: row.isDeleted,
      canEdit: row.canEdit,
    );
  }

  ThreadSummary _metaRowToSummary(ThreadMetaRow row) {
    return ThreadSummary(
      id: row.threadId,
      boardId: row.boardId,
      title: row.title,
      typeLabel: row.typeLabel,
      authorName: row.authorName,
      authorId: row.authorId,
      createdDate: DateTime.fromMillisecondsSinceEpoch(
        row.createdDateMs,
        isUtc: true,
      ),
      replyCount: row.replyCount,
      viewCount: row.viewCount,
      lastPostAt: DateTime.fromMillisecondsSinceEpoch(
        row.lastPostAtMs,
        isUtc: true,
      ),
      lastPosterName: row.lastPosterName,
      isSticky: row.isSticky,
      hasImage: row.hasImage,
      hasAttachment: row.hasAttachment,
      isDigest: row.isDigest,
      isRated: row.isRated,
      titleStyle: _decodeTitleStyle(row.titleStyleJson),
      tradeSignal: TradeExtension(
        catalog,
        enabled: tradeEnabled?.call() ?? true,
      ).signal(row.boardId, row.title),
    );
  }
}

String? _encodeTitleStyle(ThreadTitleStyle? style) =>
    style == null ? null : jsonEncode(style.toJson());

ThreadTitleStyle? _decodeTitleStyle(String? json) => json == null
    ? null
    : ThreadTitleStyle.fromJson(jsonDecode(json) as Map<String, Object?>);

typedef _CachedPageHead = ({
  int page,
  DateTime fetchedAt,
  int? lastFloor,
  DateTime? lastPostAt,
});
