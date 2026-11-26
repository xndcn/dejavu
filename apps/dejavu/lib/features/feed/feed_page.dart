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

final class _BacktrackSnapshot {
  const _BacktrackSnapshot({
    required this.pages,
    required this.totalPages,
    required this.subforums,
    required this.stickyThreads,
    required this.scrollOffset,
  });

  final Map<int, List<ThreadSummary>> pages;
  final int totalPages;
  final List<Board> subforums;
  final List<ThreadSummary> stickyThreads;
  final double scrollOffset;
}

/// Editorial Feed pane supporting Discovery & Buy & Sell, subforums, sticky sheet,
/// latest/hot/digest sorting, unread filter, 80% prefetch, real progress hairline,
/// reactive read-state sync, and startup anti-jump backtrack pill.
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
  double? _downloadFraction;
  String? _errorMessage;
  bool _isOffline = false;
  int _highlightedIndex = -1;

  bool _allowStartupBacktrack = true;
  int _firstLoadEmissions = 0;
  _BacktrackSnapshot? _backtrackSnapshot;
  Timer? _backtrackTimer;
  double _lastScrollPixels = 0;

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
    _backtrackTimer?.cancel();
    unawaited(_firstPageSub?.cancel());
    unawaited(_readSub?.cancel());
    unawaited(_summarySub?.cancel());
    _prefetcher.cancelScope(_activeScopeKey);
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

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final pos = _scrollController.position;

    // Contextual auto-hiding mobile chrome on scroll delta.
    if (!widget.isWide && widget.onScrollChromeVisibilityChanged != null) {
      final delta = pos.pixels - _lastScrollPixels;
      if (delta > 48 && pos.pixels > 60) {
        widget.onScrollChromeVisibilityChanged!(true);
        _lastScrollPixels = pos.pixels;
      } else if (delta < -16 || pos.pixels <= 12) {
        widget.onScrollChromeVisibilityChanged!(false);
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
    _backtrackTimer?.cancel();
    if (!isStartup) {
      _allowStartupBacktrack = false;
      _backtrackSnapshot = null;
    }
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
        _initialLoading = true;
      }
      _networkBusy = true;
      _downloadFraction = null;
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
          setState(() => _downloadFraction = (received / total).clamp(0, 1));
        }
      },
    );

    _firstPageSub = stream.listen(
      (page) {
        if (!mounted || gen != _generation) return;
        _firstLoadEmissions++;
        final shouldOfferBacktrack =
            _allowStartupBacktrack &&
            _firstLoadEmissions == 2 &&
            _pages.isNotEmpty;

        if (shouldOfferBacktrack) {
          _backtrackSnapshot = _BacktrackSnapshot(
            pages: Map<int, List<ThreadSummary>>.from(_pages),
            totalPages: _totalPages,
            subforums: List<Board>.of(_subforums),
            stickyThreads: List<ThreadSummary>.of(_stickyThreads),
            scrollOffset: _scrollController.hasClients
                ? _scrollController.offset
                : 0,
          );
          _backtrackTimer?.cancel();
          _backtrackTimer = Timer(const Duration(seconds: 10), () {
            if (mounted) setState(() => _backtrackSnapshot = null);
          });
        }

        setState(() {
          _initialLoading = false;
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
      },
      onError: (Object error) {
        if (!mounted || gen != _generation) return;
        setState(() {
          _initialLoading = false;
          _networkBusy = false;
          _downloadFraction = null;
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
          _downloadFraction = null;
        });
      },
    );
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
      _downloadFraction = null;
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
            setState(() => _downloadFraction = (received / total).clamp(0, 1));
          }
        },
      );
      if (!mounted || gen != _generation) return;
      setState(() {
        _pages[nextPage] = page.threads;
        if (page.totalPages > _totalPages) _totalPages = page.totalPages;
        _loadingMore = false;
        _networkBusy = false;
        _downloadFraction = null;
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
        _downloadFraction = null;
        _isOffline = error is NetworkException;
        _errorMessage = error is ForumException ? error.message : '加载下一页失败';
      });
    }
  }

  void _applyBacktrack() {
    final snap = _backtrackSnapshot;
    if (snap == null) return;
    _generation++;
    _backtrackTimer?.cancel();
    unawaited(_firstPageSub?.cancel());
    ref.read(prefetcherProvider).cancelScope(_scopeKey);

    setState(() {
      _pages
        ..clear()
        ..addAll(snap.pages);
      _requestedPages
        ..clear()
        ..addAll(snap.pages.keys);
      _totalPages = snap.totalPages;
      _subforums = snap.subforums;
      _stickyThreads = snap.stickyThreads;
      _backtrackSnapshot = null;
      _loadingMore = false;
      _networkBusy = false;
    });
    _rewatchMetadataStreams();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        final target = snap.scrollOffset.clamp(
          0.0,
          _scrollController.position.maxScrollExtent,
        );
        _scrollController.jumpTo(target);
      }
    });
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

  void _openThread(ThreadSummary thread, {required bool toLastPage}) {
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
      ),
    );
  }

  void _moveKeyboardSelection(int delta) {
    final items = _visibleThreads(ref.read(unreadOnlyProvider));
    if (items.isEmpty) return;
    setState(() {
      _highlightedIndex = (_highlightedIndex + delta).clamp(
        0,
        items.length - 1,
      );
    });
    if (widget.isWide) {
      _openThread(items[_highlightedIndex], toLastPage: false);
    }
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
          // Editorial Masthead Header
          SafeArea(
            bottom: false,
            child: Container(
              padding: const EdgeInsets.fromLTRB(16, 12, 12, 10),
              decoration: BoxDecoration(
                color: tokens.bgSurface,
                border: Border(
                  bottom: BorderSide(color: tokens.borderHairline),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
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
                                label: 'Discovery',
                                active: parentBoard == '2',
                                onTap: () => _switchParentBoard('2'),
                              ),
                              const SizedBox(width: 14),
                              _BoardTab(
                                label: 'Buy & Sell',
                                active: parentBoard == '6',
                                onTap: () => _switchParentBoard('6'),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      IconButton(
                        tooltip: '刷新 (R)',
                        onPressed: () => _reload(force: true, isStartup: false),
                        visualDensity: VisualDensity.compact,
                        icon: Icon(
                          FLucideIcons.refreshCw,
                          size: 15,
                          color: tokens.inkSecondary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  // Sort + Subforums + Pinned + Unread Filter Strip
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.only(right: 12),
                    child: Row(
                      children: <Widget>[
                        _FilterChip(
                          label: '最新',
                          active: feedMode == ThreadListMode.latest,
                          onTap: () => _switchMode(ThreadListMode.latest),
                        ),
                        const SizedBox(width: 6),
                        _FilterChip(
                          label: '热门',
                          active: feedMode == ThreadListMode.hot,
                          onTap: () => _switchMode(ThreadListMode.hot),
                        ),
                        const SizedBox(width: 6),
                        _FilterChip(
                          label: '精华',
                          active: feedMode == ThreadListMode.digest,
                          onTap: () => _switchMode(ThreadListMode.digest),
                        ),
                        const SizedBox(width: 10),
                        Container(
                          width: 1,
                          height: 14,
                          color: tokens.borderHairline,
                        ),
                        const SizedBox(width: 10),
                        _FilterChip(
                          label: '只看未读',
                          active: unreadOnly,
                          accentColor: tokens.accentEditorial,
                          onTap: () {
                            unawaited(HapticFeedback.selectionClick());
                            ref.read(unreadOnlyProvider.notifier).toggle();
                          },
                        ),
                        if (_subforums.isNotEmpty) ...<Widget>[
                          const SizedBox(width: 6),
                          _HeaderPill(
                            icon: FLucideIcons.layers,
                            label: subforumName ?? '子版块',
                            active: subforumName != null,
                            onTap: () => _openSubforumSheet(context),
                          ),
                        ],
                        if (_stickyThreads.isNotEmpty) ...<Widget>[
                          const SizedBox(width: 6),
                          _HeaderPill(
                            icon: FLucideIcons.pin,
                            label: '置顶 ${_stickyThreads.length}',
                            active: false,
                            onTap: () => _openStickySheet(context),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          // Offline / non-blocking error strip when cached data exists
          if (_errorMessage != null && _pages.isNotEmpty)
            EditorialStatusBanner(
              message: _isOffline ? '离线模式 · 正在展示本地缓存' : _errorMessage!,
              actionLabel: '重试',
              onAction: () => _reload(force: true, isStartup: false),
            ),
          // Main Feed List + Floating Backtrack Capsule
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
                          bottom: _backtrackSnapshot != null
                              ? 96
                              : (widget.isWide ? 24 : 88),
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
                          final row = EditorialFeedRow(
                            key: ValueKey<String>('feed_${thread.id}'),
                            thread: thread,
                            readState: _visualStateFor(thread),
                            selected: widget.isWide && selectedId == thread.id,
                            hasAiSummary: _summarizedIds.contains(thread.id),
                            avatarCache: avatarCache,
                            avatarUri: adapter.avatarUri(thread.authorId),
                            onOpenThread: () =>
                                _openThread(thread, toLastPage: false),
                            onOpenLastPage: () =>
                                _openThread(thread, toLastPage: true),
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
                if (_backtrackSnapshot != null)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: widget.isWide ? 16 : 76,
                    child: Center(
                      child: DejavuSurface(
                        elevated: true,
                        borderRadius: DejavuThemeTokens.rPill,
                        color: tokens.inkPrimary,
                        child: InkWell(
                          onTap: _applyBacktrack,
                          borderRadius: BorderRadius.circular(
                            DejavuThemeTokens.rPill,
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 8,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                Icon(
                                  FLucideIcons.rotateCcw,
                                  size: 13,
                                  color: tokens.bgCanvas,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  '回溯',
                                  style: type.uiLabel.copyWith(
                                    color: tokens.bgCanvas,
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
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
                ? LinearProgressIndicator(
                    value: _downloadFraction,
                    minHeight: 3,
                    color: tokens.accentEditorial,
                    backgroundColor: Colors.transparent,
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
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: tokens.bgSurface,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.symmetric(vertical: 12),
          children: <Widget>[
            ListTile(
              title: const Text('全部（父版块）'),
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

  Future<void> _openStickySheet(BuildContext context) async {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: tokens.bgSurface,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.all(16),
          children: <Widget>[
            Text('置顶公告', style: type.sectionHeading),
            const SizedBox(height: 10),
            for (final sticky in _stickyThreads)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  FLucideIcons.pin,
                  size: 15,
                  color: tokens.accentEditorial,
                ),
                title: Text(sticky.title, style: type.uiLabel),
                subtitle: Text(
                  '${sticky.authorName} · ${sticky.replyCount} 回复',
                  style: type.metaMono,
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  _openThread(sticky, toLastPage: false);
                },
              ),
          ],
        ),
      ),
    );
  }
}

class _BoardTab extends StatelessWidget {
  const _BoardTab({
    required this.label,
    required this.active,
    required this.onTap,
  });

  final String label;
  final bool active;
  final VoidCallback onTap;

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
          Text(
            label,
            style: type.sectionHeading.copyWith(
              fontSize: 16,
              color: active ? tokens.inkPrimary : tokens.inkTertiary,
            ),
          ),
          const SizedBox(height: 4),
          AnimatedContainer(
            duration: DejavuMotion.micro(context),
            height: 2,
            width: active ? 22 : 0,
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

class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.label,
    required this.active,
    required this.onTap,
    this.accentColor,
  });

  final String label;
  final bool active;
  final VoidCallback onTap;
  final Color? accentColor;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final fg = active
        ? (accentColor ?? tokens.inkPrimary)
        : tokens.inkSecondary;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(DejavuThemeTokens.rPill),
      child: AnimatedContainer(
        duration: DejavuMotion.micro(context),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4.5),
        decoration: BoxDecoration(
          color: active ? tokens.bgActive : Colors.transparent,
          borderRadius: BorderRadius.circular(DejavuThemeTokens.rPill),
          border: Border.all(
            color: active ? tokens.borderStrong : tokens.borderHairline,
          ),
        ),
        child: Text(
          label,
          style: type.uiLabel.copyWith(
            fontSize: 12,
            fontWeight: active ? FontWeight.w600 : FontWeight.w400,
            color: fg,
          ),
        ),
      ),
    );
  }
}

class _HeaderPill extends StatelessWidget {
  const _HeaderPill({
    required this.icon,
    required this.label,
    required this.active,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(DejavuThemeTokens.rPill),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4.5),
        decoration: BoxDecoration(
          color: active ? tokens.accentEditorialSoft : tokens.bgSubtle,
          borderRadius: BorderRadius.circular(DejavuThemeTokens.rPill),
          border: Border.all(color: tokens.borderHairline),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(
              icon,
              size: 12,
              color: active ? tokens.accentEditorial : tokens.inkSecondary,
            ),
            const SizedBox(width: 4),
            Text(
              label,
              style: type.uiLabel.copyWith(
                fontSize: 11.5,
                color: active ? tokens.accentEditorial : tokens.inkSecondary,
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
