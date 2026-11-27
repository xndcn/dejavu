import 'dart:async';

import 'package:ai_core/ai_core.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:super_sliver_list/super_sliver_list.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/avatar_cache.dart';
import '../../core/providers.dart';
import '../ai_studio/thread_summary_panel.dart';
import '../gallery/image_gallery_page.dart';
import 'content_view.dart';
import 'reader_sheets.dart';

final class _JumpBackOrigin {
  const _JumpBackOrigin({
    required this.postId,
    required this.floor,
    required this.fromAiSummary,
  });

  final String postId;
  final int? floor;
  final bool fromAiSummary;
}

/// Imperative handle exposed by the active [ThreadReaderPane] for keyboard
/// shortcuts (M4.3) and AI Summary `[n]` floor jumps (M4.1).
class ReaderKeyboardHandle {
  VoidCallback? scrollPageDown;
  VoidCallback? scrollPageUp;
  VoidCallback? nextFloor;
  VoidCallback? previousFloor;
  VoidCallback? jumpFirstFloor;
  VoidCallback? jumpLastPage;
  VoidCallback? refresh;
  Future<void> Function(String postId, {bool isAiCitation})? locatePost;
  Future<({String title, String boardId, List<Post> posts})> Function()?
  loadAllPosts;
  ({String threadId, String title, String boardId, List<Post> loadedPosts})
  Function()?
  currentSnapshot;
}

final readerKeyboardHandleProvider = Provider<ReaderKeyboardHandle>(
  (ref) => ReaderKeyboardHandle(),
);

/// Centered 680px editorial reading canvas with single-forward `SuperSliverList`,
/// bidirectional pagination, prepend-page anchor pixel compensation (`<= 0.5px`),
/// live `Aa` typography controls, quick page scrubber, and spotlight floor pulse.
class ThreadReaderPane extends ConsumerStatefulWidget {
  const ThreadReaderPane({
    required this.selection,
    super.key,
    this.isWide = false,
    this.onBack,
    this.onOpenAiSummary,
    this.onToggleAiSummary,
    this.onOpenAiQa,
    this.onAskFloor,
    this.imageWidgetBuilder,
    this.galleryImageBuilder,
  });

  final ThreadSelection selection;
  final bool isWide;
  final VoidCallback? onBack;
  final VoidCallback? onOpenAiSummary;
  final VoidCallback? onToggleAiSummary;
  final VoidCallback? onOpenAiQa;
  final ValueChanged<Post>? onAskFloor;
  final ContentImageWidgetBuilder? imageWidgetBuilder;
  final GalleryImageWidgetBuilder? galleryImageBuilder;

  @override
  ConsumerState<ThreadReaderPane> createState() => _ThreadReaderPaneState();
}

/// Reading order and page dividers for one version of the loaded pages.
class _ReaderPageIndex {
  _ReaderPageIndex(Map<int, List<Post>> pages, this.opAuthorId) {
    final numbers = pages.keys.toList()..sort();
    firstPage = numbers.firstOrNull ?? 1;
    lastPage = numbers.lastOrNull ?? 1;
    final seen = <String>{};
    for (final number in numbers) {
      final start = posts.length;
      for (final post in pages[number]!) {
        if (seen.add(post.id)) posts.add(post);
      }
      if (number != firstPage && start < posts.length) {
        pageStarts[posts[start].id] = number;
      }
    }
  }

  final String? opAuthorId;
  late final int firstPage;
  late final int lastPage;
  final posts = <Post>[];
  final pageStarts = <String, int>{};
  late final opPosts = posts.where((p) => p.authorId == opAuthorId).toList();
}

class _ThreadReaderPaneState extends ConsumerState<ThreadReaderPane> {
  final ScrollController _scrollController = ScrollController();
  final ListController _listController = ListController();

  final Map<int, List<Post>> _loadedPages = <int, List<Post>>{};
  final Set<int> _loadingPages = <int>{};
  final Map<String, GlobalKey> _postKeys = <String, GlobalKey>{};

  late final ActiveReadFlusher _readFlusher;
  late final ReaderKeyboardHandle _keyboardHandle;
  late final Prefetcher _prefetcher;

  String _title = '';
  String _boardId = '2';
  String? _typeLabel;
  int _totalPages = 1;
  bool _initialLoading = true;
  String? _errorMessage;
  bool _isOffline = false;
  int _generation = 0;

  final _readingPosition = ValueNotifier<({double progress, int? floor})>((
    progress: 0,
    floor: null,
  ));
  String? _lastVisiblePostId;
  int? _lastVisibleSortKey;

  bool _positionUpdateScheduled = false;
  Timer? _readFlushDebounce;

  // Scroll-linked header title + contextual mobile chrome hiding
  bool _showHeaderTitle = false;
  bool _chromeHidden = false;
  double _lastScrollPixels = 0;

  // Live "OP Only" (只看楼主) filter
  bool _opOnly = false;
  String? _opAuthorId;

  // Jump-back context pill after quote / PostRef / AI [n] citation jump
  _JumpBackOrigin? _jumpBackOrigin;
  Timer? _jumpBackTimer;

  // 650ms spotlight state after quote / AI `[n]` jump
  String? _spotlightPostId;
  bool _spotlightIsAi = false;
  Timer? _spotlightTimer;

  // Live inline AI brief card (progressive disclosure below OP hero)
  StoredSummary? _cachedSummary;
  bool _dismissedInlineNudge = false;
  StreamSubscription<StoredSummary?>? _summarySub;

  StreamSubscription<ThreadPage>? _anchorSub;

  String get _scopeKey => 'thread:${widget.selection.threadId}';

  _ReaderPageIndex? _cachedIndex;
  _ReaderPageIndex get _index =>
      _cachedIndex ??= _ReaderPageIndex(_loadedPages, _opAuthorId);
  List<Post> get _allPosts => _index.posts;
  List<Post> get _visiblePosts =>
      _opOnly && _opAuthorId != null ? _index.opPosts : _allPosts;
  int get _minLoadedPage => _index.firstPage;
  int get _maxLoadedPage => _index.lastPage;

  void _storePage(ThreadPage page) {
    _loadedPages[page.page] = page.posts;
    if (_opAuthorId == null && page.posts.isNotEmpty) {
      _opAuthorId =
          page.posts.where((post) => post.floor == 1).firstOrNull?.authorId ??
          (page.page == 1 ? page.posts.first.authorId : null);
    }
    _cachedIndex = null;
    _scheduleReadingPositionUpdate();
  }

  @override
  void initState() {
    super.initState();
    _title = widget.selection.initialTitle ?? '加载中…';
    _boardId = widget.selection.boardId ?? '2';
    _readFlusher = ref.read(activeReadFlusherProvider);
    _keyboardHandle = ref.read(readerKeyboardHandleProvider);
    _prefetcher = ref.read(prefetcherProvider);

    _readFlusher.register(_flushReadProgress);
    _bindKeyboardHandle();
    _scrollController.addListener(_onScroll);
    _listController.addListener(_scheduleReadingPositionUpdate);
    _watchThreadSummary();
    unawaited(_loadAnchor(widget.selection.locator, force: false));
    if (widget.selection.openAiOnEnter && widget.onOpenAiSummary != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onOpenAiSummary?.call();
      });
    }
  }

  void _watchThreadSummary() {
    unawaited(_summarySub?.cancel());
    final repo = ref.read(forumRepositoryProvider);
    final summaryStore = ref.read(summaryStoreProvider);
    _summarySub = summaryStore
        .watch(repo.siteId, widget.selection.threadId)
        .listen((summary) {
          if (mounted) setState(() => _cachedSummary = summary);
        });
  }

  @override
  void didUpdateWidget(covariant ThreadReaderPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selection.threadId != widget.selection.threadId ||
        oldWidget.selection.locator != widget.selection.locator) {
      _readFlushDebounce?.cancel();
      unawaited(_flushReadProgress(oldWidget.selection));
      _prefetcher.cancelScope('thread:${oldWidget.selection.threadId}');
      _title = widget.selection.initialTitle ?? '加载中…';
      _boardId = widget.selection.boardId ?? '2';
      _typeLabel = null;
      _postKeys.clear();
      _lastVisiblePostId = null;
      _lastVisibleSortKey = null;
      _readingPosition.value = (progress: 0, floor: null);
      _showHeaderTitle = false;
      _chromeHidden = false;
      _opOnly = false;
      _opAuthorId = null;
      _jumpBackTimer?.cancel();
      _jumpBackOrigin = null;
      _cachedSummary = null;
      _dismissedInlineNudge = false;
      _watchThreadSummary();
      unawaited(_loadAnchor(widget.selection.locator, force: false));
      if (widget.selection.openAiOnEnter && widget.onOpenAiSummary != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) widget.onOpenAiSummary?.call();
        });
      }
    } else if (widget.selection.openAiOnEnter &&
        !oldWidget.selection.openAiOnEnter &&
        widget.onOpenAiSummary != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onOpenAiSummary?.call();
      });
    }
  }

  @override
  void dispose() {
    _readFlushDebounce?.cancel();
    _spotlightTimer?.cancel();
    _jumpBackTimer?.cancel();
    unawaited(_summarySub?.cancel());
    unawaited(_flushReadProgress());
    _readFlusher.unregister(_flushReadProgress);
    _unbindKeyboardHandle();
    unawaited(_anchorSub?.cancel());
    _prefetcher.cancelScope(_scopeKey);
    _readingPosition.dispose();
    _scrollController.dispose();
    _listController.dispose();
    super.dispose();
  }

  void _bindKeyboardHandle() {
    _keyboardHandle.scrollPageDown = () => _scrollByViewportFraction(0.85);
    _keyboardHandle.scrollPageUp = () => _scrollByViewportFraction(-0.85);
    _keyboardHandle.nextFloor = () => _stepFloor(1);
    _keyboardHandle.previousFloor = () => _stepFloor(-1);
    _keyboardHandle.jumpFirstFloor = () =>
        unawaited(_loadAnchor(const PageNumber(1), force: false));
    _keyboardHandle.jumpLastPage = () =>
        unawaited(_loadAnchor(const LastPage(), force: true));
    _keyboardHandle.refresh = () =>
        unawaited(_loadAnchor(PageNumber(_minLoadedPage), force: true));
    _keyboardHandle.locatePost = locatePost;
    _keyboardHandle.loadAllPosts = loadAllPosts;
    _keyboardHandle.currentSnapshot = () => (
      threadId: widget.selection.threadId,
      title: _title,
      boardId: _boardId,
      loadedPosts: List.of(_allPosts),
    );
  }

  void _unbindKeyboardHandle() {
    _keyboardHandle.scrollPageDown = null;
    _keyboardHandle.scrollPageUp = null;
    _keyboardHandle.nextFloor = null;
    _keyboardHandle.previousFloor = null;
    _keyboardHandle.jumpFirstFloor = null;
    _keyboardHandle.jumpLastPage = null;
    _keyboardHandle.refresh = null;
    _keyboardHandle.locatePost = null;
    _keyboardHandle.loadAllPosts = null;
    _keyboardHandle.currentSnapshot = null;
  }

  Future<void> _flushReadProgress([ThreadSelection? selection]) async {
    final target = selection ?? widget.selection;
    final postId = _lastVisiblePostId;
    final posts = _allPosts;
    final effectivePost = postId ?? (posts.isNotEmpty ? posts.first.id : null);
    final effectiveSortKey =
        _lastVisibleSortKey ?? (posts.isNotEmpty ? posts.first.sortKey : null);
    if (effectivePost == null) return;
    try {
      await ref
          .read(forumRepositoryProvider)
          .saveReadProgress(
            threadId: target.threadId,
            lastReadPostId: effectivePost,
            lastReadSortKey: effectiveSortKey,
            lastReadReplyCount: target.replyCount,
          );
    } catch (_) {}
  }

  Future<void> _loadAnchor(
    PageLocator locator, {
    required bool force,
    String? highlightPostId,
    bool highlightIsAi = false,
  }) async {
    final gen = ++_generation;
    unawaited(_anchorSub?.cancel());
    _prefetcher.cancelScope(_scopeKey);

    setState(() {
      if (!force) {
        _loadedPages.clear();
        _cachedIndex = null;
        _loadingPages.clear();
        _initialLoading = true;
      }
      _errorMessage = null;
      _isOffline = false;
    });

    final repo = ref.read(forumRepositoryProvider);
    final stream = repo.watchThreadPage(
      widget.selection.threadId,
      locator,
      force: force,
      scope: _scopeKey,
    );

    var firstEmission = true;
    _anchorSub = stream.listen(
      (page) {
        if (!mounted || gen != _generation) return;
        setState(() {
          _initialLoading = false;
          if (page.title.isNotEmpty) _title = page.title;
          if (page.boardId != null && page.boardId!.isNotEmpty) {
            _boardId = page.boardId!;
          }
          if (page.typeLabel != null) _typeLabel = page.typeLabel;
          _totalPages = page.totalPages < 1 ? 1 : page.totalPages;
          _storePage(page);
          _errorMessage = null;
          _isOffline = false;
        });

        // Pre-warm adjacent pages silently.
        if (page.page < _totalPages) {
          unawaited(
            _prefetcher.prefetchThreadPage(
              widget.selection.threadId,
              PageNumber(page.page + 1),
              scope: _scopeKey,
            ),
          );
        }

        if (firstEmission) {
          firstEmission = false;
          final targetId =
              highlightPostId ??
              (locator is ContainingPost ? locator.postId : null);
          if (targetId != null) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted) return;
              _jumpToLoadedPost(targetId);
              if (highlightPostId != null) {
                _triggerSpotlight(targetId, isAi: highlightIsAi);
              }
            });
          } else if (page.posts.isNotEmpty) {
            _lastVisiblePostId = page.posts.first.id;
            _lastVisibleSortKey = page.posts.first.sortKey;
            _readingPosition.value = (
              progress: _readingPosition.value.progress,
              floor: page.posts.first.floor,
            );
            unawaited(_flushReadProgress());
          }
        }
      },
      onError: (Object error) {
        if (!mounted || gen != _generation) return;
        setState(() {
          _initialLoading = false;
          _isOffline = error is NetworkException;
          _errorMessage = error is ForumException ? error.message : '加载帖子内容失败';
        });
      },
    );
  }

  /// Appends `maxLoadedPage + 1` smoothly to the bottom of the list.
  Future<void> _loadNextPage() async {
    final nextPage = _maxLoadedPage + 1;
    if (nextPage > _totalPages || _loadingPages.contains(nextPage)) return;
    final gen = _generation;
    setState(() => _loadingPages.add(nextPage));

    try {
      final repo = ref.read(forumRepositoryProvider);
      final page = await repo.refreshThreadPage(
        widget.selection.threadId,
        PageNumber(nextPage),
        scope: _scopeKey,
      );
      if (!mounted || gen != _generation) return;
      setState(() {
        _loadingPages.remove(nextPage);
        _storePage(page);
        if (page.totalPages > _totalPages) _totalPages = page.totalPages;
      });
    } catch (_) {
      if (!mounted || gen != _generation) return;
      setState(() => _loadingPages.remove(nextPage));
    }
  }

  /// Prepends `minLoadedPage - 1` above the current viewport with strict
  /// pixel-compensated anchor locking (`<= 0.5px` drift, max 20 frames).
  Future<void> _loadPreviousPage() async {
    final prevPage = _minLoadedPage - 1;
    if (prevPage < 1 || _loadingPages.contains(prevPage)) return;
    final gen = _generation;
    setState(() => _loadingPages.add(prevPage));

    try {
      final repo = ref.read(forumRepositoryProvider);
      final page = await repo.refreshThreadPage(
        widget.selection.threadId,
        PageNumber(prevPage),
        scope: _scopeKey,
      );
      if (!mounted || gen != _generation) return;

      final anchor = _captureTopVisibleAnchor();
      final oldMaxExtent = _scrollController.hasClients
          ? _scrollController.position.maxScrollExtent
          : 0.0;
      final oldPixels = _scrollController.hasClients
          ? _scrollController.position.pixels
          : 0.0;

      setState(() {
        _loadingPages.remove(prevPage);
        _storePage(page);
      });

      if (anchor != null && _scrollController.hasClients) {
        _stabilizePrependAnchor(
          postId: anchor.postId,
          targetViewportTop: anchor.viewportTop,
          oldMaxExtent: oldMaxExtent,
          oldPixels: oldPixels,
        );
      }
    } catch (_) {
      if (!mounted || gen != _generation) return;
      setState(() => _loadingPages.remove(prevPage));
    }
  }

  ({String postId, double viewportTop})? _captureTopVisibleAnchor() {
    for (final post in _visiblePosts) {
      final ctx = _postKeys[post.id]?.currentContext;
      if (ctx == null) continue;
      final box = ctx.findRenderObject() as RenderBox?;
      if (box == null || !box.hasSize) continue;
      final top = box.localToGlobal(Offset.zero).dy;
      if (top + box.size.height > 64) {
        return (postId: post.id, viewportTop: top);
      }
    }
    return null;
  }

  void _stabilizePrependAnchor({
    required String postId,
    required double targetViewportTop,
    required double oldMaxExtent,
    required double oldPixels,
  }) {
    var attempts = 0;
    void correctFrame(Duration _) {
      if (!mounted || !_scrollController.hasClients) return;
      attempts++;

      final ctx = _postKeys[postId]?.currentContext;
      if (ctx == null) {
        final idx = _visiblePosts.indexWhere((p) => p.id == postId);
        if (idx != -1 && _listController.isAttached) {
          _listController.jumpToItem(
            index: idx,
            scrollController: _scrollController,
            alignment: 0.0,
          );
        } else if (attempts == 1) {
          final deltaExtent =
              _scrollController.position.maxScrollExtent - oldMaxExtent;
          if (deltaExtent > 0) {
            final target = (oldPixels + deltaExtent).clamp(
              0.0,
              _scrollController.position.maxScrollExtent,
            );
            _scrollController.jumpTo(target);
          }
        }
      } else {
        final box = ctx.findRenderObject() as RenderBox?;
        if (box != null && box.hasSize) {
          final currentTop = box.localToGlobal(Offset.zero).dy;
          final residual = currentTop - targetViewportTop;
          if (residual.abs() <= 0.5) return;
          final adjusted = (_scrollController.position.pixels + residual).clamp(
            0.0,
            _scrollController.position.maxScrollExtent,
          );
          _scrollController.jumpTo(adjusted);
        }
      }

      if (attempts < 20) {
        WidgetsBinding.instance.addPostFrameCallback(correctFrame);
      }
    }

    WidgetsBinding.instance.addPostFrameCallback(correctFrame);
  }

  /// Locates [postId] in loaded pages or sparse-reanchors via [ContainingPost],
  /// records a Jump-Back origin pill when jumping away, and plays the 650ms spotlight pulse.
  Future<void> locatePost(
    String postId, {
    bool isAiCitation = false,
    bool recordJumpBack = true,
  }) async {
    unawaited(HapticFeedback.selectionClick());

    // Capture origin so reader can effortlessly bounce back to where they were.
    if (recordJumpBack &&
        _lastVisiblePostId != null &&
        _lastVisiblePostId != postId) {
      _jumpBackTimer?.cancel();
      setState(() {
        _jumpBackOrigin = _JumpBackOrigin(
          postId: _lastVisiblePostId!,
          floor: _readingPosition.value.floor,
          fromAiSummary: isAiCitation,
        );
        _chromeHidden = false;
      });
      _jumpBackTimer = Timer(const Duration(seconds: 10), () {
        if (mounted) setState(() => _jumpBackOrigin = null);
      });
    }

    // If OP-only filter would hide the cited floor, switch back to all floors smoothly.
    if (_opOnly) {
      final all = _allPosts;
      final target = all.where((p) => p.id == postId).firstOrNull;
      if (target != null && target.authorId != _opAuthorId) {
        setState(() => _opOnly = false);
      }
    }

    final posts = _visiblePosts;
    final idx = posts.indexWhere((p) => p.id == postId);
    if (idx != -1) {
      _jumpToLoadedPost(postId, animate: true);
      _triggerSpotlight(postId, isAi: isAiCitation);
      return;
    }
    await _loadAnchor(
      ContainingPost(postId),
      force: false,
      highlightPostId: postId,
      highlightIsAi: isAiCitation,
    );
  }

  Future<void> _returnToJumpBackOrigin() async {
    final origin = _jumpBackOrigin;
    if (origin == null) return;
    _jumpBackTimer?.cancel();
    setState(() => _jumpBackOrigin = null);
    await locatePost(origin.postId, isAiCitation: false, recordJumpBack: false);
  }

  /// Loads every page of the current thread for full-thread AI Summary.
  Future<({String title, String boardId, List<Post> posts})>
  loadAllPosts() async {
    final repo = ref.read(forumRepositoryProvider);
    for (var p = 1; p <= _totalPages; p++) {
      if (_loadedPages.containsKey(p)) continue;
      final page = await repo.refreshThreadPage(
        widget.selection.threadId,
        PageNumber(p),
        scope: _scopeKey,
      );
      if (mounted) {
        setState(() {
          _storePage(page);
          if (page.totalPages > _totalPages) _totalPages = page.totalPages;
        });
      }
    }
    return (title: _title, boardId: _boardId, posts: List.of(_allPosts));
  }

  void _jumpToLoadedPost(String postId, {bool animate = false}) {
    final posts = _visiblePosts;
    final index = posts.indexWhere((p) => p.id == postId);
    if (index == -1 || !_listController.isAttached) return;

    void performJump() {
      if (!mounted || !_listController.isAttached) return;
      final currentPosts = _visiblePosts;
      final idx = currentPosts.indexWhere((p) => p.id == postId);
      if (idx == -1) return;
      if (animate) {
        _listController.animateToItem(
          index: idx,
          scrollController: _scrollController,
          alignment: 0.08,
          duration: (_) => DejavuMotion.standard(context),
          curve: (_) => DejavuMotion.standardCurve,
        );
      } else {
        _listController.jumpToItem(
          index: idx,
          scrollController: _scrollController,
          alignment: 0.08,
        );
      }
    }

    final itemCount = _listController.numberOfItems;
    if (index >= itemCount) {
      // SuperSliverList hasn't rebuilt with newly appended posts yet; wait one frame.
      WidgetsBinding.instance.addPostFrameCallback((_) => performJump());
      return;
    }
    performJump();
  }

  void _triggerSpotlight(String postId, {required bool isAi}) {
    _spotlightTimer?.cancel();
    setState(() {
      _spotlightPostId = postId;
      _spotlightIsAi = isAi;
    });
    _spotlightTimer = Timer(DejavuMotion.spotlight, () {
      if (mounted) setState(() => _spotlightPostId = null);
    });
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final pos = _scrollController.position;

    // Scroll-linked dynamic reader header title once OP hero scrolls past.
    final shouldShowTitle = pos.pixels > 130;
    if (shouldShowTitle != _showHeaderTitle) {
      setState(() => _showHeaderTitle = shouldShowTitle);
    }

    // Contextual auto-hiding mobile chrome (95%+ pure reading canvas on deep scroll).
    if (!widget.isWide) {
      final delta = pos.pixels - _lastScrollPixels;
      if (delta > 40 && pos.pixels > 96) {
        if (!_chromeHidden) {
          setState(() => _chromeHidden = true);
        }
        _lastScrollPixels = pos.pixels;
      } else if (delta < -14 || pos.pixels <= 16) {
        if (_chromeHidden) {
          setState(() => _chromeHidden = false);
        }
        _lastScrollPixels = pos.pixels;
      }
    }

    // Bidirectional auto-pagination within 200px of edges.
    if (pos.pixels <= 200 && _minLoadedPage > 1) {
      unawaited(_loadPreviousPage());
    }
    if (pos.maxScrollExtent - pos.pixels <= 200 &&
        _maxLoadedPage < _totalPages) {
      unawaited(_loadNextPage());
    }
  }

  void _scheduleReadingPositionUpdate() {
    // The sliver reports its new visible range during layout. Read the final
    // range after layout, including jumps and reflow without another scroll.
    if (_positionUpdateScheduled) return;
    _positionUpdateScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _positionUpdateScheduled = false;
      if (!mounted || !_listController.isAttached) return;
      _updateReadingPosition();
    });
  }

  void _updateReadingPosition() {
    final visibleRange = _listController.visibleRange;
    final posts = _visiblePosts;
    if (visibleRange != null && posts.isNotEmpty) {
      final firstIdx = visibleRange.$1.clamp(0, posts.length - 1);
      final post = posts[firstIdx];
      final previous = _readingPosition.value;
      final postChanged =
          post.id != _lastVisiblePostId || post.sortKey != _lastVisibleSortKey;
      _lastVisiblePostId = post.id;
      _lastVisibleSortKey = post.sortKey;

      final pageSpan = (_maxLoadedPage - _minLoadedPage + 1).clamp(1, 9999);
      final withinLoaded = posts.length <= 1
          ? 1.0
          : firstIdx / (posts.length - 1);
      final normalized =
          ((_minLoadedPage - 1) + withinLoaded * pageSpan) / _totalPages;
      if ((normalized - previous.progress).abs() > 0.01 ||
          post.floor != previous.floor) {
        _readingPosition.value = (
          progress: normalized.clamp(0.0, 1.0),
          floor: post.floor,
        );
      }

      if (!postChanged) return;
      _readFlushDebounce?.cancel();
      _readFlushDebounce = Timer(
        const Duration(milliseconds: 1200),
        () => unawaited(_flushReadProgress()),
      );
    }
  }

  void _scrollByViewportFraction(double fraction) {
    if (!_scrollController.hasClients) return;
    final pos = _scrollController.position;
    final delta = pos.viewportDimension * fraction;
    final target = (pos.pixels + delta).clamp(0.0, pos.maxScrollExtent);
    unawaited(
      _scrollController.animateTo(
        target,
        duration: DejavuMotion.standard(context),
        curve: DejavuMotion.standardCurve,
      ),
    );
  }

  void _stepFloor(int delta) {
    final posts = _visiblePosts;
    final range = _listController.visibleRange;
    if (posts.isEmpty || range == null) return;
    unawaited(HapticFeedback.selectionClick());
    final nextIdx = (range.$1 + delta).clamp(0, posts.length - 1);
    _jumpToLoadedPost(posts[nextIdx].id, animate: true);
  }

  List<GalleryImageItem> _buildThreadGallery(List<Post> posts) {
    final gallery = <GalleryImageItem>[];
    for (final post in posts) {
      final imgs = post.content.collectImages();
      for (var i = 0; i < imgs.length; i++) {
        gallery.add(
          GalleryImageItem(
            url: imgs[i].url,
            thumbUrl: imgs[i].thumbUrl,
            heroTag: 'img_${post.id}_$i',
            postId: post.id,
            floor: post.floor,
            authorName: post.authorName,
          ),
        );
      }
    }
    return gallery;
  }

  void _openGalleryAt(String heroTag, List<Post> posts) {
    final items = _buildThreadGallery(posts);
    final idx = items.indexWhere((e) => e.heroTag == heroTag);
    if (idx == -1) return;
    unawaited(
      ImageGalleryPage.open(
        context,
        items: items,
        initialIndex: idx,
        imageBuilder: widget.galleryImageBuilder,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final settings = ref.watch(appSettingsProvider);
    final allPosts = _allPosts;
    final posts = _visiblePosts;
    final opAuthorId =
        _opAuthorId ?? (allPosts.isNotEmpty ? allPosts.first.authorId : null);
    final pageStarts = _index.pageStarts;

    final pageRangeLabel = _minLoadedPage == _maxLoadedPage
        ? '第 $_minLoadedPage / $_totalPages 页'
        : '第 $_minLoadedPage–$_maxLoadedPage / $_totalPages 页';
    final hideChrome = !widget.isWide && _chromeHidden;

    return ColoredBox(
      color: tokens.bgCanvas,
      child: Column(
        children: <Widget>[
          // Contextual Auto-Hiding Editorial Reader Header Bar
          ColoredBox(
            color: hideChrome ? tokens.bgCanvas : tokens.bgSurface,
            child: SafeArea(
              bottom: false,
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onTap: hideChrome
                    ? () => setState(() => _chromeHidden = false)
                    : null,
                child: AnimatedSize(
                  duration: DejavuMotion.standard(context),
                  curve: DejavuMotion.standardCurve,
                  alignment: Alignment.topCenter,
                  child: hideChrome
                      ? const SizedBox(height: 2, width: double.infinity)
                      : LayoutBuilder(
                          builder: (context, headerConstraints) {
                            final compactHeader =
                                !widget.isWide ||
                                headerConstraints.maxWidth < 460;
                            final aiPaneOpen =
                                widget.isWide &&
                                ref.watch(aiSidePaneOpenProvider);
                            return Container(
                              height: 50,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                              ),
                              decoration: BoxDecoration(
                                color: tokens.bgSurface,
                                border: Border(
                                  bottom: BorderSide(
                                    color: tokens.borderHairline,
                                  ),
                                ),
                              ),
                              child: Row(
                                children: <Widget>[
                                  if (!widget.isWide &&
                                      widget.onBack != null) ...<Widget>[
                                    IconButton(
                                      tooltip: '返回',
                                      onPressed: widget.onBack,
                                      visualDensity: VisualDensity.compact,
                                      icon: Icon(
                                        FLucideIcons.arrowLeft,
                                        size: 18,
                                        color: tokens.inkPrimary,
                                      ),
                                    ),
                                    const SizedBox(width: 2),
                                  ],
                                  // Scroll-linked dynamic thread title + clickable folio scrubber
                                  Expanded(
                                    child: InkWell(
                                      key: const Key(
                                        'reader_page_scrubber_trigger',
                                      ),
                                      onTap: _totalPages > 1
                                          ? () => _showPageScrubber(context)
                                          : null,
                                      borderRadius: BorderRadius.circular(
                                        DejavuThemeTokens.rXs,
                                      ),
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 6,
                                          vertical: 4,
                                        ),
                                        child: Column(
                                          mainAxisAlignment:
                                              MainAxisAlignment.center,
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: <Widget>[
                                            if (_showHeaderTitle &&
                                                _title.isNotEmpty) ...<Widget>[
                                              Text(
                                                _title,
                                                style: type.uiLabel.copyWith(
                                                  fontSize: 12.5,
                                                  fontWeight: FontWeight.w600,
                                                  height: 1.15,
                                                ),
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                              const SizedBox(height: 1),
                                            ],
                                            Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: <Widget>[
                                                Flexible(
                                                  child: Text(
                                                    pageRangeLabel,
                                                    style: type.metaMono.copyWith(
                                                      fontSize: _showHeaderTitle
                                                          ? 10.5
                                                          : 12,
                                                      color: _showHeaderTitle
                                                          ? tokens.inkTertiary
                                                          : tokens.inkSecondary,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                    ),
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                  ),
                                                ),
                                                if (_showHeaderTitle)
                                                  ValueListenableBuilder(
                                                    valueListenable:
                                                        _readingPosition,
                                                    builder: (_, position, _) =>
                                                        position.floor == null
                                                        ? const SizedBox.shrink()
                                                        : Text(
                                                            ' · ${position.floor} 楼',
                                                            style: type.metaMono
                                                                .copyWith(
                                                                  fontSize:
                                                                      10.5,
                                                                  color: tokens
                                                                      .accentEditorial,
                                                                  fontWeight:
                                                                      FontWeight
                                                                          .w600,
                                                                ),
                                                            maxLines: 1,
                                                          ),
                                                  ),
                                                if (_totalPages >
                                                    1) ...<Widget>[
                                                  const SizedBox(width: 3),
                                                  Icon(
                                                    FLucideIcons.chevronsUpDown,
                                                    size: 11,
                                                    color: tokens.inkTertiary,
                                                  ),
                                                ],
                                              ],
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                  // 1-Tap OP-Only (只看楼主) live filter chip
                                  if (opAuthorId != null) ...<Widget>[
                                    TactilePress(
                                      child: InkWell(
                                        key: const Key('reader_op_only_button'),
                                        onTap: () {
                                          unawaited(
                                            HapticFeedback.selectionClick(),
                                          );
                                          setState(() => _opOnly = !_opOnly);
                                        },
                                        borderRadius: BorderRadius.circular(
                                          DejavuThemeTokens.rPill,
                                        ),
                                        child: AnimatedContainer(
                                          duration: DejavuMotion.micro(context),
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 4,
                                          ),
                                          decoration: BoxDecoration(
                                            color: _opOnly
                                                ? tokens.accentEditorialSoft
                                                : tokens.bgSubtle,
                                            borderRadius: BorderRadius.circular(
                                              DejavuThemeTokens.rPill,
                                            ),
                                            border: Border.all(
                                              color: _opOnly
                                                  ? tokens.accentEditorial
                                                        .withValues(alpha: 0.45)
                                                  : tokens.borderHairline,
                                            ),
                                          ),
                                          child: Text(
                                            compactHeader ? '楼主' : '只看楼主',
                                            style: type.uiLabel.copyWith(
                                              fontSize: 11.5,
                                              fontWeight: _opOnly
                                                  ? FontWeight.w600
                                                  : FontWeight.w500,
                                              color: _opOnly
                                                  ? tokens.accentEditorial
                                                  : tokens.inkSecondary,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 2),
                                  ],
                                  // Live `Aa` Typography Studio Sheet Trigger
                                  IconButton(
                                    key: const Key('reader_typography_button'),
                                    tooltip: '排印与主题设置 (Aa)',
                                    onPressed: () =>
                                        _showTypographySheet(context),
                                    visualDensity: VisualDensity.compact,
                                    icon: Text(
                                      'Aa',
                                      style: type.uiLabel.copyWith(
                                        fontFamily: DejavuFonts.serif,
                                        fontWeight: FontWeight.w700,
                                        fontSize: 14,
                                        color: tokens.inkSecondary,
                                      ),
                                    ),
                                  ),
                                  if (widget.isWide &&
                                      settings.aiEnabled &&
                                      (widget.onToggleAiSummary != null ||
                                          widget.onOpenAiSummary != null))
                                    Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 2,
                                      ),
                                      child: EditorialButton(
                                        key: const Key('reader_ai_button'),
                                        label: compactHeader ? 'AI' : 'AI 摘要',
                                        icon: FLucideIcons.sparkles,
                                        compact: true,
                                        variant: aiPaneOpen
                                            ? EditorialButtonVariant.subtle
                                            : EditorialButtonVariant.ai,
                                        onPressed:
                                            widget.onToggleAiSummary ??
                                            widget.onOpenAiSummary,
                                      ),
                                    ),
                                  IconButton(
                                    tooltip: '刷新当前页 (R)',
                                    onPressed: () => unawaited(
                                      _loadAnchor(
                                        PageNumber(_minLoadedPage),
                                        force: true,
                                      ),
                                    ),
                                    visualDensity: VisualDensity.compact,
                                    icon: Icon(
                                      FLucideIcons.refreshCw,
                                      size: 15,
                                      color: tokens.inkSecondary,
                                    ),
                                  ),
                                  if (widget.isWide && !compactHeader)
                                    IconButton(
                                      tooltip: '在浏览器中打开原帖',
                                      onPressed: () {
                                        final uri = ref
                                            .read(forumAdapterProvider)
                                            .threadWebUri(
                                              widget.selection.threadId,
                                            );
                                        unawaited(
                                          launchUrl(
                                            uri,
                                            mode:
                                                LaunchMode.externalApplication,
                                          ),
                                        );
                                      },
                                      visualDensity: VisualDensity.compact,
                                      icon: Icon(
                                        FLucideIcons.externalLink,
                                        size: 15,
                                        color: tokens.inkSecondary,
                                      ),
                                    ),
                                ],
                              ),
                            );
                          },
                        ),
                ),
              ),
            ),
          ),
          // 2px hairline reading progress (always visible quietly even when chrome hides)
          ValueListenableBuilder(
            valueListenable: _readingPosition,
            builder: (_, position, _) =>
                ReadingProgressHairline(progress: position.progress),
          ),
          if (_errorMessage != null && allPosts.isNotEmpty)
            EditorialStatusBanner(
              message: _isOffline ? '离线模式 · 正在阅读本地缓存' : _errorMessage!,
              actionLabel: '重试',
              onAction: () => unawaited(
                _loadAnchor(PageNumber(_minLoadedPage), force: true),
              ),
            ),
          // Reading Canvas + Jump-Back Context Pill + Mobile Unified Thumb Capsule
          Expanded(
            child: Stack(
              children: <Widget>[
                Positioned.fill(
                  child: _initialLoading && allPosts.isEmpty
                      ? _buildSkeletonCanvas(tokens, type)
                      : _errorMessage != null && allPosts.isEmpty
                      ? EditorialEmptyState(
                          icon: FLucideIcons.wifiOff,
                          title: _isOffline ? '离线，无法读取该页' : '加载失败',
                          subtitle: _errorMessage,
                          actionLabel: '重试',
                          onAction: () => unawaited(
                            _loadAnchor(widget.selection.locator, force: true),
                          ),
                        )
                      : (_opOnly && posts.isEmpty)
                      ? EditorialEmptyState(
                          icon: FLucideIcons.user,
                          title: '当前已加载页暂无楼主发言',
                          subtitle: '可切回全部楼层，或前往其他页查看。',
                          actionLabel: '查看全部楼层',
                          onAction: () => setState(() => _opOnly = false),
                        )
                      : SelectionArea(
                          child: Scrollbar(
                            controller: _scrollController,
                            child: CustomScrollView(
                              controller: _scrollController,
                              scrollCacheExtent:
                                  const ScrollCacheExtent.viewport(1.5),
                              slivers: <Widget>[
                                if (_minLoadedPage > 1)
                                  SliverToBoxAdapter(
                                    child: Center(
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 14,
                                        ),
                                        child:
                                            _loadingPages.contains(
                                              _minLoadedPage - 1,
                                            )
                                            ? const EditorialPulseSkeleton(
                                                width: 140,
                                                height: 16,
                                              )
                                            : EditorialButton(
                                                label:
                                                    '加载上一页（第 ${_minLoadedPage - 1} 页）',
                                                compact: true,
                                                variant: EditorialButtonVariant
                                                    .subtle,
                                                onPressed: _loadPreviousPage,
                                              ),
                                      ),
                                    ),
                                  ),
                                SuperSliverList.builder(
                                  listController: _listController,
                                  itemCount: posts.length,
                                  itemBuilder: (context, index) {
                                    final post = posts[index];
                                    final key = _postKeys.putIfAbsent(
                                      post.id,
                                      GlobalKey.new,
                                    );
                                    final isOpHero =
                                        index == 0 &&
                                        (_minLoadedPage == 1 ||
                                            post.floor == 1);
                                    final pageStart = pageStarts[post.id];
                                    final card = _FloorCard(
                                      post: post,
                                      threadTitle: _title,
                                      boardId: _boardId,
                                      typeLabel: _typeLabel,
                                      replyCount:
                                          widget.selection.replyCount ??
                                          (allPosts.length - 1).clamp(
                                            0,
                                            999999,
                                          ),
                                      isOpHero: isOpHero,
                                      isOpAuthor:
                                          opAuthorId != null &&
                                          post.authorId == opAuthorId,
                                      spotlighted: _spotlightPostId == post.id,
                                      spotlightIsAi: _spotlightIsAi,
                                      avatarCache: ref.watch(
                                        avatarCacheProvider,
                                      ),
                                      avatarUri: ref
                                          .watch(forumAdapterProvider)
                                          .avatarUri(post.authorId),
                                      onLocatePost: (pid) =>
                                          unawaited(locatePost(pid)),
                                      onOpenImage: (tag, _) =>
                                          _openGalleryAt(tag, allPosts),
                                      onOpenPostInBrowser: () {
                                        final uri = ref
                                            .read(forumAdapterProvider)
                                            .threadWebUri(
                                              widget.selection.threadId,
                                              postId: post.id,
                                            );
                                        unawaited(
                                          launchUrl(
                                            uri,
                                            mode:
                                                LaunchMode.externalApplication,
                                          ),
                                        );
                                      },
                                      onCopyPlainText: () {
                                        unawaited(
                                          Clipboard.setData(
                                            ClipboardData(
                                              text: post.content.plainText(),
                                            ),
                                          ),
                                        );
                                        unawaited(HapticFeedback.lightImpact());
                                      },
                                      onCopyPostLink: () {
                                        final uri = ref
                                            .read(forumAdapterProvider)
                                            .threadWebUri(
                                              widget.selection.threadId,
                                              postId: post.id,
                                            );
                                        unawaited(
                                          Clipboard.setData(
                                            ClipboardData(text: uri.toString()),
                                          ),
                                        );
                                        unawaited(HapticFeedback.lightImpact());
                                      },
                                      onAskFloor:
                                          (settings.aiEnabled &&
                                              widget.onAskFloor != null &&
                                              !post.isDeleted)
                                          ? () => widget.onAskFloor!(post)
                                          : null,
                                      imageWidgetBuilder:
                                          widget.imageWidgetBuilder,
                                    );

                                    final keyedCard = KeyedSubtree(
                                      key: key,
                                      child: card,
                                    );

                                    final showInlineBrief =
                                        isOpHero &&
                                        settings.aiEnabled &&
                                        widget.onOpenAiSummary != null &&
                                        (_cachedSummary != null ||
                                            (!_dismissedInlineNudge &&
                                                settings.isLlmConfigured &&
                                                ((widget.selection.replyCount ??
                                                            allPosts.length) >=
                                                        12 ||
                                                    _totalPages >= 2)));

                                    if (pageStart != null || showInlineBrief) {
                                      return Column(
                                        mainAxisSize: MainAxisSize.min,
                                        children: <Widget>[
                                          if (pageStart != null)
                                            _BookFolioDivider(
                                              pageNumber: pageStart,
                                              startingFloor: post.floor,
                                            ),
                                          keyedCard,
                                          if (showInlineBrief)
                                            _InlineAiBriefCard(
                                              cachedSummary: _cachedSummary,
                                              replyCount:
                                                  widget.selection.replyCount ??
                                                  allPosts.length,
                                              onOpenSummary:
                                                  widget.onOpenAiSummary!,
                                              onOpenQa:
                                                  widget.onOpenAiQa ??
                                                  widget.onOpenAiSummary!,
                                              onDismissNudge: () => setState(
                                                () => _dismissedInlineNudge =
                                                    true,
                                              ),
                                            ),
                                        ],
                                      );
                                    }
                                    return keyedCard;
                                  },
                                ),
                                SliverToBoxAdapter(
                                  child: _buildFooter(tokens, type),
                                ),
                              ],
                            ),
                          ),
                        ),
                ),

                // Soft top fade veil when mobile chrome auto-hides so text dissolves gracefully under status bar
                if (hideChrome)
                  Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    height: 18,
                    child: IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: <Color>[
                              tokens.bgCanvas,
                              tokens.bgCanvas.withValues(alpha: 0.0),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),

                // Jump-Back Context Pill (`← 返回 #X 楼`) + Mobile Return-to-AI Pill
                if (_jumpBackOrigin != null)
                  Positioned(
                    left: 16,
                    bottom: widget.isWide ? 18 : 74,
                    child: SafeArea(
                      top: false,
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: <Widget>[
                          EditorialFloatingPill(
                            key: const Key('reader_jump_back_pill'),
                            icon: FLucideIcons.undo2,
                            label: _jumpBackOrigin!.floor != null
                                ? '返回 #${_jumpBackOrigin!.floor} 楼'
                                : '返回刚才楼层',
                            accentColor: tokens.accentEditorial,
                            onTap: () => unawaited(_returnToJumpBackOrigin()),
                            onDismiss: () {
                              _jumpBackTimer?.cancel();
                              setState(() => _jumpBackOrigin = null);
                            },
                          ),
                          if (!widget.isWide &&
                              _jumpBackOrigin!.fromAiSummary &&
                              widget.onOpenAiSummary != null)
                            EditorialFloatingPill(
                              key: const Key('reader_return_ai_pill'),
                              icon: FLucideIcons.sparkles,
                              label: '回到 AI 摘要',
                              accentColor: tokens.accentAi,
                              onTap: () {
                                _jumpBackTimer?.cancel();
                                setState(() => _jumpBackOrigin = null);
                                widget.onOpenAiSummary!();
                              },
                            ),
                        ],
                      ),
                    ),
                  ),

                // Soft bottom scrim behind mobile thumb-zone dock
                if (!widget.isWide)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: AnimatedOpacity(
                      duration: DejavuMotion.standard(context),
                      opacity: hideChrome ? 0.0 : 1.0,
                      child: const BottomChromeScrim(height: 68),
                    ),
                  ),

                // Unified Mobile Thumb-Zone Floating Dock (`[↓]` Floor Stepper + `[✦ AI 摘要]`)
                if (!widget.isWide)
                  AnimatedPositioned(
                    duration: DejavuMotion.standard(context),
                    curve: DejavuMotion.standardCurve,
                    right: 16,
                    bottom: hideChrome ? -72 : 16,
                    child: SafeArea(
                      top: false,
                      child: _MobileReaderCapsule(
                        showAiButton:
                            settings.aiEnabled &&
                            widget.onOpenAiSummary != null,
                        onNextFloor: () => _stepFloor(1),
                        onPreviousFloor: () => _stepFloor(-1),
                        onOpenAiSummary: widget.onOpenAiSummary,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFooter(DejavuThemeTokens tokens, DejavuTypography type) {
    final hasMore = _maxLoadedPage < _totalPages;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          maxWidth: DejavuThemeTokens.maxReadingWidth,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 48),
          child: Center(
            child: hasMore
                ? (_loadingPages.contains(_maxLoadedPage + 1)
                      ? const EditorialPulseSkeleton(width: 150, height: 18)
                      : EditorialButton(
                          label: '加载下一页（第 ${_maxLoadedPage + 1} 页）',
                          compact: true,
                          variant: EditorialButtonVariant.subtle,
                          onPressed: _loadNextPage,
                        ))
                : Text(
                    '— 全帖完 · 共 $_totalPages 页 —',
                    style: type.metaMono.copyWith(color: tokens.inkTertiary),
                  ),
          ),
        ),
      ),
    );
  }

  Widget _buildSkeletonCanvas(DejavuThemeTokens tokens, DejavuTypography type) {
    final hasKnownTitle =
        widget.selection.initialTitle != null &&
        widget.selection.initialTitle!.trim().isNotEmpty;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          maxWidth: DejavuThemeTokens.maxReadingWidth,
        ),
        child: ListView(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 28),
          children: <Widget>[
            Text(
              _boardId == '6' ? 'BUY & SELL' : 'DISCOVERY',
              style: type.microCaps.copyWith(color: tokens.accentEditorial),
            ),
            const SizedBox(height: 10),
            if (hasKnownTitle)
              Text(widget.selection.initialTitle!, style: type.threadHeroTitle)
            else ...<Widget>[
              const EditorialPulseSkeleton(height: 28),
              const SizedBox(height: 8),
              const EditorialPulseSkeleton(width: 240, height: 22),
            ],
            const SizedBox(height: 24),
            const EditorialPulseSkeleton(height: 14),
            const SizedBox(height: 10),
            const EditorialPulseSkeleton(height: 14),
            const SizedBox(height: 10),
            const EditorialPulseSkeleton(width: 320, height: 14),
          ],
        ),
      ),
    );
  }

  Future<void> _showTypographySheet(BuildContext context) =>
      showEditorialTypographySheet(context);

  Future<void> _showPageScrubber(BuildContext context) =>
      showHapticPageScrubberSheet(
        context,
        currentPage: _minLoadedPage,
        totalPages: _totalPages,
        onJumpToPage: (page) =>
            unawaited(_loadAnchor(PageNumber(page), force: false)),
        onJumpToLastPage: () =>
            unawaited(_loadAnchor(const LastPage(), force: true)),
      );
}

/// Book-style folio divider separating appended pages without jarring seams.
class _BookFolioDivider extends StatelessWidget {
  const _BookFolioDivider({
    required this.pageNumber,
    required this.startingFloor,
  });

  final int pageNumber;
  final int? startingFloor;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final label = '第 $pageNumber 页';

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          maxWidth: DejavuThemeTokens.maxReadingWidth,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 4),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Container(height: 1, color: tokens.borderHairline),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Text(
                  label,
                  style: type.metaMono.copyWith(
                    fontSize: 11,
                    color: tokens.inkTertiary,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              Expanded(
                child: Container(height: 1, color: tokens.borderHairline),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Unified mobile thumb-zone capsule: tap `[↓]` for next floor (long-press for previous),
/// paired seamlessly with `[✦ AI 摘要]`.
class _MobileReaderCapsule extends StatelessWidget {
  const _MobileReaderCapsule({
    required this.showAiButton,
    required this.onNextFloor,
    required this.onPreviousFloor,
    this.onOpenAiSummary,
  });

  final bool showAiButton;
  final VoidCallback onNextFloor;
  final VoidCallback onPreviousFloor;
  final VoidCallback? onOpenAiSummary;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);

    return DejavuSurface(
      elevated: true,
      borderRadius: DejavuThemeTokens.rPill,
      color: tokens.bgSurface,
      borderColor: tokens.borderStrong,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Tooltip(
            message: '下一楼（长按上一楼）',
            child: TactilePress(
              child: InkWell(
                key: const Key('mobile_floor_stepper'),
                onTap: onNextFloor,
                onLongPress: onPreviousFloor,
                borderRadius: BorderRadius.horizontal(
                  left: const Radius.circular(DejavuThemeTokens.rPill),
                  right: showAiButton
                      ? Radius.zero
                      : const Radius.circular(DejavuThemeTokens.rPill),
                ),
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    13,
                    10,
                    showAiButton ? 11 : 13,
                    10,
                  ),
                  child: Icon(
                    FLucideIcons.arrowDown,
                    size: 16,
                    color: tokens.inkPrimary,
                  ),
                ),
              ),
            ),
          ),
          if (showAiButton && onOpenAiSummary != null) ...<Widget>[
            Container(width: 1, height: 18, color: tokens.borderHairline),
            TactilePress(
              child: Material(
                color: tokens.accentAiFilled,
                borderRadius: const BorderRadius.horizontal(
                  right: Radius.circular(DejavuThemeTokens.rPill),
                ),
                child: InkWell(
                  key: const Key('mobile_ai_summary_pill'),
                  onTap: onOpenAiSummary,
                  borderRadius: const BorderRadius.horizontal(
                    right: Radius.circular(DejavuThemeTokens.rPill),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 10, 14, 10),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        const Icon(
                          FLucideIcons.sparkles,
                          size: 14,
                          color: Color(0xFFFCFBF8),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          'AI 摘要',
                          style: type.uiLabel.copyWith(
                            color: const Color(0xFFFCFBF8),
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
          ],
        ],
      ),
    );
  }
}

class _FloorCard extends StatelessWidget {
  const _FloorCard({
    required this.post,
    required this.threadTitle,
    required this.boardId,
    required this.typeLabel,
    required this.replyCount,
    required this.isOpHero,
    required this.isOpAuthor,
    required this.spotlighted,
    required this.spotlightIsAi,
    required this.avatarCache,
    required this.avatarUri,
    required this.onLocatePost,
    required this.onOpenImage,
    required this.onOpenPostInBrowser,
    required this.onCopyPlainText,
    required this.onCopyPostLink,
    this.onAskFloor,
    this.imageWidgetBuilder,
  });

  final Post post;
  final String threadTitle;
  final String boardId;
  final String? typeLabel;
  final int replyCount;
  final bool isOpHero;
  final bool isOpAuthor;
  final bool spotlighted;
  final bool spotlightIsAi;
  final AvatarDiskCache avatarCache;
  final Uri? avatarUri;
  final ValueChanged<String> onLocatePost;
  final void Function(String heroTag, ImageBlock block) onOpenImage;
  final VoidCallback onOpenPostInBrowser;
  final VoidCallback onCopyPlainText;
  final VoidCallback onCopyPostLink;
  final VoidCallback? onAskFloor;
  final ContentImageWidgetBuilder? imageWidgetBuilder;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final isDesktop = DejavuMotion.isDesktopPlatform();

    final avatarProvider = avatarUri == null
        ? null
        : AvatarImageProvider(
            cache: avatarCache,
            userId: post.authorId,
            uri: avatarUri!,
          );

    final spotlightBg = spotlighted
        ? (spotlightIsAi ? tokens.accentAiSoft : tokens.accentEditorialSoft)
        : Colors.transparent;

    late final estMinutes =
        ((post.content.plainText().length + replyCount * 45) / 420)
            .ceil()
            .clamp(1, 60);

    return AnimatedContainer(
      duration: DejavuMotion.standard(context),
      curve: DejavuMotion.standardCurve,
      color: spotlightBg,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: DejavuThemeTokens.maxReadingWidth,
          ),
          child: GestureDetector(
            onSecondaryTapDown: isDesktop
                ? (details) => _showFloorMenu(context, details.globalPosition)
                : null,
            onLongPress: !isDesktop
                ? () => _showMobileFloorSheet(context)
                : null,
            child: Container(
              padding: EdgeInsets.fromLTRB(
                20,
                isOpHero ? 26 : 18,
                20,
                isOpHero ? 24 : 20,
              ),
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(color: tokens.borderHairline),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  if (isOpHero) ...<Widget>[
                    // Magazine Editorial Hero Masthead for OP (1#)
                    Wrap(
                      spacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: <Widget>[
                        Text(
                          boardId == '6' ? 'BUY & SELL' : 'DISCOVERY',
                          style: type.microCaps.copyWith(
                            color: tokens.accentEditorial,
                          ),
                        ),
                        if (typeLabel != null)
                          Text('· $typeLabel', style: type.microCaps),
                        Text(
                          '· 约 $estMinutes 分钟阅读 · ${replyCount + 1} 楼',
                          style: type.metaMono,
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text(threadTitle, style: type.threadHeroTitle),
                    const SizedBox(height: 16),
                  ],
                  // Floor Author Byline
                  Row(
                    children: <Widget>[
                      MonogramAvatar(
                        name: post.authorName,
                        seed: post.authorId,
                        size: isOpHero ? 38 : 30,
                        imageProvider: avatarProvider,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Row(
                              children: <Widget>[
                                Flexible(
                                  child: Text(
                                    post.authorName,
                                    style: type.uiLabel.copyWith(
                                      fontWeight: FontWeight.w600,
                                      fontSize: isOpHero ? 14 : 13.5,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                if (isOpAuthor) ...<Widget>[
                                  const SizedBox(width: 6),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 5,
                                      vertical: 1,
                                    ),
                                    decoration: BoxDecoration(
                                      color: tokens.accentEditorialSoft,
                                      borderRadius: BorderRadius.circular(
                                        DejavuThemeTokens.rXs,
                                      ),
                                    ),
                                    child: Text(
                                      '楼主',
                                      style: type.metaMono.copyWith(
                                        fontSize: 10,
                                        color: tokens.accentEditorial,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                            const SizedBox(height: 2),
                            Tooltip(
                              message: _formatFullTimestamp(post.postedAt),
                              child: Text(
                                <String>[
                                  _formatRelativeTimestamp(post.postedAt),
                                  if (post.clientTag != null &&
                                      post.clientTag!.isNotEmpty)
                                    post.clientTag!,
                                  if (post.editNote != null ||
                                      post.editedAt != null)
                                    '已编辑',
                                ].join(' · '),
                                style: type.metaMono.copyWith(fontSize: 11),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        post.floor != null ? '#${post.floor}' : '#?',
                        style: type.metaMono.copyWith(
                          color: tokens.inkTertiary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                  SizedBox(height: isOpHero ? 18 : 12),
                  // Floor Content or Deleted Archival Stamp
                  if (post.isDeleted)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        color: tokens.bgSubtle,
                        borderRadius: BorderRadius.circular(
                          DejavuThemeTokens.rSm,
                        ),
                        border: Border.all(color: tokens.borderHairline),
                      ),
                      child: Text(
                        '该楼层已由作者删除或被版主隐藏。',
                        style: type.quoteBody.copyWith(
                          color: tokens.inkTertiary,
                          fontStyle: FontStyle.italic,
                        ),
                      ),
                    )
                  else ...<Widget>[
                    PostContentView(
                      content: post.content,
                      postId: post.id,
                      onLocatePost: onLocatePost,
                      onOpenImage: onOpenImage,
                      onOpenPostInBrowser: onOpenPostInBrowser,
                      imageWidgetBuilder: imageWidgetBuilder,
                    ),
                    if (post.editNote != null &&
                        post.editNote!.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 10),
                      Text(
                        post.editNote!,
                        style: type.metaMono.copyWith(
                          fontSize: 10.5,
                          color: tokens.inkTertiary,
                          fontStyle: FontStyle.italic,
                        ),
                      ),
                    ],
                    if (post.content.hasFallback) ...<Widget>[
                      const SizedBox(height: 10),
                      Align(
                        alignment: Alignment.centerRight,
                        child: InkWell(
                          onTap: onOpenPostInBrowser,
                          child: Text(
                            '部分排版已简化 · 在浏览器中打开原楼 ↗',
                            style: type.metaMono.copyWith(
                              fontSize: 11,
                              color: tokens.accentEditorial,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _showFloorMenu(BuildContext context, Offset globalPos) async {
    final overlay =
        Overlay.of(context).context.findRenderObject() as RenderBox?;
    if (overlay == null) return;
    final choice = await showMenu<String>(
      context: context,
      popUpAnimationStyle: AnimationStyle.noAnimation,
      position: RelativeRect.fromRect(
        Rect.fromLTWH(globalPos.dx, globalPos.dy, 1, 1),
        Offset.zero & overlay.size,
      ),
      items: <PopupMenuEntry<String>>[
        if (onAskFloor != null)
          const PopupMenuItem<String>(
            value: 'ask_ai',
            child: Text('✦ 问 AI 解读本楼'),
          ),
        const PopupMenuItem<String>(value: 'copy_text', child: Text('复制本楼纯文本')),
        const PopupMenuItem<String>(value: 'copy_link', child: Text('复制原楼链接')),
        const PopupMenuItem<String>(value: 'browser', child: Text('在浏览器中打开本楼')),
      ],
    );
    switch (choice) {
      case 'ask_ai':
        onAskFloor?.call();
      case 'copy_text':
        onCopyPlainText();
      case 'copy_link':
        onCopyPostLink();
      case 'browser':
        onOpenPostInBrowser();
    }
  }

  Future<void> _showMobileFloorSheet(BuildContext context) async {
    final floorLabel = post.floor != null ? '#${post.floor} 楼' : '该楼层';
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => EditorialSheetContainer(
        title: '$floorLabel · ${post.authorName}',
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            if (onAskFloor != null)
              ListTile(
                leading: Icon(
                  FLucideIcons.sparkles,
                  size: 18,
                  color: DejavuThemeTokens.of(context).accentAi,
                ),
                title: const Text('问 AI 解读本楼'),
                onTap: () {
                  Navigator.pop(ctx);
                  onAskFloor?.call();
                },
              ),
            ListTile(
              leading: const Icon(FLucideIcons.copy, size: 18),
              title: const Text('复制本楼纯文本'),
              onTap: () {
                Navigator.pop(ctx);
                onCopyPlainText();
              },
            ),
            ListTile(
              leading: const Icon(FLucideIcons.link, size: 18),
              title: const Text('复制原楼链接'),
              onTap: () {
                Navigator.pop(ctx);
                onCopyPostLink();
              },
            ),
            ListTile(
              leading: const Icon(FLucideIcons.externalLink, size: 18),
              title: const Text('在浏览器中打开本楼'),
              onTap: () {
                Navigator.pop(ctx);
                onOpenPostInBrowser();
              },
            ),
          ],
        ),
      ),
    );
  }

  String _formatFullTimestamp(DateTime utc) {
    final l = utc.toLocal();
    String p2(int n) => n.toString().padLeft(2, '0');
    return '${l.year}-${p2(l.month)}-${p2(l.day)} ${p2(l.hour)}:${p2(l.minute)}';
  }

  String _formatRelativeTimestamp(DateTime utc) {
    final now = DateTime.now();
    final l = utc.toLocal();
    final diff = now.difference(l);
    if (diff.inMinutes < 1 && !diff.isNegative) return '刚刚';
    if (diff.inMinutes < 60 && !diff.isNegative) return '${diff.inMinutes} 分钟前';
    if (diff.inHours < 24 && l.day == now.day) {
      return '${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')}';
    }
    return _formatFullTimestamp(utc);
  }
}

/// Progressive-disclosure inline AI brief card embedded right below the OP Hero.
/// - When cached summary exists: displays a 2-sentence lead excerpt + quick jump to full notes or Q&A.
/// - When no summary yet on a long thread: renders a whisper-quiet dismissible 1-line strip.
class _InlineAiBriefCard extends StatelessWidget {
  const _InlineAiBriefCard({
    required this.cachedSummary,
    required this.replyCount,
    required this.onOpenSummary,
    required this.onOpenQa,
    required this.onDismissNudge,
  });

  final StoredSummary? cachedSummary;
  final int replyCount;
  final VoidCallback onOpenSummary;
  final VoidCallback onOpenQa;
  final VoidCallback onDismissNudge;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          maxWidth: DejavuThemeTokens.maxReadingWidth,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 6),
          child: cachedSummary != null
              ? DejavuSurface(
                  key: const Key('reader_inline_ai_brief'),
                  color: tokens.accentAi.withValues(
                    alpha: tokens.isDark ? 0.10 : 0.045,
                  ),
                  borderColor: tokens.accentAi.withValues(alpha: 0.28),
                  padding: const EdgeInsets.fromLTRB(15, 13, 15, 13),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Icon(
                            FLucideIcons.sparkles,
                            size: 13.5,
                            color: tokens.accentAi,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              'AI 脉络速览 · ${summaryModeLabel(cachedSummary!.mode)} · 覆盖 ${cachedSummary!.coveredPostCount} 楼',
                              style: type.microCaps.copyWith(
                                fontSize: 10,
                                color: tokens.accentAi,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        ThreadSummaryService.extractLeadBrief(
                          cachedSummary!.summaryMd,
                        ),
                        style: type.quoteBody.copyWith(
                          color: tokens.inkPrimary,
                          height: 1.58,
                        ),
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: <Widget>[
                          EditorialButton(
                            label: '展开完整笔记',
                            icon: FLucideIcons.bookOpen,
                            compact: true,
                            variant: EditorialButtonVariant.ai,
                            onPressed: onOpenSummary,
                          ),
                          EditorialButton(
                            label: '追问本帖',
                            icon: FLucideIcons.messageSquare,
                            compact: true,
                            variant: EditorialButtonVariant.subtle,
                            onPressed: onOpenQa,
                          ),
                        ],
                      ),
                    ],
                  ),
                )
              : DejavuSurface(
                  key: const Key('reader_inline_ai_nudge'),
                  color: tokens.accentAi.withValues(
                    alpha: tokens.isDark ? 0.09 : 0.04,
                  ),
                  borderColor: tokens.accentAi.withValues(alpha: 0.22),
                  child: InkWell(
                    onTap: onOpenSummary,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
                      child: Row(
                        children: <Widget>[
                          Icon(
                            FLucideIcons.sparkles,
                            size: 14,
                            color: tokens.accentAi,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              '长帖讨论（$replyCount 回复）· 一键提炼核心脉络与正反争议',
                              style: type.uiLabel.copyWith(
                                fontSize: 12.5,
                                color: tokens.accentAi,
                                fontWeight: FontWeight.w500,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          Icon(
                            FLucideIcons.arrowUpRight,
                            size: 14,
                            color: tokens.accentAi,
                          ),
                          const SizedBox(width: 4),
                          GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: onDismissNudge,
                            child: Padding(
                              padding: const EdgeInsets.all(4),
                              child: Icon(
                                Icons.close,
                                size: 13,
                                color: tokens.inkTertiary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
        ),
      ),
    );
  }
}
