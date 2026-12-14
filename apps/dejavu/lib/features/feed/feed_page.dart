import 'dart:async';

import 'package:ai_core/ai_core.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/ai_task_orchestrator.dart';
import '../../core/board_visibility_sheet.dart';
import '../../core/providers.dart';
import '../ai_studio/ai_studio_ui_bridge.dart';
import '../ai_studio/ai_task_companion_widgets.dart';
import '../compose/editorial_composer.dart';
import '../feedback/quick_feedback_popover.dart';
import '../search/contextual_find_bar.dart';
import 'feed_row.dart';
import 'feed_velocity.dart';
import 'feed_velocity_widgets.dart';

/// Preserved in-memory state of a board's `最新` (`FeedSortMode.latest`) tab so
/// switching to `热门 / 精华 / 增速`, changing boards, or visiting other
/// top-level tabs (`情报 / 我的`) never resets loaded pages, scroll position,
/// highlight index, pinned drawer state, or buffered SWR updates.
class BoardLatestFeedSnapshot {
  BoardLatestFeedSnapshot({
    required this.pages,
    required this.requestedPages,
    required this.totalPages,
    required this.subforums,
    required this.stickyThreads,
    required this.pinnedExpanded,
    required this.scrollOffset,
    required this.highlightedIndex,
    this.pendingFreshPage,
    this.pendingNewCount = 0,
  });

  final Map<int, List<ThreadSummary>> pages;
  final Set<int> requestedPages;
  final int totalPages;
  final List<Board> subforums;
  final List<ThreadSummary> stickyThreads;
  final bool pinnedExpanded;
  final double scrollOffset;
  final int highlightedIndex;
  final ThreadListPage? pendingFreshPage;
  final int pendingNewCount;
}

class BoardLatestSnapshotStore {
  final Map<String, BoardLatestFeedSnapshot> _byBoardId =
      <String, BoardLatestFeedSnapshot>{};

  BoardLatestFeedSnapshot? get(String boardId) => _byBoardId[boardId];
  void put(String boardId, BoardLatestFeedSnapshot snapshot) =>
      _byBoardId[boardId] = snapshot;
  void remove(String boardId) => _byBoardId.remove(boardId);
  void clear() => _byBoardId.clear();
}

final boardLatestSnapshotsProvider = Provider<BoardLatestSnapshotStore>(
  (ref) => BoardLatestSnapshotStore(),
);

/// Exposed controller hooks so desktop keyboard shortcuts (`j/k/Enter/r/u`)
/// can drive the active feed cleanly.
class FeedKeyboardHandle {
  VoidCallback? moveNext;
  VoidCallback? movePrevious;
  VoidCallback? openHighlighted;
  VoidCallback? refresh;
  VoidCallback? toggleUnread;
  VoidCallback? showBoard;
  VoidCallback? openNewThread;
}

final feedKeyboardHandleProvider = Provider<FeedKeyboardHandle>(
  (ref) => FeedKeyboardHandle(),
);

/// Both keyboard and palette navigation target the board route, even while
/// an author route is on top or the feed tab is not mounted.
void openWorkspaceBoard(WidgetRef ref, String boardId) {
  ref.read(activeParentBoardProvider.notifier).set(boardId);
  ref.read(activeSubforumIdProvider.notifier).set(null);
  ref.read(activeSubforumNameProvider.notifier).set(null);
  ref.read(activeNavTabProvider.notifier).set(0);
  ref.read(feedKeyboardHandleProvider).showBoard?.call();
}

/// Editorial Feed pane supporting Discovery & Buy & Sell, inline subforum menu,
/// smooth in-place pinned archival drawer, segmented sort (`最新/热门/精华/增速`),
/// unread toggle, fluid mobile swipe actions, 80% prefetch, reactive read-state
/// sync, and non-disruptive top `"有 N 条新动态 · 点击更新"` SWR update pill.
class EditorialFeedPane extends ConsumerStatefulWidget {
  const EditorialFeedPane({
    required this.isWide,
    required this.onOpenThread,
    super.key,
    this.onScrollChromeVisibilityChanged,
    this.memberTopics,
    this.onExitMemberTopics,
  });

  final bool isWide;
  final MemberTopics? memberTopics;
  final VoidCallback? onExitMemberTopics;
  final void Function(ThreadSelection selection) onOpenThread;
  final void Function(bool hideChrome)? onScrollChromeVisibilityChanged;

  @override
  ConsumerState<EditorialFeedPane> createState() => _EditorialFeedPaneState();
}

class _EditorialFeedPaneState extends ConsumerState<EditorialFeedPane> {
  final ScrollController _scrollController = ScrollController();

  final Map<int, List<ThreadSummary>> _pages = <int, List<ThreadSummary>>{};
  final Set<int> _requestedPages = <int>{};
  final Map<String, GlobalKey> _rowKeys = <String, GlobalKey>{};
  List<Board> _subforums = const <Board>[];
  List<ThreadSummary> _stickyThreads = const <ThreadSummary>[];
  Map<String, ReadProgress> _readStates = const <String, ReadProgress>{};
  Set<String> _summarizedIds = const <String>{};
  Set<String> _favoriteIds = const <String>{};
  Map<String, int> _noteCountsByThread = const <String, int>{};
  StreamSubscription<Set<String>>? _favIdsSub;
  StreamSubscription<Map<String, int>>? _noteCountsSub;
  late final FeedKeyboardHandle _keyboard;
  final GlobalKey _boardManageBtnKey = GlobalKey();

  String? _nextSearchPath;
  int? _memberTopicCount;
  bool _nextPageFailed = false;
  bool _memberUnreadOnly = false;
  late final _memberScope = 'member-feed:${identityHashCode(this)}';

  int _totalPages = 1;
  int _generation = 0;
  int _progressOp = 0;
  bool _initialLoading = true;
  bool _networkBusy = false;
  bool _loadingMore = false;
  final _downloadFraction = ValueNotifier<double?>(null);
  String? _errorMessage;
  String? _aiConcurrencyNotice;
  bool _isOffline = false;
  int _highlightedIndex = -1;

  FeedVelocityWindow _velocityWindow = FeedVelocityWindow.active24h;
  FeedVelocityRanking? _velocityRanking;
  DateTime? _lastVelocitySampledAt;
  bool _velocitySampling = false;

  bool _pinnedExpanded = false;
  final _chromeHidden = ValueNotifier(false);
  bool _scrolledPastTop = false;
  double _lastScrollPixels = 0;

  // Non-disruptive SWR update buffer (replaces PoC jump + backtrack band-aid).
  int _firstLoadEmissions = 0;
  ThreadListPage? _pendingFreshPage;
  int _pendingNewCount = 0;
  UserThreadsPage? _pendingMemberPage;
  bool get _hasPendingChanges =>
      _pendingMemberPage != null ||
      (_pendingFreshPage != null && _pendingNewCount > 0);
  String get _updateLabel => _pendingMemberPage != null
      ? '作者主题已更新 · 点击更新'
      : '有 $_pendingNewCount 条新动态 · 点击更新';

  StreamSubscription<ThreadListPage>? _firstPageSub;
  StreamSubscription<Map<String, ReadProgress>>? _readSub;
  StreamSubscription<Set<String>>? _summarySub;
  StreamSubscription<Set<String>>? _draftIdsSub;
  Set<String> _draftThreadIds = const <String>{};
  late final Prefetcher _prefetcher;
  late final BoardLatestSnapshotStore _latestSnapshots;
  String _activeScopeKey = 'feed:2';
  String _loadedBoardId = '';
  FeedSortMode _loadedMode = FeedSortMode.latest;

  String get _effectiveBoardId =>
      ref.read(activeSubforumIdProvider) ?? ref.read(activeParentBoardProvider);

  String get _scopeKey {
    final key = widget.memberTopics == null
        ? 'feed:$_effectiveBoardId'
        : _memberScope;
    _activeScopeKey = key;
    return key;
  }

  @override
  void initState() {
    super.initState();
    _prefetcher = ref.read(prefetcherProvider);
    _latestSnapshots = ref.read(boardLatestSnapshotsProvider);
    _keyboard = ref.read(feedKeyboardHandleProvider);
    _scrollController.addListener(_onScroll);
    final collectionsStore = ref.read(collectionsStoreProvider);
    _favIdsSub = collectionsStore.watchFavoriteThreadIds().listen((ids) {
      if (mounted) setState(() => _favoriteIds = ids);
    });
    _noteCountsSub = collectionsStore.watchNoteCountsByThread().listen((
      counts,
    ) {
      if (mounted) setState(() => _noteCountsByThread = counts);
    });
    final siteId = ref.read(forumAdapterProvider).siteId;
    _draftIdsSub = ref
        .read(composeDraftStoreProvider)
        .watchDraftThreadIds(siteId)
        .listen((ids) {
          if (mounted) setState(() => _draftThreadIds = ids);
        });
    _loadedBoardId = _effectiveBoardId;
    _loadedMode = ref.read(activeFeedModeProvider);
    if (widget.memberTopics == null &&
        _loadedMode == FeedSortMode.latest &&
        _restoreLatestSnapshot(_loadedBoardId, notify: false)) {
      // Restored preserved `最新` state after returning from another top-level tab;
      // keep loaded pages, scroll position, and buffered updates untouched.
    } else {
      unawaited(_reload(force: false, isStartup: true));
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // A desktop board feed stays mounted underneath an author feed. Only the
    // current feed route owns the workspace's list shortcuts.
    if (widget.memberTopics == null) _keyboard.showBoard = _showBoard;
    if (widget.memberTopics != null && !widget.isWide) return;
    if (!(ModalRoute.isCurrentOf(context) ?? true)) return;
    final handle = _keyboard;
    handle.moveNext = () => _moveKeyboardSelection(1);
    handle.movePrevious = () => _moveKeyboardSelection(-1);
    handle.openHighlighted = _openKeyboardHighlighted;
    handle.refresh = () => _reload(force: true, isStartup: false);
    handle.toggleUnread = _toggleUnread;
    if (widget.memberTopics == null) {
      handle.openNewThread = _openNewThreadComposer;
    }
  }

  Future<void> _openNewThreadComposer() async {
    if (ref.read(forumAdapterProvider) is! WritableForumAdapter) return;
    final boardId = _effectiveBoardId;
    final boardName = ref.read(boardCatalogProvider).label(boardId);
    final result = await openNewThreadComposerModal(
      context,
      boardId: boardId,
      boardName: boardName,
    );
    if (result == null || !mounted) return;
    final targetBoardId = result.boardId ?? boardId;
    _latestSnapshots.remove(targetBoardId);
    unawaited(_reload(force: true, isStartup: false));
    if (result.threadId.isNotEmpty) {
      widget.onOpenThread(
        ThreadSelection(
          threadId: result.threadId,
          locator: const PageNumber(1),
          boardId: targetBoardId,
        ),
      );
    }
  }

  void _saveLatestSnapshot({String? boardId}) {
    if (widget.memberTopics != null) return;
    if (_loadedMode != FeedSortMode.latest) return;
    final key = boardId ?? _loadedBoardId;
    if (key.isEmpty || _pages.isEmpty) return;
    final offset = _scrollController.hasClients
        ? _scrollController.offset
        : _lastScrollPixels;
    _latestSnapshots.put(
      key,
      BoardLatestFeedSnapshot(
        pages: <int, List<ThreadSummary>>{
          for (final entry in _pages.entries)
            entry.key: List<ThreadSummary>.of(entry.value),
        },
        requestedPages: Set<int>.of(_requestedPages),
        totalPages: _totalPages,
        subforums: List<Board>.of(_subforums),
        stickyThreads: List<ThreadSummary>.of(_stickyThreads),
        pinnedExpanded: _pinnedExpanded,
        scrollOffset: offset,
        highlightedIndex: _highlightedIndex,
        pendingFreshPage: _pendingFreshPage,
        pendingNewCount: _pendingNewCount,
      ),
    );
  }

  bool _restoreLatestSnapshot(String boardId, {bool notify = true}) {
    if (widget.memberTopics != null) return false;
    final snapshot = _latestSnapshots.get(boardId);
    if (snapshot == null || snapshot.pages.isEmpty) return false;

    _generation++;
    _progressOp++;
    unawaited(_firstPageSub?.cancel());
    _prefetcher.cancelScope(_activeScopeKey);
    _loadedBoardId = boardId;
    _loadedMode = FeedSortMode.latest;
    _firstLoadEmissions = 0;
    _loadingMore = false;
    _nextPageFailed = false;

    void apply() {
      _pages
        ..clear()
        ..addAll(<int, List<ThreadSummary>>{
          for (final entry in snapshot.pages.entries)
            entry.key: List<ThreadSummary>.of(entry.value),
        });
      _requestedPages
        ..clear()
        ..addAll(snapshot.requestedPages);
      _rowKeys.clear();
      _totalPages = snapshot.totalPages;
      _subforums = List<Board>.of(snapshot.subforums);
      _stickyThreads = List<ThreadSummary>.of(snapshot.stickyThreads);
      _pinnedExpanded = snapshot.pinnedExpanded;
      _highlightedIndex = snapshot.highlightedIndex;
      _pendingMemberPage = null;
      _pendingFreshPage = snapshot.pendingFreshPage;
      _pendingNewCount = snapshot.pendingNewCount;
      _initialLoading = false;
      _networkBusy = false;
      _velocitySampling = false;
      _downloadFraction.value = null;
      _errorMessage = null;
      _isOffline = false;
      _scrolledPastTop = snapshot.scrollOffset > 24;
      _lastScrollPixels = snapshot.scrollOffset;
      if (_chromeHidden.value) {
        _chromeHidden.value = false;
        widget.onScrollChromeVisibilityChanged?.call(false);
      }
    }

    if (notify) {
      setState(apply);
    } else {
      apply();
    }
    _rewatchMetadataStreams();
    _scheduleScrollRestore(snapshot.scrollOffset);
    return true;
  }

  bool _restoringScroll = false;

  void _scheduleScrollRestore(double targetOffset) {
    final expectedBoard = _loadedBoardId;
    final expectedMode = _loadedMode;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_loadedBoardId != expectedBoard || _loadedMode != expectedMode) {
        return;
      }
      if (!_scrollController.hasClients) return;
      final max = _scrollController.position.maxScrollExtent;
      final clamped = targetOffset.clamp(0.0, max);
      _restoringScroll = true;
      try {
        if ((_scrollController.offset - clamped).abs() > 0.5) {
          _scrollController.jumpTo(clamped);
        }
      } finally {
        _restoringScroll = false;
      }
      _lastScrollPixels = clamped;
      final pastTop = clamped > 24;
      if (pastTop != _scrolledPastTop) {
        setState(() => _scrolledPastTop = pastTop);
      }
    });
  }

  void _showBoard() {
    final route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) {
      route.navigator?.popUntil((entry) => entry == route);
    }
    final targetBoardId = _effectiveBoardId;
    final targetMode = ref.read(activeFeedModeProvider);
    if (targetBoardId == _loadedBoardId &&
        targetMode == _loadedMode &&
        (targetMode == FeedSortMode.velocity
            ? _velocityRanking != null
            : _pages.isNotEmpty)) {
      return;
    }
    _saveLatestSnapshot();
    _subforums = const [];
    _stickyThreads = const <ThreadSummary>[];
    _pinnedExpanded = false;
    _velocityRanking = null;
    _lastVelocitySampledAt = null;
    if (targetMode == FeedSortMode.latest &&
        _restoreLatestSnapshot(targetBoardId)) {
      return;
    }
    unawaited(_reload(force: false, isStartup: false));
  }

  @override
  void deactivate() {
    if (_keyboard.showBoard == _showBoard) _keyboard.showBoard = null;
    if (_keyboard.openNewThread == _openNewThreadComposer) {
      _keyboard.openNewThread = null;
    }
    if (_keyboard.toggleUnread == _toggleUnread) {
      _keyboard.moveNext = null;
      _keyboard.movePrevious = null;
      _keyboard.openHighlighted = null;
      _keyboard.refresh = null;
      _keyboard.toggleUnread = null;
    }
    super.deactivate();
  }

  @override
  void dispose() {
    _saveLatestSnapshot();
    unawaited(_firstPageSub?.cancel());
    unawaited(_readSub?.cancel());
    unawaited(_summarySub?.cancel());
    unawaited(_favIdsSub?.cancel());
    unawaited(_noteCountsSub?.cancel());
    unawaited(_draftIdsSub?.cancel());
    _prefetcher.cancelScope(_activeScopeKey);
    _downloadFraction.dispose();
    _chromeHidden.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  bool get _isVelocityMode =>
      widget.memberTopics == null &&
      ref.read(activeFeedModeProvider) == FeedSortMode.velocity;

  List<ThreadSummary> get _mergedNormalThreads {
    if (_isVelocityMode) {
      return _velocityRanking?.entries.map((e) => e.thread).toList() ??
          const <ThreadSummary>[];
    }
    final pageNumbers = _pages.keys.toList()..sort();
    final seen = <String>{};
    final stickyIds = _stickyThreads.map((t) => t.id).toSet();
    final out = <ThreadSummary>[];
    for (final p in pageNumbers) {
      for (final t in _pages[p] ?? const <ThreadSummary>[]) {
        if (t.isSticky) {
          stickyIds.add(t.id);
          continue;
        }
        if (stickyIds.contains(t.id) || !seen.add(t.id)) continue;
        out.add(t);
      }
    }
    return out;
  }

  List<FeedVelocityEntry> _visibleVelocityEntries(bool unreadOnly) {
    final ranking = _velocityRanking;
    if (ranking == null) return const <FeedVelocityEntry>[];
    if (!unreadOnly) return ranking.entries;
    return ranking.rankFiltered((t) {
      final state = _visualStateFor(t);
      return state == ThreadReadVisualState.neverRead ||
          state == ThreadReadVisualState.hasNewReplies;
    });
  }

  List<ThreadSummary> _visibleThreads(bool unreadOnly) {
    if (_isVelocityMode) {
      return _visibleVelocityEntries(
        unreadOnly,
      ).map((entry) => entry.thread).toList();
    }
    final all = _mergedNormalThreads;
    if (!unreadOnly) return all;
    return all.where((t) {
      final state = _visualStateFor(t);
      return state == ThreadReadVisualState.neverRead ||
          state == ThreadReadVisualState.hasNewReplies;
    }).toList();
  }

  ThreadReadVisualState _visualStateFor(ThreadSummary thread) {
    return deriveReadVisualState(thread, _readStates[thread.id]);
  }

  int _countFreshChanges(
    List<ThreadSummary> current,
    List<ThreadSummary> incoming,
  ) {
    final currentMap = <String, ThreadSummary>{
      for (final t in current)
        if (!t.isSticky) t.id: t,
    };
    var count = 0;
    for (final t in incoming) {
      if (t.isSticky) continue;
      final existing = currentMap[t.id];
      if (existing == null || t.lastPostAt.isAfter(existing.lastPostAt)) {
        count++;
      }
    }
    return count;
  }

  void _onScroll() {
    if (_restoringScroll || !_scrollController.hasClients) return;
    final pos = _scrollController.position;

    final pastTop = pos.pixels > 24;
    if (pastTop != _scrolledPastTop) {
      _scrolledPastTop = pastTop;
      if (_hasPendingChanges) setState(() {});
    }

    // Contextual auto-hiding mobile chrome (collapses Tier 2 sort bar & bottom nav).
    if (!widget.isWide) {
      final delta = pos.pixels - _lastScrollPixels;
      if (delta > 44 && pos.pixels > 60) {
        if (!_chromeHidden.value) {
          _chromeHidden.value = true;
          widget.onScrollChromeVisibilityChanged?.call(true);
        }
        _lastScrollPixels = pos.pixels;
      } else if (delta < -14 || pos.pixels <= 12) {
        if (_chromeHidden.value) {
          _chromeHidden.value = false;
          widget.onScrollChromeVisibilityChanged?.call(false);
        }
        _lastScrollPixels = pos.pixels;
      }
    }

    // 80% scroll threshold triggers next-page prefetch (disabled in local velocity mode).
    if (!_isVelocityMode &&
        pos.maxScrollExtent > 0 &&
        pos.pixels >= pos.maxScrollExtent * 0.80 &&
        !_networkBusy &&
        !_nextPageFailed) {
      unawaited(_loadNextPage());
    }
  }

  void _toggleUnread() {
    if (widget.memberTopics == null) {
      ref.read(unreadOnlyProvider.notifier).toggle();
    } else {
      setState(() => _memberUnreadOnly = !_memberUnreadOnly);
    }
  }

  int get _lastPage =>
      _pages.keys.fold(0, (highest, page) => page > highest ? page : highest);

  bool get _hasNextPage {
    if (_isVelocityMode) return false;
    return widget.memberTopics != null
        ? _nextSearchPath != null
        : _lastPage < _totalPages;
  }

  List<ThreadSummary> _memberRows(UserThreadsPage page) => [
    for (final item in page.items)
      ThreadSummary(
        id: item.threadId,
        boardId: item.boardId,
        title: item.title,
        typeLabel: item.boardName,
        authorName: item.authorName,
        authorId: item.authorId,
        createdDate: item.createdDate,
        replyCount: item.replyCount,
        viewCount: item.viewCount,
        lastPostAt: item.lastPostAt,
        lastPosterName: item.lastPosterName,
        isDigest: item.isDigest,
        hasImage: item.hasImage,
        hasAttachment: item.hasAttachment,
        tradeSignal: item.tradeSignal,
      ),
  ];

  Future<void> _reload({required bool force, required bool isStartup}) async {
    final gen = ++_generation;
    final op = ++_progressOp;
    _firstLoadEmissions = 0;
    _loadingMore = false;
    _nextPageFailed = false;

    unawaited(_firstPageSub?.cancel());
    ref.read(prefetcherProvider).cancelScope(_scopeKey);

    final boardId = _effectiveBoardId;
    final mode = ref.read(activeFeedModeProvider);
    final isVelocity =
        widget.memberTopics == null && mode == FeedSortMode.velocity;
    _loadedBoardId = boardId;
    _loadedMode = mode;

    setState(() {
      if (!force) {
        if (!isVelocity) {
          _pages.clear();
          _requestedPages.clear();
          _rowKeys.clear();
          _stickyThreads = const <ThreadSummary>[];
          _pinnedExpanded = false;
          _highlightedIndex = -1;
        }
        _initialLoading = !isVelocity || _velocityRanking == null;
      }
      _pendingMemberPage = null;
      _pendingFreshPage = null;
      _pendingNewCount = 0;
      _networkBusy = !isVelocity || force;
      _velocitySampling = isVelocity && force;
      _downloadFraction.value = null;
      _errorMessage = null;
      _isOffline = false;
    });
    if (!force &&
        _scrollController.hasClients &&
        _scrollController.offset > 0) {
      _restoringScroll = true;
      try {
        _scrollController.jumpTo(0);
      } finally {
        _restoringScroll = false;
      }
      _scrolledPastTop = false;
      _lastScrollPixels = 0;
      if (_chromeHidden.value) {
        _chromeHidden.value = false;
        widget.onScrollChromeVisibilityChanged?.call(false);
      }
    }
    final source = widget.memberTopics;
    if (source != null) {
      try {
        final repo = ref.read(forumRepositoryProvider);
        UserThreadsPage? firstCached;
        if (!force) {
          final cached = await repo.cachedMemberTopics(source.userId);
          if (!mounted || gen != _generation) return;
          if (cached.pages.isNotEmpty) {
            firstCached = cached.pages.first;
            final last = cached.pages.last;
            setState(() {
              for (final (index, page) in cached.pages.indexed) {
                _pages[index + 1] = _memberRows(page);
                _requestedPages.add(index + 1);
              }
              _initialLoading = false;
              _nextSearchPath = last.nextPagePath;
              _memberTopicCount = last.totalCount;
              _totalPages = last.totalPages;
            });
            _rewatchMetadataStreams();
            if (cached.fresh) return;
          }
        }
        final result = await repo.refreshMemberTopics(
          source.userId,
          page: 1,
          path: source.searchPath,
          restart: force,
          scope: _scopeKey,
        );
        if (!mounted || gen != _generation) return;
        if (firstCached == null) {
          _applyMemberPageOne(result);
        } else if (result.hasSameMembership(firstCached)) {
          setState(() {
            _pages[1] = _memberRows(result);
            if (_pages.length == 1) _nextSearchPath = result.nextPagePath;
          });
        } else {
          setState(() => _pendingMemberPage = result);
        }
      } catch (error) {
        if (!mounted || gen != _generation) return;
        setState(() {
          _errorMessage = error is ForumException ? error.message : '加载成员主题失败';
          _isOffline = error is NetworkException;
        });
      } finally {
        if (mounted && gen == _generation) {
          setState(() {
            _initialLoading = false;
            _networkBusy = false;
          });
        }
      }
      return;
    }

    final repo = ref.read(forumRepositoryProvider);
    if (isVelocity) {
      await _reloadVelocity(
        boardId: boardId,
        gen: gen,
        op: op,
        forceSample: force,
      );
      return;
    }

    final remoteMode = mode.remoteMode ?? ThreadListMode.latest;
    final stream = repo.watchThreadList(
      boardId,
      page: 1,
      mode: remoteMode,
      force: force,
      scope: _scopeKey,
      deferRevalidationCommit: !force && remoteMode == ThreadListMode.latest,
      onProgress: (received, total) {
        if (!mounted || gen != _generation || op != _progressOp) return;
        if (total > 0) {
          _downloadFraction.value = (received / total).clamp(0, 1);
        }
      },
    );

    _firstPageSub = stream.listen(
      (page) {
        if (!mounted || gen != _generation) return;
        _firstLoadEmissions++;

        // Non-disruptive SWR: when background refresh arrives while cached page 1
        // is already rendered, NEVER yank items underneath the user's eyes/thumb.
        if (!force &&
            _firstLoadEmissions >= 2 &&
            _pages.containsKey(1) &&
            _pages[1]!.isNotEmpty) {
          final freshCount = _countFreshChanges(_pages[1]!, page.threads);
          if (freshCount > 0) {
            setState(() {
              _pendingFreshPage = page;
              _pendingNewCount = freshCount;
              if (page.subforums.isNotEmpty) {
                _subforums = page.subforums;
              }
              _errorMessage = null;
              _isOffline = false;
            });
            _saveLatestSnapshot();
            return;
          }
          // Zero order/content changes — silently sync metadata without moving viewport.
          setState(() {
            _totalPages = page.totalPages;
            if (page.subforums.isNotEmpty) {
              _subforums = page.subforums;
            }
            if (remoteMode == ThreadListMode.latest) {
              _stickyThreads = page.threads.where((t) => t.isSticky).toList();
            }
            _errorMessage = null;
            _isOffline = false;
          });
          _saveLatestSnapshot();
          return;
        }

        _applyPageOne(page, remoteMode);
      },
      onError: (Object error) {
        if (!mounted || gen != _generation) return;
        setState(() {
          _initialLoading = false;
          _networkBusy = false;
          _downloadFraction.value = null;
          _isOffline = error is NetworkException;
          _errorMessage = error is ForumException
              ? error.message
              : '加载列表失败，请稍后重试';
        });
      },
      onDone: () {
        if (!mounted || gen != _generation) return;
        setState(() {
          _initialLoading = false;
          _networkBusy = false;
          _downloadFraction.value = null;
        });
      },
    );
  }

  Future<void> _reloadVelocity({
    required String boardId,
    required int gen,
    required int op,
    required bool forceSample,
  }) async {
    final repo = ref.read(forumRepositoryProvider);
    final window = _velocityWindow;

    Future<FeedVelocityRanking> computeLocal() async {
      final candidates = await repo.loadRecentCachedThreads(
        boardIds: <String>[boardId],
        since: window.duration,
        limit: 200,
      );
      final ids = candidates
          .where((t) => !t.isSticky)
          .map((t) => t.id)
          .toSet()
          .toList();
      final snapshots = await repo.loadStatSnapshots(
        ids,
        lookback: window.duration,
      );
      return FeedVelocityCalculator.compute(
        candidates: candidates,
        snapshotsByThread: snapshots,
        window: window,
        now: repo.now,
      );
    }

    Future<List<ThreadSummary>> loadStickyFallback() async {
      if (_stickyThreads.isNotEmpty) return _stickyThreads;
      try {
        final cached = await repo.loadRecentCachedThreads(
          boardIds: <String>[boardId],
          limit: 60,
        );
        return cached.where((t) => t.isSticky).toList();
      } catch (_) {
        return _stickyThreads;
      }
    }

    DateTime? latestSnapshotTime(FeedVelocityRanking ranking) {
      DateTime? latest;
      for (final entry in ranking.entries) {
        final snaps = entry.metric.snapshots;
        if (snaps.isNotEmpty) {
          final ts = snaps.last.timestamp;
          if (latest == null || ts.isAfter(latest)) latest = ts;
        }
      }
      return latest;
    }

    try {
      var ranking = await computeLocal();
      if (!mounted || gen != _generation) return;

      final needsAutoSample =
          !forceSample &&
          ranking.entries.isEmpty &&
          !(await repo.hasCachedThreadList(boardId));
      if (!mounted || gen != _generation) return;

      if (forceSample || needsAutoSample) {
        final stickies = await loadStickyFallback();
        if (!mounted || gen != _generation) return;
        setState(() {
          _stickyThreads = stickies;
          if (ranking.entries.isNotEmpty) {
            _velocityRanking = ranking;
            _initialLoading = false;
          }
          _velocitySampling = true;
          _networkBusy = true;
          _errorMessage = null;
          _isOffline = false;
        });

        try {
          final freshPage = await repo.refreshThreadList(
            boardId,
            page: 1,
            mode: ThreadListMode.latest,
            scope: _scopeKey,
            updateListCache: false,
            onProgress: (received, total) {
              if (!mounted || gen != _generation || op != _progressOp) return;
              if (total > 0) {
                _downloadFraction.value = (received / total).clamp(0, 1);
              }
            },
          );
          if (!mounted || gen != _generation) return;
          if (freshPage.subforums.isNotEmpty) {
            _subforums = freshPage.subforums;
          }
          _stickyThreads = freshPage.threads.where((t) => t.isSticky).toList();
          ranking = await computeLocal();
          if (!mounted || gen != _generation) return;
          setState(() {
            _velocityRanking = ranking;
            _lastVelocitySampledAt = latestSnapshotTime(ranking) ?? repo.now;
            _initialLoading = false;
            _velocitySampling = false;
            _networkBusy = false;
            _downloadFraction.value = null;
            _errorMessage = null;
            _isOffline = false;
          });
          _rewatchMetadataStreams();
          return;
        } catch (error) {
          if (!mounted || gen != _generation) return;
          setState(() {
            _velocityRanking = ranking;
            _lastVelocitySampledAt ??= latestSnapshotTime(ranking);
            _initialLoading = false;
            _velocitySampling = false;
            _networkBusy = false;
            _downloadFraction.value = null;
            _isOffline = error is NetworkException;
            _errorMessage = error is ForumException
                ? error.message
                : '采样刷新失败，请稍后重试';
          });
          if (ranking.entries.isNotEmpty) _rewatchMetadataStreams();
          return;
        }
      }

      final stickies = await loadStickyFallback();
      if (!mounted || gen != _generation) return;

      setState(() {
        _stickyThreads = stickies;
        _velocityRanking = ranking;
        _lastVelocitySampledAt =
            latestSnapshotTime(ranking) ?? _lastVelocitySampledAt;
        _initialLoading = false;
        _velocitySampling = false;
        _networkBusy = false;
        _downloadFraction.value = null;
        _errorMessage = null;
        _isOffline = false;
      });
      _rewatchMetadataStreams();
    } catch (error) {
      if (!mounted || gen != _generation) return;
      setState(() {
        _initialLoading = false;
        _velocitySampling = false;
        _networkBusy = false;
        _downloadFraction.value = null;
        _isOffline = error is NetworkException;
        _errorMessage = error is ForumException
            ? error.message
            : '计算增速榜失败，请稍后重试';
      });
    }
  }

  void _switchVelocityWindow(FeedVelocityWindow next) {
    if (_velocityWindow == next) return;
    unawaited(HapticFeedback.selectionClick());
    setState(() {
      _velocityWindow = next;
    });
    unawaited(_reload(force: false, isStartup: false));
  }

  void _applyPageOne(ThreadListPage page, ThreadListMode mode) {
    if (page.subforums.isNotEmpty) _subforums = page.subforums;
    if (mode == ThreadListMode.latest) {
      _stickyThreads = page.threads.where((t) => t.isSticky).toList();
    }
    _replaceFirstPage(page.threads, page.totalPages);
    if (mode == ThreadListMode.latest) {
      _saveLatestSnapshot();
    }
  }

  void _replaceFirstPage(List<ThreadSummary> rows, int totalPages) {
    setState(() {
      _initialLoading = false;
      _pendingMemberPage = null;
      _pendingFreshPage = null;
      _pendingNewCount = 0;
      _pages
        ..clear()
        ..[1] = rows;
      _requestedPages
        ..clear()
        ..add(1);
      _rowKeys.clear();
      _totalPages = totalPages;
      _errorMessage = null;
      _isOffline = false;
    });
    _rewatchMetadataStreams();
  }

  void _applyMemberPageOne(UserThreadsPage result) {
    _nextSearchPath = result.nextPagePath;
    _memberTopicCount = result.totalCount;
    _replaceFirstPage(_memberRows(result), result.totalPages);
  }

  void _applyPendingFreshPage() {
    final fresh = _pendingFreshPage;
    final member = _pendingMemberPage;
    if (member != null) {
      // A later page may still be in flight for the previous search cursor.
      _generation++;
      _prefetcher.cancelScope(_scopeKey);
      _networkBusy = false;
      _loadingMore = false;
      _nextPageFailed = false;
      _applyMemberPageOne(member);
    } else if (fresh != null) {
      // Cancel any in-flight pagination for the superseded page 1 snapshot.
      _generation++;
      unawaited(_firstPageSub?.cancel());
      _prefetcher.cancelScope(_scopeKey);
      _networkBusy = false;
      _loadingMore = false;
      _nextPageFailed = false;
      final mode =
          ref.read(activeFeedModeProvider).remoteMode ?? ThreadListMode.latest;
      _applyPageOne(fresh, mode);
      if (mode == ThreadListMode.latest) {
        unawaited(
          ref.read(forumRepositoryProvider).commitThreadListPage(fresh),
        );
      }
    } else {
      return;
    }
    unawaited(HapticFeedback.lightImpact());
    if (_scrollController.hasClients && _scrollController.offset > 0) {
      unawaited(
        _scrollController.animateTo(
          0,
          duration: DejavuMotion.standard(context),
          curve: DejavuMotion.standardCurve,
        ),
      );
    }
  }

  void _dismissPendingFreshPage() {
    setState(() {
      _pendingMemberPage = null;
      _pendingFreshPage = null;
      _pendingNewCount = 0;
    });
    _saveLatestSnapshot();
  }

  Future<void> _toggleThreadFavorite(
    ThreadSummary thread, {
    required bool currentlyFavorited,
  }) async {
    final store = ref.read(collectionsStoreProvider);
    if (!store.supportsRemoteFavorites) return;
    final offline = ref.read(appDependenciesProvider).networkPolicy.isOffline;
    if (offline) {
      if (mounted) {
        ScaffoldMessenger.maybeOf(
          context,
        )?.showSnackBar(const SnackBar(content: Text('离线时暂不可更改 4D4Y 远端收藏')));
      }
      return;
    }
    try {
      if (currentlyFavorited) {
        await store.removeFavoriteThread(thread.id, isOffline: offline);
      } else {
        await store.addFavoriteThread(
          threadId: thread.id,
          title: thread.title,
          boardId: thread.boardId,
          replyCount: thread.replyCount,
          lastPostAt: thread.lastPostAt,
          lastPoster: thread.lastPosterName,
          isOffline: offline,
        );
      }
    } catch (e) {
      if (mounted) {
        final msg = e is ForumException ? e.message : '操作收藏失败，请稍后重试';
        ScaffoldMessenger.maybeOf(
          context,
        )?.showSnackBar(SnackBar(content: Text(msg)));
      }
    }
  }

  Future<void> _loadNextPage() async {
    if (_isVelocityMode || _networkBusy || !_hasNextPage) return;
    final nextPage = _lastPage + 1;
    if (_requestedPages.contains(nextPage)) return;
    final gen = _generation;
    final op = ++_progressOp;
    _requestedPages.add(nextPage);
    setState(() {
      _loadingMore = true;
      _networkBusy = true;
      _downloadFraction.value = null;
    });

    try {
      final List<ThreadSummary> rows;
      final int totalPages;
      final source = widget.memberTopics;
      if (source != null) {
        final result = await ref
            .read(forumRepositoryProvider)
            .refreshMemberTopics(
              source.userId,
              page: nextPage,
              path: _nextSearchPath,
              scope: _scopeKey,
            );
        if (!mounted || gen != _generation) return;
        _nextSearchPath = result.nextPagePath;
        totalPages = result.totalPages;
        rows = _memberRows(result);
      } else {
        final repo = ref.read(forumRepositoryProvider);
        final page = await repo.refreshThreadList(
          _effectiveBoardId,
          page: nextPage,
          mode:
              ref.read(activeFeedModeProvider).remoteMode ??
              ThreadListMode.latest,
          priority: RequestPriority.prefetch,
          scope: _scopeKey,
          onProgress: (received, total) {
            if (!mounted || gen != _generation || op != _progressOp) return;
            if (total > 0) {
              _downloadFraction.value = (received / total).clamp(0, 1);
            }
          },
        );
        rows = page.threads;
        totalPages = page.totalPages;
      }
      if (!mounted || gen != _generation) return;
      setState(() {
        _pages[nextPage] = rows;
        _totalPages = totalPages;
        _nextPageFailed = false;
        _loadingMore = false;
        _networkBusy = false;
        _downloadFraction.value = null;
        _errorMessage = null;
        _isOffline = false;
      });
      _rewatchMetadataStreams();
      _saveLatestSnapshot();
    } catch (error) {
      if (!mounted || gen != _generation) return;
      _requestedPages.remove(nextPage);
      _nextPageFailed = true;
      setState(() {
        _loadingMore = false;
        _networkBusy = false;
        _downloadFraction.value = null;
        _isOffline = error is NetworkException;
        _errorMessage = error is ForumException ? error.message : '加载下一页失败';
      });
    }
  }

  void _rewatchMetadataStreams() {
    final ids = _mergedNormalThreads.map((t) => t.id).toList();
    unawaited(_readSub?.cancel());
    unawaited(_summarySub?.cancel());
    final repo = ref.read(forumRepositoryProvider);
    _readSub = repo.watchReadStates(ids).listen((map) {
      if (!mounted) return;
      setState(() => _readStates = map);
    });
    _summarySub = repo.watchSummarizedThreadIds(ids).listen((set) {
      if (!mounted) return;
      setState(() => _summarizedIds = set);
    });
  }

  void _markThreadRead(ThreadSummary thread) {
    final repo = ref.read(forumRepositoryProvider);
    unawaited(repo.markThreadRead(thread));
  }

  void _openThread(
    ThreadSummary thread, {
    bool openReplies = false,
    bool openAiOnEnter = false,
  }) {
    widget.onOpenThread(
      ThreadSelection(
        threadId: thread.id,
        locator: openReplies
            ? const LastPage()
            : threadTitleLocator(ref, _readStates[thread.id]?.lastReadPostId),
        initialTitle: thread.title,
        boardId: thread.boardId,
        authorName: thread.authorName,
        replyCount: thread.replyCount,
        openReplies: openReplies,
        openAiOnEnter: openAiOnEnter,
      ),
    );
  }

  Future<void> _openThreadDraft(ThreadSummary thread) async {
    final siteId = ref.read(forumAdapterProvider).siteId;
    final draft = await ref
        .read(composeDraftStoreProvider)
        .getThreadDraft(siteId, thread.id);
    if (!mounted) return;
    final targetPostId = draft?.target?.postId;
    final hasTarget = targetPostId != null && targetPostId.isNotEmpty;
    widget.onOpenThread(
      ThreadSelection(
        threadId: thread.id,
        locator: hasTarget
            ? ContainingPost(targetPostId)
            : threadTitleLocator(ref, _readStates[thread.id]?.lastReadPostId),
        initialTitle: thread.title,
        boardId: thread.boardId,
        authorName: thread.authorName,
        replyCount: thread.replyCount,
        openComposerOnEnter: true,
        spotlightOnEnter: hasTarget,
      ),
    );
  }

  Future<void> _editOwnThread(ThreadSummary thread) async {
    final adapter = ref.read(forumAdapterProvider);
    if (adapter is! EditableForumAdapter) return;
    final repo = ref.read(forumRepositoryProvider);
    String? firstPostId;
    try {
      final cached = await repo.loadCachedThreadPages(thread.id);
      final p1 = cached[1];
      if (p1 != null && p1.isNotEmpty) {
        firstPostId =
            (p1.where((p) => p.floor == 1).firstOrNull ?? p1.first).id;
      }
      if (firstPostId == null || firstPostId.isEmpty) {
        final fresh = await repo.refreshThreadPage(
          thread.id,
          const PageNumber(1),
        );
        firstPostId =
            (fresh.posts.where((p) => p.floor == 1).firstOrNull ??
                    fresh.posts.firstOrNull)
                ?.id;
      }
    } catch (e) {
      if (mounted) {
        setState(
          () => _errorMessage = e is ForumException ? e.message : '无法加载主题首楼',
        );
      }
      return;
    }
    if (!mounted || firstPostId == null || firstPostId.isEmpty) return;
    final existingDraft = await ref
        .read(composeDraftStoreProvider)
        .getDraft(ComposeDraft.editPostDraftId(adapter.siteId, firstPostId));
    if (!mounted) return;
    final boardName = ref.read(boardCatalogProvider).label(thread.boardId);
    final res = await openEditPostComposerModal(
      context,
      boardId: thread.boardId,
      boardName: boardName,
      threadId: thread.id,
      postId: firstPostId,
      page: 1,
      threadTitle: thread.title,
      isFirstPost: true,
      initialDraft: existingDraft,
    );
    if (!mounted || res == null) return;
    _latestSnapshots.remove(thread.boardId);
    unawaited(_reload(force: true, isStartup: false));
  }

  void _moveKeyboardSelection(int delta) {
    final items = _visibleThreads(
      widget.memberTopics == null
          ? ref.read(unreadOnlyProvider)
          : _memberUnreadOnly,
    );
    if (items.isEmpty) return;
    final nextIndex = (_highlightedIndex + delta).clamp(0, items.length - 1);
    setState(() {
      _highlightedIndex = nextIndex;
    });
    _scrollHighlightedIntoView(items[nextIndex].id, nextIndex);
    if (widget.isWide) {
      _openThread(items[nextIndex]);
    }
  }

  void _scrollHighlightedIntoView(String threadId, int index) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final rowCtx = _rowKeys[threadId]?.currentContext;
      if (rowCtx != null) {
        unawaited(
          Scrollable.ensureVisible(
            rowCtx,
            duration: DejavuMotion.micro(context),
            curve: DejavuMotion.microCurve,
            alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
          ),
        );
        return;
      }
      if (_scrollController.hasClients) {
        const approxRowHeight = 86.0;
        final target = (index * approxRowHeight).clamp(
          0.0,
          _scrollController.position.maxScrollExtent,
        );
        unawaited(
          _scrollController.animateTo(
            target,
            duration: DejavuMotion.standard(context),
            curve: DejavuMotion.standardCurve,
          ),
        );
      }
    });
  }

  void _openKeyboardHighlighted() {
    final items = _visibleThreads(
      widget.memberTopics == null
          ? ref.read(unreadOnlyProvider)
          : _memberUnreadOnly,
    );
    if (_highlightedIndex >= 0 && _highlightedIndex < items.length) {
      _openThread(items[_highlightedIndex]);
    }
  }

  void _switchParentBoard(String boardId) {
    if (ref.read(activeParentBoardProvider) == boardId &&
        ref.read(activeSubforumIdProvider) == null) {
      if (_subforums.isNotEmpty) {
        unawaited(_openSubforumSheet(context));
      }
      return;
    }
    _saveLatestSnapshot();
    unawaited(HapticFeedback.selectionClick());
    ref.read(activeParentBoardProvider.notifier).set(boardId);
    ref.read(activeSubforumIdProvider.notifier).set(null);
    ref.read(activeSubforumNameProvider.notifier).set(null);
    _subforums = const <Board>[];
    _stickyThreads = const <ThreadSummary>[];
    _pinnedExpanded = false;
    _velocityRanking = null;
    _lastVelocitySampledAt = null;
    final targetMode = ref.read(activeFeedModeProvider);
    if (targetMode == FeedSortMode.latest && _restoreLatestSnapshot(boardId)) {
      return;
    }
    unawaited(_reload(force: false, isStartup: false));
  }

  void _switchMode(FeedSortMode mode) {
    if (ref.read(activeFeedModeProvider) == mode) return;
    _saveLatestSnapshot();
    unawaited(HapticFeedback.selectionClick());
    ref.read(activeFeedModeProvider.notifier).set(mode);
    if (mode == FeedSortMode.latest &&
        _restoreLatestSnapshot(_effectiveBoardId)) {
      return;
    }
    unawaited(_reload(force: false, isStartup: false));
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final trade = ref.watch(tradeExtensionProvider);
    final parentBoard = ref.watch(activeParentBoardProvider);
    final subforumName = ref.watch(activeSubforumNameProvider);
    final roots = ref.watch(visibleRootBoardsProvider);
    if (widget.memberTopics == null &&
        _loadedBoardId.isNotEmpty &&
        _effectiveBoardId != _loadedBoardId) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || widget.memberTopics != null) return;
        final currentBoard = _effectiveBoardId;
        if (currentBoard == _loadedBoardId) return;
        _saveLatestSnapshot();
        _subforums = const <Board>[];
        _stickyThreads = const <ThreadSummary>[];
        _pinnedExpanded = false;
        _velocityRanking = null;
        _lastVelocitySampledAt = null;
        final targetMode = ref.read(activeFeedModeProvider);
        if (targetMode == FeedSortMode.latest &&
            _restoreLatestSnapshot(currentBoard)) {
          return;
        }
        unawaited(_reload(force: false, isStartup: false));
      });
    }
    final isSingleBoard = roots.length == 1;
    final boardTabs = isSingleBoard
        ? _SingleBoardMastheadTitle(
            key: const Key('feed_single_board_title'),
            label: subforumName ?? roots.first.name,
            showCaret: _subforums.isNotEmpty,
            onTap: _subforums.isNotEmpty
                ? () => unawaited(_openSubforumSheet(context))
                : null,
          )
        : Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              for (final (index, board) in roots.indexed) ...[
                if (index > 0) const SizedBox(width: 16),
                _BoardTab(
                  label: parentBoard == board.id && subforumName != null
                      ? subforumName
                      : board.name,
                  active: parentBoard == board.id,
                  showCaret: parentBoard == board.id && _subforums.isNotEmpty,
                  onTap: () {
                    if (parentBoard == board.id && _subforums.isNotEmpty) {
                      unawaited(_openSubforumSheet(context));
                    } else {
                      _switchParentBoard(board.id);
                    }
                  },
                ),
              ],
            ],
          );
    final feedMode = ref.watch(activeFeedModeProvider);
    final isVelocity =
        widget.memberTopics == null && feedMode == FeedSortMode.velocity;
    final unreadOnly = widget.memberTopics == null
        ? ref.watch(unreadOnlyProvider)
        : _memberUnreadOnly;
    final selectedId = ref.watch(selectedThreadProvider)?.threadId;
    final avatarCache = ref.watch(avatarCacheProvider);
    final adapter = ref.watch(forumAdapterProvider);
    final aiSettings = ref.watch(appSettingsProvider);
    final aiState = ref.watch(aiTaskOrchestratorProvider);
    final aiOrchestrator = ref.read(aiTaskOrchestratorProvider.notifier);

    final velocityEntries = isVelocity
        ? _visibleVelocityEntries(unreadOnly)
        : const <FeedVelocityEntry>[];
    final visible = isVelocity
        ? velocityEntries.map((e) => e.thread).toList()
        : _visibleThreads(unreadOnly);
    final velocityByThreadId = isVelocity
        ? <String, FeedVelocityMetric>{
            for (final entry in velocityEntries) entry.thread.id: entry.metric,
          }
        : const <String, FeedVelocityMetric>{};
    final visibleMeasuredCount = isVelocity
        ? velocityEntries.where((e) => e.metric.measured).length
        : 0;
    final hasAnyLoadedData = isVelocity
        ? (_velocityRanking?.entries.isNotEmpty ?? false)
        : _pages.isNotEmpty;
    final dateBuckets =
        widget.memberTopics == null && feedMode == FeedSortMode.latest
        ? bucketFeedDates(visible)
        : const <int, FeedDateBucket>{};
    final hasMorePages = _hasNextPage;

    return ColoredBox(
      color: tokens.bgSurface,
      child: Column(
        children: <Widget>[
          if (widget.memberTopics case final source?)
            SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                child: Row(
                  children: [
                    IconButton(
                      tooltip: '返回',
                      onPressed: widget.onExitMemberTopics,
                      icon: const Icon(FLucideIcons.arrowLeft, size: 18),
                    ),
                    Expanded(
                      child: Text(
                        '${source.username} 的主题',
                        style: type.sectionHeading,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (_memberTopicCount != null)
                      Text('共 $_memberTopicCount 帖', style: type.metaMono),
                    _unreadToggle(unreadOnly, tokens),
                    IconButton(
                      tooltip: '刷新主题',
                      onPressed: _networkBusy
                          ? null
                          : () => _reload(force: true, isStartup: false),
                      icon: const Icon(FLucideIcons.refreshCw, size: 16),
                    ),
                  ],
                ),
              ),
            )
          else
            // Clean 2-Tier Editorial Masthead (Tier 2 collapses smoothly on mobile scroll)
            SafeArea(
              bottom: false,
              child: Container(
                padding: const EdgeInsets.fromLTRB(16, 10, 12, 0),
                decoration: BoxDecoration(
                  color: tokens.bgSurface,
                  border: Border(
                    bottom: BorderSide(color: tokens.borderSubtle),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    // Tier 1: Board Tabs + Inline Subforum Caret + Compact Unread / Pinned Triggers
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: roots.length <= 2
                              ? FittedBox(
                                  fit: BoxFit.scaleDown,
                                  alignment: Alignment.centerLeft,
                                  child: boardTabs,
                                )
                              : SingleChildScrollView(
                                  scrollDirection: Axis.horizontal,
                                  child: boardTabs,
                                ),
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          flex: 0,
                          child: LayoutBuilder(
                            builder: (ctx, _) {
                              final screenW = MediaQuery.sizeOf(ctx).width;
                              final maxPillW = widget.isWide
                                  ? 240.0
                                  : (screenW < 360 ? 116.0 : 168.0);
                              return ConstrainedBox(
                                constraints: BoxConstraints(maxWidth: maxPillW),
                                child: SingleChildScrollView(
                                  scrollDirection: Axis.horizontal,
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: <Widget>[
                                      if (_stickyThreads
                                          .isNotEmpty) ...<Widget>[
                                        _MastheadActionPill(
                                          key: const Key('feed_pinned_toggle'),
                                          icon: FLucideIcons.pin,
                                          label: '置顶 ${_stickyThreads.length}',
                                          active: _pinnedExpanded,
                                          trailingIcon: _pinnedExpanded
                                              ? FLucideIcons.chevronUp
                                              : FLucideIcons.chevronDown,
                                          onTap: () {
                                            unawaited(
                                              HapticFeedback.selectionClick(),
                                            );
                                            setState(
                                              () => _pinnedExpanded =
                                                  !_pinnedExpanded,
                                            );
                                          },
                                        ),
                                        const SizedBox(width: 6),
                                      ],
                                      _unreadToggle(unreadOnly, tokens),
                                      if (ref.read(forumAdapterProvider)
                                          is WritableForumAdapter) ...<Widget>[
                                        const SizedBox(width: 6),
                                        Tooltip(
                                          message: '发布新主题 (Shift+N)',
                                          child: _MastheadActionPill(
                                            key: const Key(
                                              'feed_new_thread_button',
                                            ),
                                            icon: FLucideIcons.penLine,
                                            label: '发帖',
                                            active: false,
                                            onTap: () {
                                              unawaited(
                                                HapticFeedback.selectionClick(),
                                              );
                                              unawaited(
                                                _openNewThreadComposer(),
                                              );
                                            },
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                        if (ref.watch(boardCatalogProvider).roots.length >
                            1) ...<Widget>[
                          const SizedBox(width: 4),
                          _MastheadIconButton(
                            key: const Key('feed_board_manage_button'),
                            anchorKey: _boardManageBtnKey,
                            icon: FLucideIcons.slidersHorizontal,
                            tooltip: '管理可见版块与默认首版',
                            onTap: () {
                              unawaited(HapticFeedback.selectionClick());
                              final anchor = widget.isWide
                                  ? editorialAnchorRectFromContext(
                                      _boardManageBtnKey.currentContext,
                                    )
                                  : null;
                              unawaited(
                                BoardVisibilityManager.open(
                                  context,
                                  anchorRect: anchor,
                                ),
                              );
                            },
                          ),
                        ],
                        if (!widget.isWide) ...<Widget>[
                          const SizedBox(width: 4),
                          EditorialSearchAnchorButton(
                            buttonKey: const Key('feed_search_anchor_btn'),
                            tooltip: '统一搜索',
                            onPressed: () => ref
                                .read(globalSearchLauncherProvider)
                                .openSearch
                                ?.call(),
                          ),
                        ],
                        if (widget.isWide) ...<Widget>[
                          const SizedBox(width: 2),
                          IconButton(
                            tooltip: '刷新 (R)',
                            onPressed: () =>
                                _reload(force: true, isStartup: false),
                            visualDensity: VisualDensity.compact,
                            icon: Icon(
                              FLucideIcons.refreshCw,
                              size: 15,
                              color: tokens.inkSecondary,
                            ),
                          ),
                        ],
                      ],
                    ),
                    // Tier 2: Crisp non-clipping Segmented Sort Control (collapses on scroll on mobile)
                    ValueListenableBuilder<bool>(
                      valueListenable: _chromeHidden,
                      builder: (context, hidden, sortBar) => AnimatedSize(
                        duration: DejavuMotion.standard(context),
                        curve: DejavuMotion.standardCurve,
                        alignment: Alignment.topCenter,
                        child: !widget.isWide && hidden
                            ? const SizedBox(height: 8)
                            : sortBar,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.only(top: 10, bottom: 10),
                        child: LayoutBuilder(
                          builder: (context, constraints) {
                            final textScale =
                                MediaQuery.textScalerOf(context).scale(12) /
                                12.0;
                            // Keep symmetric two-character labels crisp at 320dp + 1.5x scale.
                            final showVelocityIcon =
                                constraints.maxWidth / textScale >= 300;
                            return EditorialSegmentedControl<FeedSortMode>(
                              compact: true,
                              selected: feedMode,
                              segments: <EditorialSegment<FeedSortMode>>[
                                const EditorialSegment<FeedSortMode>(
                                  value: FeedSortMode.latest,
                                  label: '最新',
                                ),
                                const EditorialSegment<FeedSortMode>(
                                  value: FeedSortMode.hot,
                                  label: '热门',
                                ),
                                const EditorialSegment<FeedSortMode>(
                                  value: FeedSortMode.digest,
                                  label: '精华',
                                ),
                                EditorialSegment<FeedSortMode>(
                                  value: FeedSortMode.velocity,
                                  label: '增速',
                                  icon: showVelocityIcon
                                      ? FLucideIcons.trendingUp
                                      : null,
                                ),
                              ],
                              onChanged: _switchMode,
                            );
                          },
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),

          // In-place smooth expandable Pinned Archival Drawer (no jarring modal)
          AnimatedSize(
            duration: DejavuMotion.standard(context),
            curve: DejavuMotion.standardCurve,
            alignment: Alignment.topCenter,
            child: _pinnedExpanded && _stickyThreads.isNotEmpty
                ? _InlinePinnedDrawer(
                    stickyThreads: _stickyThreads,
                    onOpenSticky: (sticky) => _openThread(sticky),
                  )
                : const SizedBox.shrink(),
          ),

          // Compact velocity control strip & cold-start notice (only in velocity mode)
          if (isVelocity) ...<Widget>[
            _VelocityControlStrip(
              window: _velocityWindow,
              totalCount: visible.length,
              measuredCount: visibleMeasuredCount,
              lastSampledAt: _lastVelocitySampledAt,
              sampling: _velocitySampling,
              coldStart: visible.isNotEmpty && visibleMeasuredCount == 0,
              onWindowChanged: _switchVelocityWindow,
              onSampleRefresh: () => _reload(force: true, isStartup: false),
            ),
            if (visible.isNotEmpty && visibleMeasuredCount == 0)
              const _VelocityColdStartNotice(
                key: Key('feed_velocity_cold_start_notice'),
              ),
          ],
          // Non-intrusive cold-start crash recovery banner when a prior session
          // persisted an exception into `crash_ring.jsonl`.
          if (widget.memberTopics == null)
            StreamBuilder<void>(
              stream: ref.read(appDependenciesProvider).debugHub.changes,
              builder: (context, _) {
                final hub = ref.read(appDependenciesProvider).debugHub;
                final prior = hub.pendingPreviousSessionCrash;
                if (prior == null) return const SizedBox.shrink();
                return ColdStartCrashRecoveryBanner(
                  record: prior,
                  onOpenFeedback: (anchorRect) => unawaited(
                    showEditorialQuickFeedback(
                      context,
                      anchorRect: anchorRect,
                      launch: FeedbackLaunchContext(
                        initialSymptom: '页面白屏/崩溃',
                        primaryError: prior,
                        fromColdStartRecovery: true,
                      ),
                    ),
                  ),
                  onDismiss: () =>
                      unawaited(hub.acknowledgePreviousSessionCrashes()),
                );
              },
            ),

          // Concurrency full banner when triggering background AI summary from feed
          if (_aiConcurrencyNotice != null)
            AiConcurrencyLimitBanner(
              message: _aiConcurrencyNotice!,
              onDismiss: () => setState(() => _aiConcurrencyNotice = null),
              onManageQueue: () => ref
                  .read(aiTaskNavigationHandleProvider)
                  .openQueueSheet
                  ?.call(),
            ),

          // Offline / non-blocking error strip when cached data exists
          if (_errorMessage != null && hasAnyLoadedData)
            EditorialStatusBanner(
              message: _isOffline && widget.memberTopics == null
                  ? '离线模式 · 正在展示本地缓存'
                  : _errorMessage!,
              actionLabel: _nextPageFailed ? '重试下一页' : '重试',
              onAction: _nextPageFailed
                  ? _loadNextPage
                  : () => _reload(force: true, isStartup: false),
            ),

          // Non-overlapping inline SWR update bar when user is at top of feed
          AnimatedSize(
            duration: DejavuMotion.standard(context),
            curve: DejavuMotion.standardCurve,
            alignment: Alignment.topCenter,
            child: (_hasPendingChanges && !_scrolledPastTop)
                ? _InlineNewPostsStrip(
                    key: const Key('feed_new_posts_pill'),
                    label: _updateLabel,
                    onTap: _applyPendingFreshPage,
                    onDismiss: _dismissPendingFreshPage,
                  )
                : const SizedBox.shrink(),
          ),

          // Main Feed List + Floating "N 条新动态" Pill when scrolled down
          Expanded(
            child: Stack(
              children: <Widget>[
                if (_initialLoading && !hasAnyLoadedData)
                  ListView.builder(
                    itemCount: 8,
                    itemBuilder: (_, _) => const _FeedSkeletonRow(),
                  )
                else if (_errorMessage != null && !hasAnyLoadedData)
                  EditorialEmptyState(
                    icon: FLucideIcons.wifiOff,
                    title: _isOffline ? '离线，网络连接失败' : '加载失败',
                    subtitle: _errorMessage,
                    actionLabel: '重新加载',
                    onAction: () => _reload(force: true, isStartup: false),
                  )
                else if (visible.isEmpty)
                  EditorialEmptyState(
                    icon: isVelocity
                        ? FLucideIcons.trendingUp
                        : FLucideIcons.bookOpen,
                    title: unreadOnly
                        ? (isVelocity ? '当前窗口内暂无未读活跃帖' : '当前已加载页均已读毕')
                        : (isVelocity
                              ? '${_velocityWindow.label} 窗口内暂无本地缓存主题'
                              : '暂无帖子'),
                    subtitle: isVelocity
                        ? (unreadOnly
                              ? '可取消「只看未读」或切换时间窗口查看'
                              : '点击采样获取本版块最新列表，或切换更长时间窗口')
                        : (unreadOnly ? '享受片刻安静，或继续加载下一页探索' : null),
                    actionLabel: isVelocity
                        ? '采样刷新'
                        : (hasMorePages ? '加载下一页' : '刷新'),
                    onAction: isVelocity
                        ? () => _reload(force: true, isStartup: false)
                        : (hasMorePages
                              ? _loadNextPage
                              : () => _reload(force: true, isStartup: false)),
                  )
                else
                  RefreshIndicator(
                    color: tokens.accentPrimary,
                    backgroundColor: tokens.bgSurface,
                    onRefresh: () => _reload(force: true, isStartup: false),
                    child: Scrollbar(
                      controller: _scrollController,
                      child: ListView.builder(
                        controller: _scrollController,
                        padding: EdgeInsets.only(
                          bottom: widget.isWide ? 24 : 96,
                        ),
                        itemCount: visible.length + 1,
                        itemBuilder: (context, index) {
                          if (index == visible.length) {
                            return _buildFooter(
                              tokens,
                              type,
                              hasMorePages: hasMorePages,
                            );
                          }
                          final thread = visible[index];
                          final isFavorited = _favoriteIds.contains(thread.id);
                          final noteCount = _noteCountsByThread[thread.id] ?? 0;
                          final readState = _visualStateFor(thread);
                          final velocityMetric = velocityByThreadId[thread.id];
                          final runningAiTask = aiState.runningTaskForThread(
                            thread.id,
                          );
                          final unreadAiTask = aiState
                              .unreadCompletedTaskForThread(thread.id);
                          final row = KeyedSubtree(
                            key: isVelocity
                                ? null
                                : _rowKeys.putIfAbsent(
                                    thread.id,
                                    GlobalKey.new,
                                  ),
                            child: EditorialFeedRow(
                              key: ValueKey<String>(
                                isVelocity
                                    ? 'feed_vel_${thread.id}'
                                    : 'feed_${thread.id}',
                              ),
                              tradeExtension: trade,
                              thread: thread,
                              readState: readState,
                              velocity: velocityMetric,
                              onInspectVelocity: velocityMetric == null
                                  ? null
                                  : () {
                                      final replyLabel = thread.replyCount == 0
                                          ? '查看首楼'
                                          : readState ==
                                                ThreadReadVisualState
                                                    .hasNewReplies
                                          ? '直达新回复'
                                          : '直达末楼';
                                      unawaited(
                                        showFeedVelocityInspectSheet(
                                          context: context,
                                          thread: thread,
                                          metric: velocityMetric,
                                          replyActionLabel: replyLabel,
                                          onOpenThread: () {
                                            _highlightedIndex = index;
                                            _openThread(thread);
                                          },
                                          onOpenReplies: () {
                                            _highlightedIndex = index;
                                            _openThread(
                                              thread,
                                              openReplies: true,
                                            );
                                          },
                                        ),
                                      );
                                    },
                              selected:
                                  widget.isWide && selectedId == thread.id,
                              highlighted:
                                  widget.isWide && index == _highlightedIndex,
                              hasAiSummary: _summarizedIds.contains(thread.id),
                              aiRunning: runningAiTask != null,
                              aiUnreadCompleted: unreadAiTask != null,
                              aiStepRatio: runningAiTask?.stepRatioLabel ?? '',
                              aiHairlinePhase: runningAiTask != null
                                  ? mapAiRunPhase(
                                      runningAiTask.ledger?.phase ??
                                          AiRunPhase.tooling,
                                    )
                                  : EditorialAiProgressPhase.idle,
                              showBottomBorder: !dateBuckets.containsKey(
                                index + 1,
                              ),
                              avatarCache: avatarCache,
                              avatarUri: adapter.avatarUri(thread.authorId),
                              enableSwipeActions: !widget.isWide,
                              onOpenThread: () {
                                _highlightedIndex = index;
                                _openThread(thread);
                              },
                              onOpenReplies: () {
                                _highlightedIndex = index;
                                _openThread(thread, openReplies: true);
                              },
                              onMarkRead: () => _markThreadRead(thread),
                              noteCount: noteCount,
                              hasDraft: _draftThreadIds.contains(thread.id),
                              onTapDraft: _draftThreadIds.contains(thread.id)
                                  ? () {
                                      _highlightedIndex = index;
                                      unawaited(_openThreadDraft(thread));
                                    }
                                  : null,
                              onTapNoteCount: noteCount > 0
                                  ? () {
                                      ref
                                          .read(
                                            collectionsLaunchIntentProvider
                                                .notifier,
                                          )
                                          .set(
                                            CollectionsLaunchIntent(
                                              initialTabIndex: 1,
                                              focusThreadId: thread.id,
                                              returnTarget:
                                                  CollectionsReturnTarget.feed,
                                            ),
                                          );
                                      ref
                                          .read(
                                            meWorkspaceSectionProvider.notifier,
                                          )
                                          .set(MeWorkspaceSection.collections);
                                      ref
                                          .read(activeNavTabProvider.notifier)
                                          .set(2);
                                      widget.onExitMemberTopics?.call();
                                    }
                                  : null,
                              isFavorited: isFavorited,
                              onToggleFavorite:
                                  ref
                                      .read(collectionsStoreProvider)
                                      .supportsRemoteFavorites
                                  ? () => unawaited(
                                      _toggleThreadFavorite(
                                        thread,
                                        currentlyFavorited: isFavorited,
                                      ),
                                    )
                                  : null,
                              onEditThread:
                                  adapter is EditableForumAdapter &&
                                      ref
                                              .watch(currentSessionProvider)
                                              ?.userId ==
                                          thread.authorId &&
                                      thread.authorId.isNotEmpty
                                  ? () => unawaited(_editOwnThread(thread))
                                  : null,
                              onQuickAiSummary: () {
                                _highlightedIndex = index;
                                _openThread(thread, openAiOnEnter: true);
                              },
                              onBackgroundAiSummary: aiSettings.aiEnabled
                                  ? () {
                                      unawaited(HapticFeedback.lightImpact());
                                      final res = aiOrchestrator
                                          .startThreadSummary(
                                            threadId: thread.id,
                                            threadTitle: thread.title,
                                            boardId: thread.boardId,
                                          );
                                      if (res.status ==
                                              AiTaskStartStatus
                                                  .concurrencyFull ||
                                          res.status ==
                                              AiTaskStartStatus.unconfigured) {
                                        setState(
                                          () => _aiConcurrencyNotice =
                                              res.message,
                                        );
                                      } else if (_aiConcurrencyNotice != null) {
                                        setState(
                                          () => _aiConcurrencyNotice = null,
                                        );
                                      }
                                    }
                                  : null,
                              onStopAiSummary: runningAiTask != null
                                  ? () =>
                                        aiOrchestrator.cancel(runningAiTask.id)
                                  : null,
                              onPrefetchIntent: () {
                                unawaited(
                                  ref
                                      .read(prefetcherProvider)
                                      .prefetchThreadPage(
                                        thread.id,
                                        threadTitleLocator(
                                          ref,
                                          _readStates[thread.id]
                                              ?.lastReadPostId,
                                        ),
                                        scope: _scopeKey,
                                      ),
                                );
                              },
                              onCopyLink: () {
                                final url = adapter
                                    .threadWebUri(thread.id)
                                    .toString();
                                unawaited(
                                  Clipboard.setData(ClipboardData(text: url)),
                                );
                              },
                              onOpenInBrowser: () {
                                unawaited(
                                  launchUrl(
                                    adapter.threadWebUri(thread.id),
                                    mode: LaunchMode.externalApplication,
                                  ),
                                );
                              },
                            ),
                          );
                          final bucket = dateBuckets[index];
                          final item = bucket == null
                              ? row
                              : Column(
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    _FeedDateDivider(
                                      key: ValueKey(
                                        'feed_date_divider_${bucket.day.year}-'
                                        '${bucket.day.month}-${bucket.day.day}',
                                      ),
                                      bucket: bucket,
                                      showTopBorder: index > 0,
                                    ),
                                    row,
                                  ],
                                );
                          if (index < 6 && (isVelocity || _pages.length == 1)) {
                            return _CappedStaggerEntrance(
                              index: index,
                              child: item,
                            );
                          }
                          return item;
                        },
                      ),
                    ),
                  ),

                // Non-Disruptive Floating "有 N 条新动态 · 点击更新" Pill when scrolled down
                if (_hasPendingChanges && _scrolledPastTop)
                  Positioned(
                    top: 12,
                    left: 0,
                    right: 0,
                    child: Center(
                      child: EditorialFloatingPill(
                        key: const Key('feed_new_posts_pill'),
                        icon: FLucideIcons.arrowUp,
                        label: _updateLabel,
                        accentColor: tokens.accentPrimary,
                        onTap: _applyPendingFreshPage,
                        onDismiss: _dismissPendingFreshPage,
                      ),
                    ),
                  ),
              ],
            ),
          ),

          // Fixed 2px editorial download hairline (never shifts layout)
          SizedBox(
            height: 2,
            child: _networkBusy
                ? ValueListenableBuilder<double?>(
                    valueListenable: _downloadFraction,
                    builder: (_, fraction, _) => EditorialAiHairline(
                      key: const Key('feed_download_hairline'),
                      phase: EditorialAiProgressPhase.tooling,
                      determinateProgress: fraction,
                      color: tokens.accentPrimary,
                    ),
                  )
                : const SizedBox.shrink(),
          ),
        ],
      ),
    );
  }

  Widget _unreadToggle(bool unreadOnly, DejavuThemeTokens tokens) => Tooltip(
    message: unreadOnly ? '显示全部帖子 (U)' : '只看未读 (U)',
    child: _MastheadIconToggle(
      key: const Key('feed_unread_toggle'),
      icon: unreadOnly ? FLucideIcons.circleDot : FLucideIcons.filter,
      active: unreadOnly,
      accentColor: tokens.accentPrimary,
      onTap: () {
        unawaited(HapticFeedback.selectionClick());
        _toggleUnread();
      },
    ),
  );

  Widget _buildFooter(
    DejavuThemeTokens tokens,
    DejavuTypography type, {
    required bool hasMorePages,
  }) {
    if (_isVelocityMode) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 22),
        child: Center(
          child: Text(
            '— 本地 ${_velocityWindow.label} 窗口共 ${_visibleThreads(ref.read(unreadOnlyProvider)).length} 篇 —',
            style: type.metaMono,
          ),
        ),
      );
    }
    if (_loadingMore) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 20),
        child: Center(child: EditorialPulseSkeleton(width: 96, height: 10)),
      );
    }
    if (!hasMorePages) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 22),
        child: Center(child: Text('— 已阅读至末页 —', style: type.metaMono)),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 18),
      child: Center(
        child: EditorialButton(
          label: '加载下一页',
          compact: true,
          variant: EditorialButtonVariant.ghost,
          onPressed: _loadNextPage,
        ),
      ),
    );
  }

  Future<void> _openSubforumSheet(BuildContext context) async {
    final tokens = DejavuThemeTokens.of(context);
    final activeSub = ref.read(activeSubforumIdProvider);
    final parentName = ref
        .read(boardCatalogProvider)
        .label(ref.read(activeParentBoardProvider));
    await showEditorialAdaptiveSheet<void>(
      context: Navigator.of(context, rootNavigator: true).context,
      desktopMaxWidth: 380,
      builder: (ctx, isDialog) => EditorialSheetContainer(
        isDialog: isDialog,
        title: '$parentName 子版块',
        subtitle: '选择子版块或返回主版块',
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
        child: Material(
          color: Colors.transparent,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                title: Text('全部（$parentName）'),
                trailing: activeSub == null
                    ? Icon(
                        FLucideIcons.check,
                        size: 16,
                        color: tokens.accentPrimary,
                      )
                    : null,
                onTap: () {
                  Navigator.pop(ctx);
                  if (activeSub == null) return;
                  _saveLatestSnapshot();
                  ref.read(activeSubforumIdProvider.notifier).set(null);
                  ref.read(activeSubforumNameProvider.notifier).set(null);
                  _stickyThreads = const <ThreadSummary>[];
                  _pinnedExpanded = false;
                  _velocityRanking = null;
                  _lastVelocitySampledAt = null;
                  final targetBoardId = _effectiveBoardId;
                  if (ref.read(activeFeedModeProvider) == FeedSortMode.latest &&
                      _restoreLatestSnapshot(targetBoardId)) {
                    return;
                  }
                  unawaited(_reload(force: false, isStartup: false));
                },
              ),
              for (final sub in _subforums)
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                  title: Text(sub.name),
                  trailing: activeSub == sub.id
                      ? Icon(
                          FLucideIcons.check,
                          size: 16,
                          color: tokens.accentPrimary,
                        )
                      : null,
                  onTap: () {
                    Navigator.pop(ctx);
                    if (activeSub == sub.id) return;
                    _saveLatestSnapshot();
                    ref.read(activeSubforumIdProvider.notifier).set(sub.id);
                    ref.read(activeSubforumNameProvider.notifier).set(sub.name);
                    _stickyThreads = const <ThreadSummary>[];
                    _pinnedExpanded = false;
                    _velocityRanking = null;
                    _lastVelocitySampledAt = null;
                    if (ref.read(activeFeedModeProvider) ==
                            FeedSortMode.latest &&
                        _restoreLatestSnapshot(sub.id)) {
                      return;
                    }
                    unawaited(_reload(force: false, isStartup: false));
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _VelocityControlStrip extends StatelessWidget {
  const _VelocityControlStrip({
    required this.window,
    required this.totalCount,
    required this.measuredCount,
    required this.lastSampledAt,
    required this.sampling,
    required this.coldStart,
    required this.onWindowChanged,
    required this.onSampleRefresh,
  });

  final FeedVelocityWindow window;
  final int totalCount;
  final int measuredCount;
  final DateTime? lastSampledAt;
  final bool sampling;
  final bool coldStart;
  final ValueChanged<FeedVelocityWindow> onWindowChanged;
  final VoidCallback onSampleRefresh;

  String _formatClock(DateTime dt) {
    final local = dt.toLocal();
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    return '$hh:$mm';
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final statsText = totalCount == 0
        ? '0篇'
        : measuredCount == 0
        ? '$totalCount篇 · 均值估算'
        : '$totalCount篇 · $measuredCount实测';
    final sampleLabel = sampling
        ? '采样中'
        : coldStart
        ? '采样校准'
        : (lastSampledAt != null ? _formatClock(lastSampledAt!) : '采样');
    final buttonBg = coldStart ? tokens.accentPrimarySoft : tokens.bgSurface;
    final buttonBorder = coldStart
        ? tokens.accentPrimaryBorder
        : tokens.borderSubtle;
    final buttonFg = coldStart ? tokens.accentPrimary : tokens.inkSecondary;

    return Container(
      key: const Key('feed_velocity_control_strip'),
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      decoration: BoxDecoration(
        color: tokens.bgCanvas,
        border: Border(bottom: BorderSide(color: tokens.borderSubtle)),
      ),
      child: Row(
        children: <Widget>[
          // Mini two-option window capsule
          Container(
            padding: const EdgeInsets.all(2),
            decoration: BoxDecoration(
              color: tokens.bgSubtle,
              borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
              border: Border.all(color: tokens.borderSubtle),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                for (final option in FeedVelocityWindow.values)
                  _VelocityWindowChip(
                    key: ValueKey('feed_velocity_window_${option.name}'),
                    label: option.label,
                    selected: option == window,
                    onTap: () => onWindowChanged(option),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              statsText,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: type.metaMono.copyWith(
                fontSize: 10.5,
                color: tokens.inkMuted,
              ),
            ),
          ),
          const SizedBox(width: 8),
          TactilePress(
            enabled: !sampling,
            child: Material(
              color: buttonBg,
              borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
              child: InkWell(
                key: const Key('feed_velocity_sample_button'),
                onTap: sampling ? null : onSampleRefresh,
                borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
                child: AnimatedContainer(
                  duration: DejavuMotion.micro(context),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
                    border: Border.all(color: buttonBorder),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      if (sampling)
                        EditorialBreathingDot(size: 6.5, color: buttonFg)
                      else
                        Icon(
                          FLucideIcons.refreshCw,
                          size: 11.5,
                          color: buttonFg,
                        ),
                      const SizedBox(width: 4),
                      Text(
                        sampleLabel,
                        maxLines: 1,
                        softWrap: false,
                        style: type.metaMono.copyWith(
                          fontSize: 10.5,
                          fontWeight: coldStart
                              ? FontWeight.w600
                              : FontWeight.w500,
                          color: buttonFg,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _VelocityWindowChip extends StatelessWidget {
  const _VelocityWindowChip({
    required this.label,
    required this.selected,
    required this.onTap,
    super.key,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: AnimatedContainer(
        duration: DejavuMotion.micro(context),
        curve: DejavuMotion.microCurve,
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        decoration: BoxDecoration(
          color: selected ? tokens.bgSurface : Colors.transparent,
          borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs + 1),
          border: Border.all(
            color: selected ? tokens.borderSubtle : Colors.transparent,
          ),
        ),
        child: Text(
          label,
          maxLines: 1,
          softWrap: false,
          style: type.uiLabel.copyWith(
            fontSize: 11,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            color: selected ? tokens.inkPrimary : tokens.inkMuted,
          ),
        ),
      ),
    );
  }
}

class _VelocityColdStartNotice extends StatelessWidget {
  const _VelocityColdStartNotice({super.key});

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
      decoration: BoxDecoration(
        color: tokens.semanticWarningSoft,
        border: Border(bottom: BorderSide(color: tokens.semanticWarningBorder)),
      ),
      child: Text(
        '首次进入尚无历史快照，当前按存活均值估算',
        style: type.uiLabel.copyWith(
          fontSize: 11,
          fontWeight: FontWeight.w500,
          color: tokens.semanticWarning,
        ),
      ),
    );
  }
}

/// Non-overlapping slim inline SWR update bar shown right below the masthead
/// when the user is at the top of the feed (transitions to floating pill on scroll).
class _InlineNewPostsStrip extends StatelessWidget {
  const _InlineNewPostsStrip({
    required this.label,
    required this.onTap,
    required this.onDismiss,
    super.key,
  });

  final String label;
  final VoidCallback onTap;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: tokens.accentPrimary.withValues(
          alpha: tokens.isDark ? 0.14 : 0.075,
        ),
        border: Border(
          bottom: BorderSide(
            color: tokens.accentPrimary.withValues(alpha: 0.28),
          ),
        ),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 7, 10, 7),
            child: Row(
              children: <Widget>[
                Icon(
                  FLucideIcons.arrowUp,
                  size: 13.5,
                  color: tokens.accentPrimary,
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    label,
                    style: type.uiLabel.copyWith(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: tokens.accentPrimary,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: onDismiss,
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: Icon(Icons.close, size: 14, color: tokens.inkMuted),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _InlinePinnedDrawer extends StatelessWidget {
  const _InlinePinnedDrawer({
    required this.stickyThreads,
    required this.onOpenSticky,
  });

  final List<ThreadSummary> stickyThreads;
  final ValueChanged<ThreadSummary> onOpenSticky;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: tokens.bgCanvas,
        border: Border(bottom: BorderSide(color: tokens.borderSubtle)),
      ),
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          for (var i = 0; i < stickyThreads.length; i++) ...<Widget>[
            InkWell(
              onTap: () => onOpenSticky(stickyThreads[i]),
              borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 6),
                child: Row(
                  children: <Widget>[
                    Icon(
                      FLucideIcons.pin,
                      size: 13,
                      color: tokens.accentPrimary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        stickyThreads[i].title,
                        style: type.uiLabel.copyWith(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '${stickyThreads[i].replyCount}',
                      style: type.metaMono.copyWith(
                        fontSize: 11,
                        color: tokens.inkMuted,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (i < stickyThreads.length - 1)
              Divider(height: 1, color: tokens.borderSubtle),
          ],
        ],
      ),
    );
  }
}

class _BoardTab extends StatelessWidget {
  const _BoardTab({
    required this.label,
    required this.active,
    required this.onTap,
    this.showCaret = false,
  });

  final String label;
  final bool active;
  final VoidCallback onTap;
  final bool showCaret;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                label,
                style: type.sectionHeading.copyWith(
                  fontSize: 16.5,
                  color: active ? tokens.inkPrimary : tokens.inkMuted,
                ),
              ),
              if (showCaret) ...<Widget>[
                const SizedBox(width: 3),
                Icon(
                  FLucideIcons.chevronDown,
                  size: 14,
                  color: active ? tokens.accentPrimary : tokens.inkMuted,
                ),
              ],
            ],
          ),
          const SizedBox(height: 4),
          AnimatedContainer(
            duration: DejavuMotion.standard(context),
            curve: DejavuMotion.standardCurve,
            height: 2,
            width: active ? 24 : 0,
            decoration: BoxDecoration(
              color: tokens.accentPrimary,
              borderRadius: BorderRadius.circular(1),
            ),
          ),
        ],
      ),
    );
  }
}

class _SingleBoardMastheadTitle extends StatelessWidget {
  const _SingleBoardMastheadTitle({
    required this.label,
    required this.showCaret,
    this.onTap,
    super.key,
  });

  final String label;
  final bool showCaret;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final content = Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(
            label,
            style: type.sectionHeading.copyWith(
              fontSize: 16,
              fontWeight: FontWeight.w600,
              color: tokens.inkPrimary,
            ),
          ),
          if (showCaret) ...<Widget>[
            const SizedBox(width: 4),
            Icon(
              FLucideIcons.chevronDown,
              size: 14,
              color: tokens.accentPrimary,
            ),
          ],
        ],
      ),
    );
    if (onTap == null) return content;
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: content,
    );
  }
}

class _MastheadIconButton extends StatelessWidget {
  const _MastheadIconButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.anchorKey,
    super.key,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final GlobalKey? anchorKey;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          key: anchorKey,
          onTap: onTap,
          borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
          child: SizedBox(
            width: 32,
            height: 32,
            child: Center(
              child: Icon(icon, size: 15, color: tokens.inkSecondary),
            ),
          ),
        ),
      ),
    );
  }
}

class _MastheadActionPill extends StatelessWidget {
  const _MastheadActionPill({
    required this.icon,
    required this.label,
    required this.active,
    required this.onTap,
    super.key,
    this.trailingIcon,
  });

  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback onTap;
  final IconData? trailingIcon;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final fg = active ? tokens.accentPrimary : tokens.inkSecondary;

    return TactilePress(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rPill),
        child: AnimatedContainer(
          duration: DejavuMotion.micro(context),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4.5),
          decoration: BoxDecoration(
            color: active ? tokens.accentPrimarySoft : tokens.bgSubtle,
            borderRadius: BorderRadius.circular(DejavuThemeTokens.rPill),
            border: Border.all(
              color: active
                  ? tokens.accentPrimary.withValues(alpha: 0.35)
                  : tokens.borderSubtle,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(icon, size: 11.5, color: fg),
              const SizedBox(width: 4),
              Text(
                label,
                style: type.uiLabel.copyWith(
                  fontSize: 11.5,
                  fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                  color: fg,
                ),
              ),
              if (trailingIcon != null) ...<Widget>[
                const SizedBox(width: 2),
                Icon(trailingIcon, size: 11.5, color: fg),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _MastheadIconToggle extends StatelessWidget {
  const _MastheadIconToggle({
    required this.icon,
    required this.active,
    required this.accentColor,
    required this.onTap,
    super.key,
  });

  final IconData icon;
  final bool active;
  final Color accentColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    return TactilePress(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
        child: AnimatedContainer(
          duration: DejavuMotion.micro(context),
          width: 30,
          height: 30,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: active
                ? accentColor.withValues(alpha: 0.14)
                : tokens.bgSubtle,
            borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
            border: Border.all(
              color: active
                  ? accentColor.withValues(alpha: 0.4)
                  : tokens.borderSubtle,
            ),
          ),
          child: Icon(
            icon,
            size: 14,
            color: active ? accentColor : tokens.inkSecondary,
          ),
        ),
      ),
    );
  }
}

class _FeedDateDivider extends StatelessWidget {
  const _FeedDateDivider({
    super.key,
    required this.bucket,
    required this.showTopBorder,
  });

  final FeedDateBucket bucket;
  final bool showTopBorder;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final tint = tokens.isDark
        ? Color.lerp(tokens.bgSubtle, tokens.bgActive, 0.85)!
        : tokens.bgSubtle.withValues(alpha: 0.58);
    final surface = Color.alphaBlend(tint, tokens.bgSurface);
    final tickColor = tokens.isDark ? tokens.inkSecondary : tokens.borderStrong;
    final labelInk = tokens.isDark ? tokens.inkPrimary : tokens.inkSecondary;
    final dateInk = adaptForumColor(
      tokens.isDark ? tokens.inkSecondary : tokens.inkMuted,
      surface,
      minContrast: 4.5,
    );
    final eyebrowBase = tokens.isDark ? tokens.inkSecondary : tokens.inkMuted;
    final eyebrowInk = adaptForumColor(
      Color.alphaBlend(eyebrowBase.withValues(alpha: 0.85), surface),
      surface,
      minContrast: 4.5,
    );
    final date = bucket.dateLabel;
    final topHairline = BorderSide(
      color: tokens.isDark ? tokens.borderStrong : tokens.borderSubtle,
    );
    final bottomHairline = BorderSide(
      color: tokens.isDark
          ? Color.lerp(tokens.borderSubtle, tokens.borderStrong, 0.7)!
          : tokens.borderSubtle,
    );
    return Semantics(
      header: true,
      label: date == null ? bucket.label : '${bucket.label}，$date',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 6, 13, 6),
        decoration: BoxDecoration(
          color: tint,
          border: Border(
            top: showTopBorder ? topHairline : BorderSide.none,
            bottom: bottomHairline,
          ),
        ),
        child: Row(
          children: [
            Expanded(
              child: Row(
                children: [
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: tickColor,
                      borderRadius: BorderRadius.circular(1),
                    ),
                    child: const SizedBox(width: 2, height: 11),
                  ),
                  const SizedBox(width: 7),
                  Flexible(
                    child: Wrap(
                      spacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          bucket.label,
                          style: type.uiLabel.copyWith(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: labelInk,
                            height: 1.25,
                          ),
                        ),
                        if (date != null)
                          Text(
                            date,
                            style: type.metaMono.copyWith(
                              fontSize: 10.5,
                              color: dateInk,
                              height: 1.25,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(
              bucket.eyebrow,
              softWrap: false,
              style: type.microCaps.copyWith(
                fontSize: 9.5,
                letterSpacing: 0.9,
                color: eyebrowInk,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CappedStaggerEntrance extends StatelessWidget {
  const _CappedStaggerEntrance({required this.index, required this.child});

  final int index;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    final delayMs = index * 24;
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: Duration(milliseconds: 160 + delayMs),
      curve: Curves.easeOutCubic,
      builder: (context, value, child) {
        return Opacity(
          opacity: value,
          child: Transform.translate(
            offset: Offset(0, (1 - value) * 6),
            child: child,
          ),
        );
      },
      child: child,
    );
  }
}

class _FeedSkeletonRow extends StatelessWidget {
  const _FeedSkeletonRow();

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: tokens.borderSubtle)),
      ),
      // Reserve the same space as the row's right state border and divider.
      child: Padding(
        padding: const EdgeInsets.only(right: 2.5, bottom: 1),
        child: FeedRowGrid(
          leading: const Column(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              EditorialPulseSkeleton(width: 34, height: 34, borderRadius: 8.5),
              EditorialPulseSkeleton(width: 30, height: 10),
            ],
          ),
          body: Column(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final width in [240.0, 128.0])
                SizedBox(
                  height: FeedRowGrid.titleLineHeight(context),
                  child: Align(
                    alignment: Alignment.topLeft,
                    child: EditorialPulseSkeleton(width: width, height: 13),
                  ),
                ),
              const SizedBox(height: 6),
              SizedBox(
                height: FeedRowGrid.bylineHeight(context),
                child: const Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Flexible(
                      child: EditorialPulseSkeleton(width: 44, height: 10),
                    ),
                    SizedBox(width: 8),
                    Flexible(
                      child: EditorialPulseSkeleton(width: 56, height: 10),
                    ),
                  ],
                ),
              ),
            ],
          ),
          trailing: const Column(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              EditorialPulseSkeleton(width: 34, height: 20, borderRadius: 5),
              EditorialPulseSkeleton(width: 32, height: 10),
            ],
          ),
        ),
      ),
    );
  }
}
