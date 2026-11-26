import 'dart:async';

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
import '../gallery/image_gallery_page.dart';
import 'content_view.dart';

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
    this.imageWidgetBuilder,
    this.galleryImageBuilder,
  });

  final ThreadSelection selection;
  final bool isWide;
  final VoidCallback? onBack;
  final VoidCallback? onOpenAiSummary;
  final ContentImageWidgetBuilder? imageWidgetBuilder;
  final GalleryImageWidgetBuilder? galleryImageBuilder;

  @override
  ConsumerState<ThreadReaderPane> createState() => _ThreadReaderPaneState();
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

  double _readingProgress = 0.0;
  String? _lastVisiblePostId;
  int? _lastVisibleSortKey;
  Timer? _readFlushDebounce;

  // 650ms spotlight state after quote / AI `[n]` jump
  String? _spotlightPostId;
  bool _spotlightIsAi = false;
  Timer? _spotlightTimer;

  StreamSubscription<ThreadPage>? _anchorSub;

  String get _scopeKey => 'thread:${widget.selection.threadId}';

  List<Post> get _allPosts {
    final pageNums = _loadedPages.keys.toList()..sort();
    final seen = <String>{};
    final out = <Post>[];
    for (final p in pageNums) {
      for (final post in _loadedPages[p] ?? const <Post>[]) {
        if (seen.add(post.id)) out.add(post);
      }
    }
    return out;
  }

  int get _minLoadedPage => _loadedPages.isEmpty
      ? 1
      : _loadedPages.keys.reduce((a, b) => a < b ? a : b);

  int get _maxLoadedPage => _loadedPages.isEmpty
      ? 1
      : _loadedPages.keys.reduce((a, b) => a > b ? a : b);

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
    unawaited(_loadAnchor(widget.selection.locator, force: false));
  }

  @override
  void didUpdateWidget(covariant ThreadReaderPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selection.threadId != widget.selection.threadId ||
        oldWidget.selection.locator != widget.selection.locator) {
      unawaited(_flushReadProgress());
      _prefetcher.cancelScope('thread:${oldWidget.selection.threadId}');
      _title = widget.selection.initialTitle ?? '加载中…';
      _boardId = widget.selection.boardId ?? '2';
      _typeLabel = null;
      _loadedPages.clear();
      _loadingPages.clear();
      _postKeys.clear();
      _lastVisiblePostId = null;
      _lastVisibleSortKey = null;
      _readingProgress = 0;
      unawaited(_loadAnchor(widget.selection.locator, force: false));
    }
  }

  @override
  void dispose() {
    _readFlushDebounce?.cancel();
    _spotlightTimer?.cancel();
    unawaited(_flushReadProgress());
    _readFlusher.unregister(_flushReadProgress);
    _unbindKeyboardHandle();
    unawaited(_anchorSub?.cancel());
    _prefetcher.cancelScope(_scopeKey);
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
      loadedPosts: _allPosts,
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

  Future<void> _flushReadProgress() async {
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
            threadId: widget.selection.threadId,
            lastReadPostId: effectivePost,
            lastReadSortKey: effectiveSortKey,
            lastReadReplyCount: widget.selection.replyCount,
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
          _loadedPages[page.page] = page.posts;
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
        _loadedPages[page.page] = page.posts;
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
        _loadedPages[page.page] = page.posts;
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
    for (final post in _allPosts) {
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
        final idx = _allPosts.indexWhere((p) => p.id == postId);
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
  /// then plays the 650ms editorial/AI spotlight pulse on the target floor.
  Future<void> locatePost(String postId, {bool isAiCitation = false}) async {
    unawaited(HapticFeedback.selectionClick());
    final posts = _allPosts;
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
          _loadedPages[page.page] = page.posts;
          if (page.totalPages > _totalPages) _totalPages = page.totalPages;
        });
      }
    }
    return (title: _title, boardId: _boardId, posts: _allPosts);
  }

  void _jumpToLoadedPost(String postId, {bool animate = false}) {
    final posts = _allPosts;
    final index = posts.indexWhere((p) => p.id == postId);
    if (index == -1 || !_listController.isAttached) return;
    if (animate) {
      _listController.animateToItem(
        index: index,
        scrollController: _scrollController,
        alignment: 0.08,
        duration: (_) => DejavuMotion.standard(context),
        curve: (_) => DejavuMotion.standardCurve,
      );
    } else {
      _listController.jumpToItem(
        index: index,
        scrollController: _scrollController,
        alignment: 0.08,
      );
    }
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

    // Bidirectional auto-pagination within 200px of edges.
    if (pos.pixels <= 200 && _minLoadedPage > 1) {
      unawaited(_loadPreviousPage());
    }
    if (pos.maxScrollExtent - pos.pixels <= 200 &&
        _maxLoadedPage < _totalPages) {
      unawaited(_loadNextPage());
    }

    // Update normalized hairline progress + topmost visible floor.
    final visibleRange = _listController.visibleRange;
    final posts = _allPosts;
    if (visibleRange != null && posts.isNotEmpty) {
      final firstIdx = visibleRange.$1.clamp(0, posts.length - 1);
      final post = posts[firstIdx];
      _lastVisiblePostId = post.id;
      _lastVisibleSortKey = post.sortKey;

      final pageSpan = (_maxLoadedPage - _minLoadedPage + 1).clamp(1, 9999);
      final withinLoaded = posts.length <= 1
          ? 1.0
          : firstIdx / (posts.length - 1);
      final normalized =
          ((_minLoadedPage - 1) + withinLoaded * pageSpan) / _totalPages;
      if ((normalized - _readingProgress).abs() > 0.01) {
        setState(() => _readingProgress = normalized.clamp(0.0, 1.0));
      }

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
    final posts = _allPosts;
    final range = _listController.visibleRange;
    if (posts.isEmpty || range == null) return;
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
    final posts = _allPosts;
    final opAuthorId = posts.isNotEmpty ? posts.first.authorId : null;

    final pageRangeLabel = _minLoadedPage == _maxLoadedPage
        ? '第 $_minLoadedPage / $_totalPages 页'
        : '第 $_minLoadedPage–$_maxLoadedPage / $_totalPages 页';

    return ColoredBox(
      color: tokens.bgCanvas,
      child: Column(
        children: <Widget>[
          // Editorial Reader Header Bar
          SafeArea(
            bottom: false,
            child: Container(
              height: 48,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(
                color: tokens.bgSurface,
                border: Border(
                  bottom: BorderSide(color: tokens.borderHairline),
                ),
              ),
              child: Row(
                children: <Widget>[
                  if (!widget.isWide && widget.onBack != null) ...<Widget>[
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
                    const SizedBox(width: 4),
                  ],
                  Expanded(
                    child: InkWell(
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
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Flexible(
                              child: Text(
                                pageRangeLabel,
                                style: type.metaMono.copyWith(
                                  color: tokens.inkSecondary,
                                  fontWeight: FontWeight.w600,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            if (_totalPages > 1) ...<Widget>[
                              const SizedBox(width: 4),
                              Icon(
                                FLucideIcons.chevronsUpDown,
                                size: 12,
                                color: tokens.inkTertiary,
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                  // Live `Aa` Typography Popover Trigger
                  IconButton(
                    key: const Key('reader_typography_button'),
                    tooltip: '排印与主题设置 (Aa)',
                    onPressed: () => _showTypographySheet(context),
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
                      widget.onOpenAiSummary != null)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 2),
                      child: EditorialButton(
                        key: const Key('reader_ai_button'),
                        label: 'AI 摘要',
                        icon: FLucideIcons.sparkles,
                        compact: true,
                        variant: EditorialButtonVariant.ai,
                        onPressed: widget.onOpenAiSummary,
                      ),
                    ),
                  IconButton(
                    tooltip: '刷新当前页 (R)',
                    onPressed: () => unawaited(
                      _loadAnchor(PageNumber(_minLoadedPage), force: true),
                    ),
                    visualDensity: VisualDensity.compact,
                    icon: Icon(
                      FLucideIcons.refreshCw,
                      size: 15,
                      color: tokens.inkSecondary,
                    ),
                  ),
                  IconButton(
                    tooltip: '在浏览器中打开原帖',
                    onPressed: () {
                      final uri = ref
                          .read(forumAdapterProvider)
                          .threadWebUri(widget.selection.threadId);
                      unawaited(
                        launchUrl(uri, mode: LaunchMode.externalApplication),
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
            ),
          ),
          // 2px hairline reading progress
          ReadingProgressHairline(progress: _readingProgress),
          if (_errorMessage != null && posts.isNotEmpty)
            EditorialStatusBanner(
              message: _isOffline ? '离线模式 · 正在阅读本地缓存' : _errorMessage!,
              actionLabel: '重试',
              onAction: () => unawaited(
                _loadAnchor(PageNumber(_minLoadedPage), force: true),
              ),
            ),
          // Reading Canvas + Mobile Thumb-Zone Floating AI Pill
          Expanded(
            child: Stack(
              children: <Widget>[
                Positioned.fill(
                  child: _initialLoading && posts.isEmpty
                      ? _buildSkeletonCanvas(tokens, type)
                      : _errorMessage != null && posts.isEmpty
                      ? EditorialEmptyState(
                          icon: FLucideIcons.wifiOff,
                          title: _isOffline ? '离线，无法读取该页' : '加载失败',
                          subtitle: _errorMessage,
                          actionLabel: '重试',
                          onAction: () => unawaited(
                            _loadAnchor(widget.selection.locator, force: true),
                          ),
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
                                    return KeyedSubtree(
                                      key: key,
                                      child: _FloorCard(
                                        post: post,
                                        threadTitle: _title,
                                        boardId: _boardId,
                                        typeLabel: _typeLabel,
                                        replyCount:
                                            widget.selection.replyCount ??
                                            (posts.length - 1).clamp(0, 999999),
                                        isOpHero: isOpHero,
                                        isOpAuthor:
                                            opAuthorId != null &&
                                            post.authorId == opAuthorId,
                                        spotlighted:
                                            _spotlightPostId == post.id,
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
                                            _openGalleryAt(tag, posts),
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
                                              mode: LaunchMode
                                                  .externalApplication,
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
                                          unawaited(
                                            HapticFeedback.lightImpact(),
                                          );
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
                                              ClipboardData(
                                                text: uri.toString(),
                                              ),
                                            ),
                                          );
                                          unawaited(
                                            HapticFeedback.lightImpact(),
                                          );
                                        },
                                        imageWidgetBuilder:
                                            widget.imageWidgetBuilder,
                                      ),
                                    );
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
                if (!widget.isWide &&
                    settings.aiEnabled &&
                    widget.onOpenAiSummary != null)
                  Positioned(
                    right: 16,
                    bottom: 18,
                    child: SafeArea(
                      top: false,
                      child: DejavuSurface(
                        elevated: true,
                        borderRadius: DejavuThemeTokens.rPill,
                        color: tokens.accentAi,
                        borderColor: tokens.accentAi,
                        child: InkWell(
                          onTap: widget.onOpenAiSummary,
                          borderRadius: BorderRadius.circular(
                            DejavuThemeTokens.rPill,
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 10,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                const Icon(
                                  FLucideIcons.sparkles,
                                  size: 15,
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

  Future<void> _showTypographySheet(BuildContext context) async {
    final tokens = DejavuThemeTokens.of(context);
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: tokens.bgSurface,
      builder: (ctx) => Consumer(
        builder: (context, ref, _) {
          final settings = ref.watch(appSettingsProvider);
          final t = DejavuThemeTokens.of(context);
          final ty = DejavuTypography.of(context);

          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Text('排印与阅读画布', style: ty.microCaps),
                  const SizedBox(height: 16),
                  Row(
                    children: <Widget>[
                      Text('正文字号', style: ty.uiLabel),
                      const Spacer(),
                      Text(
                        '${settings.bodyFontSize.toStringAsFixed(1)} px',
                        style: ty.metaMono.copyWith(color: t.accentEditorial),
                      ),
                    ],
                  ),
                  Slider(
                    value: settings.bodyFontSize,
                    min: 14.0,
                    max: 19.0,
                    divisions: 10,
                    activeColor: t.accentEditorial,
                    onChanged: (val) => ref
                        .read(appSettingsProvider.notifier)
                        .updateAppearance(bodyFontSize: val),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: <Widget>[
                      Expanded(child: Text('衬线主标题（杂志体）', style: ty.uiLabel)),
                      Switch(
                        value: settings.useSerifHeadings,
                        activeThumbColor: t.accentEditorial,
                        onChanged: (v) => ref
                            .read(appSettingsProvider.notifier)
                            .updateAppearance(useSerifHeadings: v),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: EditorialButton(
                          label: 'Editorial Paper',
                          icon: FLucideIcons.sun,
                          compact: true,
                          variant:
                              settings.themePreference ==
                                  DejavuThemePreference.paper
                              ? EditorialButtonVariant.primary
                              : EditorialButtonVariant.subtle,
                          onPressed: () => ref
                              .read(appSettingsProvider.notifier)
                              .updateAppearance(
                                themePreference: DejavuThemePreference.paper,
                              ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: EditorialButton(
                          label: 'Obsidian Ink',
                          icon: FLucideIcons.moon,
                          compact: true,
                          variant:
                              settings.themePreference ==
                                  DejavuThemePreference.obsidian
                              ? EditorialButtonVariant.primary
                              : EditorialButtonVariant.subtle,
                          onPressed: () => ref
                              .read(appSettingsProvider.notifier)
                              .updateAppearance(
                                themePreference: DejavuThemePreference.obsidian,
                              ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _showPageScrubber(BuildContext context) async {
    final tokens = DejavuThemeTokens.of(context);
    var selectedPage = _minLoadedPage.clamp(1, _totalPages);

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: tokens.bgSurface,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setModalState) {
          final ty = DejavuTypography.of(context);
          final estStart = (selectedPage - 1) * 50 + 1;
          final estEnd = selectedPage * 50;
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Text('快速跳页', style: ty.microCaps),
                      const Spacer(),
                      Text(
                        '第 $selectedPage / $_totalPages 页 · 约 #$estStart–#$estEnd 楼',
                        style: ty.metaMono.copyWith(
                          color: tokens.accentEditorial,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Slider(
                    value: selectedPage.toDouble(),
                    min: 1,
                    max: _totalPages.toDouble(),
                    divisions: (_totalPages - 1).clamp(1, 500),
                    activeColor: tokens.accentEditorial,
                    onChanged: (v) =>
                        setModalState(() => selectedPage = v.round()),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: <Widget>[
                      EditorialButton(
                        label: '首楼 1#',
                        compact: true,
                        variant: EditorialButtonVariant.subtle,
                        onPressed: () {
                          Navigator.pop(ctx);
                          unawaited(
                            _loadAnchor(const PageNumber(1), force: false),
                          );
                        },
                      ),
                      const SizedBox(width: 8),
                      EditorialButton(
                        label: '末页',
                        compact: true,
                        variant: EditorialButtonVariant.subtle,
                        onPressed: () {
                          Navigator.pop(ctx);
                          unawaited(_loadAnchor(const LastPage(), force: true));
                        },
                      ),
                      const Spacer(),
                      EditorialButton(
                        label: '跳至第 $selectedPage 页',
                        compact: true,
                        onPressed: () {
                          Navigator.pop(ctx);
                          unawaited(
                            _loadAnchor(PageNumber(selectedPage), force: false),
                          );
                        },
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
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

    final plainCharCount = post.content.plainText().length;
    final estMinutes = ((plainCharCount + replyCount * 45) / 420).ceil().clamp(
      1,
      60,
    );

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
      position: RelativeRect.fromRect(
        Rect.fromLTWH(globalPos.dx, globalPos.dy, 1, 1),
        Offset.zero & overlay.size,
      ),
      items: const <PopupMenuEntry<String>>[
        PopupMenuItem<String>(value: 'copy_text', child: Text('复制本楼纯文本')),
        PopupMenuItem<String>(value: 'copy_link', child: Text('复制原楼链接')),
        PopupMenuItem<String>(value: 'browser', child: Text('在浏览器中打开本楼')),
      ],
    );
    switch (choice) {
      case 'copy_text':
        onCopyPlainText();
      case 'copy_link':
        onCopyPostLink();
      case 'browser':
        onOpenPostInBrowser();
    }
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
