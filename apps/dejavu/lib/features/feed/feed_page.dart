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
}

final feedKeyboardHandleProvider = Provider<FeedKeyboardHandle>(
  (ref) => FeedKeyboardHandle(),
);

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
  });

  final bool isWide;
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
  final Set<String> _locallyCaughtUp = <String>{};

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

  StreamSubscription<ThreadListPage>? _firstPageSub;
  StreamSubscription<Map<String, ReadProgress>>? _readSub;
  StreamSubscription<Set<String>>? _summarySub;
  late final Prefetcher _prefetcher;
  String _activeScopeKey = 'feed:2';

  String get _effectiveBoardId =>
      ref.read(activeSubforumIdProvider) ?? ref.read(activeParentBoardProvider);

  String get _scopeKey {
    final key = 'feed:$_effectiveBoardId';
    _activeScopeKey = key;
    return key;
  }

  @override
  void initState() {
    super.initState();
    _prefetcher = ref.read(prefetcherProvider);
    _scrollController.addListener(_onScroll);
    final handle = ref.read(feedKeyboardHandleProvider);
    handle.moveNext = () => _moveKeyboardSelection(1);
    handle.movePrevious = () => _moveKeyboardSelection(-1);
    handle.openHighlighted = _openKeyboardHighlighted;
    handle.refresh = () => _reload(force: true, isStartup: false);
    unawaited(_reload(force: false, isStartup: true));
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
    if (_locallyCaughtUp.contains(thread.id)) {
      return ThreadReadVisualState.caughtUp;
    }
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
      if (_pendingFreshPage != null && _pendingNewCount > 0) setState(() {});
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
        !_loadingMore) {
      unawaited(_loadNextPage());
    }
  }

  Future<void> _reload({required bool force, required bool isStartup}) async {
    final gen = ++_generation;
    final op = ++_progressOp;
    _firstLoadEmissions = 0;

    unawaited(_firstPageSub?.cancel());
    ref.read(prefetcherProvider).cancelScope(_scopeKey);

    final boardId = _effectiveBoardId;
    final mode = ref.read(activeFeedModeProvider);

    setState(() {
      if (!force) {
        _pages.clear();
        _requestedPages.clear();
        _stickyThreads = const <ThreadSummary>[];
        _locallyCaughtUp.clear();
        _pinnedExpanded = false;
        _initialLoading = true;
      }
      _pendingFreshPage = null;
      _pendingNewCount = 0;
      _networkBusy = true;
      _downloadFraction.value = null;
      _errorMessage = null;
      _isOffline = false;
    });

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
    setState(() {
      _initialLoading = false;
      _pendingFreshPage = null;
      _pendingNewCount = 0;
      _pages
        ..clear()
        ..[1] = page.threads;
      _requestedPages
        ..clear()
        ..add(1);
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
    _rewatchMetadataStreams();
  }

  void _applyPendingFreshPage() {
    final fresh = _pendingFreshPage;
    if (fresh == null) return;
    unawaited(HapticFeedback.lightImpact());
    _applyPageOne(fresh, ref.read(activeFeedModeProvider));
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
      _pendingFreshPage = null;
      _pendingNewCount = 0;
    });
  }

  Future<void> _loadNextPage() async {
    final maxLoaded = _pages.keys.isEmpty
        ? 0
        : _pages.keys.reduce((a, b) => a > b ? a : b);
    final nextPage = maxLoaded + 1;
    if (nextPage > _totalPages || _requestedPages.contains(nextPage)) return;

    final gen = _generation;
    final op = ++_progressOp;
    _requestedPages.add(nextPage);
    setState(() {
      _loadingMore = true;
      _networkBusy = true;
      _downloadFraction.value = null;
    });

    try {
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
      if (!mounted || gen != _generation) return;
      setState(() {
        _pages[nextPage] = page.threads;
        if (page.totalPages > _totalPages) _totalPages = page.totalPages;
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
    setState(() => _locallyCaughtUp.add(thread.id));
    final repo = ref.read(forumRepositoryProvider);
    unawaited(
      repo.saveReadProgress(
        threadId: thread.id,
        lastReadReplyCount: thread.replyCount,
      ),
    );
  }

  void _openThread(
    ThreadSummary thread, {
    required bool toLastPage,
    bool openAiOnEnter = false,
  }) {
    setState(() => _locallyCaughtUp.add(thread.id));
    final progress = _readStates[thread.id];
    final locator = toLastPage
        ? const LastPage()
        : (progress?.lastReadPostId != null
              ? ContainingPost(progress!.lastReadPostId!)
              : const PageNumber(1));
    widget.onOpenThread(
      ThreadSelection(
        threadId: thread.id,
        locator: locator,
        initialTitle: thread.title,
        boardId: thread.boardId,
        authorName: thread.authorName,
        replyCount: thread.replyCount,
        openAiOnEnter: openAiOnEnter,
      ),
    );
  }

  void _moveKeyboardSelection(int delta) {
    final items = _visibleThreads(ref.read(unreadOnlyProvider));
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
    final items = _visibleThreads(ref.read(unreadOnlyProvider));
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
    final unreadOnly = ref.watch(unreadOnlyProvider);
    final selectedId = ref.watch(selectedThreadProvider)?.threadId;
    final avatarCache = ref.watch(avatarCacheProvider);
    final adapter = ref.watch(forumAdapterProvider);

    final visible = _visibleThreads(unreadOnly);
    final hasMorePages =
        (_pages.keys.isEmpty
            ? 0
            : _pages.keys.reduce((a, b) => a > b ? a : b)) <
        _totalPages;

    return ColoredBox(
      color: tokens.bgSurface,
      child: Column(
        children: <Widget>[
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
                                    parentBoard == '2' && _subforums.isNotEmpty,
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
                                    parentBoard == '6' && _subforums.isNotEmpty,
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
                            setState(() => _pinnedExpanded = !_pinnedExpanded);
                          },
                        ),
                        const SizedBox(width: 6),
                      ],
                      Tooltip(
                        message: unreadOnly ? '显示全部帖子 (U)' : '只看未读 (U)',
                        child: _MastheadIconToggle(
                          key: const Key('feed_unread_toggle'),
                          icon: unreadOnly
                              ? FLucideIcons.circleDot
                              : FLucideIcons.filter,
                          active: unreadOnly,
                          accentColor: tokens.accentEditorial,
                          onTap: () {
                            unawaited(HapticFeedback.selectionClick());
                            ref.read(unreadOnlyProvider.notifier).toggle();
                          },
                        ),
                      ),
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
              message: _isOffline ? '离线模式 · 正在展示本地缓存' : _errorMessage!,
              actionLabel: '重试',
              onAction: () => _reload(force: true, isStartup: false),
            ),

          // Non-overlapping inline SWR update bar when user is at top of feed
          AnimatedSize(
            duration: DejavuMotion.standard(context),
            curve: DejavuMotion.standardCurve,
            alignment: Alignment.topCenter,
            child:
                (_pendingFreshPage != null &&
                    _pendingNewCount > 0 &&
                    !_scrolledPastTop)
                ? _InlineNewPostsStrip(
                    key: const Key('feed_new_posts_pill'),
                    count: _pendingNewCount,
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
                                      .prefetchThreadIntent(
                                        thread.id,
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
                          if (index < 6 && _pages.length == 1) {
                            return _CappedStaggerEntrance(
                              index: index,
                              child: row,
                            );
                          }
                          return row;
                        },
                      ),
                    ),
                  ),

                // Non-Disruptive Floating "有 N 条新动态 · 点击更新" Pill when scrolled down
                if (_pendingFreshPage != null &&
                    _pendingNewCount > 0 &&
                    _scrolledPastTop)
                  Positioned(
                    top: 12,
                    left: 0,
                    right: 0,
                    child: Center(
                      child: EditorialFloatingPill(
                        key: const Key('feed_new_posts_pill'),
                        icon: FLucideIcons.arrowUp,
                        label: '有 $_pendingNewCount 条新动态 · 点击更新',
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
      context: context,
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
    required this.count,
    required this.onTap,
    required this.onDismiss,
    super.key,
  });

  final int count;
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
                    '有 $count 条新动态 · 点击更新',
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
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: tokens.borderHairline)),
      ),
      child: const Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          EditorialPulseSkeleton(width: 40, height: 40, borderRadius: 10),
          SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                EditorialPulseSkeleton(width: 240, height: 14),
                SizedBox(height: 8),
                EditorialPulseSkeleton(width: 160, height: 11),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
