import 'dart:async';

import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/providers.dart';
import 'feed_row.dart';

/// Exposed controller hooks so desktop keyboard shortcuts (`j/k/Enter/r/u`)
/// can drive the active feed cleanly.
class FeedKeyboardHandle {
  VoidCallback? moveNext;
  VoidCallback? movePrevious;
  VoidCallback? openHighlighted;
  VoidCallback? refresh;
  VoidCallback? toggleUnread;
  VoidCallback? showBoard;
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
/// smooth in-place pinned archival drawer, segmented sort (`最新/热门/精华`),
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
  late final FeedKeyboardHandle _keyboard;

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
  bool _isOffline = false;
  int _highlightedIndex = -1;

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
  late final Prefetcher _prefetcher;
  String _activeScopeKey = 'feed:2';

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
    _keyboard = ref.read(feedKeyboardHandleProvider);
    _scrollController.addListener(_onScroll);
    unawaited(_reload(force: false, isStartup: true));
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
  }

  void _showBoard() {
    final route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) {
      route.navigator?.popUntil((entry) => entry == route);
    }
    _subforums = const [];
    unawaited(_reload(force: false, isStartup: false));
  }

  @override
  void deactivate() {
    if (_keyboard.showBoard == _showBoard) _keyboard.showBoard = null;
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
    unawaited(_firstPageSub?.cancel());
    unawaited(_readSub?.cancel());
    unawaited(_summarySub?.cancel());
    _prefetcher.cancelScope(_activeScopeKey);
    _downloadFraction.dispose();
    _chromeHidden.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  List<ThreadSummary> get _mergedNormalThreads {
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

  List<ThreadSummary> _visibleThreads(bool unreadOnly) {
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
    if (!_scrollController.hasClients) return;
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

    // 80% scroll threshold triggers next-page prefetch.
    if (pos.maxScrollExtent > 0 &&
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

  bool get _hasNextPage => widget.memberTopics != null
      ? _nextSearchPath != null
      : _lastPage < _totalPages;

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

    setState(() {
      if (!force) {
        _pages.clear();
        _requestedPages.clear();
        _stickyThreads = const <ThreadSummary>[];
        _pinnedExpanded = false;
        _initialLoading = true;
      }
      _pendingMemberPage = null;
      _pendingFreshPage = null;
      _pendingNewCount = 0;
      _networkBusy = true;
      _downloadFraction.value = null;
      _errorMessage = null;
      _isOffline = false;
    });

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
    final stream = repo.watchThreadList(
      boardId,
      page: 1,
      mode: mode,
      force: force,
      scope: _scopeKey,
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
            return;
          }
          // Zero order/content changes — silently sync metadata without moving viewport.
          setState(() {
            _totalPages = page.totalPages;
            if (page.subforums.isNotEmpty) {
              _subforums = page.subforums;
            }
            if (mode == ThreadListMode.latest) {
              _stickyThreads = page.threads.where((t) => t.isSticky).toList();
            }
            _errorMessage = null;
            _isOffline = false;
          });
          return;
        }

        _applyPageOne(page, mode);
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

  void _applyPageOne(ThreadListPage page, ThreadListMode mode) {
    if (page.subforums.isNotEmpty) _subforums = page.subforums;
    if (mode == ThreadListMode.latest) {
      _stickyThreads = page.threads.where((t) => t.isSticky).toList();
    }
    _replaceFirstPage(page.threads, page.totalPages);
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
      _applyPageOne(fresh, ref.read(activeFeedModeProvider));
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
  }

  Future<void> _loadNextPage() async {
    if (_networkBusy || !_hasNextPage) return;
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
          mode: ref.read(activeFeedModeProvider),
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
    required bool toLastPage,
    bool openAiOnEnter = false,
  }) {
    widget.onOpenThread(
      ThreadSelection(
        threadId: thread.id,
        locator: toLastPage
            ? const LastPage()
            : threadTitleLocator(ref, _readStates[thread.id]?.lastReadPostId),
        initialTitle: thread.title,
        boardId: thread.boardId,
        authorName: thread.authorName,
        replyCount: thread.replyCount,
        openAiOnEnter: openAiOnEnter,
      ),
    );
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
      _openThread(items[nextIndex], toLastPage: false);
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
      _openThread(items[_highlightedIndex], toLastPage: false);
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
    unawaited(HapticFeedback.selectionClick());
    ref.read(activeParentBoardProvider.notifier).set(boardId);
    ref.read(activeSubforumIdProvider.notifier).set(null);
    ref.read(activeSubforumNameProvider.notifier).set(null);
    _subforums = const <Board>[];
    unawaited(_reload(force: false, isStartup: false));
  }

  void _switchMode(ThreadListMode mode) {
    if (ref.read(activeFeedModeProvider) == mode) return;
    unawaited(HapticFeedback.selectionClick());
    ref.read(activeFeedModeProvider.notifier).set(mode);
    unawaited(_reload(force: false, isStartup: false));
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final parentBoard = ref.watch(activeParentBoardProvider);
    final subforumName = ref.watch(activeSubforumNameProvider);
    final feedMode = ref.watch(activeFeedModeProvider);
    final unreadOnly = widget.memberTopics == null
        ? ref.watch(unreadOnlyProvider)
        : _memberUnreadOnly;
    final selectedId = ref.watch(selectedThreadProvider)?.threadId;
    final avatarCache = ref.watch(avatarCacheProvider);
    final adapter = ref.watch(forumAdapterProvider);

    final visible = _visibleThreads(unreadOnly);
    final dateBuckets =
        widget.memberTopics == null && feedMode == ThreadListMode.latest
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
                    bottom: BorderSide(color: tokens.borderHairline),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    // Tier 1: Board Tabs + Inline Subforum Caret + Compact Unread / Pinned Triggers
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                _BoardTab(
                                  label:
                                      parentBoard == '2' && subforumName != null
                                      ? subforumName
                                      : 'Discovery',
                                  active: parentBoard == '2',
                                  showCaret:
                                      parentBoard == '2' &&
                                      _subforums.isNotEmpty,
                                  onTap: () {
                                    if (parentBoard == '2' &&
                                        _subforums.isNotEmpty) {
                                      unawaited(_openSubforumSheet(context));
                                    } else {
                                      _switchParentBoard('2');
                                    }
                                  },
                                ),
                                const SizedBox(width: 16),
                                _BoardTab(
                                  label:
                                      parentBoard == '6' && subforumName != null
                                      ? subforumName
                                      : 'Buy & Sell',
                                  active: parentBoard == '6',
                                  showCaret:
                                      parentBoard == '6' &&
                                      _subforums.isNotEmpty,
                                  onTap: () {
                                    if (parentBoard == '6' &&
                                        _subforums.isNotEmpty) {
                                      unawaited(_openSubforumSheet(context));
                                    } else {
                                      _switchParentBoard('6');
                                    }
                                  },
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        if (_stickyThreads.isNotEmpty) ...<Widget>[
                          _MastheadActionPill(
                            key: const Key('feed_pinned_toggle'),
                            icon: FLucideIcons.pin,
                            label: '置顶 ${_stickyThreads.length}',
                            active: _pinnedExpanded,
                            trailingIcon: _pinnedExpanded
                                ? FLucideIcons.chevronUp
                                : FLucideIcons.chevronDown,
                            onTap: () {
                              unawaited(HapticFeedback.selectionClick());
                              setState(
                                () => _pinnedExpanded = !_pinnedExpanded,
                              );
                            },
                          ),
                          const SizedBox(width: 6),
                        ],
                        _unreadToggle(unreadOnly, tokens),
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
                        child: EditorialSegmentedControl<ThreadListMode>(
                          compact: true,
                          selected: feedMode,
                          segments: const <EditorialSegment<ThreadListMode>>[
                            EditorialSegment<ThreadListMode>(
                              value: ThreadListMode.latest,
                              label: '最新',
                            ),
                            EditorialSegment<ThreadListMode>(
                              value: ThreadListMode.hot,
                              label: '热门',
                            ),
                            EditorialSegment<ThreadListMode>(
                              value: ThreadListMode.digest,
                              label: '精华',
                            ),
                          ],
                          onChanged: _switchMode,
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
                    onOpenSticky: (sticky) =>
                        _openThread(sticky, toLastPage: false),
                  )
                : const SizedBox.shrink(),
          ),

          // Offline / non-blocking error strip when cached data exists
          if (_errorMessage != null && _pages.isNotEmpty)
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
                if (_initialLoading && _pages.isEmpty)
                  ListView.builder(
                    itemCount: 8,
                    itemBuilder: (_, _) => const _FeedSkeletonRow(),
                  )
                else if (_errorMessage != null && _pages.isEmpty)
                  EditorialEmptyState(
                    icon: FLucideIcons.wifiOff,
                    title: _isOffline ? '离线，网络连接失败' : '加载失败',
                    subtitle: _errorMessage,
                    actionLabel: '重新加载',
                    onAction: () => _reload(force: true, isStartup: false),
                  )
                else if (visible.isEmpty)
                  EditorialEmptyState(
                    icon: FLucideIcons.bookOpen,
                    title: unreadOnly ? '当前已加载页均已读毕' : '暂无帖子',
                    subtitle: unreadOnly ? '享受片刻安静，或继续加载下一页探索' : null,
                    actionLabel: hasMorePages ? '加载下一页' : '刷新',
                    onAction: hasMorePages
                        ? _loadNextPage
                        : () => _reload(force: true, isStartup: false),
                  )
                else
                  RefreshIndicator(
                    color: tokens.accentEditorial,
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
                          final rowKey = _rowKeys.putIfAbsent(
                            thread.id,
                            GlobalKey.new,
                          );
                          final row = KeyedSubtree(
                            key: rowKey,
                            child: EditorialFeedRow(
                              key: ValueKey<String>('feed_${thread.id}'),
                              thread: thread,
                              readState: _visualStateFor(thread),
                              selected:
                                  widget.isWide && selectedId == thread.id,
                              highlighted:
                                  widget.isWide && index == _highlightedIndex,
                              hasAiSummary: _summarizedIds.contains(thread.id),
                              showBottomBorder: !dateBuckets.containsKey(
                                index + 1,
                              ),
                              avatarCache: avatarCache,
                              avatarUri: adapter.avatarUri(thread.authorId),
                              enableSwipeActions: !widget.isWide,
                              onOpenThread: () {
                                _highlightedIndex = index;
                                _openThread(thread, toLastPage: false);
                              },
                              onOpenLastPage: () {
                                _highlightedIndex = index;
                                _openThread(thread, toLastPage: true);
                              },
                              onMarkRead: () => _markThreadRead(thread),
                              onQuickAiSummary: () {
                                _highlightedIndex = index;
                                _openThread(
                                  thread,
                                  toLastPage: false,
                                  openAiOnEnter: true,
                                );
                              },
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
                          if (index < 6 && _pages.length == 1) {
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
                        accentColor: tokens.accentEditorial,
                        onTap: _applyPendingFreshPage,
                        onDismiss: _dismissPendingFreshPage,
                      ),
                    ),
                  ),
              ],
            ),
          ),

          // Fixed 3px download progress strip (never shifts layout)
          SizedBox(
            height: 3,
            child: _networkBusy
                ? ValueListenableBuilder(
                    valueListenable: _downloadFraction,
                    builder: (_, fraction, _) => LinearProgressIndicator(
                      value: fraction,
                      minHeight: 3,
                      color: tokens.accentEditorial,
                      backgroundColor: Colors.transparent,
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
      accentColor: tokens.accentEditorial,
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
    final parentName = ref.read(activeParentBoardProvider) == '6'
        ? 'Buy & Sell'
        : 'Discovery';
    await showEditorialAdaptiveSheet<void>(
      context: Navigator.of(context, rootNavigator: true).context,
      desktopMaxWidth: 380,
      builder: (ctx, isDialog) => EditorialSheetContainer(
        isDialog: isDialog,
        title: '$parentName 子版块',
        subtitle: '选择子版块或返回主版块',
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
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
                      color: tokens.accentEditorial,
                    )
                  : null,
              onTap: () {
                Navigator.pop(ctx);
                ref.read(activeSubforumIdProvider.notifier).set(null);
                ref.read(activeSubforumNameProvider.notifier).set(null);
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
                        color: tokens.accentEditorial,
                      )
                    : null,
                onTap: () {
                  Navigator.pop(ctx);
                  ref.read(activeSubforumIdProvider.notifier).set(sub.id);
                  ref.read(activeSubforumNameProvider.notifier).set(sub.name);
                  unawaited(_reload(force: false, isStartup: false));
                },
              ),
          ],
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
        color: tokens.accentEditorial.withValues(
          alpha: tokens.isDark ? 0.14 : 0.075,
        ),
        border: Border(
          bottom: BorderSide(
            color: tokens.accentEditorial.withValues(alpha: 0.28),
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
                  color: tokens.accentEditorial,
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    label,
                    style: type.uiLabel.copyWith(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: tokens.accentEditorial,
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
                    child: Icon(
                      Icons.close,
                      size: 14,
                      color: tokens.inkTertiary,
                    ),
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
        border: Border(bottom: BorderSide(color: tokens.borderHairline)),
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
                      color: tokens.accentEditorial,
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
                        color: tokens.inkTertiary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (i < stickyThreads.length - 1)
              Divider(height: 1, color: tokens.borderHairline),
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
                  color: active ? tokens.inkPrimary : tokens.inkTertiary,
                ),
              ),
              if (showCaret) ...<Widget>[
                const SizedBox(width: 3),
                Icon(
                  FLucideIcons.chevronDown,
                  size: 14,
                  color: active ? tokens.accentEditorial : tokens.inkTertiary,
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
              color: tokens.accentEditorial,
              borderRadius: BorderRadius.circular(1),
            ),
          ),
        ],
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
    final fg = active ? tokens.accentEditorial : tokens.inkSecondary;

    return TactilePress(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rPill),
        child: AnimatedContainer(
          duration: DejavuMotion.micro(context),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4.5),
          decoration: BoxDecoration(
            color: active ? tokens.accentEditorialSoft : tokens.bgSubtle,
            borderRadius: BorderRadius.circular(DejavuThemeTokens.rPill),
            border: Border.all(
              color: active
                  ? tokens.accentEditorial.withValues(alpha: 0.35)
                  : tokens.borderHairline,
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
                  : tokens.borderHairline,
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
      tokens.isDark ? tokens.inkSecondary : tokens.inkTertiary,
      surface,
      minContrast: 4.5,
    );
    final eyebrowBase = tokens.isDark
        ? tokens.inkSecondary
        : tokens.inkTertiary;
    final eyebrowInk = adaptForumColor(
      Color.alphaBlend(eyebrowBase.withValues(alpha: 0.85), surface),
      surface,
      minContrast: 4.5,
    );
    final date = bucket.dateLabel;
    final topHairline = BorderSide(
      color: tokens.isDark ? tokens.borderStrong : tokens.borderHairline,
    );
    final bottomHairline = BorderSide(
      color: tokens.isDark
          ? Color.lerp(tokens.borderHairline, tokens.borderStrong, 0.7)!
          : tokens.borderHairline,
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
        border: Border(bottom: BorderSide(color: tokens.borderHairline)),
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
